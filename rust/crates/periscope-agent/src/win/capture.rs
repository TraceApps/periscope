//! Screen capture on Windows: DXGI's desktop duplication, one thread per
//! monitor, each frame copied out of the graphics card as the screen
//! changes. Nothing is asked: Windows lets a program see its own session.
//!
//! The pointer comes beside the picture, not in it, as on Linux: its shape
//! when it changes and where it is, from whichever monitor it's on.
//!
//! Windows ends a duplication when something takes the screen for a moment
//! (a UAC prompt, the lock screen, a full-screen game changing mode); it's
//! started again when the desktop is back.

use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result, bail};
use periscope_stream::wire::CursorShape;
use windows::Win32::Foundation::HMODULE;
use windows::Win32::Graphics::Direct3D::D3D_DRIVER_TYPE_UNKNOWN;
use windows::Win32::Graphics::Direct3D11::{
    D3D11_CPU_ACCESS_READ, D3D11_CREATE_DEVICE_BGRA_SUPPORT, D3D11_CREATE_DEVICE_FLAG, D3D11_CREATE_DEVICE_VIDEO_SUPPORT, D3D11_MAP_READ, D3D11_MAPPED_SUBRESOURCE, D3D11_SDK_VERSION,
    D3D11_TEXTURE2D_DESC, D3D11_USAGE_DEFAULT, D3D11_USAGE_STAGING, D3D11CreateDevice, ID3D11Device, ID3D11DeviceContext,
    ID3D11Multithread, ID3D11Texture2D,
};
use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_MODE_ROTATION, DXGI_SAMPLE_DESC};
use windows::Win32::Graphics::Dxgi::{
    CreateDXGIFactory1, DXGI_ERROR_WAIT_TIMEOUT, DXGI_OUTDUPL_FRAME_INFO, DXGI_OUTDUPL_POINTER_SHAPE_INFO, IDXGIAdapter,
    IDXGIAdapter1, IDXGIFactory1, IDXGIOutput, IDXGIOutput1, IDXGIOutputDuplication, IDXGIResource,
};
use windows::core::Interface as _;

use crate::capture::{Capture, CursorSlot, Frame, Latest, Monitor, View};

/// One monitor as Windows lists it.
struct Output {
    adapter: IDXGIAdapter1,
    output: IDXGIOutput,
    name: String,
    rect: (i32, i32, i32, i32),
}

// The DXGI objects are free-threaded.
unsafe impl Send for Output {}

/// The monitors made for viewers (virtual_display.rs), by name: shown on
/// their own, never among the monitors.
pub(crate) static VIRTUAL_OUTPUTS: Mutex<Vec<String>> = Mutex::new(Vec::new());

/// Every monitor showing part of the desktop, left to right then top to
/// bottom (Monitor 1 is the leftmost, as on Linux).
fn outputs() -> Result<Vec<Output>> {
    let virtual_outputs = VIRTUAL_OUTPUTS.lock().unwrap().clone();
    let mut list = Vec::new();
    // SAFETY: DXGI enumeration, which ends with an error past the last.
    unsafe {
        let factory: IDXGIFactory1 = CreateDXGIFactory1().context("no DXGI")?;
        let mut a = 0;
        while let Ok(adapter) = factory.EnumAdapters1(a) {
            a += 1;
            let mut o = 0;
            while let Ok(output) = adapter.EnumOutputs(o) {
                o += 1;
                let Ok(desc) = output.GetDesc() else { continue };
                if !desc.AttachedToDesktop.as_bool() {
                    continue;
                }
                let r = desc.DesktopCoordinates;
                let name = super::from_wide(&desc.DeviceName);
                if virtual_outputs.contains(&name) {
                    continue;
                }
                list.push(Output {
                    adapter: adapter.clone(),
                    output,
                    name,
                    rect: (r.left, r.top, r.right - r.left, r.bottom - r.top),
                });
            }
        }
    }
    if list.is_empty() {
        bail!("no monitor is showing the desktop");
    }
    list.sort_by_key(|o| (o.rect.0, o.rect.1));
    Ok(list)
}

/// The pointer as every monitor's thread sees it: which monitors it's
/// showing on (none: hidden, as a game hides it) and its last shape, so
/// moving between monitors neither hides it nor loses its shape.
#[derive(Default)]
struct Pointer {
    visible_on: Mutex<HashSet<u32>>,
    shape: Mutex<Option<CursorShape>>,
    shown: Mutex<Option<bool>>,
}

impl Pointer {
    fn visible(&self, node: u32, visible: bool, cursor: &CursorSlot) {
        let any = {
            let mut on = self.visible_on.lock().unwrap();
            if visible {
                on.insert(node);
            } else {
                on.remove(&node);
            }
            !on.is_empty()
        };
        let mut shown = self.shown.lock().unwrap();
        if *shown != Some(any) {
            *shown = Some(any);
            cursor.set_cursor(if any { self.shape.lock().unwrap().clone() } else { None });
        }
    }

