//! Hardware H.264 encoding through FFmpeg: VAAPI on Linux for now (AMD and
//! Intel; NVENC, AMF and QSV go through the same FFmpeg calls later), tuned
//! for latency rather than size: no B-frames, one frame in flight, and a
//! small rate buffer so a frame never waits on the ones after it.

use std::ffi::CString;
use std::ptr;
use std::time::Instant;

use anyhow::{Result, bail};
use ffmpeg_next::ffi::*;

/// What one frame cost.
pub struct EncodeStats {
    /// Converting the captured BGRA to the encoder's NV12 and uploading it.
    pub convert_ms: f64,
    /// Encoded bytes out for this frame.
    pub bytes: usize,
    /// Packets that came out for this call: normally one, the frame just in.
    pub packets: Vec<Vec<u8>>,
}

pub struct Encoder {
    ctx: *mut AVCodecContext,
    hw_device: *mut AVBufferRef,
    hw_frames: *mut AVBufferRef,
    sws: *mut SwsContext,
    sw_frame: *mut AVFrame,
    /// Points at the caller's BGRA for each conversion; owns no memory.
    src_frame: *mut AVFrame,
    pkt: *mut AVPacket,
    width: u32,
    /// What it encodes to: the input, or smaller to fit [MAX_OUTPUT] (or
    /// the most it was given).
    out: (u32, u32),
    /// The video processor, for frames already on the GPU.
    vpp: Option<crate::gpu::Vpp>,
}

/// The largest picture sent, each way. Every monitor at once (3840×1080
/// for two side by side) is scaled to fit, about one 1080p screen's worth
/// of pixels, which a phone decodes as fast as frames come; one monitor
/// shows at its own size.
pub const MAX_OUTPUT: (u32, u32) = (2560, 1440);

/// [width] × [height] scaled down, keeping its shape, to fit [max]; even,
/// as the encoder's 4:2:0 color needs.
pub fn fit(width: u32, height: u32, max: (u32, u32)) -> (u32, u32) {
    let scale = (f64::from(max.0) / f64::from(width))
        .min(f64::from(max.1) / f64::from(height))
        .min(1.0);
    let even = |v: f64| ((v.round() as u32) & !1).max(2);
    (even(f64::from(width) * scale), even(f64::from(height) * scale))
}

// The FFmpeg objects are used from one thread at a time.
unsafe impl Send for Encoder {}

fn check(ret: i32, what: &str) -> Result<i32> {
    if ret < 0 {
        let mut buf = [0i8; 128];
        unsafe { av_strerror(ret, buf.as_mut_ptr(), buf.len()) };
        let msg = unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) };
        bail!("{what}: {}", msg.to_string_lossy());
    }
    Ok(ret)
}

impl Encoder {
    pub fn new(width: u32, height: u32, fps: i32, bitrate: i64) -> Result<Self> {
        Self::fitting(width, height, fps, bitrate, MAX_OUTPUT)
    }

    /// As [new], scaled down to fit [max] rather than [MAX_OUTPUT].
    pub fn fitting(width: u32, height: u32, fps: i32, bitrate: i64, max: (u32, u32)) -> Result<Self> {
        Self::build(width, height, fps, bitrate, "high", max, 2)
    }

    /// As [fitting], with the rate control's buffer [frames] frames' worth:
    /// one in Game Mode, so no frame waits behind a big one before it, at
    /// the cost of some sharpness when the picture changes all at once.
    pub fn fitting_buffered(width: u32, height: u32, fps: i32, bitrate: i64, max: (u32, u32), frames: i64) -> Result<Self> {
        Self::build(width, height, fps, bitrate, "high", max, frames)
    }

    /// As [new], in an H.264 profile FFmpeg names: "high", "main" or
    /// "constrained_baseline" (for decoders that take nothing else).
    pub fn with_profile(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
    ) -> Result<Self> {
        Self::build(width, height, fps, bitrate, profile, MAX_OUTPUT, 2)
    }

