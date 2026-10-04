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
