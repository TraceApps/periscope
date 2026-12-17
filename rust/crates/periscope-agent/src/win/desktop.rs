//! Following the desktop that has the keyboard and mouse. Windows keeps the
//! person's desktop, the sign-in and lock screen, and UAC's prompts on
//! different desktops, and a thread sees and drives only the one it's on. A
//! SYSTEM agent can open them all, so its capture and input threads move to
//! whichever has the input (see system.rs). A person's own agent can't open
//! the others, and stays where it is.

use std::cell::RefCell;

use windows::Win32::Foundation::HANDLE;
use windows::Win32::System::StationsAndDesktops::{
    CloseDesktop, GetUserObjectInformationW, HDESK, OpenInputDesktop, SetThreadDesktop, UOI_NAME,
};
use windows::Win32::System::StationsAndDesktops::DESKTOP_CONTROL_FLAGS;
use windows::Win32::System::StationsAndDesktops::DESKTOP_ACCESS_FLAGS;

use super::from_wide;

thread_local! {
    /// The desktop this thread is on now (kept open: a thread's desktop
    /// can't be closed while it's in use) and its name.
    static CURRENT: RefCell<Option<(HDESK, String)>> = const { RefCell::new(None) };
}

/// The screen being watched is a desktop this agent can't reach (the
/// sign-in or lock screen, or an admin prompt), said to the viewer.
pub static OUT_OF_REACH: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Whether the input is on a desktop this process can't open: the lock or
/// sign-in screen, or a UAC prompt, for an agent that isn't the service
/// (only SYSTEM reaches them).
pub fn input_out_of_reach() -> bool {
    // SAFETY: opened and closed at once.
    unsafe {
        match OpenInputDesktop(DESKTOP_CONTROL_FLAGS(0), false, DESKTOP_ACCESS_FLAGS(0x0001)) {
            Ok(d) => {
                let _ = CloseDesktop(d);
                false
            }
            Err(_) => true,
        }
    }
}

/// Moves the calling thread to the desktop that has the input, if it isn't
/// there. True when it moved (the screen it was watching is now another).
/// Quietly stays where it is when that desktop can't be opened.
pub fn follow_input() -> bool {
    // SAFETY: the desktop handle is owned by the thread's slot; the name
    // buffer's length is given.
    unsafe {
        let Ok(input) = OpenInputDesktop(DESKTOP_CONTROL_FLAGS(0), false, DESKTOP_ACCESS_FLAGS(0x1000_0000)) else {
            return false;
        };
        let mut name = [0u16; 128];
        let mut needed = 0u32;
        let _ = GetUserObjectInformationW(
            HANDLE(input.0),
            UOI_NAME,
            Some(name.as_mut_ptr().cast()),
            (name.len() * 2) as u32,
            Some(&mut needed),
        );
        let name = from_wide(&name);
        let same = CURRENT.with(|c| c.borrow().as_ref().is_some_and(|(_, n)| *n == name));
        if same {
            let _ = CloseDesktop(input);
            return false;
        }
        if SetThreadDesktop(input).is_err() {
            let _ = CloseDesktop(input);
            return false;
        }
        let first = CURRENT.with(|c| c.borrow_mut().replace((input, name.clone())));
        // The one left behind can be closed now.
        let moved = first.is_some();
        if let Some((old, old_name)) = first {
            let _ = CloseDesktop(old);
            logln!("desktop: {old_name} -> {name}");
        } else {
            logln!("desktop: on {name}");
        }
        moved
    }
}

/// The name of the desktop the calling thread was moved to, once it has
/// been ([follow_input]).
pub(crate) fn current_name() -> Option<String> {
    CURRENT.with(|c| c.borrow().as_ref().map(|(_, n)| n.clone()))
}

