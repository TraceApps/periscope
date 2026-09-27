//! The phone's own H.264 decoder, through Android's MediaCodec.
//!
//! Synchronous and in ByteBuffer mode: each access unit goes in, and its
//! picture is waited for, briefly, so the remote desktop is never a frame
//! behind. Low-latency decoding is asked for where the platform has it.
//! Whether the result can be trusted is for [crate::h264] to judge.

use std::time::{Duration, Instant};

use ndk::media::media_codec::{
    DequeuedInputBufferResult, DequeuedOutputBufferInfoResult, MediaCodec, MediaCodecDirection,
};
use ndk::media::media_format::MediaFormat;

use crate::h264::{HwDecoder, HwFormat, HwPicture};

/// MediaCodecInfo.CodecCapabilities color formats.
const COLOR_FORMAT_YUV420_PLANAR: i32 = 19;
const COLOR_FORMAT_YUV420_SEMI_PLANAR: i32 = 21;
const COLOR_FORMAT_YUV420_FLEXIBLE: i32 = 0x7F42_0888;

/// How long a picture may take before the decoder counts as holding it
/// back. A hardware decoder takes a few milliseconds, except for the first
/// picture, which also waits for the decoder to set itself up.
const PICTURE_WAIT: Duration = Duration::from_millis(60);
const FIRST_PICTURE_WAIT: Duration = Duration::from_millis(600);

pub(crate) struct MediaCodecDecoder {
    codec: MediaCodec,
    name: String,
    width: u32,
    height: u32,
    stride: u32,
    slice_height: u32,
    format: Option<HwFormat>,
    /// For Diagnostics: pictures decoded, and the time spent handing units
    /// in, waiting for pictures, and copying them out.
    pictures: u32,
    handing_in: Duration,
    waiting: Duration,
    copying: Duration,
    /// Nothing decoded since the start or a reset, so the next picture may
    /// wait for the decoder to set itself up.
    fresh: bool,
    /// When the latest picture came out, and how long copying it took.
    copy_started: Option<Instant>,
    copy_took: Option<Duration>,
}

// SAFETY: a MediaCodec may be used from any thread, one at a time; the
// session thread that owns the decoder is the only one that touches it.
unsafe impl Send for MediaCodecDecoder {}

impl MediaCodecDecoder {
    pub(crate) fn new() -> Result<Self, String> {
        let codec = MediaCodec::from_decoder_type("video/avc")
            .ok_or_else(|| "no H.264 decoder".to_owned())?;
        // The platform's preferred H.264 decoder, which on a phone is its
        // hardware. (Its name needs Android 9; Periscope runs on 8.)
        let name = "MediaCodec (video/avc)".to_owned();
        let mut format = MediaFormat::new();
        format.set_str("mime", "video/avc");
        // Where to start; the stream's own size takes over.
        format.set_i32("width", 1920);
        format.set_i32("height", 1080);
        format.set_i32("color-format", COLOR_FORMAT_YUV420_FLEXIBLE);
        // Every frame straight out, with none held for reordering (Android
        // 11+, and Qualcomm's own key on older releases), at real-time
        // priority.
        format.set_i32("low-latency", 1);
        format.set_i32("vendor.qti-ext-dec-low-latency.enable", 1);
        format.set_i32("priority", 0);
        codec
            .configure(&format, None, MediaCodecDirection::Decoder)
            .map_err(|e| format!("{name} would not configure: {e:?}"))?;
        codec
            .start()
            .map_err(|e| format!("{name} would not start: {e:?}"))?;
        Ok(Self {
            codec,
            name,
            width: 0,
            height: 0,
            stride: 0,
            slice_height: 0,
            format: None,
            pictures: 0,
            handing_in: Duration::ZERO,
            waiting: Duration::ZERO,
            copying: Duration::ZERO,
            fresh: true,
            copy_started: None,
            copy_took: None,
        })
    }
}

/// An output format, as far as reading pictures goes.
struct OutputFormat {
    width: u32,
    height: u32,
    stride: u32,
    slice_height: u32,
    format: Option<HwFormat>,
}

/// Reads size, strides and layout from a decoder's output format.
fn parse_format(f: &MediaFormat, name: &str) -> OutputFormat {
    let width = f.i32("width").unwrap_or(0);
    let height = f.i32("height").unwrap_or(0);
    // The visible part, where the decoder says.
    let (w, h) = match (
        f.i32("crop-left"),
        f.i32("crop-right"),
        f.i32("crop-top"),
        f.i32("crop-bottom"),
    ) {
        (Some(l), Some(r), Some(t), Some(b)) if r >= l && b >= t => (r - l + 1, b - t + 1),
        _ => (width, height),
    };
    let format = match f.i32("color-format") {
        Some(COLOR_FORMAT_YUV420_PLANAR) => Some(HwFormat::Planar),
        Some(COLOR_FORMAT_YUV420_SEMI_PLANAR) => Some(HwFormat::SemiPlanar),
        Some(COLOR_FORMAT_YUV420_FLEXIBLE) => Some(HwFormat::Flexible),
        _ => None,
    };
    let out = OutputFormat {
        width: w.max(0) as u32,
        height: h.max(0) as u32,
        stride: f.i32("stride").unwrap_or(width).max(width).max(0) as u32,
        slice_height: f.i32("slice-height").unwrap_or(height).max(height).max(0) as u32,
        format,
    };
    tracing::info!(
        "H.264: {name} output {}x{} stride {} slice {} color format {:?} ({:?})",
        out.width,
        out.height,
        out.stride,
        out.slice_height,
        f.i32("color-format"),
        out.format
    );
    out
}

