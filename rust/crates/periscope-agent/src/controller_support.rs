//! Controller support on Windows: the ViGEmBus driver, which game
//! controllers held at a viewer need here (see win/gamepad.rs). Installed or
//! updated only when someone who manages this computer asks, from its page
//! on the server; never on its own.
//!
//! The installer is ViGEmBus's own (its last release: the project was
//! retired in 2023, and Sunshine still installs it), downloaded from its
//! releases and checked against the checksum here before it runs, silently.
//! An agent running as the Windows service installs it as it is; one running
//! for a person asks Windows for an administrator's approval at the computer.

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

/// The version this installs, and its installer's checksum.
pub const LATEST: &str = "1.22.0";
#[cfg(windows)]
const URL: &str = "https://github.com/nefarius/ViGEmBus/releases/download/v1.22.0/ViGEmBus_1.22.0_x64_x86_arm64.exe";
#[cfg(windows)]
const SHA256: &str = "89220a7865076b342892f98865f3499fb7c4cfd673159e89d352c360fd014c6a";

/// Where an install has got to, for the computer's page: the state
/// (downloading, waiting for approval, installing, done, failed) and, in
/// words, why it failed or what's left to do. [revision] says it changed.
#[derive(Clone, Default)]
pub struct Progress {
    pub revision: u64,
    pub state: &'static str,
    pub detail: String,
}

static PROGRESS: Mutex<Progress> = Mutex::new(Progress { revision: 0, state: "", detail: String::new() });
static UNDER_WAY: AtomicBool = AtomicBool::new(false);
/// The installer itself is still running (or still asking for approval at
/// the computer), past the wait that gave up on it.
#[cfg(windows)]
static INSTALLER_RUNNING: AtomicBool = AtomicBool::new(false);

/// How long an install is waited for: an approval prompt nobody at the
/// computer sees would otherwise keep it "under way" for good.
#[cfg(windows)]
const GIVE_UP_AFTER: std::time::Duration = std::time::Duration::from_secs(10 * 60);

pub fn progress() -> Progress {
    PROGRESS.lock().unwrap().clone()
}

fn report(state: &'static str, detail: &str) {
    let mut p = PROGRESS.lock().unwrap();
    p.revision += 1;
    p.state = state;
    p.detail = detail.to_owned();
}

/// The installed driver's version, as Windows lists it.
pub fn installed() -> Option<String> {
    #[cfg(windows)]
    {
        crate::gamepad::driver_version()
    }
    #[cfg(not(windows))]
    {
        None
    }
}

/// What can be done here: "install" (no driver), "update" (an older one),
/// or nothing (up to date, or not Windows).
pub fn action() -> Option<&'static str> {
    if !cfg!(windows) {
        return None;
    }
    match installed() {
        None if !crate::gamepad::available() => Some("install"),
        Some(v) if older(&v, LATEST) => Some("update"),
        _ => None,
    }
}

/// Whether version [a] comes before [b] ("1.17.333" before "1.22.0").
fn older(a: &str, b: &str) -> bool {
    let parts = |v: &str| v.split('.').map(|p| p.trim().parse::<u64>().unwrap_or(0)).collect::<Vec<_>>();
    let (mut a, mut b) = (parts(a), parts(b));
    let len = a.len().max(b.len());
    a.resize(len, 0);
    b.resize(len, 0);
    a < b
}

/// Starts installing (or updating) the driver. Under way already, where it
/// has got to is said again (the page that asked shows "sent" till then).
pub fn start() {
    if UNDER_WAY.swap(true, Ordering::SeqCst) {
        let p = progress();
        report(p.state, &p.detail);
        return;
    }
    #[cfg(windows)]
    if INSTALLER_RUNNING.load(Ordering::SeqCst) {
        report("failed", "the last install is still waiting for approval at the computer: approve or cancel it there first");
        UNDER_WAY.store(false, Ordering::SeqCst);
        return;
    }
    let _ = std::thread::Builder::new().name("controller-support".into()).spawn(|| {
        #[cfg(windows)]
        let result = install();
        #[cfg(not(windows))]
        let result: anyhow::Result<&'static str> = Err(anyhow::anyhow!("controller support is installed only on Windows"));
        match result {
            Ok(note) => {
                logln!("controller support: ViGEmBus {} installed", installed().unwrap_or_else(|| LATEST.to_owned()));
                report("done", note);
            }
            Err(e) => {
                logln!("controller support: couldn't install: {e:#}");
                report("failed", &format!("{e:#}"));
            }
        }
        UNDER_WAY.store(false, Ordering::SeqCst);
    });
}

