//! H.264 encoding through FFmpeg, on the graphics card where there is one:
//! VAAPI on Linux (AMD and Intel), or NVIDIA's NVENC with its own driver
//! (OpenH264 in software where there's neither, as in most virtual machines);
//! on Windows NVIDIA's
//! NVENC, AMD's AMF, or
//! Media Foundation (whatever encoder the card's maker installed, and
//! Microsoft's own in software when there's none), and OpenH264 when none of
//! those opens (Safe Mode turns Media Foundation off). Tuned for latency rather
//! than size: no B-frames, one frame in flight, and a small rate buffer so a
//! frame never waits on the ones after it.

use std::ffi::CString;
use std::ptr;
use std::time::Instant;

use anyhow::{Result, bail};
use ffmpeg_next::ffi::*;

/// The video codec an encoder makes: H.264 everywhere; H.265 (HEVC) where the
/// graphics card encodes it (Linux, through VA-API).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum VideoCodec {
    #[default]
    H264,
    H265,
}

impl VideoCodec {
    /// What the picture is, in words for the About page and the log.
    pub fn label(self) -> &'static str {
        match self {
            VideoCodec::H264 => "H.264",
            VideoCodec::H265 => "H.265",
        }
    }
}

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
    #[cfg(target_os = "linux")]
    vpp: Option<crate::gpu::Vpp>,
    /// OpenH264 in software, where VA-API isn't there (Linux) or no
    /// encoder of Windows' own opens; [sw_frame] is then YUV 4:2:0 for it,
    /// and [ctx] unused.
    soft: Option<(openh264::encoder::Encoder, Instant)>,
    /// FFmpeg's name for the encoder in use ("h264_vaapi", "h264_nvenc").
    name: &'static str,
    codec: VideoCodec,
}

/// The encoders sessions here last used, one per codec (FFmpeg's names),
/// for the computer's page on the server; kept across restarts.
pub fn used() -> Vec<String> {
    used_list().lock().unwrap().clone()
}

/// [name] encoded a session: remembered, and the server told when it's new.
pub fn note_used(name: &str) {
    let codec = |n: &str| n.split('_').next().unwrap_or("").to_owned();
    let mut list = used_list().lock().unwrap();
    if list.iter().any(|n| n == name) {
        return;
    }
    list.retain(|n| codec(n) != codec(name));
    list.push(name.to_owned());
    // H.264 first, as the page says them.
    list.sort_by_key(|n| codec(n) != "h264");
    let _ = std::fs::write(used_path(), serde_json::to_string(&*list).unwrap_or_default());
    crate::settings::ABOUT_CHANGED.store(true, std::sync::atomic::Ordering::Relaxed);
}

fn used_path() -> std::path::PathBuf {
    crate::os::config_dir().join("encoders.json")
}

fn used_list() -> &'static std::sync::Mutex<Vec<String>> {
    static USED: std::sync::OnceLock<std::sync::Mutex<Vec<String>>> = std::sync::OnceLock::new();
    USED.get_or_init(|| {
        let saved = std::fs::read_to_string(used_path()).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default();
        std::sync::Mutex::new(saved)
    })
}

