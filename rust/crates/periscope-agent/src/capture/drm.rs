//! The screen and input of whatever is in front on a seat, whichever
//! compositor or greeter that is, for the system service: the kernel's
//! display framebuffers, read as root, and uinput for input. It is how a
//! Wayland sign-in screen (GDM's, SDDM's Wayland greeter), a lock screen and
//! any Wayland session can be reached before and between people signing in,
//! where there is no portal to ask.
//!
//! Each active display controller (CRTC) is polled for the framebuffer it
//! scans out; a changed one is exported as a DMA-BUF (needs CAP_SYS_ADMIN, which
//! the service has), imported as a VAAPI surface, converted to NV12 by the GPU's
//! video processor and handed on as a GPU frame, as the portal path does
//! (gpu.rs): the pixels never pass through the processor. Where VA-API can't
//! take it, the framebuffer is read into memory instead: mapped, in a virtual
//! machine (drm_memory.rs), or through the card's OpenGL, with NVIDIA's own
//! driver (drm_gl.rs). The hardware pointer is a plane of its own and isn't in
//! the picture; the viewer draws its own.
//! Input is two uinput devices: an absolute pointer and a keyboard.

use std::collections::HashMap;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use evdev::uinput::VirtualDevice;
use evdev::{AbsInfo, AbsoluteAxisCode, AttributeSet, EventType, InputEvent as Ev, KeyCode, RelativeAxisCode, UinputAbsSetup};
use periscope_stream::wire::InputEvent;

use super::drm_memory::Reader;
use super::{Capture, CursorSlot, Frame, InputTally, Latest, Monitor, View, bounds, locate};

// The kernel's DRM ioctls (drm.h, drm_mode.h), by hand: nothing else needs them.
pub(super) const fn iowr(nr: u64, size: usize) -> libc::c_ulong {
    ((3u64 << 30) | ((size as u64) << 16) | ((b'd' as u64) << 8) | nr) as libc::c_ulong
}

const fn iow(nr: u64, size: usize) -> libc::c_ulong {
    ((1u64 << 30) | ((size as u64) << 16) | ((b'd' as u64) << 8) | nr) as libc::c_ulong
}

#[repr(C)]
#[derive(Default)]
struct CardRes {
    fb_id_ptr: u64,
    crtc_id_ptr: u64,
    connector_id_ptr: u64,
    encoder_id_ptr: u64,
    count_fbs: u32,
    count_crtcs: u32,
    count_connectors: u32,
    count_encoders: u32,
    min_width: u32,
    max_width: u32,
    min_height: u32,
    max_height: u32,
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct ModeInfo {
    clock: u32,
    hdisplay: u16,
    hsync_start: u16,
    hsync_end: u16,
    htotal: u16,
    hskew: u16,
    vdisplay: u16,
    vsync_start: u16,
    vsync_end: u16,
    vtotal: u16,
    vscan: u16,
    vrefresh: u32,
    flags: u32,
    kind: u32,
    name: [u8; 32],
}

#[repr(C)]
#[derive(Default)]
struct CrtcInfo {
    set_connectors_ptr: u64,
    count_connectors: u32,
    crtc_id: u32,
    fb_id: u32,
    x: u32,
    y: u32,
    gamma_size: u32,
    mode_valid: u32,
    mode: ModeInfo,
}

#[repr(C)]
#[derive(Default)]
struct Fb2 {
    fb_id: u32,
    width: u32,
    height: u32,
    pixel_format: u32,
    flags: u32,
    handles: [u32; 4],
    pitches: [u32; 4],
    offsets: [u32; 4],
    modifier: [u64; 4],
}

#[repr(C)]
#[derive(Default)]
struct PrimeHandle {
    handle: u32,
    flags: u32,
    fd: i32,
}

#[repr(C)]
#[derive(Default)]
pub(super) struct GemClose {
    pub(super) handle: u32,
    pub(super) pad: u32,
}

const GETRESOURCES: libc::c_ulong = iowr(0xA0, std::mem::size_of::<CardRes>());
const GETCRTC: libc::c_ulong = iowr(0xA1, std::mem::size_of::<CrtcInfo>());
const GETFB2: libc::c_ulong = iowr(0xCE, std::mem::size_of::<Fb2>());
const PRIME_HANDLE_TO_FD: libc::c_ulong = iowr(0x2D, std::mem::size_of::<PrimeHandle>());
/// DRM_IOCTL_DROP_MASTER.
const DROP_MASTER: libc::c_ulong = 0x641F;
pub(super) const GEM_CLOSE: libc::c_ulong = iow(0x09, std::mem::size_of::<GemClose>());

pub(super) fn ioctl<T>(fd: RawFd, request: libc::c_ulong, arg: &mut T) -> std::io::Result<()> {
    loop {
        // SAFETY: [arg] is the struct this request is defined for, alive for the call.
        let r = unsafe { libc::ioctl(fd, request, arg as *mut T) };
        if r == 0 {
            return Ok(());
        }
        let e = std::io::Error::last_os_error();
        if e.kind() != std::io::ErrorKind::Interrupted {
            return Err(e);
        }
    }
}

/// An open display device (/dev/dri/cardN).
pub struct Card {
    pub path: String,
    fd: Arc<OwnedFd>,
}

/// The display devices on this computer, opened.
pub fn cards() -> Vec<Card> {
    let mut found: Vec<Card> = std::fs::read_dir("/dev/dri")
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().starts_with("card"))
        .filter_map(|e| {
            let path = e.path();
            let file = std::fs::OpenOptions::new().read(true).write(true).open(&path).ok()?;
            // The first to open a display with no desktop on it is given
            // charge of it, and a desktop starting then couldn't have it. An
            // error is the usual case: it wasn't ours.
            // SAFETY: a request with no argument, on the device just opened.
            unsafe { libc::ioctl(file.as_raw_fd(), DROP_MASTER) };
            Some(Card { path: path.display().to_string(), fd: Arc::new(file.into()) })
        })
        .collect();
    found.sort_by(|a, b| a.path.cmp(&b.path));
    found
}

