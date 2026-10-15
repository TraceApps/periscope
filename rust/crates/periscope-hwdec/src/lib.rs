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

use std::ffi::{CStr, CString, c_char};
use std::ptr;

use ffmpeg_next::ffi::*;

/// The interface's version, for the app to check before using it.
pub const PHD_VERSION: u32 = 1;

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

pub struct Decoder {
    ctx: *mut AVCodecContext,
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
                packet: av_packet_alloc(),
                frame: av_frame_alloc(),
                sw_frame: av_frame_alloc(),
                name: CString::default(),
                picture: Vec::new(),
                width: 0,
                height: 0,
                stride: 0,
            });
            if this.ctx.is_null() || this.packet.is_null() || this.frame.is_null() || this.sw_frame.is_null() {
                av_buffer_unref(&mut device);
                return Err("FFmpeg ran out of memory".to_owned());
            }
            (*this.ctx).hw_device_ctx = device; // the context owns it now
            (*this.ctx).get_format = Some(pick_format);
            // Each picture out as soon as it's in: a remote desktop has no
            // frames to reorder, and a frame held back is a frame behind.
            (*this.ctx).flags |= AV_CODEC_FLAG_LOW_DELAY as i32;
            (*this.ctx).thread_count = 1;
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
            av_frame_free(&mut self.sw_frame);
            av_frame_free(&mut self.frame);
            av_packet_free(&mut self.packet);
            avcodec_free_context(&mut self.ctx);
        }
    }
}

impl Decoder {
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
