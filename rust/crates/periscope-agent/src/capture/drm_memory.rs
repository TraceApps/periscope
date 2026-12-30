//! A display framebuffer read through memory, for a computer with no VA-API
//! (see drm.rs, which goes through the graphics card): a virtual machine's
//! display card, whose framebuffers are plain rows of pixels the kernel lets a
//! program map. Only the display drivers known to be that are read ([PLAIN]).
//! A graphics card's own layout (tiled, or compressed) would come out
//! scrambled, so that goes through the card's OpenGL (drm_gl.rs); one that
//! draws on the host would come out black, and is refused.

use std::os::fd::{AsRawFd, OwnedFd, RawFd};
use std::sync::Arc;
use std::time::Instant;

use anyhow::{Context, Result, bail};

use super::Frame;
use super::drm_gl::{self, Drawer};
use super::drm::{Card, GEM_CLOSE, GemClose, Layout, fourcc, ioctl, iowr};

#[repr(C)]
#[derive(Default)]
struct MapDumb {
    handle: u32,
    pad: u32,
    offset: u64,
}

#[repr(C)]
#[derive(Default)]
struct Version {
    major: i32,
    minor: i32,
    patch: i32,
    name_len: usize,
    name: u64,
    date_len: usize,
    date: u64,
    desc_len: usize,
    desc: u64,
}

/// virtio-gpu's (virtgpu_drm.h): whether it draws in 3D, and copying and
/// fetching a buffer the host drew into.
#[repr(C)]
#[derive(Default)]
struct VirtParam {
    param: u64,
    value: u64,
}

#[repr(C)]
#[derive(Default)]
struct VirtTransfer {
    handle: u32,
    x: u32,
    y: u32,
    z: u32,
    w: u32,
    h: u32,
    d: u32,
    level: u32,
    offset: u32,
    stride: u32,
    layer_stride: u32,
}

#[repr(C)]
#[derive(Default)]
struct VirtWait {
    handle: u32,
    flags: u32,
}

#[repr(C)]
#[derive(Default)]
struct VirtContext {
    num_params: u32,
    pad: u32,
    params: u64,
}

#[repr(C)]
#[derive(Default)]
struct VirtInfo {
    handle: u32,
    resource: u32,
    size: u32,
    blob: u32,
}

#[repr(C)]
#[derive(Default)]
struct VirtCreate {
    target: u32,
    format: u32,
    bind: u32,
    width: u32,
    height: u32,
    depth: u32,
    array_size: u32,
    last_level: u32,
    samples: u32,
    flags: u32,
    handle: u32,
    resource: u32,
    size: u32,
    stride: u32,
}

#[repr(C)]
#[derive(Default)]
struct VirtExec {
    flags: u32,
    size: u32,
    command: u64,
    handles: u64,
    num_handles: u32,
    fence_fd: i32,
    ring: u32,
    syncobj_stride: u32,
    num_in: u32,
    num_out: u32,
    ins: u64,
    outs: u64,
}

const MAP_DUMB: libc::c_ulong = iowr(0xB3, std::mem::size_of::<MapDumb>());
const VERSION: libc::c_ulong = iowr(0x00, std::mem::size_of::<Version>());
const VIRTGPU_GETPARAM: libc::c_ulong = iowr(0x43, std::mem::size_of::<VirtParam>());
const VIRTGPU_TRANSFER_FROM_HOST: libc::c_ulong = iowr(0x46, std::mem::size_of::<VirtTransfer>());
const VIRTGPU_WAIT: libc::c_ulong = iowr(0x48, std::mem::size_of::<VirtWait>());
const VIRTGPU_CONTEXT_INIT: libc::c_ulong = iowr(0x4B, std::mem::size_of::<VirtContext>());
const VIRTGPU_EXECBUFFER: libc::c_ulong = iowr(0x42, std::mem::size_of::<VirtExec>());
const VIRTGPU_RESOURCE_CREATE: libc::c_ulong = iowr(0x44, std::mem::size_of::<VirtCreate>());
const VIRTGPU_RESOURCE_INFO: libc::c_ulong = iowr(0x45, std::mem::size_of::<VirtInfo>());
const VIRTGPU_PARAM_3D_FEATURES: u64 = 1;
const VIRTGPU_PARAM_CAPSETS: u64 = 7;
/// VIRTGPU_BLOB_MEM_GUEST: a buffer whose pixels are in this computer's memory.
const BLOB_GUEST: u32 = 1;

