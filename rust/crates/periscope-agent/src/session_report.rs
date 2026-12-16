//! A help session's part of its Session Report (the server's
//! help_report.rs): what only this computer sees, kept as it happens and
//! sent to the helper's server as the session ends. The chat (both sides,
//! by name), the person's answer each time someone asked to come in, files
//! either way (and how each ended), the clipboard counted (never what was
//! on it), and Draw (once for each person). The transcript keeps up to
//! [MOST_TRANSCRIPT] and says when it was cut.
//!
//! And the session's log: every line the agent writes, kept to
//! crate::logs::MOST (its start and newest lines, as the service's logs),
//! in a file of its own in the temporary folder
//! (periscope-help-<date>-<time>.log), also sent with the report. A crash
//! sends nothing; the file stays where it was written.
//!
//! Only in a help session ([start]); an agent that serves keeps none of it.

use std::io::Write as _;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use serde_json::{Value, json};

/// What the person being helped is told (the app's helpReportNotice, and
/// the help page's).
pub const NOTICE: &str = "A report of this session, with the chat, goes to the helper's server.";

/// The most of the transcript kept and sent (the server's cap too).
pub const MOST_TRANSCRIPT: usize = 1 << 20;

static ON: AtomicBool = AtomicBool::new(false);
static SENT: AtomicBool = AtomicBool::new(false);
static RECORD: Mutex<Record> = Mutex::new(Record::new());
static LOG: Mutex<Log> = Mutex::new(Log { text: String::new(), cut: false, file: None, written: 0 });
static PATH: OnceLock<PathBuf> = OnceLock::new();

struct Record {
    entries: Vec<Value>,
    size: usize,
    cut: bool,
    /// Copies counted by way and kind: (to this computer, "text", count).
    clipboard: Vec<(bool, &'static str, u64)>,
    /// Who has drawn, so Draw is said once for each.
    drew: Vec<String>,
}

struct Log {
    text: String,
    cut: bool,
    file: Option<std::fs::File>,
    written: usize,
}

/// Keeping it, from now: a help session.
pub fn start() {
    ON.store(true, Ordering::SeqCst);
    if let Ok(f) = std::fs::OpenOptions::new().create(true).append(true).open(log_path()) {
        LOG.lock().unwrap_or_else(|e| e.into_inner()).file = Some(f);
    }
}

pub fn on() -> bool {
    ON.load(Ordering::Relaxed)
}

/// This session's log file: periscope-help-<date>-<time>.log in the
/// temporary folder, a new one for each session (not one overwritten).
pub fn log_path() -> PathBuf {
    PATH.get_or_init(|| {
        let stamp = chrono_stamp(std::time::SystemTime::now());
        std::env::temp_dir().join(format!("periscope-help-{stamp}.log"))
    })
    .clone()
}

/// "20261216-133005", in UTC (no time zone database needed).
fn chrono_stamp(at: std::time::SystemTime) -> String {
    let secs = at.duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs()) as i64;
    let (days, rest) = (secs.div_euclid(86_400), secs.rem_euclid(86_400));
    // Days since 1970 to a date (Howard Hinnant's civil_from_days).
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!("{y:04}{m:02}{d:02}-{:02}{:02}{:02}", rest / 3600, rest % 3600 / 60, rest % 60)
}

/// "2026-12-16 13:30:05Z", before each line of the log.
fn line_stamp(at: std::time::SystemTime) -> String {
    let s = chrono_stamp(at);
    format!("{}-{}-{} {}:{}:{}Z", &s[0..4], &s[4..6], &s[6..8], &s[9..11], &s[11..13], &s[13..15])
}

/// A line of the agent's log (see crate::logs::line), for this session's.
pub fn log_line(text: &str) {
    if !on() {
        return;
    }
    let mut log = LOG.lock().unwrap_or_else(|e| e.into_inner());
    let line = format!("{} {text}\n", line_stamp(std::time::SystemTime::now()));
    log.text.push_str(&line);
    // Past the cap by a margin: its start and newest lines kept, the file
    // written again to match.
    if log.text.len() > crate::logs::MOST + (32 << 10) {
        let kept = crate::logs::cap(&log.text).into_owned();
        log.text = kept;
        log.cut = true;
        let text = log.text.clone();
        if let Some(f) = log.file.as_mut() {
            let _ = f.set_len(0).and_then(|()| f.write_all(text.as_bytes()));
        }
        log.written = text.len();
    } else if let Some(f) = log.file.as_mut() {
        let _ = f.write_all(line.as_bytes());
        log.written += line.len();
    }
}

impl Record {
    const fn new() -> Self {
        Self { entries: Vec::new(), size: 0, cut: false, clipboard: Vec::new(), drew: Vec::new() }
    }

    /// One more moment, while there's room; past [MOST_TRANSCRIPT], cut.
    fn add(&mut self, entry: Value) {
        if self.cut {
            return;
        }
        let size = entry.to_string().len();
        if self.size + size > MOST_TRANSCRIPT {
            self.cut = true;
            return;
        }
        self.size += size;
        self.entries.push(entry);
    }

    fn drew(&mut self, who: &str, at: u64) {
        if !self.drew.iter().any(|w| w == who) {
            self.drew.push(who.to_owned());
            self.add(json!({ "at": at, "type": "draw", "who": who }));
        }
    }

    fn clipboard(&mut self, to: bool, what: &'static str) {
        match self.clipboard.iter_mut().find(|(t, w, _)| *t == to && *w == what) {
            Some(c) => c.2 += 1,
            None => self.clipboard.push((to, what, 1)),
        }
    }