    fn build(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        max: (u32, u32),
        buffered: i64,
    ) -> Result<Self> {
        let (ow, oh) = fit(width, height, max);
        unsafe {
            // The shared GPU where there is one, so surfaces from capture
            // are valid here too.
            let mut hw_device = match crate::gpu::gpu() {
                Some(g) => av_buffer_ref(g.device),
                None => ptr::null_mut(),
            };
            if hw_device.is_null() {
                let node = CString::new("/dev/dri/renderD128")?;
                check(
                    av_hwdevice_ctx_create(
                        &mut hw_device,
                        AVHWDeviceType::AV_HWDEVICE_TYPE_VAAPI,
                        node.as_ptr(),
                        ptr::null_mut(),
                        0,
                    ),
                    "open VAAPI device",
                )?;
            }

            let name = CString::new("h264_vaapi")?;
            let codec = avcodec_find_encoder_by_name(name.as_ptr());
            if codec.is_null() {
                bail!("FFmpeg has no h264_vaapi encoder");
            }
            let ctx = avcodec_alloc_context3(codec);
            (*ctx).width = ow as i32;
            (*ctx).height = oh as i32;
            (*ctx).time_base = AVRational { num: 1, den: fps };
            (*ctx).framerate = AVRational { num: fps, den: 1 };
            (*ctx).pix_fmt = AVPixelFormat::AV_PIX_FMT_VAAPI;
            (*ctx).bit_rate = bitrate;
            (*ctx).rc_max_rate = bitrate;
            // A couple of frames' worth (one in Game Mode): a big frame is
            // spread thin rather than held back.
            (*ctx).rc_buffer_size = (bitrate / fps as i64 * buffered.max(1)) as i32;
            (*ctx).max_b_frames = 0;
            // Long: keyframes are the big ones, and with the tight rate
            // control latency needs, each is blurry or starves the frames
            // after it. One at the start and when a viewer asks after a loss.
            (*ctx).gop_size = fps * 60;
            (*ctx).flags |= AV_CODEC_FLAG_LOW_DELAY as i32;

            let hw_frames = av_hwframe_ctx_alloc(hw_device);
            let frames = (*hw_frames).data as *mut AVHWFramesContext;
            (*frames).format = AVPixelFormat::AV_PIX_FMT_VAAPI;
            (*frames).sw_format = AVPixelFormat::AV_PIX_FMT_NV12;
            (*frames).width = ow as i32;
            (*frames).height = oh as i32;
            (*frames).initial_pool_size = 8;
            check(av_hwframe_ctx_init(hw_frames), "set up VAAPI frames")?;
            (*ctx).hw_frames_ctx = av_buffer_ref(hw_frames);

            let mut opts = ptr::null_mut();
            for (k, v) in [
                ("async_depth", "1"),
                ("rc_mode", "CBR"),
                ("profile", profile),
            ] {
                let (k, v) = (CString::new(k)?, CString::new(v)?);
                av_dict_set(&mut opts, k.as_ptr(), v.as_ptr(), 0);
            }
            let opened = avcodec_open2(ctx, codec, &mut opts);
            av_dict_free(&mut opts);
            check(opened, "open the encoder")?;

            // The color conversion runs on the CPU until frames come in as
            // DMA-BUFs, so it's split across cores: a frame's rows in
            // slices, each on its own thread.
            let sws = sws_alloc_context();
            if sws.is_null() {
                bail!("no BGRA to NV12 converter");
            }
            let threads = std::thread::available_parallelism().map_or(4, |n| n.get().min(8));
            for (k, v) in [
                ("srcw", width as i64),
                ("srch", height as i64),
                ("src_format", AVPixelFormat::AV_PIX_FMT_BGRA as i64),
                ("dstw", ow as i64),
                ("dsth", oh as i64),
                ("dst_format", AVPixelFormat::AV_PIX_FMT_NV12 as i64),
                // Sharp when the size stays, and averaged when scaled down so
                // text doesn't shimmer.
                (
                    "sws_flags",
                    if (ow, oh) == (width, height) {
                        SwsFlags::SWS_POINT as i64
                    } else {
                        SwsFlags::SWS_AREA as i64
                    },
                ),
                ("threads", threads as i64),
            ] {
                let k = CString::new(k)?;
                check(
                    av_opt_set_int(sws as *mut _, k.as_ptr(), v, 0),
                    "configure the converter",
                )?;
            }
            check(
                sws_init_context(sws, ptr::null_mut(), ptr::null_mut()),
                "start the converter",
            )?;
            let sw_frame = av_frame_alloc();
            (*sw_frame).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
            (*sw_frame).width = ow as i32;
            (*sw_frame).height = oh as i32;
            check(av_frame_get_buffer(sw_frame, 32), "allocate a frame")?;

            let src_frame = av_frame_alloc();
            (*src_frame).format = AVPixelFormat::AV_PIX_FMT_BGRA as i32;
            (*src_frame).width = width as i32;
            (*src_frame).height = height as i32;

            Ok(Self {
                ctx,
                hw_device,
                hw_frames,
                sws,
                sw_frame,
                src_frame,
                pkt: av_packet_alloc(),
                width,
                out: (ow, oh),
                vpp: None,
            })
        }
    }

