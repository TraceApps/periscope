//! The desktop app's hardware video decoder: FFmpeg on the graphics card,
//! through VA-API on Linux (AMD, Intel, and NVIDIA with its VA-API driver)
//! and Direct3D 11 on Windows (every card), for H.264 and H.265.
//!
//! A library of its own with a plain C interface, which the app loads when
//! it can (periscope-rdp's video_hw.rs): FFmpeg is inside it, and libva is
//! taken from the system, so a computer without VA-API simply can't load it
//! and the app decodes in software. Each picture is copied back to memory as
//! NV12 (one buffer: luma rows, then interleaved chroma rows, each at the
//! same stride), kept by the decoder until its next call.
//!
//! The interface (version [PHD_VERSION]):
//! - `phd_open(codec, error, error_len)`: a decoder (codec 0 H.264, 1
//!   H.265), or null with why in `error`.
//! - `phd_decode(decoder, data, len, pts, picture)`: one Annex B access
//!   unit in; 1 with the newest picture out in `picture`, 0 with none, -1 on
//!   an error.
//! - `phd_finish(decoder, picture)`: the end of the stream, a held picture out.
//! - `phd_reset(decoder)`, `phd_name(decoder)`, `phd_close(decoder)`.
//!
//! Since version 2, a picture can stay on the card instead
//! (`phd_decode_gpu`): turned into RGB there (VA-API's video processor on
//! Linux, Direct3D 11's on Windows) and handed out as something the app's
//! renderer takes as it is, a DMA-BUF on Linux, a shared texture on Windows
//! ([PhdGpuFrame]), held until `phd_gpu_release`. `phd_gpu_pixels` copies
//! one back to memory as RGBA (a screenshot, the computer's picture in the
//! list).

use std::ffi::{CStr, CString, c_char};
use std::ptr;

use ffmpeg_next::ffi::*;

/// errno's EAGAIN, the same on Linux and Windows (FFmpeg's AVERROR(EAGAIN):
/// no picture yet).
const EAGAIN: std::ffi::c_int = 11;

/// The interface's version, for the app to check before using it.
pub const PHD_VERSION: u32 = 2;

#[cfg(target_os = "linux")]
const DEVICE: AVHWDeviceType = AVHWDeviceType::AV_HWDEVICE_TYPE_VAAPI;
#[cfg(target_os = "linux")]
const HW_FORMAT: AVPixelFormat = AVPixelFormat::AV_PIX_FMT_VAAPI;
#[cfg(windows)]
const DEVICE: AVHWDeviceType = AVHWDeviceType::AV_HWDEVICE_TYPE_D3D11VA;
#[cfg(windows)]
const HW_FORMAT: AVPixelFormat = AVPixelFormat::AV_PIX_FMT_D3D11;

/// A picture handed out: NV12 at [data], valid until the decoder's next call.
#[repr(C)]
pub struct PhdPicture {
    pub data: *const u8,
    pub len: usize,
    pub width: u32,
    pub height: u32,
    /// Bytes per row, the luma's and the chroma's alike.
    pub stride: u32,
}

/// A picture kept on the graphics card, as RGB, for the app's renderer:
/// one plane. On Linux a DMA-BUF ([fd], [offset], [pitch], DRM [fourcc] and
/// [modifier]); on Windows [handle], a DXGI shared handle to a BGRA texture.
/// [held] stays the decoder's until phd_gpu_release.
#[repr(C)]
pub struct PhdGpuFrame {
    pub held: *mut Held,
    pub width: u32,
    pub height: u32,
    pub fourcc: u32,
    pub fd: i32,
    pub offset: u32,
    pub pitch: u32,
    pub modifier: u64,
    pub handle: *mut std::ffi::c_void,
}

/// What a [PhdGpuFrame] holds on the card, let go when dropped.
pub struct Held {
    /// The RGB picture (FFmpeg's), and on Linux its DMA-BUF mapping.
    rgb: *mut AVFrame,
    mapped: *mut AVFrame,
    /// A copy in memory, once asked for (phd_gpu_pixels).
    pixels: Vec<u8>,
    /// On Windows: the shared BGRA texture it's in, which is free again once
    /// this goes.
    #[cfg(windows)]
    slot: Option<d3d::Taken>,
}

impl Drop for Held {
    fn drop(&mut self) {
        // SAFETY: FFmpeg's frees, each tolerating null.
        unsafe {
            av_frame_free(&mut self.mapped);
            av_frame_free(&mut self.rgb);
        }
    }
}

pub struct Decoder {
    ctx: *mut AVCodecContext,
    /// The newest picture still on the card, for phd_decode_gpu.
    newest: *mut AVFrame,
    /// Turns pictures to RGB on the card (see [gpu], [d3d]), made for the
    /// first.
    #[cfg(target_os = "linux")]
    rgb: Option<gpu::ToRgb>,
    #[cfg(windows)]
    rgb: Option<d3d::ToRgb>,
    packet: *mut AVPacket,
    frame: *mut AVFrame,
    sw_frame: *mut AVFrame,
    name: CString,
    /// The last picture's bytes, handed out by pointer, and its size.
    picture: Vec<u8>,
    width: u32,
    height: u32,
    stride: u32,
}

/// Picks the graphics card's format when FFmpeg offers it; anything else
/// would decode in software, which this decoder isn't for.
unsafe extern "C" fn pick_format(_ctx: *mut AVCodecContext, formats: *const AVPixelFormat) -> AVPixelFormat {
    let mut p = formats;
    // SAFETY: FFmpeg's list, ended by AV_PIX_FMT_NONE.
    unsafe {
        while *p != AVPixelFormat::AV_PIX_FMT_NONE {
            if *p == HW_FORMAT {
                return HW_FORMAT;
            }
            p = p.add(1);
        }
    }
    AVPixelFormat::AV_PIX_FMT_NONE
}

