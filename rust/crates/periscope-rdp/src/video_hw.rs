//! The desktop's hardware video decoder, loaded when it can be: the
//! periscope-hwdec library beside the app (FFmpeg on the graphics card,
//! VA-API on Linux and Direct3D 11 on Windows), for H.264 and H.265.
//!
//! The app never links FFmpeg itself. Where the library isn't there, or
//! can't load (no libva on a Linux without VA-API), or the card won't
//! decode, H.264 stays on OpenH264 and H.265 isn't asked for. H.264 from the
//! card goes through the same trial against OpenH264 as the phone's decoder
//! before it's used; H.265, which OpenH264 doesn't decode, only where
//! [hevc_available] has seen the card decode it.

use std::ffi::{CStr, c_char};
use std::path::PathBuf;
use std::sync::OnceLock;

use crate::h264::{HwDecoder, HwFormat, HwPicture, Layout, to_rgba};

/// The codec to decode.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Codec {
    H264,
    H265,
}

#[repr(C)]
struct PhdPicture {
    data: *const u8,
    len: usize,
    width: u32,
    height: u32,
    stride: u32,
}

/// periscope-hwdec's PhdGpuFrame.
#[repr(C)]
#[derive(Clone, Copy)]
struct PhdGpuFrame {
    held: *mut std::ffi::c_void,
    width: u32,
    height: u32,
    fourcc: u32,
    fd: i32,
    offset: u32,
    pitch: u32,
    modifier: u64,
    handle: *mut std::ffi::c_void,
}

type DecodeGpu = unsafe extern "C" fn(*mut std::ffi::c_void, *const u8, usize, i64, *mut PhdGpuFrame) -> i32;
type GpuPixels = unsafe extern "C" fn(*mut std::ffi::c_void, *mut PhdPicture) -> i32;

type Open = unsafe extern "C" fn(u32, *mut c_char, usize) -> *mut std::ffi::c_void;
type Decode = unsafe extern "C" fn(*mut std::ffi::c_void, *const u8, usize, i64, *mut PhdPicture) -> i32;
type Finish = unsafe extern "C" fn(*mut std::ffi::c_void, *mut PhdPicture) -> i32;
type Handle = unsafe extern "C" fn(*mut std::ffi::c_void);
type Name = unsafe extern "C" fn(*const std::ffi::c_void) -> *const c_char;

/// The library and what it offers; loaded once, kept for the run.
struct Library {
    _lib: libloading::Library,
    open: Open,
    decode: Decode,
    finish: Finish,
    reset: Handle,
    close: Handle,
    name: Name,
    /// Pictures kept on the card (version 2 on).
    on_card: Option<(DecodeGpu, Handle, GpuPixels)>,
}

/// The interface versions this app speaks (periscope-hwdec's PHD_VERSION):
/// pictures kept on the card from 2 on.
const VERSIONS: std::ops::RangeInclusive<u32> = 1..=2;

/// Where the library is: PERISCOPE_HWDEC, else beside the app (the Linux
/// bundle's lib folder, the Windows folder), else the system's search.
fn candidates() -> Vec<PathBuf> {
    let file = if cfg!(windows) { "periscope_hwdec.dll" } else { "libperiscope_hwdec.so" };
    let mut out = Vec::new();
    if let Some(p) = std::env::var_os("PERISCOPE_HWDEC") {
        out.push(PathBuf::from(p));
    }
    if let Some(dir) = std::env::current_exe().ok().and_then(|e| e.parent().map(PathBuf::from)) {
        out.push(dir.join("lib").join(file));
        out.push(dir.join(file));
    }
    out.push(PathBuf::from(file));
    out
}

fn library() -> Option<&'static Library> {
    static LIB: OnceLock<Option<Library>> = OnceLock::new();
    LIB.get_or_init(|| {
        let mut why = String::from("not found");
        for path in candidates() {
            // SAFETY: our own library, with a plain C interface checked by
            // its version before anything else is called.
            match unsafe { libloading::Library::new(&path) } {
                Ok(lib) => match unsafe { load(lib) } {
                    Ok(l) => {
                        tracing::info!("hardware decoding: {}", path.display());
                        return Some(l);
                    }
                    Err(e) => why = format!("{}: {e}", path.display()),
                },
                Err(e) => {
                    // Not there is the usual case; a library that's there
                    // but won't load (no libva) is worth saying.
                    if path.exists() {
                        why = format!("{}: {e}", path.display());
                    }
                }
            }
        }
        tracing::info!("hardware decoding: not available ({why})");
        None
    })
    .as_ref()
}