    fn shape(&self, shape: CursorShape, cursor: &CursorSlot) {
        *self.shape.lock().unwrap() = Some(shape.clone());
        if *self.shown.lock().unwrap() != Some(false) {
            cursor.set_cursor(Some(shape));
        }
    }
}

/// The screen with control of it: frames, plus a sender for the viewer's
/// pointer and keyboard.
pub fn start_remote() -> Result<Capture> {
    let mut cap = start()?;
    cap.input = Some(super::input::start(cap.monitors.clone(), cap.view.clone(), cap.virtual_display.clone(), cap.alive.clone()));
    Ok(cap)
}

/// The screen, watched: each monitor's frames in its [Monitor::latest].
/// With no monitor at all (none plugged in), the Virtual Display Driver's,
/// where it's installed.
pub fn start() -> Result<Capture> {
    let list = match outputs() {
        Ok(list) => {
            super::virtual_display::headless_done(&list.iter().map(|o| o.name.clone()).collect::<Vec<_>>());
            list
        }
        Err(e) => {
            if !super::virtual_display::headless()? {
                return Err(e);
            }
            outputs()?
        }
    };
    let alive = Arc::new(AtomicBool::new(true));
    let cursor = Arc::new(CursorSlot::default());
    let pointer = Arc::new(Pointer::default());
    let mut monitors = Vec::new();
    for (i, o) in list.into_iter().enumerate() {
        let node = i as u32;
        let (x, y, w, h) = o.rect;
        logln!("monitor {}: {w}x{h} at {x},{y} ({})", i + 1, o.name);
        let latest = Arc::new(Latest::default());
        monitors.push(Monitor { node, x, y, width: w as u32, height: h as u32, latest: latest.clone() });
        let (alive, cursor, pointer) = (alive.clone(), cursor.clone(), pointer.clone());
        std::thread::Builder::new().name(format!("capture {}", i + 1)).spawn(move || {
            crate::boost::picture_thread();
            duplicate(o, node, (w as u32, h as u32), latest, cursor, pointer, alive);
        })?;
    }
    // The pointer's place (from duplication) and the foreground window's
    // monitor (see focus_watch): both followed.
    crate::follow::set_able(true, true);
    focus_watch(alive.clone());
    Ok(Capture {
        monitors: Arc::new(monitors),
        cursor,
        view: Arc::new(Mutex::new(View::All)),
        input: None,
        virtual_display: Arc::default(),
        alive: alive.clone(),
        _session: Box::new(Stopper(alive)),
    })
}

/// The foreground window's monitor and the pointer, ten times a second while
/// the capture runs (Follow Remote Window Focus and Follow Remote Cursor), on the desktop that has the input
/// (as the capture's threads follow it), in physical pixels as the
/// capture's monitors are.
fn focus_watch(alive: Arc<AtomicBool>) {
    let _ = std::thread::Builder::new().name("focus".into()).spawn(move || {
        use windows::Win32::UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetThreadDpiAwarenessContext};
        // SAFETY: this thread's own setting.
        unsafe {
            let _ = SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }
        while alive.load(Ordering::Relaxed) {
            super::desktop::follow_input();
            crate::follow::set_focus(foreground_monitor());
            crate::follow::set_pointer(pointer_at());
            std::thread::sleep(Duration::from_millis(100));
        }
        crate::follow::set_focus(None);
        crate::follow::set_pointer(None);
    });
}

/// The monitor with most of the foreground window (Windows' own choice):
/// None for none, a minimized one, or the desktop itself (which spans them
/// all: a click on it isn't a window to follow).
fn foreground_monitor() -> Option<crate::follow::Rect> {
    use windows::Win32::Graphics::Gdi::{GetMonitorInfoW, MONITOR_DEFAULTTONULL, MONITORINFO, MonitorFromWindow};
    use windows::Win32::UI::WindowsAndMessaging::{GetClassNameW, GetForegroundWindow, IsIconic};
    // SAFETY: plain queries; the buffers' sizes are given.
    unsafe {
        let window = GetForegroundWindow();
        if window.0.is_null() || IsIconic(window).as_bool() {
            return None;
        }
        let mut class = [0u16; 64];
        let n = GetClassNameW(window, &mut class).max(0) as usize;
        if matches!(String::from_utf16_lossy(&class[..n]).as_str(), "Progman" | "WorkerW") {
            return None;
        }
        let monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONULL);
        if monitor.is_invalid() {
            return None;
        }
        let mut info = MONITORINFO { cbSize: std::mem::size_of::<MONITORINFO>() as u32, ..Default::default() };
        if !GetMonitorInfoW(monitor, &mut info).as_bool() {
            return None;
        }
        let r = info.rcMonitor;
        Some((r.left, r.top, (r.right - r.left).max(0) as u32, (r.bottom - r.top).max(0) as u32))
    }
}