fn error_text(code: i32) -> String {
    let mut buf = [0 as c_char; 128];
    // SAFETY: a buffer of the length given.
    unsafe {
        av_strerror(code, buf.as_mut_ptr(), buf.len());
        CStr::from_ptr(buf.as_ptr()).to_string_lossy().into_owned()
    }
}

impl Decoder {
    fn open(codec: u32) -> Result<Box<Self>, String> {
        // SAFETY: FFmpeg's own allocations, freed in Drop (or by dropping a
        // half-made decoder on failure).
        unsafe {
            let (id, label) = match codec {
                0 => (AVCodecID::AV_CODEC_ID_H264, "H.264"),
                1 => (AVCodecID::AV_CODEC_ID_HEVC, "H.265"),
                _ => return Err(format!("no codec {codec}")),
            };
            let av_codec = avcodec_find_decoder(id);
            if av_codec.is_null() {
                return Err(format!("FFmpeg has no {label} decoder"));
            }
            let mut device: *mut AVBufferRef = ptr::null_mut();
            let made = av_hwdevice_ctx_create(&mut device, DEVICE, ptr::null(), ptr::null_mut(), 0);
            if made < 0 || device.is_null() {
                return Err(format!("no graphics card to decode on ({})", error_text(made)));
            }
            let mut this = Box::new(Self {
                ctx: avcodec_alloc_context3(av_codec),
                newest: av_frame_alloc(),
                #[cfg(any(target_os = "linux", windows))]
                rgb: None,
                packet: av_packet_alloc(),
                frame: av_frame_alloc(),
                sw_frame: av_frame_alloc(),
                name: CString::default(),
                picture: Vec::new(),
                width: 0,
                height: 0,
                stride: 0,
            });
            if this.ctx.is_null() || this.packet.is_null() || this.frame.is_null() || this.sw_frame.is_null() || this.newest.is_null() {
                av_buffer_unref(&mut device);
                return Err("FFmpeg ran out of memory".to_owned());
            }
            (*this.ctx).hw_device_ctx = device; // the context owns it now
            (*this.ctx).get_format = Some(pick_format);
            // Each picture out as soon as it's in: a remote desktop has no
            // frames to reorder, and a frame held back is a frame behind.
            (*this.ctx).flags |= AV_CODEC_FLAG_LOW_DELAY as i32;
            (*this.ctx).thread_count = 1;
            // Pictures kept out of the decoder's pool while they're shown
            // (a GPU picture's source, until it's turned to RGB).
            (*this.ctx).extra_hw_frames = 4;
            let opened = avcodec_open2(this.ctx, av_codec, ptr::null_mut());
            if opened < 0 {
                return Err(format!("FFmpeg's {label} decoder wouldn't open ({})", error_text(opened)));
            }
            let device_name = CStr::from_ptr(av_hwdevice_get_type_name(DEVICE)).to_string_lossy();
            this.name = CString::new(format!("FFmpeg {label} ({device_name})")).unwrap_or_default();
            Ok(this)
        }
    }

    /// One unit in (or the end of the stream, with none); the newest
    /// picture out, if one came.
    fn decode(&mut self, unit: Option<&[u8]>, pts: i64) -> Result<bool, String> {
        // SAFETY: the packet is filled with a copy of [unit]; frames are
        // FFmpeg's, unreferenced before reuse.
        unsafe {
            let sent = match unit {
                Some(data) => {
                    if av_new_packet(self.packet, data.len() as i32) < 0 {
                        return Err("FFmpeg ran out of memory".to_owned());
                    }
                    ptr::copy_nonoverlapping(data.as_ptr(), (*self.packet).data, data.len());
                    (*self.packet).pts = pts;
                    let sent = avcodec_send_packet(self.ctx, self.packet);
                    av_packet_unref(self.packet);
                    sent
                }
                None => avcodec_send_packet(self.ctx, ptr::null()),
            };
            if sent < 0 && unit.is_some() {
                return Err(format!("a unit wasn't taken ({})", error_text(sent)));
            }
            let mut got = false;
            // Every picture waiting; the newest is the one kept.
            while avcodec_receive_frame(self.ctx, self.frame) >= 0 {
                got = self.copy_out() || got;
                av_frame_unref(self.frame);
            }
            Ok(got)
        }
    }

    /// One unit in, the newest picture kept on the card in [newest]: whether
    /// one came.
    fn decode_on_card(&mut self, unit: &[u8], pts: i64) -> Result<bool, String> {
        // SAFETY: as in decode; [newest] takes the newest frame's reference.
        unsafe {
            if av_new_packet(self.packet, unit.len() as i32) < 0 {
                return Err("FFmpeg ran out of memory".to_owned());
            }
            ptr::copy_nonoverlapping(unit.as_ptr(), (*self.packet).data, unit.len());
            (*self.packet).pts = pts;
            let sent = avcodec_send_packet(self.ctx, self.packet);
            av_packet_unref(self.packet);
            if sent < 0 {
                return Err(format!("a unit wasn't taken ({})", error_text(sent)));
            }
            let mut got = false;
            loop {
                let r = avcodec_receive_frame(self.ctx, self.frame);
                // Nothing more yet: what a unit with no picture says.
                if r == AVERROR(EAGAIN) || r == AVERROR_EOF {
                    break;
                }
                // The decoder itself failed (a driver that stopped working
                // answers EIO): said, so the caller leaves the card rather
                // than take it as no picture yet, for good.
                if r < 0 {
                    return Err(format!("the decoder failed ({})", error_text(r)));
                }
                if (*self.frame).format == HW_FORMAT as i32 {
                    av_frame_unref(self.newest);
                    av_frame_move_ref(self.newest, self.frame);
                    got = true;
                } else {
                    av_frame_unref(self.frame);
                }
            }
            Ok(got)
        }
    }

