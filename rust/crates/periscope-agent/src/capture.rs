//! Screen capture: each monitor's newest frame, the pointer beside them,
//! what the viewer is looking at, and where its input goes. How the frames
//! are taken is each system's own: the desktop's portals and PipeWire on
//! Linux (capture/portal.rs), DXGI on Windows (win/capture.rs).
//!
//! The moving test pattern (AGENT_PATTERN) is here, for any system.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use anyhow::Result;
use periscope_stream::wire::InputEvent;

#[cfg(target_os = "linux")]
mod portal;
#[cfg(target_os = "linux")]
pub(crate) mod drm;
#[cfg(target_os = "linux")]
mod drm_memory;
#[cfg(target_os = "linux")]
mod drm_gl;
#[cfg(target_os = "linux")]
pub(crate) mod x11;
#[cfg(target_os = "linux")]
pub(crate) use portal::run_pipewire;
#[cfg(target_os = "linux")]
pub use portal::start;
#[cfg(target_os = "linux")]
pub(crate) use portal::asking;
#[cfg(target_os = "linux")]
pub use sys::start_remote;
#[cfg(windows)]
pub use crate::win::capture::{start, start_remote};

/// Taking the screen, with input, on Linux: through the desktop's portal for
/// a person's own agent; through what logind says is on the seat (X11 now) for
/// the system service.
#[cfg(target_os = "linux")]
mod sys {
    use super::*;

    pub fn start_remote() -> Result<Capture> {
        // PERISCOPE_CAPTURE=drm reads the display's framebuffers whoever this is
        // (as root), for trying that backend out beside a desktop session.
        if std::env::var("PERISCOPE_CAPTURE").is_ok_and(|v| v.eq_ignore_ascii_case("drm")) {
            logln!("capturing through DRM/KMS (PERISCOPE_CAPTURE)");
            return drm::start_remote();
        }
        // PERISCOPE_CAPTURE=x11 takes the X display in DISPLAY (XAUTHORITY's
        // cookie) for a person's own agent too, as the service does: for
        // trying the X11 backend on a headless X server (a test rig's).
        if std::env::var("PERISCOPE_CAPTURE").is_ok_and(|v| v.eq_ignore_ascii_case("x11"))
            && let Some(display) = std::env::var("DISPLAY").ok().as_deref().and_then(crate::hostd::valid_display)
        {
            let auth = std::env::var_os("XAUTHORITY").map(std::path::PathBuf::from);
            logln!("X11 {display} (PERISCOPE_CAPTURE)");
            return x11::start_remote(display, auth.as_deref());
        }
        if !crate::hostd::system_mode() {
            return portal::start_remote();
        }
        // A fixed display, for a computer with its own X server that logind doesn't
        // describe (a headless Xvfb, say): set in the service's unit, which only an
        // administrator can write.
        if let Ok(display) = std::env::var("PERISCOPE_X11_DISPLAY")
            && let Some(display) = crate::hostd::valid_display(&display)
        {
            let auth = std::env::var_os("PERISCOPE_X11_AUTH").map(std::path::PathBuf::from);
            logln!("X11 {display} (set in the service's environment)");
            return x11::start_remote(display, auth.as_deref());
        }
        let session = crate::hostd::active_session().ok_or_else(|| anyhow::anyhow!("no graphical session is up on this computer yet"))?;
        logln!(
            "the session in front: {} ({}, {}{})",
            session.id,
            session.kind,
            session.class,
            if session.locked { ", locked" } else { "" }
        );
        match session.x_display() {
            Some(display) => {
                let auth = crate::hostd::find_xauthority(&session, &display);
                logln!("X11 {display}, authority {}", auth.as_deref().map_or("none found".into(), |p| p.display().to_string()));
                x11::start_remote(&display, auth.as_deref())
            }
            // Wayland sessions and greeters: the kernel's framebuffers.
            None => {
                logln!("this session ({}) isn't on X11: reading the display's framebuffers (DRM/KMS)", session.kind);
                drm::start_remote()
            }
        }
    }
}

/// Why the last capture ended by itself, when it said (a PipeWire stream
/// that failed, a picture the graphics card can't read), and whether taking
/// the screen again can't help ([last]): for the viewer, who would
/// otherwise watch a black or frozen picture with no word why.
static ENDED: Mutex<Option<(String, bool)>> = Mutex::new(None);

/// The capture is over by itself, for [why]; [last]: taken again, it would
/// end the same way.
#[cfg_attr(windows, allow(dead_code))]
pub(crate) fn ended(why: String, last: bool) {
    logln!("capture ended: {why}");
    *ENDED.lock().unwrap() = Some((why, last));
}

