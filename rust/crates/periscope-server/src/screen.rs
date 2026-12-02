//! A VNC or RDP desktop in the browser: the server runs the same client the
//! app uses against the saved host and sends the picture to the page over a
//! WebSocket, as rectangles that changed (small ones lossless, big busy ones
//! as JPEG), and takes the pointer and keys back. The password is typed in
//! the browser each time and never kept; the host's certificate is remembered
//! the first time it's trusted, as the terminal does for SSH keys.
//!
//! Messages to the page: text JSON ({"type":"ready"|"size"|"clipboard"|
//! "hostkey"|"error"|"closed"}, an error with "technical": the reason as the
//! protocol gave it, when "error" puts it another way, and "final": true when
//! the page shouldn't sign in again by itself; {"type":"link","rtt"}: the round trip from
//! the server to the computer in ms, about once a second; {"type":"pong","at"}:
//! a ping's answer, with its "at"), and binary pictures, little-endian:
//!   1: x, y, w, h (u16 each), then the rectangle's RGBA, raw-deflated;
//!   2: x, y, w, h, then the rectangle as a JPEG;
//!   3: w, h, hot x, hot y, then the pointer's RGBA, raw-deflated (w = 0: none).
//! Messages from the page: JSON {"t":"p","x","y","b"} (pointer, browser button
//! bits), {"t":"m","dx","dy","x","y","b"} (a captured mouse moved by dx, dy:
//! RDP sends the movement as it is where the server takes it; x, y are the
//! page's own reckoning of the place, for VNC), {"t":"w","dx","dy"} (wheel), {"t":"k","sym","code","down"} (a key by
//! X keysym and PS/2 scancode, extended as 0xE0xx; with no scancode, RDP types
//! the keysym's character as Unicode; "again": true is RDP's second release
//! of a typed key, see `RdpInput::ReleaseAgain`), {"t":"c","text"}
//! (clipboard), {"t":"r","w","h","s"} (resize the desktop: the
//! window in the screen's own pixels, and its scale in percent), {"t":"ping","at"}
//! (answered at once, for the page's half of the round trip).
//!
//! The session's desktop size "server" (VNC) leaves the desktop as the server
//! has it; any other size, or the window's, is asked for with the first picture.

use std::io::Write as _;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::Response;
use flate2::Compression;
use flate2::write::DeflateEncoder;
use periscope_core::{AuthMode, ConnectionConfig, CursorUpdate, Credentials, Effects, FrameSink, Quality};
use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::mpsc;

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};

/// The remote's sound, for the page: 16-bit PCM blocks as they come (message
/// type 4: channels u8, rate u32, then the samples). Opus and the rest aren't
/// advertised, so the remote sends PCM.
#[derive(Debug)]
struct WebAudio {
    out: mpsc::UnboundedSender<Out>,
    /// Pictures still waiting for the page (see `MOST_WAITING`): sound for
    /// a page that far behind would only play late, so it's dropped.
    waiting: Arc<AtomicUsize>,
    formats: Vec<periscope_rdp::ironrdp_rdpsnd::pdu::AudioFormat>,
}

impl WebAudio {
    fn new(out: mpsc::UnboundedSender<Out>, waiting: Arc<AtomicUsize>) -> Self {
        use periscope_rdp::ironrdp_rdpsnd::pdu::{AudioFormat, WaveFormat};
        let pcm = |rate: u32| AudioFormat {
            format: WaveFormat::PCM,
            n_channels: 2,
            n_samples_per_sec: rate,
            n_avg_bytes_per_sec: rate * 4,
            n_block_align: 4,
            bits_per_sample: 16,
            data: None,
        };
        Self { out, waiting, formats: vec![pcm(48_000), pcm(44_100), pcm(22_050)] }
    }
}

impl periscope_rdp::ironrdp_rdpsnd::client::RdpsndClientHandler for WebAudio {
    fn get_flags(&self) -> periscope_rdp::ironrdp_rdpsnd::pdu::AudioFormatFlags {
        periscope_rdp::ironrdp_rdpsnd::pdu::AudioFormatFlags::ALIVE
    }

    fn get_formats(&self) -> &[periscope_rdp::ironrdp_rdpsnd::pdu::AudioFormat] {
        &self.formats
    }

    fn wave(&mut self, format: &periscope_rdp::ironrdp_rdpsnd::pdu::AudioFormat, _ts: u32, data: std::borrow::Cow<'_, [u8]>) {
        if format.format != periscope_rdp::ironrdp_rdpsnd::pdu::WaveFormat::PCM || format.bits_per_sample != 16 {
            return;
        }
        if self.waiting.load(Ordering::Relaxed) >= MOST_WAITING {
            return;
        }
        let mut m = Vec::with_capacity(6 + data.len());
        m.push(4);
        m.push(format.n_channels.min(2) as u8);
        m.extend_from_slice(&format.n_samples_per_sec.to_le_bytes());
        m.extend_from_slice(&data);
        let _ = self.out.send(Out::Bin(m));
    }

    fn set_volume(&mut self, _volume: periscope_rdp::ironrdp_rdpsnd::pdu::VolumePdu) {}

    fn set_pitch(&mut self, _pitch: periscope_rdp::ironrdp_rdpsnd::pdu::PitchPdu) {}

    fn close(&mut self) {}
}

/// What goes to the page.
enum Out {
    Text(String),
    Bin(Vec<u8>),
}

/// The remote desktop's picture as the server holds it, and what changed
/// since the last send.
struct Canvas {
    width: usize,
    height: usize,
    rgba: Vec<u8>,
    /// The box (x0, y0, x1, y1) that changed, if anything did.
    dirty: Option<(usize, usize, usize, usize)>,
    /// When recent sends were big: a busy picture is sent as JPEG.
    busy: std::collections::VecDeque<Instant>,
}

struct WebSink {
    canvas: Mutex<Canvas>,
    out: mpsc::UnboundedSender<Out>,
    stop: AtomicBool,
    /// Pictures queued for the page and not yet written to it.
    waiting: Arc<AtomicUsize>,
}

/// The most pictures that may wait for a slow page. Past it the flusher
/// skips its turn: what changes meanwhile adds to the one dirty box, so a
/// page on a slow link gets fewer, newer pictures, not an ever longer queue
/// (minutes behind, in the server's memory) of old ones.
const MOST_WAITING: usize = 2;

/// Whether a message to the page is a picture (kinds 1 and 2).
fn is_picture(message: &[u8]) -> bool {
    matches!(message.first(), Some(1 | 2))
}

/// How long a page may say nothing before it's taken for gone. It's pinged
/// at the WebSocket's own level every `PING_EVERY`, which a browser answers
/// by itself (a background tab's slowed timers don't matter), so silence
/// this long is a phone that slept or lost its network without closing:
/// the session ends, the computer is let go and the slot is free again.
const BROWSER_SILENT: Duration = Duration::from_secs(30);
const PING_EVERY: Duration = Duration::from_secs(10);

