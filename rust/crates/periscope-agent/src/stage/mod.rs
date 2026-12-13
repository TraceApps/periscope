//! The layer at the computer: a see-through window over each monitor that
//! never takes a click or the keyboard, shown only while something is on
//! it, for what viewers put over the desktop: their drawing (draw.rs),
//! Privacy Mode's page (page.rs, under the drawing), and named pointers
//! (pointers.rs, over it). Each user of it is a
//! [Scene]; the stage's own thread draws them all into each monitor's
//! pixels (raster.rs) and hands those to the platform:
//!
//! - Windows (win.rs): a layered, click-through, topmost window per
//!   monitor, from the process on the session's desktop (the service's
//!   worker, as SYSTEM, so it's over UAC's prompt and the sign-in screen,
//!   following the desktop that has the input by making its windows again
//!   there), left out of every screen capture from Windows 10 2004 on.
//! - KDE Plasma and other Wayland desktops with wlr-layer-shell
//!   (wayland.rs): an overlay surface per output with an empty input region.
//! - X11, and GNOME and other Wayland desktops through Xwayland (x11.rs):
//!   an override-redirect window per monitor with an empty input shape;
//!   see-through with a compositor, shaped to the strokes without one.
//! - A system service with no desktop session (Wayland or DRM at the
//!   sign-in screen): none; viewers aren't offered Draw (About.draws).

pub mod draw;
pub mod page;
mod pill;
pub mod pointers;
pub mod raster;
#[cfg(windows)]
mod win;
#[cfg(target_os = "linux")]
mod wayland;
#[cfg(target_os = "linux")]
mod x11;

use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use raster::{NOTHING, Pixels, Px};

/// A monitor on the desktop, in the capture's coordinates (capture.rs
/// Monitor): where strokes are kept.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

/// A monitor as a scene paints it: where it is on the desktop, and its
/// layer's pixels.
#[derive(Debug, Clone, Copy)]
pub struct Screen {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    /// Pixels for each desktop unit (1 but on a scaled Wayland output).
    pub scale: f32,
    /// Pixels for each point of the layer's own words and shapes (the
    /// monitor's scale setting).
    pub ui: f32,
    pub px_w: usize,
    pub px_h: usize,
    /// The first monitor: where something placed nowhere in particular goes.
    pub first: bool,
}

impl Screen {
    /// A desktop point in this screen's pixels.
    pub fn to_px(&self, x: f32, y: f32) -> (f32, f32) {
        (((f64::from(x) - self.x) * f64::from(self.scale)) as f32, ((f64::from(y) - self.y) * f64::from(self.scale)) as f32)
    }

    /// Whether the pill for a drawing last at [at] goes here.
    pub fn is_pill_screen(&self, at: Option<(f32, f32)>) -> bool {
        match at {
            Some((x, y)) => {
                let (x, y) = (f64::from(x), f64::from(y));
                x >= self.x && x < self.x + self.width && y >= self.y && y < self.y + self.height
            }
            None => self.first,
        }
    }
}

/// Something shown on the layer.
pub trait Scene: Send + Sync {
    /// What it covers on [screen] at [now] (ms), in its pixels.
    fn covers(&self, screen: &Screen, now: u64) -> Px;
    /// Drawn into [px], within [clip].
    fn paint(&self, px: &mut Pixels, clip: Px, screen: &Screen, now: u64);
    /// When it next changes by itself (ms), or None.
    fn next_change(&self, now: u64) -> Option<u64>;
    /// Whether anything of it is shown at [now].
    fn shown(&self, now: u64) -> bool;
}

/// A monitor's layer surface, as the platform made it.
#[derive(Debug, Clone, Copy)]
pub struct Surface {
    pub px_w: usize,
    pub px_h: usize,
    pub scale: f32,
    pub ui: f32,
}

/// The platform's side: windows or surfaces, one per monitor.
trait Backend {
    /// Made for [monitors] (in order), shown, empty.
    fn open(&mut self, monitors: &[Rect]) -> anyhow::Result<Vec<Surface>>;
    /// Monitor [i]'s pixels, of which [dirty] changed.
    fn present(&mut self, i: usize, px: &Pixels, dirty: Px) -> anyhow::Result<()>;
    /// Between frames: its events. True when its surfaces must be made
    /// again (another desktop has the input, an output went).
    fn tick(&mut self) -> bool;
}

struct Shared {
    scenes: Mutex<Vec<Arc<dyn Scene>>>,
    monitors: Mutex<Vec<Rect>>,
    wake: Mutex<Option<mpsc::Sender<()>>>,
    /// No layer can be made here (said once in the log).
    failed: AtomicBool,
    /// Whether it's up where the input is (see [covering]).
    covering: AtomicU8,
}