/// Whether [Encoder::set_bitrate] is used: not while FFmpeg's nvenc forces
/// an IDR for it.
const IN_PLACE_BITRATE: bool = false;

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
        let mut buf = [0 as std::ffi::c_char; 128];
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
        Self::build(width, height, fps, bitrate, "high", max, 2, VideoCodec::H264)
    }

    /// As [fitting], with the rate control's buffer [frames] frames' worth
    /// (one in Game Mode, so no frame waits behind a big one before it, at
    /// the cost of some sharpness when the picture changes all at once), in
    /// [codec] (H.265 Main when that's asked for).
    pub fn fitting_codec(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        max: (u32, u32),
        frames: i64,
        codec: VideoCodec,
    ) -> Result<Self> {
        let profile = if codec == VideoCodec::H265 { "main" } else { "high" };
        Self::build(width, height, fps, bitrate, profile, max, frames, codec)
    }

    /// Which codec this makes.
    pub fn codec(&self) -> VideoCodec {
        self.codec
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
        Self::build(width, height, fps, bitrate, profile, MAX_OUTPUT, 2, VideoCodec::H264)
    }

    /// On Linux: VA-API, NVIDIA's own encoder with its driver, or for H.264
    /// OpenH264 in software where neither can be had (no render node, or none
    /// that encodes).
    #[cfg(target_os = "linux")]
    #[allow(clippy::too_many_arguments)]
    fn build(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        max: (u32, u32),
        buffered: i64,
        codec: VideoCodec,
    ) -> Result<Self> {
        let vaapi = || Self::build_vaapi(width, height, fps, bitrate, profile, max, buffered, codec);
        let nvenc = || Self::build_nvenc(width, height, fps, bitrate, profile, max, buffered, codec);
        // Not VA-API first where it has nothing to encode with: its add-on
        // for NVIDIA's driver only decodes.
        let made = match (nvidia(), crate::gpu::gpu().is_some()) {
            (true, false) => nvenc().or_else(|e| vaapi().map_err(|v| anyhow::anyhow!("NVENC: {e:#}; VA-API: {v:#}"))),
            (true, true) => vaapi().or_else(|v| nvenc().map_err(|e| anyhow::anyhow!("VA-API: {v:#}; NVENC: {e:#}"))),
            (false, _) => vaapi(),
        };
        match made {
            Ok(e) => Ok(e),
            // No render node, or a driver that can't encode H.264 (Fedora's
            // Mesa has it taken out): GPU frames are copied out for it.
            Err(e) if codec == VideoCodec::H264 => {
                logln!("no H.264 on the graphics card ({e:#}): encoding in software (OpenH264)");
                Self::build_soft(width, height, fps, bitrate, max)
            }
            Err(e) => Err(e),
        }
    }

    /// NVIDIA's encoder, fed NV12 frames from memory, as on Windows.
    #[cfg(target_os = "linux")]
    #[allow(clippy::too_many_arguments)]
    fn build_nvenc(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        max: (u32, u32),
        buffered: i64,
        codec: VideoCodec,
    ) -> Result<Self> {
        let h265 = codec == VideoCodec::H265;
        let name: &'static str = if h265 { "hevc_nvenc" } else { "h264_nvenc" };
        let out = fit(width, height, max);
        let started = Instant::now();
        // SAFETY: FFmpeg's objects, made for this encoder and freed with it.
        unsafe {
            let sws = Self::converter(width, height, out, AVPixelFormat::AV_PIX_FMT_NV12)?;
            let ctx = match open_named(name, NVENC, out, fps, bitrate, profile, buffered, h265, ptr::null_mut()) {
                Ok(ctx) => ctx,
                Err(e) => {
                    sws_freeContext(sws);
                    static SAID: std::sync::Once = std::sync::Once::new();
                    if nvidia() {
                        SAID.call_once(|| logln!("{name} won't start ({e:#}); NVIDIA's devices: {}. If one isn't permitted, it was loaded after this service: restart it", nvidia_devices()));
                    }
                    return Err(e);
                }
            };
            logln!("{name} started in {} ms", started.elapsed().as_millis());
            let sw_frame = av_frame_alloc();
            (*sw_frame).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
            (*sw_frame).width = out.0 as i32;
            (*sw_frame).height = out.1 as i32;
            let src_frame = av_frame_alloc();
            (*src_frame).format = AVPixelFormat::AV_PIX_FMT_BGRA as i32;
            (*src_frame).width = width as i32;
            (*src_frame).height = height as i32;
            // Whole from here, so that Drop frees it all.
            let made = Self {
                ctx,
                hw_device: ptr::null_mut(),
                hw_frames: ptr::null_mut(),
                sws,
                sw_frame,
                src_frame,
                pkt: av_packet_alloc(),
                width,
                out,
                vpp: None,
                soft: None,
                name,
                codec,
            };
            check(av_frame_get_buffer(sw_frame, 32), "allocate a frame")?;
            Ok(made)
        }
    }

    /// OpenH264, fed YUV 4:2:0 converted from the captured BGRA: tuned for
    /// screens and latency (a keyframe only at the start and when asked),
    /// held to the bitrate, which OpenH264 does only by skipping a frame
    /// now and then: better than a burst the connection can't carry.
    fn build_soft(width: u32, height: u32, fps: i32, bitrate: i64, max: (u32, u32)) -> Result<Self> {
        use openh264::encoder::{BitRate, EncoderConfig, FrameRate, IntraFramePeriod, RateControlMode, UsageType};
        let (ow, oh) = fit(width, height, max);
        let config = EncoderConfig::new()
            .usage_type(UsageType::ScreenContentRealTime)
            .rate_control_mode(RateControlMode::Bitrate)
            .bitrate(BitRate::from_bps(bitrate.clamp(100_000, u32::MAX as i64) as u32))
            .max_frame_rate(FrameRate::from_hz(fps.max(1) as f32))
            .skip_frames(true)
            // Neither applies to screen content (OpenH264 says so, and turns
            // them off).
            .adaptive_quantization(false)
            .background_detection(false)
            .intra_frame_period(IntraFramePeriod::from_num_frames((fps.max(1) * 60) as u32))
            .num_threads(std::thread::available_parallelism().map_or(2, |n| n.get().min(4)) as u16);
        let soft = openh264::encoder::Encoder::with_api_config(openh264::OpenH264API::from_source(), config)
            .map_err(|e| anyhow::anyhow!("start OpenH264: {e}"))?;
        unsafe {
            let sws = Self::converter(width, height, (ow, oh), AVPixelFormat::AV_PIX_FMT_YUV420P)?;
            let sw_frame = av_frame_alloc();
            (*sw_frame).format = AVPixelFormat::AV_PIX_FMT_YUV420P as i32;
            (*sw_frame).width = ow as i32;
            (*sw_frame).height = oh as i32;
            check(av_frame_get_buffer(sw_frame, 32), "allocate a frame")?;
            let src_frame = av_frame_alloc();
            (*src_frame).format = AVPixelFormat::AV_PIX_FMT_BGRA as i32;
            (*src_frame).width = width as i32;
            (*src_frame).height = height as i32;
            Ok(Self {
                ctx: ptr::null_mut(),
                hw_device: ptr::null_mut(),
                hw_frames: ptr::null_mut(),
                sws,
                sw_frame,
                src_frame,
                pkt: av_packet_alloc(),
                width,
                out: (ow, oh),
                #[cfg(target_os = "linux")]
                vpp: None,
                soft: Some((soft, Instant::now())),
                name: "openh264",
                codec: VideoCodec::H264,
            })
        }
    }

    /// The BGRA to [format] converter, [width] × [height] to [out], split
    /// across cores (a frame's rows in slices, each on its own thread).
    unsafe fn converter(width: u32, height: u32, out: (u32, u32), format: AVPixelFormat) -> Result<*mut SwsContext> {
        let (ow, oh) = out;
        unsafe {
            let sws = sws_alloc_context();
            if sws.is_null() {
                bail!("no picture converter");
            }
            let threads = std::thread::available_parallelism().map_or(4, |n| n.get().min(8));
            for (k, v) in [
                ("srcw", width as i64),
                ("srch", height as i64),
                ("src_format", AVPixelFormat::AV_PIX_FMT_BGRA as i64),
                ("dstw", ow as i64),
                ("dsth", oh as i64),
                ("dst_format", format as i64),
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
                check(av_opt_set_int(sws as *mut _, k.as_ptr(), v, 0), "configure the converter")?;
            }
            check(sws_init_context(sws, ptr::null_mut(), ptr::null_mut()), "start the converter")?;
            Ok(sws)
        }
    }

    #[cfg(target_os = "linux")]
    #[allow(clippy::too_many_arguments)]
    fn build_vaapi(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        max: (u32, u32),
        buffered: i64,
        codec: VideoCodec,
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

            let encoder_name: &'static str = if codec == VideoCodec::H265 { "hevc_vaapi" } else { "h264_vaapi" };
            let name = CString::new(encoder_name)?;
            let av_codec = avcodec_find_encoder_by_name(name.as_ptr());
            if av_codec.is_null() {
                bail!("FFmpeg has no {encoder_name} encoder");
            }
            let ctx = avcodec_alloc_context3(av_codec);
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
            // What's made so far, let go of when the rest can't be: this is
            // tried again for every new picture size and rate.
            let undo = |mut ctx, mut hw_frames, mut hw_device| {
                avcodec_free_context(&mut ctx);
                av_buffer_unref(&mut hw_frames);
                av_buffer_unref(&mut hw_device);
            };
            if let Err(e) = check(av_hwframe_ctx_init(hw_frames), "set up VAAPI frames") {
                undo(ctx, hw_frames, hw_device);
                return Err(e);
            }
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
            let opened = avcodec_open2(ctx, av_codec, &mut opts);
            av_dict_free(&mut opts);
            if let Err(e) = check(opened, "open the encoder") {
                undo(ctx, hw_frames, hw_device);
                return Err(e);
            }

            // The color conversion runs on the CPU until frames come in as
            // DMA-BUFs (see [converter]).
            let sws = Self::converter(width, height, (ow, oh), AVPixelFormat::AV_PIX_FMT_NV12)?;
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
                soft: None,
                name: encoder_name,
                codec,
            })
        }
    }

    /// On Windows: the first encoder of [WINDOWS_ENCODERS] that opens, fed
    /// NV12 frames from memory. The one that worked is tried first next
    /// time, so a computer without NVIDIA or AMD drivers doesn't try those
    /// on every new picture size.
    #[cfg(windows)]
    #[allow(clippy::too_many_arguments)]
    fn build(
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        max: (u32, u32),
        buffered: i64,
        codec: VideoCodec,
    ) -> Result<Self> {
        use std::sync::atomic::{AtomicUsize, Ordering};
        static WORKED: AtomicUsize = AtomicUsize::new(usize::MAX);
        static WORKED_HEVC: AtomicUsize = AtomicUsize::new(usize::MAX);
        let h265 = codec == VideoCodec::H265;
        let (list, worked): (&[(&str, &[(&str, &str)])], &AtomicUsize) =
            if h265 { (&WINDOWS_HEVC_ENCODERS, &WORKED_HEVC) } else { (&WINDOWS_ENCODERS, &WORKED) };
        let (ow, oh) = fit(width, height, max);
        let first = worked.load(Ordering::Relaxed);
        let order: Vec<usize> = std::iter::once(first)
            .filter(|i| *i < list.len())
            .chain((0..list.len()).filter(|i| *i != first))
            .collect();
        let mut tried = Vec::new();
        for i in order {
            let (name, options) = list[i];
            match unsafe { open_named(name, options, (ow, oh), fps, bitrate, profile, buffered, h265, ptr::null_mut()) } {
                Ok(ctx) => {
                    let software = options.contains(&("hw_encoding", "0"));
                    if worked.swap(i, Ordering::Relaxed) != i {
                        logln!("encoding with {name}{}", if software { " (software)" } else { "" });
                    }
                    // Media Foundation in software, told apart from the card's.
                    let name = if software && name == "h264_mf" { "h264_mf_software" } else { name };
                    let (sws, sw_frame, src_frame) = unsafe { converter(width, height, ow, oh)? };
                    return Ok(Self {
                        ctx,
                        hw_device: ptr::null_mut(),
                        hw_frames: ptr::null_mut(),
                        sws,
                        sw_frame,
                        src_frame,
                        pkt: unsafe { av_packet_alloc() },
                        width,
                        out: (ow, oh),
                        soft: None,
                        name,
                        codec,
                    });
                }
                Err(e) => tried.push(format!("{name}: {e}")),
            }
        }
        // None of Windows' own (Safe Mode turns Media Foundation off and
        // loads no graphics driver): H.264 in software, as on Linux.
        if !h265 {
            static SAID: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
            if !SAID.swap(true, Ordering::Relaxed) {
                logln!("no H.264 encoder of Windows' own would open ({}): encoding in software (OpenH264)", tried.join("; "));
            }
            return Self::build_soft(width, height, fps, bitrate, max);
        }
        bail!("no {} encoder would open ({})", codec.label(), tried.join("; "))
    }

    /// NVIDIA's encoder for frames left on the graphics card ([device]'s
    /// BGRA textures, see win/capture.rs), at their own size: it converts
    /// the colors itself, so nothing crosses to memory and back.
    #[cfg(windows)]
    #[allow(clippy::too_many_arguments)]
    pub fn for_textures(
        device: &windows::Win32::Graphics::Direct3D11::ID3D11Device,
        width: u32,
        height: u32,
        fps: i32,
        bitrate: i64,
        profile: &str,
        buffered: i64,
        codec: VideoCodec,
    ) -> Result<Self> {
        let h265 = codec == VideoCodec::H265;
        let (name, options) = if h265 { WINDOWS_HEVC_ENCODERS[0] } else { WINDOWS_ENCODERS[0] };
        // SAFETY: FFmpeg's device and frames contexts, made for this encoder
        // and freed with it (Drop); the device given gets a reference of its
        // own, released with the device context.
        unsafe {
            let mut hw_device = av_hwdevice_ctx_alloc(AVHWDeviceType::AV_HWDEVICE_TYPE_D3D11VA);
            if hw_device.is_null() {
                bail!("no Direct3D 11 device context");
            }
            let dctx = (*hw_device).data as *mut AVHWDeviceContext;
            let d3d = (*dctx).hwctx as *mut AVD3D11VADeviceContext;
            (*d3d).device = windows::core::Interface::into_raw(device.clone()) as *mut _;
            if let Err(e) = check(av_hwdevice_ctx_init(hw_device), "set up the Direct3D device") {
                av_buffer_unref(&mut hw_device);
                return Err(e);
            }
            let mut hw_frames = av_hwframe_ctx_alloc(hw_device);
            if hw_frames.is_null() {
                av_buffer_unref(&mut hw_device);
                bail!("no Direct3D frames context");
            }
            let frames = (*hw_frames).data as *mut AVHWFramesContext;
            (*frames).format = AVPixelFormat::AV_PIX_FMT_D3D11;
            (*frames).sw_format = AVPixelFormat::AV_PIX_FMT_BGRA;
            (*frames).width = width as i32;
            (*frames).height = height as i32;
            (*frames).initial_pool_size = 4;
            // Render targets, as encoders take their input textures.
            let fctx = (*frames).hwctx as *mut AVD3D11VAFramesContext;
            (*fctx).BindFlags = 0x20; // D3D11_BIND_RENDER_TARGET
            if let Err(e) = check(av_hwframe_ctx_init(hw_frames), "set up Direct3D frames") {
                av_buffer_unref(&mut hw_frames);
                av_buffer_unref(&mut hw_device);
                return Err(e);
            }
            let ctx = match open_named(name, options, (width, height), fps, bitrate, profile, buffered, h265, hw_frames) {
                Ok(ctx) => ctx,
                Err(e) => {
                    av_buffer_unref(&mut hw_frames);
                    av_buffer_unref(&mut hw_device);
                    return Err(e);
                }
            };
            Ok(Self {
                ctx,
                hw_device,
                hw_frames,
                sws: ptr::null_mut(),
                sw_frame: ptr::null_mut(),
                src_frame: ptr::null_mut(),
                pkt: av_packet_alloc(),
                width,
                out: (width, height),
                soft: None,
                name,
                codec,
            })
        }
    }

    /// Encodes a frame left on the graphics card ([texture], on [device]):
    /// copied on the card into one of the encoder's own, and encoded there.
    #[cfg(windows)]
    pub fn encode_texture(
        &mut self,
        device: &windows::Win32::Graphics::Direct3D11::ID3D11Device,
        texture: &windows::Win32::Graphics::Direct3D11::ID3D11Texture2D,
        pts: i64,
        keyframe: bool,
    ) -> Result<EncodeStats> {
        use windows::Win32::Graphics::Direct3D11::ID3D11Texture2D;
        use windows::core::Interface as _;
        // SAFETY: a frame from the encoder's own pool, its texture borrowed
        // (FFmpeg owns it) while the picture's copied in on the device's
        // context, which is safe across threads (see win/capture.rs).
        unsafe {
            let t0 = Instant::now();
            let mut hw = av_frame_alloc();
            if let Err(e) = check(av_hwframe_get_buffer(self.hw_frames, hw, 0), "take a GPU frame") {
                av_frame_free(&mut hw);
                return Err(e);
            }
            let raw = (*hw).data[0] as *mut std::ffi::c_void;
            let index = (*hw).data[1] as usize as u32;
            let Some(target) = ID3D11Texture2D::from_raw_borrowed(&raw) else {
                av_frame_free(&mut hw);
                bail!("the GPU frame has no texture");
            };
            let context = device.GetImmediateContext()?;
            context.CopySubresourceRegion(target, index, 0, 0, 0, texture, 0, None);
            let convert_ms = t0.elapsed().as_secs_f64() * 1e3;
            self.encode_hw(hw, pts, keyframe, convert_ms)
        }
    }

    /// Whether it takes frames left on the graphics card ([for_textures]).
    #[cfg(windows)]
    pub fn takes_textures(&self) -> bool {
        !self.hw_frames.is_null() && self.sws.is_null()
    }

    /// A new bitrate without a new encoder, and so without a keyframe (and
    /// the stutter one brings), where the encoder can: NVENC reconfigures
    /// between frames (FFmpeg's nvenc reads these each frame). False where
    /// it can't (VAAPI, AMF, Media Foundation): a new encoder is needed.
    pub fn set_bitrate(&mut self, bitrate: i64, fps: u32, buffered: i64) -> bool {
        // Off: FFmpeg's nvenc reconfigures by resetting the encoder with a
        // forced IDR whenever the bitrate changes, so in place is no better
        // than a new encoder, and skips the tolerance a new one has. Kept for
        // when an encoder truly takes it without a keyframe.
        if !IN_PLACE_BITRATE || !self.name.contains("nvenc") {
            return false;
        }
        // SAFETY: the context is this encoder's own, and nothing else uses it now.
        unsafe {
            (*self.ctx).bit_rate = bitrate;
            (*self.ctx).rc_max_rate = bitrate;
            (*self.ctx).rc_buffer_size = (bitrate / i64::from(fps.max(1)) * buffered.max(1)) as i32;
        }
        true
    }

    /// Whether it takes a new bitrate in place ([set_bitrate]).
    pub fn changes_bitrate_in_place(&self) -> bool {
        IN_PLACE_BITRATE && self.name.contains("nvenc")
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
        if self.soft.is_some() {
            return self.encode_soft(bgra, stride, keyframe);
        }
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
            if self.hw_frames.is_null() {
                // An encoder that takes frames from memory (Windows').
                let frame = av_frame_clone(self.sw_frame);
                let convert_ms = t0.elapsed().as_secs_f64() * 1e3;
                return self.encode_hw(frame, pts, keyframe, convert_ms);
            }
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

    /// Frames on the GPU aren't made on Windows (see win/gpu.rs).
    #[cfg(windows)]
    pub fn encode_placed(
        &mut self,
        _placed: &[crate::gpu::Placed],
        _canvas: (u32, u32),
        _pts: i64,
        _keyframe: bool,
    ) -> Result<EncodeStats> {
        bail!("no GPU frames on Windows")
    }

    /// FFmpeg's name for the encoder in use.
    pub fn name(&self) -> &'static str {
        self.name
    }

    /// Encodes frames already on the GPU (see [crate::gpu]): each placed
    /// surface is scaled into its place in one of the encoder's own, with
    /// the rest black, and that is encoded. The CPU touches no pixels.
    #[cfg(target_os = "linux")]
    pub fn encode_placed(
        &mut self,
        placed: &[crate::gpu::Placed],
        canvas: (u32, u32),
        pts: i64,
        keyframe: bool,
    ) -> Result<EncodeStats> {
        // Encoding in software, or by NVIDIA's own encoder (a computer whose
        // screen is on another card): the pictures copied out of the GPU
        // first.
        if self.hw_frames.is_null() {
            return self.encode_placed_from_memory(placed, canvas, pts, keyframe);
        }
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

    /// GPU frames for an encoder that takes memory: each copied out to its place
    /// in a BGRA canvas (the rest black), then encoded as one from memory.
    #[cfg(target_os = "linux")]
    fn encode_placed_from_memory(&mut self, placed: &[crate::gpu::Placed], canvas: (u32, u32), pts: i64, keyframe: bool) -> Result<EncodeStats> {
        let t0 = Instant::now();
        let stride = canvas.0 * 4;
        let mut bgra = vec![0u8; (stride * canvas.1) as usize];
        for p in placed {
            p.frame.copy_bgra_into(&mut bgra, stride, p.at, p.size)?;
        }
        let copy_ms = t0.elapsed().as_secs_f64() * 1e3;
        let mut stats = self.encode_bgra_strided(&bgra, stride as i32, pts, keyframe)?;
        stats.convert_ms += copy_ms;
        Ok(stats)
    }

    /// Converts and encodes one BGRA frame with OpenH264.
    fn encode_soft(&mut self, bgra: &[u8], stride: i32, keyframe: bool) -> Result<EncodeStats> {
        let t0 = Instant::now();
        let (ow, oh) = self.out;
        let (y, u, v, strides) = unsafe {
            check(av_frame_make_writable(self.sw_frame), "reuse a frame")?;
            let src = self.src_frame;
            (*src).data[0] = bgra.as_ptr() as *mut u8;
            (*src).linesize[0] = stride;
            check(sws_scale_frame(self.sws, self.sw_frame, src), "convert the frame")?;
            (*src).data[0] = ptr::null_mut();
            let f = self.sw_frame;
            let (ys, us, vs) = ((*f).linesize[0] as usize, (*f).linesize[1] as usize, (*f).linesize[2] as usize);
            let (h, ch) = (oh as usize, oh as usize / 2);
            (
                std::slice::from_raw_parts((*f).data[0], ys * h),
                std::slice::from_raw_parts((*f).data[1], us * ch),
                std::slice::from_raw_parts((*f).data[2], vs * ch),
                (ys, us, vs),
            )
        };
        let convert_ms = t0.elapsed().as_secs_f64() * 1e3;
        let Some((soft, started)) = self.soft.as_mut() else { bail!("no software encoder") };
        if keyframe {
            soft.force_intra_frame();
        }
        let yuv = openh264::formats::YUVSlices::new((y, u, v), (ow as usize, oh as usize), strides);
        // When it was taken, for the rate control: the screen sends a frame
        // only when it changes, so frames aren't a fixed time apart.
        let at = openh264::Timestamp::from_millis(started.elapsed().as_millis() as u64);
        let encoded = soft.encode_at(&yuv, at).map_err(|e| anyhow::anyhow!("encode: {e}"))?.to_vec();
        let bytes = encoded.len();
        Ok(EncodeStats { convert_ms, bytes, packets: if encoded.is_empty() { Vec::new() } else { vec![encoded] } })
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
            if !self.hw_frames.is_null() {
                av_buffer_unref(&mut self.hw_frames);
            }
            if !self.hw_device.is_null() {
                av_buffer_unref(&mut self.hw_device);
            }
        }
    }
}

