//! Restart and Reconnect: the agent restarts the computer it runs on, with a
//! short visible notice to whoever is at it. The agent runs as the service, so
//! it may; the session reconnects on its own once the agent is back up.
//!
//! Nothing here shuts the computer down for good or puts it to sleep: that is
//! the SSH Power menu's job (power.dart). This is only a restart, so a session
//! can carry on afterwards.

use std::process::Command;

/// What whoever is at the computer is told as it goes down.
const NOTICE: &str = "Periscope is restarting this computer now.";

/// The program and arguments that restart this computer, with its notice.
/// Pure, so a test can check the right one is chosen.
pub fn plan() -> (&'static str, Vec<String>) {
    #[cfg(windows)]
    {
        // A native countdown dialog with the notice, then a restart.
        ("shutdown", vec!["/r".into(), "/t".into(), "10".into(), "/c".into(), NOTICE.into()])
    }
    #[cfg(target_os = "macos")]
    {
        ("shutdown", vec!["-r".into(), "now".into()])
    }
    #[cfg(target_os = "linux")]
    {
        // A wall message to any terminal, a moment to read it, then a reboot
        // (systemd first, the older command if there is no systemd).
        (
            "sh",
            vec![
                "-c".into(),
                format!("wall '{NOTICE}' 2>/dev/null; sleep 2; systemctl reboot || shutdown -r now"),
            ],
        )
    }
}

/// Starts the restart. The process is left to run on its own: the agent goes
/// down with the computer.
pub fn restart() -> std::io::Result<()> {
    let (program, args) = plan();
    #[cfg(target_os = "macos")]
    {
        // The notice first, best effort, since `shutdown` carries none here.
        let _ = Command::new("osascript")
            .args(["-e", &format!("display notification \"{NOTICE}\" with title \"Periscope\"")])
            .spawn();
    }
    Command::new(program).args(&args).spawn().map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_plan_restarts_this_computer() {
        let (program, args) = plan();
        let line = format!("{program} {}", args.join(" "));
        assert!(!program.is_empty());
        // Whatever the system, it is a restart, never a shutdown for good.
        let restarts = line.contains("reboot") || line.contains("/r") || line.contains("-r");
        assert!(restarts, "not a restart: {line}");
        assert!(!line.contains("/s ") && !line.contains("-h "), "looks like a shutdown: {line}");
    }
}
