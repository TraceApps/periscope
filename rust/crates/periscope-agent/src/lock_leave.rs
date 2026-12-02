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
//! Linux: `loginctl lock-session` for the session in front on seat0 (the
//! one the agent shows), as the service and as the person alike. Windows:
//! LockWorkStation in the signed-in person's session (see win::lock).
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
    /// It said it's leaving ("L 1").
    pub left: bool,
}

/// Who the computer will lock for, and since when they've been gone.
#[derive(Default)]
pub struct Watch {
    armed: Option<(String, bool)>,
    gone_since: Option<Instant>,
}

impl Watch {
    /// Called on every turn of the stream loop with the viewer there now:
    /// who to lock the computer for, once it's time.
    pub fn follow(&mut self, present: Option<Present>, now: Instant) -> Option<(String, &'static str)> {
        let ended = ENDED.swap(false, Ordering::Relaxed);
        match present {
            Some(p) => {
                self.gone_since = None;
                self.armed = p.locks.then(|| (p.who.to_owned(), p.left || ended));
                None
            }
            None => {
                let (who, on_purpose) = self.armed.clone()?;
                if on_purpose || ended {
                    self.armed = None;
                    return Some((who, if ended { "ended" } else { "left" }));
                }
                let since = *self.gone_since.get_or_insert(now);
                if now.duration_since(since) >= DROP_WAIT {
                    self.armed = None;
                    self.gone_since = None;
                    return Some((who, "dropped"));
                }
                None
            }
        }
    }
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

/// Locks the computer's session now, as [who] left ([how]), on a thread of
/// its own (it runs a program); the server is told either way.
pub fn lock(who: String, how: &'static str) {
    std::thread::spawn(move || {
        let dry = dry_run();
        let result = if dry {
            logln!("lock on disconnect: dry run, would lock {} now ({who} {how})", what());
            Ok(())
        } else {
            logln!("lock on disconnect: {who} {how}, locking the computer");
            lock_now()
        };
        if let Err(e) = &result {
            logln!("lock on disconnect: couldn't lock: {e:#}");
        }
        tell_server(Told { by: who, how, dry_run: dry, error: result.err().map(|e| format!("{e:#}")) });
        crate::serve::ring();
    });
}

/// What a lock here locks, for the log.
fn what() -> String {
    #[cfg(target_os = "linux")]
    {
        match crate::hostd::active_session() {
            Some(s) => format!("session {} ({}, {})", s.id, s.user, s.class),
            None => "no session (none active on seat0)".to_owned(),
        }
    }
    #[cfg(not(target_os = "linux"))]
    {
        "the signed-in session".to_owned()
    }
}

#[cfg(target_os = "linux")]
fn lock_now() -> anyhow::Result<()> {
    let session = crate::hostd::active_session().ok_or_else(|| anyhow::anyhow!("no session is active on seat0"))?;
    // At the sign-in screen there's nothing to lock.
    if session.class == "greeter" {
        return Ok(());
    }
    let out = std::process::Command::new("loginctl").args(["lock-session", &session.id]).output()?;
    anyhow::ensure!(out.status.success(), "loginctl: {}", String::from_utf8_lossy(&out.stderr).trim());
    Ok(())
}

#[cfg(windows)]
fn lock_now() -> anyhow::Result<()> {
    crate::win::lock::lock_session()
}

#[cfg(not(any(windows, target_os = "linux")))]
fn lock_now() -> anyhow::Result<()> {
    anyhow::bail!("this system can't be locked from here")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn here<'a>(who: &'a str, locks: bool, left: bool) -> Option<Present<'a>> {
        Some(Present { who, locks, left })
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
        // Someone else takes over who doesn't lock it: nothing for Jay.
        w.follow(here("Jay", true, false), t);
        w.follow(here("Ann", false, true), t);
        assert_eq!(w.follow(None, t), None);
    }

    #[test]
    fn end_session_from_the_server_is_leaving_on_purpose() {
        let t = Instant::now();
        let mut w = Watch::default();
        w.follow(here("Jay", true, false), t);
        ended_by_server();
        assert_eq!(w.follow(None, t), Some(("Jay".into(), "ended")));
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
