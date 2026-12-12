//! Lock on Disconnect: the computer's session locks when the last viewer
//! controlling it leaves, so whoever comes to it next doesn't find the
//! session the viewer had open. Each computer has a default (its page on
//! the server, kept in [crate::access::Access]), and a viewer who owns the
//! computer or is an admin can change it for their own session from the
//! session's menu ("X 1", "X 0").
//!
//! Only for a viewer with control: one who may only watch never locks it,
//! and neither does a help session (the person being helped is at the
//! computer). Leaving on purpose (Disconnect, or the server's End Session)
//! locks at once; a dropped connection gets [DROP_WAIT] to come back first.
//!
//! Linux: `loginctl lock-session`, for the session in front on seat0 (the
//! one the agent shows) when the agent runs as the service (root), or for
//! its own person's session ("auto") when it runs as them: seat0's could be
//! someone else's. loginctl says it worked even when nothing locks (a text
//! console, no screen locker running), so the session's LockedHint is read
//! again after: still unlocked is an error, in Activity with why. Windows:
//! LockWorkStation in the signed-in person's session (see win::lock).
//! Nothing to lock (the sign-in screen showing, nobody signed in) is only
//! logged, never recorded as locked.
//! `PERISCOPE_DRY_LOCK=1` says what would be locked instead of locking, for
//! trying it on a computer that mustn't be.

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// How long a dropped viewer has to come back before the computer locks:
/// longer than the viewers' own reconnect tries (2, 4 and 8 seconds apart,
/// each taking a few to connect).
pub const DROP_WAIT: Duration = Duration::from_secs(30);

/// This computer's default, as kept ([load] reads it once; the server's
/// message changes it, see [set_default]).
static DEFAULT: AtomicBool = AtomicBool::new(false);

/// A help session's agent never locks (see the module's words).
pub static HELP: AtomicBool = AtomicBool::new(false);

/// The server ended the session (End Session): leaving on purpose.
static ENDED: AtomicBool = AtomicBool::new(false);

pub fn load() {
    DEFAULT.store(crate::access::Access::load().lock_on_disconnect, Ordering::Relaxed);
}

pub fn default_on() -> bool {
    DEFAULT.load(Ordering::Relaxed)
}

/// The computer's default changed on its page: kept, and used from now on.
pub fn set_default(on: bool, by: &str) {
    let mut access = crate::access::Access::load();
    access.lock_on_disconnect = on;
    if let Err(e) = access.save() {
        logln!("couldn't keep the lock on disconnect setting: {e:#}");
    }
    DEFAULT.store(on, Ordering::Relaxed);
    logln!("{by} turned lock on disconnect {} for this computer", if on { "on" } else { "off" });
}

/// The server ended this session: the viewer left on purpose.
pub fn ended_by_server() {
    ENDED.store(true, Ordering::Relaxed);
}

/// Whether this computer can lock its session at all.
pub fn possible() -> bool {
    !HELP.load(Ordering::Relaxed) && cfg!(any(windows, target_os = "linux"))
}

/// Whether a viewer with [rights] may change it for their session: its
/// owner or an admin (as for Block Keyboard and Mouse), with control.
pub fn may_change(rights: u8) -> bool {
    use crate::joining::rights::{BLOCK, CONTROL};
    possible() && rights & BLOCK != 0 && rights & CONTROL != 0
}

/// Whether this viewer's leaving locks the computer: it has control, and
/// its session's choice ([chosen], when it made one) or the default is on.
pub fn locks_for(rights: u8, chosen: Option<bool>) -> bool {
    possible() && rights & crate::joining::rights::CONTROL != 0 && chosen.unwrap_or_else(default_on)
}

/// The viewer as the stream loop sees it, for [Watch::follow].
pub struct Present<'a> {
    pub who: &'a str,
    /// Its leaving locks the computer ([locks_for]).
    pub locks: bool,
    /// It said it's leaving with Disconnect ("L 1"); its page closing ("L
    /// 2", maybe a reload) gets a drop's wait.
    pub left: bool,
    /// It's in control (Together) and chose not to lock: someone's working
    /// on the computer, so another's leaving doesn't lock it under them.
    pub control: bool,
}

