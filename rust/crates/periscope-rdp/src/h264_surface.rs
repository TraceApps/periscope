//! The phone's hardware H.264 (or H.265) decoder drawing straight into the
//! screen's surface, for Periscope's own agent.
//!
//! [crate::h264]'s decoder copies each picture out, converts it to RGBA and
//! hands it on, which at 1080p60 is most of a phone's time. Here the picture
//! stays in the decoder's memory and the display takes it from there: no
//! copy and no conversion.
//!
//! Pictures go in on the caller's thread and come out on one of the
//! decoder's own, so the next is already going in while the last is being
//! decoded: the decoder is never idle waiting for the caller, which is what
//! lets a phone keep up with 120 frames a second.

use std::collections::VecDeque;
use std::ffi::c_void;
use std::ptr::NonNull;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use ndk::media::media_codec::{
    DequeuedInputBufferResult, DequeuedOutputBufferInfoResult, MediaCodec, MediaCodecDirection,
};
use ndk::media::media_format::MediaFormat;
use ndk::native_window::NativeWindow;

/// How long a picture may wait for room in the decoder, and the first one
/// (which also waits for the decoder to set itself up).
const INPUT_WAIT: Duration = Duration::from_millis(100);
const FIRST_INPUT_WAIT: Duration = Duration::from_millis(600);

/// A picture handed in and not yet out for this long never will be.
const LOST_AFTER: Duration = Duration::from_secs(2);

/// A picture on the screen: its size, and how long it took from going in.
#[derive(Debug, Clone, Copy)]
pub struct Shown {
    pub width: u32,
    pub height: u32,
    pub latency: Duration,
}

/// Whether this phone has an H.265 decoder to draw to the screen with.
pub fn hevc_available() -> bool {
    MediaCodec::from_decoder_type("video/hevc").is_some()
}

/// What the caller's thread and the output thread share.
struct Inner {
    codec: MediaCodec,
    // Kept for as long as the decoder draws into it.
    _window: NativeWindow,
    stop: AtomicBool,
    /// Failed outright (Android can take a decoder back, say from an app in
    /// the background): to be replaced.
    broken: AtomicBool,
    /// Pictures handed in and not yet out: when each went in, by its time.
    pending: Mutex<VecDeque<(u64, Instant)>>,
}

// SAFETY: a MediaCodec takes input on one thread and gives output on
// another, which is how it's meant to be driven; nothing else is shared.
unsafe impl Send for Inner {}
unsafe impl Sync for Inner {}

pub struct SurfaceDecoder {
    inner: Arc<Inner>,
    output: Option<JoinHandle<()>>,
    fresh: bool,
}

impl SurfaceDecoder {
    /// A decoder (H.265 when [h265], else H.264) drawing into [window], an
    /// `ANativeWindow`, telling [on_shown] of each picture it puts there (on
    /// a thread of its own).
    pub fn new(
        window: NonNull<c_void>,
        h265: bool,
        on_shown: impl FnMut(Shown) + Send + 'static,
    ) -> Result<Self, String> {
        let (mime, name) = if h265 { ("video/hevc", "H.265") } else { ("video/avc", "H.264") };
        // SAFETY: the caller's window is live; this takes a reference of its own.
        let window = unsafe { NativeWindow::clone_from_ptr(window.cast()) };
        let configure = |fast: bool| -> Result<MediaCodec, String> {
            let codec = MediaCodec::from_decoder_type(mime)
                .ok_or_else(|| format!("no {name} decoder"))?;
            let mut format = MediaFormat::new();
            format.set_str("mime", mime);
            format.set_i32("width", 1920);
            format.set_i32("height", 1080);
            format.set_i32("low-latency", 1);
            format.set_i32("vendor.qti-ext-dec-low-latency.enable", 1);
            format.set_i32("priority", 0);
            // Clocked for high frame rates, which some decoders refuse.
            if fast {
                format.set_i32("operating-rate", 240);
            }
            codec
                .configure(&format, Some(&window), MediaCodecDirection::Decoder)
                .map_err(|e| format!("the decoder wouldn't draw to the screen: {e:?}"))?;
            Ok(codec)
        };
        let codec = configure(true).or_else(|_| configure(false))?;
        codec
            .start()
            .map_err(|e| format!("the decoder wouldn't start: {e:?}"))?;
        let inner = Arc::new(Inner {
            codec,
            _window: window,
            stop: AtomicBool::new(false),
            broken: AtomicBool::new(false),
            pending: Mutex::new(VecDeque::new()),
        });
        let out = inner.clone();
        let output = std::thread::Builder::new()
            .name("periscope-show".into())
            .spawn(move || show(&out, on_shown))
            .map_err(|e| format!("no thread for the decoder: {e}"))?;
        Ok(Self {
            inner,
            output: Some(output),
            fresh: true,
        })
    }