/// Where the pointer is on the desktop (None when it can't be read, as on
/// the secure desktop before the thread has moved there).
fn pointer_at() -> Option<(i32, i32)> {
    use windows::Win32::Foundation::POINT;
    use windows::Win32::UI::WindowsAndMessaging::GetCursorPos;
    let mut p = POINT::default();
    // SAFETY: a plain query into a local.
    unsafe { GetCursorPos(&mut p) }.ok().map(|()| (p.x, p.y))
}

/// Stops the monitors' threads when the capture is let go.
struct Stopper(Arc<AtomicBool>);

impl Drop for Stopper {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Relaxed);
    }
}

/// One monitor's frames, until the capture is let go or the monitor
/// changes (its size, or it's unplugged: the capture ends, and the
/// streaming loop takes the screen again with the new layout).
fn duplicate(
    o: Output,
    node: u32,
    size: (u32, u32),
    latest: Arc<Latest>,
    cursor: Arc<CursorSlot>,
    pointer: Arc<Pointer>,
    alive: Arc<AtomicBool>,
) {
    let mut said = String::new();
    // Since when the screen's been refused, and whether the sessions have
    // been said for it.
    let mut refused: Option<(Instant, bool)> = None;
    let mut nudged: Option<Instant> = None;
    let _awake = super::desktop::KeptAwake::new();
    while alive.load(Ordering::Relaxed) {
        // On the desktop that has the input (UAC and the lock screen have
        // their own, which only a SYSTEM agent can reach).
        super::desktop::follow_input();
        match Duplication::new(&o) {
            Ok(mut d) => {
                nudged = None;
                if let Some((since, _)) = refused.take() {
                    logln!("watching {} after {} s refused", o.name, since.elapsed().as_secs());
                }
                said.clear();
                super::desktop::OUT_OF_REACH.store(false, Ordering::Relaxed);
                if d.size != size {
                    logln!("{} is {}x{} now: taking the screen again", o.name, d.size.0, d.size.1);
                    alive.store(false, Ordering::Relaxed);
                    return;
                }
                latest.rate.store(d.rate, Ordering::Relaxed);
                if let Err(e) = d.run(node, o.rect, &latest, &cursor, &pointer, &alive) {
                    // The desktop was taken for a moment (a UAC prompt,
                    // the lock screen) or the mode changed: started again.
                    if crate::diagnostics::on() {
                        logln!("{}: {e}", o.name);
                    }
                }
            }
            Err(e) => {
                // Said plainly when it's the lock or sign-in screen (or a
                // UAC prompt) that a person's own agent can't reach.
                // Out of reach for a person's agent: the input on a desktop
                // it can't open, or Windows refusing it the screen (the lock
                // screen just after waking, or its session isn't the one on
                // the monitor), which only the service gets past.
                let denied = e.chain().any(|c| {
                    c.downcast_ref::<windows::core::Error>()
                        .is_some_and(|w| w.code() == windows::Win32::Foundation::E_ACCESSDENIED)
                });
                let out_of_reach = !super::paths::service_mode() && (denied || super::desktop::input_out_of_reach());
                super::desktop::OUT_OF_REACH.store(out_of_reach, Ordering::Relaxed);
                let e = if out_of_reach {
                    "the lock screen, sign-in screen or a UAC prompt is up, which only Periscope Agent's service can show and control (periscope-agent install-service)".to_owned()
                } else {
                    format!("{e:#}")
                };
                if e != said {
                    logln!("can't watch {}: {e}", o.name);
                    said = e;
                }
                // Refused for a while (not a desktop switching): what
                // Windows says about the sessions, once, so the log tells
                // a Remote Desktop session, a locked or disconnected one,
                // or another desktop apart.
                if denied {
                    let (since, told) = refused.get_or_insert((Instant::now(), false));
                    // Past a desktop switching (a second): the display may
                    // be off (woken over the network), so it's turned on,
                    // every 2 s while refused.
                    if since.elapsed() >= Duration::from_secs(1) && nudged.is_none_or(|n| n.elapsed() >= Duration::from_secs(2)) {
                        if nudged.is_none() {
                            logln!("turning the display on (refused while it may be off)");
                        }
                        nudged = Some(Instant::now());
                        super::desktop::wake_display();
                    }
                    if !*told && since.elapsed() >= Duration::from_secs(3) {
                        *told = true;
                        logln!("{} refused for 3 s: {}", o.name, super::desktop::sessions_said());
                    }
                }
                std::thread::sleep(Duration::from_millis(250));
            }
        }
    }
    pointer.visible(node, false, &cursor);
}

