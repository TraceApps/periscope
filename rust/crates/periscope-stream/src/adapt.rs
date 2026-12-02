//! Fitting the picture to the network between here and the viewer: from
//! what the viewer reports (the packets it lost, and how long a round trip
//! takes, which grows as a slow link's queue fills), the most it can take
//! is worked out. Past it, the bitrate drops at once; once things are calm
//! again, it rises in steps. Frame rate, then size, go down with it on a
//! slow network, so every frame stays readable.
//!
//! A long round trip is only taken for a queue of this end's making when
//! enough is being sent to make one, and when it's there in one of the
//! viewer's reports after another: a path that only wobbles (a tunnel
//! through a proxy, Wi-Fi) is no reason to send less, and a drop for delay
//! alone never goes under what was getting through, and is made good in
//! seconds once the delay has gone.
//!
//! Nothing here waits on the network: on a fast one, the picture goes at
//! full quality as soon as it's asked for, and nothing is held back.
//!
//! Used by the agent for each viewer, and by the server for a browser it
//! passes the picture on to over HTTPS (its bridge), which then tells the
//! agent the most that browser's link takes ([Adapt::set_cap]).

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

/// How far back the shortest round trip is looked for; further while a
/// queue stands, so one that takes long to drain isn't taken for the path.
const RTT_WINDOW: Duration = Duration::from_secs(20);
const RTT_WINDOW_QUEUED: Duration = Duration::from_secs(60);

/// How much longer than the shortest a round trip has to be, in how many
/// of the viewer's reports in a row, to be taken for a queue filling: a
/// little jitter is every network's (more on a slower path), and one long
/// round trip is Wi-Fi being Wi-Fi.
const JITTER: Duration = Duration::from_millis(50);
const REPORTS_QUEUED: u32 = 2;

/// The same through the relay's WebSocket, which is TCP inside TLS, often
/// behind a proxy: nothing is ever lost there, and round trips jump by
/// tens of milliseconds whenever a packet is resent or a proxy batches.
const TUNNEL_JITTER: Duration = Duration::from_millis(150);
const TUNNEL_REPORTS_QUEUED: u32 = 3;

/// Sending less than this, or than half of what's allowed, a long round
/// trip is less likely this end's doing, and has to say so more plainly.
const TOO_LITTLE_TO_QUEUE: f64 = 1_000_000.0;

/// Sending little, on a slow link, still fills its queue: taken for one
/// when more than a still screen's worth is going out, the round trip is
/// this much longer than the shortest, and it has grown in this many of
/// the viewer's reports in a row (jitter goes up and down; a queue only
/// up).
const STILL_SCREEN: f64 = 150_000.0;
const PLAINLY_QUEUED: Duration = Duration::from_millis(300);
const REPORTS_GROWING: u32 = 3;

/// The steps back up after a drop for delay alone (nothing was lost, so
/// there's less to fear), until it's back where it was: a small one first,
/// which hardly overshoots a link that really got slower, then bigger ones
/// as each holds.
const STEPS_BACK: [f64; 3] = [1.25, 1.5, 2.0];

