//! Where things are on Windows: the program in the person's own Programs
//! folder (no administrator needed), its settings in their AppData, and
//! their home and Downloads folders.

use std::path::PathBuf;

use windows::Win32::System::Com::CoTaskMemFree;
use windows::Win32::UI::Shell::{FOLDERID_Downloads, KF_FLAG_DEFAULT, SHGetKnownFolderPath};

/// The installed program's folder: %LOCALAPPDATA%\Programs\Periscope Agent.
pub fn install_dir() -> PathBuf {
    local_data().join("Programs").join("Periscope Agent")
}

/// The installed program.
pub fn installed_exe() -> PathBuf {
    install_dir().join("periscope-agent.exe")
}

/// Whether this running program is the installed copy (started at sign-in),
/// as against a test run or a help session from a terminal.
pub fn is_installed_copy() -> bool {
    std::env::current_exe().ok().and_then(|e| e.parent().map(PathBuf::from)).is_some_and(|dir| {
        dir.to_string_lossy().eq_ignore_ascii_case(&install_dir().to_string_lossy())
    })
}

fn local_data() -> PathBuf {
    std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(|| home().join("AppData").join("Local"))
}

/// Settings: %APPDATA%\Periscope Agent, which only they can read.
pub fn config_dir() -> PathBuf {
    std::env::var_os("APPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| home().join("AppData").join("Roaming"))
        .join("Periscope Agent")
}

pub fn cache_dir() -> PathBuf {
    local_data().join("Periscope Agent").join("cache")
}

/// The log the installed agent writes, for Diagnostics.
pub fn log_file() -> PathBuf {
    local_data().join("Periscope Agent").join("agent.log")
}

/// Their profile folder (C:\Users\them).
pub fn home() -> PathBuf {
    std::env::var_os("USERPROFILE").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(r"C:\"))
}

/// Their Downloads folder, wherever they've moved it.
pub fn downloads() -> PathBuf {
    // SAFETY: the path Windows allocates is copied, then freed.
    let found = unsafe {
        SHGetKnownFolderPath(&FOLDERID_Downloads, KF_FLAG_DEFAULT, None).ok().map(|p| {
            let path = p.to_string().ok().map(PathBuf::from);
            CoTaskMemFree(Some(p.0.cast()));
            path
        })
    };
    match found.flatten() {
        Some(p) if p.is_dir() => p,
        _ => {
            let plain = home().join("Downloads");
            if plain.is_dir() { plain } else { home() }
        }
    }
}