/// Whether NVIDIA's own driver runs a card here.
#[cfg(target_os = "linux")]
pub fn nvidia() -> bool {
    std::path::Path::new("/proc/driver/nvidia/version").exists()
}

/// Whether each of its devices opens: the service may use only the devices its
/// unit names (hostd.rs), and the last one is loaded apart from the others.
#[cfg(target_os = "linux")]
pub fn nvidia_devices() -> String {
    let opens = |device: &str| match std::fs::OpenOptions::new().read(true).write(true).open(format!("/dev/{device}")) {
        Ok(_) => format!("{device} opens"),
        Err(e) => format!("{device}: {e}"),
    };
    ["nvidiactl", "nvidia0", "nvidia-modeset", "nvidia-uvm"].map(opens).join(", ")
}

/// What makes NVIDIA's encoder fast.
const NVENC: &[(&str, &str)] =
    &[("preset", "p1"), ("tune", "ull"), ("zerolatency", "1"), ("rc", "cbr"), ("delay", "0"), ("forced-idr", "1")];

/// Windows' encoders, best first, with the options that make each one
/// fast: NVIDIA's and AMD's own, then Media Foundation with the card's
/// encoder, then Microsoft's in software (slower, but on every PC).
#[cfg(windows)]
const WINDOWS_ENCODERS: [(&str, &[(&str, &str)]); 4] = [
    ("h264_nvenc", NVENC),
    ("h264_amf", &[("usage", "ultralowlatency"), ("quality", "speed"), ("rc", "cbr")]),
    ("h264_mf", &[("hw_encoding", "1"), ("rate_control", "cbr"), ("scenario", "display_remoting")]),
    ("h264_mf", &[("hw_encoding", "0"), ("rate_control", "cbr"), ("scenario", "display_remoting")]),
];

