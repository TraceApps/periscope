//! Screen capture on Linux: the desktop's ScreenCast portal (KDE, GNOME and
//! the rest) asks once which screen to share, then PipeWire delivers each
//! frame as the screen changes. The answer is kept (a restore token), so
//! the question isn't asked again.
//!
//! With input, it's the Remote Desktop portal instead, which shares the
//! screen and takes pointer and keyboard events for it, asked about once
//! the same way.
//!
//! Frames are copied out of shared memory for now; taking them as DMA-BUFs
//! straight into the encoder, with no copy, comes later.

use std::os::fd::OwnedFd;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use ashpd::desktop::screencast::{
    CursorMode, OpenPipeWireRemoteOptions, Screencast, SelectSourcesOptions, SourceType,
    StartCastOptions,
};
use ashpd::desktop::remote_desktop::{
    Axis, DeviceType, KeyState, RemoteDesktop, SelectDevicesOptions, StartOptions,
};
use ashpd::desktop::{CreateSessionOptions, PersistMode};

use periscope_stream::wire::InputEvent;
use pipewire as pw;
use pw::spa;

/// One captured frame: BGRx, [stride] bytes a row, or on the GPU.
pub struct Frame {
    /// The pixels, when they came through shared memory; empty for [gpu].
    pub data: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub stride: i32,
    /// When PipeWire handed it over.
    pub captured: Instant,
    /// The picture as GPU surfaces (already NV12), each placed within
    /// [width] × [height]: one for a monitor, several for every monitor at
    /// once. None when the frame came through shared memory.
    pub gpu: Option<Vec<crate::gpu::Placed>>,
}

/// A capture's GPU side, on the PipeWire thread: the video processor, the
/// surfaces frames are converted into, and the compositor's buffers as
/// imported (it reuses a few, so each is imported once).
struct GpuCapture {
    gpu: &'static crate::gpu::Gpu,
    vpp: crate::gpu::Vpp,
    pool: Option<crate::gpu::Pool>,
    imports: std::collections::HashMap<(i64, u32, u32), crate::va::VASurfaceID>,
}

impl GpuCapture {
    fn new(gpu: &'static crate::gpu::Gpu) -> Result<Self> {
        Ok(Self {
            gpu,
            vpp: crate::gpu::Vpp::new(gpu)?,
            pool: None,
            imports: Default::default(),
        })
    }

    /// Converts the compositor's buffer to an NV12 surface of our own, and
    /// waits for the GPU, so the buffer can go back at once.
    fn frame(
        &mut self,
        fd: i64,
        size: (u32, u32),
        stride: u32,
        offset: u32,
        modifier: u64,
    ) -> Result<crate::gpu::GpuFrame> {
        let key = (fd, offset, stride);
        let src = match self.imports.get(&key) {
            Some(s) => *s,
            None => {
                let s = self
                    .gpu
                    .import_bgrx(fd as i32, size.0, size.1, stride, offset, modifier)?;
                self.imports.insert(key, s);
                s
            }
        };
        if self.pool.as_ref().is_none_or(|p| (p.width, p.height) != size) {
            self.pool = Some(crate::gpu::Pool::new(self.gpu, size.0, size.1)?);
        }
        let dst = self.pool.as_ref().unwrap().get()?;
        self.vpp.blit(
            src,
            size,
            dst.surface(),
            crate::gpu::Rect {
                x: 0,
                y: 0,
                w: size.0,
                h: size.1,
            },
        )?;
        self.gpu.sync(dst.surface())?;
        Ok(dst)
    }

    /// The compositor's buffers changed: forget the imports.
    fn forget(&mut self) {
        for (_, s) in self.imports.drain() {
            self.gpu.release(s);
        }
    }
}

impl Drop for GpuCapture {
    fn drop(&mut self) {
        self.forget();
    }
}

/// A monitor's newest frame, replaced as new ones come: the encoder always
/// takes the latest and never works through a backlog.
#[derive(Default)]
pub struct Latest {
    slot: Mutex<Option<Frame>>,
    ready: Condvar,
    /// Frames PipeWire delivered since last asked, for the log.
    delivered: std::sync::atomic::AtomicU32,
    /// Buffers that only moved the pointer, since last asked.
    cursor_only: std::sync::atomic::AtomicU32,
    /// The most frames a second the desktop will send (its monitor's
    /// refresh rate); 0 until it says.
    rate: std::sync::atomic::AtomicU32,
}

/// The pointer's image, which comes as metadata beside the frames (from
/// whichever monitor it's on) rather than drawn into them, and a count that
/// goes up when it changes.
#[derive(Default)]
pub struct CursorSlot {
    cursor: Mutex<(u64, Option<periscope_stream::wire::CursorShape>)>,
    /// Where the pointer last was on its monitor, by that monitor's node,
    /// for the log.
    pub at: Mutex<Option<(u32, i32, i32)>>,
    /// Where it is as a fraction across and down its monitor (by node), and
    /// a count that goes up as it moves: a viewer whose mouse is captured
    /// draws it there.
    place: Mutex<(u64, Option<Place>)>,
}

/// The pointer on a screen: its node, and fractions across and down it.
pub type Place = (u32, f64, f64);

impl Latest {
    /// Waits up to [timeout] for a frame newer than the last one taken.
    pub fn take(&self, timeout: Duration) -> Option<Frame> {
        let guard = self.slot.lock().unwrap();
        let (mut guard, _) = self
            .ready
            .wait_timeout_while(guard, timeout, |f| f.is_none())
            .unwrap();
        guard.take()
    }

    fn put(&self, frame: Frame) {
        *self.slot.lock().unwrap() = Some(frame);
        self.delivered.fetch_add(1, Ordering::Relaxed);
        self.ready.notify_one();
    }

    /// A frame that came as a GPU buffer, counted but not yet used.
    fn count_only(&self) {
        self.delivered.fetch_add(1, Ordering::Relaxed);
    }

    fn count_cursor_only(&self) {
        self.cursor_only.fetch_add(1, Ordering::Relaxed);
    }