impl HwDecoder for MediaCodecDecoder {
    fn name(&self) -> &str {
        &self.name
    }

    fn reset(&mut self) {
        // Drops queued input and pictures of the old stream; the new one's
        // parameters arrive with its first key frame.
        if let Err(e) = self.codec.flush() {
            tracing::warn!("H.264: {} would not flush: {e:?}", self.name);
        }
        self.fresh = true;
    }

    fn decode(&mut self, annex_b: &[u8], pts: i64) -> Option<HwPicture> {
        let wait = if self.fresh {
            FIRST_PICTURE_WAIT
        } else {
            PICTURE_WAIT
        };
        let started = Instant::now();
        let deadline = started + wait;

        // In.
        loop {
            match self.codec.dequeue_input_buffer(Duration::from_millis(5)) {
                Ok(DequeuedInputBufferResult::Buffer(mut buf)) => {
                    let space = buf.buffer_mut();
                    if space.len() < annex_b.len() {
                        tracing::warn!("H.264: access unit larger than {}'s buffer", self.name);
                        return None;
                    }
                    space[..annex_b.len()].write_copy_of_slice(annex_b);
                    self.codec
                        .queue_input_buffer(buf, 0, annex_b.len(), pts.max(0) as u64, 0)
                        .ok()?;
                    break;
                }
                Ok(DequeuedInputBufferResult::TryAgainLater) => {
                    // Output waiting to be taken frees input buffers.
                    self.drain_one(Duration::ZERO, pts);
                    if Instant::now() > deadline {
                        return None;
                    }
                }
                Err(e) => {
                    tracing::warn!("H.264: {} input failed: {e:?}", self.name);
                    return None;
                }
            }
        }

        let queued = Instant::now();

        // Out: this unit's picture, skipping any older ones still queued.
        while Instant::now() < deadline {
            let left = deadline.saturating_duration_since(Instant::now());
            if let Some(picture) = self.drain_one(left.min(Duration::from_millis(10)), pts) {
                self.handing_in += queued - started;
                self.waiting += self.copy_started.take().unwrap_or(queued) - queued;
                self.copying += self.copy_took.take().unwrap_or_default();
                self.fresh = false;
                self.pictures += 1;
                if self.pictures >= 240 {
                    let per = |d: Duration| d.as_secs_f64() * 1000.0 / f64::from(self.pictures);
                    tracing::info!(
                        "H.264: {} in {:.1} ms, picture after {:.1} ms more, copied out in {:.1} ms, on average",
                        self.name,
                        per(self.handing_in),
                        per(self.waiting),
                        per(self.copying)
                    );
                    self.pictures = 0;
                    (self.handing_in, self.waiting, self.copying) =
                        (Duration::ZERO, Duration::ZERO, Duration::ZERO);
                }
                return Some(picture);
            }
        }
        None
    }
}

impl MediaCodecDecoder {
    /// Takes one output buffer, returning its picture if it is [pts]'s.
    fn drain_one(&mut self, wait: Duration, pts: i64) -> Option<HwPicture> {
        match self.codec.dequeue_output_buffer(wait) {
            Ok(DequeuedOutputBufferInfoResult::Buffer(out)) => {
                let info = out.info();
                let own = info.presentation_time_us() == pts;
                let offset = info.offset().max(0) as usize;
                let size = info.size().max(0) as usize;
                // Some decoders never announce a format change.
                if self.format.is_none() {
                    let f = parse_format(&self.codec.output_format(), &self.name);
                    (self.width, self.height) = (f.width, f.height);
                    (self.stride, self.slice_height) = (f.stride, f.slice_height);
                    self.format = f.format;
                }
                let picture = match self.format {
                    Some(format) if own && size > 0 => {
                        let copy = Instant::now();
                        self.copy_started = Some(copy);
                        let buffer = out.buffer();
                        let end = (offset + size).min(buffer.len());
                        let data = buffer[offset.min(end)..end].to_vec();
                        self.copy_took = Some(copy.elapsed());
                        Some(HwPicture {
                            data,
                            width: self.width,
                            height: self.height,
                            stride: self.stride,
                            slice_height: self.slice_height,
                            format,
                        })
                    }
                    _ => None,
                };
                let _ = self.codec.release_output_buffer(out, false);
                picture
            }
            Ok(DequeuedOutputBufferInfoResult::OutputFormatChanged) => {
                let f = parse_format(&self.codec.output_format(), &self.name);
                (self.width, self.height) = (f.width, f.height);
                (self.stride, self.slice_height) = (f.stride, f.slice_height);
                self.format = f.format;
                None
            }
            Ok(_) => None,
            Err(e) => {
                tracing::warn!("H.264: {} output failed: {e:?}", self.name);
                None
            }
        }
    }
}

impl Drop for MediaCodecDecoder {
    fn drop(&mut self) {
        let _ = self.codec.stop();
    }
}
