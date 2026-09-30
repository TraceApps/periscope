//! Taking Periscope Agent off this computer: from its command line
//! (`periscope-agent uninstall`), its settings page, or the server it's
//! joined to (an admin removing it there, "uninstalling it too").
//!
//! Its service stops and won't start again, and everything `install` put
//! down goes: the program, the service, the app menu entry, the icons.
//! It leaves its server, which drops it from its list. Paired devices, the
//! password and the rest of its settings stay for next time, unless it's
//! told to forget them; the server's uninstall always does.

use std::path::PathBuf;
use std::time::Duration;

use crate::access;

const UNIT: &str = "periscope-agent.service";

fn home() -> PathBuf {
    PathBuf::from(std::env::var("HOME").unwrap_or_default())
}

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
                eprintln!("couldn't tell {} this computer is leaving: {err}", e.url);
            }
        }
        left = Some(e.url);
        let _ = std::fs::remove_file(crate::server::path());
    }
    let _ = std::fs::remove_file(home().join(".local/bin/periscope-agent"));
    let _ = std::fs::remove_file(home().join(".local/share/applications/periscope-agent.desktop"));
    crate::tray::remove_icons();
    if forget {
        let _ = std::fs::remove_dir_all(access::dir());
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
    // Only its own service: systemctl reaches this user's services whatever
    // HOME says, so a copy running elsewhere (a test's, with a home of its
    // own) never stops the one installed here.
    let unit = home().join(".config/systemd/user").join(UNIT);
    if unit.exists() {
        let systemctl = |args: &[&str]| {
            let _ = std::process::Command::new("systemctl").arg("--user").args(args).status();
        };
        systemctl(&["disable", UNIT]);
        let _ = std::fs::remove_file(&unit);
        systemctl(&["daemon-reload"]);
        println!("{said}");
        systemctl(&["stop", UNIT]);
    } else {
        println!("{said}");
    }
    said
}
