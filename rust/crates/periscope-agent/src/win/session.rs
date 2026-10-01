//! Who's at the computer. The agent runs as the signed-in person, in their
//! own session (started with them, see service.rs), so what it does is
//! theirs: the browser it opens, the files it saves.

use windows::Win32::Foundation::HWND;
use windows::Win32::System::WindowsProgramming::GetUserNameW;
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
use windows::core::{PCWSTR, PWSTR};

use super::{from_wide, wide};

/// The signed-in person's username.
pub fn user_name() -> Option<String> {
    let mut buf = [0u16; 257];
    let mut len = buf.len() as u32;
    // SAFETY: the buffer's length is given.
    unsafe { GetUserNameW(Some(PWSTR(buf.as_mut_ptr())), &mut len) }.ok()?;
    Some(from_wide(&buf)).filter(|n| !n.is_empty())
}

/// Opens [url] in their default browser.
pub fn open_url(url: &str) {
    if !(url.starts_with("http://") || url.starts_with("https://")) {
        return;
    }
    let (verb, target) = (wide("open"), wide(url));
    // SAFETY: plain strings that outlive the call.
    unsafe {
        ShellExecuteW(Some(HWND::default()), PCWSTR(verb.as_ptr()), PCWSTR(target.as_ptr()), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL);
    }
}