    /// The decoded frame, copied from the card into [picture] as NV12.
    unsafe fn copy_out(&mut self) -> bool {
        // SAFETY: [frame] holds a decoded picture; [sw_frame] is filled by
        // FFmpeg and its planes read within their line sizes and heights.
        unsafe {
            let source = if (*self.frame).format == HW_FORMAT as i32 {
                av_frame_unref(self.sw_frame);
                if av_hwframe_transfer_data(self.sw_frame, self.frame, 0) < 0 {
                    return false;
                }
                self.sw_frame
            } else {
                self.frame
            };
            if (*source).format != AVPixelFormat::AV_PIX_FMT_NV12 as i32 {
                return false;
            }
            let (w, h) = ((*source).width as usize, (*source).height as usize);
            let (y_stride, uv_stride) = ((*source).linesize[0] as usize, (*source).linesize[1] as usize);
            if w == 0 || h == 0 || y_stride < w || uv_stride < w {
                return false;
            }
            let stride = y_stride;
            let chroma_rows = h.div_ceil(2);
            self.picture.clear();
            self.picture.resize(stride * (h + chroma_rows), 0);
            for row in 0..h {
                let from = std::slice::from_raw_parts((*source).data[0].add(row * y_stride), w);
                self.picture[row * stride..row * stride + w].copy_from_slice(from);
            }
            let chroma = stride * h;
            for row in 0..chroma_rows {
                let from = std::slice::from_raw_parts((*source).data[1].add(row * uv_stride), w);
                self.picture[chroma + row * stride..chroma + row * stride + w].copy_from_slice(from);
            }
            self.width = w as u32;
            self.height = h as u32;
            self.stride = stride as u32;
            true
        }
    }
}

impl Drop for Decoder {
    fn drop(&mut self) {
        // SAFETY: FFmpeg's frees, each tolerating null.
        unsafe {
            #[cfg(any(target_os = "linux", windows))]
            drop(self.rgb.take());
            av_frame_free(&mut self.newest);
            av_frame_free(&mut self.sw_frame);
            av_frame_free(&mut self.frame);
            av_packet_free(&mut self.packet);
            avcodec_free_context(&mut self.ctx);
        }
    }
}

/// What [frame]'s stream doesn't say about its colors, as Periscope's agent
/// writes them (the only stream that comes this way): BT.601, video range.
/// Its H.264 says neither, its H.265 only the range; read otherwise (VA-API
/// takes BT.709 for an untagged picture), colors come out shifted.
#[cfg(any(target_os = "linux", windows))]
unsafe fn agent_colors(frame: *mut AVFrame) {
    use ffmpeg_next::ffi::{AVColorPrimaries, AVColorRange, AVColorSpace, AVColorTransferCharacteristic};
    // SAFETY: a decoded frame of the caller's.
    unsafe {
        if (*frame).colorspace == AVColorSpace::AVCOL_SPC_UNSPECIFIED {
            (*frame).colorspace = AVColorSpace::AVCOL_SPC_SMPTE170M;
            (*frame).color_primaries = AVColorPrimaries::AVCOL_PRI_SMPTE170M;
            (*frame).color_trc = AVColorTransferCharacteristic::AVCOL_TRC_SMPTE170M;
        }
        if (*frame).color_range == AVColorRange::AVCOL_RANGE_UNSPECIFIED {
            (*frame).color_range = AVColorRange::AVCOL_RANGE_MPEG;
        }
    }
}

impl Decoder {
    /// [newest] turned to RGB on the card, held, and described.
    #[cfg(target_os = "linux")]
    fn newest_on_card(&mut self) -> Result<PhdGpuFrame, String> {
        // SAFETY: [newest] holds a decoded VA-API picture.
        unsafe {
            agent_colors(self.newest);
            let (w, h) = ((*self.newest).width, (*self.newest).height);
            if self.rgb.as_ref().is_none_or(|r| !r.fits(self.newest)) {
                self.rgb = None;
                self.rgb = Some(gpu::ToRgb::new(self.newest)?);
            }
            let rgb = self.rgb.as_mut().unwrap().convert(self.newest)?;
            let mut held = Box::new(Held { rgb, mapped: ptr::null_mut(), pixels: Vec::new() });
            let plane = gpu::map(&mut held)?;
            Ok(PhdGpuFrame {
                held: Box::into_raw(held),
                width: w as u32,
                height: h as u32,
                fourcc: plane.fourcc,
                fd: plane.fd,
                offset: plane.offset,
                pitch: plane.pitch,
                modifier: plane.modifier,
                handle: ptr::null_mut(),
            })
        }
    }

    /// [newest] turned to BGRA on the card, in a texture shared with the
    /// app's renderer, held, and described.
    #[cfg(windows)]
    fn newest_on_card(&mut self) -> Result<PhdGpuFrame, String> {
        // SAFETY: [newest] holds a decoded Direct3D 11 picture.
        unsafe {
            agent_colors(self.newest);
            let (w, h) = ((*self.newest).width, (*self.newest).height);
            if self.rgb.as_ref().is_none_or(|r| !r.fits(self.newest)) {
                self.rgb = None;
                self.rgb = Some(d3d::ToRgb::new(self.newest)?);
            }
            let taken = self.rgb.as_mut().unwrap().convert(self.newest)?;
            let handle = taken.handle;
            let held = Box::new(Held { rgb: ptr::null_mut(), mapped: ptr::null_mut(), pixels: Vec::new(), slot: Some(taken) });
            Ok(PhdGpuFrame {
                held: Box::into_raw(held),
                width: w as u32,
                height: h as u32,
                fourcc: 0,
                fd: -1,
                offset: 0,
                pitch: 0,
                modifier: 0,
                handle,
            })
        }
    }