/// What a display controller scans out now.
#[derive(Debug, Clone, Copy)]
pub struct Scanout {
    pub crtc: u32,
    pub fb: u32,
    pub width: u32,
    pub height: u32,
    pub refresh: u32,
}

impl Card {
    /// The controllers (CRTC ids) this device has.
    fn crtc_ids(&self) -> Result<Vec<u32>> {
        let mut res = CardRes::default();
        ioctl(self.fd.as_raw_fd(), GETRESOURCES, &mut res).context("can't read the display resources")?;
        let mut crtcs = vec![0u32; res.count_crtcs as usize];
        let mut res = CardRes { crtc_id_ptr: crtcs.as_mut_ptr() as u64, count_crtcs: crtcs.len() as u32, ..Default::default() };
        ioctl(self.fd.as_raw_fd(), GETRESOURCES, &mut res).context("can't read the display controllers")?;
        crtcs.truncate(res.count_crtcs as usize);
        Ok(crtcs)
    }

    /// The controllers that show something now.
    pub fn scanouts(&self) -> Result<Vec<Scanout>> {
        let mut out = Vec::new();
        for id in self.crtc_ids()? {
            let mut c = CrtcInfo { crtc_id: id, ..Default::default() };
            if ioctl(self.fd.as_raw_fd(), GETCRTC, &mut c).is_err() || c.mode_valid == 0 || c.fb_id == 0 {
                continue;
            }
            out.push(Scanout {
                crtc: id,
                fb: c.fb_id,
                width: u32::from(c.mode.hdisplay),
                height: u32::from(c.mode.vdisplay),
                refresh: c.mode.vrefresh.max(1),
            });
        }
        Ok(out)
    }

    #[cfg(test)]
    pub(super) fn opened(path: &str, fd: OwnedFd) -> Self {
        Self { path: path.to_owned(), fd: Arc::new(fd) }
    }

    /// The device, open.
    pub(super) fn fd(&self) -> &Arc<OwnedFd> {
        &self.fd
    }

    /// The framebuffer [fb]'s layout: its format, size, pitch, offset and
    /// modifier, and a handle to its buffer, the caller's to close
    /// (CAP_SYS_ADMIN).
    pub(super) fn layout(&self, fb: u32) -> Result<Layout> {
        let mut f = Fb2 { fb_id: fb, ..Default::default() };
        ioctl(self.fd.as_raw_fd(), GETFB2, &mut f).context("can't read the framebuffer")?;
        let handle = f.handles[0];
        // Each handle GETFB2 returned is ours to close; only the first is used.
        for h in f.handles[1..].iter().copied().filter(|h| *h != 0 && *h != handle) {
            let mut close = GemClose { handle: h, pad: 0 };
            let _ = ioctl(self.fd.as_raw_fd(), GEM_CLOSE, &mut close);
        }
        if handle == 0 {
            bail!("the kernel won't give out the framebuffer's buffer (this needs to run as root)");
        }
        Ok(Layout {
            handle,
            width: f.width,
            height: f.height,
            format: f.pixel_format,
            pitch: f.pitches[0],
            offset: f.offsets[0],
            modifier: (f.flags & 2 != 0).then_some(f.modifier[0]),
        })
    }

    /// As [layout], with a DMA-BUF of the framebuffer's pixels in place of
    /// the handle.
    pub fn framebuffer(&self, fb: u32) -> Result<Framebuffer> {
        let l = self.layout(fb)?;
        let exported = self.export(l.handle);
        self.close(l.handle);
        Ok(Framebuffer {
            fd: exported?,
            width: l.width,
            height: l.height,
            format: l.format,
            pitch: l.pitch,
            offset: l.offset,
            // Linear (0) when the buffer says nothing of its layout.
            modifier: l.modifier.unwrap_or(0),
        })
    }

    /// The framebuffer [fb]'s every buffer (CAP_SYS_ADMIN).
    pub(super) fn buffers(&self, fb: u32) -> Result<Buffers> {
        let mut f = Fb2 { fb_id: fb, ..Default::default() };
        ioctl(self.fd.as_raw_fd(), GETFB2, &mut f).context("can't read the framebuffer")?;
        if f.handles[0] == 0 {
            bail!("the kernel won't give out the framebuffer's buffer (this needs to run as root)");
        }
        let planes: Result<Vec<_>> =
            (0..4).filter(|i| f.handles[*i] != 0).map(|i| Ok((self.export(f.handles[i])?, f.offsets[i], f.pitches[i]))).collect();
        // Planes in one buffer share its handle: closed once each.
        let mut handles: Vec<u32> = f.handles.into_iter().filter(|h| *h != 0).collect();
        handles.sort_unstable();
        handles.dedup();
        for h in handles {
            self.close(h);
        }
        Ok(Buffers {
            width: f.width,
            height: f.height,
            format: f.pixel_format,
            modifier: (f.flags & 2 != 0).then_some(f.modifier[0]),
            planes: planes?,
        })
    }

