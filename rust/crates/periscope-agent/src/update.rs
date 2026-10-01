//! Updating this agent when its Periscope Server says to: the server's
//! build is downloaded, checked against the checksum the server gave, and
//! put in place of this program, which then starts again as it (the same
//! process, so a service stays running). Never while someone's connected:
//! it waits until nobody is.

use std::io::Read as _;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use anyhow::{Context, Result, bail};
use sha2::{Digest, Sha256};

use crate::settings::Status;

/// This program's own checksum, which says which build it is.
pub fn build() -> &'static str {
    static BUILD: OnceLock<String> = OnceLock::new();
    BUILD.get_or_init(|| {
        std::env::current_exe()
            .and_then(std::fs::read)
            .map(|bytes| hex(&Sha256::digest(bytes)))
            .unwrap_or_default()
    })
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

static UNDER_WAY: AtomicBool = AtomicBool::new(false);

/// Starts updating from [url] (the server's build), which must have
/// [sha256]; nothing if it's this build already, or an update is under way.
pub fn start(url: String, sha256: String, status: Arc<Mutex<Status>>) {
    if sha256.eq_ignore_ascii_case(build()) {
        eprintln!("update: this is that build already");
        return;
    }
    if UNDER_WAY.swap(true, Ordering::SeqCst) {
        return;
    }
    let _ = std::thread::Builder::new().name("update".into()).spawn(move || {
        if let Err(e) = update(&url, &sha256, &status) {
            eprintln!("update failed: {e:#}");
            UNDER_WAY.store(false, Ordering::SeqCst);
        }
    });
}

fn update(url: &str, sha256: &str, status: &Mutex<Status>) -> Result<()> {
    let exe = std::env::current_exe().context("can't find this program")?;
    eprintln!("update: downloading {url}");
    let mut body = Vec::new();
    ureq::get(url)
        .call()
        .with_context(|| format!("couldn't download {url}"))?
        .into_body()
        .into_reader()
        .take(200 << 20)
        .read_to_end(&mut body)?;
    let got = hex(&Sha256::digest(&body));
    if !got.eq_ignore_ascii_case(sha256) {
        bail!("the download isn't the build the server named (checksum {got})");
    }
    // Beside this program, so putting it in place is one rename.
    let new = exe.with_extension("new");
    std::fs::write(&new, &body).with_context(|| format!("can't write {}", new.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(&new, std::fs::Permissions::from_mode(0o755))?;
    }
    // Nobody's session is cut short for it.
    let mut said = false;
    while status.lock().unwrap().viewer.is_some() {
        if !said {
            eprintln!("update: waiting until nobody's connected");
            said = true;
        }
        std::thread::sleep(Duration::from_secs(5));
    }
    // Windows won't write over a running program, but will rename it: the
    // old one is moved aside (and cleared away by the next update).
    #[cfg(windows)]
    {
        let old = exe.with_extension("old");
        let _ = std::fs::remove_file(&old);
        std::fs::rename(&exe, &old).with_context(|| format!("can't move {} aside", exe.display()))?;
    }
    std::fs::rename(&new, &exe).with_context(|| format!("can't replace {}", exe.display()))?;
    eprintln!("update: in place, starting again");
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt as _;
        let err = std::process::Command::new(&exe).args(std::env::args_os().skip(1)).exec();
        bail!("couldn't start the new build: {err}")
    }
    #[cfg(windows)]
    {
        // The new build started beside this one, which then ends.
        std::process::Command::new(&exe)
            .args(std::env::args_os().skip(1))
            .spawn()
            .context("couldn't start the new build")?;
        std::process::exit(0)
    }
}