/// Who the computer will lock for, and since when they've been gone.
#[derive(Default)]
pub struct Watch {
    armed: Option<(String, bool)>,
    gone_since: Option<Instant>,
    /// A drop's wait is kept on disk ([Watch::resumed]).
    kept: bool,
}

impl Watch {
    /// The stream loop's: a drop's wait under way when the agent last
    /// stopped (an update, a crash) carries on, rather than being forgotten
    /// with the computer left unlocked; and one starting is kept.
    pub fn resumed() -> Self {
        let mut w = Watch { kept: true, ..Watch::default() };
        if let Some((who, ends)) = kept_wait() {
            let left = ends.saturating_sub(unix_now()).min(DROP_WAIT.as_secs());
            let now = Instant::now();
            logln!("lock on disconnect: {who}'s connection dropped before a restart; locking in {left} s unless they're back");
            w.armed = Some((who, false));
            w.gone_since = Some(now.checked_sub(DROP_WAIT - Duration::from_secs(left)).unwrap_or(now));
        }
        w
    }

    /// Called on every turn of the stream loop with the viewer there now:
    /// who to lock the computer for, once it's time.
    pub fn follow(&mut self, present: Option<Present>, now: Instant) -> Option<(String, &'static str)> {
        let ended = ENDED.swap(false, Ordering::Relaxed);
        if let Some(p) = &present {
            if p.locks {
                self.waiting(None);
                self.armed = Some((p.who.to_owned(), p.left || ended));
                return None;
            }
            // One it doesn't lock for: the same viewer (it turned it off for
            // its session) is let be. Someone else (one who may only watch,
            // taking over) doesn't stand in for the one with control who
            // went: that one's wait goes on, and the computer locks.
            match &self.armed {
                Some((who, _)) if who != p.who && !p.control => {}
                _ => {
                    self.waiting(None);
                    self.armed = None;
                    return None;
                }
            }
        }
        let (who, on_purpose) = self.armed.clone()?;
        if on_purpose || ended {
            self.armed = None;
            self.waiting(None);
            return Some((who, if ended { "ended" } else { "left" }));
        }
        let since = match self.gone_since {
            Some(since) => since,
            None => {
                self.waiting(Some((&who, now)));
                now
            }
        };
        if now.duration_since(since) >= DROP_WAIT {
            self.armed = None;
            self.waiting(None);
            return Some((who, "dropped"));
        }
        None
    }

    /// The drop's wait starting (who, when) or over, kept if [Watch::kept].
    fn waiting(&mut self, from: Option<(&str, Instant)>) {
        let was = self.gone_since.is_some();
        self.gone_since = from.map(|(_, at)| at);
        if self.kept {
            match from {
                Some((who, _)) => keep_wait(Some((who, unix_now() + DROP_WAIT.as_secs()))),
                None if was => keep_wait(None),
                None => {}
            }
        }
    }
}

fn unix_now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// Where a drop's wait is kept while it runs.
fn wait_file() -> std::path::PathBuf {
    crate::access::dir().join("lock-wait.json")
}

/// Keeps who the computer will lock for and when (seconds since 1970), or
/// that it won't.
fn keep_wait(wait: Option<(&str, u64)>) {
    let file = wait_file();
    let result = match wait {
        Some((who, ends)) => std::fs::write(&file, serde_json::json!({ "who": who, "ends": ends }).to_string()),
        None => std::fs::remove_file(&file).or_else(|e| if e.kind() == std::io::ErrorKind::NotFound { Ok(()) } else { Err(e) }),
    };
    if let Err(e) = result {
        logln!("lock on disconnect: couldn't keep the drop's wait: {e}");
    }
}

fn kept_wait() -> Option<(String, u64)> {
    let v: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(wait_file()).ok()?).ok()?;
    Some((v["who"].as_str()?.to_owned(), v["ends"].as_u64()?))
}

/// For the server's Activity: locked as whom left, and how ("left",
/// "dropped", "ended"), or that it couldn't be.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Told {
    pub by: String,
    pub how: &'static str,
    pub dry_run: bool,
    pub error: Option<String>,
}

static FOR_SERVER: Mutex<Vec<Told>> = Mutex::new(Vec::new());

