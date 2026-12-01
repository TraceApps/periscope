//! Virtual displays on Windows: the Virtual Display Driver
//! (github.com/VirtualDrivers/Virtual-Display-Driver, MIT, signed through
//! the SignPath Foundation), which a display made for the viewer needs
//! here (see win/virtual_display.rs). Installed or updated only when
//! someone who manages this computer asks, from its page on the server;
//! never on its own. As controller_support.rs does for ViGEmBus.
//!
//! Its release's driver-only zip is downloaded and checked against the
//! checksum here, then installed as its device (win/display_driver.rs)
//! and left off until a viewer asks for a display. Turning devices on and
//! off takes an administrator, so only the service installs and uses it.
//!
//! The pinned release is checked for newer ones every week
//! (.github/workflows/driver-updates.yml), which proposes the change.

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

/// The release this installs, the driver version inside it (its INF's
/// DriverVer, as Windows lists it once installed), and the zip's checksum.
pub const RELEASE: &str = "25.7.23";
pub const DRIVER_VERSION: &str = "11.30.4.434";
#[cfg(windows)]
const URL: &str = "https://github.com/VirtualDrivers/Virtual-Display-Driver/releases/download/25.7.23/VirtualDisplayDriver-x86.Driver.Only.zip";
#[cfg(windows)]
const SHA256: &str = "e24210692b442b39af763536330ce78b423f19342b7a7792c26de3944e418b3a";

/// Where an install has got to, for the computer's page: the state
/// (downloading, installing, done, failed) and, in words, why it failed or
/// what's left to do. [revision] says it changed.
#[derive(Clone, Default)]
pub struct Progress {
    pub revision: u64,
    pub state: &'static str,
    pub detail: String,
}

static PROGRESS: Mutex<Progress> = Mutex::new(Progress { revision: 0, state: "", detail: String::new() });
static UNDER_WAY: AtomicBool = AtomicBool::new(false);

/// An install is under way: no virtual display is made meanwhile, as the
/// install turns the driver's device off (and Windows restarts it).
#[cfg_attr(not(windows), allow(dead_code))]
pub fn under_way() -> bool {
    UNDER_WAY.load(Ordering::SeqCst)
}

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
        crate::win::display_driver::version()
    }
    #[cfg(not(windows))]
    {
        None
    }
}

/// What can be done here: "install" (no driver), "update" (an older one),
/// or nothing (up to date; not the Windows service, which alone can).
pub fn action() -> Option<&'static str> {
    #[cfg(windows)]
    {
        if !crate::win::paths::service_mode() {
            return None;
        }
        match installed() {
            None => Some("install"),
            Some(v) if older(&v, DRIVER_VERSION) => Some("update"),
            _ => None,
        }
    }
    #[cfg(not(windows))]
    {
        None
    }
}

/// Whether version [a] comes before [b] ("11.30.4.0" before "11.30.4.434").
#[cfg_attr(not(windows), allow(dead_code))]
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
    let _ = std::thread::Builder::new().name("display-support".into()).spawn(|| {
        #[cfg(windows)]
        let result = install();
        #[cfg(not(windows))]
        let result: anyhow::Result<&'static str> = Err(anyhow::anyhow!("the Virtual Display Driver is installed only on Windows"));
        match result {
            Ok(note) => {
                logln!(
                    "virtual displays: Virtual Display Driver {RELEASE} installed (driver {})",
                    installed().unwrap_or_else(|| DRIVER_VERSION.to_owned())
                );
                report("done", note);
            }
            Err(e) => {
                logln!("virtual displays: couldn't install the Virtual Display Driver: {e:#}");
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

    if !crate::win::paths::service_mode() || !crate::win::system::elevated() {
        bail!("only Periscope Agent's service can install it: upgrade this computer to Full Access first");
    }
    if crate::win::virtual_display::in_use() {
        bail!("a virtual display is in use: try again once its viewer has left");
    }
    logln!("virtual displays: downloading {URL}");
    report("downloading", "");
    let mut bytes = Vec::new();
    crate::update::download(URL, crate::update::ANSWER_WITHIN, crate::update::DOWNLOAD_WITHIN)
        .context("couldn't download the driver")?
        .into_body()
        .into_reader()
        .take(16 << 20)
        .read_to_end(&mut bytes)
        .context("couldn't download the driver")?;
    let sum: String = Sha256::digest(&bytes).iter().map(|b| format!("{b:02x}")).collect();
    if sum != SHA256 {
        bail!("the downloaded driver isn't the one expected (its checksum differs), so it wasn't installed");
    }
    // In a folder of its own in the agent's (ProgramData), only
    // administrators', so nothing can swap a file before Windows takes it.
    let dir = crate::os::config_dir().join("display-driver");
    let _ = std::fs::remove_dir_all(&dir);
    crate::win::system::lock_down(&dir)?;
    let mut archive = zip::ZipArchive::new(std::io::Cursor::new(bytes)).context("the driver's zip couldn't be read")?;
    let mut inf = None;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        // Its files only, by name, flat: nothing outside the folder.
        let Some(name) = entry.enclosed_name().and_then(|p| p.file_name().map(std::ffi::OsStr::to_owned)) else { continue };
        if entry.is_dir() {
            continue;
        }
        let path = dir.join(&name);
        let mut data = Vec::new();
        entry.read_to_end(&mut data)?;
        std::fs::write(&path, data).with_context(|| format!("couldn't save {}", path.display()))?;
        if name.to_string_lossy().eq_ignore_ascii_case("MttVDD.inf") {
            inf = Some(path);
        }
    }
    let inf = inf.context("the driver's zip has no MttVDD.inf")?;
    report("installing", "");
    // One may have started while it downloaded (one asked for just before).
    if crate::win::virtual_display::in_use() {
        let _ = std::fs::remove_dir_all(&dir);
        bail!("a virtual display is in use: try again once its viewer has left");
    }
    crate::win::display_driver::adopt_settings()?;
    let was_on = crate::win::display_driver::enabled();
    let reboot = crate::win::display_driver::install(&inf);
    let _ = std::fs::remove_dir_all(&dir);
    let reboot = reboot?;
    // Off until a viewer asks for a display (a new device comes on with a
    // monitor); one someone had on stays on.
    if !was_on && let Err(e) = crate::win::display_driver::set_enabled(false) {
        logln!("virtual displays: couldn't turn the new driver's device off: {e:#}");
    }
    Ok(if reboot { "Restart Windows to finish." } else { "" })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_compare_by_number() {
        assert!(older("11.30.4.0", "11.30.4.434"));
        assert!(older("10.0.0.1", "11.30.4.434"));
        assert!(!older("11.30.4.434", "11.30.4.434"));
        assert!(!older("12.0", "11.30.4.434"));
    }
}
