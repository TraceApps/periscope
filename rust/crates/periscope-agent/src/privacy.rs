//! Privacy Mode ("K 1"): for working on someone's computer without them,
//! or anyone walking past, seeing what's done. While it's on, every monitor
//! at the computer shows a page saying who's working on it (stage/page.rs),
//! left out of the capture, so the viewer sees the desktop as always; the
//! keyboard and mouse there are held (Block Keyboard and Mouse's way, on
//! the input thread, see win/input.rs) and so is the sound in the room
//! (win/privacy_sound.rs), while the viewer still hears it.
//!
//! Ctrl+Alt+Del at the computer always ends it, at once, and locks. When it
//! ends because the viewer leaves, its connection doesn't come back, or
//! the agent stops, the computer is locked first, then the page goes and
//! the keyboard, mouse and sound come back, so whoever sits down finds
//! nothing the viewer left open. Turned off from the viewer, it ends
//! without locking: they're still there, working, and chose to be seen.
//!
//! What it changed that outlives the agent (the speakers muted) is written
//! down while it's on ([MARKER]); the service puts it back and locks when
//! its worker ends while it was on, and so does the next start of the agent
//! if nothing did (a crash, the power going).
//!
//! Only for a viewer who owns the computer or is an admin (rights::PRIVACY,
//! from the server), only where this computer can: Windows 10 2004 and
//! later (the page is left out of the capture), with the agent as the
//! service (holding input, and the page over the sign-in screen and UAC).

use std::sync::Mutex;

use crate::joining::rights;

/// Why it can't be turned on here, by the platform: a word each viewer
/// says in its own words (About::privacy_why), or None when it can.
pub fn platform_why() -> Option<&'static str> {
    #[cfg(windows)]
    {
        if !crate::stage::excluded_from_capture() {
            return Some("windows");
        }
        if !crate::win::paths::service_mode() {
            return Some("service");
        }
        if !crate::stage::possible() {
            return Some("layer");
        }
        None
    }
    #[cfg(target_os = "linux")]
    {
        Some("linux")
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        Some("other")
    }
}

/// Why this viewer ([have] rights) can't turn it on here, or None.
pub fn why_not(have: u8) -> Option<&'static str> {
    if let Some(why) = platform_why() {
        return Some(why);
    }
    if have & rights::PRIVACY != 0 && have & rights::CONTROL != 0 {
        return None;
    }
    Some(if have & rights::PRIVACY_OFF != 0 { "off" } else { "rights" })
}

/// The same, in English: what an agent says in its log, and with the word
/// to a viewer that doesn't know it.
pub fn words(why: &str) -> &'static str {
    match why {
        "windows" => "Privacy Mode needs Windows 10 (version 2004) or later.",
        "service" => "Privacy Mode needs Periscope Agent installed for everyone (as a service).",
        "linux" => "Privacy Mode isn't available on Linux yet: X11 can't leave a window out of the picture.",
        "off" => "An admin turned off Privacy Mode on this server.",
        "rights" => "Only the computer's owner or an admin can use Privacy Mode.",
        "layer" => "Privacy Mode couldn't cover this computer's screens.",
        "input" => "Privacy Mode couldn't hold this computer's keyboard and mouse.",
        "control" => "Only whoever's in control can turn on Privacy Mode.",
        _ => "Privacy Mode isn't available on this computer.",
    }
}

/// What the input thread says of holding the keyboard and mouse for it.
#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Held {
    On,
    Off,
    /// Couldn't be held, and why (for the log).
    Refused(String),
    /// Taken back at the computer: Ctrl+Alt+Del.
    TakenBack,
    /// The input thread ended (the capture started again): held again on
    /// the next one.
    Ended,
}

static SAID: Mutex<Vec<Held>> = Mutex::new(Vec::new());

/// Said by the platform's input thread.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn said(held: Held) {
    SAID.lock().unwrap().push(held);
    crate::serve::ring();
}

/// What the input thread said since last asked, in order.
pub fn take() -> Vec<Held> {
    std::mem::take(&mut *SAID.lock().unwrap())
}

/// For the server's Activity: on or ended, by whom, and how ("viewer",
/// "computer": Ctrl+Alt+Del there, "left", "dropped", "ended": the agent
/// stopped).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Told {
    pub on: bool,
    pub by: String,
    pub how: &'static str,
}

static FOR_SERVER: Mutex<Vec<Told>> = Mutex::new(Vec::new());

pub fn tell_server(told: Told) {
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 20 {
        q.remove(0);
    }
    q.push(told);
}

pub fn for_server() -> Vec<Told> {
    std::mem::take(&mut *FOR_SERVER.lock().unwrap())
}

/// Written while it's on: who turned it on, and the speakers muted for it
/// with whether each was muted before ("muted": [[id, was], ...]).
const MARKER: &str = "privacy.json";
/// Left by the service once it put things back for a worker that ended,
/// for the next worker to tell the server.
const ENDED: &str = "privacy-ended.json";

fn marker() -> std::path::PathBuf {
    crate::access::dir().join(MARKER)
}

fn ended_note() -> std::path::PathBuf {
    crate::access::dir().join(ENDED)
}

/// The marker as kept.
#[derive(Debug, Default, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct Kept {
    pub who: String,
    pub since: u64,
    /// Each output muted for it, by its id, and whether it was muted before.
    pub muted: Vec<(String, bool)>,
}

pub fn keep(k: &Kept) {
    if let Err(e) = std::fs::write(marker(), serde_json::to_string(k).unwrap_or_default()) {
        logln!("privacy mode: couldn't write down what it changed: {e}");
    }
}

fn kept() -> Option<Kept> {
    serde_json::from_str(&std::fs::read_to_string(marker()).ok()?).ok()
}

