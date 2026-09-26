//! Diagnostic logging: the Rust side's log lines, handed to the app.
//!
//! Warnings and errors always go through. With diagnostic logging on (a
//! setting, off by default) Periscope's own debug lines and the protocol
//! libraries' come too, so a connection that stalls can be read from a log
//! instead of guessed at. The app keeps them in the buffer the user copies
//! from Settings > Diagnostics.
//!
//! The protocol libraries dump whole PDUs at debug level, and some of those
//! carry credentials (the RDP client info PDU, CredSSP requests), so those
//! lines never leave here: see [`looks_secret`].

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use log::{Level, LevelFilter, Log, Metadata, Record};

use crate::frb_generated::StreamSink;

static VERBOSE: AtomicBool = AtomicBool::new(false);
static SINK: Mutex<Option<StreamSink<String>>> = Mutex::new(None);

/// Lines logged before the app started listening, kept for it: a problem at
/// startup is one of the most useful to see.
static EARLY: Mutex<Vec<String>> = Mutex::new(Vec::new());
const EARLY_LIMIT: usize = 200;

/// At most this many lines a second, so a chatty library cannot flood the
/// bridge while a session draws; the rest are counted and reported.
const PER_SECOND: u32 = 300;
static BUDGET: Mutex<(u64, u32, u32)> = Mutex::new((0, 0, 0));

/// Delivers Rust's log lines to the app. Called once at startup; the lines
/// logged before then arrive first.
pub fn diagnostic_log(sink: StreamSink<String>) -> anyhow::Result<()> {
    let early = std::mem::take(&mut *EARLY.lock().unwrap());
    for line in early {
        let _ = sink.add(line);
    }
    *SINK.lock().unwrap() = Some(sink);
    Ok(())
}

/// Turns the detailed lines on or off.
#[flutter_rust_bridge::frb(sync)]
pub fn set_diagnostic_logging(enabled: bool) {
    VERBOSE.store(enabled, Ordering::Relaxed);
    log::set_max_level(max_level(enabled));
}

/// Installs the logger. `tracing`, which the protocol crates use, forwards
/// to it too.
pub(crate) fn install() {
    if log::set_logger(&BridgeLogger).is_ok() {
        log::set_max_level(max_level(false));
    }
}

fn max_level(verbose: bool) -> LevelFilter {
    if verbose {
        LevelFilter::Debug
    } else if cfg!(debug_assertions) {
        LevelFilter::Info
    } else {
        LevelFilter::Warn
    }
}

/// Whether a line at [level] from [target] is wanted. Trace is never: on
/// Android it is a line for every JNI call the texture code makes.
fn allowed(level: Level, target: &str, verbose: bool) -> bool {
    match level {
        Level::Error | Level::Warn => true,
        Level::Info => verbose || cfg!(debug_assertions),
        Level::Debug => {
            verbose
                && (target.starts_with("periscope")
                    || target.starts_with("ironrdp")
                    || target.starts_with("vnc"))
        }
        Level::Trace => false,
    }
}

/// Routine lines that come many times a second and say nothing useful,
/// which would use up the budget before anything that does.
fn is_noise(text: &str) -> bool {
    text.starts_with("Responded to auto-detect RTT request")
        || text.starts_with("Received network characteristics")
}

/// A line that may hold a password or something that can be turned into
/// one: PDU dumps (`message=...`) and anything naming credentials.
fn looks_secret(text: &str) -> bool {
    let t = text.to_ascii_lowercase();
    [
        "message=",
        "password",
        "credential",
        "ts_request",
        "tsrequest",
        "auth_identity",
        "ntlm",
    ]
    .iter()
    .any(|word| t.contains(word))
}

/// Counts a line against this second's budget. Returns whether to send it,
/// and how many were dropped in an earlier second that should be reported.
fn spend() -> (bool, u32) {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let mut b = BUDGET.lock().unwrap();
    let mut reported = 0;
    if b.0 != now {
        reported = b.2;
        *b = (now, 0, 0);
    }
    if b.1 >= PER_SECOND {
        b.2 += 1;
        return (false, reported);
    }
    b.1 += 1;
    (true, reported)
}

fn deliver(line: String) {
    let sink = SINK.lock().unwrap();
    match &*sink {
        Some(s) => {
            let _ = s.add(line);
        }
        None => {
            let mut early = EARLY.lock().unwrap();
            if early.len() < EARLY_LIMIT {
                early.push(line);
            }
        }
    }
}

struct BridgeLogger;

impl Log for BridgeLogger {
    fn enabled(&self, metadata: &Metadata<'_>) -> bool {
        allowed(
            metadata.level(),
            metadata.target(),
            VERBOSE.load(Ordering::Relaxed),
        )
    }

    fn log(&self, record: &Record<'_>) {
        if !self.enabled(record.metadata()) {
            return;
        }
        let text = record.args().to_string();
        if looks_secret(&text) || is_noise(&text) {
            return;
        }
        let (send, dropped) = spend();
        if dropped > 0 {
            deliver(format!("({dropped} lines dropped)"));
        }
        if send {
            deliver(format!("{:<5} {}: {text}", record.level(), record.target()));
        }
    }

    fn flush(&self) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_warnings_and_only_our_debug() {
        assert!(allowed(Level::Warn, "anything", false));
        assert!(!allowed(Level::Debug, "periscope_rdp", false));
        assert!(allowed(Level::Debug, "periscope_rdp", true));
        assert!(allowed(Level::Debug, "ironrdp_connector::connection", true));
        assert!(!allowed(Level::Debug, "sspi::credssp", true));
        assert!(!allowed(Level::Debug, "irondash_texture", true));
        assert!(!allowed(Level::Trace, "periscope_rdp", true));
    }

    #[test]
    fn drops_pdu_dumps_and_credentials() {
        assert!(looks_secret(
            "Send message=ClientInfoPdu { credentials: .. }"
        ));
        assert!(looks_secret("tscredentials has been written"));
        assert!(looks_secret("NTLM challenge"));
        assert!(!looks_secret("Secure Settings Exchange"));
        assert!(!looks_secret("signed in; desktop 1920x1080"));
    }

    #[test]
    fn tracing_lines_arrive() {
        install();
        set_diagnostic_logging(true);
        tracing::debug!(target: "periscope_rdp", "no picture yet; nudging");
        tracing::debug!(target: "ironrdp_connector", message = "ClientInfo", "Send");
        set_diagnostic_logging(false);
        tracing::debug!(target: "periscope_rdp", "not wanted");
        let early = EARLY.lock().unwrap();
        assert!(early.iter().any(|l| l.contains("nudging")), "{early:?}");
        assert!(!early.iter().any(|l| l.contains("ClientInfo")));
        assert!(!early.iter().any(|l| l.contains("not wanted")));
    }
}