/// The monitor named [name] watched as [node] (a virtual display's), its
/// frames in [latest], until [alive] goes false: found again each time
/// it's taken, as it can move on the desktop.
pub(crate) fn watch_named(name: String, node: u32, latest: Arc<Latest>, cursor: Arc<CursorSlot>, alive: Arc<AtomicBool>) {
    let pointer = Pointer::default();
    let mut said = String::new();
    while alive.load(Ordering::Relaxed) {
        super::desktop::follow_input();
        let found = (|| -> Result<Output> {
            // SAFETY: DXGI enumeration, which ends with an error past the last.
            unsafe {
                let factory: IDXGIFactory1 = CreateDXGIFactory1().context("no DXGI")?;
                let mut a = 0;
                while let Ok(adapter) = factory.EnumAdapters1(a) {
                    a += 1;
                    let mut o = 0;
                    while let Ok(output) = adapter.EnumOutputs(o) {
                        o += 1;
                        let Ok(desc) = output.GetDesc() else { continue };
                        if desc.AttachedToDesktop.as_bool() && super::from_wide(&desc.DeviceName) == name {
                            let r = desc.DesktopCoordinates;
                            return Ok(Output { adapter: adapter.clone(), output, name: name.clone(), rect: (r.left, r.top, r.right - r.left, r.bottom - r.top) });
                        }
                    }
                }
            }
            bail!("{name} isn't on the desktop")
        })();
        let result = found.and_then(|o| {
            let mut d = Duplication::new(&o)?;
            said.clear();
            latest.rate.store(d.rate, Ordering::Relaxed);
            d.run(node, o.rect, &latest, &cursor, &pointer, &alive)
        });
        if let Err(e) = result {
            let e = format!("{e:#}");
            if e != said && crate::diagnostics::on() {
                logln!("virtual display: {e}");
            }
            said = e;
            std::thread::sleep(Duration::from_millis(100));
        }
    }
    pointer.visible(node, false, &cursor);
}

// ---- The picture left on the graphics card ---------------------------------
//
// Copied out to memory, converted to NV12 by the processor and sent back to
// the card for encoding, every frame costs two trips across the bus and a
// conversion: at 4K 60 fps, most of a core. NVIDIA's encoder takes the
// screen's own BGRA textures and converts it itself, so with it the frame
// stays on the card: copied (on the card) into a texture of the capture's
// pool, and encoded from there (encode.rs, Encoder::for_textures). Only for
// one monitor at its own size, upright: anything else goes the memory way.

/// The encoder wants textures (it's NVIDIA's, at the screen's own size; the
/// encoder thread says), and one monitor is shown (the streaming loop says:
/// every monitor at once is put together in memory).
pub static GPU_FRAMES: AtomicBool = AtomicBool::new(false);
pub static GPU_SINGLE: AtomicBool = AtomicBool::new(true);
/// Something went wrong on the card: memory frames for the rest of the run.
pub static GPU_BROKEN: AtomicBool = AtomicBool::new(false);

/// The GPU path is on (it's taken only with NVIDIA's encoder): unless a
/// `no-gpu-path` file is in the agent's settings folder, or
/// PERISCOPE_GPU_PATH is 0 in its environment; and off for good once it's
/// gone wrong.
pub fn gpu_path_on() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        std::env::var("PERISCOPE_GPU_PATH").map_or(true, |v| v != "0") && !crate::access::dir().join("no-gpu-path").exists()
    }) && !GPU_BROKEN.load(Ordering::Relaxed)
}

/// A texture of the capture's pool, reused once nothing holds it.
pub struct PoolTexture(pub ID3D11Texture2D);

/// A frame left on the graphics card: its texture, and the device it's on
/// (the duplication's, shared with the encoder).
#[derive(Clone)]
pub struct WinTexture {
    pub texture: Arc<PoolTexture>,
    pub device: ID3D11Device,
}

// SAFETY: Direct3D 11 devices and resources are free-threaded; the device's
// immediate context is made safe across threads (SetMultithreadProtected)
// before a texture is handed on.
unsafe impl Send for PoolTexture {}
unsafe impl Sync for PoolTexture {}
unsafe impl Send for WinTexture {}
unsafe impl Sync for WinTexture {}

impl WinTexture {
    /// Which device it's on: an encoder made for another (a duplication made
    /// again) is replaced.
    pub fn device_key(&self) -> usize {
        windows::core::Interface::as_raw(&self.device) as usize
    }