/// What's waiting for the server, taken.
pub fn for_server() -> Vec<Told> {
    std::mem::take(&mut *FOR_SERVER.lock().unwrap())
}

fn tell_server(told: Told) {
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 20 {
        q.remove(0);
    }
    q.push(told);
}

/// Only says what would be locked (PERISCOPE_DRY_LOCK=1).
pub fn dry_run() -> bool {
    std::env::var("PERISCOPE_DRY_LOCK").is_ok_and(|v| v == "1")
}

/// What locking came to, when it didn't fail.
#[derive(Debug, PartialEq, Eq)]
pub enum Locked {
    /// Locked (or found locked already).
    Yes,
    /// Nothing to lock, and why (the sign-in screen showing): not a lock,
    /// so not recorded as one.
    Nothing(&'static str),
}

/// Locks the computer's session now, as [who] left ([how]), on a thread of
/// its own (it runs a program); the server is told when it locked or
/// couldn't, not when there was nothing to lock.
pub fn lock(who: String, how: &'static str) {
    std::thread::spawn(move || {
        let dry = dry_run();
        let result = if dry {
            logln!("lock on disconnect: dry run, would lock {} now ({who} {how})", what());
            match nothing_to_lock() {
                Some(why) => Ok(Locked::Nothing(why)),
                None => Ok(Locked::Yes),
            }
        } else {
            logln!("lock on disconnect: {who} {how}, locking the computer");
            lock_now()
        };
        let error = match result {
            Ok(Locked::Yes) => None,
            Ok(Locked::Nothing(why)) => {
                logln!("lock on disconnect: nothing to lock ({why})");
                return;
            }
            Err(e) => {
                logln!("lock on disconnect: couldn't lock: {e:#}");
                Some(format!("{e:#}"))
            }
        };
        tell_server(Told { by: who, how, dry_run: dry, error });
        crate::serve::ring();
    });
}

/// Locks the computer's session now and waits for it (Privacy Mode, which
/// takes its page away only once it's locked); a dry run only says so.
pub fn lock_here() -> anyhow::Result<Locked> {
    if dry_run() {
        logln!("dry run: would lock {} now", what());
        return Ok(nothing_to_lock().map_or(Locked::Yes, Locked::Nothing));
    }
    lock_now()
}

/// The session a lock here is for (see the module's words).
#[cfg(target_os = "linux")]
fn target() -> Option<crate::hostd::Session> {
    // SAFETY: geteuid has no preconditions.
    if unsafe { libc::geteuid() } == 0 { crate::hostd::active_session() } else { crate::hostd::session("auto") }
}

/// Why there's nothing to lock, if there isn't.
#[cfg(target_os = "linux")]
fn nothing_to_lock() -> Option<&'static str> {
    match target() {
        None => Some("no session is signed in"),
        Some(s) if s.is_greeter() => Some("the sign-in screen is showing"),
        Some(_) => None,
    }
}

#[cfg(not(target_os = "linux"))]
fn nothing_to_lock() -> Option<&'static str> {
    None
}

/// What a lock here locks, for the log.
fn what() -> String {
    #[cfg(target_os = "linux")]
    {
        match target() {
            Some(s) => format!("session {} ({}, {}, {})", s.id, s.user, s.class, s.kind),
            None => "no session (none signed in)".to_owned(),
        }
    }
    #[cfg(not(target_os = "linux"))]
    {
        "the signed-in session".to_owned()
    }
}

#[cfg(target_os = "linux")]
fn lock_now() -> anyhow::Result<Locked> {
    lock_with(
        target(),
        |id| {
            let out = std::process::Command::new("loginctl").args(["lock-session", id]).output()?;
            anyhow::ensure!(out.status.success(), "loginctl: {}", String::from_utf8_lossy(&out.stderr).trim());
            Ok(())
        },
        |id| crate::hostd::session(id).is_some_and(|s| s.locked),
        Duration::from_millis(500),
    )
}