    /// The size of the pictures it makes.
    pub fn output_size(&self) -> (u32, u32) {
        self.out
    }

    /// Encodes one BGRA frame, [width] × [height], 4 bytes a pixel, rows
    /// packed. Returns the packets that are ready.
    pub fn encode_bgra(&mut self, bgra: &[u8], pts: i64) -> Result<EncodeStats> {
        self.encode_bgra_strided(bgra, (self.width * 4) as i32, pts, false)
    }

    /// As [encode_bgra], with rows [stride] bytes apart; [keyframe] forces
    /// one (a client that lost a frame asks for it).
    pub fn encode_bgra_strided(
        &mut self,
        bgra: &[u8],
        stride: i32,
        pts: i64,
        keyframe: bool,
    ) -> Result<EncodeStats> {
        unsafe {
            let t0 = Instant::now();
            check(av_frame_make_writable(self.sw_frame), "reuse a frame")?;
            // The captured picture, wrapped (not copied) as a frame.
            let src = self.src_frame;
            (*src).data[0] = bgra.as_ptr() as *mut u8;
            (*src).linesize[0] = stride;
            // Frame to frame, so FFmpeg can split it across its threads.
            check(
                sws_scale_frame(self.sws, self.sw_frame, src),
                "convert the frame",
            )?;
            (*src).data[0] = ptr::null_mut();
            let hw = av_frame_alloc();
            check(
                av_hwframe_get_buffer(self.hw_frames, hw, 0),
                "take a GPU frame",
            )?;
            check(
                av_hwframe_transfer_data(hw, self.sw_frame, 0),
                "upload the frame",
            )?;
            let convert_ms = t0.elapsed().as_secs_f64() * 1e3;
            self.encode_hw(hw, pts, keyframe, convert_ms)
        }
    }

    /// Encodes frames already on the GPU (see [crate::gpu]): each placed
    /// surface is scaled into its place in one of the encoder's own, with
    /// the rest black, and that is encoded. The CPU touches no pixels.
    pub fn encode_placed(
        &mut self,
        placed: &[crate::gpu::Placed],
        canvas: (u32, u32),
        pts: i64,
        keyframe: bool,
    ) -> Result<EncodeStats> {
        let Some(gpu) = crate::gpu::gpu() else {
            bail!("no GPU for GPU frames");
        };
        if self.vpp.is_none() {
            self.vpp = Some(crate::gpu::Vpp::new(gpu)?);
        }
        let vpp = self.vpp.as_ref().unwrap();
        unsafe {
            let t0 = Instant::now();
            let hw = av_frame_alloc();
            if av_hwframe_get_buffer(self.hw_frames, hw, 0) < 0 {
                let mut f = hw;
                av_frame_free(&mut f);
                bail!("out of encoder surfaces");
            }
            let target = (*hw).data[3] as usize as crate::va::VASurfaceID;
            let (ow, oh) = self.out;
            let (sx, sy) = (
                f64::from(ow) / f64::from(canvas.0.max(1)),
                f64::from(oh) / f64::from(canvas.1.max(1)),
            );
            let scale = |v: u32, by: f64| ((f64::from(v) * by).round() as u32) & !1;
            for p in placed {
                let to = crate::gpu::Rect {
                    x: scale(p.at.0, sx),
                    y: scale(p.at.1, sy),
                    w: scale(p.size.0, sx).max(2),
                    h: scale(p.size.1, sy).max(2),
                };
                if let Err(e) = vpp.blit(p.frame.surface(), p.size, target, to) {
                    let mut f = hw;
                    av_frame_free(&mut f);
                    return Err(e);
                }
            }
            gpu.sync(target)?;
            let convert_ms = t0.elapsed().as_secs_f64() * 1e3;
            self.encode_hw(hw, pts, keyframe, convert_ms)
        }
    }

