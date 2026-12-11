//! Which start of the computer this is, and whether it's in Safe Mode, for
//! the server (the hello's `boot` and `safe_mode`): Restart and Reconnect
//! waits for a NEW start, not the old one still on its way down, and a
//! session in Safe Mode says so.
//!
//! `PERISCOPE_BOOT_ID` set to anything stands in for the computer's own (for
//! tests and the rig, whose agent is restarted rather than the machine).

use std::sync::OnceLock;

/// This start of the computer, in a word that's the same for every agent
/// process started since it booted and different after the next boot. None
/// where it can't be told.
pub fn id() -> Option<String> {
    static ID: OnceLock<Option<String>> = OnceLock::new();
    ID.get_or_init(|| {
        if let Some(given) = std::env::var("PERISCOPE_BOOT_ID").ok().filter(|v| !v.trim().is_empty()) {
            return Some(given.trim().to_owned());
        }
        read()
    })
    .clone()
}

/// Linux: the kernel's own random id, made at each boot.
#[cfg(target_os = "linux")]
fn read() -> Option<String> {
    std::fs::read_to_string("/proc/sys/kernel/random/boot_id").ok().map(|s| s.trim().to_owned()).filter(|s| !s.is_empty())
}

/// Windows: its count of boots (BootId, one more each start), else when it
/// started, from how long it has been up, to ten seconds (the same for
/// every process since, give or take the clock's own corrections).
#[cfg(windows)]
fn read() -> Option<String> {
    use windows::Win32::System::Registry::{HKEY_LOCAL_MACHINE, RRF_RT_REG_DWORD, RegGetValueW};
    use windows::Win32::System::SystemInformation::GetTickCount64;
    use windows::core::PCWSTR;
    let key = crate::win::wide(r"SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters");
    let name = crate::win::wide("BootId");
    let mut value = 0u32;
    let mut size = 4u32;
    // SAFETY: a DWORD read into a DWORD.
    let read = unsafe { RegGetValueW(HKEY_LOCAL_MACHINE, PCWSTR(key.as_ptr()), PCWSTR(name.as_ptr()), RRF_RT_REG_DWORD, None, Some((&raw mut value).cast()), Some(&mut size)) };
    if read.is_ok() {
        return Some(format!("w{value}"));
    }
    // SAFETY: no arguments.
    let up = unsafe { GetTickCount64() } / 1000;
    Some(format!("t{}", crate::access::now().saturating_sub(up) / 10 * 10))
}

#[cfg(not(any(target_os = "linux", windows)))]
fn read() -> Option<String> {
    None
}

/// Whether the computer started in Safe Mode (Windows; nowhere else has it).
pub fn safe_mode() -> bool {
    #[cfg(windows)]
    {
        crate::win::safe_mode::active()
    }
    #[cfg(not(windows))]
    {
        false
    }
}

/// Whether Restart in Safe Mode can be asked of this agent: Windows, run as
/// the service (only it is started in Safe Mode, so the computer comes back
/// to Periscope), and not a help session.
pub fn can_restart_safe(help: bool) -> bool {
    cfg!(windows) && !help && crate::server::runs_as(false) == "service"
}

#[cfg(test)]
mod tests {
    #[cfg(target_os = "linux")]
    #[test]
    fn the_same_start_says_the_same_word() {
        // The kernel's, read twice (or the rig's stand-in): never empty, and
        // the same each time this process asks.
        let a = super::id().expect("a boot id");
        assert!(!a.is_empty());
        assert_eq!(super::id(), Some(a));
    }
}