    /// Read back into memory, for when the encoder can't take it on the card.
    pub fn to_frame(&self, width: u32, height: u32, captured: Instant) -> Result<Frame> {
        // SAFETY: a staging texture of its own, mapped while its rows are copied.
        unsafe {
            let context = self.device.GetImmediateContext()?;
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            self.texture.0.GetDesc(&mut desc);
            let staging_desc = D3D11_TEXTURE2D_DESC {
                Usage: D3D11_USAGE_STAGING,
                BindFlags: 0,
                CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
                MiscFlags: 0,
                ..desc
            };
            let mut staging = None;
            self.device.CreateTexture2D(&staging_desc, None, Some(&mut staging))?;
            let staging = staging.context("no staging texture")?;
            context.CopyResource(&staging, &self.texture.0);
            let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
            context.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped))?;
            let (w, h) = (width as usize, height as usize);
            let pitch = mapped.RowPitch as usize;
            let src = std::slice::from_raw_parts(mapped.pData as *const u8, pitch * (desc.Height as usize));
            let mut data = vec![0u8; w * h * 4];
            for y in 0..h.min(desc.Height as usize) {
                let n = (w.min(desc.Width as usize)) * 4;
                data[y * w * 4..y * w * 4 + n].copy_from_slice(&src[y * pitch..y * pitch + n]);
            }
            context.Unmap(&staging, 0);
            Ok(Frame { data, width, height, stride: (w * 4) as i32, captured, gpu: None, win_gpu: None })
        }
    }
}

struct Duplication {
    device: ID3D11Device,
    context: ID3D11DeviceContext,
    dup: IDXGIOutputDuplication,
    staging: Option<ID3D11Texture2D>,
    /// The monitor's size as the desktop has it (turned, for a monitor on
    /// its side).
    size: (u32, u32),
    rotation: DXGI_MODE_ROTATION,
    rate: u32,
    shape_buf: Vec<u8>,
    /// Whether a frame has been handed on yet (the first is always copied,
    /// even on a still screen that reports no new present).
    delivered: bool,
    /// Textures for frames left on the card (see [GPU_FRAMES]), and whether
    /// the device's context is safe across threads yet.
    pool: Vec<Arc<PoolTexture>>,
    protected: bool,
}

impl Duplication {
    fn new(o: &Output) -> Result<Self> {
        // SAFETY: a device on the monitor's own graphics card, and its
        // output duplicated for it.
        unsafe {
            let adapter: IDXGIAdapter = o.adapter.cast()?;
            let mut device = None;
            let mut context = None;
            // With the GPU path on, a device the encoder can share (FFmpeg
            // asks it for its video interface); one without, if that fails.
            let video = if gpu_path_on() { D3D11_CREATE_DEVICE_VIDEO_SUPPORT } else { D3D11_CREATE_DEVICE_FLAG(0) };
            let made = D3D11CreateDevice(
                &adapter,
                D3D_DRIVER_TYPE_UNKNOWN,
                HMODULE::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT | video,
                None,
                D3D11_SDK_VERSION,
                Some(&mut device),
                None,
                Some(&mut context),
            );
            if made.is_err() && video.0 != 0 {
                D3D11CreateDevice(
                    &adapter,
                    D3D_DRIVER_TYPE_UNKNOWN,
                    HMODULE::default(),
                    D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                    None,
                    D3D11_SDK_VERSION,
                    Some(&mut device),
                    None,
                    Some(&mut context),
                )
                .context("no Direct3D device")?;
            } else {
                made.context("no Direct3D device")?;
            }
            let (device, context) = (device.context("no device")?, context.context("no context")?);
            let output1: IDXGIOutput1 = o.output.cast()?;
            let dup = output1.DuplicateOutput(&device).context("the screen can't be watched")?;
            let desc = dup.GetDesc();
            let (w, h) = (desc.ModeDesc.Width, desc.ModeDesc.Height);
            let rotation = desc.Rotation;
            // DXGI's rotations: 2 and 4 are a quarter turn either way.
            let size = if rotation.0 == 2 || rotation.0 == 4 { (h, w) } else { (w, h) };
            let r = desc.ModeDesc.RefreshRate;
            let rate = if r.Denominator > 0 { (r.Numerator + r.Denominator / 2) / r.Denominator } else { 60 };
            Ok(Self { device, context, dup, staging: None, size, rotation, rate, shape_buf: Vec::new(), delivered: false, pool: Vec::new(), protected: false })
        }
    }