/// DRM_FORMAT_MOD_INVALID: the driver doesn't say.
const UNSAID: u64 = 0x00ff_ffff_ffff_ffff;

/// A display device's kernel driver ("virtio_gpu", "bochs-drm").
pub fn driver(fd: RawFd) -> String {
    let mut name = [0u8; 64];
    let mut v = Version { name_len: name.len(), name: name.as_mut_ptr() as u64, ..Default::default() };
    if ioctl(fd, VERSION, &mut v).is_err() {
        return String::new();
    }
    String::from_utf8_lossy(&name[..v.name_len.min(name.len())]).into_owned()
}

/// The display drivers whose framebuffers are plain rows in this computer's
/// memory: QEMU's and KVM's cards, VirtualBox's older one, Hyper-V's, and the
/// screen the firmware set up. Not vmwgfx (VMware, VirtualBox's VMSVGA): with
/// 3D on, its pixels are on the host and what's mapped is old. Nor a graphics
/// card's: tiled without saying so on some, and one out of the processor's
/// reach ends the program that touches it (amdgpu).
const PLAIN: &[&str] =
    &["bochs-drm", "cirrus", "cirrus-qemu", "qxl", "virtio_gpu", "vboxvideo", "hyperv_drm", "simpledrm", "efidrm", "vesadrm"];

/// Whether a framebuffer of [driver]'s with [modifier] (None: the driver has
/// no such thing) is rows of pixels one after another.
fn in_rows(driver: &str, modifier: Option<u64>) -> bool {
    PLAIN.contains(&driver) && matches!(modifier, None | Some(0 | UNSAID))
}

/// How [format]'s pixels become BGRx.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Pixels {
    /// As they are.
    Bgrx,
    /// Red and blue the other way round.
    Rgbx,
    /// 10 bits a color, blue lowest (XR30) or red lowest (XB30).
    Bgr10,
    Rgb10,
    /// 5, 6 and 5 bits.
    Rgb565,
}

impl Pixels {
    fn of(format: u32) -> Option<Self> {
        Some(match &format.to_le_bytes() {
            b"XR24" | b"AR24" => Self::Bgrx,
            b"XB24" | b"AB24" => Self::Rgbx,
            b"XR30" | b"AR30" => Self::Bgr10,
            b"XB30" | b"AB30" => Self::Rgb10,
            b"RG16" => Self::Rgb565,
            _ => return None,
        })
    }

    fn bytes(self) -> usize {
        if self == Self::Rgb565 { 2 } else { 4 }
    }

    /// One row of [from] as BGRx in [to].
    fn row(self, from: &[u8], to: &mut [u8]) {
        let words = from.chunks_exact(4).map(|p| u32::from_le_bytes([p[0], p[1], p[2], p[3]]));
        match self {
            Self::Bgrx => to.copy_from_slice(from),
            Self::Rgbx => {
                for (p, out) in from.chunks_exact(4).zip(to.chunks_exact_mut(4)) {
                    out.copy_from_slice(&[p[2], p[1], p[0], 0xff]);
                }
            }
            Self::Bgr10 => {
                for (v, out) in words.zip(to.chunks_exact_mut(4)) {
                    out.copy_from_slice(&[(v >> 2) as u8, (v >> 12) as u8, (v >> 22) as u8, 0xff]);
                }
            }
            Self::Rgb10 => {
                for (v, out) in words.zip(to.chunks_exact_mut(4)) {
                    out.copy_from_slice(&[(v >> 22) as u8, (v >> 12) as u8, (v >> 2) as u8, 0xff]);
                }
            }
            Self::Rgb565 => {
                for (p, out) in from.chunks_exact(2).zip(to.chunks_exact_mut(4)) {
                    let v = u16::from_le_bytes([p[0], p[1]]);
                    let (r, g, b) = ((v >> 11) as u8, ((v >> 5) & 63) as u8, (v & 31) as u8);
                    out.copy_from_slice(&[(b << 3) | (b >> 2), (g << 2) | (g >> 4), (r << 3) | (r >> 2), 0xff]);
                }
            }
        }
    }
}