static STAGE: OnceLock<Shared> = OnceLock::new();
static EPOCH: OnceLock<Instant> = OnceLock::new();

fn shared() -> &'static Shared {
    STAGE.get_or_init(|| Shared { scenes: Mutex::new(Vec::new()), monitors: Mutex::new(Vec::new()), wake: Mutex::new(None), failed: AtomicBool::new(false), covering: AtomicU8::new(HIDDEN) })
}

/// The stage's clock (ms).
pub fn now_ms() -> u64 {
    EPOCH.get_or_init(Instant::now).elapsed().as_millis() as u64
}

/// Whether a layer can be shown here, as far as can be told without
/// making one: a desktop session (Linux: a display to draw on), and none
/// failed yet.
pub fn possible() -> bool {
    if shared().failed.load(Ordering::Relaxed) || std::env::var_os("PERISCOPE_NO_STAGE").is_some() {
        return false;
    }
    #[cfg(target_os = "linux")]
    {
        std::env::var_os("DISPLAY").is_some() || std::env::var_os("WAYLAND_DISPLAY").is_some()
    }
    #[cfg(windows)]
    {
        true
    }
}

/// Whether Windows leaves the layer out of the capture here (10 2004 and later).
#[cfg(windows)]
pub fn excluded_from_capture() -> bool {
    win::excluded_from_capture()
}

/// Whether what's on the layer is in the screen's capture too: everywhere
/// but Windows 10 2004 and later, which leaves the layer out.
pub fn in_picture() -> bool {
    #[cfg(windows)]
    {
        !win::excluded_from_capture()
    }
    #[cfg(not(windows))]
    {
        true
    }
}

/// [scene] on the layer from now on, above those before it.
pub fn add(scene: Arc<dyn Scene>) {
    shared().scenes.lock().unwrap().push(scene);
}

/// [scene] on the layer from now on, under every other.
fn add_under(scene: Arc<dyn Scene>) {
    shared().scenes.lock().unwrap().insert(0, scene);
}

const HIDDEN: u8 = 0;
const UP: u8 = 1;
const CANT: u8 = 2;

/// Whether the layer is up on the desktop that has the input: Some(true)
/// once it's shown there, Some(false) when it couldn't be (made, or shown
/// on that desktop), None while nothing's on it.
pub fn covering() -> Option<bool> {
    match shared().covering.load(Ordering::Relaxed) {
        UP => Some(true),
        CANT => Some(false),
        _ => None,
    }
}

/// The monitors to cover (the capture's, and a virtual display).
pub fn set_monitors(list: Vec<Rect>) {
    let s = shared();
    let mut m = s.monitors.lock().unwrap();
    if *m != list {
        *m = list;
        drop(m);
        poke();
    }
}

/// Something on the layer changed: drawn again now.
pub fn poke() {
    let s = shared();
    if s.failed.load(Ordering::Relaxed) {
        return;
    }
    let mut wake = s.wake.lock().unwrap();
    if let Some(tx) = wake.as_ref()
        && tx.send(()).is_ok()
    {
        return;
    }
    let (tx, rx) = mpsc::channel();
    let _ = tx.send(());
    match std::thread::Builder::new().name("stage".into()).spawn(move || run(rx)) {
        Ok(_) => *wake = Some(tx),
        Err(e) => logln!("the layer at the computer couldn't start: {e}"),
    }
}

/// The platform's layer, made when there's something to show.
fn make() -> anyhow::Result<Box<dyn Backend>> {
    #[cfg(target_os = "linux")]
    {
        if std::env::var_os("WAYLAND_DISPLAY").is_some() {
            match wayland::Layer::new() {
                Ok(l) => return Ok(Box::new(l)),
                Err(e) if std::env::var_os("DISPLAY").is_some() => {
                    logln!("layer: no Wayland overlay here ({e:#}); through Xwayland");
                }
                Err(e) => return Err(e),
            }
        }
        Ok(Box::new(x11::Layer::new()?))
    }
    #[cfg(windows)]
    {
        Ok(Box::new(win::Layer::new()?))
    }
}

struct Open {
    backend: Box<dyn Backend>,
    monitors: Vec<Rect>,
    screens: Vec<(Screen, Pixels, Px)>,
}

/// How often the layer is drawn at most while it moves by itself.
const FRAME: Duration = Duration::from_millis(33);
/// How long it waits between frames while shown and still (for the
/// platform's events: Windows' messages, a desktop switch).
const STILL: Duration = Duration::from_millis(250);