/// Why the last capture ended, once (see [ended]).
pub(crate) fn take_ended() -> Option<(String, bool)> {
    ENDED.lock().unwrap().take()
}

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
    /// Windows: the picture left on the graphics card, for an encoder that
    /// takes it as it is (see win/capture.rs); [data] is empty then.
    #[cfg(windows)]
    pub win_gpu: Option<crate::win::capture::WinTexture>,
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
    pub(crate) rate: std::sync::atomic::AtomicU32,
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

    pub(crate) fn put(&self, frame: Frame) {
        *self.slot.lock().unwrap() = Some(frame);
        self.delivered.fetch_add(1, Ordering::Relaxed);
        self.ready.notify_one();
        // The loop sending it, woken now rather than when it next looks.
        crate::serve::ring();
    }

    /// A frame that came as a GPU buffer, counted but not yet used.
    #[cfg(target_os = "linux")]
    pub(crate) fn count_only(&self) {
        self.delivered.fetch_add(1, Ordering::Relaxed);
    }

    pub(crate) fn count_cursor_only(&self) {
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

    /// Where the pointer is now, if it's been said.
    pub fn place(&self) -> Option<Place> {
        self.place.lock().unwrap().1
    }

    pub(crate) fn set_place(&self, node: u32, x: f64, y: f64) {
        let mut p = self.place.lock().unwrap();
        if p.1 != Some((node, x, y)) {
            p.0 += 1;
            p.1 = Some((node, x, y));
        }
    }

    pub(crate) fn set_cursor(&self, shape: Option<periscope_stream::wire::CursorShape>) {
        let mut c = self.cursor.lock().unwrap();
        c.0 += 1;
        c.1 = shape;
    }
}

/// The largest pointer image asked for, each way.
#[cfg(target_os = "linux")]
const CURSOR_MAX: u32 = 256;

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
    pub(crate) alive: Arc<AtomicBool>,
    /// The system's side of it, kept alive while the capture is: dropping
    /// it stops the streams and ends the desktop's session.
    pub(crate) _session: Box<dyn std::any::Any + Send>,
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

/// Where a pointer at [x], [y] (fractions of the view) is: which monitor's
/// stream, and where on it, in its own logical pixels.
pub(crate) fn locate(monitors: &[Monitor], view: View, x: f64, y: f64) -> Option<(u32, f64, f64)> {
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
pub(crate) struct InputTally {
    pub(crate) moves: u32,
    pub(crate) nudges: u32,
    pub(crate) clicks: u32,
    pub(crate) keys: u32,
    pub(crate) last: Option<(u32, f64, f64)>,
    pub(crate) to_virtual: bool,
    since: Option<std::time::Instant>,
}

impl InputTally {
    pub(crate) fn report(&mut self, monitors: &[Monitor]) {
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
        logln!(
            "input: {} pointer moves{last}; {} relative, {} clicks, {} keys",
            self.moves, self.nudges, self.clicks, self.keys
        );
        *self = Self::default();
    }
}

/// The pointer to [x], [y] (fractions) on the virtual display, when that's
/// what's shown (after the [monitors] monitors): whether it was.
pub(crate) fn point_virtual(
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

/// A moving test picture at [fps] frames a second, in place of the screen:
/// for trying frame rates the monitors here can't make (AGENT_PATTERN=120).
/// One 1920x1080 "monitor"; input goes nowhere.
/// A pointer move with the moves queued right behind it folded in: where
/// the pointer ends up is all that matters for a move to a place, and
/// movements by an amount add up. A desktop that takes each move in turn
/// (the portal waits on every call) would otherwise fall behind the viewer's
/// hand while moves pile up. Whatever came after them is put in [held], to
/// go next, so nothing is reordered.
pub fn fold_moves(
    first: InputEvent,
    rx: &mut tokio::sync::mpsc::UnboundedReceiver<InputEvent>,
    held: &mut Option<InputEvent>,
) -> InputEvent {
    match first {
        InputEvent::Move { .. } => {
            let mut last = first;
            while let Ok(next) = rx.try_recv() {
                if matches!(next, InputEvent::Move { .. }) {
                    last = next;
                } else {
                    *held = Some(next);
                    break;
                }
            }
            last
        }
        InputEvent::MoveBy { mut dx, mut dy } => {
            while let Ok(next) = rx.try_recv() {
                if let InputEvent::MoveBy { dx: x, dy: y } = next {
                    (dx, dy) = (dx + x, dy + y);
                } else {
                    *held = Some(next);
                    break;
                }
            }
            InputEvent::MoveBy { dx, dy }
        }
        other => other,
    }
}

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
            #[cfg(windows)]
            win_gpu: None,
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
                    #[cfg(windows)]
                    win_gpu: None,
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
    // The pointer goes where it's moved, and says where: followed.
    crate::follow::set_able(true, false);
    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display,
        alive: Arc::new(AtomicBool::new(true)),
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

#[cfg(test)]
mod fold_tests {
    use super::*;

    #[test]
    fn queued_moves_fold_into_the_last_and_nothing_is_reordered() {
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        for i in 1..=4 {
            tx.send(InputEvent::Move { x: f64::from(i) / 10.0, y: 0.5 }).unwrap();
        }
        tx.send(InputEvent::Button { code: 272, down: true }).unwrap();
        tx.send(InputEvent::MoveBy { dx: 1.0, dy: 2.0 }).unwrap();
        tx.send(InputEvent::MoveBy { dx: 3.0, dy: -1.0 }).unwrap();
        let mut held = None;
        let first = rx.try_recv().unwrap();
        assert_eq!(fold_moves(first, &mut rx, &mut held), InputEvent::Move { x: 0.4, y: 0.5 });
        // The click waits its turn, after the moves before it.
        let next = held.take().unwrap();
        assert_eq!(fold_moves(next, &mut rx, &mut held), InputEvent::Button { code: 272, down: true });
        let next = rx.try_recv().unwrap();
        assert_eq!(fold_moves(next, &mut rx, &mut held), InputEvent::MoveBy { dx: 4.0, dy: 1.0 });
        assert!(held.is_none());
    }
}