/// Its functions, after checking it speaks this app's interface.
unsafe fn load(lib: libloading::Library) -> Result<Library, String> {
    // SAFETY: symbols of the types periscope-hwdec defines, kept alive with
    // the library they come from.
    unsafe {
        let version: libloading::Symbol<unsafe extern "C" fn() -> u32> = lib.get(b"phd_version").map_err(|e| e.to_string())?;
        let v = version();
        if !VERSIONS.contains(&v) {
            return Err(format!("interface {v}, not {VERSIONS:?}"));
        }
        let get = |name: &[u8]| -> Result<*const (), String> {
            lib.get::<*const ()>(name).map(|s| *s).map_err(|e| e.to_string())
        };
        let (open, decode, finish, reset, close, name) =
            (get(b"phd_open")?, get(b"phd_decode")?, get(b"phd_finish")?, get(b"phd_reset")?, get(b"phd_close")?, get(b"phd_name")?);
        let on_card = if v >= 2 {
            Some((
                std::mem::transmute::<*const (), DecodeGpu>(get(b"phd_decode_gpu")?),
                std::mem::transmute::<*const (), Handle>(get(b"phd_gpu_release")?),
                std::mem::transmute::<*const (), GpuPixels>(get(b"phd_gpu_pixels")?),
            ))
        } else {
            None
        };
        Ok(Library {
            on_card,
            open: std::mem::transmute::<*const (), Open>(open),
            decode: std::mem::transmute::<*const (), Decode>(decode),
            finish: std::mem::transmute::<*const (), Finish>(finish),
            reset: std::mem::transmute::<*const (), Handle>(reset),
            close: std::mem::transmute::<*const (), Handle>(close),
            name: std::mem::transmute::<*const (), Name>(name),
            _lib: lib,
        })
    }
}

/// A decoder on the graphics card, through the library.
pub struct FfmpegDecoder {
    lib: &'static Library,
    handle: *mut std::ffi::c_void,
    name: String,
    /// Units given to [decode_rgba], for their order.
    pts: i64,
}

// SAFETY: a decoder is used from one thread at a time (the decoding thread
// that owns it); the library's decoders keep no thread-bound state.
unsafe impl Send for FfmpegDecoder {}

impl FfmpegDecoder {
    /// A decoder for [codec] on the graphics card, or why there's none.
    pub fn new(codec: Codec) -> Result<Self, String> {
        let lib = library().ok_or_else(|| "hardware decoding isn't installed or can't load here".to_owned())?;
        let mut why = [0 as c_char; 256];
        let id = match codec {
            Codec::H264 => 0,
            Codec::H265 => 1,
        };
        // SAFETY: the library's open, with a buffer of the length given.
        let handle = unsafe { (lib.open)(id, why.as_mut_ptr(), why.len()) };
        if handle.is_null() {
            // SAFETY: zero-ended by the library (or still all zeros).
            return Err(unsafe { CStr::from_ptr(why.as_ptr()) }.to_string_lossy().into_owned());
        }
        // SAFETY: valid while the decoder lives; copied out at once.
        let name = unsafe { CStr::from_ptr((lib.name)(handle)) }.to_string_lossy().into_owned();
        Ok(Self { lib, handle, name, pts: 0 })
    }

    fn picture(p: &PhdPicture) -> HwPicture {
        // SAFETY: the library's buffer, valid until its next call; copied.
        let data = unsafe { std::slice::from_raw_parts(p.data, p.len) }.to_vec();
        HwPicture { data, width: p.width, height: p.height, stride: p.stride, slice_height: p.height, format: HwFormat::SemiPlanar }
    }

    pub(crate) fn decode_nv12(&mut self, annex_b: &[u8], pts: i64) -> Option<HwPicture> {
        let mut out = PhdPicture { data: std::ptr::null(), len: 0, width: 0, height: 0, stride: 0 };
        // SAFETY: our handle, the unit's bytes and a struct to fill.
        let got = unsafe { (self.lib.decode)(self.handle, annex_b.as_ptr(), annex_b.len(), pts, &mut out) };
        (got == 1).then(|| Self::picture(&out))
    }

    pub(crate) fn finish(&mut self) -> Option<HwPicture> {
        let mut out = PhdPicture { data: std::ptr::null(), len: 0, width: 0, height: 0, stride: 0 };
        // SAFETY: as decode_nv12.
        let got = unsafe { (self.lib.finish)(self.handle, &mut out) };
        (got == 1).then(|| Self::picture(&out))
    }

    /// One Annex B access unit in, its picture kept on the card: None when
    /// it made no picture, an error where pictures can't be kept on the card
    /// here (or this one couldn't be).
    pub fn decode_on_card(&mut self, annex_b: &[u8], pts: i64) -> Result<Option<CardPicture>, String> {
        let (decode, release, pixels) = self.lib.on_card.ok_or("this hardware decoder can't keep pictures on the card")?;
        let mut out = PhdGpuFrame {
            held: std::ptr::null_mut(),
            width: 0,
            height: 0,
            fourcc: 0,
            fd: -1,
            offset: 0,
            pitch: 0,
            modifier: 0,
            handle: std::ptr::null_mut(),
        };
        // SAFETY: our handle, the unit's bytes and a struct to fill.
        match unsafe { decode(self.handle, annex_b.as_ptr(), annex_b.len(), pts, &mut out) } {
            1 if !out.held.is_null() => Ok(Some(CardPicture { frame: out, release, pixels })),
            0 => Ok(None),
            _ => Err("the picture couldn't be kept on the card".to_owned()),
        }
    }

