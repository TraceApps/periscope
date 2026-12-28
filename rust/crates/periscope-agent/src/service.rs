//! Running always, on Linux: a systemd user service that starts with the
//! desktop session, Periscope Agent in the app menu (for turning it on
//! again after quitting), and its log in the journal. Windows has its own
//! (win/service.rs).

use std::time::Duration;

use anyhow::Result;

use crate::approve;

pub const UNIT: &str = "periscope-agent.service";

fn home() -> std::path::PathBuf {
    std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
}

fn systemctl(args: &[&str]) -> Result<()> {
    let status = std::process::Command::new("systemctl").arg("--user").args(args).status()?;
    anyhow::ensure!(status.success(), "systemctl --user {} failed", args.join(" "));
    Ok(())
}

/// Copies this program to ~/.local/bin and runs it as a user service that
/// starts with the desktop session and comes back if it stops by mistake.
/// Run again after an update: it replaces the copy and restarts.
pub fn install() -> Result<()> {
    anyhow::ensure!(
        !crate::hostd::installed(),
        "Periscope Agent already runs as a service on this computer, for everyone. Remove that first (`periscope-agent uninstall-service`) to use a per-user install."
    );
    let bin_dir = home().join(".local/bin");
    let bin = bin_dir.join("periscope-agent");
    std::fs::create_dir_all(&bin_dir)?;
    let me = std::env::current_exe()?;
    if me.canonicalize().ok() != bin.canonicalize().ok() {
        // Beside it first, then in place: a running copy can be replaced
        // that way, where writing over it can't.
        let tmp = bin.with_extension("new");
        std::fs::copy(&me, &tmp)?;
        std::fs::rename(&tmp, &bin)?;
    }
    let unit_dir = home().join(".config/systemd/user");
    std::fs::create_dir_all(&unit_dir)?;
    std::fs::write(
        unit_dir.join(UNIT),
        "[Unit]\n\
         Description=Periscope Agent (remote access to this computer)\n\
         PartOf=graphical-session.target\n\
         After=graphical-session.target\n\
         \n\
         [Service]\n\
         ExecStart=%h/.local/bin/periscope-agent serve\n\
         # AGENT_DEBUG=1 here logs each second's numbers to the journal, always\n\
         # (Diagnostics in the settings page, or the computer's page on its\n\
         # server, does it for an hour).\n\
         EnvironmentFile=-%h/.config/periscope-agent/environment\n\
         Restart=on-failure\n\
         RestartSec=3\n\
         \n\
         [Install]\n\
         WantedBy=graphical-session.target\n",
    )?;
    systemctl(&["daemon-reload"])?;
    systemctl(&["enable", UNIT])?;
    systemctl(&["restart", UNIT])?;
    launcher()?;
    println!(
        "Periscope Agent runs now, and starts with every desktop session.\n\
         The first time someone connects, this computer may ask on its own screen to share it. Allow it there once and it's remembered.\n\
         Settings: its tray icon, or http://127.0.0.1:8740/settings\n\
         Log: journalctl --user -u periscope-agent"
    );
    Ok(())
}

/// Periscope Agent in the app menu, for turning it on again after it's quit
/// (see [start]). Written on install, and put back by the service whenever
/// it starts, so a computer that got the agent as an update has it too.
pub fn launcher() -> Result<()> {
    crate::tray::install_icons();
    let apps = home().join(".local/share/applications");
    std::fs::create_dir_all(&apps)?;
    let entry = format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name=Periscope Agent\n\
         GenericName=Remote Access\n\
         Comment=Let this computer be reached with Periscope\n\
         Exec={} start\n\
         Icon=periscope-agent\n\
         Terminal=false\n\
         Categories=Network;RemoteAccess;\n\
         Keywords=remote;desktop;periscope;agent;\n\
         X-KDE-Wayland-Interfaces=zkde_screencast_unstable_v1,org_kde_kwin_fake_input\n",
        home().join(".local/bin/periscope-agent").display()
    );
    let path = apps.join("periscope-agent.desktop");
    if std::fs::read_to_string(&path).ok().as_deref() != Some(entry.as_str()) {
        std::fs::write(path, entry)?;
        // KDE reads which of its protocols a program may use (for virtual
        // displays, see virtual_display.rs) from the app menu, as it's
        // indexed: indexed again now, rather than whenever it notices.
        let _ = std::process::Command::new("kbuildsycoca6")
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status();
    }
    Ok(())
}

/// Whether it's installed as the user's service ([install]).
pub fn installed() -> bool {
    home().join(".config/systemd/user").join(UNIT).exists()
}

/// On again (the app menu's Periscope Agent): the service started if it's
/// off, and said so at the computer either way.
pub fn start() -> Result<()> {
    let active = std::process::Command::new("systemctl")
        .args(["--user", "is-active", "--quiet", UNIT])
        .status()
        .is_ok_and(|s| s.success());
    if !active {
        systemctl(&["start", UNIT])?;
    }
    if let Ok(a) = approve::Approvals::start() {
        a.tell(
            "Periscope Agent Is On".into(),
            if active {
                "It was on already: this computer can be reached. Its tray icon has its settings.".into()
            } else {
                "This computer can be reached again. Its tray icon has its settings.".into()
            },
        );
        std::thread::sleep(Duration::from_millis(400));
    }
    Ok(())
}



/// After joining a server: the running service picks it up, if this was
/// its setup (and not another config folder's, a test's say).
pub fn joined() {
    let service_dir = home().join(".config/periscope-agent");
    if crate::access::dir() == service_dir
        && std::process::Command::new("systemctl")
            .args(["--user", "is-active", "--quiet", "periscope-agent"])
            .status()
            .is_ok_and(|s| s.success())
    {
        let _ = std::process::Command::new("systemctl")
            .args(["--user", "restart", "periscope-agent"])
            .status();
    }
}

/// This person's user service gives way to the system service for good,
/// once that has its identity (crate::carry): stopped, off, and its unit
/// gone. Its program stays in ~/.local/bin; nothing starts it.
pub fn give_way() {
    let unit = home().join(".config/systemd/user").join(UNIT);
    let _ = std::process::Command::new("systemctl").args(["--user", "disable", "--now", UNIT]).status();
    if unit.exists() {
        let _ = std::fs::remove_file(&unit);
        let _ = std::process::Command::new("systemctl").args(["--user", "daemon-reload"]).status();
    }
}

/// Everything [install] put down gone, and the service stopped last (when
/// this runs in it, that ends this process too); [said] is printed before.
pub fn remove(said: &str) {
    let _ = std::fs::remove_file(home().join(".local/bin/periscope-agent"));
    let _ = std::fs::remove_file(home().join(".local/share/applications/periscope-agent.desktop"));
    crate::tray::remove_icons();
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
}

/// The agent's own output, beside its log: on Linux that's the journal's,
/// which keeps itself (see crate::logs, which has every line of it).
pub fn output() -> Option<(String, u64)> {
    None
}