#[cfg(windows)]
fn install() -> anyhow::Result<&'static str> {
    use anyhow::{Context, bail};
    use sha2::{Digest, Sha256};
    use std::io::Read as _;

    logln!("controller support: downloading {URL}");
    report("downloading", "");
    let mut bytes = Vec::new();
    crate::update::download(URL, crate::update::ANSWER_WITHIN, crate::update::DOWNLOAD_WITHIN)
        .context("couldn't download the driver's installer")?
        .into_body()
        .into_reader()
        .take(64 << 20)
        .read_to_end(&mut bytes)
        .context("couldn't download the driver's installer")?;
    let sum: String = Sha256::digest(&bytes).iter().map(|b| format!("{b:02x}")).collect();
    if sum != SHA256 {
        bail!("the downloaded installer isn't the one expected (its checksum differs), so it wasn't run");
    }
    // In a folder of its own in the agent's (ProgramData for the service),
    // only administrators' when the agent runs as one, so a standard
    // program can't swap the installer or put a DLL beside it.
    let elevated = crate::win::system::elevated();
    let dir = crate::os::config_dir().join("controller-support");
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).with_context(|| format!("couldn't make {}", dir.display()))?;
    if elevated {
        crate::win::system::lock_down(&dir)?;
    }
    let path = dir.join(format!("ViGEmBus_{LATEST}.exe"));
    std::fs::write(&path, &bytes).with_context(|| format!("couldn't save {}", path.display()))?;
    // Opened again so nothing can change it until it has run (others may
    // only read it), and checked once more as it now is.
    let mut held = {
        use std::os::windows::fs::OpenOptionsExt as _;
        std::fs::OpenOptions::new()
            .read(true)
            .share_mode(windows::Win32::Storage::FileSystem::FILE_SHARE_READ.0)
            .open(&path)
            .with_context(|| format!("couldn't open {}", path.display()))?
    };
    let mut again = Vec::new();
    held.read_to_end(&mut again)?;
    if Sha256::digest(&again)[..] != Sha256::digest(&bytes)[..] {
        bail!("the saved installer changed before it could run, so it wasn't run");
    }
    report(if elevated { "installing" } else { "approval" }, "");
    // Run on a thread of its own, waited for only so long: an approval
    // prompt can wait unseen. An answer that comes after is said then.
    let (tx, rx) = std::sync::mpsc::channel();
    INSTALLER_RUNNING.store(true, Ordering::SeqCst);
    std::thread::spawn(move || {
        let code = crate::gamepad::run_installer(&path, elevated);
        INSTALLER_RUNNING.store(false, Ordering::SeqCst);
        drop(held);
        let _ = std::fs::remove_dir_all(&dir);
        if let Err(std::sync::mpsc::SendError(code)) = tx.send(code) {
            match outcome(code) {
                Ok(note) => report("done", note),
                Err(e) => report("failed", &format!("{e:#}")),
            }
        }
    });
    match rx.recv_timeout(GIVE_UP_AFTER) {
        Ok(code) => outcome(code),
        Err(_) => bail!("nobody approved it at the computer within 10 minutes (the request is still open there)"),
    }
}

/// What an installer's exit code means.
#[cfg(windows)]
fn outcome(code: anyhow::Result<u32>) -> anyhow::Result<&'static str> {
    match code? {
        0 => Ok(""),
        3010 => Ok("Restart Windows to finish."),
        1602 => anyhow::bail!("the install was canceled at the computer"),
        code => anyhow::bail!("the installer ended with code {code}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_compare_by_number() {
        assert!(older("1.17.333", "1.22.0"));
        assert!(older("1.21.442.0", "1.22.0"));
        assert!(!older("1.22.0", "1.22.0"));
        assert!(!older("1.22", "1.22.0"));
        assert!(!older("2.0", "1.22.0"));
    }
}