    /// Frames delivered since the last call.
    pub fn take_delivered(&self) -> u32 {
        self.delivered.swap(0, Ordering::Relaxed)
    }

    /// Pointer-only buffers since the last call.
    pub fn take_cursor_only(&self) -> u32 {
        self.cursor_only.swap(0, Ordering::Relaxed)
    }

    /// The monitor's frame rate, as the desktop agreed it; 0 if unknown.
    pub fn rate(&self) -> u32 {
        self.rate.load(Ordering::Relaxed)
    }
}

impl CursorSlot {
    /// The pointer's image if it changed since [seen], with its new count.
    pub fn cursor_since(&self, seen: u64) -> Option<(u64, Option<periscope_stream::wire::CursorShape>)> {
        let c = self.cursor.lock().unwrap();
        (c.0 != seen).then(|| (c.0, c.1.clone()))
    }

    /// Where the pointer is if it moved since [seen], with its new count.
    pub fn place_since(&self, seen: u64) -> Option<(u64, Option<Place>)> {
        let p = self.place.lock().unwrap();
        (p.0 != seen).then_some(*p)
    }

    fn set_place(&self, node: u32, x: f64, y: f64) {
        let mut p = self.place.lock().unwrap();
        if p.1 != Some((node, x, y)) {
            p.0 += 1;
            p.1 = Some((node, x, y));
        }
    }

    fn set_cursor(&self, shape: Option<periscope_stream::wire::CursorShape>) {
        let mut c = self.cursor.lock().unwrap();
        c.0 += 1;
        c.1 = shape;
    }
}

/// The largest pointer image asked for, each way.
const CURSOR_MAX: u32 = 256;

/// A pointer image from PipeWire's cursor metadata, as straight RGBA.
fn cursor_from_meta(cursor: &spa::buffer::meta::MetaCursor) -> Option<Option<periscope_stream::wire::CursorShape>> {
    if !cursor.is_valid() {
        return None;
    }
    // A cursor without a bitmap is a move only: the image stands.
    let bitmap = cursor.bitmap()?;
    let size = bitmap.size();
    if size.width == 0 || size.height == 0 {
        return Some(None);
    }
    let pixels = bitmap.bitmap_data()?;
    let stride = bitmap.stride().unsigned_abs() as usize;
    let (w, h) = (size.width as usize, size.height as usize);
    use spa::param::video::VideoFormat as F;
    // Where R, G, B and A sit in each pixel of this format.
    let order: [usize; 4] = match bitmap.format() {
        F::RGBA => [0, 1, 2, 3],
        F::BGRA => [2, 1, 0, 3],
        F::ARGB => [1, 2, 3, 0],
        F::ABGR => [3, 2, 1, 0],
        _ => return None,
    };
    let mut rgba = Vec::with_capacity(w * h * 4);
    for y in 0..h {
        let row = pixels.get(y * stride..y * stride + w * 4)?;
        for px in row.chunks_exact(4) {
            rgba.extend_from_slice(&[px[order[0]], px[order[1]], px[order[2]], px[order[3]]]);
        }
    }
    let hot = cursor.hotspot();
    Some(Some(periscope_stream::wire::CursorShape {
        width: w as u16,
        height: h as u16,
        hot_x: hot.x.clamp(0, w as i32 - 1) as u16,
        hot_y: hot.y.clamp(0, h as i32 - 1) as u16,
        rgba,
    }))
}

/// One monitor being captured: where it sits on the desktop (logical
/// pixels, as the portal gives them), and its frames.
#[derive(Clone)]
pub struct Monitor {
    pub node: u32,
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub latest: Arc<Latest>,
}

/// What the viewer is looking at: every monitor, or one.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum View {
    All,
    One(usize),
}

/// A running capture; each monitor's frames arrive in its [Monitor::latest]
/// until it's dropped.
pub struct Capture {
    pub monitors: Arc<Vec<Monitor>>,
    pub cursor: Arc<CursorSlot>,
    /// What the viewer is looking at, which is also what its pointer
    /// positions are fractions of.
    pub view: Arc<Mutex<View>>,
    /// Where a viewer's input goes, when the capture was started with it.
    pub input: Option<tokio::sync::mpsc::UnboundedSender<InputEvent>>,
    /// A display made for the viewer (see virtual_display.rs), shown after
    /// the monitors (View::One of the monitors' count) and never among them.
    pub virtual_display: Arc<Mutex<Option<crate::virtual_display::VirtualDisplay>>>,
    /// False once the desktop has ended the session. KDE keeps one remote
    /// session at a time, so another (krdp, say) taking over ends this one.
    alive: Arc<AtomicBool>,
    /// Stops the PipeWire streams, and ends the desktop's remote session
    /// (which KDE keeps only one of): see the Drop below.
    quit: Option<pw::channel::Sender<()>>,
    stop: Option<tokio::sync::oneshot::Sender<()>>,
    task: Option<tokio::task::JoinHandle<()>>,
    // Kept alive: the portal session ends when these go. None for the
    // remote session, which runs on the agent's one portal runtime.
    _runtime: Option<tokio::runtime::Runtime>,
    _session: Box<dyn std::any::Any>,
}

/// Letting the screen go really lets it go: the streams stop and the
/// desktop hears the session is over, rather than keeping it open for a
/// program that's done with it, which left KDE unable to start another.
impl Drop for Capture {
    fn drop(&mut self) {
        if let Some(quit) = self.quit.take() {
            let _ = quit.send(());
        }
        if let Some(stop) = self.stop.take() {
            let _ = stop.send(());
        }
        if let Some(task) = self.task.take() {
            let _ = portal_runtime()
                .block_on(async { tokio::time::timeout(Duration::from_secs(2), task).await });
        }
    }
}

impl Capture {
    /// The virtual display as a monitor, while there is one: shown alone
    /// after the monitors (View::One of their count).
    pub fn virtual_monitor(&self) -> Option<Monitor> {
        self.virtual_display.lock().unwrap().as_ref().map(|v| v.monitor.clone())
    }