    /// A DMA-BUF of the buffer [handle] is.
    fn export(&self, handle: u32) -> Result<OwnedFd> {
        let mut prime = PrimeHandle { handle, flags: libc::O_CLOEXEC as u32, fd: -1 };
        ioctl(self.fd.as_raw_fd(), PRIME_HANDLE_TO_FD, &mut prime).context("can't export the framebuffer")?;
        // SAFETY: the kernel just made this descriptor for us.
        Ok(unsafe { OwnedFd::from_raw_fd(prime.fd) })
    }

    fn close(&self, handle: u32) {
        let _ = ioctl(self.fd.as_raw_fd(), GEM_CLOSE, &mut GemClose { handle, pad: 0 });
    }
}

/// How a framebuffer's pixels lie in its buffer.
#[derive(Debug, Clone, Copy)]
pub(super) struct Layout {
    pub(super) handle: u32,
    pub(super) width: u32,
    pub(super) height: u32,
    pub(super) format: u32,
    pub(super) pitch: u32,
    pub(super) offset: u32,
    /// None where the driver has no modifiers.
    pub(super) modifier: Option<u64>,
}

/// A framebuffer as exported: its DMA-BUF and layout.
pub struct Framebuffer {
    pub fd: OwnedFd,
    pub width: u32,
    pub height: u32,
    pub format: u32,
    pub pitch: u32,
    pub offset: u32,
    pub modifier: u64,
}

/// A framebuffer's every buffer, as exported: for a driver that is handed
/// them back (drm_gl.rs), whose compression may take more than one.
pub(super) struct Buffers {
    pub(super) width: u32,
    pub(super) height: u32,
    pub(super) format: u32,
    /// None where the driver has no modifiers.
    pub(super) modifier: Option<u64>,
    /// Each plane's DMA-BUF, offset and pitch.
    pub(super) planes: Vec<(OwnedFd, u32, u32)>,
}

/// A fourcc as the four letters it is.
pub fn fourcc(f: u32) -> String {
    f.to_le_bytes().iter().map(|b| if b.is_ascii_graphic() { *b as char } else { '?' }).collect()
}

/// What `periscope-agent drm-info` prints: each display device, what it
/// scans out and (as root) how that buffer is laid out and whether the GPU can
/// take it. Reads nothing of what is on the screen.
pub fn info() -> Result<()> {
    let cards = cards();
    if cards.is_empty() {
        bail!("no display devices in /dev/dri (or none this user may open)");
    }
    let root = unsafe { libc::geteuid() } == 0;
    if root && !crate::hostd::system_mode() {
        println!("(outside the service, which may use only the devices its unit names: its log says what it could use)");
    }
    println!("running as {}", if root { "root" } else { "an ordinary user: framebuffer details need root" });
    let gpu = crate::gpu::gpu();
    println!("GPU path (VAAPI): {}", if gpu.is_some() { "available" } else { "not available" });
    nvidia_info();
    for card in &cards {
        println!("{} ({}):", card.path, super::drm_memory::driver(card.fd.as_raw_fd()));
        match card.scanouts() {
            Ok(list) if list.is_empty() => println!("  nothing is being scanned out"),
            Ok(list) => {
                for s in list {
                    println!("  controller {}: {}x{} at {} Hz, framebuffer {}", s.crtc, s.width, s.height, s.refresh, s.fb);
                    match card.framebuffer(s.fb) {
                        Ok(fb) => {
                            println!(
                                "    {}x{} {}, pitch {}, offset {}, modifier {:#x}",
                                fb.width,
                                fb.height,
                                fourcc(fb.format),
                                fb.pitch,
                                fb.offset,
                                fb.modifier
                            );
                            if let Some(gpu) = gpu {
                                match import(gpu, &fb) {
                                    Ok(surface) => {
                                        println!("    the GPU imports it: yes");
                                        gpu.release(surface);
                                    }
                                    Err(e) => println!("    the GPU imports it: no ({e:#})"),
                                }
                            }
                            read_info(card, s.fb, &fb);
                        }
                        Err(e) => println!("    {e:#}"),
                    }
                }
            }
            Err(e) => println!("  {e:#}"),
        }
    }
    for codec in [crate::encode::VideoCodec::H264, crate::encode::VideoCodec::H265] {
        match crate::encode::Encoder::fitting_codec(1920, 1080, 60, 10_000_000, (1920, 1080), 2, codec) {
            Ok(e) => println!("{}: {}", codec.label(), e.name()),
            Err(e) => println!("{}: none ({e:#})", codec.label()),
        }
    }
    Ok(())
}

/// NVIDIA's driver, where it's here, and whether its devices open.
fn nvidia_info() {
    let Ok(version) = std::fs::read_to_string("/proc/driver/nvidia/version") else { return };
    println!("{}", version.lines().next().unwrap_or("NVIDIA's driver"));
    println!("  its devices: {}", crate::encode::nvidia_devices());
}

/// How the framebuffer [id] (laid out as [fb]) is read into memory: the
/// driver's OpenGL where that's the way, how long a picture takes, and
/// whether there's anything in it. Nothing of the picture itself.
fn read_info(card: &Card, id: u32, fb: &Framebuffer) {
    let mut reader = Reader::new(card);
    if reader.on_card() {
        match reader.drawer(card) {
            Ok(d) => {
                println!("    OpenGL: {}", d.name);
                match d.layouts(fb.format) {
                    Some(l) => println!("    it takes {} layouts of {}, this one {}", l.len(), fourcc(fb.format), if l.contains(&fb.modifier) { "among them" } else { "not listed" }),
                    None => println!("    it doesn't say which layouts of {} it takes", fourcc(fb.format)),
                }
            }
            Err(e) => println!("    OpenGL: no ({e:#})"),
        }
    }
    let mut times = Vec::new();
    for _ in 0..20 {
        let started = Instant::now();
        match reader.read(card, id) {
            Ok(f) => {
                times.push(started.elapsed());
                if times.len() == 1 {
                    let first = &f.data[..3];
                    let blank = f.data.chunks_exact(4).all(|p| &p[..3] == first);
                    println!("    read into memory: yes{}", if blank { ", but it's all one color" } else { "" });
                }
            }
            Err(e) => {
                println!("    read into memory: no ({e:#})");
                break;
            }
        }
    }
    times.sort_unstable();
    if let Some(middle) = times.get(times.len() / 2) {
        println!("    a picture takes {:.1} ms", middle.as_secs_f64() * 1e3);
    }
}