/// Drops for delay in a row, the round trip no shorter for them, after
/// which the path itself is taken to have got longer (another route, a
/// phone gone from Wi-Fi to mobile data) and measured from afresh. Not
/// when it's longer by more than any route would make it.
const DROPS_FOR_NOTHING: u32 = 3;
const LONGEST_NEW_PATH: Duration = Duration::from_millis(500);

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
    /// The viewer's reports in a row whose round trip said a queue was
    /// filling, and by how much in the latest.
    queued_streak: u32,
    queued: Duration,
    /// Bits a second sent over the last couple of seconds: what a queue
    /// would be made of.
    steady: f64,
    /// Reached through the relay's WebSocket ([set_tunneled]).
    tunneled: bool,
    /// The most the far side says it can take ([set_cap]).
    cap: Option<i64>,
    /// The limit before a drop for delay alone, to get back to quickly,
    /// and how many steps back have been taken.
    back_to: Option<Option<i64>>,
    steps_back: usize,
    /// The viewer's reports in a row whose round trip was longer than the
    /// one before.
    growing: u32,
    /// Never back up quickly ([set_careful]).
    careful: bool,
    /// Drops for delay in a row, and how much was queued at the latest.
    delay_drops: u32,
    queued_at_drop: Duration,
    /// How fast the queue grew between the viewer's last two reports:
    /// seconds of delay a second.
    growth: f64,
    /// Or shrank: the queue is draining, and what's sent now gets through.
    draining: bool,
    measured: Option<(Instant, Duration)>,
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
            queued: Duration::ZERO,
            steady: 0.0,
            tunneled: false,
            cap: None,
            back_to: None,
            steps_back: 0,
            growing: 0,
            careful: false,
            delay_drops: 0,
            queued_at_drop: Duration::ZERO,
            growth: 0.0,
            draining: false,
            measured: None,
        }
    }

    /// Whether the viewer is reached through the relay's WebSocket, where
    /// round trips wobble far more than over UDP.
    pub fn set_tunneled(&mut self, tunneled: bool) {
        self.tunneled = tunneled;
    }

    /// Back up in small steps after every drop, a drop for delay alone
    /// too: for a path where delay is all a full link ever shows (TCP all
    /// the way, as the server's bridge to a browser), so a drop for it is
    /// no false alarm to be made good quickly.
    pub fn set_careful(&mut self, careful: bool) {
        self.careful = careful;
    }

    /// The most the far side can take, when it says so itself: a server
    /// passing the picture on to a browser, which this end's own reports
    /// (from the server, next door) say nothing about. None for no limit.
    /// Returns whether that changes what's sent.
    pub fn set_cap(&mut self, cap: Option<i64>, wanted: i64) -> bool {
        let before = self.bitrate(wanted);
        self.cap = cap.map(|c| c.max(FLOOR));
        self.bitrate(wanted) != before
    }

    /// No more than [most] from now, when that's less than the limit there
    /// is: for a caller that has measured what gets through itself (the
    /// server's bridge, by what its WebSocket took). Never under the floor.
    pub fn hold_to(&mut self, most: i64) {
        if let Some(limit) = self.limit {
            self.limit = Some(limit.min(most.max(FLOOR)));
        }
    }

    /// The bitrate to send at, when [wanted] would be sent on a network
    /// with room for it.
    pub fn bitrate(&self, wanted: i64) -> i64 {
        let wanted = self.cap.map_or(wanted, |c| c.min(wanted));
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

        // What's been going out over a couple of seconds, not one burst.
        let weight = (secs / 2.0).min(1.0);
        self.steady = if self.steady == 0.0 { sent } else { self.steady * (1.0 - weight) + sent * weight };

        // How much longer a round trip takes than with nothing queued. The
        // viewer measures one about once a second, and the reports between
        // (several a second) repeat it: only a new one says anything.
        let measured = r.rtt.filter(|rtt| r.loss.is_some() || Some(*rtt) != last.rtt);
        if let Some(rtt) = measured {
            let window = if self.queued.is_zero() { RTT_WINDOW } else { RTT_WINDOW_QUEUED };
            while self.rtts.front().is_some_and(|(t, _)| now.duration_since(*t) > window) {
                self.rtts.pop_front();
            }
            self.rtts.push_back((now, rtt));
            (self.growth, self.draining) = match self.measured.replace((now, rtt)) {
                Some((at, was)) if now > at => (
                    (rtt.as_secs_f64() - was.as_secs_f64()).max(0.0) / now.duration_since(at).as_secs_f64(),
                    rtt + Duration::from_millis(5) < was,
                ),
                _ => (0.0, false),
            };
            self.growing = if self.growth > 0.005 { self.growing + 1 } else { 0 };
            let base = self.rtts.iter().map(|(_, d)| *d).min().unwrap_or(rtt);
            let jitter = if self.tunneled { TUNNEL_JITTER + base / 2 } else { JITTER + base / 4 };
            self.queued = rtt.saturating_sub(base);
            if self.queued < jitter {
                self.queued = Duration::ZERO;
                self.delay_drops = 0;
            }
            self.queued_streak = if self.queued.is_zero() { 0 } else { self.queued_streak + 1 };
        }
        let now_rate = self.bitrate(wanted);
        // Only a queue of this end's making counts: with little going out
        // (a still screen), a long round trip is the path's own business.
        // On a slow link little is enough to fill one, and it shows plainly.
        let could_queue = self.steady > (now_rate as f64 * 0.5).min(TOO_LITTLE_TO_QUEUE)
            || (self.steady > STILL_SCREEN && self.queued >= PLAINLY_QUEUED && self.growing >= REPORTS_GROWING);
        let queued = if could_queue { self.queued } else { Duration::ZERO };
        // Acted on only in the report that brought a new round trip: the
        // ones between repeat the last, and when the viewer's reports stall
        // (its end of a tunnel held up), so would every report for seconds.
        let queue_filling = measured.is_some()
            && !queued.is_zero()
            && self.queued_streak >= if self.tunneled { TUNNEL_REPORTS_QUEUED } else { REPORTS_QUEUED };
        let losing = lost > TOO_MUCH_LOSS || resent > TOO_MANY_RESENT;

        if losing || queue_filling {
            self.unsettled = now;
            if self.dropped.is_some_and(|t| now.duration_since(t) < AFTER_DROP) {
                return false;
            }
            if losing {
                self.delay_drops = 0;
                // Back up with care, as after any loss.
                self.back_to = None;
            } else {
                // The queue is on its way out: what's sent now is little
                // enough, and less would only cost the picture.
                if self.draining {
                    return false;
                }
                // Dropped for delay again and again, and the round trip no
                // shorter for it: not a queue, the path got longer. Measured
                // from here on, and nothing more is taken away.
                if self.delay_drops >= DROPS_FOR_NOTHING {
                    self.delay_drops = 0;
                    // A queue would have grown or drained meanwhile.
                    let moved = queued.abs_diff(self.queued_at_drop);
                    if queued <= LONGEST_NEW_PATH && moved <= Duration::from_millis(20) + queued / 10 {
                        self.rtts.clear();
                        self.rtts.extend(r.rtt.map(|d| (now, d)));
                        self.queued = Duration::ZERO;
                        self.queued_streak = 0;
                        return false;
                    }
                }
            }
            self.dropped = Some(now);
            // Too far up: back to where it was, and longer before trying again.
            if let Some((from, at)) = self.stepped_from.take()
                && now.duration_since(at) < self.calm_for + CALM_FOR
            {
                self.calm_for = (self.calm_for * 2).min(MOST_CALM_FOR);
                self.limit = from.map(|f| f.min(now_rate));
                // Near what the network carries: small steps from here.
                self.back_to = None;
                self.steps_back = 0;
                return true;
            }
            let to = if losing {
                // What got through, when enough was sent to tell, is about what
                // the network carries; a bit under it leaves room to drain.
                let got_through = self.sent * f64::from(1.0 - lost);
                if self.sent > (now_rate as f64 * 0.5).min(1_000_000.0) {
                    (got_through * 0.85).min(now_rate as f64 * 0.85)
                } else {
                    now_rate as f64 * 0.7
                }
            } else {
                // Delay alone: all of it got through, late. A second's worth
                // sent that took the queue a second and a bit to pass on says
                // how much the network carries; a bit under that lets the
                // queue drain. Never under what did get through.
                self.queued_at_drop = queued;
                self.delay_drops += 1;
                let got_through = self.steady.min(now_rate as f64) / (1.0 + self.growth);
                got_through * 0.85
            };
            let to = (to as i64).max(FLOOR);
            if to >= now_rate {
                return false;
            }
            if !losing && !self.careful && self.back_to.is_none() {
                self.back_to = Some(self.limit);
                self.steps_back = 0;
            }
            self.limit = Some(to);
            return true;
        }
        if lost > SOME_LOSS || resent > SOME_LOSS || !queued.is_zero() {
            self.unsettled = now;
            return false;
        }
        let Some(limit) = self.limit else {
            self.back_to = None;
            return false;
        };
        // A round trip longer in each of the last reports, though not yet
        // by much: maybe the last step's doing. Not the moment for another.
        if self.growing >= 2 {
            self.unsettled = now;
            return false;
        }
        // Up after a calm spell while using most of what's allowed; while
        // sending little (a still screen), after a longer one. After a drop
        // for delay alone, as soon as it's calm either way: nothing was
        // lost, and what was held back is owed.
        let calm = if self.back_to.is_none() && self.sent < limit as f64 * 0.4 { self.calm_for.max(IDLE_CALM_FOR) } else { self.calm_for };
        if now.duration_since(self.unsettled) < calm {
            return false;
        }
        // The last step up held: steps can come sooner again.
        if self.stepped_from.is_some_and(|(_, at)| now.duration_since(at) > MOST_CALM_FOR) {
            self.calm_for = CALM_FOR;
        }
        self.unsettled = now;
        self.stepped_from = Some((self.limit, now));
        let up = match self.back_to {
            // Back to where it was in a few growing steps, then as ever.
            Some(to) => {
                let up = (limit as f64 * STEPS_BACK[self.steps_back.min(STEPS_BACK.len() - 1)]) as i64;
                self.steps_back += 1;
                if up >= to.unwrap_or(wanted) {
                    self.back_to = None;
                    to.unwrap_or(wanted)
                } else {
                    up
                }
            }
            None => (limit as f64 * STEP_UP) as i64,
        };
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
    /// The reports as they really come: four a second, the viewer's round
    /// trip and loss new in one of them (its receiver report, once a
    /// second) and the same again in the three after. [secs] of sending
    /// [bps] (None: all that's allowed), the round trip each second from
    /// [rtt] (ms), [lost] of it lost.
    fn run(a: &mut Adapt, r: &mut Report, now: &mut Instant, secs: usize, bps: Option<u64>, lost: f32, rtt: impl Fn(usize) -> u64) {
        for s in 0..secs {
            for quarter in 0..4 {
                *now += Duration::from_millis(250);
                let b = bps.unwrap_or(a.bitrate(15_000_000) as u64) / 4;
                r.bytes += b / 8;
                r.packets += (b / 8 / 1200).max(1);
                r.rtt = Some(Duration::from_millis(rtt(s)));
                r.loss = (quarter == 0).then_some(lost);
                a.report(*r, *now, 15_000_000);
            }
        }
    }

    fn started() -> (Adapt, Report, Instant) {
        let now = Instant::now();
        let mut a = Adapt::new(now);
        let r = Report { bytes: 0, packets: 0, nacks: 0, rtt: None, loss: None };
        a.report(r, now, 15_000_000);
        (a, r, now)
    }

    #[test]
    fn jitter_on_a_still_screen_leaves_the_limit_alone() {
        let (mut a, mut r, mut now) = started();
        // Nothing lost, next to nothing sent, round trips 30 or 110 ms: a
        // tunnel through a proxy, not a queue of this end's making.
        run(&mut a, &mut r, &mut now, 30, Some(100_000), 0.0, |s| if s % 2 == 0 { 30 } else { 110 });
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }
    /// A round trip that wobbles between [low] and [high] ms with no
    /// pattern (the same wobble every run).
    fn wobble(low: u64, high: u64) -> impl Fn(usize) -> u64 {
        move |s| low + (s as u64 * 2_654_435_761 % 1000) * (high - low) / 1000
    }

    #[test]
    fn a_jittery_tunnel_keeps_its_picture() {
        // Through the relay's WebSocket behind a proxy, a busy screen:
        // nothing lost, round trips anywhere from 30 to 170 ms.
        let (mut a, mut r, mut now) = started();
        a.set_tunneled(true);
        run(&mut a, &mut r, &mut now, 120, None, 0.0, wobble(30, 170));
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
        // And wilder than any allowance (up to 400 ms): it gives a little
        // now and then, and never falls apart.
        let mut lowest = i64::MAX;
        for s in 0..180 {
            run(&mut a, &mut r, &mut now, 1, None, 0.0, |_| wobble(30, 400)(s));
            lowest = lowest.min(a.bitrate(15_000_000));
        }
        assert!(lowest >= 4_000_000, "{lowest}");
        // Calm again: all of it back in seconds.
        run(&mut a, &mut r, &mut now, 10, None, 0.0, |_| 30);
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn wifi_jitter_on_a_busy_screen_is_no_reason_to_send_less() {
        // Straight across: every other report long, never two running.
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 60, None, 0.0, |s| if s % 2 == 0 { 8 } else { 120 });
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn a_queue_filling_backs_off_and_stays_off() {
        // A 4 Mbit/s link with a queue a second and a half deep, 15 asked
        // of it: every round trip longer than the last, and nothing lost
        // until the queue is full (never, in the tunnel's TCP). Straight across, then through the
        // tunnel (a report later).
        for tunneled in [false, true] {
            let (mut a, mut r, mut now) = started();
            a.set_tunneled(tunneled);
            run(&mut a, &mut r, &mut now, 3, None, 0.0, |_| 20);
            let mut queue = 0.0f64;
            let (mut after, mut lost_for) = (Vec::new(), 0);
            for s in 0..60 {
                let b = a.bitrate(15_000_000);
                queue = (queue + (b - 4_000_000) as f64).max(0.0);
                let over = (queue - 6_000_000.0).max(0.0);
                queue -= over;
                lost_for += u32::from(over > 0.0);
                let rtt = 20 + (queue / 4_000_000.0 * 1000.0) as u64;
                run(&mut a, &mut r, &mut now, 1, None, (over / b as f64) as f32, |_| rtt);
                if s == 4 {
                    // Down to what the link carries within seconds.
                    assert!(a.bitrate(15_000_000) < 4_000_000, "{tunneled}: {}", a.bitrate(15_000_000));
                }
                if s >= 30 {
                    after.push((a.bitrate(15_000_000), rtt));
                }
            }
            // Settled about the link's own speed (trying a little more now
            // and then), the queue gone.
            let mean = after.iter().map(|(b, _)| b).sum::<i64>() / after.len() as i64;
            assert!((2_500_000..=4_300_000).contains(&mean), "{tunneled}: {after:?}");
            assert!(after.iter().all(|(b, rtt)| *b <= 5_500_000 && *rtt < 700), "{tunneled}: {after:?}");
            assert!(lost_for <= 4, "{tunneled}: {lost_for}");
        }
    }

    #[test]
    fn delay_while_sending_less_than_allowed_drops_to_what_got_through() {
        // 6 Mbit/s of motion with 15 allowed, into a link that carries 5:
        // down to what was getting through, less a little to drain.
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 3, Some(6_000_000), 0.0, |_| 20);
        run(&mut a, &mut r, &mut now, 2, Some(6_000_000), 0.0, |s| 220 + 200 * s as u64);
        let b = a.bitrate(15_000_000);
        // A fifth of a second more delay every second: five sixths of it
        // gets through, 5 Mbit/s; a bit under that to drain.
        assert!((4_200_000..=5_000_000).contains(&b), "{b}");
    }

    #[test]
    fn loss_backs_off_even_on_a_still_screen() {
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 3, Some(100_000), 0.0, |_| 20);
        run(&mut a, &mut r, &mut now, 2, Some(100_000), 0.3, |_| 20);
        assert!(a.bitrate(15_000_000) < 15_000_000);
    }

    #[test]
    fn a_drop_for_delay_alone_is_made_good_in_seconds() {
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 3, None, 0.0, |_| 20);
        // A queue for a few seconds (someone's upload), then gone.
        run(&mut a, &mut r, &mut now, 6, None, 0.0, |s| 150 + 60 * s as u64);
        let low = a.bitrate(15_000_000);
        assert!(low < 10_000_000, "{low}");
        // Busy or still, it's back within ten seconds of calm.
        let (mut b, mut rb, mut nowb) = (Adapt { rtts: a.rtts.clone(), ..Adapt::new(now) }, r, now);
        b.limit = a.limit;
        b.back_to = a.back_to;
        b.last = a.last;
        run(&mut a, &mut r, &mut now, 10, None, 0.0, |_| 20);
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
        run(&mut b, &mut rb, &mut nowb, 10, Some(100_000), 0.0, |_| 20);
        assert_eq!(b.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn a_path_that_got_longer_is_not_a_queue() {
        // Another route: 30 ms becomes 160 and stays. A few drops, each
        // doing nothing for the round trip, and it's taken as the path.
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 5, None, 0.0, |_| 30);
        let mut lowest = i64::MAX;
        for _ in 0..40 {
            run(&mut a, &mut r, &mut now, 1, None, 0.0, |_| 160);
            lowest = lowest.min(a.bitrate(15_000_000));
        }
        assert!(lowest >= 8_000_000, "{lowest}");
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }

    #[test]
    fn the_far_side_can_say_what_it_takes() {
        let (mut a, mut r, mut now) = started();
        assert!(a.set_cap(Some(3_000_000), 15_000_000));
        assert_eq!(a.bitrate(15_000_000), 3_000_000);
        // No change, no news; never under the floor; and off again.
        assert!(!a.set_cap(Some(3_000_000), 15_000_000));
        a.set_cap(Some(1), 15_000_000);
        assert_eq!(a.bitrate(15_000_000), FLOOR);
        run(&mut a, &mut r, &mut now, 10, None, 0.0, |_| 5);
        assert_eq!(a.bitrate(15_000_000), FLOOR);
        assert!(a.set_cap(None, 15_000_000));
        assert_eq!(a.bitrate(15_000_000), 15_000_000);
    }
    #[test]
    fn reports_that_stall_cut_once_at_most() {
        // A queue seen in two reports running, then the viewer's reports
        // stop coming (its end of the tunnel held up): the same round trip
        // again and again for five seconds says nothing new.
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 3, None, 0.0, |_| 20);
        run(&mut a, &mut r, &mut now, 2, None, 0.0, |s| 200 + s as u64);
        let after_queue = a.bitrate(15_000_000);
        let mut cuts = 0;
        for _ in 0..20 {
            now += Duration::from_millis(250);
            r.bytes += after_queue as u64 / 4 / 8;
            r.packets += 300;
            r.loss = None;
            let before = a.bitrate(15_000_000);
            a.report(r, now, 15_000_000);
            cuts += u32::from(a.bitrate(15_000_000) < before);
        }
        assert!(cuts <= 1, "{cuts}");
        assert!(a.bitrate(15_000_000) >= after_queue * 8 / 10, "{} -> {}", after_queue, a.bitrate(15_000_000));
    }

    #[test]
    fn a_slow_uplink_backs_off_though_little_is_sent() {
        // 900 kbit/s of motion into a 600 kbit/s uplink, 15 Mbit/s wanted:
        // far under a megabit and under half of what's allowed, but the
        // round trip only ever grows.
        for tunneled in [false, true] {
            let (mut a, mut r, mut now) = started();
            a.set_tunneled(tunneled);
            run(&mut a, &mut r, &mut now, 3, Some(900_000), 0.0, |_| 30);
            let (mut queue, mut worst) = (0.0f64, 0u64);
            for s in 0..40 {
                let b = (a.bitrate(15_000_000) as f64).min(900_000.0);
                queue = (queue + b - 600_000.0).max(0.0);
                let rtt = 30 + (queue / 600_000.0 * 1000.0) as u64;
                run(&mut a, &mut r, &mut now, 1, Some(b as u64), 0.0, |_| rtt);
                if s >= 20 {
                    worst = worst.max(rtt);
                }
            }
            let b = a.bitrate(15_000_000);
            assert!((FLOOR..=700_000).contains(&b), "{tunneled}: {b}");
            assert!(worst < 800, "{tunneled}: {worst}");
        }
    }

    #[test]
    fn a_link_that_got_slower_isnt_overshot_on_the_way_back() {
        // 15 Mbit/s drops to 5 with nothing lost (a deep queue), stays
        // there a minute, then opens up again.
        let (mut a, mut r, mut now) = started();
        run(&mut a, &mut r, &mut now, 3, None, 0.0, |_| 20);
        let mut queue = 0.0f64;
        let mut lag = Vec::new();
        for s in 0..150 {
            let link = if s < 60 { 5_000_000.0 } else { 15_000_000.0 };
            let b = a.bitrate(15_000_000) as f64;
            queue = (queue + b - link).max(0.0);
            let rtt = 20 + (queue / link * 1000.0) as u64;
            run(&mut a, &mut r, &mut now, 1, None, 0.0, |_| rtt);
            lag.push((rtt, a.bitrate(15_000_000)));
        }
        // Down to what the slower link carries at the first sign.
        assert!(lag[2].1 < 5_000_000, "{:?}", &lag[..5]);
        // Once the queue that built up meanwhile has drained, trying for
        // more never adds much lag.
        let drained = lag.iter().position(|(rtt, _)| *rtt <= 20).unwrap();
        assert!(drained < 40, "{drained}");
        let worst = lag[drained..60].iter().map(|(rtt, _)| *rtt).max().unwrap();
        assert!(worst <= 200, "{worst}: {:?}", &lag[..60]);
        let mean = lag[drained..60].iter().map(|(_, b)| *b).sum::<i64>() / (60 - drained) as i64;
        assert!((3_800_000..=5_100_000).contains(&mean), "{mean}");
        // And all of it is back within a minute and a half of the link's
        // opening up.
        assert_eq!(a.bitrate(15_000_000), 15_000_000, "{:?}", &lag[60..]);
    }
}