    /// How many screens can be shown alone: the monitors, and the virtual
    /// display.
    pub fn screen_count(&self) -> usize {
        self.monitors.len() + usize::from(self.virtual_display.lock().unwrap().is_some())
    }

    pub fn alive(&self) -> bool {
        self.alive.load(Ordering::Relaxed)
    }
}

fn token_path(name: &str) -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(std::env::var("HOME").unwrap_or_default()).join(".config"));
    base.join("periscope-agent").join(name)
}

fn save_token(name: &str, token: &str) -> Result<()> {
    let path = token_path(name);
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    std::fs::write(path, token)?;
    Ok(())
}

/// Starts capturing each of [streams] (node, position, size) on one
/// PipeWire connection.
fn spawn_pipewire(
    fd: OwnedFd,
    streams: Vec<(u32, (i32, i32), (u32, u32))>,
) -> Result<(Arc<Vec<Monitor>>, Arc<CursorSlot>, pw::channel::Sender<()>)> {
    let monitors: Vec<Monitor> = streams
        .into_iter()
        .map(|(node, (x, y), (width, height))| Monitor {
            node,
            x,
            y,
            width,
            height,
            latest: Arc::default(),
        })
        .collect();
    let cursor = Arc::new(CursorSlot::default());
    let sinks: Vec<(u32, Arc<Latest>)> =
        monitors.iter().map(|m| (m.node, m.latest.clone())).collect();
    let cursor_sink = cursor.clone();
    let (quit, quit_rx) = pw::channel::channel::<()>();
    std::thread::Builder::new()
        .name("pipewire".into())
        .spawn(move || {
            if let Err(e) = run_pipewire(Some(fd), sinks, cursor_sink, quit_rx) {
                eprintln!("capture stopped: {e:#}");
            }
        })?;
    Ok((Arc::new(monitors), cursor, quit))
}

/// A stream's place and size, as the portal reports them.
fn placement(stream: &ashpd::desktop::screencast::Stream) -> (u32, (i32, i32), (u32, u32)) {
    let (w, h) = stream.size().unwrap_or((1920, 1080));
    (
        stream.pipe_wire_node_id(),
        stream.position().unwrap_or((0, 0)),
        (w.max(1) as u32, h.max(1) as u32),
    )
}

/// Where a pointer at [x], [y] (fractions of the view) is: which monitor's
/// stream, and where on it, in its own logical pixels.
fn locate(monitors: &[Monitor], view: View, x: f64, y: f64) -> Option<(u32, f64, f64)> {
    match view {
        View::One(i) => {
            let m = monitors.get(i)?;
            // On it, never a pixel past its edge, which the desktop refuses.
            Some((
                m.node,
                (x * f64::from(m.width)).clamp(0.0, f64::from(m.width) - 1.0),
                (y * f64::from(m.height)).clamp(0.0, f64::from(m.height) - 1.0),
            ))
        }
        View::All => {
            let (left, top, right, bottom) = bounds(monitors)?;
            let px = f64::from(left) + x * f64::from(right - left);
            let py = f64::from(top) + y * f64::from(bottom - top);
            let inside = |m: &&Monitor| {
                px >= f64::from(m.x)
                    && px < f64::from(m.x) + f64::from(m.width)
                    && py >= f64::from(m.y)
                    && py < f64::from(m.y) + f64::from(m.height)
            };
            // Between monitors (they needn't line up), the nearest one.
            let m = monitors.iter().find(inside).or_else(|| {
                monitors.iter().min_by_key(|m| {
                    let cx = f64::from(m.x) + f64::from(m.width) / 2.0;
                    let cy = f64::from(m.y) + f64::from(m.height) / 2.0;
                    ((px - cx).powi(2) + (py - cy).powi(2)) as u64
                })
            })?;
            Some((
                m.node,
                (px - f64::from(m.x)).clamp(0.0, f64::from(m.width) - 1.0),
                (py - f64::from(m.y)).clamp(0.0, f64::from(m.height) - 1.0),
            ))
        }
    }
}

/// What a viewer's input did, said every few seconds while it comes, so a
/// pointer that goes nowhere can be told from a picture that doesn't show
/// it: how many moves, and where the last went (which monitor, and where on
/// it), how many relative moves, clicks and keys.
#[derive(Default)]
struct InputTally {
    moves: u32,
    nudges: u32,
    clicks: u32,
    keys: u32,
    last: Option<(u32, f64, f64)>,
    to_virtual: bool,
    since: Option<std::time::Instant>,
}

impl InputTally {
    fn report(&mut self, monitors: &[Monitor]) {
        let since = *self.since.get_or_insert_with(std::time::Instant::now);
        if since.elapsed() < Duration::from_secs(5) {
            return;
        }
        let last = if self.to_virtual {
            ", the last to the virtual display".to_owned()
        } else {
            self.last
                .map(|(node, x, y)| {
                    let which = monitors.iter().position(|m| m.node == node).map_or(0, |i| i + 1);
                    format!(", the last to monitor {which} (node {node}) at {x:.0},{y:.0}")
                })
                .unwrap_or_default()
        };
        eprintln!(
            "input: {} pointer moves{last}; {} relative, {} clicks, {} keys",
            self.moves, self.nudges, self.clicks, self.keys
        );
        *self = Self::default();
    }
}

/// The pointer to [x], [y] (fractions) on the virtual display, when that's
/// what's shown (after the [monitors] monitors): whether it was.
fn point_virtual(
    display: &Mutex<Option<crate::virtual_display::VirtualDisplay>>,
    monitors: usize,
    view: View,
    x: f64,
    y: f64,
) -> bool {
    if view != View::One(monitors) {
        return false;
    }
    if let Some(d) = display.lock().unwrap().as_ref() {
        d.point(x, y);
    }
    true
}