fn forget() {
    let _ = std::fs::remove_file(marker());
}

/// The sound in the room held (the speakers muted, the viewer still hearing
/// it), or let go; [Kept::muted] says what was muted.
fn hold_sound(on: bool, kept: &std::sync::Arc<Mutex<Kept>>) {
    #[cfg(windows)]
    {
        if on {
            crate::win::privacy_sound::hold(kept);
        } else {
            crate::win::privacy_sound::release(kept);
        }
    }
    #[cfg(not(windows))]
    {
        let _ = (on, kept);
    }
}

/// What it holds while on: who, and what it changed.
pub struct Private {
    pub who: String,
    pub kept: std::sync::Arc<Mutex<Kept>>,
}

/// Turned on for [who]: written down first, then the page shown and the
/// sound held (the keyboard and mouse are the input thread's, asked for by
/// the stream loop).
pub fn begin(who: &str) -> Private {
    let k = Kept { who: who.to_owned(), since: crate::access::now(), muted: Vec::new() };
    keep(&k);
    let kept = std::sync::Arc::new(Mutex::new(k));
    crate::stage::privacy_page().set(Some(who.to_owned()));
    hold_sound(true, &kept);
    logln!("privacy mode: on for {who}");
    Private { who: who.to_owned(), kept }
}

/// Ended: locked first when [lock] (the page stays over the screen until
/// Windows shows the lock screen), then the page gone, the sound back, and
/// nothing left written down.
pub fn finish(p: Private, lock: bool, how: &str) {
    if lock {
        lock_first(&p.who, how);
    }
    crate::stage::privacy_page().set(None);
    hold_sound(false, &p.kept);
    forget();
    logln!("privacy mode: off ({how})");
}

/// Locks the computer and waits (a few seconds at most) for its lock
/// screen to have the input, so the page goes only once it's covered.
fn lock_first(who: &str, how: &str) {
    match crate::lock_leave::lock_here() {
        Ok(crate::lock_leave::Locked::Yes) => logln!("privacy mode: locked the computer ({who}, {how})"),
        Ok(crate::lock_leave::Locked::Nothing(why)) => logln!("privacy mode: nothing to lock ({why})"),
        Err(e) => logln!("privacy mode: couldn't lock the computer: {e:#}"),
    }
    #[cfg(windows)]
    {
        if !crate::lock_leave::dry_run() {
            // Windows 11's lock screen is on the person's own desktop:
            // the session says when it's locked.
            let until = std::time::Instant::now() + std::time::Duration::from_secs(4);
            while std::time::Instant::now() < until && crate::win::desktop::console_locked() == Some(false) {
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            // The lock screen's first frames.
            std::thread::sleep(std::time::Duration::from_millis(600));
        }
    }
}

/// Put back what a Privacy Mode left on when its agent stopped (a crash, the
/// service stopped, the power going): the sound, then locked. Run by the
/// service as its worker ends ([service]: the server is told by the next
/// worker), and by the agent as it starts. True when there was one.
pub fn recover(service: bool) -> bool {
    let Some(k) = kept() else {
        if !service && let Ok(text) = std::fs::read_to_string(ended_note()) {
            let _ = std::fs::remove_file(ended_note());
            let who = serde_json::from_str::<Kept>(&text).map(|k| k.who).unwrap_or_default();
            tell_server(Told { on: false, by: if who.is_empty() { "A viewer".into() } else { who }, how: "ended" });
        }
        return false;
    };
    logln!("privacy mode: was on for {} when the agent stopped; putting things back and locking", k.who);
    let who = k.who.clone();
    let kept = std::sync::Arc::new(Mutex::new(k.clone()));
    match crate::lock_leave::lock_here() {
        Ok(_) => {}
        Err(e) => logln!("privacy mode: couldn't lock the computer: {e:#}"),
    }
    hold_sound(false, &kept);
    forget();
    if service {
        let _ = std::fs::write(ended_note(), serde_json::to_string(&k).unwrap_or_default());
    } else {
        tell_server(Told { on: false, by: if who.is_empty() { "A viewer".into() } else { who }, how: "ended" });
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn who_may_and_why_not() {
        let owner = rights::ALL | rights::BLOCK | rights::PRIVACY;
        match platform_why() {
            // Linux, and Windows in a test (not the service): the platform's word first.
            Some(why) => {
                assert_eq!(why_not(owner), Some(why));
                assert_ne!(words(why), words("nope"));
            }
            None => {
                assert_eq!(why_not(owner), None);
                assert_eq!(why_not(rights::ALL | rights::PRIVACY_OFF), Some("off"));
                assert_eq!(why_not(rights::ALL), Some("rights"));
                assert_eq!(why_not(rights::PRIVACY), Some("rights"), "watching only");
            }
        }
        for w in ["windows", "service", "linux", "off", "rights", "layer", "input", "other"] {
            assert!(words(w).ends_with('.') && !words(w).contains('\u{2014}'), "{w}");
        }
    }

    #[test]
    fn what_it_changed_is_kept_and_read_back() {
        let k = Kept { who: "Jodie".into(), since: 5, muted: vec![("{0.0.0.00000000}.{abc}".into(), false)] };
        let text = serde_json::to_string(&k).unwrap();
        assert_eq!(serde_json::from_str::<Kept>(&text).unwrap(), k);
        assert_eq!(serde_json::from_str::<Kept>("{}").unwrap(), Kept::default());
    }

    #[test]
    fn what_the_input_thread_says_is_passed_on_in_order() {
        take();
        said(Held::On);
        said(Held::TakenBack);
        assert_eq!(take(), vec![Held::On, Held::TakenBack]);
        assert!(take().is_empty());
    }
}