fn browser_gone(heard: Instant, now: Instant) -> bool {
    now.saturating_duration_since(heard) > BROWSER_SILENT
}

impl Canvas {
    fn mark(&mut self, x0: usize, y0: usize, x1: usize, y1: usize) {
        let (x1, y1) = (x1.min(self.width), y1.min(self.height));
        if x0 >= x1 || y0 >= y1 {
            return;
        }
        self.dirty = Some(match self.dirty {
            Some((a, b, c, d)) => (a.min(x0), b.min(y0), c.max(x1), d.max(y1)),
            None => (x0, y0, x1, y1),
        });
    }
}

impl FrameSink for WebSink {
    fn resize(&self, width: u16, height: u16) {
        let (w, h) = (usize::from(width), usize::from(height));
        let mut c = self.canvas.lock().unwrap();
        c.width = w;
        c.height = h;
        c.rgba = vec![0; w * h * 4];
        c.dirty = None;
        c.mark(0, 0, w, h);
        let _ = self.out.send(Out::Text(json!({ "type": "size", "width": w, "height": h }).to_string()));
    }

    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]) {
        let (x, y, w, h) = (usize::from(x), usize::from(y), usize::from(width), usize::from(height));
        let mut c = self.canvas.lock().unwrap();
        if x >= c.width || y >= c.height || data.len() < w * h * 4 {
            return;
        }
        let cw = c.width;
        let w = w.min(c.width - x);
        let h = h.min(c.height - y);
        for row in 0..h {
            let src = row * usize::from(width) * 4;
            let dst = ((y + row) * cw + x) * 4;
            c.rgba[dst..dst + w * 4].copy_from_slice(&data[src..src + w * 4]);
        }
        c.mark(x, y, x + w, y + h);
    }

    fn copy_rect(&self, sx: u16, sy: u16, dx: u16, dy: u16, width: u16, height: u16) {
        let (sx, sy, dx, dy, w, h) =
            (usize::from(sx), usize::from(sy), usize::from(dx), usize::from(dy), usize::from(width), usize::from(height));
        let mut c = self.canvas.lock().unwrap();
        let cw = c.width;
        if sx + w > cw || dx + w > cw || sy + h > c.height || dy + h > c.height {
            return;
        }
        let mut block = Vec::with_capacity(w * h * 4);
        for row in 0..h {
            let from = ((sy + row) * cw + sx) * 4;
            block.extend_from_slice(&c.rgba[from..from + w * 4]);
        }
        for row in 0..h {
            let to = ((dy + row) * cw + dx) * 4;
            c.rgba[to..to + w * 4].copy_from_slice(&block[row * w * 4..(row + 1) * w * 4]);
        }
        c.mark(dx, dy, dx + w, dy + h);
    }

    // Frames are sent on a clock (see flusher), not per commit.
    fn commit(&self) {}
}

/// A rectangle's message: lossless when it's small or things are quiet, JPEG
/// when pictures keep arriving big (video, scrolling a photo).
fn encode(c: &mut Canvas, (x0, y0, x1, y1): (usize, usize, usize, usize)) -> Option<Vec<u8>> {
    let (w, h) = (x1 - x0, y1 - y0);
    let area = w * h;
    let now = Instant::now();
    while c.busy.front().is_some_and(|t| now.duration_since(*t) > Duration::from_secs(1)) {
        c.busy.pop_front();
    }
    if area > 60_000 {
        c.busy.push_back(now);
    }
    let mut message = Vec::with_capacity(9 + area / 2);
    let mut put = |kind: u8| {
        message.push(kind);
        for v in [x0, y0, w, h] {
            message.extend_from_slice(&(v as u16).to_le_bytes());
        }
    };
    let rgba = |c: &Canvas| {
        let mut out = Vec::with_capacity(area * 4);
        for row in y0..y1 {
            out.extend_from_slice(&c.rgba[(row * c.width + x0) * 4..(row * c.width + x1) * 4]);
        }
        out
    };
    if area > 60_000 && c.busy.len() > 10 {
        put(2);
        let rgb: Vec<u8> = rgba(c).chunks_exact(4).flat_map(|p| [p[0], p[1], p[2]]).collect();
        let encoder = jpeg_encoder::Encoder::new(&mut message, 78);
        encoder.encode(&rgb, w as u16, h as u16, jpeg_encoder::ColorType::Rgb).ok()?;
    } else {
        put(1);
        let mut z = DeflateEncoder::new(&mut message, Compression::fast());
        z.write_all(&rgba(c)).ok()?;
        z.finish().ok()?;
    }
    Some(message)
}

/// Sends what changed, about thirty times a second, until the page is gone.
async fn flusher(sink: Arc<WebSink>) {
    let mut tick = tokio::time::interval(Duration::from_millis(33));
    loop {
        tick.tick().await;
        if sink.stop.load(Ordering::Relaxed) || sink.out.is_closed() {
            return;
        }
        // The page is behind: not another picture on the pile.
        if sink.waiting.load(Ordering::Relaxed) >= MOST_WAITING {
            continue;
        }
        let message = {
            let mut c = sink.canvas.lock().unwrap();
            let Some(area) = c.dirty.take() else { continue };
            encode(&mut c, area)
        };
        if let Some(m) = message {
            sink.waiting.fetch_add(1, Ordering::Relaxed);
            if sink.out.send(Out::Bin(m)).is_err() {
                return;
            }
        }
    }
}

fn cursor_message(update: CursorUpdate) -> Option<Vec<u8>> {
    let mut m = vec![3u8];
    match update {
        CursorUpdate::Shape(s) => {
            for v in [s.width, s.height, s.hot_x, s.hot_y] {
                m.extend_from_slice(&v.to_le_bytes());
            }
            let mut z = DeflateEncoder::new(&mut m, Compression::fast());
            z.write_all(&s.rgba).ok()?;
            z.finish().ok()?;
        }
        // The page's own arrow, or none.
        CursorUpdate::Default | CursorUpdate::Hidden => {
            m.extend_from_slice(&[0; 8]);
        }
    }
    Some(m)
}

/// The page's open session: the saved host and who it's for.
struct Saved {
    label: String,
    protocol: String,
    address: String,
    port: i64,
    username: String,
    trusted: Option<String>,
    auth: String,
    options: Value,
    owner: i64,
}

