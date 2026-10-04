//! Detailed logging, for working out what went wrong: each second's numbers
//! (frames captured and sent, encoding, input, sound, the network) beside
//! what's always logged. Off unless asked for, from the computer's settings
//! page or its page on the server, and then for an hour (it goes off by
//! itself: detailed logs grow fast and name people and addresses) or kept
//! on until turned off, which lasts through restarts and updates (a file
//! in the agent's settings folder says so). AGENT_DEBUG=1 in the agent's
//! environment keeps it on too, for testing.
//!
//! The log itself is the journal's on Linux (the agent runs as a service,
//! and the journal keeps itself to its own size limits), and a file on
//! Windows kept to the last [LOG_KEPT] bytes (two files of half that, see
//! [rotate]); [logs] reads it back for the settings page and the server.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Once, OnceLock};

use crate::access::now;

/// How long detailed logging stays on when it's turned on for a while.
pub const FOR_MINUTES: u64 = 60;

/// Minutes said to a server while it's kept on (a server from before Keep
/// On reads it as on for a day).
pub const KEPT_MINUTES: u64 = 24 * 60;

/// Until when it's on (seconds since 1970), or 0.
static UNTIL: AtomicU64 = AtomicU64::new(0);

/// Kept on until turned off.
static KEEP: AtomicBool = AtomicBool::new(false);
static KEEP_READ: Once = Once::new();

/// Whether to log in detail now.
pub fn on() -> bool {
    from_environment() || kept() || UNTIL.load(Ordering::Relaxed) > now()
}

/// Whether AGENT_DEBUG=1 is set, for testing.
pub fn from_environment() -> bool {
    static ENV: OnceLock<bool> = OnceLock::new();
    *ENV.get_or_init(|| std::env::var_os("AGENT_DEBUG").is_some())
}

/// The file that says it's kept on, so it's on again after a restart.
fn keep_file() -> PathBuf {
    crate::access::dir().join("detailed-logging")
}

/// Whether it's kept on until turned off (read from its file the first
/// time, so a restart or an update keeps it).
pub fn kept() -> bool {
    KEEP_READ.call_once(|| {
        if keep_file().exists() {
            KEEP.store(true, Ordering::Relaxed);
            eprintln!("detailed logging on until turned off (version {})", env!("CARGO_PKG_VERSION"));
        }
    });
    KEEP.load(Ordering::Relaxed)
}

/// Minutes left of detailed logging for a while (0 when it's off or kept
/// on); AGENT_DEBUG's has no end, and isn't counted.
pub fn minutes_left() -> u64 {
    if kept() {
        return 0;
    }
    UNTIL.load(Ordering::Relaxed).saturating_sub(now()).div_ceil(60)
}

/// What's said to the server: the minutes left, [KEPT_MINUTES] while it's
/// kept on, and whether it is.
pub fn state() -> (u64, bool) {
    if kept() { (KEPT_MINUTES, true) } else { (minutes_left(), false) }
}

/// Detailed logging on for [minutes] (at most a day), or off with 0. Either
/// way it's no longer kept on.
pub fn set(minutes: u64) {
    let minutes = minutes.min(24 * 60);
    let was = kept() || minutes_left() > 0;
    keep_off();
    UNTIL.store(if minutes == 0 { 0 } else { now() + minutes * 60 }, Ordering::Relaxed);
    if minutes == 0 && was {
        eprintln!("detailed logging off");
    } else if minutes > 0 {
        eprintln!("detailed logging on for {minutes} min (version {})", env!("CARGO_PKG_VERSION"));
    }
}

/// Detailed logging on until turned off, through restarts and updates.
pub fn keep() {
    let was = kept();
    KEEP.store(true, Ordering::Relaxed);
    UNTIL.store(0, Ordering::Relaxed);
    let file = keep_file();
    let _ = std::fs::create_dir_all(file.parent().unwrap_or(&file));
    if let Err(e) = std::fs::write(&file, b"on\n") {
        eprintln!("couldn't keep detailed logging on after a restart: {e}");
    }
    if !was {
        eprintln!("detailed logging on until turned off (version {})", env!("CARGO_PKG_VERSION"));
    }
}

fn keep_off() {
    if kept() {
        KEEP.store(false, Ordering::Relaxed);
        let _ = std::fs::remove_file(keep_file());
    }
}

/// How much of the log a file-kept log holds: two files of half this each,
/// the one being written and the one before.
#[cfg_attr(not(windows), allow(dead_code))]
pub const LOG_KEPT: u64 = 10 << 20;