/// Windows' H.265 encoders, hardware only (Microsoft's software one is
/// too slow to be worth offering): NVIDIA's, AMD's, then the card's through
/// Media Foundation. Parameter sets go with every keyframe, so a viewer
/// that joins or loses a packet starts again from the next one.
#[cfg(windows)]
const WINDOWS_HEVC_ENCODERS: [(&str, &[(&str, &str)]); 3] = [
    ("hevc_nvenc", NVENC),
    ("hevc_amf", &[("usage", "ultralowlatency"), ("quality", "speed"), ("rc", "cbr"), ("header_insertion_mode", "idr")]),
    ("hevc_mf", &[("hw_encoding", "1"), ("rate_control", "cbr"), ("scenario", "display_remoting")]),
];

/// Opens [name] for NV12 frames from memory, or, given [hw_frames], for
/// Direct3D 11 textures from it.
#[allow(clippy::too_many_arguments)]
unsafe fn open_named(
    name: &str,
    options: &[(&str, &str)],
    (ow, oh): (u32, u32),
    fps: i32,
    bitrate: i64,
    profile: &str,
    buffered: i64,
    h265: bool,
    hw_frames: *mut AVBufferRef,
) -> Result<*mut AVCodecContext> {
    unsafe {
        let cname = CString::new(name)?;
        let codec = avcodec_find_encoder_by_name(cname.as_ptr());
        if codec.is_null() {
            bail!("not in this build");
        }
        let mut ctx = avcodec_alloc_context3(codec);
        (*ctx).width = ow as i32;
        (*ctx).height = oh as i32;
        (*ctx).time_base = AVRational { num: 1, den: fps };
        (*ctx).framerate = AVRational { num: fps, den: 1 };
        (*ctx).pix_fmt = AVPixelFormat::AV_PIX_FMT_NV12;
        if !hw_frames.is_null() {
            (*ctx).pix_fmt = AVPixelFormat::AV_PIX_FMT_D3D11;
            (*ctx).hw_frames_ctx = av_buffer_ref(hw_frames);
        }
        (*ctx).bit_rate = bitrate;
        (*ctx).rc_max_rate = bitrate;
        (*ctx).rc_buffer_size = (bitrate / fps as i64 * buffered.max(1)) as i32;
        (*ctx).max_b_frames = 0;
        (*ctx).gop_size = fps * 60;
        (*ctx).flags |= AV_CODEC_FLAG_LOW_DELAY as i32;
        // FFmpeg's own numbers for the profiles, which every encoder reads.
        (*ctx).profile = match profile {
            // H.265: Main (8-bit 4:2:0), what every decoder takes.
            _ if h265 => 1,
            "constrained_baseline" => 66 | (1 << 9),
            "main" => 77,
            _ => 100,
        };
        let mut opts = ptr::null_mut();
        for (k, v) in options {
            let (k, v) = (CString::new(*k)?, CString::new(*v)?);
            av_dict_set(&mut opts, k.as_ptr(), v.as_ptr(), 0);
        }
        let opened = avcodec_open2(ctx, codec, &mut opts);
        av_dict_free(&mut opts);
        if let Err(e) = check(opened, "open") {
            avcodec_free_context(&mut ctx);
            return Err(e);
        }
        Ok(ctx)
    }
}