/// The pointer's place on its screen ([node], fractions across and down)
/// as fractions of what the viewer sees; None when it's on a screen not
/// shown. The [monitors], then [virtual_display] alone, which isn't among
/// All. [locate] the other way.
pub fn place_in_view(
    monitors: &[Monitor],
    virtual_display: Option<&Monitor>,
    view: View,
    node: u32,
    x: f64,
    y: f64,
) -> Option<(f64, f64)> {
    match view {
        View::One(i) => (monitors.get(i).or(virtual_display.filter(|_| i == monitors.len()))?.node == node).then_some((x, y)),
        View::All => {
            let (left, top, right, bottom) = bounds(monitors)?;
            let m = monitors.iter().find(|m| m.node == node)?;
            let px = f64::from(m.x) + x * f64::from(m.width);
            let py = f64::from(m.y) + y * f64::from(m.height);
            Some((
                (px - f64::from(left)) / f64::from((right - left).max(1)),
                (py - f64::from(top)) / f64::from((bottom - top).max(1)),
            ))
        }
    }
}

/// The rectangle around every monitor: left, top, right, bottom.
pub fn bounds(monitors: &[Monitor]) -> Option<(i32, i32, i32, i32)> {
    let left = monitors.iter().map(|m| m.x).min()?;
    let top = monitors.iter().map(|m| m.y).min()?;
    let right = monitors.iter().map(|m| m.x + m.width as i32).max()?;
    let bottom = monitors.iter().map(|m| m.y + m.height as i32).max()?;
    Some((left, top, right, bottom))
}

/// The screen with control of it: frames, plus a sender for the viewer's
/// pointer and keyboard.
/// The one runtime for the desktop's portals, for as long as the agent
/// runs. The portal library keeps a single connection to the desktop,
/// which lives on the runtime it was first made on: a runtime per capture,
/// dropped when the screen was let go, took that connection with it, and
/// every request after went unanswered.
fn portal_runtime() -> &'static tokio::runtime::Runtime {
    static RUNTIME: std::sync::OnceLock<tokio::runtime::Runtime> = std::sync::OnceLock::new();
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_name("portal")
            .enable_all()
            .build()
            .expect("a runtime for the desktop's portals")
    })
}

pub fn start_remote() -> Result<Capture> {
    let runtime = portal_runtime();
    // A minute, for someone at the computer to answer if the desktop asks.
    let asked = runtime.block_on(async { tokio::time::timeout(Duration::from_secs(60), async {
        let desktop = RemoteDesktop::new().await.context("no Remote Desktop portal")?;
        let screencast = Screencast::new().await.context("no ScreenCast portal")?;
        let session = desktop.create_session(CreateSessionOptions::default()).await?;
        // A new name: the choice now is monitor by monitor, so an older
        // saved answer (one screen, or all as one) is asked again once.
        let token = std::fs::read_to_string(token_path("remote-desktop-monitors")).ok();
        desktop
            .select_devices(
                &session,
                SelectDevicesOptions::default()
                    .set_devices(DeviceType::Keyboard | DeviceType::Pointer)
                    .set_persist_mode(PersistMode::ExplicitlyRevoked)
                    .set_restore_token(token.as_deref()),
            )
            .await?;
        screencast
            .select_sources(
                &session,
                SelectSourcesOptions::default()
                    // The pointer comes beside the picture, not in it: the
                    // viewer draws it where it points, with no wait for a frame.
                    .set_cursor_mode(CursorMode::Metadata)
                    .set_sources(Some(SourceType::Monitor.into()))
                    // Each monitor its own stream, so a viewer can pick one.
                    .set_multiple(true),
            )
            .await?;
        let selected = desktop
            .start(&session, None, StartOptions::default())
            .await?
            .response()
            .context("remote control wasn't allowed")?;
        if let Some(token) = selected.restore_token() {
            save_token("remote-desktop-monitors", token)?;
        }
        let mut streams: Vec<_> = selected.streams().iter().map(placement).collect();
        if streams.is_empty() {
            anyhow::bail!("no screen was chosen");
        }
        // Left to right, then top to bottom: Monitor 1 is the leftmost.
        streams.sort_by_key(|(_, (x, y), _)| (*x, *y));
        let fd = screencast
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((desktop, session, fd, streams))
    }).await });
    let (desktop, session, fd, streams) = asked.map_err(|_| {
        anyhow::anyhow!("the desktop didn't answer (is it asking at the computer?)")
    })??;

    for (i, (node, (x, y), (w, h))) in streams.iter().enumerate() {
        eprintln!("monitor {}: {w}x{h} at {x},{y} (node {node})", i + 1);
    }
    let (monitors, cursor, quit) = spawn_pipewire(fd, streams)?;
    let view = Arc::new(Mutex::new(View::All));
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    let (stop, mut stopped) = tokio::sync::oneshot::channel::<()>();
    let (task_monitors, task_view) = (monitors.clone(), view.clone());
    let virtual_display = Arc::new(Mutex::new(None));
    let task_virtual = virtual_display.clone();
    let alive = Arc::new(AtomicBool::new(true));
    let alive_task = alive.clone();
    // Portal calls go one after another, in order, on the runtime; the
    // session lives as long as this task, which also hears when the desktop
    // ends it.
    let task = runtime.spawn(async move {
        use futures_util::StreamExt;
        let mut heard = InputTally::default();
        let mut closed = match session.receive_closed().await {
            Ok(stream) => Some(Box::pin(stream)),
            Err(_) => None,
        };
        loop {
            let ev = tokio::select! {
                ev = rx.recv() => match ev {
                    Some(ev) => ev,
                    None => break,
                },
                _ = &mut stopped => break,
                _ = async {
                    match closed.as_mut() {
                        Some(c) => { c.next().await; }
                        None => std::future::pending::<()>().await,
                    }
                } => {
                    eprintln!("the desktop ended the remote session");
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            };
            let result = match ev {
                InputEvent::Move { x, y } => {
                    let view = *task_view.lock().unwrap();
                    heard.moves += 1;
                    if point_virtual(&task_virtual, task_monitors.len(), view, x, y) {
                        heard.to_virtual = true;
                        heard.report(&task_monitors);
                        continue;
                    }
                    let Some((node, px, py)) = locate(&task_monitors, view, x, y) else {
                        continue;
                    };
                    (heard.last, heard.to_virtual) = (Some((node, px, py)), false);
                    heard.report(&task_monitors);
                    desktop
                        .notify_pointer_motion_absolute(&session, node, px, py, Default::default())
                        .await
                }
                InputEvent::MoveBy { dx, dy } => {
                    heard.nudges += 1;
                    desktop.notify_pointer_motion(&session, dx, dy, Default::default()).await
                }
                InputEvent::Button { code, down } => {
                    heard.clicks += u32::from(down);
                    desktop
                        .notify_pointer_button(&session, code, key_state(down), Default::default())
                        .await
                }
                InputEvent::Wheel { dx, dy } => {
                    let mut r = Ok(());
                    if dy != 0 {
                        r = desktop
                            .notify_pointer_axis_discrete(&session, Axis::Vertical, dy, Default::default())
                            .await;
                    }
                    if dx != 0 && r.is_ok() {
                        r = desktop
                            .notify_pointer_axis_discrete(&session, Axis::Horizontal, dx, Default::default())
                            .await;
                    }
                    r
                }
                InputEvent::Key { code, down } => {
                    heard.keys += u32::from(down);
                    desktop
                        .notify_keyboard_keycode(&session, code, key_state(down), Default::default())
                        .await
                }
                InputEvent::Keysym { sym, down } => {
                    desktop
                        .notify_keyboard_keysym(&session, sym, key_state(down), Default::default())
                        .await
                }
                // The streaming loop's to handle, not the desktop's.
                InputEvent::ShowMonitor(_)
                | InputEvent::ViewerStats(_)
                | InputEvent::MaxRate(_)
                | InputEvent::Paused(_)
                | InputEvent::Sound(_)
                | InputEvent::DisplaySize { .. }
                | InputEvent::VirtualDisplay(_)
                | InputEvent::Leaving
                | InputEvent::Chat { .. }
                | InputEvent::GameMode(_)
                | InputEvent::Gamepad { .. }
                | InputEvent::GamepadGone(_)
                | InputEvent::Pair(_)
                | InputEvent::Once(_)
                | InputEvent::Password { .. }
                | InputEvent::OneTime(_)
                | InputEvent::PairKey(_)
                | InputEvent::PairProof(_) => continue,
            };
            heard.report(&task_monitors);
            if let Err(e) = result {
                eprintln!("input refused: {e}");
                if e.to_string().contains("Invalid session") {
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            }
        }
        // Done with it: the desktop is told, unless it ended it itself.
        if alive_task.swap(false, Ordering::Relaxed) {
            let _ = session.close().await;
        }
    });

    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display,
        alive,
        quit: Some(quit),
        stop: Some(stop),
        task: Some(task),
        _runtime: None,
        _session: Box::new(()),
    })
}