    fn run(&mut self, node: u32, rect: (i32, i32, i32, i32), latest: &Latest, cursor: &CursorSlot, pointer: &Pointer, alive: &AtomicBool) -> Result<()> {
        let mut last_frame = Instant::now();
        let mut desktop_checked = Instant::now();
        while alive.load(Ordering::Relaxed) {
            // The input moved to another desktop: this duplication is of the
            // old one, so it ends and is made again there.
            if desktop_checked.elapsed() > Duration::from_millis(150) {
                desktop_checked = Instant::now();
                if super::desktop::follow_input() {
                    return Err(anyhow::anyhow!("the input desktop changed"));
                }
            }
            let mut info = DXGI_OUTDUPL_FRAME_INFO::default();
            let mut resource: Option<IDXGIResource> = None;
            // With frames left on the card the device is shared with the
            // encoder, behind its lock, which Windows holds for as long as
            // it waits for a frame here: asked without waiting, and waited
            // for out here, so the encoder never queues behind it.
            let on_card = self.protected && GPU_FRAMES.load(Ordering::Relaxed) && GPU_SINGLE.load(Ordering::Relaxed) && gpu_path_on();
            let wait = if on_card { 0 } else { 100 };
            // SAFETY: each frame acquired is released before the next.
            match unsafe { self.dup.AcquireNextFrame(wait, &mut info, &mut resource) } {
                Ok(()) => {}
                Err(e) if e.code() == DXGI_ERROR_WAIT_TIMEOUT && wait == 0 => {
                    // On the card, the last frame is kept there for the
                    // viewer; a plain grab (in memory) would only make the
                    // encoder start over.
                    std::thread::sleep(Duration::from_millis(2));
                    continue;
                }
                Err(e) if e.code() == DXGI_ERROR_WAIT_TIMEOUT => {
                    // Desktop duplication gives a frame only as the screen
                    // changes, so a still screen (and the first frame on
                    // one) yields nothing. Until it does, the current screen
                    // is grabbed the plain way (GDI), so the viewer always
                    // sees it. Once frames flow, that fast path takes over.
                    if !self.delivered || last_frame.elapsed() > Duration::from_millis(500) {
                        if let Some(frame) = gdi_grab(rect) {
                            latest.put(frame);
                            self.delivered = true;
                            last_frame = Instant::now();
                        }
                    }
                    continue;
                }
                Err(e) => return Err(e.into()),
            }
            let captured = Instant::now();
            let result = self.frame(node, &info, resource, captured, latest, cursor, pointer);
            // SAFETY: the frame acquired above.
            unsafe {
                let _ = self.dup.ReleaseFrame();
            }
            if result.is_ok() {
                last_frame = Instant::now();
            }
            result?;
        }
        Ok(())
    }