/// A display device's framebuffers, read. One for as long as it's watched.
pub struct Reader {
    card: Arc<OwnedFd>,
    driver: String,
    /// It's read through a graphics card's OpenGL (drm_gl.rs).
    on_card: bool,
    /// virtio-gpu drawing on the host's graphics card: the pixels are there.
    on_host: bool,
    /// Our own buffer there, which the host copies the screen into.
    ours: Option<Ours>,
    /// A graphics card's OpenGL, once started, or why it won't.
    drawer: Option<Result<Drawer, String>>,
}

struct Ours {
    resource: u32,
    format: u32,
    mapped: Mapped,
}

impl Reader {
    pub fn new(card: &Card) -> Self {
        let card = card.fd().clone();
        let fd = card.as_raw_fd();
        let driver = driver(fd);
        let on_host = driver == "virtio_gpu" && virt_param(fd, VIRTGPU_PARAM_3D_FEATURES).is_some_and(|v| v != 0);
        if on_host {
            // On newer kernels the host only knows a buffer in this program's
            // context when that was there before the program got hold of the
            // buffer. An error is an older kernel, which sees to it itself.
            let _ = ioctl(fd, VIRTGPU_CONTEXT_INIT, &mut VirtContext::default());
        }
        Self { on_card: drm_gl::takes(&driver), card, driver, on_host, ours: None, drawer: None }
    }

    /// Whether it's read through a graphics card's OpenGL (drm_gl.rs).
    pub(super) fn on_card(&self) -> bool {
        self.on_card
    }

    /// [card]'s OpenGL, started the first time (on the thread that reads).
    pub(super) fn drawer(&mut self, card: &Card) -> Result<&mut Drawer> {
        let started = self.drawer.get_or_insert_with(|| {
            let d = Drawer::new(card).map_err(|e| format!("{e:#}"));
            if let Ok(d) = &d {
                logln!("reading {} through the graphics card's OpenGL ({})", card.path, d.name);
            }
            d
        });
        started.as_mut().map_err(|e| anyhow::anyhow!("{e}"))
    }

    /// The framebuffer [fb] of [card] (the one this was made for) as it is now.
    pub fn read(&mut self, card: &Card, fb: u32) -> Result<Frame> {
        let captured = Instant::now();
        if self.on_card {
            let buffers = card.buffers(fb)?;
            return self.drawer(card)?.read(&buffers, captured);
        }
        let layout = card.layout(fb)?;
        // Owned from here, so the handle is closed however this ends.
        let buffer = Handle { card: self.card.clone(), handle: layout.handle };
        let driver = &self.driver;
        if !in_rows(driver, layout.modifier) {
            bail!("the display's driver is {driver}, layout {:#x}", layout.modifier.unwrap_or(UNSAID));
        }
        let pixels = Pixels::of(layout.format).with_context(|| format!("the screen is {} here, which isn't taken yet", fourcc(layout.format)))?;
        if (layout.pitch as usize) < layout.width as usize * pixels.bytes() || layout.width == 0 || layout.height == 0 {
            bail!("the screen's buffer makes no sense ({}x{}, {} bytes a row)", layout.width, layout.height, layout.pitch);
        }
        if self.on_host {
            let mut info = VirtInfo { handle: buffer.handle, ..Default::default() };
            ioctl(self.card.as_raw_fd(), VIRTGPU_RESOURCE_INFO, &mut info).context("can't ask about the screen's buffer")?;
            match info.blob {
                0 => return self.copy_on_host(&layout, info.resource, captured),
                BLOB_GUEST => {}
                _ => bail!("the screen's buffer is the host's alone"),
            }
        }
        Mapped::new(buffer, layout, pixels)?.frame(captured)
    }