fn key_state(down: bool) -> KeyState {
    if down { KeyState::Pressed } else { KeyState::Released }
}

pub fn start() -> Result<Capture> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    let (session, fd, stream) = runtime.block_on(async {
        let proxy = Screencast::new().await.context("no ScreenCast portal")?;
        let session = proxy.create_session(CreateSessionOptions::default()).await?;
        let token = std::fs::read_to_string(token_path("screencast-token")).ok();
        proxy
            .select_sources(
                &session,
                SelectSourcesOptions::default()
                    .set_cursor_mode(CursorMode::Embedded)
                    .set_sources(Some(SourceType::Monitor.into()))
                    .set_multiple(false)
                    .set_persist_mode(PersistMode::ExplicitlyRevoked)
                    .set_restore_token(token.as_deref()),
            )
            .await?;
        let streams = proxy
            .start(&session, None, StartCastOptions::default())
            .await?
            .response()
            .context("screen sharing wasn't allowed")?;
        if let Some(token) = streams.restore_token() {
            save_token("screencast-token", token)?;
        }
        let stream = streams
            .streams()
            .first()
            .context("no screen was chosen")?
            .clone();
        let fd = proxy
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((session, fd, placement(&stream)))
    })?;

    let (monitors, cursor, quit) = spawn_pipewire(fd, vec![stream])?;
    Ok(Capture {
        monitors,
        cursor,
        view: Arc::new(Mutex::new(View::All)),
        input: None,
        virtual_display: Arc::default(),
        alive: Arc::new(AtomicBool::new(true)),
        quit: Some(quit),
        stop: None,
        task: None,
        _runtime: Some(runtime),
        _session: Box::new(session),
    })
}

struct StreamState {
    node: u32,
    format: spa::param::video::VideoInfoRaw,
    sink: Arc<Latest>,
    cursor: Arc<CursorSlot>,
    gpu: Option<GpuCapture>,
}

