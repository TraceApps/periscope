//! Taking Periscope Agent off this computer: from its command line
//! (`periscope-agent uninstall`), its settings page, or the server it's
//! joined to (an admin removing it there, "uninstalling it too").
//!
//! Its service stops and won't start again, and everything `install` put
//! down goes: the program, the service, the app menu entry, the icons.
//! It leaves its server, which drops it from its list. Paired devices, the
//! password and the rest of its settings stay for next time, unless it's
//! told to forget them; the server's uninstall always does.

use std::time::Duration;

use crate::access;

/// Why it's going, for the server's activity log.
#[derive(Clone, Copy, PartialEq)]
pub enum By {
    /// Someone at this computer.
    Here,
    /// The server asked (it knows already).
    Server,
}

/// Uninstalls, and says what happened. The service is stopped last: when
/// this runs in it, that ends this process too.
pub fn uninstall(forget: bool, by: By) -> String {
    // The service, when that's what this is: its removal is started first
    // (a moment from now, so the rest is done before it stops this process),
    // and one that can't be leaves everything as it was and says so, rather
    // than "nobody can connect" with the service still running.
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode()
        && let Err(e) = crate::hostd::uninstall_detached_in(forget, crate::hostd::UNINSTALL_AFTER)
    {
        logln!("couldn't remove the service: {e:#}");
        return format!("Periscope Agent's service couldn't be removed ({e:#}), so it's still installed. Run sudo periscope-agent uninstall-service at this computer.");
    }
    #[cfg(windows)]
    if crate::win::paths::service_mode()
        && let Err(e) = crate::win::system::uninstall_detached_in(forget, crate::win::system::UNINSTALL_AFTER)
    {
        logln!("couldn't remove the service: {e:#}");
        return format!("Periscope Agent's service couldn't be removed ({e:#}), so it's still installed. Run periscope-agent uninstall-service as an administrator.");
    }
    // Leaving the server, while its sign-in still works.
    let mut left = None;
    if let Some(e) = crate::server::load() {
        if by == By::Here {
            let told = ureq::delete(&format!("{}/api/agent", e.url))
                .header("Authorization", &format!("Bearer {}.{}", e.device, e.secret))
                .config()
                .timeout_global(Some(Duration::from_secs(8)))
                .build()
                .call();
            if let Err(err) = told {
                logln!("couldn't tell {} this computer is leaving: {err}", e.url);
            }
        }
        left = Some(e.url);
        let _ = std::fs::remove_file(crate::server::path());
        // Nothing recorded for a server it has left (recording.rs).
        crate::recording::left();
    }
    if forget {
        let _ = std::fs::remove_dir_all(access::dir());
        // The logs too: they name people and addresses.
        let _ = std::fs::remove_dir_all(crate::logs::dir());
    }
    let mut said = String::from("Periscope Agent is uninstalled: nobody can connect to this computer with it now.");
    if let Some(url) = left {
        said.push_str(&format!(" It has left {url}."));
    }
    if !forget {
        said.push_str(&format!(
            " Its paired devices and settings stay in {}, for next time.",
            access::dir().display()
        ));
    }
    // The service, when that's what this is: a person's own uninstall
    // would leave it running, unjoined.
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        return said;
    }
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return said;
    }
    crate::service::remove(&said);
    said
}