    /// Sends a GPU frame (freed here) to the encoder and takes what's ready.
    unsafe fn encode_hw(
        &mut self,
        mut hw: *mut AVFrame,
        pts: i64,
        keyframe: bool,
        convert_ms: f64,
    ) -> Result<EncodeStats> {
        unsafe {
            (*hw).pts = pts;
            if keyframe {
                (*hw).pict_type = AVPictureType::AV_PICTURE_TYPE_I;
                (*hw).flags |= AV_FRAME_FLAG_KEY;
            }
            let sent = avcodec_send_frame(self.ctx, hw);
            av_frame_free(&mut hw);
            check(sent, "encode")?;

            let mut packets = Vec::new();
            let mut bytes = 0;
            loop {
                let ret = avcodec_receive_packet(self.ctx, self.pkt);
                if ret == AVERROR(EAGAIN) || ret == AVERROR_EOF {
                    break;
                }
                check(ret, "take the encoded frame")?;
                let data =
                    std::slice::from_raw_parts((*self.pkt).data, (*self.pkt).size as usize);
                bytes += data.len();
                packets.push(data.to_vec());
                av_packet_unref(self.pkt);
            }
            Ok(EncodeStats {
                convert_ms,
                bytes,
                packets,
            })
        }
    }
}

impl Drop for Encoder {
    fn drop(&mut self) {
        unsafe {
            avcodec_free_context(&mut self.ctx);
            av_frame_free(&mut self.sw_frame);
            av_frame_free(&mut self.src_frame);
            av_packet_free(&mut self.pkt);
            sws_freeContext(self.sws);
            av_buffer_unref(&mut self.hw_frames);
            av_buffer_unref(&mut self.hw_device);
        }
    }
}

/// A frame of moving bars and a sweeping block, so every frame differs as
/// a desktop in motion does.
pub fn test_pattern(bgra: &mut [u8], width: u32, height: u32, frame: usize) {
    let (w, h) = (width as usize, height as usize);
    let shift = frame * 8;
    for y in 0..h {
        let row = &mut bgra[y * w * 4..(y + 1) * w * 4];
        for x in 0..w {
            let v = (((x + shift) / 64 + y / 64) % 2) as u8 * 180 + 30;
            let i = x * 4;
            row[i] = v;
            row[i + 1] = (x * 255 / w) as u8;
            row[i + 2] = (y * 255 / h) as u8;
            row[i + 3] = 255;
        }
    }
    let bx = (frame * 16) % w.saturating_sub(200).max(1);
    for y in h / 3..h / 3 + 200 {
        for x in bx..bx + 200 {
            let i = (y * w + x) * 4;
            bgra[i..i + 4].copy_from_slice(&[255, 255, 255, 255]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn big_pictures_are_scaled_to_fit() {
        assert_eq!(fit(1920, 1080, MAX_OUTPUT), (1920, 1080));
        assert_eq!(fit(3840, 1080, MAX_OUTPUT), (2560, 720));
        assert_eq!(fit(3840, 2160, MAX_OUTPUT), (2560, 1440));
    }
}