    /// Decodes one Annex B access unit to RGBA: the pixels, width and
    /// height, or None when it made no picture.
    pub fn decode_rgba(&mut self, annex_b: &[u8]) -> Option<(Vec<u8>, u32, u32)> {
        self.pts += 1;
        let picture = self.decode_nv12(annex_b, self.pts)?;
        // Only Periscope's agent comes this way (its H.265).
        let frame = to_rgba(&picture, Layout::Nv12, crate::h264::Colors::AGENT)?;
        let (w, h) = (frame.width(), frame.height());
        Some((frame.into_data(), w, h))
    }
}

/// A picture kept on the graphics card (see FfmpegDecoder::decode_on_card),
/// given back to the decoder when dropped.
pub struct CardPicture {
    frame: PhdGpuFrame,
    release: Handle,
    pixels: GpuPixels,
}

// SAFETY: the library's held pictures may be given back, or read, from any
// thread (FFmpeg's frames are reference counted). Shared, only what they are
// is read (their handle, plane and size); their pixels are copied by the
// decoding thread alone, before a picture is shown.
unsafe impl Send for CardPicture {}
unsafe impl Sync for CardPicture {}

impl periscope_core::GpuPicture for CardPicture {
    fn width(&self) -> u32 {
        self.frame.width
    }

    fn height(&self) -> u32 {
        self.frame.height
    }

    fn dma_buf(&self) -> Option<periscope_core::DmaBuf> {
        (self.frame.fd >= 0 && self.frame.handle.is_null()).then_some(periscope_core::DmaBuf {
            fd: self.frame.fd,
            offset: self.frame.offset,
            pitch: self.frame.pitch,
            fourcc: self.frame.fourcc,
            modifier: self.frame.modifier,
        })
    }

    fn shared_handle(&self) -> Option<usize> {
        (!self.frame.handle.is_null()).then_some(self.frame.handle as usize)
    }

    fn pixels(&self) -> Option<Vec<u8>> {
        let mut out = PhdPicture { data: std::ptr::null(), len: 0, width: 0, height: 0, stride: 0 };
        // SAFETY: our held picture, not given back yet; its copy read at once.
        unsafe {
            ((self.pixels)(self.frame.held, &mut out) == 1 && !out.data.is_null())
                .then(|| std::slice::from_raw_parts(out.data, out.len).to_vec())
        }
    }
}

impl Drop for CardPicture {
    fn drop(&mut self) {
        // SAFETY: given back once, here.
        unsafe { (self.release)(self.frame.held) };
    }
}

impl HwDecoder for FfmpegDecoder {
    fn name(&self) -> &str {
        &self.name
    }

    fn on_card(&mut self) -> Option<&mut FfmpegDecoder> {
        // A library from before pictures on the card: through memory.
        self.lib.on_card.is_some().then_some(self)
    }

    fn decode(&mut self, annex_b: &[u8], pts: i64) -> Option<HwPicture> {
        self.decode_nv12(annex_b, pts)
    }

    fn reset(&mut self) {
        // SAFETY: our handle.
        unsafe { (self.lib.reset)(self.handle) };
    }
}

impl Drop for FfmpegDecoder {
    fn drop(&mut self) {
        // SAFETY: our handle, not used after.
        unsafe { (self.lib.close)(self.handle) };
    }
}

/// A 64x64 H.265 key frame (FFmpeg's test pattern, libx265, no B-frames),
/// decoded once to learn whether this computer's graphics card decodes H.265.
const HEVC_PROBE: &[u8] = include_bytes!("hevc_probe.h265");

/// Whether the graphics card decodes H.265 here: tried once, on a small
/// picture, and remembered.
pub fn hevc_available() -> bool {
    static AVAILABLE: OnceLock<bool> = OnceLock::new();
    *AVAILABLE.get_or_init(|| {
        let result = FfmpegDecoder::new(Codec::H265).and_then(|mut d| {
            d.decode_nv12(HEVC_PROBE, 0)
                .or_else(|| d.finish())
                .filter(|p| p.width == 64 && p.height == 64)
                .map(|_| ())
                .ok_or_else(|| "the test picture didn't decode".to_owned())
        });
        match result {
            Ok(()) => {
                tracing::info!("H.265: the graphics card decodes it");
                true
            }
            Err(e) => {
                tracing::info!("H.265: not decoded here: {e}");
                false
            }
        }
    })
}

/// The hardware H.264 decoder, for [crate::h264]'s trial against OpenH264.
pub(crate) fn h264_decoder() -> Option<Box<dyn HwDecoder>> {
    match FfmpegDecoder::new(Codec::H264) {
        Ok(d) => Some(Box::new(d)),
        Err(e) => {
            tracing::info!("H.264: no hardware decoder: {e}");
            None
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn probe_is_a_key_frame() {
        // Annex B, starting with the VPS (type 32).
        assert!(HEVC_PROBE.starts_with(&[0, 0, 0, 1]));
        assert_eq!((HEVC_PROBE[4] >> 1) & 0x3f, 32);
    }

    #[test]
    fn a_missing_library_is_said_not_crashed() {
        // Wherever the library isn't, asking is an answer, not a crash.
        let _ = hevc_available();
    }
}
