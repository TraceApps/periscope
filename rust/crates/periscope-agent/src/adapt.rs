//! Fitting the picture to the network between here and the viewer: from
//! what the viewer reports (the packets it lost, and how long a round trip
//! takes, which grows as a slow link's queue fills), the most it can take
//! is worked out. Past it, the bitrate drops at once; once things are calm
//! again, it rises in steps. Frame rate, then size, go down with it on a
//! slow network, so every frame stays readable.
//!
//! Nothing here waits on the network: on a fast one, the picture goes at
//! full quality as soon as it's asked for, and nothing is held back.

use std::collections::VecDeque;
use std::time::{Duration, Instant};

/// Never below: about the least a picture is readable at.
pub const FLOOR: i64 = 300_000;

/// What the viewer lost lately, past which the network is taken to be
/// full; between the two, the bitrate holds.
const TOO_MUCH_LOSS: f32 = 0.05;
const SOME_LOSS: f32 = 0.02;

/// How long after a drop before another: the viewer's reports lag, and
/// the queue takes a moment to empty.
const AFTER_DROP: Duration = Duration::from_millis(1500);

/// How long calm before a step up, and each step's size. A step up that
/// fills the network is taken back, and the next waits twice as long.
const CALM_FOR: Duration = Duration::from_secs(2);
const MOST_CALM_FOR: Duration = Duration::from_secs(30);
const STEP_UP: f64 = 1.25;

/// How long calm before a step up while sending little (a still screen,
/// which says nothing about whether more would get through): longer, so
/// a picture held back by a bad moment comes back by itself, and a step
/// that turns out too far is taken back as any other.
const IDLE_CALM_FOR: Duration = Duration::from_secs(6);

/// Asked for again, as a share of what's sent, past which the network is
/// taken to be full: some are expected just after a keyframe's burst,
/// which the resends make good.
const TOO_MANY_RESENT: f32 = 0.10;

/// How far back the shortest round trip is looked for.
const RTT_WINDOW: Duration = Duration::from_secs(20);

/// One of the viewer's reports, as str0m passes it on (its
/// MediaEgressStats): the totals so far, and the latest round trip and
/// loss.
#[derive(Clone, Copy, Debug)]
pub struct Report {
    pub bytes: u64,
    pub packets: u64,
    pub nacks: u64,
    pub rtt: Option<Duration>,
    /// The fraction of packets lost, 0 to 1, since the last report.
    pub loss: Option<f32>,
}

pub struct Adapt {
    /// The most the network is thought to carry, in bits a second; None
    /// while there's no sign of a limit.
    limit: Option<i64>,
    /// Round trips lately, for the shortest: the network with nothing
    /// queued.
    rtts: VecDeque<(Instant, Duration)>,
    last: Option<(Report, Instant)>,
    /// Bits a second sent lately.
    sent: f64,
    /// When the limit last changed, or the network was last not calm.
    unsettled: Instant,
    dropped: Option<Instant>,
    /// The limit before the last step up, and when it was taken.
    stepped_from: Option<(Option<i64>, Instant)>,
    calm_for: Duration,
    /// The latest round trip, and the share lost lately (smoothed), for
    /// telling the viewer.
    rtt: Option<Duration>,
    loss: f32,
    /// Reports in a row whose round trip said a queue was filling.
    queued_streak: u32,
}

impl Adapt {
    pub fn new(now: Instant) -> Self {
        Self {
            limit: None,
            rtts: VecDeque::new(),
            last: None,
            sent: 0.0,
            unsettled: now,
            dropped: None,
            stepped_from: None,
            calm_for: CALM_FOR,
            rtt: None,
            loss: 0.0,
            queued_streak: 0,
        }
    }

    /// The bitrate to send at, when [wanted] would be sent on a network
    /// with room for it.
    pub fn bitrate(&self, wanted: i64) -> i64 {
        self.limit.map_or(wanted, |l| l.min(wanted))
    }

