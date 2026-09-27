//! How a session is doing, for the performance overlay: frames drawn,
//! bandwidth, the network's round trip and the codec in use.

use std::net::TcpStream;
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::time::{Duration, Instant};

pub use periscope_core::LinkStats;

/// Counters the reading and decoding paths bump as they go.
#[derive(Debug, Default)]
pub(crate) struct LinkCounters {
    pub(crate) bytes: AtomicU64,
    codec: AtomicU8,
    /// H.264 is being decoded by the device's video hardware.
    hardware: AtomicBool,
    /// The largest graphics surface the server has made. A picture standing
    /// in for a frame that didn't decode must cover whatever it replaces,
    /// or IronRDP ends the session.
    surface_width: AtomicU32,
    surface_height: AtomicU32,
    /// The H.264 decoder has lost its place in the stream and needs the
    /// server to start again from a key frame.
    key_frame_wanted: AtomicBool,
}

/// The codecs a session can report, by the number [LinkCounters] keeps.
const CODECS: [&str; 9] = [
    "RemoteFX Progressive",
    "Uncompressed",
    "H.264 (AVC420)",
    "ClearCodec",
    "Planar",
    "RemoteFX",
    "Alpha",
    "H.264 (AVC444)",
    "Bitmap",
];

impl LinkCounters {
    /// Notes the codec of an EGFX update. Progressive tiles arrive already
    /// decoded and marked uncompressed, 64 pixels square at most; a real
    /// uncompressed update is whatever size the server sent.
    pub(crate) fn saw_egfx(&self, codec: ironrdp_egfx::pdu::Codec1Type, w: u16, h: u16) {
        use ironrdp_egfx::pdu::Codec1Type as C;
        let index = match codec {
            C::Uncompressed if w <= 64 && h <= 64 => 0,
            C::Uncompressed => 1,
            C::Avc420 => 2,
            C::ClearCodec => 3,
            C::Planar => 4,
            C::RemoteFx => 5,
            C::Alpha => 6,
            C::Avc444 | C::Avc444v2 => 7,
        };
        self.codec.store(index + 1, Ordering::Relaxed);
    }

    /// Notes a picture that came the old way, as bitmap updates.
    pub(crate) fn saw_bitmap(&self) {
        let _ = self
            .codec
            .compare_exchange(0, 9, Ordering::Relaxed, Ordering::Relaxed);
    }

    pub(crate) fn set_hardware(&self, on: bool) {
        self.hardware.store(on, Ordering::Relaxed);
    }

    pub(crate) fn saw_surface(&self, width: u32, height: u32) {
        self.surface_width.fetch_max(width, Ordering::Relaxed);
        self.surface_height.fetch_max(height, Ordering::Relaxed);
    }

    /// The largest surface so far, once there is one.
    pub(crate) fn surface(&self) -> Option<(u32, u32)> {
        let w = self.surface_width.load(Ordering::Relaxed);
        let h = self.surface_height.load(Ordering::Relaxed);
        (w > 0 && h > 0).then_some((w, h))
    }

    pub(crate) fn want_key_frame(&self) {
        self.key_frame_wanted.store(true, Ordering::Relaxed);
    }

    /// Whether a key frame was wanted since the last time this was asked.
    pub(crate) fn take_key_frame_request(&self) -> bool {
        self.key_frame_wanted.swap(false, Ordering::Relaxed)
    }

    pub(crate) fn codec(&self) -> Option<&'static str> {
        let n = self.codec.load(Ordering::Relaxed);
        // H.264, and the hardware is doing it.
        if n == 3 && self.hardware.load(Ordering::Relaxed) {
            return Some("H.264 (AVC420, hardware)");
        }
        match n {
            0 => None,
            n => CODECS.get(usize::from(n) - 1).copied(),
        }
    }
}

/// Turns the counters into a [LinkStats] once a second.
pub(crate) struct Meter {
    since: Instant,
    frames: u32,
    bytes_then: u64,
}

impl Meter {
    pub(crate) fn new() -> Self {
        Self {
            since: Instant::now(),
            frames: 0,
            bytes_then: 0,
        }
    }

    pub(crate) fn presented(&mut self) {
        self.frames += 1;
    }

    /// A reading, once a second has passed since the last.
    pub(crate) fn tick(
        &mut self,
        counters: &LinkCounters,
        rtt: impl FnOnce() -> Option<Duration>,
        size: (u16, u16),
    ) -> Option<LinkStats> {
        let elapsed = self.since.elapsed();
        if elapsed < Duration::from_secs(1) {
            return None;
        }
        let secs = elapsed.as_secs_f32();
        let bytes = counters.bytes.load(Ordering::Relaxed);
        let delta = bytes.saturating_sub(self.bytes_then);
        let stats = LinkStats {
            fps: self.frames as f32 / secs,
            kbps: ((delta as f32 * 8.0 / 1000.0) / secs).round() as u32,
            rtt_ms: rtt().map(|d| d.as_millis().min(u128::from(u32::MAX)) as u32),
            codec: counters.codec(),
            width: size.0,
            height: size.1,
        };
        self.since = Instant::now();
        self.frames = 0;
        self.bytes_then = bytes;
        Some(stats)
    }
}

/// The round trip of [stream]'s connection; see [periscope_core::tcp_rtt].
pub(crate) fn tcp_rtt(stream: &TcpStream) -> Option<Duration> {
    #[cfg(unix)]
    {
        use std::os::fd::AsRawFd;
        periscope_core::tcp_rtt(stream.as_raw_fd())
    }
    #[cfg(not(unix))]
    {
        let _ = stream;
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ironrdp_egfx::pdu::Codec1Type;

    #[test]
    fn progressive_tiles_are_told_from_raw_updates() {
        let c = LinkCounters::default();
        c.saw_egfx(Codec1Type::Uncompressed, 64, 64);
        assert_eq!(c.codec(), Some("RemoteFX Progressive"));
        c.saw_egfx(Codec1Type::Uncompressed, 800, 600);
        assert_eq!(c.codec(), Some("Uncompressed"));
        c.saw_egfx(Codec1Type::Avc420, 1920, 1080);
        assert_eq!(c.codec(), Some("H.264 (AVC420)"));
    }

    #[test]
    fn bitmaps_only_count_without_egfx() {
        let c = LinkCounters::default();
        c.saw_bitmap();
        assert_eq!(c.codec(), Some("Bitmap"));
        let c = LinkCounters::default();
        c.saw_egfx(Codec1Type::Planar, 10, 10);
        c.saw_bitmap();
        assert_eq!(c.codec(), Some("Planar"));
    }

    #[test]
    fn the_meter_waits_a_second_then_reports_rates() {
        let c = LinkCounters::default();
        let mut m = Meter::new();
        m.presented();
        assert!(m.tick(&c, || None, (800, 600)).is_none());
        m.since -= Duration::from_secs(2);
        c.bytes.store(250_000, Ordering::Relaxed);
        m.presented();
        let s = m
            .tick(&c, || Some(Duration::from_millis(12)), (800, 600))
            .unwrap();
        assert!((s.fps - 1.0).abs() < 0.05, "{}", s.fps);
        assert!(s.kbps.abs_diff(1000) < 20, "{}", s.kbps);
        assert_eq!(s.rtt_ms, Some(12));
    }
}