    /// The frame copied (on the card) into a free texture of the pool, for
    /// the encoder to take as it is; None when all of them are still held
    /// (it goes the memory way then).
    fn on_card(&mut self, texture: &ID3D11Texture2D, captured: Instant) -> Result<Option<Frame>> {
        // Frames held at once: one waiting, one kept as the last picture, one
        // waiting for the encoder, one being encoded, and room.
        const POOL: usize = 6;
        // SAFETY: textures on this device, copied on its context, which is
        // made safe across threads first (the encoder uses it too).
        unsafe {
            if !self.protected {
                let multithread: ID3D11Multithread = self.context.cast()?;
                let _ = multithread.SetMultithreadProtected(true);
                self.protected = true;
            }
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            texture.GetDesc(&mut desc);
            let same = |t: &PoolTexture| {
                let mut d = D3D11_TEXTURE2D_DESC::default();
                t.0.GetDesc(&mut d);
                (d.Width, d.Height) == (desc.Width, desc.Height)
            };
            self.pool.retain(|t| same(t));
            let free = self.pool.iter().find(|t| Arc::strong_count(t) == 1).cloned();
            let target = match free {
                Some(t) => t,
                None if self.pool.len() < POOL => {
                    let pool_desc = D3D11_TEXTURE2D_DESC {
                        Width: desc.Width,
                        Height: desc.Height,
                        MipLevels: 1,
                        ArraySize: 1,
                        Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                        Usage: D3D11_USAGE_DEFAULT,
                        BindFlags: 0,
                        CPUAccessFlags: 0,
                        MiscFlags: 0,
                    };
                    let mut made = None;
                    self.device.CreateTexture2D(&pool_desc, None, Some(&mut made))?;
                    let t = Arc::new(PoolTexture(made.context("no texture")?));
                    self.pool.push(t.clone());
                    t
                }
                None => return Ok(None),
            };
            self.context.CopyResource(&target.0, texture);
            let (w, h) = (desc.Width, desc.Height);
            Ok(Some(Frame {
                data: Vec::new(),
                width: w,
                height: h,
                stride: (w * 4) as i32,
                captured,
                gpu: None,
                win_gpu: Some(WinTexture { texture: target, device: self.device.clone() }),
            }))
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn frame(
        &mut self,
        node: u32,
        info: &DXGI_OUTDUPL_FRAME_INFO,
        resource: Option<IDXGIResource>,
        captured: Instant,
        latest: &Latest,
        cursor: &CursorSlot,
        pointer: &Pointer,
    ) -> Result<()> {
        // The pointer: where, whether it shows, and its shape when new.
        if info.LastMouseUpdateTime != 0 {
            let visible = info.PointerPosition.Visible.as_bool();
            pointer.visible(node, visible, cursor);
            if visible {
                let p = info.PointerPosition.Position;
                let (w, h) = (f64::from(self.size.0), f64::from(self.size.1));
                cursor.set_place(node, f64::from(p.x).clamp(0.0, w) / w, f64::from(p.y).clamp(0.0, h) / h);
                *cursor.at.lock().unwrap() = Some((node, p.x, p.y));
            }
        }
        if info.PointerShapeBufferSize > 0
            && let Some(shape) = self.pointer_shape(info.PointerShapeBufferSize)
        {
            pointer.shape(shape, cursor);
        }
        if info.LastPresentTime == 0 && self.delivered {
            latest.count_cursor_only();
            return Ok(());
        }
        let Some(resource) = resource else { return Ok(()) };
        let texture: ID3D11Texture2D = resource.cast()?;
        // Left on the card, when the encoder takes it so (see GPU_FRAMES).
        if self.rotation.0 <= 1 && GPU_FRAMES.load(Ordering::Relaxed) && GPU_SINGLE.load(Ordering::Relaxed) && gpu_path_on() {
            match self.on_card(&texture, captured) {
                Ok(Some(frame)) => {
                    latest.put(frame);
                    self.delivered = true;
                    return Ok(());
                }
                // Every texture still held (the encoder is behind): this
                // frame is let go, as a newer one replaces a waiting one
                // anyway; one through memory would make the encoder start
                // over twice.
                Ok(None) => return Ok(()),
                // Gone wrong: through memory, for the rest of the run.
                Err(e) => {
                    logln!("frames on the graphics card failed ({e:#}): frames go through memory from now");
                    GPU_BROKEN.store(true, Ordering::Relaxed);
                    GPU_FRAMES.store(false, Ordering::Relaxed);
                }
            }
        }
        // SAFETY: the frame's texture copied to one the CPU can read, which
        // is mapped while its rows are copied out.
        unsafe {
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            texture.GetDesc(&mut desc);
            if self.staging.is_none() {
                let staging_desc = D3D11_TEXTURE2D_DESC {
                    Width: desc.Width,
                    Height: desc.Height,
                    MipLevels: 1,
                    ArraySize: 1,
                    Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    Usage: D3D11_USAGE_STAGING,
                    BindFlags: 0,
                    CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
                    MiscFlags: 0,
                };
                let mut staging = None;
                self.device.CreateTexture2D(&staging_desc, None, Some(&mut staging))?;
                self.staging = staging;
            }
            let staging = self.staging.as_ref().context("no staging texture")?;
            self.context.CopyResource(staging, &texture);
            let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
            self.context.Map(staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped))?;
            let (tw, th) = (desc.Width as usize, desc.Height as usize);
            let pitch = mapped.RowPitch as usize;
            let src = std::slice::from_raw_parts(mapped.pData as *const u8, pitch * th);
            let (w, h) = (self.size.0 as usize, self.size.1 as usize);
            let mut data = vec![0u8; w * h * 4];
            match self.rotation.0 {
                // Identity (1) or unspecified: rows as they are.
                0 | 1 => {
                    for y in 0..th.min(h) {
                        data[y * w * 4..y * w * 4 + tw.min(w) * 4].copy_from_slice(&src[y * pitch..y * pitch + tw.min(w) * 4]);
                    }
                }
                // Turned: each pixel to its place on the upright picture.
                r => {
                    for sy in 0..th {
                        for sx in 0..tw {
                            let (dx, dy) = match r {
                                2 => (h.saturating_sub(1 + sy).min(w - 1), sx.min(h - 1)),
                                3 => (w.saturating_sub(1 + sx), h.saturating_sub(1 + sy)),
                                _ => (sy.min(w - 1), w.saturating_sub(1 + sx).min(h - 1)),
                            };
                            let (s, d) = (sy * pitch + sx * 4, (dy * w + dx) * 4);
                            if d + 4 <= data.len() {
                                data[d..d + 4].copy_from_slice(&src[s..s + 4]);
                            }
                        }
                    }
                }
            }
            self.context.Unmap(staging, 0);
            latest.put(Frame { data, width: w as u32, height: h as u32, stride: (w * 4) as i32, captured, gpu: None, win_gpu: None });
            self.delivered = true;
        }
        Ok(())
    }

    /// The pointer's new shape, as straight RGBA.
    fn pointer_shape(&mut self, size: u32) -> Option<CursorShape> {
        self.shape_buf.resize(size as usize, 0);
        let mut needed = 0u32;
        let mut info = DXGI_OUTDUPL_POINTER_SHAPE_INFO::default();
        // SAFETY: the buffer is the size the frame said.
        unsafe {
            self.dup
                .GetFramePointerShape(size, self.shape_buf.as_mut_ptr().cast(), &mut needed, &mut info)
                .ok()?;
        }
        shape_rgba(&self.shape_buf, &info)
    }
}

/// A pointer shape as DXGI gives it (monochrome, color, or masked color)
/// as straight RGBA. What Windows draws by inverting the screen under it
/// (the text cursor) is drawn black, edged in white, so it shows on any
/// background.
fn shape_rgba(buf: &[u8], info: &DXGI_OUTDUPL_POINTER_SHAPE_INFO) -> Option<CursorShape> {
    let (w, pitch) = (info.Width as usize, info.Pitch as usize);
    let mut h = info.Height as usize;
    let mut rgba = Vec::new();
    match info.Type {
        // Monochrome: an AND mask, then an XOR mask, one bit a pixel.
        1 => {
            h /= 2;
            let bit = |row: usize, x: usize| buf.get(row * pitch + x / 8).is_some_and(|b| b & (0x80 >> (x % 8)) != 0);
            for y in 0..h {
                for x in 0..w {
                    let (and, xor) = (bit(y, x), bit(y + h, x));
                    rgba.extend_from_slice(match (and, xor) {
                        (false, false) => &[0, 0, 0, 255],
                        (false, true) => &[255, 255, 255, 255],
                        (true, false) => &[0, 0, 0, 0],
                        (true, true) => &[0, 0, 0, 255],
                    });
                }
            }
        }
        // Color: BGRA with straight alpha.
        2 => {
            for y in 0..h {
                for x in 0..w {
                    let p = buf.get(y * pitch + x * 4..y * pitch + x * 4 + 4)?;
                    rgba.extend_from_slice(&[p[2], p[1], p[0], p[3]]);
                }
            }
        }
        // Masked color: alpha 0 is the color, 255 is "invert the screen".
        4 => {
            for y in 0..h {
                for x in 0..w {
                    let p = buf.get(y * pitch + x * 4..y * pitch + x * 4 + 4)?;
                    if p[3] == 0 {
                        rgba.extend_from_slice(&[p[2], p[1], p[0], 255]);
                    } else if p[0] | p[1] | p[2] == 0 {
                        rgba.extend_from_slice(&[0, 0, 0, 0]);
                    } else {
                        rgba.extend_from_slice(&[0, 0, 0, 255]);
                    }
                }
            }
        }
        _ => return None,
    }
    if w == 0 || h == 0 {
        return None;
    }
    Some(CursorShape {
        width: w as u16,
        height: h as u16,
        hot_x: (info.HotSpot.x.max(0) as usize).min(w - 1) as u16,
        hot_y: (info.HotSpot.y.max(0) as usize).min(h - 1) as u16,
        rgba,
    })
}

/// The current screen of the monitor at [rect] (its desktop coordinates),
/// grabbed with GDI: slower than desktop duplication and without the
/// hardware cursor, used only while duplication is idle so a still screen
/// still reaches the viewer.
fn gdi_grab(rect: (i32, i32, i32, i32)) -> Option<Frame> {
    use windows::Win32::Graphics::Gdi::{
        BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BitBlt, CAPTUREBLT, CreateCompatibleBitmap, CreateCompatibleDC,
        DIB_RGB_COLORS, DeleteDC, DeleteObject, GetDC, GetDIBits, ReleaseDC, SRCCOPY, SelectObject,
    };
    use windows::Win32::Foundation::HWND;
    let (x, y, w, h) = rect;
    let (w, h) = (w.max(1) as usize, h.max(1) as usize);
    // SAFETY: GDI objects made and freed here; the buffer is sized w*h*4.
    unsafe {
        let screen = GetDC(Some(HWND::default()));
        if screen.is_invalid() {
            return None;
        }
        let mem = CreateCompatibleDC(Some(screen));
        let bitmap = CreateCompatibleBitmap(screen, w as i32, h as i32);
        let old = SelectObject(mem, bitmap.into());
        let copied = BitBlt(mem, 0, 0, w as i32, h as i32, Some(screen), x, y, SRCCOPY | CAPTUREBLT).is_ok();
        let mut data = vec![0u8; w * h * 4];
        let mut info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: w as i32,
                // Negative: top-down, so rows are in order.
                biHeight: -(h as i32),
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let got = copied
            && GetDIBits(mem, bitmap, 0, h as u32, Some(data.as_mut_ptr().cast()), &mut info, DIB_RGB_COLORS) != 0;
        SelectObject(mem, old);
        let _ = DeleteObject(bitmap.into());
        let _ = DeleteDC(mem);
        ReleaseDC(Some(HWND::default()), screen);
        got.then(|| Frame { data, width: w as u32, height: h as u32, stride: (w * 4) as i32, captured: Instant::now(), gpu: None, win_gpu: None })
    }
}
