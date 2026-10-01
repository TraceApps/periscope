//! Detailed logging, for working out what went wrong: each second's numbers
//! (frames captured and sent, encoding, input, sound, the network) beside
//! what's always logged. Off unless asked for, from the computer's settings
//! page or its page on the server, and then only for a while: detailed logs
//! grow fast and name people and addresses, so they go off by themselves.
//! AGENT_DEBUG=1 in the agent's environment keeps them on, for testing.
//!
//! The log itself is the journal's (the agent runs as the user's service),
//! which [logs] reads back for the settings page and the server.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};

use crate::access::now;

/// How long detailed logging stays on when it's turned on.
pub const FOR_MINUTES: u64 = 60;

/// Until when it's on (seconds since 1970), or 0.
static UNTIL: AtomicU64 = AtomicU64::new(0);

/// Whether to log in detail now.
pub fn on() -> bool {
    from_environment() || UNTIL.load(Ordering::Relaxed) > now()
}

/// Whether AGENT_DEBUG=1 is set, for testing.
pub fn from_environment() -> bool {
    static ENV: OnceLock<bool> = OnceLock::new();
    *ENV.get_or_init(|| std::env::var_os("AGENT_DEBUG").is_some())
}

/// Minutes left of detailed logging (0 when it's off); AGENT_DEBUG's has no
/// end, and isn't counted.
pub fn minutes_left() -> u64 {
    UNTIL.load(Ordering::Relaxed).saturating_sub(now()).div_ceil(60)
}

/// Detailed logging on for [minutes] (at most a day), or off with 0.
pub fn set(minutes: u64) {
    let minutes = minutes.min(24 * 60);
    let was = minutes_left();
    UNTIL.store(if minutes == 0 { 0 } else { now() + minutes * 60 }, Ordering::Relaxed);
    if minutes == 0 && was > 0 {
        eprintln!("detailed logging off");
    } else if minutes > 0 {
        eprintln!("detailed logging on for {minutes} min (version {})", env!("CARGO_PKG_VERSION"));
    }
}

/// The agent's recent log, newest last: what the journal has of it, up to
/// [MOST] bytes. A help session's agent isn't a service, and has none kept.
pub fn logs() -> String {
    const MOST: usize = 2 << 20;
    let out = std::process::Command::new("journalctl")
        .args(["--user", "-u", crate::UNIT, "--no-pager", "-o", "short-iso", "--since", "-24h", "-n", "20000"])
        .output();
    match out {
        Ok(o) if o.status.success() && !o.stdout.is_empty() => {
            let text = String::from_utf8_lossy(&o.stdout);
            // The newest, when there's more than fits.
            let start = text.len().saturating_sub(MOST);
            let start = (start..text.len()).find(|i| text.is_char_boundary(*i)).unwrap_or(text.len());
            text[start..].to_owned()
        }
        _ => "No log is kept for this agent (it isn't running as the user's service).\n".to_owned(),
    }
}