    #[cfg(not(any(target_os = "linux", windows)))]
    fn newest_on_card(&mut self) -> Result<PhdGpuFrame, String> {
        Err("not on this system".to_owned())
    }

    fn out(&self, picture: *mut PhdPicture) {
        if picture.is_null() {
            return;
        }
        // SAFETY: the caller's struct, written once.
        unsafe {
            *picture = PhdPicture {
                data: self.picture.as_ptr(),
                len: self.picture.len(),
                width: self.width,
                height: self.height,
                stride: self.stride,
            };
        }
    }
}

/// The interface's version.
#[unsafe(no_mangle)]
pub extern "C" fn phd_version() -> u32 {
    PHD_VERSION
}

/// A decoder for [codec] (0 H.264, 1 H.265) on the graphics card, or null
/// with why written to [error] (up to [error_len] bytes, ended by a zero).
///
/// # Safety
/// [error] is null or [error_len] writable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_open(codec: u32, error: *mut c_char, error_len: usize) -> *mut Decoder {
    match Decoder::open(codec) {
        Ok(d) => Box::into_raw(d),
        Err(why) => {
            if !error.is_null() && error_len > 0 {
                let bytes = why.as_bytes();
                let n = bytes.len().min(error_len - 1);
                // SAFETY: within the caller's buffer.
                unsafe {
                    ptr::copy_nonoverlapping(bytes.as_ptr().cast::<c_char>(), error, n);
                    *error.add(n) = 0;
                }
            }
            ptr::null_mut()
        }
    }
}

/// One Annex B access unit in: 1 with the newest picture in [picture], 0
/// with none yet, -1 on an error.
///
/// # Safety
/// [decoder] from phd_open; [data] is [len] readable bytes; [picture] null
/// or writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_decode(decoder: *mut Decoder, data: *const u8, len: usize, pts: i64, picture: *mut PhdPicture) -> i32 {
    // SAFETY: as the caller promises.
    let (d, unit) = unsafe {
        if decoder.is_null() || data.is_null() {
            return -1;
        }
        (&mut *decoder, std::slice::from_raw_parts(data, len))
    };
    match d.decode(Some(unit), pts) {
        Ok(true) => {
            d.out(picture);
            1
        }
        Ok(false) => 0,
        Err(_) => -1,
    }
}

/// The end of the stream: a picture still held, out (1), or none (0).
///
/// # Safety
/// As phd_decode.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_finish(decoder: *mut Decoder, picture: *mut PhdPicture) -> i32 {
    // SAFETY: as the caller promises.
    let Some(d) = (unsafe { decoder.as_mut() }) else { return -1 };
    match d.decode(None, 0) {
        Ok(true) => {
            d.out(picture);
            1
        }
        Ok(false) => 0,
        Err(_) => -1,
    }
}

/// One Annex B access unit in: 1 with the newest picture kept on the card
/// in [frame] (to give back with phd_gpu_release), 0 with none yet, -1 on an
/// error (or where pictures can't be kept on the card: phd_decode then).
///
/// # Safety
/// As phd_decode; [frame] writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_decode_gpu(decoder: *mut Decoder, data: *const u8, len: usize, pts: i64, frame: *mut PhdGpuFrame) -> i32 {
    // SAFETY: as the caller promises.
    let (d, unit) = unsafe {
        if decoder.is_null() || data.is_null() || frame.is_null() {
            return -1;
        }
        (&mut *decoder, std::slice::from_raw_parts(data, len))
    };
    match d.decode_on_card(unit, pts) {
        Ok(true) => match d.newest_on_card() {
            Ok(out) => {
                // SAFETY: the caller's struct.
                unsafe { *frame = out };
                1
            }
            Err(_) => -1,
        },
        Ok(false) => 0,
        Err(_) => -1,
    }
}

/// A picture from phd_decode_gpu, given back.
///
/// # Safety
/// [held] from a PhdGpuFrame, given back once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_gpu_release(held: *mut Held) {
    if !held.is_null() {
        // SAFETY: made by Box::into_raw, given back once.
        drop(unsafe { Box::from_raw(held) });
    }
}