/// The remote desktop of host [id] (VNC or RDP) as a WebSocket.
pub async fn screen(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
    Path(id): Path<i64>,
    ws: WebSocketUpgrade,
) -> ApiResult<Response> {
    crate::gateway::require(&app)?;
    crate::gateway::same_origin(&headers)?;
    let saved: Option<Saved> = crate::gateway::usable_host(&app, &user, id)?.map(|h| Saved {
        label: h.label,
        protocol: h.protocol,
        address: h.address,
        port: h.port,
        username: h.username,
        trusted: h.host_key,
        auth: h.auth,
        options: serde_json::from_str(&h.options).unwrap_or_else(|_| json!({})),
        owner: h.owner,
    });
    let Some(saved) = saved else { return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there.")) };
    if saved.protocol != "vnc" && saved.protocol != "rdp" {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That host is opened as a terminal."));
    }
    Ok(ws.on_upgrade(move |socket| async move {
        if let Err(e) = run(app, user, ip, id, saved, socket).await {
            crate::log_line!("web screen: {e:#}");
        }
    }))
}

#[derive(Deserialize)]
struct Start {
    #[serde(default)]
    username: String,
    #[serde(default)]
    password: String,
    #[serde(default)]
    domain: String,
    /// RDP sign-in security for this session: auto, tls or nla (the host's if empty).
    #[serde(default)]
    auth: String,
    /// Display choices for this session, over the host's (see gateway::valid_options).
    #[serde(default)]
    options: Value,
    /// The Remote Desktop Gateway's password, typed for this session.
    #[serde(default)]
    gateway_password: String,
    #[serde(default)]
    trust: Option<String>,
    #[serde(default)]
    width: Option<u16>,
    #[serde(default)]
    height: Option<u16>,
    /// The page's screen scale in percent (200 on a 2x screen): the width and
    /// height are in the screen's own pixels, and RDP draws at this scale
    /// unless the host has a Text Size of its own.
    #[serde(default)]
    scale: Option<u32>,
    /// RDP: share a folder for this session (a drive on the remote, files on
    /// the page).
    #[serde(default)]
    drive: bool,
    /// RDP: send the browser's microphone, when the remote computer asks for one.
    #[serde(default)]
    microphone: bool,
}

/// What the page asks of the session.
enum Input {
    Vnc(periscope_vnc::VncInput),
    Rdp(periscope_rdp::RdpInput),
}

/// Browser button bits (1 left, 2 right, 4 middle, 8 back, 16 forward) as
/// the RFB mask (left, middle, right, wheel x4, back, forward).
fn rfb_buttons(b: u64) -> u16 {
    let mut m = 0u16;
    if b & 1 != 0 {
        m |= 1;
    }
    if b & 4 != 0 {
        m |= 2;
    }
    if b & 2 != 0 {
        m |= 4;
    }
    if b & 8 != 0 {
        m |= 1 << 7;
    }
    if b & 16 != 0 {
        m |= 1 << 8;
    }
    m
}

/// Remote desktops open at once: each is a connection and a picture to encode.
const MOST_OPEN: usize = 10;
static OPEN: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

struct Slot;

impl Slot {
    fn take() -> Option<Slot> {
        if OPEN.fetch_add(1, Ordering::SeqCst) >= MOST_OPEN {
            OPEN.fetch_sub(1, Ordering::SeqCst);
            return None;
        }
        Some(Slot)
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        OPEN.fetch_sub(1, Ordering::SeqCst);
    }
}

async fn run(app: Arc<App>, user: User, ip: ClientIp, id: i64, saved: Saved, mut socket: WebSocket) -> anyhow::Result<()> {
    let Some(_slot) = Slot::take() else {
        let _ = socket.send(Message::Text(json!({ "type": "error", "error": "Too many remote desktops are open on this server. Close one and try again." }).to_string().into())).await;
        return Ok(());
    };
    let first = tokio::time::timeout(Duration::from_secs(60), socket.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let Ok(start) = serde_json::from_str::<Start>(text.as_str()) else { return Ok(()) };
    let username = if start.username.trim().is_empty() { saved.username.clone() } else { start.username.trim().to_owned() };
    let rdp = saved.protocol == "rdp";
    // The host's display choices, then this session's over them. "server" for
    // the size is this session's only (VNC: the server's own size).
    let mut session_options = start.options.clone();
    let server_size = take_server_size(&mut session_options) && !rdp;
    let mut opts = saved.options.as_object().cloned().unwrap_or_default();
    if crate::gateway::valid_options(&session_options) {
        opts.extend(session_options.as_object().cloned().unwrap_or_default());
    }
    if server_size {
        opts.remove("size");
    }
    // A fixed desktop size, or the window's.
    let fixed = opts.get("size").and_then(Value::as_str).and_then(|s| s.split_once('x')).and_then(|(w, h)| Some((w.parse::<u16>().ok()?, h.parse::<u16>().ok()?)));
    let (w, h) = fixed.unwrap_or_else(|| window_size(i64::from(start.width.unwrap_or(1280)), i64::from(start.height.unwrap_or(720))));
    // The host's Text Size, when it has one, over the page's screen scale.
    let text_size = opts.get("scale").and_then(Value::as_u64).map(|n| n as u32);
    let page_scale = start.scale.filter(|s| (100..=500).contains(s));
    let flag = |k: &str| opts.get(k).and_then(Value::as_bool);
    let seen: Arc<Mutex<Option<String>>> = Arc::default();
    // A folder for this session, if asked for (RDP): a drive on the remote and
    // files on the page, gone when the session ends.
    let drive = if rdp && start.drive { crate::drive::open(&app, user.id) } else { None };
    // Closes the folder however this function is left.
    let _drive_guard = drive.as_ref().map(|d| crate::drive::Guard::new(&app, &d.token));
    let drive_path = drive.as_ref().map(|d| d.path.clone());
    let pin = start.trust.clone().or_else(|| saved.trusted.clone());
    let config = ConnectionConfig {
        host: saved.address.clone(),
        port: saved.port as u16,
        credentials: Credentials {
            username,
            password: start.password.clone(),
            domain: Some(start.domain.trim().to_owned()).filter(|d| !d.is_empty()),
        },
        auth_mode: match if start.auth.is_empty() { saved.auth.as_str() } else { start.auth.as_str() } {
            "tls" => AuthMode::TlsOnly,
            "nla" => AuthMode::Nla,
            _ => AuthMode::Auto,
        },
        desktop_size: (w, h),
        certificate_pin: pin,
        play_audio: rdp && flag("sound") != Some(false),
        scale_factor: text_size.or(page_scale).filter(|_| rdp),
        quality: match opts.get("quality").and_then(Value::as_str) {
            Some("auto") => Quality::Auto,
            Some("best") => Quality::Best,
            Some("bandwidth") => Quality::Bandwidth,
            _ => Quality::Balanced,
        },
        keyboard_layout: opts.get("layout").and_then(Value::as_u64).unwrap_or(0) as u32,
        shared_folder: drive.as_ref().map(|d| periscope_core::SharedFolder { name: "Periscope".to_owned(), path: d.path.display().to_string() }),
        microphone: rdp && start.microphone,
        hardware_decode: false,
        gateway: opts
            .get("gateway")
            .and_then(Value::as_str)
            .filter(|g| !g.trim().is_empty() && rdp)
            .map(|g| periscope_core::Gateway {
                endpoint: g.trim().to_owned(),
                username: opts.get("gateway_user").and_then(Value::as_str).filter(|u| !u.is_empty()).map_or_else(|| start.username.clone(), str::to_owned),
                password: start.gateway_password.clone(),
            }),
        effects: Effects { wallpaper: flag("wallpaper"), animations: flag("animations"), visual_styles: flag("visual_styles"), font_smoothing: flag("font_smoothing") },
        monitors: Vec::new(),
    };
    let (out_tx, mut out_rx) = mpsc::unbounded_channel::<Out>();
    // The browser's microphone, for the remote when it asks for one: it says
    // when to start sending (and at what rate) and when to stop.
    let mic_feed = (rdp && start.microphone).then(|| {
        let tell = out_tx.clone();
        periscope_rdp::MicFeed::new(move |state| {
            let (rate, channels) = state.unwrap_or((0, 1));
            let _ = tell.send(Out::Text(json!({ "type": "mic", "rate": rate, "channels": channels }).to_string()));
        })
    });
    if let Some(d) = &drive {
        let _ = out_tx.send(Out::Text(json!({ "type": "drive", "token": d.token }).to_string()));
    }
    let waiting: Arc<AtomicUsize> = Arc::default();
    let sink = Arc::new(WebSink {
        canvas: Mutex::new(Canvas { width: 0, height: 0, rgba: Vec::new(), dirty: None, busy: Default::default() }),
        out: out_tx.clone(),
        stop: AtomicBool::new(false),
        waiting: waiting.clone(),
    });
    tokio::spawn(flusher(sink.clone()));

    // What the session reports, for the page.
    let first_error: Arc<Mutex<Option<String>>> = Arc::default();
    // Where the server is dialing, for saying so when it can't get through.
    let target = format!("{}:{}", saved.address, saved.port);
    let report = {
        let (out, seen, app, saved_label) = (out_tx.clone(), seen.clone(), app.clone(), saved.label.clone());
        let (user_id, user_name, ip) = (user.id, user.name.clone(), ip.clone());
        let host_id = id;
        let owns = saved.owner == user.id;
        let trusted_by_user = start.trust.clone();
        // The certificate trusted before, if any: one refused now has changed.
        let previous = saved.trusted.clone();
        let first_error = first_error.clone();
        let sent_ready = Arc::new(AtomicBool::new(false));
        move |u: Update| {
            let text = |v: Value| {
                let _ = out.send(Out::Text(v.to_string()));
            };
            match u {
                Update::Ready(w, h) => {
                    if !sent_ready.swap(true, Ordering::Relaxed) {
                        // Trusted now: remembered, by whoever owns the host. The
                        // certificate that was asked about and then trusted matches
                        // its pin, so it isn't seen again by the check: the one the
                        // person trusted is what is kept.
                        if let Some(fp) = seen.lock().unwrap().clone().or(trusted_by_user.clone()).filter(|_| owns) {
                            let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![fp, host_id]);
                        }
                        // For Recent, as a terminal opening does.
                        crate::gateway::touch_host(&app, host_id);
                        activity::record(
                            &app.db.lock().unwrap(),
                            Actor::Named(user_id, &user_name),
                            "remote_desktop_opened",
                            None,
                            json!({ "host": saved_label }),
                            &ip,
                        );
                        text(json!({ "type": "ready", "width": w, "height": h }));
                    }
                }
                Update::Clipboard(t) => text(json!({ "type": "clipboard", "text": t })),
                Update::Link(rtt) => text(json!({ "type": "link", "rtt": rtt })),
                Update::Cursor(c) => {
                    if let Some(m) = cursor_message(c) {
                        let _ = out.send(Out::Bin(m));
                    }
                }
                Update::Ended(reason) => {
                    let fp = seen.lock().unwrap().clone();
                    let rejected = reason.as_deref() == Some(periscope_core::tls::CERTIFICATE_REJECTED);
                    if rejected && let Some(fp) = fp {
                        text(json!({ "type": "hostkey", "fingerprint": fp, "changed": previous.is_some(), "previous": previous }));
                    } else if let Some(raw) = reason {
                        let r = explain(&raw, &target);
                        *first_error.lock().unwrap() = Some(r.clone());
                        // The protocol's own words behind Details, as the
                        // app has them, when they were put another way.
                        text(json!({ "type": "error", "error": r, "technical": (r != raw).then_some(raw) }));
                    } else {
                        text(json!({ "type": "closed" }));
                    }
                }
            }
        }
    };
    let trust_fp = start.trust.clone();
    let trust_seen = seen.clone();
    let decide = move |c: &periscope_core::tls::ServerCertificate| {
        *trust_seen.lock().unwrap() = Some(c.sha256.clone());
        trust_fp.as_deref() == Some(c.sha256.as_str())
    };

    // The VNC desktop size wanted now (see the first picture, below).
    let vnc_want: Arc<Mutex<Option<(u16, u16)>>> = Arc::new(Mutex::new(Some((w, h))));
    let input: Box<dyn Fn(Input) + Send> = if rdp {
        let (tx, rx) = std::sync::mpsc::channel::<periscope_rdp::RdpInput>();
        let sink = sink.clone() as Arc<dyn FrameSink>;
        let audio_out = out_tx.clone();
        let audio_waiting = waiting.clone();
        let mic_for_session = mic_feed.clone();
        std::thread::Builder::new().name("web rdp".into()).spawn(move || {
            let report = report;
            periscope_rdp::run_session_with_media(
                &config,
                sink,
                |u| match u {
                    periscope_rdp::RdpUpdate::Connected { width, height } | periscope_rdp::RdpUpdate::Resized { width, height } => {
                        report(Update::Ready(width, height))
                    }
                    periscope_rdp::RdpUpdate::Clipboard(t) => report(Update::Clipboard(t)),
                    periscope_rdp::RdpUpdate::Stats(s) => {
                        if let Some(rtt) = s.rtt_ms {
                            report(Update::Link(rtt));
                        }
                    }
                    periscope_rdp::RdpUpdate::Cursor(c) => report(Update::Cursor(c)),
                    periscope_rdp::RdpUpdate::Disconnected(r) => report(Update::Ended(r)),
                    periscope_rdp::RdpUpdate::Error(e) => report(Update::Ended(Some(e))),
                    _ => {}
                },
                decide,
                rx,
                Some(Box::new(WebAudio::new(audio_out, audio_waiting))),
                mic_for_session,
            );
        })?;
        Box::new(move |i| {
            if let Input::Rdp(i) = i {
                let _ = tx.send(i);
            }
        })
    } else {
        let (tx, rx) = mpsc::unbounded_channel::<periscope_vnc::VncInput>();
        let sink = sink.clone() as Arc<dyn FrameSink>;
        // VNC asks for a size once there's a picture, as the app does: the
        // one chosen, or the window's, unless it's the server's own. The
        // server says whether it can resize with or soon after its first
        // picture, so it's asked then and a few times over the next seconds
        // (each a no-op once it's that size), for the newest size wanted.
        // Held weakly, so the session still ends when the page goes.
        let first_size = (!server_size).then(|| (tx.downgrade(), vnc_want.clone()));
        tokio::spawn(async move {
            let report = report;
            let trust: periscope_vnc::Trust = Box::new(decide);
            periscope_vnc::run_session(
                &config,
                sink,
                |u| match u {
                    periscope_vnc::VncUpdate::Connected { width, height } | periscope_vnc::VncUpdate::Resized { width, height } => {
                        report(Update::Ready(width, height))
                    }
                    periscope_vnc::VncUpdate::FirstFrame => {
                        if let Some((tx, want)) = first_size.clone() {
                            tokio::spawn(async move {
                                for wait in [0, 500, 1500, 3000] {
                                    tokio::time::sleep(Duration::from_millis(wait)).await;
                                    let (Some(tx), Some((width, height))) = (tx.upgrade(), *want.lock().unwrap()) else { return };
                                    let _ = tx.send(periscope_vnc::VncInput::Resize { width, height });
                                }
                            });
                        }
                    }
                    periscope_vnc::VncUpdate::Clipboard(t) => report(Update::Clipboard(t)),
                    periscope_vnc::VncUpdate::Stats(s) => {
                        if let Some(rtt) = s.rtt_ms {
                            report(Update::Link(rtt));
                        }
                    }
                    periscope_vnc::VncUpdate::Cursor(c) => report(Update::Cursor(c)),
                    periscope_vnc::VncUpdate::Disconnected(r) => report(Update::Ended(r)),
                    periscope_vnc::VncUpdate::Error(e) => report(Update::Ended(Some(e))),
                    _ => {}
                },
                rx,
                trust,
            )
            .await;
        });
        Box::new(move |i| {
            if let Input::Vnc(i) = i {
                let _ = tx.send(i);
            }
        })
    };

    let mut buttons = 0u64;
    let mut size = (u32::from(w), u32::from(h), text_size.or(page_scale).unwrap_or(0));
    let mut quota = tokio::time::interval(std::time::Duration::from_secs(3));
    // When the page was last heard from (see `BROWSER_SILENT`).
    let mut heard = Instant::now();
    let mut alive = tokio::time::interval(PING_EVERY);
    alive.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    loop {
        tokio::select! {
            _ = alive.tick() => {
                if browser_gone(heard, Instant::now()) {
                    crate::log_line!("web screen: the page went quiet; the session to {} is closed", saved.label);
                    break;
                }
                // A write that can't finish is a page that's gone, too.
                if !matches!(tokio::time::timeout(BROWSER_SILENT, socket.send(Message::Ping(Default::default()))).await, Ok(Ok(()))) {
                    break;
                }
            }
            _ = quota.tick(), if drive_path.is_some() => {
                if drive_path.as_deref().is_some_and(crate::drive::over_quota) {
                    // "final": the server's own decision, not a drop to come back from.
                    let full = json!({ "type": "error", "final": true, "error": "The remote computer filled Shared Files, so the session ended." });
                    let _ = socket.send(Message::Text(full.to_string().into())).await;
                    break;
                }
            }
            incoming = socket.recv() => {
                let Some(Ok(message)) = incoming else { break };
                heard = Instant::now();
                match message {
                    Message::Text(t) => {
                        let Ok(v) = serde_json::from_str::<Value>(t.as_str()) else { continue };
                        if let Some(pong) = pong(&v) {
                            if socket.send(Message::Text(pong.into())).await.is_err() {
                                break;
                            }
                            continue;
                        }
                        for i in translate(&v, rdp, &mut buttons, &mut size, fixed.is_some() || server_size, text_size) {
                            if let Input::Vnc(periscope_vnc::VncInput::Resize { width, height }) = i {
                                *vnc_want.lock().unwrap() = Some((width, height));
                            }
                            input(i);
                        }
                    }
                    // 5: the browser's microphone, 16-bit mono PCM at the rate asked for.
                    Message::Binary(b) if b.first() == Some(&5) => {
                        if let Some(feed) = &mic_feed {
                            feed.push(&b[1..]);
                        }
                    }
                    Message::Close(_) => break,
                    _ => {}
                }
            }
            outgoing = out_rx.recv() => {
                let Some(out) = outgoing else { break };
                let picture = matches!(&out, Out::Bin(b) if is_picture(b));
                let message = match out {
                    Out::Text(t) => Message::Text(t.into()),
                    Out::Bin(b) => Message::Binary(b.into()),
                };
                // Written, or given up on: a page whose connection takes
                // nothing for this long is gone (a phone that lost its
                // network holds the write, and one of the server's desktops,
                // for as long as TCP keeps trying).
                let sent = tokio::time::timeout(BROWSER_SILENT, socket.send(message)).await;
                if picture {
                    waiting.fetch_sub(1, Ordering::Relaxed);
                }
                if sent.is_err() {
                    crate::log_line!("web screen: the page took nothing for {} s; the session to {} is closed", BROWSER_SILENT.as_secs(), saved.label);
                }
                if !matches!(sent, Ok(Ok(()))) {
                    break;
                }
            }
        }
    }
    sink.stop.store(true, Ordering::Relaxed);
    drop(input);
    Ok(())
}

/// A session's news, whichever protocol it came from.
enum Update {
    Ready(u16, u16),
    Clipboard(String),
    /// The round trip from here to the computer, in ms.
    Link(u32),
    Cursor(CursorUpdate),
    Ended(Option<String>),
}

/// A ping's answer, carrying its "at" back, or None for any other message.
fn pong(v: &Value) -> Option<String> {
    (v["t"].as_str() == Some("ping")).then(|| json!({ "type": "pong", "at": v["at"] }).to_string())
}

/// The page's input message as input for the session.
///
/// [size] is the desktop size and scale last asked for; [text_size] is the
/// host's own Text Size (percent), which a resize keeps over the page's scale.
fn translate(v: &Value, rdp: bool, buttons: &mut u64, size: &mut (u32, u32, u32), fixed: bool, text_size: Option<u32>) -> Vec<Input> {
    use periscope_rdp::RdpInput as R;
    use periscope_vnc::VncInput as V;
    let num = |k: &str| v[k].as_i64().unwrap_or(0);
    let mut out = Vec::new();
    match v["t"].as_str() {
        Some("p") => {
            let (x, y) = (num("x").clamp(0, 65535) as u16, num("y").clamp(0, 65535) as u16);
            let now = v["b"].as_u64().unwrap_or(0);
            if rdp {
                out.push(Input::Rdp(R::PointerMove { x, y }));
                for (bit, button) in [(1u64, 0u8), (4, 1), (2, 2), (8, 3), (16, 4)] {
                    if (now ^ *buttons) & bit != 0 {
                        out.push(Input::Rdp(R::Button { button, down: now & bit != 0 }));
                    }
                }
            } else {
                out.push(Input::Vnc(V::PointerMove { x, y, buttons: rfb_buttons(now) }));
            }
            *buttons = now;
        }
        Some("m") => {
            let (x, y) = (num("x").clamp(0, 65535) as u16, num("y").clamp(0, 65535) as u16);
            let now = v["b"].as_u64().unwrap_or(0);
            if rdp {
                let (dx, dy) = (num("dx").clamp(-32768, 32767) as i32, num("dy").clamp(-32768, 32767) as i32);
                if dx != 0 || dy != 0 {
                    out.push(Input::Rdp(R::PointerMoveBy { dx, dy, at: Some((x, y)) }));
                }
                for (bit, button) in [(1u64, 0u8), (4, 1), (2, 2), (8, 3), (16, 4)] {
                    if (now ^ *buttons) & bit != 0 {
                        out.push(Input::Rdp(R::Button { button, down: now & bit != 0 }));
                    }
                }
            } else {
                out.push(Input::Vnc(V::PointerMove { x, y, buttons: rfb_buttons(now) }));
            }
            *buttons = now;
        }
        Some("w") => {
            let (dx, dy) = (num("dx"), num("dy"));
            let (x, y) = (num("x").clamp(0, 65535) as u16, num("y").clamp(0, 65535) as u16);
            if rdp {
                if dy != 0 {
                    out.push(Input::Rdp(R::Wheel { vertical: true, units: (-dy.signum() * 120) as i16 }));
                }
                if dx != 0 {
                    out.push(Input::Rdp(R::Wheel { vertical: false, units: (dx.signum() * 120) as i16 }));
                }
            } else {
                // RFB's wheel is buttons 4 and 5 (bits 3 and 4), 6 and 7 for sideways.
                for (n, up, down) in [(dy, 3u16, 4u16), (dx, 5, 6)] {
                    if n != 0 {
                        let bit = if n < 0 { up } else { down };
                        let base = rfb_buttons(*buttons);
                        out.push(Input::Vnc(V::PointerMove { x, y, buttons: base | (1 << bit) }));
                        out.push(Input::Vnc(V::PointerMove { x, y, buttons: base }));
                    }
                }
            }
        }
        Some("k") => {
            let down = v["down"].as_bool().unwrap_or(false);
            let code = num("code").clamp(0, 0xFFFF) as u16;
            let sym = num("sym").clamp(0, i64::from(u32::MAX)) as u32;
            if rdp {
                if v["again"].as_bool() == Some(true) {
                    if code != 0 {
                        out.push(Input::Rdp(R::ReleaseAgain { scancode: code }));
                    }
                } else if code != 0 {
                    out.push(Input::Rdp(R::Key { scancode: code, down }));
                } else if let Some(c) = keysym_char(sym) {
                    out.push(Input::Rdp(R::Unicode { codepoint: c as u32, down }));
                }
            } else if v["again"].as_bool() == Some(true) {
                // VNC keys aren't paced; there is no second release to send.
            } else {
                // The scancode in QEMU's form: 0xE0xx as 0x80 | xx.
                let qemu = if code & 0xFF00 == 0xE000 { 0x80 | u32::from(code & 0xFF) } else { u32::from(code) };
                out.push(Input::Vnc(V::Key { keysym: sym, down, keycode: qemu }));
            }
        }
        Some("c") => {
            if let Some(t) = v["text"].as_str() {
                let t = t.chars().take(100_000).collect::<String>();
                out.push(if rdp { Input::Rdp(R::Clipboard(t)) } else { Input::Vnc(V::Clipboard(t)) });
            }
        }
        // A desktop size chosen for the host stays; the window does not change it.
        Some("r") if fixed => {}
        Some("r") => {
            let (w, h) = window_size(num("w"), num("h"));
            let (w, h) = (u32::from(w), u32::from(h));
            // "s": the page's screen scale in percent; w and h are in the
            // screen's own pixels. A page that doesn't say (an older one
            // still open) is at 100%, as before.
            let scale = text_size.or_else(|| v["s"].as_u64().map(|s| s.clamp(100, 500) as u32));
            if (w, h, scale.unwrap_or(0)) != *size {
                *size = (w, h, scale.unwrap_or(0));
                out.push(if rdp {
                    Input::Rdp(R::Resize { width: w, height: h, scale })
                } else {
                    Input::Vnc(V::Resize { width: w as u16, height: h as u16 })
                });
            }
        }
        _ => {}
    }
    out
}

/// The window's size as a desktop size the server will run: the page sends
/// its window in the screen's own pixels, so an upright phone at 3x is tall;
/// each side is kept between a usable least and what one session may cost
/// to encode here.
fn window_size(w: i64, h: i64) -> (u16, u16) {
    (w.clamp(640, 3840) as u16, h.clamp(480, 3840) as u16)
}

/// The character a keysym types, for a key with no scancode (a phone's
/// keyboard): Latin-1 keysyms are their own code points, and the rest of
/// Unicode is 0x01000000 plus the code point. Other keysyms (Pause, say) are
/// keys, not characters, and type nothing.
fn keysym_char(sym: u32) -> Option<char> {
    let cp = match sym {
        0x20..=0x7e | 0xa0..=0xff => sym,
        s if s & 0xff00_0000 == 0x0100_0000 => s & 0x00ff_ffff,
        _ => return None,
    };
    char::from_u32(cp).filter(|c| !c.is_control())
}

/// Takes a session's "size": "server" out of its options, saying whether it
/// was there: it isn't a size the host keeps, so the rest are checked without it.
fn take_server_size(options: &mut Value) -> bool {
    let Some(o) = options.as_object_mut() else { return false };
    if o.get("size").and_then(Value::as_str) == Some("server") {
        o.remove("size");
        return true;
    }
    false
}

/// A connection failure in words that say what the server tried and where it
/// stands: the connection is made from the server, not from the browser, so
/// "refused" or "unreachable" is about the server's view of the host.
fn explain(reason: &str, target: &str) -> String {
    let lower = reason.to_lowercase();
    if lower.contains("connection refused") {
        format!("{target} refused the connection. The server connects from where it runs, so check that the port is right and that the machine allows connections from the server's address (a firewall, or a service that listens only on one network).")
    } else if lower.contains("timed out") || lower.contains("no route") || lower.contains("unreachable") {
        format!("The server couldn't reach {target}. It connects from where it runs, so use an address the server can reach; one your browser can reach isn't enough.")
    } else {
        reason.to_owned()
    }
}

#[cfg(test)]
mod explain_tests {
    use super::explain;

    #[test]
    fn a_failure_names_where_the_server_tried() {
        let r = explain("Connection refused (os error 111)", "10.0.0.5:3389");
        assert!(r.starts_with("10.0.0.5:3389 refused"));
        assert!(explain("connection timed out", "h:1").contains("couldn't reach h:1"));
        assert_eq!(explain("Bad password", "h:1"), "Bad password");
    }
}

#[cfg(test)]
mod input_tests {
    use super::{Input, keysym_char, take_server_size, translate};
    use periscope_rdp::RdpInput as R;
    use periscope_vnc::VncInput as V;
    use serde_json::json;

    fn rdp(v: serde_json::Value) -> Vec<R> {
        translate(&v, true, &mut 0, &mut (1280, 720, 0), false, None)
            .into_iter()
            .map(|i| match i {
                Input::Rdp(r) => r,
                Input::Vnc(_) => panic!("VNC input from an RDP session"),
            })
            .collect()
    }

    fn vnc(v: serde_json::Value, fixed: bool) -> Vec<V> {
        translate(&v, false, &mut 0, &mut (1280, 720, 0), fixed, None)
            .into_iter()
            .map(|i| match i {
                Input::Vnc(v) => v,
                Input::Rdp(_) => panic!("RDP input from a VNC session"),
            })
            .collect()
    }

    #[test]
    fn text_without_a_key_types_its_character_over_rdp() {
        // Latin-1, and the rest of Unicode as 0x01000000 + the code point.
        assert_eq!(rdp(json!({ "t": "k", "sym": 0x61, "code": 0, "down": true })), vec![R::Unicode { codepoint: 0x61, down: true }]);
        assert_eq!(rdp(json!({ "t": "k", "sym": 0xe9, "code": 0, "down": false })), vec![R::Unicode { codepoint: 0xe9, down: false }]);
        assert_eq!(rdp(json!({ "t": "k", "sym": 0x0100_20ac_u32, "code": 0, "down": true })), vec![R::Unicode { codepoint: 0x20ac, down: true }]);
        assert_eq!(rdp(json!({ "t": "k", "sym": 0x0101_f600_u32, "code": 0, "down": true })), vec![R::Unicode { codepoint: 0x1f600, down: true }]);
        // A key that types nothing (Pause) isn't turned into a character.
        assert!(rdp(json!({ "t": "k", "sym": 0xff13, "code": 0, "down": true })).is_empty());
        // A key with a scancode goes as the key.
        assert_eq!(rdp(json!({ "t": "k", "sym": 0xff08, "code": 0x0e, "down": true })), vec![R::Key { scancode: 0x0e, down: true }]);
        assert_eq!(keysym_char(0x0d), None);
        assert_eq!(keysym_char(0x0100_0041), Some('A'));
    }

    #[test]
    fn a_second_release_goes_as_release_again_over_rdp_only() {
        assert_eq!(rdp(json!({ "t": "k", "sym": 0x61, "code": 0x1e, "down": false, "again": true })), vec![R::ReleaseAgain { scancode: 0x1e }]);
        assert!(rdp(json!({ "t": "k", "sym": 0x61, "code": 0, "down": false, "again": true })).is_empty());
        assert!(vnc(json!({ "t": "k", "sym": 0x61, "code": 0x1e, "down": false, "again": true }), false).is_empty());
    }

    #[test]
    fn vnc_text_goes_as_keysyms() {
        let out = vnc(json!({ "t": "k", "sym": 0x0100_20ac_u32, "code": 0, "down": true }), false);
        assert!(matches!(out.as_slice(), [V::Key { keysym: 0x0100_20ac, down: true, keycode: 0 }]));
    }

    #[test]
    fn a_kept_size_ignores_the_window() {
        assert!(vnc(json!({ "t": "r", "w": 1000, "h": 700 }), true).is_empty());
        assert!(matches!(vnc(json!({ "t": "r", "w": 1000, "h": 700 }), false).as_slice(), [V::Resize { width: 1000, height: 700 }]));
    }

    #[test]
    fn a_resize_carries_the_pages_scale_and_the_hosts_text_size_wins() {
        // A 2x screen: its own pixels, at 200%.
        assert_eq!(rdp(json!({ "t": "r", "w": 2880, "h": 1620, "s": 200 })), vec![R::Resize { width: 2880, height: 1620, scale: Some(200) }]);
        // An older page that says no scale: as before.
        assert_eq!(rdp(json!({ "t": "r", "w": 1000, "h": 700 })), vec![R::Resize { width: 1000, height: 700, scale: None }]);
        // The host's own Text Size stays, whatever the screen.
        let with_text_size: Vec<R> = translate(&json!({ "t": "r", "w": 2880, "h": 1620, "s": 200 }), true, &mut 0, &mut (1280, 720, 150), false, Some(150))
            .into_iter()
            .map(|i| match i {
                Input::Rdp(r) => r,
                Input::Vnc(_) => panic!("VNC input from an RDP session"),
            })
            .collect();
        assert_eq!(with_text_size, vec![R::Resize { width: 2880, height: 1620, scale: Some(150) }]);
        // The same size at another scale (the browser zoomed) is asked for; the same again is not.
        let (mut buttons, mut size) = (0u64, (2880u32, 1620u32, 200u32));
        assert!(translate(&json!({ "t": "r", "w": 2880, "h": 1620, "s": 200 }), true, &mut buttons, &mut size, false, None).is_empty());
        assert_eq!(translate(&json!({ "t": "r", "w": 2880, "h": 1620, "s": 250 }), true, &mut buttons, &mut size, false, None).len(), 1);
        // An upright phone at 3x keeps its height; nothing is past what the server runs.
        assert_eq!(rdp(json!({ "t": "r", "w": 1236, "h": 2340, "s": 300 })), vec![R::Resize { width: 1236, height: 2340, scale: Some(300) }]);
        assert_eq!(rdp(json!({ "t": "r", "w": 9000, "h": 9000, "s": 900 })), vec![R::Resize { width: 3840, height: 3840, scale: Some(500) }]);
        // VNC has no scale: the size alone.
        assert!(matches!(vnc(json!({ "t": "r", "w": 2880, "h": 1620, "s": 200 }), false).as_slice(), [V::Resize { width: 2880, height: 1620 }]));
    }

    #[test]
    fn the_servers_own_size_is_taken_out_of_the_options() {
        let mut o = json!({ "size": "server", "quality": "best" });
        assert!(take_server_size(&mut o));
        assert_eq!(o, json!({ "quality": "best" }));
        assert!(crate::gateway::valid_options(&o));
        let mut o = json!({ "size": "1920x1080" });
        assert!(!take_server_size(&mut o));
        assert_eq!(o, json!({ "size": "1920x1080" }));
        assert!(!take_server_size(&mut json!(null)));
    }
}

#[cfg(test)]
mod options_tests {
    use crate::gateway::valid_options;
    use serde_json::json;

    #[test]
    fn display_options_are_checked() {
        assert!(valid_options(&json!({})));
        assert!(valid_options(&json!({ "quality": "best", "scale": 150, "layout": 1033, "size": "1920x1080", "wallpaper": false })));
        assert!(valid_options(&json!({ "size": "" })));
        assert!(valid_options(&json!({ "size": "3840x2160" })));
        assert!(!valid_options(&json!({ "quality": "ultra" })));
        assert!(!valid_options(&json!({ "scale": 99 })));
        assert!(!valid_options(&json!({ "size": "100x100" })));
        assert!(valid_options(&json!({ "gateway": "gw.example.com:443", "gateway_user": "jay", "sound": false, "drive": false, "view_only": true })));
        assert!(!valid_options(&json!({ "gateway": 5 })));
        assert!(!valid_options(&json!({ "sound": "yes" })));
        assert!(!valid_options(&json!({ "surprise": 1 })));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rdp(inputs: Vec<Input>) -> Vec<periscope_rdp::RdpInput> {
        inputs
            .into_iter()
            .map(|i| match i {
                Input::Rdp(r) => r,
                Input::Vnc(v) => panic!("not RDP: {v:?}"),
            })
            .collect()
    }

    #[test]
    fn a_captured_mouse_moves_rdp_by_amounts_and_vnc_to_the_page_reckoning() {
        use periscope_rdp::RdpInput as R;
        let (mut buttons, mut size) = (0u64, (0u32, 0u32, 0u32));
        let msg = serde_json::json!({ "t": "m", "dx": 7, "dy": -3, "x": 100, "y": 50, "b": 1 });
        assert_eq!(
            rdp(translate(&msg, true, &mut buttons, &mut size, false, None)),
            vec![R::PointerMoveBy { dx: 7, dy: -3, at: Some((100, 50)) }, R::Button { button: 0, down: true }]
        );
        // The button's held: only the movement next time.
        let msg = serde_json::json!({ "t": "m", "dx": 1, "dy": 0, "x": 101, "y": 50, "b": 1 });
        assert_eq!(rdp(translate(&msg, true, &mut buttons, &mut size, false, None)), vec![R::PointerMoveBy { dx: 1, dy: 0, at: Some((101, 50)) }]);
        let mut buttons = 0u64;
        match translate(&msg, false, &mut buttons, &mut size, false, None).as_slice() {
            [Input::Vnc(periscope_vnc::VncInput::PointerMove { x: 101, y: 50, .. })] => {}
            other => panic!("not a VNC move to the reckoned place: {}", other.len()),
        }
    }
}

#[cfg(test)]
mod ping_tests {
    use super::*;

    #[test]
    fn a_ping_is_answered_with_its_at_and_nothing_else_is() {
        let p: Value = serde_json::from_str(&pong(&json!({ "t": "ping", "at": 1234.5 })).unwrap()).unwrap();
        assert_eq!(p, json!({ "type": "pong", "at": 1234.5 }));
        assert!(pong(&json!({ "t": "p", "x": 1, "y": 2, "b": 0 })).is_none());
        // A ping is never input for the session.
        let (mut buttons, mut size) = (0u64, (0u32, 0u32, 0u32));
        assert!(translate(&json!({ "t": "ping", "at": 1 }), true, &mut buttons, &mut size, false, None).is_empty());
    }
}

#[cfg(test)]
mod slow_page_tests {
    use super::*;

    fn sink() -> (Arc<WebSink>, mpsc::UnboundedReceiver<Out>) {
        let (out, rx) = mpsc::unbounded_channel();
        let sink = Arc::new(WebSink {
            canvas: Mutex::new(Canvas { width: 0, height: 0, rgba: Vec::new(), dirty: None, busy: Default::default() }),
            out,
            stop: AtomicBool::new(false),
            waiting: Arc::default(),
        });
        sink.resize(64, 64);
        (sink, rx)
    }

    fn pictures(rx: &mut mpsc::UnboundedReceiver<Out>) -> usize {
        let mut n = 0;
        while let Ok(out) = rx.try_recv() {
            if matches!(&out, Out::Bin(b) if is_picture(b)) {
                n += 1;
            }
        }
        n
    }

    /// A page that reads nothing: the desktop keeps changing for a second
    /// (thirty flushes), and no more than MOST_WAITING pictures pile up.
    #[tokio::test(flavor = "multi_thread")]
    async fn pictures_do_not_pile_up_for_a_page_that_is_behind() {
        let (sink, mut rx) = sink();
        let flushing = tokio::spawn(flusher(sink.clone()));
        let pixels = vec![7u8; 64 * 64 * 4];
        for _ in 0..25 {
            sink.blit(0, 0, 64, 64, &pixels);
            tokio::time::sleep(Duration::from_millis(40)).await;
        }
        assert_eq!(pictures(&mut rx), MOST_WAITING);
        // What changed meanwhile is still owed, as one box: once the page
        // has taken what waited, the next picture is the newest.
        assert!(sink.canvas.lock().unwrap().dirty.is_some());
        sink.waiting.store(0, Ordering::Relaxed);
        tokio::time::sleep(Duration::from_millis(120)).await;
        assert_eq!(pictures(&mut rx), 1);
        assert!(sink.canvas.lock().unwrap().dirty.is_none());
        sink.stop.store(true, Ordering::Relaxed);
        let _ = flushing.await;
    }

    #[test]
    fn sound_and_the_pointer_are_not_counted_as_pictures() {
        assert!(is_picture(&[1, 0, 0]));
        assert!(is_picture(&[2]));
        assert!(!is_picture(&[3, 0]));
        assert!(!is_picture(&[4, 2]));
        assert!(!is_picture(&[]));
    }

    #[test]
    fn a_page_is_gone_after_half_a_minute_of_silence_not_before() {
        let heard = Instant::now();
        assert!(!browser_gone(heard, heard + Duration::from_secs(29)));
        assert!(!browser_gone(heard, heard + BROWSER_SILENT));
        assert!(browser_gone(heard, heard + Duration::from_secs(31)));
        // Three missed pings, at least, before a page is given up on.
        assert!(BROWSER_SILENT >= PING_EVERY * 3);
    }
}