/// The Meta param that asks for cursor metadata big enough for a
/// [CURSOR_MAX]-square pointer.
fn cursor_meta_param() -> Option<Vec<u8>> {
    use spa::pod::{Object, Property, PropertyFlags, Value};
    let size = std::mem::size_of::<spa::sys::spa_meta_cursor>()
        + std::mem::size_of::<spa::sys::spa_meta_bitmap>()
        + (CURSOR_MAX * CURSOR_MAX * 4) as usize;
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_ParamMeta,
        id: spa::sys::SPA_PARAM_Meta,
        properties: vec![
            Property {
                key: spa::sys::SPA_PARAM_META_type,
                flags: PropertyFlags::empty(),
                value: Value::Id(spa::utils::Id(spa::sys::SPA_META_Cursor)),
            },
            Property {
                key: spa::sys::SPA_PARAM_META_size,
                flags: PropertyFlags::empty(),
                value: Value::Int(size as i32),
            },
        ],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// Buffers of GPU memory (DMA-BUFs), for a format with a modifier.
fn dmabuf_buffers_param() -> Option<Vec<u8>> {
    use spa::pod::{Object, Property, PropertyFlags, Value};
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_ParamBuffers,
        id: spa::sys::SPA_PARAM_Buffers,
        properties: vec![Property {
            key: spa::sys::SPA_PARAM_BUFFERS_dataType,
            flags: PropertyFlags::empty(),
            value: Value::Int(1 << spa::sys::SPA_DATA_DmaBuf),
        }],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// The format asking for GPU buffers in the plain (linear) layout, which
/// VAAPI can take straight in: BGRx with a modifier.
fn dmabuf_format_param() -> Option<Vec<u8>> {
    use spa::pod::{ChoiceValue, Object, Property, PropertyFlags, Value};
    use spa::utils::{Choice, ChoiceEnum, ChoiceFlags, Fraction, Id, Rectangle};
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_Format,
        id: spa::sys::SPA_PARAM_EnumFormat,
        properties: vec![
            Property {
                key: spa::sys::SPA_FORMAT_mediaType,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_MEDIA_TYPE_video)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_mediaSubtype,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_MEDIA_SUBTYPE_raw)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_format,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_VIDEO_FORMAT_BGRx)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_modifier,
                flags: PropertyFlags::MANDATORY,
                value: Value::Long(0),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_size,
                flags: PropertyFlags::empty(),
                value: Value::Choice(ChoiceValue::Rectangle(Choice(
                    ChoiceFlags::empty(),
                    ChoiceEnum::Range {
                        default: Rectangle { width: 1920, height: 1080 },
                        min: Rectangle { width: 1, height: 1 },
                        max: Rectangle { width: 8192, height: 8192 },
                    },
                ))),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_framerate,
                flags: PropertyFlags::empty(),
                value: Value::Choice(ChoiceValue::Fraction(Choice(
                    ChoiceFlags::empty(),
                    // As many as the monitor makes: the desktop's own
                    // limit is its refresh rate.
                    ChoiceEnum::Range {
                        default: Fraction { num: 360, denom: 1 },
                        min: Fraction { num: 0, denom: 1 },
                        max: Fraction { num: 360, denom: 1 },
                    },
                ))),
            },
        ],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// Frames from [sinks]' nodes, through the portal's PipeWire connection
/// ([fd]) or the desktop's own (None: a virtual display's).
pub(crate) fn run_pipewire(
    fd: Option<OwnedFd>,
    sinks: Vec<(u32, Arc<Latest>)>,
    cursor: Arc<CursorSlot>,
    quit: pw::channel::Receiver<()>,
) -> Result<()> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None)?;
    // Told to stop (the capture was let go): the loop ends, and the streams
    // with it.
    let _quit = quit.attach(mainloop.loop_(), {
        let mainloop = mainloop.clone();
        move |()| mainloop.quit()
    });
    let context = pw::context::ContextRc::new(&mainloop, None)?;
    let core = match fd {
        Some(fd) => context.connect_fd_rc(fd, None)?,
        None => context.connect_rc(None)?,
    };
    // Kept for as long as the loop runs: dropping them stops the streams.
    let mut kept = Vec::new();
    for (node, sink) in sinks {
        kept.push(connect_stream(&core, node, sink, cursor.clone())?);
    }
    mainloop.run();
    drop(kept);
    Ok(())
}

type Connected<'c> = (
    pw::stream::StreamBox<'c>,
    pw::stream::StreamListener<StreamState>,
);