/// A picture from phd_decode_gpu copied back to memory as RGBA (tightly
/// packed: stride is width * 4), valid until it's given back: 1, or 0 when
/// it couldn't be.
///
/// # Safety
/// [held] from a PhdGpuFrame not given back; [picture] writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_gpu_pixels(held: *mut Held, picture: *mut PhdPicture) -> i32 {
    // SAFETY: as the caller promises.
    let Some(h) = (unsafe { held.as_mut() }) else { return 0 };
    if picture.is_null() {
        return 0;
    }
    #[cfg(windows)]
    if let Some(slot) = &h.slot {
        return match slot.pixels() {
            Some((pixels, w, hgt)) => {
                h.pixels = pixels;
                // SAFETY: the caller's struct.
                unsafe { *picture = PhdPicture { data: h.pixels.as_ptr(), len: h.pixels.len(), width: w, height: hgt, stride: w * 4 } };
                1
            }
            None => 0,
        };
    }
    // SAFETY: the held frame is FFmpeg's, on the card; the copy is read
    // within its planes.
    unsafe {
        let sw = av_frame_alloc();
        if sw.is_null() {
            return 0;
        }
        let mut sw = sw;
        let ok = av_hwframe_transfer_data(sw, h.rgb, 0) >= 0;
        let (w, hgt) = ((*sw).width as usize, (*sw).height as usize);
        let fmt = (*sw).format;
        let bgr = fmt == AVPixelFormat::AV_PIX_FMT_BGR0 as i32 || fmt == AVPixelFormat::AV_PIX_FMT_BGRA as i32;
        let rgb = fmt == AVPixelFormat::AV_PIX_FMT_RGB0 as i32 || fmt == AVPixelFormat::AV_PIX_FMT_RGBA as i32;
        if !ok || w == 0 || hgt == 0 || !(bgr || rgb) {
            av_frame_free(&mut sw);
            return 0;
        }
        let stride = (*sw).linesize[0] as usize;
        h.pixels.clear();
        h.pixels.reserve(w * hgt * 4);
        for row in 0..hgt {
            let line = std::slice::from_raw_parts((*sw).data[0].add(row * stride), w * 4);
            for px in line.chunks_exact(4) {
                if bgr {
                    h.pixels.extend_from_slice(&[px[2], px[1], px[0], 255]);
                } else {
                    h.pixels.extend_from_slice(&[px[0], px[1], px[2], 255]);
                }
            }
        }
        av_frame_free(&mut sw);
        *picture = PhdPicture { data: h.pixels.as_ptr(), len: h.pixels.len(), width: w as u32, height: hgt as u32, stride: (w * 4) as u32 };
        1
    }
}

/// Drops everything for a new stream.
///
/// # Safety
/// [decoder] from phd_open.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_reset(decoder: *mut Decoder) {
    // SAFETY: as the caller promises.
    if let Some(d) = unsafe { decoder.as_mut() } {
        // SAFETY: the context is open.
        unsafe { avcodec_flush_buffers(d.ctx) };
    }
}

/// Its name ("FFmpeg H.265 (vaapi)"), valid while it lives.
///
/// # Safety
/// [decoder] from phd_open.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_name(decoder: *const Decoder) -> *const c_char {
    // SAFETY: as the caller promises.
    match unsafe { decoder.as_ref() } {
        Some(d) => d.name.as_ptr(),
        None => c"".as_ptr(),
    }
}

/// Lets it go.
///
/// # Safety
/// [decoder] from phd_open, not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn phd_close(decoder: *mut Decoder) {
    if !decoder.is_null() {
        // SAFETY: made by Box::into_raw in phd_open.
        drop(unsafe { Box::from_raw(decoder) });
    }
}

/// Pictures turned to RGB on the card, on Linux: FFmpeg's scale_vaapi (VA-API's
/// video processor, which takes the picture's own color description), and
/// handed out as a DMA-BUF (a mapping to DRM PRIME).
#[cfg(target_os = "linux")]
mod gpu {
    use super::*;

    /// libavutil/hwcontext_drm.h's descriptor, as laid out there.
    #[repr(C)]
    struct DrmObject {
        fd: i32,
        size: usize,
        format_modifier: u64,
    }
    #[repr(C)]
    struct DrmPlane {
        object_index: i32,
        offset: isize,
        pitch: isize,
    }
    #[repr(C)]
    struct DrmLayer {
        format: u32,
        nb_planes: i32,
        planes: [DrmPlane; 4],
    }
    #[repr(C)]
    struct DrmFrame {
        nb_objects: i32,
        objects: [DrmObject; 4],
        nb_layers: i32,
        layers: [DrmLayer; 4],
    }

    pub struct Plane {
        pub fourcc: u32,
        pub fd: i32,
        pub offset: u32,
        pub pitch: u32,
        pub modifier: u64,
    }

    /// A filter graph: VA-API pictures in, the same as RGB (BGRX) out.
    pub struct ToRgb {
        graph: *mut AVFilterGraph,
        source: *mut AVFilterContext,
        sink: *mut AVFilterContext,
        width: i32,
        height: i32,
        frames: *mut AVBufferRef,
    }