/// Imports [fb] as a VAAPI surface.
fn import(gpu: &crate::gpu::Gpu, fb: &Framebuffer) -> Result<crate::va::VASurfaceID> {
    gpu.import_drm(fb.fd.as_raw_fd(), fb.width, fb.height, fb.pitch, fb.offset, fb.modifier, fb.format)
}

/// What `periscope-agent drm-grab FILE.ppm` does: one frame of the first
/// screen, through the same GPU path a session uses, saved as a picture.
pub fn grab_one(path: &str) -> Result<()> {
    let Some(gpu) = through_gpu(&cards()) else { return grab_one_from_memory(path) };
    let vpp = crate::gpu::Vpp::new(gpu)?;
    for card in cards() {
        let Some(s) = card.scanouts()?.into_iter().next() else { continue };
        let fb = card.framebuffer(s.fb)?;
        let surface = import(gpu, &fb)?;
        let pool = crate::gpu::Pool::new(gpu, fb.width, fb.height)?;
        let frame = pool.get()?;
        vpp.blit(surface, (fb.width, fb.height), frame.surface(), crate::gpu::Rect { x: 0, y: 0, w: fb.width, h: fb.height })?;
        gpu.sync(frame.surface())?;
        let (rgb, w, h) = frame.to_rgb()?;
        let mut file = format!("P6\n{w} {h}\n255\n").into_bytes();
        file.extend_from_slice(&rgb);
        std::fs::write(path, file)?;
        gpu.release(surface);
        println!("saved {w}x{h} to {path} ({}, modifier {:#x})", fourcc(fb.format), fb.modifier);
        return Ok(());
    }
    bail!("no screen is being scanned out")
}

/// As [grab_one], where there's no GPU path.
fn grab_one_from_memory(path: &str) -> Result<()> {
    for card in cards() {
        let Some(s) = card.scanouts()?.into_iter().next() else { continue };
        let frame = Reader::new(&card).read(&card, s.fb)?;
        let mut file = format!("P6\n{} {}\n255\n", frame.width, frame.height).into_bytes();
        for p in frame.data.chunks_exact(4) {
            file.extend_from_slice(&[p[2], p[1], p[0]]);
        }
        std::fs::write(path, file)?;
        println!("saved {}x{} to {path} (read into memory)", frame.width, frame.height);
        return Ok(());
    }
    bail!("no screen is being scanned out")
}

/// One screen being watched: its device, controller and the buffers seen.
struct Watched {
    card: usize,
    crtc: u32,
    size: (u32, u32),
    last_fb: u32,
    last_put: Instant,
}

/// The imported framebuffers of a device, by framebuffer id: a compositor
/// flips between a few, so each is exported and imported once.
struct Imports {
    by_fb: HashMap<u32, (OwnedFd, crate::va::VASurfaceID, (u32, u32), u32)>,
}

/// What the viewer is told where neither way can read the screen.
const CANT_READ: &str = "this computer's graphics driver can't read a Wayland screen for the whole-computer install. Install the agent with Just Me instead (Add Computer, Linux), which doesn't need it to";

/// The GPU path, where it takes what every screen shows. It can be there and
/// not: VA-API on one graphics card, the screens on another (NVIDIA's own
/// driver beside a processor's graphics), whose layout it doesn't know. Then
/// it's None, if the screens can be read into memory instead.
fn through_gpu(cards: &[Card]) -> Option<&'static crate::gpu::Gpu> {
    let gpu = crate::gpu::gpu().filter(|_| !super::drm_gl::forced())?;
    let mut refused = None;
    for card in cards {
        // Never asked: another card's VA-API may take NVIDIA's buffer without
        // knowing its layout, and show nothing or nonsense.
        if super::drm_memory::driver(card.fd.as_raw_fd()) == "nvidia-drm" && card.scanouts().is_ok_and(|s| !s.is_empty()) {
            logln!("{} is NVIDIA's own driver's: its screens don't go through VA-API", card.path);
            return None;
        }
        for s in card.scanouts().unwrap_or_default() {
            let Ok(fb) = card.framebuffer(s.fb) else { continue };
            match import(gpu, &fb) {
                Ok(surface) => gpu.release(surface),
                Err(e) => refused = Some((format!("{}, {} modifier {:#x}", card.path, fourcc(fb.format), fb.modifier), e)),
            }
        }
    }
    let Some((what, why)) = refused else { return Some(gpu) };
    if unreadable(cards).is_some() {
        return Some(gpu);
    }
    logln!("VA-API can't take the screen ({what}: {why:#})");
    None
}

/// Why no screen can be read into memory; None when one can, or when nothing
/// is shown now.
fn unreadable(cards: &[Card]) -> Option<anyhow::Error> {
    let mut why = None;
    for card in cards {
        let mut reader = Reader::new(card);
        for s in card.scanouts().unwrap_or_default() {
            match reader.read(card, s.fb) {
                Ok(_) => return None,
                Err(e) => why = Some(e),
            }
        }
    }
    why
}

