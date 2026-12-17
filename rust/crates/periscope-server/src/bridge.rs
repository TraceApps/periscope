//! The picture over HTTPS, for a browser whose WebRTC can't get through (a
//! network that lets only web traffic out, a server behind a Cloudflare
//! Tunnel): the server views the computer itself, as the app does, through
//! its own relay, and passes on what comes, as it came, over the browser's
//! WebSocket (/api/devices/{id}/bridge, or a share link's), which the
//! viewer decodes with WebCodecs. Nothing is decoded or made again here.
//!
//! The browser's first message says who it is and the data channels it
//! opened ({"t":"start","viewer","h265","channels":[{id,label,ordered,
//! maxRetransmits}]}); the server answers with the session's offer and
//! the agent's answer ({"t":"sdp"}), from which the viewer reckons its
//! sign-in code as it would for its own connection. Then, each way:
//! * binary "D" + channel (2 bytes) + 1 if binary + the message: a data
//!   channel's message;
//! * from the server, "V" + flags (1 a keyframe, 2 H.265) + the time it
//!   was captured (8 bytes, microseconds) + the frame (Annex B), and "A" +
//!   time + an Opus packet;
//! * text, {"t":"open"|"close","id"} for a channel, {"t":"state"} for the
//!   connection to the computer, {"t":"key"} from the viewer for a fresh
//!   picture, {"t":"ping"} answered with {"t":"pong"} (with "quiet", the
//!   milliseconds since anything came from the computer).
//!
//! A browser that can't keep up (its link slower than the computer's
//! picture): the computer only ever sees this server, next door, so it's
//! told what the browser's link takes ("Q <kbit/s>" on the input channel),
//! worked out here as the agent works it out for a viewer of its own, from
//! how much went to the browser and how long its pings take to come back
//! (they queue behind the picture). Frames with no room at all are dropped
//! until the next keyframe, and fewer frames a second are asked for.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;
use tokio::sync::mpsc::Receiver;
use tokio::sync::mpsc::error::TryRecvError;
use std::time::{Duration, Instant};

use axum::extract::ws::{Message, WebSocket};
use axum::extract::{Path, Query, State, WebSocketUpgrade};
use axum::http::HeaderMap;
use axum::response::{IntoResponse, Response};
use serde_json::{Value, json};
use str0m::channel::{ChannelConfig, ChannelId, Reliability};
use str0m::media::{Direction, KeyframeRequestKind, MediaKind, Mid};
use str0m::{Event, IceConnectionState};

use crate::App;
use crate::activity::{Actor, ClientIp};
use crate::auth::{ApiError, User};

/// Frames waiting for the browser's link: past this, frames are dropped
/// until the next keyframe.
const MEDIA_QUEUE: usize = 48;

/// The fewest frames a second asked of the computer for a slow link.
const SLOWEST: u32 = 10;

/// How often the computer is asked for a keyframe at most: as a rule, and
/// while frames are being dropped for a browser that's behind (each
/// keyframe is many frames' worth, and would only fill its link again).
const KEY_EVERY: Duration = Duration::from_millis(300);
const KEY_EVERY_BEHIND: Duration = Duration::from_secs(2);
const BEHIND_FOR: Duration = Duration::from_secs(5);

/// Whether to ask for a keyframe now: one is owed, the last was asked
/// [asked] ago, frames were last dropped [dropped] ago, and [room] of the
/// queue toward the browser is free (a keyframe with nowhere to go would
/// be dropped like the rest).
fn key_due(asked: Option<Duration>, dropped: Option<Duration>, room: usize) -> bool {
    let behind = dropped.is_some_and(|d| d < BEHIND_FOR);
    if behind && room < MEDIA_QUEUE / 2 {
        return false;
    }
    asked.is_none_or(|a| a > if behind { KEY_EVERY_BEHIND } else { KEY_EVERY })
}

/// What the browser's link takes, for telling the computer: the agent's own
/// reckoning (periscope_stream::adapt), fed with what came from the computer
/// for the browser and the round trips the browser's pings measure. A
/// WebSocket loses nothing: a link too slow shows as pings that take longer
/// and longer, and at last as frames with no room. Once it's behind, what
/// its WebSocket took is what the link carries, and the limit is no more.
struct Link {
    adapt: periscope_stream::adapt::Adapt,
    /// What was last told, in kbit/s (0: no limit).
    told: u32,
    /// Bytes the WebSocket had taken at the last report, and how fast it
    /// has been taking them, in bits a second.
    taken: Option<(u64, Instant)>,
    taking: f64,
    /// When the browser last sent a round trip, and when anything was last
    /// reckoned.
    measured: Option<Instant>,
    reckoned: Option<Instant>,
}

/// With no round trip from the browser for this long (a viewer page from
/// before it sent them, or pings held up), the reckoning goes on without:
/// once a second, so a limit set when frames had no room comes off again
/// when they have.
const NO_ROUND_TRIP_FOR: Duration = Duration::from_secs(3);

/// More than any picture is sent at: no limit.
const NO_LIMIT: i64 = 100_000_000;

impl Link {
    fn new(now: Instant) -> Self {
        let mut adapt = periscope_stream::adapt::Adapt::new(now);
        // TCP inside TLS, as the relay's tunnel: its round trips wobble.
        adapt.set_tunneled(true);
        adapt.set_careful(true);
        Self { adapt, told: 0, taken: None, taking: 0.0, measured: None, reckoned: None }
    }