/// Locks [session] with [run], then believes it only once [locked] says so,
/// asking [LOCK_CHECKS] times, [step] apart.
#[cfg(target_os = "linux")]
fn lock_with(
    session: Option<crate::hostd::Session>,
    run: impl Fn(&str) -> anyhow::Result<()>,
    locked: impl Fn(&str) -> bool,
    step: Duration,
) -> anyhow::Result<Locked> {
    let Some(session) = session else { return Ok(Locked::Nothing("no session is signed in")) };
    if session.is_greeter() {
        return Ok(Locked::Nothing("the sign-in screen is showing"));
    }
    run(&session.id)?;
    // Said to have worked: only true once the session says it's locked
    // (a screen locker takes a moment to say so).
    for _ in 0..LOCK_CHECKS {
        std::thread::sleep(step);
        if locked(&session.id) {
            return Ok(Locked::Yes);
        }
    }
    anyhow::bail!("{}", not_locked(&session.kind))
}

/// How many times the session's LockedHint is read after locking, [step]
/// apart (half a second each, so 3 seconds in all).
#[cfg(target_os = "linux")]
const LOCK_CHECKS: u32 = 6;

/// Why a session asked to lock didn't, by its kind.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn not_locked(kind: &str) -> String {
    if kind == "tty" {
        "it's a text console session, which has no lock screen".to_owned()
    } else {
        "the session didn't lock: no screen locker answered".to_owned()
    }
}

#[cfg(windows)]
fn lock_now() -> anyhow::Result<Locked> {
    crate::win::lock::lock_session()
}