pub fn start_remote() -> Result<Capture> {
    crate::block::ON_DRM.store(true, std::sync::atomic::Ordering::Relaxed);
    let cards = cards();
    if cards.is_empty() {
        bail!("no display devices to read");
    }
    // Without the GPU path the framebuffers are read into memory, where they
    // can be: tried here, so that a computer whose can't says so now.
    let gpu = through_gpu(&cards);
    if gpu.is_none() {
        if let Some(e) = unreadable(&cards) {
            return Err(e.context(CANT_READ));
        }
        logln!("no GPU path: reading the display's framebuffers into memory");
    }
    let mut watched = Vec::new();
    let mut monitors = Vec::new();
    let mut left = 0;
    for (ci, card) in cards.iter().enumerate() {
        for s in card.scanouts().unwrap_or_default() {
            logln!("monitor {}: {}x{} at {left},0 ({} controller {}, DRM/KMS)", monitors.len() + 1, s.width, s.height, card.path, s.crtc);
            let latest = Arc::new(Latest::default());
            latest.rate.store(s.refresh, Ordering::Relaxed);
            monitors.push(Monitor { node: s.crtc, x: left, y: 0, width: s.width, height: s.height, latest });
            watched.push(Watched { card: ci, crtc: s.crtc, size: (s.width, s.height), last_fb: 0, last_put: Instant::now() - Duration::from_secs(1) });
            left += s.width as i32;
        }
    }
    if monitors.is_empty() {
        bail!("nothing is being scanned out");
    }
    let monitors = Arc::new(monitors);
    let alive = Arc::new(AtomicBool::new(true));
    let cursor = Arc::new(CursorSlot::default());
    let view = Arc::new(Mutex::new(View::All));
    {
        let (monitors, alive) = (monitors.clone(), alive.clone());
        std::thread::Builder::new().name("drm capture".into()).spawn(move || {
            let ended = match gpu {
                Some(gpu) => grab(gpu, cards, watched, &monitors, &alive),
                None => grab_from_memory(&cards, watched, &monitors, &alive),
            };
            if let Err(e) = ended {
                logln!("DRM capture ended: {e:#}");
            }
            alive.store(false, Ordering::Relaxed);
        })?;
    }
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    {
        let (monitors, view, alive) = (monitors.clone(), view.clone(), alive.clone());
        let mut input = Uinput::new().context("can't make input devices (needs /dev/uinput)")?;
        std::thread::Builder::new().name("drm input".into()).spawn(move || {
            let mut heard = InputTally::default();
            let mut held = None;
            while let Some(ev) = held.take().or_else(|| rx.blocking_recv()) {
                let ev = crate::capture::fold_moves(ev, &mut rx, &mut held);
                if !alive.load(Ordering::Relaxed) {
                    break;
                }
                if let Err(e) = input.drive(ev, &monitors, &view, &mut heard) {
                    logln!("drm input: {e:#}");
                }
                heard.report(&monitors);
            }
            input.release_all();
        })?;
    }
    // Framebuffers say nothing of the pointer or the windows.
    crate::follow::set_able(false, false);
    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display: Arc::default(),
        alive: alive.clone(),
        _session: Box::new(Stopper(alive)),
    })
}

struct Stopper(Arc<AtomicBool>);

impl Drop for Stopper {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Relaxed);
    }
}

/// Pictures in a row that can't be read before the capture gives up: a few
/// seconds' worth (each is tried once a frame).
const GIVE_UP: u32 = 180;

/// Why a monitor's picture couldn't be read.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Miss {
    /// Its framebuffer couldn't be looked up: passing (a VT switch from the
    /// greeter to the session, say), so taking the screen again may help.
    Lookup,
    /// The graphics card can't take it (its format or modifier): the same
    /// again, however often it's taken.
    Import,
}

/// Each monitor's misses in a row, the last one's kind, and why.
struct Misses {
    each: Vec<(u32, Option<Miss>)>,
    why: String,
}

impl Misses {
    fn new(monitors: usize) -> Self {
        Self { each: vec![(0, None); monitors], why: String::new() }
    }

    fn missed(&mut self, monitor: usize, kind: Miss, why: String) {
        let m = &mut self.each[monitor];
        *m = (m.0 + 1, Some(kind));
        self.why = why;
    }

    fn read(&mut self, monitor: usize) {
        self.each[monitor] = (0, None);
    }

    /// Once no monitor's picture can be read: why, and whether taking the
    /// screen again can't help (every monitor's last miss was the card's).
    fn verdict(&mut self) -> Option<(String, bool)> {
        if self.each.is_empty() || self.each.iter().any(|(n, _)| *n < GIVE_UP) {
            return None;
        }
        let last = self.each.iter().all(|(_, kind)| *kind == Some(Miss::Import));
        Some((std::mem::take(&mut self.why), last))
    }
}