/// The BGRA to NV12 converter (scaling to [ow] × [oh] on the way), the
/// frame it writes and the one wrapping the caller's pixels.
#[cfg(windows)]
unsafe fn converter(width: u32, height: u32, ow: u32, oh: u32) -> Result<(*mut SwsContext, *mut AVFrame, *mut AVFrame)> {
    unsafe {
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
            (
                "sws_flags",
                if (ow, oh) == (width, height) { SwsFlags::SWS_POINT as i64 } else { SwsFlags::SWS_AREA as i64 },
            ),
            ("threads", threads as i64),
        ] {
            let k = CString::new(k)?;
            check(av_opt_set_int(sws as *mut _, k.as_ptr(), v, 0), "configure the converter")?;
        }
        check(sws_init_context(sws, ptr::null_mut(), ptr::null_mut()), "start the converter")?;
        let sw_frame = av_frame_alloc();
        (*sw_frame).format = AVPixelFormat::AV_PIX_FMT_NV12 as i32;
        (*sw_frame).width = ow as i32;
        (*sw_frame).height = oh as i32;
        check(av_frame_get_buffer(sw_frame, 32), "allocate a frame")?;
        let src_frame = av_frame_alloc();
        (*src_frame).format = AVPixelFormat::AV_PIX_FMT_BGRA as i32;
        (*src_frame).width = width as i32;
        (*src_frame).height = height as i32;
        Ok((sws, sw_frame, src_frame))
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

    /// The NAL unit types in an Annex B stream.
    fn nal_types(data: &[u8]) -> Vec<u8> {
        let mut out = Vec::new();
        let mut i = 0;
        while i + 3 < data.len() {
            if data[i..i + 3] == [0, 0, 1] {
                out.push(data[i + 3] & 0x1f);
                i += 3;
            } else {
                i += 1;
            }
        }
        out
    }

    // Linux without VA-API, and Windows without an encoder of its own
    // (Safe Mode): the same OpenH264.
    #[test]
    fn without_va_api_h264_is_made_in_software() {
        // Room for the test pattern's moving box.
        let (w, h) = (640, 480);
        let mut enc = Encoder::build_soft(w, h, 30, 2_000_000, MAX_OUTPUT).expect("OpenH264 starts");
        assert_eq!(enc.name(), "openh264");
        assert_eq!(enc.output_size(), (w, h));
        let mut bgra = vec![0u8; (w * h * 4) as usize];
        let mut types = Vec::new();
        for i in 0..5 {
            test_pattern(&mut bgra, w, h, i);
            let stats = enc.encode_bgra(&bgra, i as i64).expect("encodes");
            for p in &stats.packets {
                types.push(nal_types(p));
            }
        }
        // The first picture is a keyframe with its SPS and PPS first, as a
        // browser needs; the rest aren't.
        assert!(types[0].contains(&7) && types[0].contains(&8) && types[0].contains(&5), "{types:?}");
        assert!(types[1..].iter().all(|t| !t.contains(&5)), "{types:?}");
        // One asked for (a viewer lost a packet) comes at once.
        test_pattern(&mut bgra, w, h, 9);
        let stats = enc.encode_bgra_strided(&bgra, (w * 4) as i32, 9, true).expect("encodes");
        assert!(nal_types(&stats.packets[0]).contains(&5));
        // Scaled down where the picture is too big to send whole.
        let enc = Encoder::build_soft(3840, 2160, 30, 2_000_000, MAX_OUTPUT).expect("OpenH264 starts");
        assert_eq!(enc.output_size(), (2560, 1440));
    }

    /// NVIDIA's encoder makes a stream where its driver is, and says why not
    /// anywhere else.
    #[cfg(target_os = "linux")]
    #[test]
    fn nvidias_encoder_works_or_says_why_not() {
        let (w, h) = (640, 480);
        for codec in [VideoCodec::H264, VideoCodec::H265] {
            let profile = if codec == VideoCodec::H265 { "main" } else { "high" };
            let made = Encoder::build_nvenc(w, h, 30, 2_000_000, profile, MAX_OUTPUT, 2, codec);
            if !nvidia() {
                let why = made.err().expect("no NVIDIA driver here").to_string();
                assert!(why.starts_with("open"), "in this build, and no driver to open: {why}");
                continue;
            }
            let mut enc = made.expect("NVENC opens");
            let mut bgra = vec![0u8; (w * h * 4) as usize];
            test_pattern(&mut bgra, w, h, 0);
            assert!(enc.encode_bgra(&bgra, 0).expect("encodes").bytes > 0);
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn gpu_frames_are_encoded_in_software_where_the_driver_cant() {
        // A card whose driver has no H.264 encoder (Fedora's Mesa) still
        // captures to GPU surfaces: they're copied out for OpenH264.
        let Some(gpu) = crate::gpu::gpu() else { return };
        let (w, h) = (320u32, 240u32);
        let mut enc = Encoder::build_soft(w, h, 30, 2_000_000, MAX_OUTPUT).expect("OpenH264 starts");
        let pool = crate::gpu::Pool::new(gpu, 160, 120).expect("a surface pool");
        // Red (BT.601), filling the right half; the left stays black.
        let red = std::sync::Arc::new(crate::gpu::GpuFrame::filled(&pool, (81, 90, 240)).expect("a red surface"));
        let placed = [crate::gpu::Placed { frame: red, size: (160, 240), at: (160, 0) }];
        let stats = enc.encode_placed(&placed, (w, h), 0, false).expect("encodes");
        let nal = stats.packets.concat();
        let types = nal_types(&nal);
        assert!(types.contains(&7) && types.contains(&5), "{types:?}");
        let mut dec = openh264::decoder::Decoder::new().expect("a decoder");
        let yuv = dec.decode(&nal).expect("decodes").expect("a picture");
        let mut rgb = vec![0u8; (w * h * 3) as usize];
        yuv.write_rgb8(&mut rgb);
        let px = |x: u32, y: u32| { let i = ((y * w + x) * 3) as usize; (rgb[i], rgb[i + 1], rgb[i + 2]) };
        let (r, g, b) = px(240, 120);
        assert!(r > 180 && g < 70 && b < 70, "right half {:?}", (r, g, b));
        let (r, g, b) = px(80, 120);
        assert!(r < 40 && g < 40 && b < 40, "left half {:?}", (r, g, b));
    }
}

/// Whether this computer's graphics card encodes H.265 (tried once, with a
/// small picture, the first time it's asked): the agent offers H.265 only
/// then.
pub fn hevc_available() -> bool {
    use std::sync::OnceLock;
    static HEVC: OnceLock<bool> = OnceLock::new();
    *HEVC.get_or_init(|| {
        let ok = Encoder::fitting_codec(640, 360, 30, 1_000_000, (640, 360), 1, VideoCodec::H265).is_ok();
        logln!("H.265 encoding: {}", if ok { "available" } else { "not available" });
        ok
    })
}