    impl ToRgb {
        /// For pictures like [frame] (its size and the decoder's pool).
        pub unsafe fn new(frame: *const AVFrame) -> Result<Self, String> {
            // SAFETY: FFmpeg's graph calls, checked; freed in Drop.
            unsafe {
                let mut this = Self {
                    graph: avfilter_graph_alloc(),
                    source: ptr::null_mut(),
                    sink: ptr::null_mut(),
                    width: (*frame).width,
                    height: (*frame).height,
                    frames: av_buffer_ref((*frame).hw_frames_ctx),
                };
                if this.graph.is_null() || this.frames.is_null() {
                    return Err("FFmpeg ran out of memory".to_owned());
                }
                // The source told of the pictures' pool before it starts: a
                // card's pictures can't be described any other way.
                this.source = avfilter_graph_alloc_filter(this.graph, avfilter_get_by_name(c"buffer".as_ptr()), c"in".as_ptr());
                if this.source.is_null() {
                    return Err("no picture source".to_owned());
                }
                let par = av_buffersrc_parameters_alloc();
                if par.is_null() {
                    return Err("FFmpeg ran out of memory".to_owned());
                }
                (*par).format = HW_FORMAT as i32;
                (*par).width = this.width;
                (*par).height = this.height;
                (*par).time_base = AVRational { num: 1, den: 90_000 };
                // Its colors from the start (see agent_colors), not changed
                // on the first picture.
                (*par).color_space = (*frame).colorspace;
                (*par).color_range = (*frame).color_range;
                (*par).sample_aspect_ratio = AVRational { num: 1, den: 1 };
                (*par).hw_frames_ctx = (*frame).hw_frames_ctx;
                let set = av_buffersrc_parameters_set(this.source, par);
                av_free(par.cast());
                if set < 0 {
                    return Err(format!("the pictures' pool wasn't taken ({})", error_text(set)));
                }
                let started = avfilter_init_str(this.source, ptr::null());
                if started < 0 {
                    return Err(format!("no picture source ({})", error_text(started)));
                }
                let scale = avfilter_get_by_name(c"scale_vaapi".as_ptr());
                if scale.is_null() {
                    return Err("FFmpeg has no scale_vaapi".to_owned());
                }
                let mut convert = ptr::null_mut();
                // Full-range RGB out, whatever range the picture is in (VA-API keeps
                // video range otherwise, and colors come out flat).
                let made = avfilter_graph_create_filter(&mut convert, scale, c"rgb".as_ptr(), c"format=bgr0:out_range=full".as_ptr(), ptr::null_mut(), this.graph);
                if made < 0 {
                    return Err(format!("the card can't turn pictures to RGB ({})", error_text(made)));
                }
                // RGB pictures kept out of the pool while they're shown.
                (*convert).extra_hw_frames = 4;
                let made = avfilter_graph_create_filter(&mut this.sink, avfilter_get_by_name(c"buffersink".as_ptr()), c"out".as_ptr(), ptr::null(), ptr::null_mut(), this.graph);
                if made < 0 {
                    return Err(format!("no picture sink ({})", error_text(made)));
                }
                if avfilter_link(this.source, 0, convert, 0) < 0 || avfilter_link(convert, 0, this.sink, 0) < 0 {
                    return Err("the filters wouldn't link".to_owned());
                }
                let configured = avfilter_graph_config(this.graph, ptr::null_mut());
                if configured < 0 {
                    return Err(format!("the card can't turn pictures to RGB ({})", error_text(configured)));
                }
                Ok(this)
            }
        }

        /// Whether [frame] can go through this graph (the same size and pool).
        pub unsafe fn fits(&self, frame: *const AVFrame) -> bool {
            // SAFETY: reading a frame's fields.
            unsafe { (*frame).width == self.width && (*frame).height == self.height && (*(*frame).hw_frames_ctx).data == (*self.frames).data }
        }

        /// [frame] as RGB, still on the card: a new frame, the caller's.
        pub unsafe fn convert(&mut self, frame: *mut AVFrame) -> Result<*mut AVFrame, String> {
            // SAFETY: the graph's calls; [frame] stays the caller's (kept ref).
            unsafe {
                let added = av_buffersrc_add_frame_flags(self.source, frame, AV_BUFFERSRC_FLAG_KEEP_REF as i32);
                if added < 0 {
                    return Err(format!("the picture wasn't taken ({})", error_text(added)));
                }
                let mut out = av_frame_alloc();
                if out.is_null() {
                    return Err("FFmpeg ran out of memory".to_owned());
                }
                let got = av_buffersink_get_frame(self.sink, out);
                if got < 0 {
                    av_frame_free(&mut out);
                    return Err(format!("no RGB picture came ({})", error_text(got)));
                }
                Ok(out)
            }
        }
    }

    impl Drop for ToRgb {
        fn drop(&mut self) {
            // SAFETY: FFmpeg's frees, tolerating null.
            unsafe {
                avfilter_graph_free(&mut self.graph);
                av_buffer_unref(&mut self.frames);
            }
        }
    }

    /// [held]'s RGB picture mapped as a DMA-BUF (kept in it): its one plane.
    pub unsafe fn map(held: &mut Held) -> Result<Plane, String> {
        // SAFETY: the mapping is FFmpeg's, kept in [held] with the picture.
        unsafe {
            held.mapped = av_frame_alloc();
            if held.mapped.is_null() {
                return Err("FFmpeg ran out of memory".to_owned());
            }
            (*held.mapped).format = AVPixelFormat::AV_PIX_FMT_DRM_PRIME as i32;
            let mapped = av_hwframe_map(held.mapped, held.rgb, AV_HWFRAME_MAP_READ as i32);
            if mapped < 0 {
                return Err(format!("the picture couldn't be shared ({})", error_text(mapped)));
            }
            let desc = &*((*held.mapped).data[0] as *const DrmFrame);
            if desc.nb_layers != 1 || desc.layers[0].nb_planes != 1 {
                return Err("the RGB picture isn't one plane".to_owned());
            }
            let layer = &desc.layers[0];
            let plane = &layer.planes[0];
            let object = desc.objects.get(plane.object_index as usize).ok_or("no such object")?;
            Ok(Plane {
                fourcc: layer.format,
                fd: object.fd,
                offset: plane.offset as u32,
                pitch: plane.pitch as u32,
                modifier: object.format_modifier,
            })
        }
    }
}