fn grab(
    gpu: &'static crate::gpu::Gpu,
    cards: Vec<Card>,
    mut watched: Vec<Watched>,
    monitors: &[Monitor],
    alive: &AtomicBool,
) -> Result<()> {
    let vpp = crate::gpu::Vpp::new(gpu)?;
    let mut pools: Vec<Option<crate::gpu::Pool>> = watched.iter().map(|_| None).collect();
    let mut imports: Vec<Imports> = cards.iter().map(|_| Imports { by_fb: HashMap::new() }).collect();
    let rate = monitors.iter().map(|m| m.latest.rate()).max().unwrap_or(60).clamp(24, 144);
    let tick = Duration::from_micros(1_000_000 / u64::from(rate));
    let mut next = Instant::now();
    let mut failures = 0u32;
    // Each monitor's pictures that couldn't be read one after another (see
    // Misses): once no monitor's can be, the capture ends rather than show
    // black for good.
    let mut misses = Misses::new(watched.len());
    while alive.load(Ordering::Relaxed) {
        if let Some((why, last)) = misses.verdict() {
            crate::capture::ended(why, last);
            alive.store(false, Ordering::Relaxed);
            break;
        }
        for (i, w) in watched.iter_mut().enumerate() {
            let card = &cards[w.card];
            let mut c = CrtcInfo { crtc_id: w.crtc, ..Default::default() };
            if ioctl(card.fd.as_raw_fd(), GETCRTC, &mut c).is_err() || c.mode_valid == 0 || c.fb_id == 0 {
                continue;
            }
            // A flip is a new picture; with none, one now and then anyway, for
            // a buffer drawn into in place.
            if c.fb_id == w.last_fb && w.last_put.elapsed() < Duration::from_millis(250) {
                continue;
            }
            let (src, size) = match imports[w.card].by_fb.get(&c.fb_id) {
                Some((_, s, size, _)) => (*s, *size),
                None => {
                    let fb = match card.framebuffer(c.fb_id) {
                        Ok(fb) => fb,
                        Err(e) => {
                            failures += 1;
                            misses.missed(i, Miss::Lookup, format!("the screen's picture couldn't be read ({e:#})"));
                            if failures <= 3 {
                                logln!("DRM capture: {e:#}");
                            }
                            continue;
                        }
                    };
                    let surface = match import(gpu, &fb) {
                        Ok(s) => s,
                        Err(e) => {
                            failures += 1;
                            misses.missed(i, Miss::Import, format!("the graphics card can't read the screen's picture here ({} modifier {:#x})", fourcc(fb.format), fb.modifier));
                            if failures <= 3 {
                                logln!("DRM capture: the GPU can't take this buffer ({} modifier {:#x}): {e:#}", fourcc(fb.format), fb.modifier);
                            }
                            continue;
                        }
                    };
                    let size = (fb.width, fb.height);
                    // The compositor reuses a few buffers; more than that is a
                    // new swapchain, so the old ones go.
                    if imports[w.card].by_fb.len() >= 12 {
                        for (_, (_, s, _, _)) in imports[w.card].by_fb.drain() {
                            gpu.release(s);
                        }
                    }
                    imports[w.card].by_fb.insert(c.fb_id, (fb.fd, surface, size, fb.format));
                    (surface, size)
                }
            };
            if pools[i].as_ref().is_none_or(|p| (p.width, p.height) != size) {
                pools[i] = Some(crate::gpu::Pool::new(gpu, size.0, size.1)?);
            }
            let dst = pools[i].as_ref().unwrap().get()?;
            vpp.blit(src, size, dst.surface(), crate::gpu::Rect { x: 0, y: 0, w: size.0, h: size.1 })?;
            gpu.sync(dst.surface())?;
            monitors[i].latest.put(Frame {
                data: Vec::new(),
                width: size.0,
                height: size.1,
                stride: 0,
                captured: Instant::now(),
                gpu: Some(vec![crate::gpu::Placed { frame: Arc::new(dst), size, at: (0, 0) }]),
            });
            misses.read(i);
            w.last_fb = c.fb_id;
            w.last_put = Instant::now();
            w.size = size;
        }
        next += tick;
        let now = Instant::now();
        if next > now {
            std::thread::sleep(next - now);
        } else {
            next = now;
        }
    }
    for card in imports {
        for (_, (_, s, _, _)) in card.by_fb {
            gpu.release(s);
        }
    }
    Ok(())
}

/// As [grab], with no GPU path: each picture copied out of its framebuffer
/// into memory, for the encoder to take from there.
fn grab_from_memory(cards: &[Card], mut watched: Vec<Watched>, monitors: &[Monitor], alive: &AtomicBool) -> Result<()> {
    let rate = monitors.iter().map(|m| m.latest.rate()).max().unwrap_or(60);
    let mut readers: Vec<Reader> = cards.iter().map(Reader::new).collect();
    // A virtual machine's processor has the encoding to do as well.
    let most = if watched.iter().any(|w| readers[w.card].on_card()) { 144 } else { 60 };
    let tick = Duration::from_micros(1_000_000 / u64::from(rate.clamp(24, most)));
    let mut next = Instant::now();
    let mut said = 0u32;
    let mut misses = Misses::new(watched.len());
    while alive.load(Ordering::Relaxed) {
        if let Some((why, last)) = misses.verdict() {
            crate::capture::ended(why, last);
            break;
        }
        for (i, w) in watched.iter_mut().enumerate() {
            let card = &cards[w.card];
            let mut c = CrtcInfo { crtc_id: w.crtc, ..Default::default() };
            if ioctl(card.fd.as_raw_fd(), GETCRTC, &mut c).is_err() || c.mode_valid == 0 || c.fb_id == 0 {
                continue;
            }
            if c.fb_id == w.last_fb && w.last_put.elapsed() < Duration::from_millis(250) {
                continue;
            }
            // Looked up each time: a framebuffer's number is given to another
            // once it's gone, and one kept would show the old picture.
            let frame = match readers[w.card].read(card, c.fb_id) {
                Ok(f) => f,
                Err(e) => {
                    misses.missed(i, Miss::Lookup, format!("the screen's picture couldn't be read ({e:#})"));
                    said += 1;
                    if said <= 3 {
                        logln!("DRM capture: {e:#}");
                    }
                    continue;
                }
            };
            w.size = (frame.width, frame.height);
            monitors[i].latest.put(frame);
            misses.read(i);
            w.last_fb = c.fb_id;
            w.last_put = Instant::now();
        }
        next += tick;
        let now = Instant::now();
        if next > now {
            std::thread::sleep(next - now);
        } else {
            next = now;
        }
    }
    Ok(())
}