    /// The host copies the screen into a buffer of ours and that is fetched.
    /// Fetching the screen's own would write into it, and a desktop that draws
    /// without 3D has its pixels there: they'd be lost, on the real screen too.
    fn copy_on_host(&mut self, screen: &Layout, resource: u32, captured: Instant) -> Result<Frame> {
        let fd = self.card.as_raw_fd();
        if virt_param(fd, VIRTGPU_PARAM_CAPSETS).is_some_and(|sets| sets & 0b110 == 0) {
            bail!("the host's graphics card can't copy the screen (no virgl)");
        }
        let format = host_format(screen.format).with_context(|| format!("the screen is {} here, which isn't taken yet", fourcc(screen.format)))?;
        let (width, height) = (screen.width, screen.height);
        if !self.ours.as_ref().is_some_and(|o| (o.format, o.mapped.layout.width, o.mapped.layout.height) == (format, width, height)) {
            self.ours = None;
            // A 2D texture to be drawn to and sampled.
            let pitch = width * 4;
            let (bind, size) = (1 << 1 | 1 << 3, pitch * height);
            let mut c = VirtCreate { target: 2, format, bind, width, height, depth: 1, array_size: 1, size, ..Default::default() };
            ioctl(fd, VIRTGPU_RESOURCE_CREATE, &mut c).context("the host's graphics card has no room for a copy of the screen")?;
            let buffer = Handle { card: self.card.clone(), handle: c.handle };
            let layout = Layout { handle: c.handle, pitch, offset: 0, modifier: None, ..*screen };
            let pixels = Pixels::of(screen.format).context("no such pixels")?;
            self.ours = Some(Ours { resource: c.resource, format, mapped: Mapped::new(buffer, layout, pixels)? });
        }
        let ours = self.ours.as_ref().context("no copy")?;
        let copy = copy_command(ours.resource, resource, format, width, height);
        let handles = [screen.handle, ours.mapped.buffer.handle];
        let mut exec = VirtExec {
            size: std::mem::size_of_val(&copy) as u32,
            command: copy.as_ptr() as u64,
            handles: handles.as_ptr() as u64,
            num_handles: handles.len() as u32,
            fence_fd: -1,
            ..Default::default()
        };
        ioctl(fd, VIRTGPU_EXECBUFFER, &mut exec).context("the host's graphics card won't copy the screen")?;
        let handle = ours.mapped.buffer.handle;
        let mut t = VirtTransfer { handle, w: width, h: height, d: 1, ..Default::default() };
        ioctl(fd, VIRTGPU_TRANSFER_FROM_HOST, &mut t).context("couldn't fetch the screen from the host's graphics card")?;
        let mut wait = VirtWait { handle, flags: 0 };
        ioctl(fd, VIRTGPU_WAIT, &mut wait).context("the host's graphics card didn't hand the screen over")?;
        ours.mapped.frame(captured)
    }
}

fn virt_param(fd: RawFd, param: u64) -> Option<i32> {
    let mut value = 0i32;
    let mut p = VirtParam { param, value: &mut value as *mut i32 as u64 };
    ioctl(fd, VIRTGPU_GETPARAM, &mut p).ok().map(|()| value)
}

/// [format] as the host's renderer numbers it (virgl_hw.h).
fn host_format(format: u32) -> Option<u32> {
    Some(match &format.to_le_bytes() {
        b"AR24" => 1,
        b"XR24" => 2,
        b"AB24" => 67,
        b"XB24" => 134,
        _ => return None,
    })
}

/// The host renderer's BLIT (virgl_protocol.h): all of [from] into [to],
/// inside a scissor of the whole screen. Without one it takes the shortcut
/// its plain copy (RESOURCE_COPY_REGION) is, which takes no notice of a buffer
/// kept bottom row first there, as one drawn without 3D is: that came out
/// upside down.
fn copy_command(to: u32, from: u32, format: u32, width: u32, height: u32) -> [u32; 22] {
    // The command and its length; every color, unfiltered, with a scissor;
    // the scissor's corners; then each side's resource, level, format, place
    // and size.
    let side = |resource| [resource, 0, format, 0, 0, 0, width, height, 1];
    let mut c = [0; 22];
    c[..4].copy_from_slice(&[16 | 21 << 16, 0xf | 1 << 10, 0, width | height << 16]);
    c[4..13].copy_from_slice(&side(to));
    c[13..].copy_from_slice(&side(from));
    c
}

/// A buffer of the kernel's, closed when let go.
struct Handle {
    card: Arc<OwnedFd>,
    handle: u32,
}

impl Drop for Handle {
    fn drop(&mut self) {
        let _ = ioctl(self.card.as_raw_fd(), GEM_CLOSE, &mut GemClose { handle: self.handle, pad: 0 });
    }
}

/// A buffer's pixels, mapped to be read. It keeps the kernel's buffer alive,
/// so a compositor letting go of it is no harm.
struct Mapped {
    buffer: Handle,
    at: *mut libc::c_void,
    len: usize,
    layout: Layout,
    pixels: Pixels,
}

// SAFETY: read-only memory of our own mapping, used by one thread at a time.
unsafe impl Send for Mapped {}

