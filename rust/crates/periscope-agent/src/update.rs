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

/// Whether [bytes] are an executable for this operating system and
/// processor: a Windows x64 program (PE, machine x86-64) or a Linux one
/// (ELF, this machine's architecture).
fn runs_here(bytes: &[u8]) -> bool {
    #[cfg(windows)]
    {
        // "MZ", then the offset of the "PE\0\0" header (at 0x3c), whose
        // machine field is 0x8664 for x64.
        if bytes.len() < 0x40 || &bytes[..2] != b"MZ" {
            return false;
        }
        let pe = u32::from_le_bytes([bytes[0x3c], bytes[0x3d], bytes[0x3e], bytes[0x3f]]) as usize;
        bytes.get(pe..pe + 6).is_some_and(|h| &h[..4] == b"PE\0\0" && u16::from_le_bytes([h[4], h[5]]) == 0x8664)
    }
    #[cfg(unix)]
    {
        // "\x7fELF", with the machine at byte 18: 62 is x86-64, 183 aarch64.
        let want: u16 = if cfg!(target_arch = "aarch64") { 183 } else { 62 };
        bytes.len() > 20 && &bytes[..4] == b"\x7fELF" && u16::from_le_bytes([bytes[18], bytes[19]]) == want
    }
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
    // Whatever the server named, never put in place a program this computer
    // can't run: it would leave the agent dead with nothing to start again.
    if !runs_here(&body) {
        bail!("the download isn't a program for this computer (the server sent another platform's build)");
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_program_for_this_platform_is_taken() {
        assert!(!runs_here(b""));
        assert!(!runs_here(b"<html>Not found</html>"));
        #[cfg(unix)]
        {
            let mut elf = vec![0u8; 64];
            elf[..4].copy_from_slice(b"\x7fELF");
            let machine: u16 = if cfg!(target_arch = "aarch64") { 183 } else { 62 };
            elf[18..20].copy_from_slice(&machine.to_le_bytes());
            assert!(runs_here(&elf));
            // Another processor's, or a Windows program.
            elf[18..20].copy_from_slice(&40u16.to_le_bytes());
            assert!(!runs_here(&elf));
            assert!(!runs_here(b"MZ\x90\0\x03\0\0\0"));
        }
        #[cfg(windows)]
        {
            let mut pe = vec![0u8; 0x100];
            pe[..2].copy_from_slice(b"MZ");
            pe[0x3c] = 0x80;
            pe[0x80..0x84].copy_from_slice(b"PE\0\0");
            pe[0x84..0x86].copy_from_slice(&0x8664u16.to_le_bytes());
            assert!(runs_here(&pe));
            // A Linux program is not.
            assert!(!runs_here(b"\x7fELF\x02\x01\x01\0\0\0\0\0\0\0\0\0\x03\0\x3e\0"));
        }
    }
}