/// Input as uinput devices: an absolute pointer, a relative one, a keyboard.
struct Uinput {
    pointer: VirtualDevice,
    relative: VirtualDevice,
    keyboard: VirtualDevice,
    /// Keys and buttons held, let go of when this ends.
    held: Vec<u16>,
}

/// The pointer's absolute range, across the whole picture.
const ABS_MAX: i32 = 65535;

impl Uinput {
    fn new() -> Result<Self> {
        let mut buttons = AttributeSet::<KeyCode>::new();
        for b in [KeyCode::BTN_LEFT, KeyCode::BTN_RIGHT, KeyCode::BTN_MIDDLE, KeyCode::BTN_SIDE, KeyCode::BTN_EXTRA] {
            buttons.insert(b);
        }
        let mut wheels = AttributeSet::<RelativeAxisCode>::new();
        wheels.insert(RelativeAxisCode::REL_WHEEL);
        wheels.insert(RelativeAxisCode::REL_HWHEEL);
        let axis = |code| UinputAbsSetup::new(code, AbsInfo::new(0, 0, ABS_MAX, 0, 0, 0));
        let pointer = VirtualDevice::builder()?
            .name("Periscope Pointer")
            .with_absolute_axis(&axis(AbsoluteAxisCode::ABS_X))?
            .with_absolute_axis(&axis(AbsoluteAxisCode::ABS_Y))?
            .with_keys(&buttons)?
            .with_relative_axes(&wheels)?
            .build()?;
        let mut moves = AttributeSet::<RelativeAxisCode>::new();
        moves.insert(RelativeAxisCode::REL_X);
        moves.insert(RelativeAxisCode::REL_Y);
        let mut mouse = AttributeSet::<KeyCode>::new();
        mouse.insert(KeyCode::BTN_LEFT);
        let relative = VirtualDevice::builder()?.name("Periscope Relative Pointer").with_relative_axes(&moves)?.with_keys(&mouse)?.build()?;
        let mut keys = AttributeSet::<KeyCode>::new();
        for code in 1..=248u16 {
            keys.insert(KeyCode::new(code));
        }
        let keyboard = VirtualDevice::builder()?.name("Periscope Keyboard").with_keys(&keys)?.build()?;
        Ok(Self { pointer, relative, keyboard, held: Vec::new() })
    }

    fn release_all(&mut self) {
        let mut up = Vec::new();
        for code in std::mem::take(&mut self.held) {
            up.push(Ev::new(EventType::KEY.0, code, 0));
        }
        if !up.is_empty() {
            let _ = self.keyboard.emit(&up);
            let _ = self.pointer.emit(&up);
        }
    }

    fn key(&mut self, code: u16, down: bool) -> Result<()> {
        self.keyboard.emit(&[Ev::new(EventType::KEY.0, code, i32::from(down))])?;
        if down {
            self.held.push(code);
        } else {
            self.held.retain(|c| *c != code);
        }
        Ok(())
    }

    fn drive(&mut self, ev: InputEvent, monitors: &[Monitor], view: &Mutex<View>, heard: &mut InputTally) -> Result<()> {
        match ev {
            InputEvent::Move { x, y } => {
                heard.moves += 1;
                let v = *view.lock().unwrap();
                let Some((node, px, py)) = locate(monitors, v, x, y) else { return Ok(()) };
                let Some(m) = monitors.iter().find(|m| m.node == node) else { return Ok(()) };
                heard.last = Some((node, px, py));
                let Some((left, top, right, bottom)) = bounds(monitors) else { return Ok(()) };
                let gx = f64::from(m.x) + px;
                let gy = f64::from(m.y) + py;
                let ax = ((gx - f64::from(left)) / f64::from((right - left).max(1)) * f64::from(ABS_MAX)).round() as i32;
                let ay = ((gy - f64::from(top)) / f64::from((bottom - top).max(1)) * f64::from(ABS_MAX)).round() as i32;
                self.pointer.emit(&[
                    Ev::new(EventType::ABSOLUTE.0, AbsoluteAxisCode::ABS_X.0, ax.clamp(0, ABS_MAX)),
                    Ev::new(EventType::ABSOLUTE.0, AbsoluteAxisCode::ABS_Y.0, ay.clamp(0, ABS_MAX)),
                ])?;
            }
            InputEvent::MoveBy { dx, dy } => {
                heard.nudges += 1;
                self.relative.emit(&[
                    Ev::new(EventType::RELATIVE.0, RelativeAxisCode::REL_X.0, dx.round() as i32),
                    Ev::new(EventType::RELATIVE.0, RelativeAxisCode::REL_Y.0, dy.round() as i32),
                ])?;
            }
            InputEvent::Button { code, down } => {
                heard.clicks += u32::from(down);
                let Ok(code) = u16::try_from(code) else { return Ok(()) };
                self.pointer.emit(&[Ev::new(EventType::KEY.0, code, i32::from(down))])?;
                if down {
                    self.held.push(code);
                } else {
                    self.held.retain(|c| *c != code);
                }
            }
            InputEvent::Wheel { dx, dy } => {
                // Down and right are positive here; uinput's wheel is up-positive.
                let mut events = Vec::new();
                if dy != 0 {
                    events.push(Ev::new(EventType::RELATIVE.0, RelativeAxisCode::REL_WHEEL.0, -dy));
                }
                if dx != 0 {
                    events.push(Ev::new(EventType::RELATIVE.0, RelativeAxisCode::REL_HWHEEL.0, dx));
                }
                if !events.is_empty() {
                    self.pointer.emit(&events)?;
                }
            }
            InputEvent::Key { code, down } => {
                heard.keys += u32::from(down);
                if let Ok(code) = u16::try_from(code) {
                    self.key(code, down)?;
                }
            }
            InputEvent::Keysym { sym, down } => {
                if !down {
                    return Ok(());
                }
                let Some((code, shift)) = u32::try_from(sym).ok().and_then(char::from_u32).and_then(ascii_key) else { return Ok(()) };
                if shift {
                    self.key(42, true)?;
                }
                self.key(code, true)?;
                self.key(code, false)?;
                if shift {
                    self.key(42, false)?;
                }
            }
            // Not yet without X11 (the devices would be taken with
            // EVIOCGRAB): said so, rather than nothing.
            InputEvent::BlockInput(on) => {
                use periscope_stream::wire::InputBlock;
                crate::block::said(if on { InputBlock::Refused(crate::block::NOT_HERE.to_owned()) } else { InputBlock::Off });
            }
            _ => {}
        }
        Ok(())
    }
}