fn connect_stream<'c>(
    core: &'c pw::core::CoreRc,
    node: u32,
    sink: Arc<Latest>,
    cursor: Arc<CursorSlot>,
) -> Result<Connected<'c>> {
    let stream = pw::stream::StreamBox::new(
        &core,
        "periscope-agent",
        pw::properties::properties! {
            *pw::keys::MEDIA_TYPE => "Video",
            *pw::keys::MEDIA_CATEGORY => "Capture",
            *pw::keys::MEDIA_ROLE => "Screen",
        },
    )?;
    let state = StreamState {
        node,
        format: Default::default(),
        sink,
        cursor,
        gpu: None,
    };
    let listener = stream
        .add_local_listener_with_user_data(state)
        .param_changed(|stream, state, id, param| {
            let Some(param) = param else { return };
            if id != spa::param::ParamType::Format.as_raw() {
                return;
            }
            let parsed = state.format.parse(param).is_ok();
            // New buffers may come with the new format.
            if let Some(g) = state.gpu.as_mut() {
                g.forget();
            }
            let dmabuf = parsed
                && state
                    .format
                    .flags()
                    .contains(spa::param::video::VideoFlags::MODIFIER);
            // Ask for the pointer as metadata on each buffer, and for GPU
            // buffers when the format came with a modifier.
            let meta = cursor_meta_param();
            let buffers = dmabuf.then(dmabuf_buffers_param).flatten();
            let pods: Vec<&spa::pod::Pod> = [meta.as_deref(), buffers.as_deref()]
                .into_iter()
                .flatten()
                .filter_map(spa::pod::Pod::from_bytes)
                .collect();
            let mut params = pods;
            let _ = stream.update_params(&mut params);
            if dmabuf {
                eprintln!("GPU buffers, modifier {:#x}", state.format.modifier());
            }
            if parsed {
                let max = state.format.max_framerate();
                let rate = if max.denom > 0 { max.num.div_ceil(max.denom) } else { 0 };
                state.sink.rate.store(rate, Ordering::Relaxed);
                let size = state.format.size();
                eprintln!(
                    "capturing {}x{} {:?} at up to {}/{} fps",
                    size.width,
                    size.height,
                    state.format.format(),
                    state.format.max_framerate().num,
                    state.format.max_framerate().denom
                );
            }
        })
        .process(|stream, state| {
            let Some(mut buffer) = stream.dequeue_buffer() else { return };
            if let Some(meta) = buffer.find_meta::<spa::buffer::meta::MetaCursor>() {
                // Only the monitor the pointer is on reports it.
                if meta.is_valid() {
                    let p = meta.position();
                    *state.cursor.at.lock().unwrap() = Some((state.node, p.x, p.y));
                    // In the stream's pixels, which a scaled monitor has
                    // more of than its size on the desktop.
                    let size = state.format.size();
                    if size.width > 0 && size.height > 0 {
                        state.cursor.set_place(
                            state.node,
                            f64::from(p.x) / f64::from(size.width),
                            f64::from(p.y) / f64::from(size.height),
                        );
                    }
                }
                if let Some(shape) = cursor_from_meta(meta) {
                    state.cursor.set_cursor(shape);
                }
            }
            let datas = buffer.datas_mut();
            let Some(data) = datas.first_mut() else { return };
            // A pointer move with no new picture: KDE sends the cursor on a
            // buffer marked as holding nothing. Taking it as a frame would
            // send the same picture again for every move.
            if data.chunk().flags().contains(spa::buffer::ChunkFlags::CORRUPTED) {
                state.sink.count_cursor_only();
                return;
            }
            if data.type_() == spa::buffer::DataType::DmaBuf {
                let Some(gpu) = crate::gpu::gpu() else {
                    state.sink.count_only();
                    return;
                };
                if state.gpu.is_none() {
                    match GpuCapture::new(gpu) {
                        Ok(g) => state.gpu = Some(g),
                        Err(e) => {
                            eprintln!("no GPU capture: {e:#}");
                            return;
                        }
                    }
                }
                let size = state.format.size();
                let (w, h) = (size.width, size.height);
                let chunk = data.chunk();
                let (offset, stride) = (chunk.offset(), chunk.stride().unsigned_abs());
                let fd = data.fd() as i64;
                let modifier = state.format.modifier();
                match state.gpu.as_mut().unwrap().frame(fd, (w, h), stride, offset, modifier) {
                    Ok(frame) => state.sink.put(Frame {
                        data: Vec::new(),
                        width: w,
                        height: h,
                        stride: 0,
                        captured: Instant::now(),
                        gpu: Some(vec![crate::gpu::Placed {
                            frame: Arc::new(frame),
                            size: (w, h),
                            at: (0, 0),
                        }]),
                    }),
                    Err(e) => eprintln!("GPU frame failed: {e:#}"),
                }
                return;
            }
            let chunk = data.chunk();
            let (offset, size, stride) = (
                chunk.offset() as usize,
                chunk.size() as usize,
                chunk.stride(),
            );
            let size_info = state.format.size();
            let Some(bytes) = data.data() else { return };
            if size == 0 || offset + size > bytes.len() {
                return;
            }
            state.sink.put(Frame {
                data: bytes[offset..offset + size].to_vec(),
                width: size_info.width,
                height: size_info.height,
                stride,
                captured: Instant::now(),
                gpu: None,
            });
        })
        .register()?;

    let format = spa::pod::object!(
        spa::utils::SpaTypes::ObjectParamFormat,
        spa::param::ParamType::EnumFormat,
        spa::pod::property!(
            spa::param::format::FormatProperties::MediaType,
            Id,
            spa::param::format::MediaType::Video
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::MediaSubtype,
            Id,
            spa::param::format::MediaSubtype::Raw
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoFormat,
            Choice,
            Enum,
            Id,
            spa::param::video::VideoFormat::BGRx,
            spa::param::video::VideoFormat::BGRx,
            spa::param::video::VideoFormat::BGRA
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoSize,
            Choice,
            Range,
            Rectangle,
            spa::utils::Rectangle {
                width: 1920,
                height: 1080
            },
            spa::utils::Rectangle {
                width: 1,
                height: 1
            },
            spa::utils::Rectangle {
                width: 8192,
                height: 8192
            }
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoFramerate,
            Choice,
            Range,
            Fraction,
            spa::utils::Fraction { num: 360, denom: 1 },
            spa::utils::Fraction { num: 0, denom: 1 },
            spa::utils::Fraction { num: 360, denom: 1 }
        ),
    );
    let bytes: Vec<u8> = spa::pod::serialize::PodSerializer::serialize(
        std::io::Cursor::new(Vec::new()),
        &spa::pod::Value::Object(format),
    )
    .map_err(|e| anyhow::anyhow!("{e:?}"))?
    .0
    .into_inner();
    // GPU buffers first, where this machine's GPU can take them (see
    // crate::gpu), shared memory after. AGENT_NO_DMABUF=1 forces memory.
    let gpu = (std::env::var_os("AGENT_NO_DMABUF").is_none() && crate::gpu::gpu().is_some())
        .then(dmabuf_format_param)
        .flatten();
    let mut params: Vec<&spa::pod::Pod> = gpu
        .as_deref()
        .and_then(spa::pod::Pod::from_bytes)
        .into_iter()
        .collect();
    params.push(spa::pod::Pod::from_bytes(&bytes).context("format")?);
    stream.connect(
        spa::utils::Direction::Input,
        Some(node),
        pw::stream::StreamFlags::AUTOCONNECT | pw::stream::StreamFlags::MAP_BUFFERS,
        &mut params,
    )?;
    Ok((stream, listener))
}