/// The input desktop's name ("Default", "Winlogon", "Screen-saver"), or
/// "?" when it can't be opened.
pub(crate) fn input_name() -> String {
    // SAFETY: opened, named and closed here; the buffer's length is given.
    unsafe {
        let Ok(input) = OpenInputDesktop(DESKTOP_CONTROL_FLAGS(0), false, DESKTOP_ACCESS_FLAGS(0x0001)) else {
            return "?".to_owned();
        };
        let mut name = [0u16; 128];
        let mut needed = 0u32;
        let _ = GetUserObjectInformationW(HANDLE(input.0), UOI_NAME, Some(name.as_mut_ptr().cast()), (name.len() * 2) as u32, Some(&mut needed));
        let _ = CloseDesktop(input);
        from_wide(&name)
    }
}

/// Whether the console's session is locked (None: nobody's signed in, or
/// Windows doesn't say).
pub fn console_locked() -> Option<bool> {
    use windows::Win32::System::RemoteDesktop::{WTS_CURRENT_SERVER_HANDLE, WTSFreeMemory, WTSGetActiveConsoleSessionId, WTSINFOEXW, WTSQuerySessionInformationW, WTSSessionInfoEx};
    use windows::core::PWSTR;
    // SAFETY: Windows' own buffer, read once and freed.
    unsafe {
        let session = WTSGetActiveConsoleSessionId();
        let mut buf = PWSTR::null();
        let mut len = 0u32;
        WTSQuerySessionInformationW(Some(WTS_CURRENT_SERVER_HANDLE), session, WTSSessionInfoEx, &mut buf, &mut len).ok()?;
        if buf.is_null() {
            return None;
        }
        let info = &*(buf.0 as *const WTSINFOEXW);
        // WTS_SESSIONSTATE_LOCK 0, _UNLOCK 1, _UNKNOWN -1.
        let locked = if info.Level == 1 {
            match info.Data.WTSInfoExLevel1.SessionFlags {
                0 => Some(true),
                1 => Some(false),
                _ => None,
            }
        } else {
            None
        };
        WTSFreeMemory(buf.0 as *mut _);
        locked
    }
}

