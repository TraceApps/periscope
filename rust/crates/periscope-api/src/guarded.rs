//! A session thread that panics (a malformed server message in a decoder, a
//! poisoned lock) must not leave the app's session screen on a still picture
//! with input going nowhere: the panic is caught, the session is told it
//! ended with an error (Reconnect offered), and its cleanup still runs.

use std::panic::{AssertUnwindSafe, catch_unwind};

/// What the app is told when a session's thread stopped on a panic.
pub const INTERNAL_ERROR: &str = "Periscope stopped this session after an internal error";

/// Runs [body]; if it panics, [tell] is given [INTERNAL_ERROR] (the panic's
/// own words go to the log), and this returns normally.
pub fn guarded(body: impl FnOnce(), tell: impl FnOnce(String)) {
    if let Err(panic) = catch_unwind(AssertUnwindSafe(body)) {
        let why = panic
            .downcast_ref::<&str>()
            .map(|s| (*s).to_owned())
            .or_else(|| panic.downcast_ref::<String>().cloned())
            .unwrap_or_default();
        tracing::error!("a session's thread panicked: {why}");
        tell(format!("{INTERNAL_ERROR}."));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_panic_is_said_and_the_rest_runs() {
        let mut told = None;
        guarded(|| panic!("index out of bounds"), |m| told = Some(m));
        assert_eq!(told.as_deref(), Some("Periscope stopped this session after an internal error."));
        let mut told = None;
        guarded(|| {}, |m| told = Some(m));
        assert!(told.is_none());
    }
}
