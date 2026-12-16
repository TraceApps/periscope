//! Windows: the screen through DXGI's desktop duplication, input through
//! SendInput, sound through WASAPI, the clipboard, the tray icon, asking
//! at the computer, and the service that keeps it running for whoever is
//! signed in (and at the sign-in screen, and through UAC's prompts).
//!
//! Each module stands in for Linux's of the same name, with the same API.

pub mod about;
pub mod approve;
pub mod audio;
pub mod capture;
pub mod clipboard;
pub mod desktop;
pub mod display_driver;
pub mod gamepad;
pub mod gpu;
pub mod input;
pub mod lock;
pub mod machine;
pub mod paths;
pub mod pen;
pub mod privacy_sound;
pub mod safe_mode;
pub mod service;
pub mod session;
pub mod system;
pub mod tray;
pub mod virtual_display;

/// A Rust string as Windows takes it: UTF-16, ending in a zero.
pub fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

/// A zero-ended UTF-16 buffer as a Rust string.
pub fn from_wide(w: &[u16]) -> String {
    let end = w.iter().position(|c| *c == 0).unwrap_or(w.len());
    String::from_utf16_lossy(&w[..end])
}

/// One of Windows' known folders (Start menu, Downloads) as a path.
pub fn known_folder(id: &windows::core::GUID) -> Option<std::path::PathBuf> {
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{KF_FLAG_DEFAULT, SHGetKnownFolderPath};
    // SAFETY: the path Windows allocates is copied, then freed.
    unsafe {
        SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, None).ok().and_then(|p| {
            let path = p.to_string().ok().map(std::path::PathBuf::from);
            CoTaskMemFree(Some(p.0.cast()));
            path
        })
    }
}