    /// Called often: reckons without a round trip when none has come for a
    /// while. The new limit to tell, when it changed.
    fn tick(&mut self, offered: u64, written: u64, now: Instant) -> Option<u32> {
        if self.measured.is_some_and(|at| now.duration_since(at) < NO_ROUND_TRIP_FOR)
            || self.reckoned.is_some_and(|at| now.duration_since(at) < Duration::from_secs(1))
        {
            return None;
        }
        self.report(None, 0.0, offered, written, now)
    }

    /// A ping's round trip, with [offered] bytes come from the computer for
    /// the browser so far and [written] of them gone into its WebSocket.
    /// The new limit to tell (kbit/s, 0 for none), when it changed.
    fn round_trip(&mut self, rtt: Duration, offered: u64, written: u64, now: Instant) -> Option<u32> {
        self.measured = Some(now);
        self.report(Some(rtt), 0.0, offered, written, now)
    }

    /// Frames had no room: too much, whatever the pings say.
    fn dropped(&mut self, offered: u64, written: u64, now: Instant) -> Option<u32> {
        self.report(None, 0.3, offered, written, now)
    }

    fn report(&mut self, rtt: Option<Duration>, loss: f32, offered: u64, written: u64, now: Instant) -> Option<u32> {
        self.reckoned = Some(now);
        match self.taken {
            Some((was, at)) if now.duration_since(at) >= Duration::from_millis(500) => {
                let rate = written.saturating_sub(was) as f64 * 8.0 / now.duration_since(at).as_secs_f64();
                self.taking = if self.taking == 0.0 { rate } else { (self.taking + rate) / 2.0 };
                self.taken = Some((written, now));
            }
            None => self.taken = Some((written, now)),
            _ => {}
        }
        let before = self.adapt.bitrate(NO_LIMIT);
        let report = periscope_stream::adapt::Report { bytes: offered, packets: offered / 1200, nacks: 0, rtt, loss: Some(loss) };
        self.adapt.report(report, now, NO_LIMIT);
        // Lowered: the browser is behind, so what its WebSocket has been
        // taking is all its link carries. A bit under that, to catch up.
        if self.adapt.bitrate(NO_LIMIT) < before && self.taking > 0.0 {
            self.adapt.hold_to((self.taking * 0.85) as i64);
        }
        let limit = self.adapt.bitrate(NO_LIMIT);
        let tell = if limit >= NO_LIMIT { 0 } else { (limit / 1000) as u32 };
        (tell != self.told).then(|| {
            self.told = tell;
            tell
        })
    }
}

/// Messages queued toward the browser (data channels and state) before the
/// server stops reading more from the computer: backpressure, so a download
/// to a slow browser doesn't pile up in the server's memory.
const TO_BROWSER: usize = 1024;

/// Browser messages held before the server stops reading the WebSocket, so a
/// browser sending faster than the computer takes (an upload) feels it in its
/// own send buffer rather than the server's memory.
const FROM_BROWSER: usize = 256;

/// No ping from the browser for this long: it's gone (a tab closed without a
/// clean close, a network dropped), and the session with it.
const BROWSER_SILENT: Duration = Duration::from_secs(30);

/// The computer gone (ICE disconnected) this long with nothing back: over.
const COMPUTER_GONE: Duration = Duration::from_secs(60);

/// A browser keeps one server-side certificate for a while, by the id it
/// sends ([run]'s `client`): reconnects are the same device to the computer,
/// so quick re-entry and Remember This Browser work. Pruned on use.
static IDENTITIES: std::sync::Mutex<Option<HashMap<String, (String, Instant)>>> = std::sync::Mutex::new(None);
const IDENTITY_KEPT: Duration = Duration::from_secs(3600);

fn cached_identity(key: &str) -> periscope_stream::identity::Identity {
    use periscope_stream::identity::Identity;
    let mut guard = IDENTITIES.lock().unwrap();
    let map = guard.get_or_insert_with(HashMap::new);
    map.retain(|_, (_, at)| at.elapsed() < IDENTITY_KEPT);
    if let Some((text, at)) = map.get_mut(key)
        && let Some(id) = Identity::from_text(text)
    {
        *at = Instant::now();
        return id;
    }
    let id = Identity::generate().expect("a certificate");
    map.insert(key.to_owned(), (id.to_text(), Instant::now()));
    id
}

/// A browser's message to the session, in order.
enum In {
    Data { id: u16, binary: bool, data: Vec<u8> },
    Open { id: u16, config: ChannelConfig },
    Close(u16),
    Key,
    /// A ping's round trip as the browser measured it, in milliseconds.
    RoundTrip(u64),
}

/// A computer the person may connect to, by its id.
pub async fn device(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    Query(invited): Query<crate::helper_invite::Invited>,
    headers: HeaderMap,
    ip: ClientIp,
    ws: WebSocketUpgrade,
) -> Response {
    if let Err(e) = crate::gateway::same_origin(&headers) {
        return e.into_response();
    }
    let (name, ask, rights, join, invite) = match crate::helper_invite::reach(&app, &user, id, &invited) {
        Ok(found) => found,
        Err(e) => return e.into_response(),
    };
    let a = app.clone();
    let signed_in = Some(crate::signed_in::hash_of(&headers));
    upgrade(ws, app, format!("d{id}"), signed_in, move |offer, viewer| async move {
        let by = crate::connect::label_with(viewer.as_deref(), &user.name);
        crate::connect::invite_claimed(&a, &user, id, &name, invite, &by, &ip)?;
        // Recorded, or meant to be and its agent can't (as connect.rs says).
        let recorded = crate::recordings::verdict(&a, id);
        let answer = crate::connect::open_session(&a, &headers, &ip, id, &name, Actor::User(&user), by.clone(), ask, join, rights, offer, || {}).await?;
        if recorded == Some("older") {
            crate::recordings::missed(&a, id, &name, &by, &ip);
        }
        Ok((answer, recorded.filter(|r| *r == "on" || rights & 64 != 0)))
    })
}

