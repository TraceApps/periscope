//! Upgrade to Full Access: a person's own agent becomes the service for the
//! whole computer (from startup, at the sign-in and lock screens, through
//! admin prompts), as the same computer (see crate::carry). Asked for on
//! the computer's page on the server, or on this computer's settings page.
//!
//! On Windows, Windows asks for an administrator's approval at the
//! computer; once it's given, the service takes over and this process
//! quits, and the server sees the computer come back as the service. On
//! Linux a user service has no way to ask for a password, so it's a
//! command to run in a terminal there (`periscope-agent install-service`).

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

/// Where an upgrade has got to: "asking" (waiting for approval at the
/// computer), "done" or "failed", with why in words. [revision] says it
/// changed.
#[derive(Clone, Default)]
pub struct Progress {
    pub revision: u64,
    pub state: &'static str,
    pub detail: String,
}

static PROGRESS: Mutex<Progress> = Mutex::new(Progress { revision: 0, state: "", detail: String::new() });
static UNDER_WAY: AtomicBool = AtomicBool::new(false);

/// How long an approval is waited for: a prompt nobody at the computer sees
/// would otherwise keep it "asking" for good.
#[cfg(windows)]
const GIVE_UP_AFTER: std::time::Duration = std::time::Duration::from_secs(10 * 60);

/// What Linux says instead of upgrading from afar.
#[cfg(not(windows))]
const LINUX_COMMAND: &str = "periscope-agent install-service";

pub fn progress() -> Progress {
    PROGRESS.lock().unwrap().clone()
}

fn report(state: &'static str, detail: &str) {
    let mut p = PROGRESS.lock().unwrap();
    p.revision += 1;
    p.state = state;
    p.detail = detail.to_owned();
}

/// Whether an upgrade is under way (its install hasn't ended).
#[cfg_attr(not(windows), allow(dead_code))]
pub fn under_way() -> bool {
    UNDER_WAY.load(Ordering::SeqCst)
}

/// Starts upgrading (Windows); elsewhere, says how. Under way already,
/// where it has got to is said again.
pub fn start(by: &str) {
    if UNDER_WAY.swap(true, Ordering::SeqCst) {
        let p = progress();
        report(p.state, &p.detail);
        return;
    }
    logln!("{by} asks to upgrade this agent to full access (the service)");
    #[cfg(windows)]
    {
        report("asking", "");
        let _ = std::thread::Builder::new().name("upgrade".into()).spawn(|| {
            // Its own process, as `install-service` from a terminal: it asks
            // for the approval, carries this agent over and clears it, while
            // this one is told to quit. This process is never changed into
            // the service's (with UAC off it would be elevated already).
            let child = std::env::current_exe().and_then(|exe| {
                use std::os::windows::process::CommandExt as _;
                std::process::Command::new(exe)
                    .arg("install-service")
                    .creation_flags(0x0800_0000) // CREATE_NO_WINDOW
                    .stdin(std::process::Stdio::null())
                    .stdout(std::process::Stdio::null())
                    .stderr(std::process::Stdio::null())
                    .spawn()
            });
            let mut child = match child {
                Ok(c) => c,
                Err(e) => {
                    report("failed", &format!("couldn't start the install: {e}"));
                    UNDER_WAY.store(false, Ordering::SeqCst);
                    return;
                }
            };
            let started = std::time::Instant::now();
            let mut said_late = false;
            // Under way until the install ends, even past the wait: a second
            // one while the first prompt is still up would ask twice.
            let code = loop {
                match child.try_wait() {
                    Ok(Some(status)) => break status.code(),
                    Ok(None) => {}
                    Err(_) => break None,
                }
                if !said_late && started.elapsed() > GIVE_UP_AFTER {
                    said_late = true;
                    logln!("couldn't upgrade: nobody approved it at the computer");
                    report("failed", "nobody approved it at the computer within 10 minutes: approve or cancel Windows' prompt there to try again");
                }
                std::thread::sleep(std::time::Duration::from_millis(500));
            };
            match code {
                Some(0) => {
                    logln!("upgraded: the service takes over");
                    report("done", "");
                }
                Some(c) if c == crate::win::system::DECLINED => {
                    logln!("couldn't upgrade: declined at the computer");
                    report("failed", "it was declined at the computer");
                }
                other => {
                    logln!("couldn't upgrade (exit {other:?})");
                    report("failed", "the install didn't finish; the agent's log at the computer says why");
                }
            }
            UNDER_WAY.store(false, Ordering::SeqCst);
        });
    }
    #[cfg(not(windows))]
    {
        report("failed", &format!("on Linux, run {LINUX_COMMAND} in a terminal at the computer"));
        UNDER_WAY.store(false, Ordering::SeqCst);
    }
}