    /// Whether the decoder has failed for good.
    pub fn is_broken(&self) -> bool {
        self.inner.broken.load(Ordering::Relaxed)
    }

    /// Hands one access unit in, waiting for room if the decoder is full;
    /// false if it wouldn't take it.
    pub fn queue(&mut self, annex_b: &[u8], pts: u64) -> bool {
        if self.is_broken() {
            return false;
        }
        let wait = if self.fresh { FIRST_INPUT_WAIT } else { INPUT_WAIT };
        let deadline = Instant::now() + wait;
        let codec = &self.inner.codec;
        loop {
            match codec.dequeue_input_buffer(Duration::from_millis(5)) {
                Ok(DequeuedInputBufferResult::Buffer(mut buf)) => {
                    let space = buf.buffer_mut();
                    if space.len() < annex_b.len() {
                        tracing::warn!("video: access unit larger than the decoder's buffer");
                        return false;
                    }
                    space[..annex_b.len()].write_copy_of_slice(annex_b);
                    self.inner
                        .pending
                        .lock()
                        .unwrap()
                        .push_back((pts, Instant::now()));
                    if let Err(e) = codec.queue_input_buffer(buf, 0, annex_b.len(), pts, 0) {
                        tracing::warn!("video: decoder input failed: {e:?}");
                        self.inner.broken.store(true, Ordering::Relaxed);
                        return false;
                    }
                    self.fresh = false;
                    return true;
                }
                // Full: the output thread makes room as pictures come out.
                Ok(DequeuedInputBufferResult::TryAgainLater) => {
                    if self.is_broken() || Instant::now() > deadline {
                        return false;
                    }
                }
                Err(e) => {
                    tracing::warn!("video: decoder input failed: {e:?}");
                    self.inner.broken.store(true, Ordering::Relaxed);
                    return false;
                }
            }
        }
    }

    /// How long the oldest picture still in the decoder has been there
    /// (forgetting any past a couple of seconds). Long means the decoder
    /// has stopped making pictures: a lost packet left it waiting for a
    /// keyframe.
    pub fn longest_wait(&self) -> Duration {
        let mut pending = self.inner.pending.lock().unwrap();
        while pending.front().is_some_and(|(_, at)| at.elapsed() > LOST_AFTER) {
            pending.pop_front();
        }
        pending.front().map(|(_, at)| at.elapsed()).unwrap_or_default()
    }
}

/// The output thread: each picture to the screen as it comes out.
fn show(inner: &Inner, mut on_shown: impl FnMut(Shown)) {
    let mut size: Option<(u32, u32)> = None;
    while !inner.stop.load(Ordering::Relaxed) {
        match inner.codec.dequeue_output_buffer(Duration::from_millis(10)) {
            Ok(DequeuedOutputBufferInfoResult::Buffer(out)) => {
                let info = out.info();
                let pts = info.presentation_time_us().max(0) as u64;
                let picture = info.size() > 0;
                // When it went in; any older still waiting were dropped.
                let went_in = {
                    let mut pending = inner.pending.lock().unwrap();
                    let mut at = None;
                    while let Some(&(p, t)) = pending.front() {
                        if p > pts {
                            break;
                        }
                        pending.pop_front();
                        if p == pts {
                            at = Some(t);
                        }
                    }
                    at
                };
                if size.is_none() {
                    size = visible_size(&inner.codec.output_format());
                }
                let _ = inner.codec.release_output_buffer(out, picture);
                if picture && let Some((width, height)) = size {
                    on_shown(Shown {
                        width,
                        height,
                        latency: went_in.map(|t| t.elapsed()).unwrap_or_default(),
                    });
                }
            }
            Ok(DequeuedOutputBufferInfoResult::OutputFormatChanged) => {
                size = visible_size(&inner.codec.output_format());
            }
            Ok(_) => {}
            Err(e) => {
                if !inner.stop.load(Ordering::Relaxed) {
                    tracing::warn!("video: decoder output failed: {e:?}");
                    inner.broken.store(true, Ordering::Relaxed);
                }
                return;
            }
        }
    }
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
        self.inner.stop.store(true, Ordering::Relaxed);
        if let Some(output) = self.output.take() {
            let _ = output.join();
        }
        let _ = self.inner.codec.stop();
    }
}