/// What Windows says about the sessions, for a log line when the screen is
/// refused: this process's session and the one on the monitor, how each is
/// connected (at the computer or by Remote Desktop, locked or not), any
/// other active session, and the desktop with the input.
pub fn sessions_said() -> String {
    use windows::Win32::System::RemoteDesktop::{
        ProcessIdToSessionId, WTS_CURRENT_SERVER_HANDLE, WTS_SESSION_INFOW, WTSActive, WTSClientProtocolType, WTSEnumerateSessionsW, WTSFreeMemory,
        WTSGetActiveConsoleSessionId, WTSINFOEXW, WTSQuerySessionInformationW, WTSSessionInfoEx,
    };
    use windows::Win32::System::Threading::GetCurrentProcessId;
    use windows::core::PWSTR;
    let describe = |session: u32| -> String {
        // SAFETY: Windows' own buffers, read once and freed.
        unsafe {
            let mut buf = PWSTR::null();
            let mut len = 0u32;
            let mut parts = Vec::new();
            if WTSQuerySessionInformationW(Some(WTS_CURRENT_SERVER_HANDLE), session, WTSSessionInfoEx, &mut buf, &mut len).is_ok() && !buf.is_null() {
                let info = &*(buf.0 as *const WTSINFOEXW);
                if info.Level == 1 {
                    let l1 = info.Data.WTSInfoExLevel1;
                    // WTS_CONNECTSTATE_CLASS: 0 active, 1 connected, 4 disconnected ...
                    let state = match l1.SessionState.0 {
                        0 => "active".to_owned(),
                        1 => "connected".to_owned(),
                        4 => "disconnected".to_owned(),
                        n => format!("state {n}"),
                    };
                    parts.push(state);
                    // WTS_SESSIONSTATE_LOCK 0, _UNLOCK 1, _UNKNOWN -1.
                    parts.push(match l1.SessionFlags { 0 => "locked", 1 => "unlocked", _ => "lock unknown" }.to_owned());
                    let user = from_wide(&l1.UserName);
                    parts.push(if user.is_empty() { "nobody signed in".to_owned() } else { format!("{user} signed in") });
                }
                WTSFreeMemory(buf.0 as *mut _);
            }
            let mut buf = PWSTR::null();
            if WTSQuerySessionInformationW(Some(WTS_CURRENT_SERVER_HANDLE), session, WTSClientProtocolType, &mut buf, &mut len).is_ok() && !buf.is_null() {
                // 0 at the computer, 2 Remote Desktop.
                let kind = *(buf.0 as *const u16);
                parts.push(match kind { 0 => "at the computer", 2 => "Remote Desktop", _ => "other" }.to_owned());
                WTSFreeMemory(buf.0 as *mut _);
            }
            format!("session {session} ({})", parts.join(", "))
        }
    };
    let mut mine = u32::MAX;
    // SAFETY: plain queries.
    let (console, _) = unsafe { (WTSGetActiveConsoleSessionId(), ProcessIdToSessionId(GetCurrentProcessId(), &mut mine)) };
    let mut said = format!("this agent in {}", describe(mine));
    if console != mine {
        said.push_str(&format!("; on the monitor: {}", if console == u32::MAX { "no session".to_owned() } else { describe(console) }));
    } else {
        said.push_str("; it's the one on the monitor");
    }
    // Others active (someone in by Remote Desktop).
    let mut list: *mut WTS_SESSION_INFOW = std::ptr::null_mut();
    let mut count = 0u32;
    // SAFETY: Windows fills the list and its length; freed below.
    unsafe {
        if WTSEnumerateSessionsW(Some(WTS_CURRENT_SERVER_HANDLE), 0, 1, &mut list, &mut count).is_ok() && !list.is_null() {
            for s in std::slice::from_raw_parts(list, count as usize) {
                if s.State == WTSActive && s.SessionId != mine && s.SessionId != console && s.SessionId != 0 {
                    said.push_str(&format!("; also active: {}", describe(s.SessionId)));
                }
            }
            WTSFreeMemory(list.cast());
        }
    }
    said.push_str(&format!("; input on {}", input_name()));
    said
}

/// Keeps the computer and its display awake while the screen is watched,
/// until dropped: a computer woken over the network is otherwise put back
/// to sleep after a couple of minutes with nobody at it, viewer or not, and
/// its display may be left off.
pub struct KeptAwake;

impl KeptAwake {
    pub fn new() -> Self {
        use windows::Win32::System::Power::{ES_CONTINUOUS, ES_DISPLAY_REQUIRED, ES_SYSTEM_REQUIRED, SetThreadExecutionState};
        // SAFETY: this thread's own request, undone when dropped.
        unsafe { SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED) };
        Self
    }
}

impl Drop for KeptAwake {
    fn drop(&mut self) {
        use windows::Win32::System::Power::{ES_CONTINUOUS, SetThreadExecutionState};
        // SAFETY: as above.
        unsafe { SetThreadExecutionState(ES_CONTINUOUS) };
    }
}

/// Turns the display on, as someone at the computer would: the pointer
/// moved a pixel and back. Woken over the network, Windows leaves the
/// display off and the session locked without showing its lock screen,
/// and refuses everyone the screen (the service too) until it's on.
pub fn wake_display() {
    use windows::Win32::UI::Input::KeyboardAndMouse::{INPUT, INPUT_0, INPUT_MOUSE, MOUSEEVENTF_MOVE, MOUSEINPUT, SendInput};
    let mv = |dx: i32| INPUT {
        r#type: INPUT_MOUSE,
        Anonymous: INPUT_0 { mi: MOUSEINPUT { dx, dy: 0, mouseData: 0, dwFlags: MOUSEEVENTF_MOVE, time: 0, dwExtraInfo: 0 } },
    };
    // SAFETY: two inputs, sized as asked.
    unsafe { SendInput(&[mv(1), mv(-1)], std::mem::size_of::<INPUT>() as i32) };
}
