//! Blocking the keyboard and mouse at the computer while someone helps
//! (Block Input, "B 1"): only the viewer's input works there until they turn
//! it off, leave, or someone at the computer presses Ctrl+Alt+Del, which
//! always takes them back. Only for a viewer who owns the computer or is an
//! admin (rights::BLOCK, from the server), and only where this computer can:
//! the Windows service (BlockInput, see win/input.rs) and the Linux service
//! on X11 (the physical devices grabbed, see capture/x11.rs). Whoever's at
//! the computer is told, and so is the server (Activity).
//!
//! The platform's input thread does it and says how it went here
//! ([said]); the stream loop passes that on ([take]).

use std::sync::Mutex;

use periscope_stream::wire::InputBlock;

/// What the platform says: one of the viewer's states, or [Said::Ended].
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Said {
    State(InputBlock),
    /// Working again, not as anyone asked: the capture started again (the
    /// screen changed), or blocking stopped working after it had.
    Ended,
}

/// What the platform said, not yet passed on.
static SAID: Mutex<Vec<Said>> = Mutex::new(Vec::new());

/// Said by the platform's input thread: blocked, working again, taken back
/// at the computer, or couldn't be.
pub fn said(state: InputBlock) {
    SAID.lock().unwrap().push(Said::State(state));
    crate::serve::ring();
}

/// Said by the platform's input thread: see [Said::Ended].
pub fn ended() {
    SAID.lock().unwrap().push(Said::Ended);
    crate::serve::ring();
}

/// What the platform said since last asked, in order.
pub fn take() -> Vec<Said> {
    std::mem::take(&mut *SAID.lock().unwrap())
}

/// The session is read through DRM/KMS (Wayland, a greeter), where blocking
/// isn't possible yet: set by that backend as it starts.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub static ON_DRM: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// For the server's Activity: blocked or working again, by whom, and how
/// ("viewer", "computer": Ctrl+Alt+Del there, "left": the viewer went).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Told {
    pub on: bool,
    pub by: String,
    pub how: &'static str,
}

/// Waiting for the server (a few at most, when there's none).
static FOR_SERVER: Mutex<Vec<Told>> = Mutex::new(Vec::new());

/// [told] kept for the server.
pub fn tell_server(told: Told) {
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 20 {
        q.remove(0);
    }
    q.push(told);
}

/// What's waiting for the server, taken.
pub fn for_server() -> Vec<Told> {
    std::mem::take(&mut *FOR_SERVER.lock().unwrap())
}

/// Whether this computer can block its keyboard and mouse at all (told to
/// viewers as About::block_input, with their right to).
pub fn possible() -> bool {
    #[cfg(windows)]
    {
        crate::win::paths::service_mode()
    }
    #[cfg(target_os = "linux")]
    {
        crate::hostd::system_mode() && !ON_DRM.load(std::sync::atomic::Ordering::Relaxed)
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        false
    }
}

/// Why it can't be done here, said to the viewer.
pub const NOT_HERE: &str = "This computer can't block its keyboard and mouse. It needs Periscope Agent installed for everyone (as a service), and on Linux an X11 session.";

/// Why this viewer can't, said to them.
pub const NOT_YOURS: &str = "Only the computer's owner or an admin can block its keyboard and mouse.";

/// Why one watching can't (Together): it goes with control.
pub const NOT_IN_CONTROL: &str = "Only whoever's in control can block the keyboard and mouse.";

/// Ctrl+Alt+Del, as Linux key codes (what the X server's evdev key codes
/// are, less 8): held together, they take the keyboard and mouse back.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub mod keys {
    pub const LEFT_CTRL: u32 = 29;
    pub const RIGHT_CTRL: u32 = 97;
    pub const LEFT_ALT: u32 = 56;
    pub const RIGHT_ALT: u32 = 100;
    pub const DELETE: u32 = 111;
    pub const KEYPAD_DELETE: u32 = 83;

    /// Whether [held] (Linux key codes down now) is Ctrl+Alt+Del.
    pub fn take_back(held: &[u32]) -> bool {
        let has = |a: u32, b: u32| held.contains(&a) || held.contains(&b);
        has(LEFT_CTRL, RIGHT_CTRL) && has(LEFT_ALT, RIGHT_ALT) && has(DELETE, KEYPAD_DELETE)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ctrl_alt_del_either_side_takes_them_back() {
        assert!(keys::take_back(&[keys::LEFT_CTRL, keys::LEFT_ALT, keys::DELETE]));
        assert!(keys::take_back(&[keys::RIGHT_ALT, keys::RIGHT_CTRL, keys::KEYPAD_DELETE]));
        assert!(!keys::take_back(&[keys::LEFT_CTRL, keys::DELETE]));
        assert!(!keys::take_back(&[keys::LEFT_ALT, keys::DELETE, 30]));
    }

    #[test]
    fn what_the_platform_says_is_passed_on_in_order() {
        take();
        said(InputBlock::On);
        said(InputBlock::TakenBack);
        assert_eq!(take(), vec![Said::State(InputBlock::On), Said::State(InputBlock::TakenBack)]);
        assert!(take().is_empty());
    }
}
