//! Restart in Safe Mode (with Networking), from the service.
//!
//! Windows starts only the services listed under
//! `HKLM\SYSTEM\CurrentControlSet\Control\SafeBoot\Network` in Safe Mode
//! with Networking: the service is listed there (its default value
//! "Service"), so the computer comes back to Periscope. Boot Configuration's
//! `safeboot network` on the current entry makes the next start Safe Mode;
//! the service deletes it again the moment it starts in Safe Mode, before
//! anything that could fail, so the start after that is normal and a
//! computer can never get stuck restarting into Safe Mode.

use std::process::{Command, Stdio};

use anyhow::{Context as _, Result, ensure};
use windows::Win32::System::Registry::{HKEY, HKEY_LOCAL_MACHINE, KEY_WRITE, REG_OPTION_NON_VOLATILE, REG_SZ, RegCloseKey, RegCreateKeyExW, RegDeleteKeyW, RegSetValueExW};
use windows::Win32::UI::WindowsAndMessaging::{GetSystemMetrics, SM_CLEANBOOT};
use windows::core::PCWSTR;

use super::wide;

/// The key that lets the service start in Safe Mode with Networking.
pub fn safe_boot_key() -> String {
    format!(r"SYSTEM\CurrentControlSet\Control\SafeBoot\Network\{}", super::system::SERVICE_NAME)
}

/// Whether this start is Safe Mode (1) or Safe Mode with Networking (2).
pub fn active() -> bool {
    // SAFETY: plain query.
    unsafe { GetSystemMetrics(SM_CLEANBOOT) != 0 }
}

/// Windows' bcdedit, from its own folder (never one found on PATH first).
fn bcdedit() -> Command {
    let root = std::env::var_os("SystemRoot").map_or_else(|| std::path::PathBuf::from(r"C:\Windows"), std::path::PathBuf::from);
    let mut cmd = Command::new(root.join("System32").join("bcdedit.exe"));
    cmd.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
    use std::os::windows::process::CommandExt;
    cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    cmd
}

fn run(mut cmd: Command, what: &str) -> Result<()> {
    let out = cmd.output().with_context(|| format!("couldn't run bcdedit to {what}"))?;
    let said = String::from_utf8_lossy(&out.stdout).trim().to_owned() + String::from_utf8_lossy(&out.stderr).trim();
    ensure!(out.status.success(), "bcdedit couldn't {what}: {}", said.lines().next().unwrap_or("").trim());
    Ok(())
}

/// The next start is normal again. Run first thing when the service or its
/// worker starts in Safe Mode; Ok(false) when this start isn't Safe Mode
/// (nothing to do), Ok(true) once cleared.
pub fn clear_if_active() -> Result<bool> {
    if !active() {
        return Ok(false);
    }
    clear()?;
    Ok(true)
}

/// Deletes `safeboot` from the current boot entry. "The element data
/// type specified is not recognized, or does not apply" (it isn't set) is
/// fine: there was nothing to clear.
pub fn clear() -> Result<()> {
    let mut cmd = bcdedit();
    cmd.args(["/deletevalue", "{current}", "safeboot"]);
    let out = cmd.output().context("couldn't run bcdedit to clear Safe Mode")?;
    if out.status.success() {
        return Ok(());
    }
    // Not set: the query says so.
    let mut query = bcdedit();
    query.args(["/enum", "{current}"]);
    if let Ok(q) = query.output()
        && q.status.success()
        && !String::from_utf8_lossy(&q.stdout).lines().any(|l| l.trim_start().starts_with("safeboot"))
    {
        return Ok(());
    }
    let said = String::from_utf8_lossy(&out.stdout).trim().to_owned() + String::from_utf8_lossy(&out.stderr).trim();
    anyhow::bail!("bcdedit couldn't clear Safe Mode: {}", said.lines().next().unwrap_or("").trim())
}

/// Lists the service for Safe Mode with Networking and sets the next start
/// to it. Err (with both undone) when either can't be done.
pub fn arm() -> Result<()> {
    let key = wide(&safe_boot_key());
    let value: Vec<u8> = "Service".encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect();
    let mut hkey = HKEY::default();
    // SAFETY: a key made, written and closed here.
    unsafe {
        RegCreateKeyExW(HKEY_LOCAL_MACHINE, PCWSTR(key.as_ptr()), None, PCWSTR::null(), REG_OPTION_NON_VOLATILE, KEY_WRITE, None, &mut hkey, None)
            .ok()
            .context("couldn't list the service for Safe Mode")?;
        let set = RegSetValueExW(hkey, PCWSTR::null(), None, REG_SZ, Some(&value));
        let _ = RegCloseKey(hkey);
        set.ok().context("couldn't list the service for Safe Mode")?;
    }
    let mut cmd = bcdedit();
    cmd.args(["/set", "{current}", "safeboot", "network"]);
    if let Err(e) = run(cmd, "set Safe Mode for the next start") {
        disarm();
        return Err(e);
    }
    Ok(())
}

/// Undoes [arm]: the next start normal, the service no longer listed.
/// Best effort (for a restart that couldn't be started, and uninstall).
pub fn disarm() {
    if let Err(e) = clear() {
        logln!("{e:#}");
    }
    forget_key();
}

/// Removes the service's Safe Mode listing (uninstall, and [disarm]).
pub fn forget_key() {
    let key = wide(&safe_boot_key());
    // SAFETY: deleting a key by name; one that isn't there is an error ignored.
    let _ = unsafe { RegDeleteKeyW(HKEY_LOCAL_MACHINE, PCWSTR(key.as_ptr())) };
}

/// On a Windows test machine, as an administrator, never in Safe Mode
/// (they set and clear this computer's next start):
/// `periscope_agent-*.exe --ignored --test-threads=1 safe_mode`.
#[cfg(test)]
mod tests {
    use super::*;

    fn next_start_is_safe() -> bool {
        let out = bcdedit().args(["/enum", "{current}"]).output().unwrap();
        assert!(out.status.success(), "bcdedit /enum needs an administrator");
        String::from_utf8_lossy(&out.stdout).lines().any(|l| l.trim_start().starts_with("safeboot"))
    }

    fn listed() -> bool {
        Command::new("reg").args(["query", &format!(r"HKLM\{}", safe_boot_key())]).output().unwrap().status.success()
    }

    #[test]
    #[ignore = "sets and clears this computer's next start: a test VM only"]
    fn arm_sets_both_and_disarm_takes_both_away() {
        assert!(!active(), "not in Safe Mode");
        assert!(!next_start_is_safe(), "no Safe Mode set before");
        arm().unwrap();
        assert!(next_start_is_safe(), "bcdedit: safeboot on the current entry");
        assert!(listed(), "the service listed for Safe Mode with Networking");
        disarm();
        assert!(!next_start_is_safe(), "bcdedit: safeboot gone");
        assert!(!listed(), "the listing gone");
        // Nothing to clear is fine, and clearing when not in Safe Mode does nothing.
        clear().unwrap();
        assert!(!clear_if_active().unwrap());
    }
}