/// The evdev key for a printable ASCII character on a US keyboard, and whether
/// Shift makes it: how typed text gets to a sign-in screen.
pub fn ascii_key(c: char) -> Option<(u16, bool)> {
    const ROW1: &str = "1234567890-=";
    const ROW1_SHIFT: &str = "!@#$%^&*()_+";
    const TOP: &str = "qwertyuiop[]";
    const TOP_SHIFT: &str = "QWERTYUIOP{}";
    const HOME: &str = "asdfghjkl;'`";
    const HOME_SHIFT: &str = "ASDFGHJKL:\"~";
    const BOTTOM: &str = "zxcvbnm,./";
    const BOTTOM_SHIFT: &str = "ZXCVBNM<>?";
    let find = |rows: &str, first: u16| rows.find(c).map(|i| first + i as u16);
    match c {
        ' ' => Some((57, false)),
        '\\' => Some((43, false)),
        '|' => Some((43, true)),
        '\t' => Some((15, false)),
        '\n' | '\r' => Some((28, false)),
        _ => find(ROW1, 2)
            .or_else(|| find(TOP, 16))
            .or_else(|| find(HOME, 30))
            .or_else(|| find(BOTTOM, 44))
            .map(|k| (k, false))
            .or_else(|| find(ROW1_SHIFT, 2).or_else(|| find(TOP_SHIFT, 16)).or_else(|| find(HOME_SHIFT, 30)).or_else(|| find(BOTTOM_SHIFT, 44)).map(|k| (k, true))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_ioctl_numbers_are_the_kernels() {
        // drm_mode.h on x86-64 and arm64: GETRESOURCES, GETCRTC, GETFB2.
        assert_eq!(GETRESOURCES, 0xC040_64A0);
        assert_eq!(GETCRTC, 0xC068_64A1);
        assert_eq!(GETFB2, 0xC068_64CE);
        assert_eq!(PRIME_HANDLE_TO_FD, 0xC00C_642D);
        assert_eq!(GEM_CLOSE, 0x4008_6409);
    }

    #[test]
    fn struct_sizes_match_the_kernels() {
        assert_eq!(std::mem::size_of::<CardRes>(), 64);
        assert_eq!(std::mem::size_of::<ModeInfo>(), 68);
        assert_eq!(std::mem::size_of::<CrtcInfo>(), 104);
        assert_eq!(std::mem::size_of::<Fb2>(), 104);
        assert_eq!(std::mem::size_of::<PrimeHandle>(), 12);
    }

    #[test]
    fn typed_characters_find_their_keys() {
        assert_eq!(ascii_key('a'), Some((30, false)));
        assert_eq!(ascii_key('A'), Some((30, true)));
        assert_eq!(ascii_key('1'), Some((2, false)));
        assert_eq!(ascii_key('!'), Some((2, true)));
        assert_eq!(ascii_key('m'), Some((50, false)));
        assert_eq!(ascii_key('/'), Some((53, false)));
        assert_eq!(ascii_key('?'), Some((53, true)));
        assert_eq!(ascii_key(' '), Some((57, false)));
        assert_eq!(ascii_key('é'), None);
    }
}

#[cfg(test)]
mod miss_tests {
    use super::*;

    #[test]
    fn a_passing_lookup_failure_is_taken_again_and_the_cards_is_said() {
        // Lookups failing (a VT switch): taken again, not the end.
        let mut m = Misses::new(2);
        for _ in 0..GIVE_UP {
            m.missed(0, Miss::Lookup, "lookup".into());
            m.missed(1, Miss::Import, "import".into());
        }
        assert_eq!(m.verdict().map(|(_, last)| last), Some(false));
        // The card can't read any of them: said as final.
        let mut m = Misses::new(2);
        for _ in 0..GIVE_UP {
            m.missed(0, Miss::Import, "import".into());
            m.missed(1, Miss::Import, "import".into());
        }
        assert_eq!(m.verdict(), Some(("import".to_owned(), true)));
        // One monitor still read: nothing to say.
        let mut m = Misses::new(2);
        for _ in 0..GIVE_UP {
            m.missed(0, Miss::Import, "import".into());
        }
        m.read(1);
        assert_eq!(m.verdict(), None);
    }
}