/// The log before [path]'s, moved aside when it filled (agent.log.1).
#[cfg_attr(not(windows), allow(dead_code))]
pub fn previous(path: &Path) -> PathBuf {
    let mut name = path.file_name().unwrap_or_default().to_owned();
    name.push(".1");
    path.with_file_name(name)
}

/// Moves the log at [path] aside (over the one before it) once it's past
/// half of [kept], so the two of them hold at most [kept] bytes; true when
/// it did, and a new file is to be started.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn rotate(path: &Path, kept: u64) -> bool {
    match std::fs::metadata(path) {
        Ok(meta) if meta.len() > kept / 2 => std::fs::rename(path, previous(path)).is_ok(),
        _ => false,
    }
}

/// A file-kept log read back: the one before, then the one being written;
/// None when there's neither, or both are empty.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn read_rotated(path: &Path) -> Option<String> {
    let read = |p: &Path| std::fs::read(p).map(|b| String::from_utf8_lossy(&b).into_owned()).unwrap_or_default();
    let text = read(&previous(path)) + &read(path);
    (!text.is_empty()).then_some(text)
}

/// The agent's recent log, newest last: what the journal (or its file) has
/// of it, up to [MOST] bytes. A help session's agent isn't a service, and
/// has none kept.
pub fn logs() -> String {
    const MOST: usize = 2 << 20;
    match crate::service::logs() {
        Some(text) => newest(&text, MOST).to_owned(),
        None => "No log is kept for this agent (it isn't running as a service).\n".to_owned(),
    }
}

/// The last [most] bytes of [text], from a character's start.
fn newest(text: &str, most: usize) -> &str {
    let start = text.len().saturating_sub(most);
    let start = (start..text.len()).find(|i| text.is_char_boundary(*i)).unwrap_or(text.len());
    &text[start..]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("periscope-agent-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn a_full_log_is_moved_aside_and_read_back_with_the_one_before() {
        let dir = temp("rotate");
        let log = dir.join("agent.log");
        assert_eq!(previous(&log), dir.join("agent.log.1"));
        // Nothing yet: nothing to move, nothing to read.
        assert!(!rotate(&log, 100));
        assert_eq!(read_rotated(&log), None);
        // Under half: stays.
        std::fs::write(&log, "a".repeat(50)).unwrap();
        assert!(!rotate(&log, 100));
        // Past half: moved aside, and a new one starts.
        std::fs::write(&log, "first\n".repeat(10)).unwrap();
        assert!(rotate(&log, 100));
        assert!(!log.exists());
        std::fs::write(&log, "second\n").unwrap();
        let text = read_rotated(&log).unwrap();
        assert!(text.starts_with("first\n") && text.ends_with("second\n"));
        // Again: the one before is replaced, so two files at most.
        std::fs::write(&log, "second\n".repeat(10)).unwrap();
        assert!(rotate(&log, 100));
        std::fs::write(&log, "third\n").unwrap();
        let text = read_rotated(&log).unwrap();
        assert!(!text.contains("first") && text.starts_with("second\n") && text.ends_with("third\n"));
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 2);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_newest_part_starts_at_a_character() {
        assert_eq!(newest("abcdef", 3), "def");
        assert_eq!(newest("ab", 10), "ab");
        // "é" is two bytes: never cut in half.
        assert_eq!(newest("aéb", 2), "b");
    }

    #[test]
    fn kept_on_lasts_through_a_restart_and_goes_with_a_time_or_off() {
        // One test for the process-wide state (tests run in parallel).
        let dir = temp("keep");
        // SAFETY: only this test reads the variable.
        unsafe { std::env::set_var("PERISCOPE_AGENT_DIR", &dir) };
        assert!(!kept());
        keep();
        assert!(kept() && on());
        assert!(dir.join("detailed-logging").exists());
        assert_eq!(state(), (KEPT_MINUTES, true));
        assert_eq!(minutes_left(), 0);
        // A time instead: not kept any more, and on for that long.
        set(FOR_MINUTES);
        assert!(!kept() && on());
        assert!(!dir.join("detailed-logging").exists());
        assert_eq!(state(), (FOR_MINUTES, false));
        // Kept again, then off.
        keep();
        set(0);
        assert!(!kept());
        assert_eq!(state(), (0, false));
        assert!(!dir.join("detailed-logging").exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
