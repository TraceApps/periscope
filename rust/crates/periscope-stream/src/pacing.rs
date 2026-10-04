//! Frame Pacing: how long a picture may wait before it's decoded and shown,
//! to even out a bumpy network, as the browser viewer's jitter buffer does.
//! Lowest Latency shows each the moment it arrives; Balanced keeps a couple
//! of frames' cushion; Smoothest a good deal more, for a poor connection
//! where stutter is worse than delay.
//!
//! Each picture carries the time it was captured (its RTP time). The
//! quickest any picture has come across lately sets how far behind capture
//! the screen runs; a picture is shown that far behind its capture time,
//! plus the cushion, so pictures that come late by less than the cushion
//! still show at the pace they were captured. None waits longer than the
//! cushion after it arrived, nor is shown before it arrived.

use std::time::{Duration, Instant};

/// How long the quickest crossing is remembered: a network that got slower
/// for good (or clocks drifting apart) is followed after this.
const WINDOW: Duration = Duration::from_secs(2);

pub(crate) struct Pacer {
    epoch: Instant,
    /// The least (arrival - capture) seen, in microseconds from [epoch]:
    /// the one in use, and the least in the window being watched.
    base: Option<i128>,
    window_least: Option<i128>,
    window_from: Instant,
}

impl Pacer {
    pub(crate) fn new(now: Instant) -> Self {
        Self { epoch: now, base: None, window_least: None, window_from: now }
    }

    /// When a picture captured at [captured] microseconds (on the sender's
    /// clock) and arriving at [arrived] should be shown, with [cushion].
    pub(crate) fn due(&mut self, arrived: Instant, captured: u64, cushion: Duration) -> Instant {
        let at = arrived.saturating_duration_since(self.epoch).as_micros() as i128;
        let offset = at - captured as i128;
        self.window_least = Some(self.window_least.map_or(offset, |l| l.min(offset)));
        if arrived.saturating_duration_since(self.window_from) >= WINDOW {
            // The window's least takes over, and a new window starts.
            self.base = self.window_least;
            self.window_least = Some(offset);
            self.window_from = arrived;
        }
        let base = *self.base.insert(self.base.map_or(offset, |b| b.min(offset)));
        if cushion.is_zero() {
            return arrived;
        }
        let ideal = base + captured as i128 + cushion.as_micros() as i128;
        let wait = (ideal - at).clamp(0, cushion.as_micros() as i128);
        arrived + Duration::from_micros(wait as u64)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FRAME: u64 = 16_667;

    #[test]
    fn no_cushion_shows_each_as_it_comes() {
        let t0 = Instant::now();
        let mut p = Pacer::new(t0);
        for i in 0..5u64 {
            let arrived = t0 + Duration::from_micros(i * FRAME + (i % 2) * 9_000);
            assert_eq!(p.due(arrived, i * FRAME, Duration::ZERO), arrived);
        }
    }

    #[test]
    fn late_pictures_keep_the_pace_they_were_captured_at() {
        let t0 = Instant::now();
        let mut p = Pacer::new(t0);
        let cushion = Duration::from_millis(30);
        // Captured every frame; arriving 5 ms after capture, or 20 ms late.
        let late = [0u64, 20_000, 0, 15_000, 0, 20_000];
        let dues: Vec<Instant> = late
            .iter()
            .enumerate()
            .map(|(i, extra)| {
                let captured = i as u64 * FRAME;
                p.due(t0 + Duration::from_micros(captured + 5_000 + extra), captured, cushion)
            })
            .collect();
        for w in dues.windows(2) {
            let gap = w[1] - w[0];
            assert!(gap.as_micros().abs_diff(u128::from(FRAME)) <= 1, "uneven: {gap:?}");
        }
        // Shown a cushion behind the quickest crossing.
        assert_eq!(dues[0], t0 + Duration::from_micros(5_000) + cushion);
    }

    #[test]
    fn nothing_waits_longer_than_the_cushion_or_shows_before_it_came() {
        let t0 = Instant::now();
        let mut p = Pacer::new(t0);
        let cushion = Duration::from_millis(30);
        p.due(t0, 0, cushion);
        // Much later than the cushion: shown as it arrives.
        let arrived = t0 + Duration::from_millis(200);
        assert_eq!(p.due(arrived, FRAME, cushion), arrived);
        // Far earlier than expected (a quicker path): no more than the cushion.
        let arrived = t0 + Duration::from_millis(201);
        let due = p.due(arrived, 10 * FRAME, cushion);
        assert!(due >= arrived && due <= arrived + cushion);
    }

    #[test]
    fn a_network_that_got_slower_is_followed() {
        let t0 = Instant::now();
        let mut p = Pacer::new(t0);
        let cushion = Duration::from_millis(30);
        p.due(t0, 0, cushion);
        // From here every picture takes 100 ms longer to come.
        let mut last = t0;
        for i in 1..400u64 {
            let captured = i * FRAME;
            let arrived = t0 + Duration::from_micros(captured + 100_000);
            last = p.due(arrived, captured, cushion);
            if i > 300 {
                // After a window or two, a cushion behind the new crossing.
                assert_eq!(last, arrived + cushion);
            }
        }
        assert!(last > t0);
    }
}