fn run(rx: mpsc::Receiver<()>) {
    let s = shared();
    let mut open: Option<Open> = None;
    let mut said = false;
    let mut poked = true;
    loop {
        let now = now_ms();
        let scenes: Vec<Arc<dyn Scene>> = s.scenes.lock().unwrap().clone();
        let shown = scenes.iter().any(|sc| sc.shown(now));
        if !shown {
            if open.take().is_some() {
                logln!("layer: hidden");
            }
            s.covering.store(HIDDEN, Ordering::Relaxed);
            if rx.recv().is_err() {
                return;
            }
            while rx.try_recv().is_ok() {}
            poked = true;
            continue;
        }
        let monitors = s.monitors.lock().unwrap().clone();
        if open.as_ref().is_some_and(|o| o.monitors != monitors) {
            open = None;
        }
        // Drawn again only when something changed: poked, made again, or
        // something on it moving by itself now (a full-screen page drawn
        // four times a second for nothing would be a waste).
        let due = poked || open.is_none() || scenes.iter().any(|sc| sc.next_change(now).is_some_and(|t| t <= now));
        poked = false;
        if open.is_none() && !monitors.is_empty() {
            match make().and_then(|mut b| b.open(&monitors).map(|surfaces| (b, surfaces))) {
                Ok((backend, surfaces)) => {
                    if !said {
                        logln!("layer: shown over {} monitor(s)", surfaces.len());
                        said = true;
                    }
                    let screens = monitors
                        .iter()
                        .zip(surfaces)
                        .enumerate()
                        .map(|(i, (m, f))| {
                            let screen = Screen {
                                x: f64::from(m.x),
                                y: f64::from(m.y),
                                width: f64::from(m.width),
                                height: f64::from(m.height),
                                scale: f.scale,
                                ui: f.ui,
                                px_w: f.px_w,
                                px_h: f.px_h,
                                first: i == 0,
                            };
                            (screen, Pixels::new(f.px_w, f.px_h), NOTHING)
                        })
                        .collect();
                    open = Some(Open { backend, monitors: monitors.clone(), screens });
                }
                Err(e) => {
                    logln!("no layer at the computer: {e:#}; viewers' drawing and Privacy Mode's page aren't shown here");
                    s.covering.store(CANT, Ordering::Relaxed);
                    s.failed.store(true, Ordering::Relaxed);
                    *s.wake.lock().unwrap() = None;
                    return;
                }
            }
        }
        if let Some(o) = open.as_mut() {
            let mut broke = false;
            for (i, (screen, px, last)) in o.screens.iter_mut().enumerate().filter(|_| due) {
                let cover = scenes.iter().fold(NOTHING, |c, sc| c.union(sc.covers(screen, now)));
                let dirty = cover.union(*last).meet(px.all());
                if dirty.empty() {
                    continue;
                }
                px.clear(dirty);
                for sc in &scenes {
                    sc.paint(px, dirty, screen, now);
                }
                if let Err(e) = o.backend.present(i, px, dirty) {
                    logln!("layer: {e:#}; made again");
                    broke = true;
                    break;
                }
                *last = cover;
            }
            s.covering.store(if broke { CANT } else { UP }, Ordering::Relaxed);
            if broke || o.backend.tick() {
                open = None;
                continue;
            }
        }
        let next = scenes.iter().filter_map(|sc| sc.next_change(now)).min();
        let wait = match next {
            Some(t) => Duration::from_millis(t.saturating_sub(now)).clamp(FRAME, STILL),
            None => STILL,
        };
        match rx.recv_timeout(wait) {
            Ok(()) => {
                while rx.try_recv().is_ok() {}
                poked = true;
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => return,
        }
    }
}

/// The drawing, on the layer once a viewer draws (see serve.rs).
pub fn drawing() -> &'static Arc<draw::Drawing> {
    static DRAWING: OnceLock<Arc<draw::Drawing>> = OnceLock::new();
    DRAWING.get_or_init(|| {
        let d = Arc::new(draw::Drawing::default());
        add(d.clone());
        d
    })
}

/// Named pointers (Together), on the layer over the drawing (see serve.rs).
pub fn pointers() -> &'static Arc<pointers::Pointers> {
    static POINTERS: OnceLock<Arc<pointers::Pointers>> = OnceLock::new();
    POINTERS.get_or_init(|| {
        // Over the drawing: it's on the layer first.
        let _ = drawing();
        let p = Arc::new(pointers::Pointers::default());
        add(p.clone());
        p
    })
}

/// Privacy Mode's page, on the layer under the drawing (see crate::privacy).
pub fn privacy_page() -> &'static Arc<page::Page> {
    static PAGE: OnceLock<Arc<page::Page>> = OnceLock::new();
    PAGE.get_or_init(|| {
        let p = Arc::new(page::Page::default());
        add_under(p.clone());
        p
    })
}