/// Pictures turned to BGRA on the card, on Windows: Direct3D 11's video
/// processor (on FFmpeg's own device), into a few textures shared with the
/// app's renderer (ANGLE opens them by their DXGI handle), each taken until
/// its picture is given back.
#[cfg(windows)]
mod d3d {
    // FFmpeg's bindings name Direct3D's interfaces too: only these from it.
    use ffmpeg_next::ffi::{AVBufferRef, AVFrame, AVHWFramesContext, av_buffer_ref, av_buffer_unref};
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};
    use windows::Win32::Foundation::{HANDLE, RECT};
    use windows::Win32::Graphics::Direct3D11::*;
    use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_RATIONAL, DXGI_SAMPLE_DESC};
    use windows::Win32::Graphics::Dxgi::IDXGIResource;
    use windows::core::Interface;

    /// libavutil/hwcontext_d3d11va.h's device, as laid out there.
    #[repr(C)]
    struct DeviceContext {
        device: *mut c_void,
        device_context: *mut c_void,
        video_device: *mut c_void,
        video_context: *mut c_void,
        lock: Option<unsafe extern "C" fn(*mut c_void)>,
        unlock: Option<unsafe extern "C" fn(*mut c_void)>,
        lock_ctx: *mut c_void,
    }

    use std::ffi::c_void;

    /// Shared textures turned to, at most: the app holds the next and the
    /// last three shown (Flutter's renderer may still be drawing one).
    const SLOTS: usize = 6;

    struct Slot {
        texture: ID3D11Texture2D,
        view: ID3D11VideoProcessorOutputView,
        handle: HANDLE,
        taken: Arc<AtomicBool>,
    }

    /// A shared texture with a picture in it, free again when dropped.
    pub struct Taken {
        pub handle: *mut c_void,
        texture: ID3D11Texture2D,
        device: ID3D11Device,
        context: ID3D11DeviceContext,
        taken: Arc<AtomicBool>,
    }

    impl Drop for Taken {
        fn drop(&mut self) {
            self.taken.store(false, Ordering::Release);
        }
    }

    impl Taken {
        /// The picture copied back to memory, as RGBA, with its size.
        pub fn pixels(&self) -> Option<(Vec<u8>, u32, u32)> {
            // SAFETY: a staging copy of our texture, mapped and read within
            // its rows, then let go.
            unsafe {
                let mut desc = D3D11_TEXTURE2D_DESC::default();
                self.texture.GetDesc(&mut desc);
                desc.Usage = D3D11_USAGE_STAGING;
                desc.BindFlags = 0;
                desc.MiscFlags = 0;
                desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ.0 as u32;
                let mut staging = None;
                self.device.CreateTexture2D(&desc, None, Some(&mut staging)).ok()?;
                let staging = staging?;
                self.context.CopyResource(&staging, &self.texture);
                let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
                self.context.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped)).ok()?;
                let (w, h) = (desc.Width as usize, desc.Height as usize);
                let mut out = Vec::with_capacity(w * h * 4);
                for row in 0..h {
                    let line = std::slice::from_raw_parts((mapped.pData as *const u8).add(row * mapped.RowPitch as usize), w * 4);
                    for px in line.chunks_exact(4) {
                        out.extend_from_slice(&[px[2], px[1], px[0], 255]);
                    }
                }
                self.context.Unmap(&staging, 0);
                Some((out, w as u32, h as u32))
            }
        }
    }

    pub struct ToRgb {
        device: ID3D11Device,
        context: ID3D11DeviceContext,
        video: ID3D11VideoDevice,
        video_context: ID3D11VideoContext,
        enumerator: ID3D11VideoProcessorEnumerator,
        processor: ID3D11VideoProcessor,
        slots: Vec<Slot>,
        width: i32,
        height: i32,
        frames: *mut AVBufferRef,
        lock: (Option<unsafe extern "C" fn(*mut c_void)>, Option<unsafe extern "C" fn(*mut c_void)>, *mut c_void),
    }

    fn said(e: windows::core::Error) -> String {
        e.message().to_string()
    }

    impl ToRgb {
        /// For pictures like [frame] (its size, on its device).
        pub unsafe fn new(frame: *const AVFrame) -> Result<Self, String> {
            // SAFETY: FFmpeg's Direct3D 11 device, borrowed and kept with
            // a reference of ours; textures and views made on it.
            unsafe {
                let frames_ref = av_buffer_ref((*frame).hw_frames_ctx);
                if frames_ref.is_null() {
                    return Err("FFmpeg ran out of memory".to_owned());
                }
                let frames = (*frames_ref).data as *const AVHWFramesContext;
                let dev = &*((*(*frames).device_ctx).hwctx as *const DeviceContext);
                let borrow = |p: &*mut c_void| p.cast::<c_void>();
                let device = ID3D11Device::from_raw_borrowed(&borrow(&dev.device)).ok_or("no device")?.clone();
                let context = ID3D11DeviceContext::from_raw_borrowed(&borrow(&dev.device_context)).ok_or("no device context")?.clone();
                let video = ID3D11VideoDevice::from_raw_borrowed(&borrow(&dev.video_device)).ok_or("no video device")?.clone();
                let video_context = ID3D11VideoContext::from_raw_borrowed(&borrow(&dev.video_context)).ok_or("no video context")?.clone();
                let (w, h) = ((*frame).width, (*frame).height);
                let content = D3D11_VIDEO_PROCESSOR_CONTENT_DESC {
                    InputFrameFormat: D3D11_VIDEO_FRAME_FORMAT_PROGRESSIVE,
                    InputFrameRate: DXGI_RATIONAL { Numerator: 60, Denominator: 1 },
                    InputWidth: w as u32,
                    InputHeight: h as u32,
                    OutputFrameRate: DXGI_RATIONAL { Numerator: 60, Denominator: 1 },
                    OutputWidth: w as u32,
                    OutputHeight: h as u32,
                    Usage: D3D11_VIDEO_USAGE_PLAYBACK_NORMAL,
                };
                let enumerator = video.CreateVideoProcessorEnumerator(&content).map_err(said)?;
                let processor = video.CreateVideoProcessor(&enumerator, 0).map_err(said)?;
                let mut slots = Vec::new();
                for _ in 0..SLOTS {
                    let desc = D3D11_TEXTURE2D_DESC {
                        Width: w as u32,
                        Height: h as u32,
                        MipLevels: 1,
                        ArraySize: 1,
                        Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                        Usage: D3D11_USAGE_DEFAULT,
                        BindFlags: (D3D11_BIND_RENDER_TARGET.0 | D3D11_BIND_SHADER_RESOURCE.0) as u32,
                        CPUAccessFlags: 0,
                        MiscFlags: D3D11_RESOURCE_MISC_SHARED.0 as u32,
                    };
                    let mut texture = None;
                    device.CreateTexture2D(&desc, None, Some(&mut texture)).map_err(said)?;
                    let texture = texture.ok_or("no texture")?;
                    let view_desc = D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC {
                        ViewDimension: D3D11_VPOV_DIMENSION_TEXTURE2D,
                        Anonymous: D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC_0 { Texture2D: D3D11_TEX2D_VPOV { MipSlice: 0 } },
                    };
                    let mut view = None;
                    video.CreateVideoProcessorOutputView(&texture, &enumerator, &view_desc, Some(&mut view)).map_err(said)?;
                    let handle = texture.cast::<IDXGIResource>().map_err(said)?.GetSharedHandle().map_err(said)?;
                    slots.push(Slot { texture, view: view.ok_or("no view")?, handle, taken: Arc::new(AtomicBool::new(false)) });
                }
                Ok(Self {
                    device,
                    context,
                    video,
                    video_context,
                    enumerator,
                    processor,
                    slots,
                    width: w,
                    height: h,
                    frames: frames_ref,
                    lock: (dev.lock, dev.unlock, dev.lock_ctx),
                })
            }
        }

        /// Whether [frame] can be turned with this (the same size and device).
        pub unsafe fn fits(&self, frame: *const AVFrame) -> bool {
            // SAFETY: reading a frame's fields.
            unsafe { (*frame).width == self.width && (*frame).height == self.height && (*(*frame).hw_frames_ctx).data == (*self.frames).data }
        }

        /// [frame] turned to BGRA in a free shared texture, taken.
        pub unsafe fn convert(&mut self, frame: *mut AVFrame) -> Result<Taken, String> {
            let slot = self
                .slots
                .iter()
                .find(|s| s.taken.compare_exchange(false, true, Ordering::AcqRel, Ordering::Relaxed).is_ok())
                .ok_or("every shared picture is still shown")?;
            // SAFETY: FFmpeg's picture (a texture array and its slice), and
            // the device used under FFmpeg's own lock.
            unsafe {
                let raw = (*frame).data[0].cast::<c_void>();
                let index = (*frame).data[1] as usize as u32;
                let input = ID3D11Texture2D::from_raw_borrowed(&raw).ok_or("no picture")?;
                let input_desc = D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC {
                    FourCC: 0,
                    ViewDimension: D3D11_VPIV_DIMENSION_TEXTURE2D,
                    Anonymous: D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC_0 { Texture2D: D3D11_TEX2D_VPIV { MipSlice: 0, ArraySlice: index } },
                };
                if let Some(lock) = self.lock.0 {
                    lock(self.lock.2);
                }
                let result = (|| -> Result<(), String> {
                    // The picture alone: FFmpeg's surfaces are taller than it
                    // (1080 rows in 1088), and the rest isn't picture.
                    let rect = RECT { left: 0, top: 0, right: self.width, bottom: self.height };
                    self.video_context.VideoProcessorSetStreamSourceRect(&self.processor, 0, true, Some(&rect));
                    self.video_context.VideoProcessorSetStreamDestRect(&self.processor, 0, true, Some(&rect));
                    // Its colors as the stream says: BT.709 or BT.601, video
                    // range or full; out as full-range RGB.
                    const MATRIX_709: u32 = 1 << 2;
                    const VIDEO_RANGE: u32 = 1 << 4;
                    const FULL_RANGE: u32 = 2 << 4;
                    let matrix = if (*frame).colorspace == ffmpeg_next::ffi::AVColorSpace::AVCOL_SPC_BT709 { MATRIX_709 } else { 0 };
                    let range = if (*frame).color_range == ffmpeg_next::ffi::AVColorRange::AVCOL_RANGE_JPEG { FULL_RANGE } else { VIDEO_RANGE };
                    let colors = D3D11_VIDEO_PROCESSOR_COLOR_SPACE { _bitfield: matrix | range };
                    self.video_context.VideoProcessorSetStreamColorSpace(&self.processor, 0, &colors);
                    self.video_context.VideoProcessorSetOutputColorSpace(&self.processor, &D3D11_VIDEO_PROCESSOR_COLOR_SPACE { _bitfield: 0 });
                    let mut view = None;
                    self.video.CreateVideoProcessorInputView(input, &self.enumerator, &input_desc, Some(&mut view)).map_err(said)?;
                    let stream = D3D11_VIDEO_PROCESSOR_STREAM {
                        Enable: true.into(),
                        pInputSurface: std::mem::ManuallyDrop::new(view),
                        ..Default::default()
                    };
                    let streams = [stream];
                    let blt = self.video_context.VideoProcessorBlt(&self.processor, &slot.view, 0, &streams).map_err(said);
                    let [mut stream] = streams;
                    std::mem::ManuallyDrop::drop(&mut stream.pInputSurface);
                    blt?;
                    // Done before the app's renderer reads it on its device.
                    self.context.Flush();
                    Ok(())
                })();
                if let Some(unlock) = self.lock.1 {
                    unlock(self.lock.2);
                }
                if let Err(e) = result {
                    slot.taken.store(false, Ordering::Release);
                    return Err(e);
                }
                Ok(Taken {
                    handle: slot.handle.0,
                    texture: slot.texture.clone(),
                    device: self.device.clone(),
                    context: self.context.clone(),
                    taken: slot.taken.clone(),
                })
            }
        }
    }

    impl Drop for ToRgb {
        fn drop(&mut self) {
            // SAFETY: our reference to FFmpeg's frames context.
            unsafe { av_buffer_unref(&mut self.frames) };
        }
    }
}