impl Mapped {
    fn new(buffer: Handle, layout: Layout, pixels: Pixels) -> Result<Self> {
        let fd = buffer.card.as_raw_fd();
        let len = layout.offset as usize + layout.pitch as usize * layout.height as usize;
        let mut dumb = MapDumb { handle: layout.handle, ..Default::default() };
        ioctl(fd, MAP_DUMB, &mut dumb).context("the display's driver won't let the screen be read")?;
        // SAFETY: a new read-only mapping of the size the kernel gave the
        // buffer's layout for; it refuses one past the buffer's end.
        let at = unsafe { libc::mmap(std::ptr::null_mut(), len, libc::PROT_READ, libc::MAP_SHARED, fd, dumb.offset as libc::off_t) };
        if at == libc::MAP_FAILED {
            return Err(std::io::Error::last_os_error()).context("couldn't map the screen");
        }
        Ok(Self { buffer, at, len, layout, pixels })
    }

    /// The picture as it is now.
    fn frame(&self, captured: Instant) -> Result<Frame> {
        let l = &self.layout;
        // SAFETY: [len] bytes mapped for as long as this lives. The desktop
        // may be drawing into them: a torn picture at worst, replaced by the
        // next one.
        let from = unsafe { std::slice::from_raw_parts(self.at as *const u8, self.len) };
        let (row, out) = (l.width as usize * self.pixels.bytes(), l.width as usize * 4);
        let mut data = vec![0u8; out * l.height as usize];
        for (y, to) in data.chunks_exact_mut(out).enumerate() {
            let start = l.offset as usize + y * l.pitch as usize;
            self.pixels.row(&from[start..start + row], to);
        }
        Ok(Frame { data, width: l.width, height: l.height, stride: out as i32, captured, gpu: None })
    }
}

impl Drop for Mapped {
    fn drop(&mut self) {
        // SAFETY: our own mapping, not used after this.
        unsafe { libc::munmap(self.at, self.len) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_ioctl_numbers_are_the_kernels() {
        assert_eq!(VERSION, 0xC040_6400);
        assert_eq!(MAP_DUMB, 0xC010_64B3);
        assert_eq!(VIRTGPU_GETPARAM, 0xC010_6443);
        assert_eq!(VIRTGPU_TRANSFER_FROM_HOST, 0xC02C_6446);
        assert_eq!(VIRTGPU_WAIT, 0xC008_6448);
        assert_eq!(VIRTGPU_CONTEXT_INIT, 0xC010_644B);
        assert_eq!(VIRTGPU_EXECBUFFER, 0xC040_6442);
        assert_eq!(VIRTGPU_RESOURCE_CREATE, 0xC038_6444);
        assert_eq!(VIRTGPU_RESOURCE_INFO, 0xC010_6445);
    }

    #[test]
    fn only_plain_rows_are_read() {
        assert!(in_rows("virtio_gpu", None));
        assert!(in_rows("bochs-drm", Some(0)));
        assert!(in_rows("qxl", Some(UNSAID)));
        assert!(!in_rows("bochs-drm", Some(0x0100_0000_0000_0001)));
        // Pixels on the host, or a graphics card's own layout, said or not.
        for driver in ["vmwgfx", "amdgpu", "radeon", "nouveau", "nvidia-drm", "i915", "xe", ""] {
            assert!(!in_rows(driver, Some(0)) && !in_rows(driver, None), "{driver}");
        }
    }

    #[test]
    fn every_format_comes_out_as_bgrx() {
        let red = |name: &[u8; 4], bytes: &[u8]| {
            let mut out = [0u8; 4];
            Pixels::of(u32::from_le_bytes(*name)).unwrap().row(bytes, &mut out);
            [out[0], out[1], out[2]]
        };
        assert_eq!(red(b"XR24", &[1, 2, 250, 0]), [1, 2, 250]);
        assert_eq!(red(b"XB24", &[250, 2, 1, 0]), [1, 2, 250]);
        assert_eq!(red(b"XR30", &(1023u32 << 20 | 512 << 10 | 4).to_le_bytes()), [1, 128, 255]);
        assert_eq!(red(b"XB30", &(1023u32 | 512 << 10 | 4 << 20).to_le_bytes()), [1, 128, 255]);
        assert_eq!(red(b"RG16", &(31u16 << 11 | 63 << 5).to_le_bytes()), [0, 255, 255]);
        assert!(Pixels::of(u32::from_le_bytes(*b"NV12")).is_none());
    }
}