    /// The latest round trip, once there's been one.
    pub fn rtt(&self) -> Option<Duration> {
        self.rtt
    }

    /// The share of packets lost lately, 0 to 1.
    pub fn loss(&self) -> f32 {
        self.loss
    }

    /// How the connection is doing, for the viewer to show: "good", "fair"
    /// (slow, lossy, or the picture held back for it) or "poor".
    pub fn level(&self, bitrate: i64, full: i64) -> &'static str {
        let rtt = self.rtt.unwrap_or_default();
        // Poor is real trouble: a picture hard to use. Held back to a few
        // Mbit/s, clean and quick, is only fair.
        if self.loss >= 0.05 || rtt >= Duration::from_millis(250) || bitrate < 1_000_000 || bitrate * 8 < full {
            "poor"
        } else if self.loss >= 0.01 || rtt >= Duration::from_millis(100) || bitrate * 10 < full * 9 {
            "fair"
        } else {
            "good"
        }
    }

    /// The most frames a second worth sending at [bitrate]: fewer, better
    /// frames when it's low.
    pub fn max_rate(bitrate: i64) -> u32 {
        match bitrate {
            ..700_000 => 15,
            ..1_500_000 => 20,
            ..4_000_000 => 30,
            _ => u32::MAX,
        }
    }

    /// The longest side worth sending at [bitrate]; None for any.
    pub fn max_side(bitrate: i64) -> Option<u32> {
        match bitrate {
            ..600_000 => Some(960),
            ..1_000_000 => Some(1280),
            _ => None,
        }
    }

    /// In Game Mode, the other way round: smooth motion before sharp
    /// pictures. The frame rate holds (never under 30), and the picture
    /// gets smaller first.
    pub fn max_rate_for_games(bitrate: i64) -> u32 {
        match bitrate {
            ..700_000 => 30,
            ..2_000_000 => 60,
            _ => u32::MAX,
        }
    }

    /// The longest side worth sending at [bitrate] in Game Mode: smaller
    /// sooner, so each of the frames still looks like something.
    pub fn max_side_for_games(bitrate: i64) -> Option<u32> {
        match bitrate {
            ..800_000 => Some(854),
            ..1_500_000 => Some(1280),
            ..3_000_000 => Some(1600),
            ..6_000_000 => Some(1920),
            _ => None,
        }
    }

    /// Takes in a report; [wanted] is what would be sent with room for it.
    /// Returns whether the limit changed.
    pub fn report(&mut self, r: Report, now: Instant, wanted: i64) -> bool {
        let Some((last, at)) = self.last.replace((r, now)) else {
            return false;
        };
        let secs = now.duration_since(at).as_secs_f64();
        if secs < 0.1 {
            self.last = Some((last, at));
            return false;
        }
        let sent = r.bytes.saturating_sub(last.bytes) as f64 * 8.0 / secs;
        self.sent = if self.sent == 0.0 { sent } else { (self.sent + sent) / 2.0 };
        let packets = r.packets.saturating_sub(last.packets);
        // Asked for again: lost, whether or not the resend got there.
        let resent = if packets >= 20 {
            r.nacks.saturating_sub(last.nacks) as f32 / packets as f32
        } else {
            0.0
        };
        let lost = r.loss.unwrap_or(0.0);
        if r.rtt.is_some() {
            self.rtt = r.rtt;
        }
        if r.loss.is_some() || packets >= 20 {
            self.loss = self.loss * 0.6 + lost.max(resent) * 0.4;
        }

        // How much longer a round trip takes than with nothing queued.
        let mut queued = Duration::ZERO;
        if let Some(rtt) = r.rtt {
            while self.rtts.front().is_some_and(|(t, _)| now.duration_since(*t) > RTT_WINDOW) {
                self.rtts.pop_front();
            }
            self.rtts.push_back((now, rtt));
            let base = self.rtts.iter().map(|(_, d)| *d).min().unwrap_or(rtt);
            queued = rtt.saturating_sub(base);
            // Past a little jitter (more on a slower path): the queue is filling.
            if queued < Duration::from_millis(50) + base / 4 {
                queued = Duration::ZERO;
            }
            self.queued_streak = if queued.is_zero() { 0 } else { self.queued_streak + 1 };
        }
        // A long round trip in one report alone is Wi-Fi being Wi-Fi (a
        // phone's radio waking, a touch keeping it busy): no loss, gone by
        // the next report. One still there the next time is a queue filling.
        let queue_filling = self.queued_streak >= 2;

        let now_rate = self.bitrate(wanted);
        if lost > TOO_MUCH_LOSS || resent > TOO_MANY_RESENT || queue_filling {
            self.unsettled = now;
            if self.dropped.is_some_and(|t| now.duration_since(t) < AFTER_DROP) {
                return false;
            }
            self.dropped = Some(now);
            // Too far up: back to where it was, and longer before trying again.
            if let Some((from, at)) = self.stepped_from.take()
                && now.duration_since(at) < self.calm_for + CALM_FOR
            {
                self.calm_for = (self.calm_for * 2).min(MOST_CALM_FOR);
                self.limit = from.map(|f| f.min(now_rate));
                return true;
            }
            // What got through, when enough was sent to tell, is about what
            // the network carries; a bit under it leaves room to drain.
            let got_through = self.sent * f64::from(1.0 - lost);
            let mut to = now_rate as f64 * 0.7;
            if self.sent > (now_rate as f64 * 0.5).min(1_000_000.0) {
                to = (got_through * 0.85).min(now_rate as f64 * 0.85);
            }
            let to = (to as i64).max(FLOOR);
            if to >= now_rate {
                return false;
            }
            self.limit = Some(to);
            return true;
        }
        if lost > SOME_LOSS || resent > SOME_LOSS || !queued.is_zero() {
            self.unsettled = now;
            return false;
        }
        let Some(limit) = self.limit else { return false };
        // Up after a calm spell while using most of what's allowed; while
        // sending little (a still screen), after a longer one.
        let calm = if self.sent < limit as f64 * 0.4 { self.calm_for.max(IDLE_CALM_FOR) } else { self.calm_for };
        if now.duration_since(self.unsettled) < calm {
            return false;
        }
        // The last step up held: steps can come sooner again.
        if self.stepped_from.is_some_and(|(_, at)| now.duration_since(at) > MOST_CALM_FOR) {
            self.calm_for = CALM_FOR;
        }
        self.unsettled = now;
        self.stepped_from = Some((self.limit, now));
        let up = (limit as f64 * STEP_UP) as i64;
        self.limit = (up < wanted).then_some(up);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A second of sending [bps], with [lost] of it lost and round trips
    /// of [rtt] ms.
    fn tick(a: &mut Adapt, r: &mut Report, now: &mut Instant, bps: u64, lost: f32, rtt: u64) -> bool {
        *now += Duration::from_secs(1);
        r.bytes += bps / 8;
        r.packets += bps / 8 / 1200;
        r.rtt = Some(Duration::from_millis(rtt));
        r.loss = Some(lost);
        a.report(*r, *now, 15_000_000)
    }

    #[test]
    fn full_speed_until_the_network_says_otherwise() {
        let mut now = Instant::now();
        let mut a = Adapt::new(now);
        let mut r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        for _ in 0..5 {
            assert!(!tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 5));
        }
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn drops_to_what_gets_through_then_climbs_back() {
        let mut now = Instant::now();
        let mut a = Adapt::new(now);
        let mut r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 20);
        // A 4 Mbit/s link: most of it lost, round trips long.
        assert!(tick(&mut a, &mut r, &mut now, 15_000_000, 0.7, 170));
        let first = a.bitrate(15_000_000);
        assert!(first < 11_000_000, "{first}");
        // Too soon after a drop: held while the queue empties.
        assert!(!tick(&mut a, &mut r, &mut now, first as u64, 0.3, 170) || a.bitrate(15_000_000) < first);
        for _ in 0..6 {
            let b = a.bitrate(15_000_000) as u64;
            let lost = if b > 4_000_000 { 1.0 - 4_000_000.0 / b as f32 } else { 0.0 };
            tick(&mut a, &mut r, &mut now, b, lost, if lost > 0.0 { 170 } else { 20 });
        }
        let settled = a.bitrate(15_000_000);
        assert!((2_000_000..=4_000_000).contains(&settled), "{settled}");
        // The link opens up: back to full in steps.
        for _ in 0..40 {
            let b = a.bitrate(15_000_000) as u64;
            tick(&mut a, &mut r, &mut now, b, 0.0, 20);
        }
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn one_long_round_trip_is_not_a_full_network() {
        let mut now = Instant::now();
        let mut a = Adapt::new(now);
        let mut r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 5);
        // A phone's Wi-Fi: one report at 135 ms, no loss, then quick again.
        assert!(!tick(&mut a, &mut r, &mut now, 6_000_000, 0.0, 135));
        assert!(!tick(&mut a, &mut r, &mut now, 6_000_000, 0.0, 5));
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
        // Long twice running: a queue filling, and it backs off.
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 140);
        assert!(tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 150));
        assert!(a.bitrate(15_000_000) < 15_000_000);
    }

    #[test]
    fn a_still_screen_climbs_back_slowly() {
        let mut now = Instant::now();
        let mut a = Adapt::new(now);
        let mut r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.5, 200);
        // Once what was sent in the burst has faded.
        for _ in 0..4 {
            tick(&mut a, &mut r, &mut now, 100_000, 0.0, 20);
        }
        let low = a.bitrate(15_000_000);
        assert!(low < 15_000_000);
        // Not at the quick pace of a busy screen: nothing in the first seconds.
        for _ in 0..3 {
            tick(&mut a, &mut r, &mut now, 100_000, 0.0, 20);
        }
        assert_eq!(a.bitrate(15_000_000), low);
        // But calm for long, it comes back by itself, step by step.
        for _ in 0..20 {
            tick(&mut a, &mut r, &mut now, 100_000, 0.0, 20);
        }
        let back = a.bitrate(15_000_000);
        assert!(back > low && back <= (low as f64 * 1.25f64.powi(4)) as i64, "{low} -> {back}");
    }

    #[test]
    fn the_level_follows_the_network() {
        let mut now = Instant::now();
        let mut a = Adapt::new(now);
        let mut r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 20);
        assert_eq!(a.level(15_000_000, 15_000_000), "good");
        tick(&mut a, &mut r, &mut now, 15_000_000, 0.0, 140);
        assert_eq!(a.level(15_000_000, 15_000_000), "fair");
        // Held back to a fifth: fair; under 1 Mbit/s: poor, however quick.
        assert_eq!(a.level(3_000_000, 15_000_000), "fair");
        assert_eq!(a.level(900_000, 15_000_000), "poor");
    }

    #[test]
    fn slow_networks_get_fewer_smaller_frames() {
        assert_eq!(Adapt::max_rate(10_000_000), u32::MAX);
        assert_eq!(Adapt::max_rate(3_000_000), 30);
        assert_eq!(Adapt::max_rate(500_000), 15);
        assert_eq!(Adapt::max_side(2_000_000), None);
        // Game Mode: the frames stay, the picture shrinks.
        assert_eq!(Adapt::max_rate_for_games(500_000), 30);
        assert_eq!(Adapt::max_rate(500_000), 15);
        assert_eq!(Adapt::max_rate_for_games(10_000_000), u32::MAX);
        assert_eq!(Adapt::max_side_for_games(2_000_000), Some(1600));
        assert_eq!(Adapt::max_side(2_000_000), None);
        assert_eq!(Adapt::max_side_for_games(20_000_000), None);
        assert_eq!(Adapt::max_side(800_000), Some(1280));
    }
}
