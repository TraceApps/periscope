//! The phone's hardware H.264 decoder drawing straight into the screen's
//! surface, for Periscope's own agent.
//!
//! [crate::h264]'s decoder copies each picture out, converts it to RGBA and
//! hands it on, which at 1080p60 is most of a phone's time. Here the picture
//! stays in the decoder's memory and the display takes it from there: no
//! copy and no conversion.

use std::ffi::c_void;
use std::ptr::NonNull;
use std::time::{Duration, Instant};

use ndk::media::media_codec::{
    DequeuedInputBufferResult, DequeuedOutputBufferInfoResult, MediaCodec, MediaCodecDirection,
};
use ndk::media::media_format::MediaFormat;
use ndk::native_window::NativeWindow;

/// How long a picture may take, and the first one (which also waits for the
/// decoder to set itself up); as in [crate::h264_android].
const PICTURE_WAIT: Duration = Duration::from_millis(60);
const FIRST_PICTURE_WAIT: Duration = Duration::from_millis(600);

pub struct SurfaceDecoder {
    codec: MediaCodec,
    // Kept for as long as the decoder draws into it.
    _window: NativeWindow,
    /// The pictures' visible size, once the decoder says.
    size: Option<(u32, u32)>,
    fresh: bool,
    /// The decoder failed outright (Android can take a decoder back, say
    /// from an app in the background): it's to be replaced.
    broken: bool,
}

// SAFETY: a MediaCodec may be used from any thread, one at a time; only the
// decoding thread that owns this touches it.
unsafe impl Send for SurfaceDecoder {}

impl SurfaceDecoder {
    /// A decoder drawing into [window], an `ANativeWindow`.
    pub fn new(window: NonNull<c_void>) -> Result<Self, String> {
        // SAFETY: the caller's window is live; this takes a reference of its own.
        let window = unsafe { NativeWindow::clone_from_ptr(window.cast()) };
        let codec = MediaCodec::from_decoder_type("video/avc")
            .ok_or_else(|| "no H.264 decoder".to_owned())?;
        let mut format = MediaFormat::new();
        format.set_str("mime", "video/avc");
        format.set_i32("width", 1920);
        format.set_i32("height", 1080);
        format.set_i32("low-latency", 1);
        format.set_i32("vendor.qti-ext-dec-low-latency.enable", 1);
        format.set_i32("priority", 0);
        codec
            .configure(&format, Some(&window), MediaCodecDirection::Decoder)
            .map_err(|e| format!("the decoder wouldn't draw to the screen: {e:?}"))?;
        codec
            .start()
            .map_err(|e| format!("the decoder wouldn't start: {e:?}"))?;
        Ok(Self {
            codec,
            _window: window,
            size: None,
            fresh: true,
            broken: false,
        })
    }

    /// Whether the decoder has failed for good; see [Self::broken].
    pub fn is_broken(&self) -> bool {
        self.broken
    }

    /// Decodes one access unit and shows its picture, returning the
    /// picture's size; None when no picture came of it in time.
    pub fn decode(&mut self, annex_b: &[u8], pts: i64) -> Option<(u32, u32)> {
        if self.broken {
            return None;
        }
        let wait = if self.fresh {
            FIRST_PICTURE_WAIT
        } else {
            PICTURE_WAIT
        };
        let deadline = Instant::now() + wait;

        // In.
        loop {
            match self.codec.dequeue_input_buffer(Duration::from_millis(5)) {
                Ok(DequeuedInputBufferResult::Buffer(mut buf)) => {
                    let space = buf.buffer_mut();
                    if space.len() < annex_b.len() {
                        tracing::warn!("H.264: access unit larger than the decoder's buffer");
                        return None;
                    }
                    space[..annex_b.len()].write_copy_of_slice(annex_b);
                    if let Err(e) =
                        self.codec
                            .queue_input_buffer(buf, 0, annex_b.len(), pts.max(0) as u64, 0)
                    {
                        tracing::warn!("H.264: decoder input failed: {e:?}");
                        self.broken = true;
                        return None;
                    }
                    break;
                }
                Ok(DequeuedInputBufferResult::TryAgainLater) => {
                    // Output waiting to be shown frees input buffers.
                    self.show_one(Duration::ZERO, pts);
                    if self.broken || Instant::now() > deadline {
                        return None;
                    }
                }
                Err(e) => {
                    tracing::warn!("H.264: decoder input failed: {e:?}");
                    self.broken = true;
                    return None;
                }
            }
        }

        // Out: pictures are shown as they come, up to this unit's own.
        while Instant::now() < deadline {
            let left = deadline.saturating_duration_since(Instant::now());
            match self.show_one(left.min(Duration::from_millis(10)), pts) {
                Shown::Own => {
                    self.fresh = false;
                    return self.size;
                }
                Shown::Failed => return None,
                Shown::Other => {}
            }
        }
        None
    }

    fn show_one(&mut self, wait: Duration, pts: i64) -> Shown {
        match self.codec.dequeue_output_buffer(wait) {
            Ok(DequeuedOutputBufferInfoResult::Buffer(out)) => {
                let info = out.info();
                let own = info.presentation_time_us() == pts;
                let picture = info.size() > 0;
                if self.size.is_none() {
                    self.size = visible_size(&self.codec.output_format());
                }
                // Every picture goes to the screen, older ones too: the
                // display keeps the newest.
                let _ = self.codec.release_output_buffer(out, picture);
                if own && picture { Shown::Own } else { Shown::Other }
            }
            Ok(DequeuedOutputBufferInfoResult::OutputFormatChanged) => {
                self.size = visible_size(&self.codec.output_format());
                Shown::Other
            }
            Ok(_) => Shown::Other,
            Err(e) => {
                tracing::warn!("H.264: decoder output failed: {e:?}");
                self.broken = true;
                Shown::Failed
            }
        }
    }
}

enum Shown {
    Own,
    Other,
    Failed,
}

/// The visible part of the decoder's pictures (they're a little taller, in
/// whole macroblocks).
fn visible_size(f: &MediaFormat) -> Option<(u32, u32)> {
    let (w, h) = match (
        f.i32("crop-left"),
        f.i32("crop-right"),
        f.i32("crop-top"),
        f.i32("crop-bottom"),
    ) {
        (Some(l), Some(r), Some(t), Some(b)) if r >= l && b >= t => (r - l + 1, b - t + 1),
        _ => (f.i32("width")?, f.i32("height")?),
    };
    (w > 0 && h > 0).then_some((w as u32, h as u32))
}

impl Drop for SurfaceDecoder {
    fn drop(&mut self) {
        let _ = self.codec.stop();
    }
}
