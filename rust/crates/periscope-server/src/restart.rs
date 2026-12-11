//! Restart and Reconnect: a computer restarted through Power (or the older
//! Restart request) is watched here until it's back, so every viewer that
//! was on it (the app, the browser viewer, the web console's card and page)
//! shows the same "Restarting" steps and comes back by itself.
//!
//! The server decides where it has got to; the sides only word it. Back
//! means a NEW start: the agent's hello says which start of the computer it
//! is (`boot`), so the old one still on its way down, or reconnecting for a
//! moment as its network drops, is never taken for it. An agent from before
//! boot ids is back once it has been offline and says hello again.

use serde_json::{Value, json};

/// How long a restart is waited for before it's said to be late.
pub const WAIT: i64 = 300;
/// How long "back" is kept, for a page or card that looks a little later.
pub const KEEP_BACK: i64 = 120;
/// How long "late" is kept, for a page or card that looks a little later.
pub const KEEP_LATE: i64 = 1800;

#[derive(Clone, Debug, PartialEq)]
pub struct Restart {
    /// When it was asked (Unix seconds).
    pub since: i64,
    /// Restart in Safe Mode.
    pub safe: bool,
    /// Who asked.
    pub by: String,
    /// The start it was on when asked (none from an agent before boot ids).
    pub old_boot: Option<String>,
    /// Dropped since it was asked (or since the old start last said hello).
    pub went_offline: bool,
    /// When it came back.
    pub back_at: Option<i64>,
}

impl Restart {
    pub fn new(now: i64, safe: bool, by: &str, old_boot: Option<&str>) -> Self {
        Restart { since: now, safe, by: by.to_owned(), old_boot: old_boot.filter(|b| !b.is_empty()).map(str::to_owned), went_offline: false, back_at: None }
    }

    /// Its connection to the server dropped.
    pub fn offline(&mut self) {
        self.went_offline = true;
    }

    /// Its agent said hello, from start [boot]: back once that's a new
    /// start (or, without both boot ids, once it has been away).
    pub fn hello(&mut self, boot: Option<&str>, now: i64) -> bool {
        if self.back_at.is_some() {
            return false;
        }
        let back = match (self.old_boot.as_deref(), boot.filter(|b| !b.is_empty())) {
            (Some(old), Some(new)) => old != new,
            _ => self.went_offline,
        };
        if back {
            self.back_at = Some(now);
        } else {
            // The old start, still here: away again only once it drops.
            self.went_offline = false;
        }
        back
    }

    /// Where it has got to, for a computer that is [online] now: the phase
    /// ("shutting_down" while the old start is still connected, "starting"
    /// while it's away, "back", or "late" after [WAIT] without coming back),
    /// how long since it was asked, Safe Mode, and who asked. None once it's
    /// to be forgotten ([gone]).
    pub fn view(&self, online: bool, now: i64) -> Value {
        let elapsed = (now - self.since).max(0);
        let phase = if self.back_at.is_some() {
            "back"
        } else if elapsed >= WAIT {
            "late"
        } else if online && !self.went_offline {
            // (Online again after going offline, before its hello: still
            // starting, never back to shutting down.)
            "shutting_down"
        } else {
            "starting"
        };
        json!({ "phase": phase, "elapsed": elapsed, "safe": self.safe, "by": self.by })
    }

    /// Whether it's no use to anyone any more.
    pub fn gone(&self, now: i64) -> bool {
        match self.back_at {
            Some(at) => now - at > KEEP_BACK,
            None => now - self.since > KEEP_LATE,
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn online_again_before_its_hello_is_still_starting() {
        let mut r = Restart::new(100, false, "Rig", Some("w40"));
        r.offline();
        assert_eq!(r.view(true, 130)["phase"], "starting");
        assert!(r.hello(Some("w41"), 131));
        assert_eq!(r.view(true, 131)["phase"], "back");
    }

    use super::*;

    #[test]
    fn shutting_down_then_starting_then_back_on_a_new_start() {
        let mut r = Restart::new(1000, false, "Jo", Some("b1"));
        assert_eq!(r.view(true, 1003)["phase"], "shutting_down");
        assert_eq!(r.view(true, 1003)["elapsed"], 3);
        // The old start, connecting again for a moment as it goes down:
        // not back.
        r.offline();
        assert!(!r.hello(Some("b1"), 1010));
        assert_eq!(r.view(true, 1010)["phase"], "shutting_down");
        assert_eq!(r.view(false, 1020)["phase"], "starting");
        // A new start.
        assert!(r.hello(Some("b2"), 1060));
        assert_eq!(r.view(true, 1061)["phase"], "back");
        // Said once.
        assert!(!r.hello(Some("b3"), 1070));
        assert!(!r.gone(1060 + KEEP_BACK));
        assert!(r.gone(1061 + KEEP_BACK));
    }

    #[test]
    fn a_new_start_counts_even_if_its_going_offline_was_missed() {
        let mut r = Restart::new(0, true, "Jo", Some("b1"));
        assert!(r.hello(Some("b2"), 40));
        assert_eq!(r.view(true, 40), json!({ "phase": "back", "elapsed": 40, "safe": true, "by": "Jo" }));
    }

    #[test]
    fn without_boot_ids_back_is_a_hello_after_being_away() {
        let mut r = Restart::new(0, false, "Jo", None);
        assert!(!r.hello(None, 5));
        r.offline();
        assert!(r.hello(None, 50));
        // A new agent after an old one: its id is new, but away decides.
        let mut r = Restart::new(0, false, "Jo", None);
        assert!(!r.hello(Some("b2"), 5));
        r.offline();
        assert!(r.hello(Some("b2"), 50));
        // An empty id is none.
        let mut r = Restart::new(0, false, "Jo", Some(""));
        assert_eq!(r.old_boot, None);
        assert!(!r.hello(Some("b1"), 5));
    }

    #[test]
    fn late_after_five_minutes_and_forgotten_after_half_an_hour() {
        let mut r = Restart::new(0, false, "Jo", Some("b1"));
        r.offline();
        assert_eq!(r.view(false, WAIT - 1)["phase"], "starting");
        assert_eq!(r.view(false, WAIT)["phase"], "late");
        assert_eq!(r.view(true, WAIT + 10)["phase"], "late");
        assert!(!r.gone(KEEP_LATE));
        assert!(r.gone(KEEP_LATE + 1));
        // Back after all, late: back.
        assert!(r.hello(Some("b2"), WAIT + 20));
        assert_eq!(r.view(true, WAIT + 20)["phase"], "back");
    }
}