/// A moving test picture at [fps] frames a second, in place of the screen:
/// for trying frame rates the monitors here can't make (AGENT_PATTERN=120).
/// One 1920x1080 "monitor"; input goes nowhere.
pub fn pattern(fps: u32) -> Result<Capture> {
    let (width, height) = (1920u32, 1080u32);
    let latest = Arc::new(Latest::default());
    latest.rate.store(fps, Ordering::Relaxed);
    let mut list = vec![Monitor {
        node: 0,
        x: 0,
        y: 0,
        width,
        height,
        latest: latest.clone(),
    }];
    // AGENT_PATTERN_MONITORS=2: a second monitor to its right that is still,
    // as an idle real one: one picture when the stream starts, then none.
    if std::env::var("AGENT_PATTERN_MONITORS").is_ok_and(|n| n == "2") {
        let still = Arc::new(Latest::default());
        let (w, h) = (1280u32, 720u32);
        let mut data = vec![0u8; (w * h * 4) as usize];
        for (i, px) in data.chunks_exact_mut(4).enumerate() {
            let (x, y) = (i as u32 % w, i as u32 / w);
            // Blue, with a white frame, so it's plain when it's missing.
            let edge = x < 12 || y < 12 || x >= w - 12 || y >= h - 12;
            px.copy_from_slice(if edge { &[0xff, 0xff, 0xff, 0xff] } else { &[0xc0, 0x60, 0x20, 0xff] });
        }
        still.put(Frame {
            data,
            width: w,
            height: h,
            stride: (w * 4) as i32,
            captured: Instant::now(),
            gpu: None,
        });
        list.push(Monitor {
            node: 1,
            x: width as i32,
            y: 0,
            width: w,
            height: h,
            latest: still,
        });
    }
    let monitors = Arc::new(list);
    std::thread::Builder::new()
        .name("pattern".into())
        .spawn(move || {
            let (w, h) = (width as usize, height as usize);
            // A still gradient, with a bar sweeping across it and a row of
            // blocks counting frames in binary, so a skipped or repeated
            // frame shows.
            let mut base = vec![0u8; w * h * 4];
            for y in 0..h {
                for x in 0..w {
                    let i = (y * w + x) * 4;
                    base[i] = (x * 255 / w) as u8;
                    base[i + 1] = (y * 255 / h) as u8;
                    base[i + 2] = 0x60;
                    base[i + 3] = 0xff;
                }
            }
            let gap = Duration::from_secs_f64(1.0 / f64::from(fps.max(1)));
            let mut next = Instant::now();
            for n in 0u64.. {
                let mut data = base.clone();
                let bar = (n as usize * 16) % w;
                for y in 0..h {
                    let row = (y * w + bar) * 4;
                    data[row..row + 16 * 4].fill(0xff);
                }
                for bit in 0..16 {
                    let on = n >> bit & 1 == 1;
                    for y in 40..80 {
                        let at = (y * w + 40 + bit * 60) * 4;
                        data[at..at + 50 * 4].fill(if on { 0xff } else { 0x20 });
                    }
                }
                latest.put(Frame {
                    data,
                    width,
                    height,
                    stride: (w * 4) as i32,
                    captured: Instant::now(),
                    gpu: None,
                });
                next += gap;
                match next.checked_duration_since(Instant::now()) {
                    Some(wait) => std::thread::sleep(wait),
                    None => next = Instant::now(),
                }
            }
        })?;
    // A pointer that goes where the viewer moves it, as a desktop's does,
    // and says where it is as a desktop's metadata would.
    let cursor = Arc::new(CursorSlot::default());
    let view = Arc::new(Mutex::new(View::All));
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    let (pointer_monitors, pointer_cursor, pointer_view) = (monitors.clone(), cursor.clone(), view.clone());
    let virtual_display = Arc::new(Mutex::new(None));
    let pointer_virtual = virtual_display.clone();
    std::thread::Builder::new()
        .name("pattern pointer".into())
        .spawn(move || {
            let Some((left, top, right, bottom)) = bounds(&pointer_monitors) else { return };
            let (mut px, mut py) = (f64::from(width) / 2.0, f64::from(height) / 2.0);
            while let Some(ev) = rx.blocking_recv() {
                match ev {
                    InputEvent::Move { x, y } => {
                        let view = *pointer_view.lock().unwrap();
                        // A real virtual display (a desktop that makes them)
                        // takes its own pointer.
                        if point_virtual(&pointer_virtual, pointer_monitors.len(), view, x, y) {
                            continue;
                        }
                        let Some((node, mx, my)) = locate(&pointer_monitors, view, x, y) else { continue };
                        let Some(m) = pointer_monitors.iter().find(|m| m.node == node) else { continue };
                        (px, py) = (f64::from(m.x) + mx, f64::from(m.y) + my);
                    }
                    InputEvent::MoveBy { dx, dy } => {
                        px = (px + dx).clamp(f64::from(left), f64::from(right) - 1.0);
                        py = (py + dy).clamp(f64::from(top), f64::from(bottom) - 1.0);
                    }
                    _ => continue,
                }
                let on = |m: &&Monitor| {
                    px >= f64::from(m.x)
                        && px < f64::from(m.x) + f64::from(m.width)
                        && py >= f64::from(m.y)
                        && py < f64::from(m.y) + f64::from(m.height)
                };
                if let Some(m) = pointer_monitors.iter().find(on) {
                    pointer_cursor.set_place(
                        m.node,
                        (px - f64::from(m.x)) / f64::from(m.width),
                        (py - f64::from(m.y)) / f64::from(m.height),
                    );
                }
            }
        })?;
    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display,
        alive: Arc::new(AtomicBool::new(true)),
        quit: None,
        stop: None,
        task: None,
        _runtime: Some(tokio::runtime::Builder::new_current_thread().build()?),
        _session: Box::new(()),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn monitor(node: u32, x: i32, y: i32, width: u32, height: u32) -> Monitor {
        Monitor { node, x, y, width, height, latest: Arc::default() }
    }

    #[test]
    fn the_pointer_is_placed_where_a_viewer_would_point() {
        // Two side by side, the right one lower and smaller.
        let monitors = [monitor(40, 0, 0, 1920, 1080), monitor(41, 1920, 200, 1280, 720)];
        // A quarter across and halfway down the right one, among both.
        let (x, y) = place_in_view(&monitors, None, View::All, 41, 0.25, 0.5).unwrap();
        assert!((x - 2240.0 / 3200.0).abs() < 1e-9 && (y - 560.0 / 1080.0).abs() < 1e-9);
        // Pointing there reaches the same spot.
        let (node, px, py) = locate(&monitors, View::All, x, y).unwrap();
        assert_eq!((node, px.round(), py.round()), (41, 320.0, 360.0));
        // Shown alone, its own fractions; on a monitor not shown, nowhere.
        assert_eq!(place_in_view(&monitors, None, View::One(1), 41, 0.25, 0.5), Some((0.25, 0.5)));
        assert_eq!(place_in_view(&monitors, None, View::One(0), 41, 0.25, 0.5), None);
        // A virtual display, after the monitors: shown alone, but never
        // among All.
        let shown = monitor(90, 3200, 0, 1600, 720);
        assert_eq!(place_in_view(&monitors, Some(&shown), View::One(2), 90, 0.5, 0.5), Some((0.5, 0.5)));
        assert_eq!(place_in_view(&monitors, Some(&shown), View::All, 90, 0.5, 0.5), None);
    }
}