#[cfg(not(any(windows, target_os = "linux")))]
fn lock_now() -> anyhow::Result<Locked> {
    anyhow::bail!("this system can't be locked from here")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn here<'a>(who: &'a str, locks: bool, left: bool) -> Option<Present<'a>> {
        Some(Present { who, locks, left, control: false })
    }

    #[test]
    fn leaving_on_purpose_locks_at_once_and_a_drop_after_the_wait() {
        let t = Instant::now();
        let mut w = Watch::default();
        // Disconnect: at once.
        assert_eq!(w.follow(here("Jay", true, false), t), None);
        assert_eq!(w.follow(here("Jay", true, true), t), None);
        assert_eq!(w.follow(None, t), Some(("Jay".into(), "left")));
        assert_eq!(w.follow(None, t + DROP_WAIT * 2), None, "once");
        // A drop: not before the wait, then once.
        w.follow(here("Jay", true, false), t);
        assert_eq!(w.follow(None, t), None);
        assert_eq!(w.follow(None, t + DROP_WAIT - Duration::from_secs(1)), None);
        assert_eq!(w.follow(None, t + DROP_WAIT), Some(("Jay".into(), "dropped")));
        assert_eq!(w.follow(None, t + DROP_WAIT * 3), None);
    }

    #[test]
    fn coming_back_in_time_or_a_viewer_it_does_not_lock_for_never_locks() {
        let t = Instant::now();
        let mut w = Watch::default();
        w.follow(here("Jay", true, false), t);
        w.follow(None, t);
        // Back within the wait: nothing, and the wait starts again later.
        w.follow(here("Jay", true, false), t + Duration::from_secs(20));
        assert_eq!(w.follow(None, t + Duration::from_secs(25)), None);
        assert_eq!(w.follow(None, t + Duration::from_secs(50)), None);
        // Turned off for the session (or watch-only, or a help session).
        w.follow(here("Jay", false, false), t);
        assert_eq!(w.follow(None, t), None);
        assert_eq!(w.follow(None, t + DROP_WAIT * 2), None);
        // The same viewer turning it off for its session: nothing.
        w.follow(here("Jay", true, false), t);
        w.follow(here("Jay", false, false), t);
        assert_eq!(w.follow(None, t + DROP_WAIT * 2), None);
    }

    #[test]
    fn someone_who_only_watches_taking_over_does_not_stand_in_for_the_controller() {
        let t = Instant::now();
        let mut w = Watch::default();
        // Jay (with control) drops; Ann, who may only watch, comes in
        // within the wait: Jay's wait goes on, and the computer locks.
        w.follow(here("Jay", true, false), t);
        assert_eq!(w.follow(None, t), None);
        assert_eq!(w.follow(here("Ann", false, false), t + Duration::from_secs(10)), None);
        assert_eq!(w.follow(here("Ann", false, false), t + DROP_WAIT), Some(("Jay".into(), "dropped")));
        assert_eq!(w.follow(here("Ann", false, false), t + DROP_WAIT * 2), None, "once");
        // Taken over straight from Jay: the same.
        w.follow(here("Jay", true, false), t);
        assert_eq!(w.follow(here("Ann", false, false), t), None);
        assert_eq!(w.follow(here("Ann", false, false), t + DROP_WAIT), Some(("Jay".into(), "dropped")));
        // Jay back within the wait: nothing.
        w.follow(here("Jay", true, false), t);
        w.follow(None, t);
        w.follow(here("Ann", false, false), t + Duration::from_secs(5));
        w.follow(here("Jay", true, false), t + Duration::from_secs(10));
        assert_eq!(w.follow(None, t + Duration::from_secs(11)), None);
        assert_eq!(w.follow(None, t + Duration::from_secs(39)), None);
    }

    #[test]
    fn someone_in_control_who_chose_not_to_lock_stands_in() {
        // Together: Jay (it locks for him) leaves while Ann, in control
        // and with it off for her session, works on: no lock under her.
        let t = Instant::now();
        let mut w = Watch::default();
        w.follow(here("Jay", true, false), t);
        let ann = Some(Present { who: "Ann", locks: false, left: false, control: true });
        assert_eq!(w.follow(ann, t), None);
        assert_eq!(w.follow(Some(Present { who: "Ann", locks: false, left: false, control: true }), t + DROP_WAIT * 2), None);
    }

    #[test]
    fn end_session_from_the_server_is_leaving_on_purpose() {
        let t = Instant::now();
        let mut w = Watch::default();
        w.follow(here("Jay", true, false), t);
        ended_by_server();
        assert_eq!(w.follow(None, t), Some(("Jay".into(), "ended")));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn locked_only_when_the_session_says_so_and_nothing_at_the_sign_in_screen() {
        use crate::hostd::Session;
        let session = |kind: &str, class: &str| Some(Session { id: "4".into(), kind: kind.into(), class: class.into(), ..Session::default() });
        let fine = |_: &str| Ok(());
        let step = Duration::from_millis(1);
        // loginctl said yes, the session locked: locked.
        assert_eq!(lock_with(session("wayland", "user"), fine, |id| id == "4", step).unwrap(), Locked::Yes);
        // loginctl said yes and nothing locked (a text console, no locker).
        let e = lock_with(session("tty", "user"), fine, |_| false, step).unwrap_err();
        assert_eq!(e.to_string(), "it's a text console session, which has no lock screen");
        let e = lock_with(session("x11", "user"), fine, |_| false, step).unwrap_err();
        assert_eq!(e.to_string(), "the session didn't lock: no screen locker answered");
        // Nothing to lock: never run, never "locked".
        let never = |_: &str| -> anyhow::Result<()> { panic!("nothing should be locked") };
        assert_eq!(lock_with(session("x11", "greeter"), never, |_| true, step).unwrap(), Locked::Nothing("the sign-in screen is showing"));
        assert_eq!(lock_with(None, never, |_| true, step).unwrap(), Locked::Nothing("no session is signed in"));
        // loginctl itself failing.
        assert!(lock_with(session("wayland", "user"), |_| anyhow::bail!("loginctl: no"), |_| true, step).is_err());
    }

    #[test]
    fn only_with_control_and_as_chosen() {
        use crate::joining::rights::{ALL, BLOCK, CONTROL, FILES};
        DEFAULT.store(false, Ordering::Relaxed);
        assert!(!locks_for(ALL, None));
        assert!(locks_for(ALL, Some(true)));
        DEFAULT.store(true, Ordering::Relaxed);
        assert!(locks_for(CONTROL, None));
        assert!(!locks_for(CONTROL, Some(false)));
        // Watch-only never.
        assert!(!locks_for(FILES, Some(true)));
        // Changing it is the owner's or an admin's.
        assert!(may_change(CONTROL | BLOCK));
        assert!(!may_change(ALL));
        assert!(!may_change(BLOCK));
        DEFAULT.store(false, Ordering::Relaxed);
    }
}