    /// The entries, with the clipboard's counts at [at].
    fn entries(&self, at: u64) -> Vec<Value> {
        let mut entries = self.entries.clone();
        for (to, what, count) in &self.clipboard {
            entries.push(json!({ "at": at, "type": "clipboard", "to": to, "what": what, "count": count }));
        }
        entries
    }
}

/// [f] on the record, in a help session only.
fn with(f: impl FnOnce(&mut Record)) {
    if on() {
        f(&mut RECORD.lock().unwrap_or_else(|e| e.into_inner()));
    }
}

fn chat_entry(m: &crate::chat::Message) -> Value {
    json!({ "at": m.at, "type": "chat", "from": m.from, "here": m.here, "text": m.text })
}

/// A chat message, either way.
pub fn chat(m: &crate::chat::Message) {
    with(|r| r.add(chat_entry(m)));
}

/// The person here answered whether [who] may come in, asked at [asked_at]:
/// "allowed", "view_only", "ten_minutes" or "denied".
pub fn asked(who: &str, answer: &str, asked_at: u64) {
    with(|r| r.add(json!({ "at": crate::access::now(), "type": "asked", "who": who, "answer": answer, "asked_at": asked_at })));
}

/// A file either way, as it ended: "done", "stopped" (at the computer),
/// "canceled" (by the helper) or "failed".
pub fn file(name: &str, incoming: bool, size: Option<u64>, bytes: u64, outcome: &str) {
    with(|r| r.add(json!({ "at": crate::access::now(), "type": "file", "name": name, "incoming": incoming, "size": size, "bytes": bytes, "outcome": outcome })));
}

/// Someone drew on the screen: said the first time only.
pub fn drew(who: &str) {
    with(|r| r.drew(who, crate::access::now()));
}

/// The clipboard used, [to] this computer or from it: counted, never kept.
pub fn clipboard(to: bool, what: &'static str) {
    with(|r| r.clipboard(to, what));
}

/// Everything, as the server takes it.
fn report() -> Value {
    let r = RECORD.lock().unwrap_or_else(|e| e.into_inner());
    let log = LOG.lock().unwrap_or_else(|e| e.into_inner());
    json!({
        // This computer's clock as it sends: the server moves the times
        // onto its own by how far apart the two are.
        "now": crate::access::now(),
        "person": crate::chat::local_name(),
        "entries": r.entries(crate::access::now()),
        "cut": r.cut,
        "log": crate::logs::cap(&log.text),
        "log_cut": log.cut,
    })
}

/// Sends it to the helper's server, once, as the session ends (the person
/// closed the window, or the server said it's over), waiting up to
/// [within] for it to go. Whether it went.
pub fn send(e: &crate::server::Enrollment, within: Duration) -> bool {
    if !on() || SENT.swap(true, Ordering::SeqCst) {
        return false;
    }
    crate::logs::line("sending this help session's report to the helper's server");
    let body = report();
    let sent = ureq::post(&format!("{}/api/agent/report", e.url))
        .header("Authorization", &format!("Bearer {}.{}", e.device, e.secret))
        .config()
        .timeout_global(Some(within))
        .build()
        .send_json(&body);
    match sent {
        Ok(_) => true,
        Err(err) => {
            crate::logs::line(&format!("the report didn't go: {err}"));
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stamps_are_dates_and_times() {
        let at = std::time::UNIX_EPOCH + Duration::from_secs(1_797_427_805);
        assert_eq!(chrono_stamp(at), "20261216-133005");
        assert_eq!(line_stamp(at), "2026-12-16 13:30:05Z");
        assert_eq!(chrono_stamp(std::time::UNIX_EPOCH), "19700101-000000");
    }

    #[test]
    fn a_help_session_keeps_what_happened_and_counts_the_clipboard() {
        let msg = |text: &str, at| crate::chat::Message { id: "1".into(), from: "Sam".into(), here: false, text: text.into(), at, sent: true };
        let mut r = Record::new();
        r.add(chat_entry(&msg("Hi", 2)));
        r.add(json!({ "at": 3, "type": "asked", "who": "Kim", "answer": "allowed", "asked_at": 1 }));
        r.drew("Sam", 4);
        r.drew("Sam", 5);
        r.clipboard(true, "text");
        r.clipboard(true, "text");
        r.clipboard(false, "picture");
        let entries = r.entries(9);
        let kinds: Vec<&str> = entries.iter().map(|e| e["type"].as_str().unwrap()).collect();
        assert_eq!(kinds, ["chat", "asked", "draw", "clipboard", "clipboard"]);
        assert_eq!(entries[3], json!({ "at": 9, "type": "clipboard", "to": true, "what": "text", "count": 2 }));
        assert_eq!(entries[0]["text"], "Hi");
        // Past the cap: cut, and said so, nothing more after.
        let long = "x".repeat(1000);
        for i in 0..1200 {
            r.add(chat_entry(&msg(&long, i)));
        }
        assert!(r.cut);
        assert!(r.size <= MOST_TRANSCRIPT);
        r.add(chat_entry(&msg("after", 9999)));
        assert!(!serde_json::to_string(&r.entries(9)).unwrap().contains("after"));
    }

    #[test]
    fn outside_a_help_session_nothing_is_kept() {
        // ON is only set by start(), which tests never call.
        let before = RECORD.lock().unwrap().entries.len();
        clipboard(true, "text");
        asked("Kim", "allowed", 1);
        assert_eq!(RECORD.lock().unwrap().entries.len(), before);
        assert!(RECORD.lock().unwrap().clipboard.is_empty());
    }
}