/// A share link's guest.
pub async fn share(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    ip: ClientIp,
    Path(token): Path<String>,
    Query(visit): Query<crate::share::Visit>,
    ws: WebSocketUpgrade,
) -> Response {
    if let Err(e) = crate::gateway::same_origin(&headers) {
        return e.into_response();
    }
    if let Err(e) = app.limits.check(&ip, crate::guard::Guess::Code) {
        return e.into_response();
    }
    let a = app.clone();
    let scope = format!("s{token}");
    let visit = visit.visit;
    upgrade(ws, app, scope, None, move |offer, viewer| async move { crate::share::bridged(&a, &headers, &ip, &token, &visit, offer, viewer).await.map(|answer| (answer, None)) })
}

/// [signed_in]: the sign-in it's made from (a person's; a share link's
/// guest has none): ended, so is the session.
fn upgrade<F, Fut>(ws: WebSocketUpgrade, app: Arc<App>, scope: String, signed_in: Option<String>, start: F) -> Response
where
    F: FnOnce(String, Option<String>) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = Result<(String, Option<&'static str>), ApiError>> + Send,
{
    // Room for a file's chunk on a data channel.
    ws.max_message_size(1 << 20).on_upgrade(move |socket| async move {
        if let Err(e) = run(app, socket, scope, signed_in, start).await {
            crate::log_line!("bridge: {e:#}");
        }
    })
}

async fn run<F, Fut>(app: Arc<App>, mut ws: WebSocket, scope: String, signed_in: Option<String>, start: F) -> anyhow::Result<()>
where
    F: FnOnce(String, Option<String>) -> Fut,
    Fut: std::future::Future<Output = Result<(String, Option<&'static str>), ApiError>>,
{
    let first = tokio::time::timeout(Duration::from_secs(15), ws.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let hello: Value = serde_json::from_str(&text).unwrap_or_default();
    if hello["t"] != "start" {
        return Ok(());
    }
    let Some(relay) = app.relay.clone() else {
        say(&mut ws, json!({ "t": "error", "message": "This server has no relay to reach the computer through.", "final": true })).await;
        return Ok(());
    };
    let viewer = hello["viewer"].as_str().map(str::to_owned);
    let h265 = hello["h265"].as_bool().unwrap_or(false);
    // The same certificate for this browser across reconnects, so the
    // computer sees one device (its id is its own, not a secret).
    let client = hello["client"].as_str().filter(|c| c.len() <= 64 && c.chars().all(|ch| ch.is_ascii_alphanumeric() || ch == '-'));
    let identity = client.map(|c| cached_identity(&format!("{scope}:{c}")));

    // The session's own end, on this machine: it reaches the computer
    // through the relay on loopback, whichever way the computer reaches the
    // relay (UDP, or its own WebSocket).
    let mut peer = periscope_stream::peer::Peer::viewer("127.0.0.1", identity.as_ref(), h265)?;
    let mut api = peer.rtc.sdp_api();
    let video = api.add_media(MediaKind::Video, Direction::RecvOnly, None, None, None);
    let sound = api.add_media(MediaKind::Audio, Direction::RecvOnly, None, None, None);
    let mut channels: HashMap<u16, ChannelId> = HashMap::new();
    for c in hello["channels"].as_array().into_iter().flatten() {
        let (Some(id), Some(config)) = (c["id"].as_u64(), channel_config(c)) else { continue };
        channels.insert(id as u16, api.add_channel_with_config(config));
    }
    let (offer, pending) = api.apply().ok_or_else(|| anyhow::anyhow!("no offer"))?;
    let offer = offer.to_sdp_string();

    // Whether the session is recorded (Record Sessions): "on", or "older"
    // to whoever manages the computer, as connect.rs's header says it.
    let (answer, recording) = match start(offer.clone(), viewer).await {
        Ok(got) => got,
        Err(ApiError(status, message)) => {
            // Signed out, not theirs, a link that's gone: not worth trying again.
            let last = matches!(status.as_u16(), 401 | 403 | 404 | 410);
            say(&mut ws, json!({ "t": "error", "message": message, "final": last })).await;
            return Ok(());
        }
    };
    let here: SocketAddr = format!("127.0.0.1:{}", relay.port).parse()?;
    let local = crate::relay::with_relays(&answer, &[here], true);
    let local: String = local.lines().filter(|l| !l.starts_with("a=x-periscope-relay:")).map(|l| format!("{l}\r\n")).collect();
    peer.rtc.sdp_api().accept_answer(pending, str0m::change::SdpAnswer::from_sdp_string(&local)?)?;
    say(&mut ws, json!({ "t": "sdp", "offer": offer, "answer": answer, "recording": recording })).await;

    let waker = peer.waker()?;
    // Bounded both ways: the server never holds more than this for a browser
    // that's fallen behind (what it can't take is lost for media, waited on
    // for the reliable channels).
    let (to_session, from_ws) = tokio::sync::mpsc::channel::<In>(FROM_BROWSER);
    let (control, mut control_rx) = tokio::sync::mpsc::channel::<Message>(TO_BROWSER);
    let (media, mut media_rx) = tokio::sync::mpsc::channel::<Message>(MEDIA_QUEUE);
    // How long since anything came from the computer, in milliseconds, for
    // the browser's pongs: its viewer can't see the packets itself, and goes
    // by this to tell a late report from a computer that's gone.
    let quiet = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let session_quiet = quiet.clone();
    // Bytes gone into the browser's WebSocket.
    let written = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let session_written = written.clone();
    let count = |m: &Message| {
        if let Message::Binary(b) = m {
            written.fetch_add(b.len() as u64, std::sync::atomic::Ordering::Relaxed);
        }
    };
    let session = tokio::task::spawn_blocking(move || {
        let said = control.clone();
        let mut from_ws = from_ws;
        let mut s = Session { peer: Some(peer), video: Some(video), sound: Some(sound), channels, control: Some(control), media: Some(media), quiet: session_quiet, written: session_written };
        if let Err(e) = s.run(&mut from_ws) {
            crate::log_line!("bridge: the session ended: {e:#}");
        }
        let _ = said.try_send(Message::Text(json!({ "t": "state", "state": "failed" }).to_string().into()));
    });

    let mut last_ping = Instant::now();
    let mut idle = tokio::time::interval(Duration::from_secs(5));
    let gone = crate::signed_in::until_gone(app.clone(), signed_in);
    tokio::pin!(gone);
    loop {
        tokio::select! {
            biased;
            _ = &mut gone => {
                say(&mut ws, json!({ "t": "error", "message": crate::signed_in::GONE, "final": true })).await;
                break;
            }
            out = control_rx.recv() => match out {
                Some(m) => { count(&m); if ws.send(m).await.is_err() { break; } }
                None => break,
            },
            // Only read the browser while there's room to hand it on, so its
            // own send buffer fills first (its upload feels the backpressure).
            got = ws.recv(), if to_session.capacity() > 0 => match got {
                Some(Ok(m)) => {
                    match parse(m) {
                        Some(Parsed::In(i)) => { if to_session.try_send(i).is_err() { break; } waker.wake(); }
                        Some(Parsed::Ping(at, rtt)) => {
                            last_ping = Instant::now();
                            // The round trip its last ping took: how far behind
                            // the browser is. Missed when there's no room: the
                            // next says as much.
                            if let Some(rtt) = rtt {
                                let _ = to_session.try_send(In::RoundTrip(rtt));
                                waker.wake();
                            }
                            let quiet = quiet.load(std::sync::atomic::Ordering::Relaxed);
                            let _ = ws.send(Message::Text(json!({ "t": "pong", "at": at, "quiet": quiet }).to_string().into())).await;
                        }
                        Some(Parsed::Closed) => break,
                        None => {}
                    }
                }
                _ => break,
            },
            out = media_rx.recv() => match out {
                Some(m) => { count(&m); if ws.send(m).await.is_err() { break; } }
                None => break,
            },
            _ = idle.tick() => {
                if last_ping.elapsed() > BROWSER_SILENT {
                    break;
                }
            },
        }
    }
    // The browser's gone: so is the session (its loop sees the channel close).
    drop(to_session);
    waker.wake();
    let _ = session.await;
    Ok(())
}

enum Parsed {
    In(In),
    /// What to answer with, and the round trip the last one took (ms).
    Ping(Value, Option<u64>),
    Closed,
}

fn parse(m: Message) -> Option<Parsed> {
    match m {
        Message::Binary(b) if b.len() >= 4 && b[0] == b'D' => Some(Parsed::In(In::Data { id: u16::from_be_bytes([b[1], b[2]]), binary: b[3] == 1, data: b[4..].to_vec() })),
        Message::Text(t) => {
            let v: Value = serde_json::from_str(&t).ok()?;
            match v["t"].as_str()? {
                "open" => Some(Parsed::In(In::Open { id: v["id"].as_u64()? as u16, config: channel_config(&v)? })),
                "close" => Some(Parsed::In(In::Close(v["id"].as_u64()? as u16))),
                "key" => Some(Parsed::In(In::Key)),
                "ping" => Some(Parsed::Ping(v["at"].clone(), v["rtt"].as_u64().filter(|ms| *ms < 600_000))),
                _ => None,
            }
        }
        Message::Close(_) => Some(Parsed::Closed),
        _ => None,
    }
}

/// A data channel as the browser asked for it.
fn channel_config(c: &Value) -> Option<ChannelConfig> {
    Some(ChannelConfig {
        label: c["label"].as_str()?.chars().take(200).collect(),
        ordered: c["ordered"].as_bool().unwrap_or(true),
        reliability: match c["maxRetransmits"].as_u64() {
            Some(n) => Reliability::MaxRetransmits { retransmits: n.min(u64::from(u16::MAX)) as u16 },
            None => Reliability::Reliable,
        },
        ..Default::default()
    })
}

async fn say(ws: &mut WebSocket, v: Value) {
    let _ = ws.send(Message::Text(v.to_string().into())).await;
}

/// The server's end of a bridged session.
#[derive(Default)]
struct Session {
    peer: Option<periscope_stream::peer::Peer>,
    video: Option<Mid>,
    sound: Option<Mid>,
    channels: HashMap<u16, ChannelId>,
    control: Option<tokio::sync::mpsc::Sender<Message>>,
    media: Option<tokio::sync::mpsc::Sender<Message>>,
    /// Milliseconds since anything came from the computer.
    quiet: Arc<std::sync::atomic::AtomicU64>,
    /// Bytes gone into the browser's WebSocket so far.
    written: Arc<std::sync::atomic::AtomicU64>,
}

impl Session {
    fn run(&mut self, from_ws: &mut Receiver<In>) -> anyhow::Result<()> {
        let mut peer = self.peer.take().ok_or_else(|| anyhow::anyhow!("no peer"))?;
        let control = self.control.clone().ok_or_else(|| anyhow::anyhow!("no way out"))?;
        let media = self.media.clone().ok_or_else(|| anyhow::anyhow!("no way out"))?;
        let (video, sound) = (self.video, self.sound);
        // Waits for room toward the browser (backpressure); false once the
        // browser is gone, which ends the session.
        let text = |v: Value| control.blocking_send(Message::Text(v.to_string().into())).is_ok();
        let mut by_cid: HashMap<ChannelId, u16> = self.channels.iter().map(|(b, c)| (*c, *b)).collect();
        // An upload the computer's channel had no room for yet: held, and
        // nothing more is read from the browser until it goes.
        let mut pending: Option<(ChannelId, bool, Vec<u8>)> = None;
        let mut owe_key = true;
        let mut asked_key: Option<Instant> = None;
        let mut dropping = false;
        let mut gone_since: Option<Instant> = None;
        // Frames a second: what the browser wants, and the most its link
        // takes (raised again while nothing's dropped).
        let mut wanted: Option<u32> = None;
        let mut cap: Option<u32> = None;
        let mut capped_at = Instant::now();
        let mut last_drop: Option<Instant> = None;
        let mut input: Option<ChannelId> = None;
        let mut link = Link::new(Instant::now());
        let written = self.written.clone();
        let written = move || written.load(std::sync::atomic::Ordering::Relaxed);
        // Bytes of picture and sound come from the computer for the browser.
        let mut offered = 0u64;
        let started = Instant::now();
        let mut connected = false;
        loop {
            // An upload that didn't fit the computer's channel last time: tried
            // again first; while it waits, no more is taken from the browser,
            // so nothing is lost and the browser's own buffer fills.
            if let Some((cid, binary, data)) = pending.take()
                && let Some(mut ch) = peer.rtc.channel(cid)
                && !matches!(ch.write(binary, &data), Ok(true))
            {
                pending = Some((cid, binary, data));
            }
            while pending.is_none() {
                match from_ws.try_recv() {
                    Ok(In::Data { id, binary, data }) => {
                        let Some(&cid) = self.channels.get(&id) else { continue };
                        // The frame rate the browser wants, held to what its
                        // link takes; and no limit of its own making.
                        let data = match (binary, std::str::from_utf8(&data)) {
                            (false, Ok(said)) if input.is_none_or(|i| i == cid) => match from_browser(said, &mut wanted, cap) {
                                Some(kept) => kept.into_bytes(),
                                None => continue,
                            },
                            _ => data,
                        };
                        if let Some(mut ch) = peer.rtc.channel(cid) {
                            // No room in its send buffer: held, tried again next round.
                            if matches!(ch.write(binary, &data), Ok(false)) {
                                pending = Some((cid, binary, data));
                            }
                        }
                    }
                    Ok(In::Open { id, config }) => {
                        let cid = peer.rtc.direct_api().create_data_channel(config);
                        self.channels.insert(id, cid);
                        by_cid.insert(cid, id);
                    }
                    Ok(In::Close(id)) => {
                        if let Some(cid) = self.channels.remove(&id) {
                            by_cid.remove(&cid);
                            peer.rtc.direct_api().close_data_channel(cid);
                        }
                    }
                    Ok(In::Key) => owe_key = true,
                    Ok(In::RoundTrip(ms)) => {
                        if let Some(kbit) = link.round_trip(Duration::from_millis(ms), offered, written(), Instant::now()) {
                            send_bitrate(&mut peer, input, kbit);
                        }
                    }
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => return Ok(()),
                }
            }
            if !connected && started.elapsed() > Duration::from_secs(30) {
                anyhow::bail!("the computer was never reached");
            }
            if gone_since.is_some_and(|t| t.elapsed() > COMPUTER_GONE) {
                anyhow::bail!("the computer dropped off");
            }
            let events = peer.step(Instant::now() + Duration::from_millis(20))?;
            self.quiet.store(peer.silent_for().as_millis() as u64, std::sync::atomic::Ordering::Relaxed);
            for e in events {
                match e {
                    Event::Connected => {
                        connected = true;
                        gone_since = None;
                        text(json!({ "t": "state", "state": "connected" }));
                    }
                    Event::IceConnectionStateChange(IceConnectionState::Disconnected) if connected => {
                        gone_since = Some(Instant::now());
                        text(json!({ "t": "state", "state": "disconnected" }));
                    }
                    Event::IceConnectionStateChange(IceConnectionState::Connected | IceConnectionState::Completed) if connected => {
                        gone_since = None;
                        text(json!({ "t": "state", "state": "connected" }));
                    }
                    Event::ChannelOpen(cid, label) => {
                        if label.starts_with("input") {
                            input = Some(cid);
                            // A limit reckoned before there was a way to say it.
                            if link.told != 0 {
                                send_bitrate(&mut peer, input, link.told);
                            }
                        }
                        if let Some(id) = by_cid.get(&cid) {
                            text(json!({ "t": "open", "id": id }));
                        }
                    }
                    Event::ChannelClose(cid) => {
                        if let Some(id) = by_cid.remove(&cid) {
                            self.channels.remove(&id);
                            text(json!({ "t": "close", "id": id }));
                        }
                    }
                    Event::ChannelData(d) => {
                        let Some(id) = by_cid.get(&d.id) else { continue };
                        let data = if !d.binary && Some(d.id) == input { relabel_path(&d.data) } else { d.data };
                        let mut out = Vec::with_capacity(4 + data.len());
                        out.push(b'D');
                        out.extend_from_slice(&id.to_be_bytes());
                        out.push(u8::from(d.binary));
                        out.extend_from_slice(&data);
                        // Waits for room toward the browser: the computer's
                        // reliable channels (files, clipboard) are never dropped.
                        if control.blocking_send(Message::Binary(out.into())).is_err() {
                            return Ok(());
                        }
                    }
                    Event::MediaData(m) if Some(m.mid) == video => {
                        offered += m.data.len() as u64;
                        let h265 = m.params.spec().codec == str0m::format::Codec::H265;
                        let key = periscope_stream::starts_fresh(&m.data, h265);
                        if !m.contiguous {
                            owe_key = true;
                        }
                        // Waiting for a keyframe after a drop: nothing else decodes.
                        if dropping && !key {
                            continue;
                        }
                        let mut out = Vec::with_capacity(10 + m.data.len());
                        out.push(b'V');
                        out.push(u8::from(key) | (u8::from(h265) << 1));
                        out.extend_from_slice(&m.time.as_micros().to_be_bytes());
                        out.extend_from_slice(&m.data);
                        match media.try_send(Message::Binary(out.into())) {
                            Ok(()) => dropping = false,
                            Err(tokio::sync::mpsc::error::TrySendError::Full(_)) => {
                                // The browser's link is behind: a fresh start
                                // when it catches up, and fewer frames a second.
                                dropping = true;
                                owe_key = true;
                                last_drop = Some(Instant::now());
                                if let Some(kbit) = link.dropped(offered, written(), Instant::now()) {
                                    send_bitrate(&mut peer, input, kbit);
                                }
                                if capped_at.elapsed() > Duration::from_secs(2) {
                                    let now = cap.or(wanted).unwrap_or(60);
                                    cap = Some((now / 2).max(SLOWEST));
                                    capped_at = Instant::now();
                                    send_rate(&mut peer, input, wanted, cap);
                                }
                            }
                            Err(_) => return Ok(()),
                        }
                    }
                    Event::MediaData(m) if Some(m.mid) == sound => {
                        let mut out = Vec::with_capacity(9 + m.data.len());
                        out.push(b'A');
                        out.extend_from_slice(&m.time.as_micros().to_be_bytes());
                        out.extend_from_slice(&m.data);
                        // Sound with no room is lost, as on a network.
                        let _ = media.try_send(Message::Binary(out.into()));
                    }
                    _ => {}
                }
            }
            if let Some(kbit) = link.tick(offered, written(), Instant::now()) {
                send_bitrate(&mut peer, input, kbit);
            }
            // Room again for a while: back up toward what the browser wants.
            if let (Some(c), Some(w)) = (cap, wanted)
                && c < w
                && last_drop.is_none_or(|d| d.elapsed() > Duration::from_secs(5))
                && capped_at.elapsed() > Duration::from_secs(5)
            {
                cap = Some((c * 3 / 2).min(w));
                capped_at = Instant::now();
                send_rate(&mut peer, input, wanted, cap);
            }
            if owe_key
                && key_due(asked_key.map(|t| t.elapsed()), last_drop.map(|t| t.elapsed()), media.capacity())
                && let Some(mid) = video
                && let Some(mut writer) = peer.rtc.writer(mid)
            {
                let _ = writer.request_keyframe(None, KeyframeRequestKind::Pli);
                asked_key = Some(Instant::now());
                owe_key = false;
            }
        }
    }
}

/// Asks the computer for the frame rate the browser wants, held to [cap].
fn send_rate(peer: &mut periscope_stream::peer::Peer, input: Option<ChannelId>, wanted: Option<u32>, cap: Option<u32>) {
    let Some(rate) = wanted.or(cap).map(|w| cap.map_or(w, |c| c.min(w))) else { return };
    if let Some(cid) = input
        && let Some(mut ch) = peer.rtc.channel(cid)
    {
        let _ = ch.write(false, format!("r {rate}").as_bytes());
    }
}

/// A text message from the browser for the computer's input channel, as
/// it's passed on: the frame rate it wants ("r") held to [cap] and noted in
/// [wanted]; and without any limit on the bitrate ("Q"), which is this
/// server's to say, not a page's. None when nothing is left to pass on.
fn from_browser(said: &str, wanted: &mut Option<u32>, cap: Option<u32>) -> Option<String> {
    let kept: Vec<String> = said
        .split('\n')
        .filter(|line| line.split_ascii_whitespace().next() != Some("Q"))
        .map(|line| match line.strip_prefix("r ").and_then(|r| r.trim().parse::<u32>().ok()) {
            Some(rate) => {
                *wanted = Some(rate);
                format!("r {}", cap.map_or(rate, |c| c.min(rate)))
            }
            None => line.to_owned(),
        })
        .collect();
    (!kept.is_empty()).then(|| kept.join("\n"))
}

/// Tells the computer the most the browser's link takes ([kbit], 0 for no
/// limit). An agent from before this was a thing takes no notice.
fn send_bitrate(peer: &mut periscope_stream::peer::Peer, input: Option<ChannelId>, kbit: u32) {
    crate::log_line!("bridge: the browser's link takes {}", if kbit == 0 { "all there is again".to_owned() } else { format!("{kbit} kbit/s") });
    if let Some(cid) = input
        && let Some(mut ch) = peer.rtc.channel(cid)
    {
        let _ = ch.write(false, format!("Q {kbit}").as_bytes());
    }
}

/// The computer's reports ("q {json}") with the way through as the browser
/// is reached, over HTTPS through this server, rather than the server's own.
fn relabel_path(data: &[u8]) -> Vec<u8> {
    let Ok(text) = std::str::from_utf8(data) else { return data.to_vec() };
    if !text.contains("\"path\"") {
        return data.to_vec();
    }
    text.split('\n')
        .map(|line| match line.strip_prefix("q ").and_then(|j| serde_json::from_str::<Value>(j).ok()) {
            Some(mut q) => {
                q["path"] = json!("relay-web");
                format!("q {q}")
            }
            None => line.to_owned(),
        })
        .collect::<Vec<_>>()
        .join("\n")
        .into_bytes()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_browser_keeps_one_certificate() {
        // The same id (one browser) gets the same cert across reconnects, so
        // the computer sees one device; a different id (or scope) a new one.
        let a = cached_identity("d5:browserA").fingerprint();
        assert_eq!(a, cached_identity("d5:browserA").fingerprint());
        assert_ne!(a, cached_identity("d5:browserB").fingerprint());
        assert_ne!(a, cached_identity("d9:browserA").fingerprint());
    }

    #[test]
    fn a_browser_behind_isnt_sent_keyframe_after_keyframe() {
        let ms = Duration::from_millis;
        // As a rule: one owed is asked for, a few a second at most.
        assert!(key_due(None, None, MEDIA_QUEUE));
        assert!(!key_due(Some(ms(200)), None, MEDIA_QUEUE));
        assert!(key_due(Some(ms(400)), None, MEDIA_QUEUE));
        // Frames just dropped: not while there's no room for one, and one
        // every two seconds at most.
        assert!(!key_due(Some(ms(400)), Some(ms(100)), 3));
        assert!(!key_due(Some(ms(400)), Some(ms(100)), MEDIA_QUEUE));
        assert!(!key_due(Some(ms(1900)), Some(ms(1900)), MEDIA_QUEUE));
        assert!(key_due(Some(ms(2100)), Some(ms(100)), MEDIA_QUEUE));
        // Long since anything was dropped: as ever.
        assert!(key_due(Some(ms(400)), Some(ms(6000)), 3));
    }

    #[test]
    fn a_slow_browser_link_is_told_to_the_computer() {
        // 10 Mbit/s of picture for a browser on a 3 Mbit/s link: nothing is
        // lost (it's TCP), every ping takes longer than the last, and the
        // WebSocket takes no more than the link does once its buffers are
        // full; past three seconds' worth queued, frames have no room.
        const LINK: f64 = 3_000_000.0;
        let mut now = Instant::now();
        let mut link = Link::new(now);
        let (mut offered, mut written, mut queue, mut rate) = (0u64, 0u64, 0.0f64, 10_000_000.0f64);
        let mut told = Vec::new();
        let mut second = |link: &mut Link, rate: &mut f64, link_rate: f64, told: &mut Vec<(u32, u64)>| {
            now += Duration::from_millis(500);
            offered += *rate as u64 / 8;
            queue = (queue + *rate - link_rate).max(0.0);
            let over = (queue - 3.0 * link_rate).max(0.0);
            queue -= over;
            // Half a second of buffers between the server and the link.
            written = offered - ((queue + over - link_rate / 2.0).max(0.0) as u64 / 8).min(offered);
            let mut tell = None;
            if over > 0.0 {
                tell = link.dropped(offered, written, now);
            }
            now += Duration::from_millis(500);
            let rtt = 40 + (queue / link_rate * 1000.0) as u64;
            tell = link.round_trip(Duration::from_millis(rtt), offered, written, now).or(tell);
            if let Some(kbit) = tell {
                told.push((kbit, rtt));
                // The computer does as told (0: all it wants again).
                *rate = if kbit == 0 { 10_000_000.0 } else { f64::from(kbit) * 1000.0 };
            }
            queue
        };
        for _ in 0..3 {
            second(&mut link, &mut rate, 100_000_000.0, &mut told);
        }
        assert!(told.is_empty(), "{told:?}");
        let mut queue = 0.0;
        for s in 0..40 {
            queue = second(&mut link, &mut rate, LINK, &mut told);
            if s == 5 {
                // Told within seconds, and no more than the link carries.
                assert!(!told.is_empty() && rate <= LINK, "{rate} {told:?}");
            }
        }
        assert!((1_500_000.0..=3_800_000.0).contains(&rate), "{rate} {told:?}");
        assert!(queue < 2_000_000.0, "{queue} {told:?}");

        // The link opens up (the phone back on Wi-Fi): the limit comes off.
        for _ in 0..120 {
            second(&mut link, &mut rate, 100_000_000.0, &mut told);
        }
        assert_eq!((link.told, rate), (0, 10_000_000.0));

        // A browser that sends no round trips (a page from before it did):
        // frames with no room still bring the limit down, to what its
        // WebSocket took.
        let mut link = Link::new(now);
        let mut at = now;
        let mut kbit = None;
        let (mut offered, mut written) = (0u64, 0u64);
        for _ in 0..4 {
            at += Duration::from_secs(1);
            offered += 8_000_000 / 8;
            written += 2_000_000 / 8;
            kbit = link.dropped(offered, written, at).or(kbit);
        }
        let low = kbit.expect("a limit");
        assert!((1_000..=2_000).contains(&low), "{low}");
        // And with room again (the session loop looks in many times a
        // second), it comes off by itself, step by step.
        let mut rate = f64::from(low) * 1000.0;
        let mut told = vec![low];
        for _ in 0..(240 * 20) {
            at += Duration::from_millis(50);
            offered += (rate / 20.0) as u64 / 8;
            written = offered;
            if let Some(kbit) = link.tick(offered, written, at) {
                told.push(kbit);
                rate = if kbit == 0 { 8_000_000.0 } else { f64::from(kbit) * 1000.0 };
            }
        }
        assert!(told.windows(2).all(|w| w[1] == 0 || w[1] > w[0]), "{told:?}");
        assert!(rate >= 8_000_000.0, "{told:?}");
    }

    #[test]
    fn a_slow_uplink_at_the_browser_is_told_too() {
        // 900 kbit/s of picture for a browser on a 600 kbit/s link: under
        // a megabit, and still more than it takes.
        const LINK: f64 = 600_000.0;
        let mut now = Instant::now();
        let mut link = Link::new(now);
        let (mut offered, mut rate, mut queue) = (0u64, 900_000.0f64, 0.0f64);
        for s in 0..45 {
            now += Duration::from_secs(1);
            offered += rate as u64 / 8;
            let link_rate = if s < 3 { 100_000_000.0 } else { LINK };
            queue = (queue + rate - link_rate).max(0.0);
            let written = offered - (queue as u64 / 8).min(offered);
            let rtt = 40 + (queue / LINK * 1000.0) as u64;
            if let Some(kbit) = link.round_trip(Duration::from_millis(rtt), offered, written, now) {
                rate = if kbit == 0 { 900_000.0 } else { (f64::from(kbit) * 1000.0).min(900_000.0) };
            }
        }
        assert!((300..=650).contains(&link.told), "{}", link.told);
        assert!(queue < 400_000.0, "{queue}");
    }

    #[test]
    fn a_page_cant_set_the_limit_itself() {
        let mut wanted = None;
        assert_eq!(from_browser("Q 50", &mut wanted, None), None);
        assert_eq!(from_browser("m 0.5 0.5\nQ 300\nr 60", &mut wanted, Some(30)).as_deref(), Some("m 0.5 0.5\nr 30"));
        assert_eq!(wanted, Some(60));
        assert_eq!(from_browser("k 81 1", &mut wanted, None).as_deref(), Some("k 81 1"));
    }

    #[test]
    fn the_way_through_is_the_browsers() {
        let out = relabel_path(b"q {\"path\":\"relay\",\"rtt\":12}\nM 0 0 1920 1080");
        let text = String::from_utf8(out).unwrap();
        let (q, rest) = text.split_once('\n').unwrap();
        let q: Value = serde_json::from_str(q.strip_prefix("q ").unwrap()).unwrap();
        assert_eq!((q["path"].as_str(), q["rtt"].as_u64(), rest), (Some("relay-web"), Some(12), "M 0 0 1920 1080"));
        assert_eq!(relabel_path(b"h ok"), b"h ok");
    }

    #[test]
    fn a_browsers_channels_are_kept_as_asked() {
        let input = channel_config(&json!({ "label": "input?o=1" })).unwrap();
        assert_eq!((input.label.as_str(), input.ordered, input.reliability), ("input?o=1", true, Reliability::Reliable));
        let moves = channel_config(&json!({ "label": "moves", "ordered": false, "maxRetransmits": 0 })).unwrap();
        assert_eq!((moves.ordered, moves.reliability), (false, Reliability::MaxRetransmits { retransmits: 0 }));
        assert!(channel_config(&json!({})).is_none());
    }

    #[test]
    fn a_browsers_messages_are_read() {
        let Some(Parsed::In(In::Data { id, binary, data })) = parse(Message::Binary(vec![b'D', 0, 3, 1, 9, 8].into())) else { panic!() };
        assert_eq!((id, binary, data), (3, true, vec![9, 8]));
        assert!(matches!(parse(Message::Text(r#"{"t":"key"}"#.into())), Some(Parsed::In(In::Key))));
        assert!(matches!(parse(Message::Text(r#"{"t":"open","id":2,"label":"files"}"#.into())), Some(Parsed::In(In::Open { id: 2, .. }))));
        assert!(parse(Message::Binary(vec![b'D', 0].into())).is_none());
    }
}
