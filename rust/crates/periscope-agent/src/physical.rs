//! The person at the computer always wins (Together; Parsec's way): their
//! own mouse or keyboard, used while someone's in control from afar,
//! pauses that person's input for a moment ([HOLD]) and is said to everyone
//! ("{name} at the computer moved the mouse"). Told apart from this agent's
//! own input where the system can tell:
//!
//! - Windows: low-level mouse and keyboard hooks, whose events from
//!   SendInput (this agent's, and any other program's) are marked injected.
//!   On the desktop that has the input, followed as it changes.
//! - X11: XInput 2's raw events, each from the device it came from; this
//!   agent types and clicks through XTEST's own devices, which are left out.
//! - Wayland: no way to tell (the portal's input and the person's look the
//!   same to a program), so nothing is paused; the docs say so.

use std::sync::atomic::{AtomicBool, AtomicU64, AtomicU8, Ordering};
use std::sync::OnceLock;
use std::time::{Duration, Instant};

/// How long input from afar waits after the person at the computer last
/// used their own mouse or keyboard.
pub const HOLD: Duration = Duration::from_millis(1500);
/// A new burst at the computer is said again only after this long.
pub const SAY_EVERY: Duration = Duration::from_secs(10);

const MOUSE: u8 = 1;
const KEYBOARD: u8 = 2;

/// When the person here last used their own mouse or keyboard (ms on
/// [clock]; 0: never), and which.
static LAST: AtomicU64 = AtomicU64::new(0);
static WHAT: AtomicU8 = AtomicU8::new(0);
static STARTED: AtomicBool = AtomicBool::new(false);

fn clock() -> u64 {
    static EPOCH: OnceLock<Instant> = OnceLock::new();
    EPOCH.get_or_init(Instant::now).elapsed().as_millis() as u64 + 1
}

/// The person here used their mouse ([keyboard] false) or keyboard.
pub fn used(keyboard: bool) {
    LAST.store(clock(), Ordering::Relaxed);
    WHAT.store(if keyboard { KEYBOARD } else { MOUSE }, Ordering::Relaxed);
}

/// Whether input from afar waits now.
pub fn holding() -> bool {
    let last = LAST.load(Ordering::Relaxed);
    last != 0 && clock().saturating_sub(last) < HOLD.as_millis() as u64
}


/// Watched from now on, where it can be (once; a no-op elsewhere).
pub fn start() {
    if STARTED.swap(true, Ordering::Relaxed) {
        return;
    }
    #[cfg(windows)]
    win::start();
    #[cfg(target_os = "linux")]
    if std::env::var_os("WAYLAND_DISPLAY").is_none()
        && let Some(display) = std::env::var_os("DISPLAY")
    {
        x11::start(display.to_string_lossy().into_owned(), None);
    }
}

/// Watched on X11 [display] (with its [auth] file), for an agent that
/// captures it itself (the system service at the sign-in screen).
#[cfg(target_os = "linux")]
pub fn start_x11(display: String, auth: Option<std::path::PathBuf>) {
    if !STARTED.swap(true, Ordering::Relaxed) {
        x11::start(display, auth);
    }
}

/// What the stream loop says of it: a burst starting.
#[derive(Default)]
pub struct Watch {
    was: bool,
    said: Option<Instant>,
}

impl Watch {
    /// Some("mouse" or "keyboard") when the person here just started using
    /// it, and it hasn't been said for a while.
    pub fn started(&mut self) -> Option<&'static str> {
        let now = holding();
        let fresh = now && !self.was;
        self.was = now;
        if !fresh || self.said.is_some_and(|t| t.elapsed() < SAY_EVERY) {
            return None;
        }
        self.said = Some(Instant::now());
        Some(if WHAT.load(Ordering::Relaxed) == KEYBOARD { "keyboard" } else { "mouse" })
    }
}

/// Whether [ev] from afar still goes while the person here has the
/// computer: only letting go (a key or button up), so nothing stays held.
/// A pen: gone (out of range), or lifted off a stroke it had touching
/// ([pen_touching]); a pen hovering would move the pointer from under the
/// person's mouse.
pub fn passes(ev: &periscope_stream::wire::InputEvent, pen_touching: bool) -> bool {
    use periscope_stream::wire::InputEvent;
    matches!(ev, InputEvent::Button { down: false, .. } | InputEvent::Key { down: false, .. } | InputEvent::Keysym { down: false, .. })
        || matches!(ev, InputEvent::Pen { flags, .. } if *flags == 0 || (pen_touching && flags & periscope_stream::wire::pen::CONTACT == 0))
}

#[cfg(windows)]
mod win {
    use windows::Win32::Foundation::{LPARAM, LRESULT, WPARAM};
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, DispatchMessageW, HHOOK, KBDLLHOOKSTRUCT, LLKHF_INJECTED, LLMHF_INJECTED, MSG, MSLLHOOKSTRUCT, MsgWaitForMultipleObjects,
        PM_REMOVE, PeekMessageW, QS_ALLINPUT, SetWindowsHookExW, TranslateMessage, UnhookWindowsHookEx, WH_KEYBOARD_LL, WH_MOUSE_LL,
    };

    unsafe extern "system" fn mouse(code: i32, w: WPARAM, l: LPARAM) -> LRESULT {
        if code >= 0 {
            // SAFETY: for WH_MOUSE_LL, lParam is an MSLLHOOKSTRUCT.
            let info = unsafe { &*(l.0 as *const MSLLHOOKSTRUCT) };
            if info.flags & LLMHF_INJECTED == 0 {
                super::used(false);
            }
        }
        unsafe { CallNextHookEx(None, code, w, l) }
    }

    unsafe extern "system" fn keyboard(code: i32, w: WPARAM, l: LPARAM) -> LRESULT {
        if code >= 0 {
            // SAFETY: for WH_KEYBOARD_LL, lParam is a KBDLLHOOKSTRUCT.
            let info = unsafe { &*(l.0 as *const KBDLLHOOKSTRUCT) };
            if info.flags.0 & LLKHF_INJECTED.0 == 0 {
                super::used(true);
            }
        }
        unsafe { CallNextHookEx(None, code, w, l) }
    }

    pub fn start() {
        let _ = std::thread::Builder::new().name("physical".into()).spawn(|| {
            loop {
                // A thread with hooks can't move to another desktop: one
                // made again on the desktop that has the input whenever
                // that changes (the sign-in screen, a UAC prompt).
                let _ = crate::win::desktop::follow_input();
                let on = crate::win::desktop::input_name();
                // SAFETY: the hooks are this thread's, taken off before it
                // makes new ones; its messages are pumped while they're on.
                let hooks: Vec<HHOOK> = unsafe {
                    [SetWindowsHookExW(WH_MOUSE_LL, Some(mouse), None, 0), SetWindowsHookExW(WH_KEYBOARD_LL, Some(keyboard), None, 0)]
                        .into_iter()
                        .filter_map(Result::ok)
                        .collect()
                };
                if hooks.is_empty() {
                    logln!("can't tell the person's own mouse and keyboard here: no hooks");
                    return;
                }
                let mut looked = std::time::Instant::now();
                loop {
                    // SAFETY: a message loop of the thread's own.
                    unsafe {
                        let _ = MsgWaitForMultipleObjects(None, false, 500, QS_ALLINPUT);
                        let mut msg = MSG::default();
                        while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                            let _ = TranslateMessage(&msg);
                            DispatchMessageW(&msg);
                        }
                    }
                    if looked.elapsed() > std::time::Duration::from_secs(1) {
                        looked = std::time::Instant::now();
                        if crate::win::desktop::input_name() != on {
                            break;
                        }
                    }
                }
                for h in hooks {
                    // SAFETY: made above, on this thread.
                    let _ = unsafe { UnhookWindowsHookEx(h) };
                }
            }
        });
    }
}

#[cfg(target_os = "linux")]
mod x11 {
    use x11rb::connection::Connection;
    use x11rb::protocol::Event;
    use x11rb::protocol::xinput::{ConnectionExt as _, Device, DeviceType, EventMask, XIEventMask};

    /// Whether a device is one a person holds: a slave keyboard or pointer
    /// that isn't XTEST's (how this agent, and xdotool, type and click).
    pub fn physical(type_: DeviceType, name: &str) -> bool {
        matches!(type_, DeviceType::SLAVE_KEYBOARD | DeviceType::SLAVE_POINTER) && !name.contains("XTEST") && !name.contains("Periscope")
    }

    pub fn start(display: String, auth: Option<std::path::PathBuf>) {
        let _ = std::thread::Builder::new().name("physical".into()).spawn(move || {
            if let Err(e) = watch(&display, auth.as_deref()) {
                logln!("can't tell the person's own mouse and keyboard on {display}: {e:#}");
            }
        });
    }

    fn watch(display: &str, auth: Option<&std::path::Path>) -> anyhow::Result<()> {
        let (conn, _) = crate::capture::x11::connect(display, auth)?;
        let root = conn.setup().roots.first().ok_or_else(|| anyhow::anyhow!("no screen"))?.root;
        conn.xinput_xi_query_version(2, 2)?.reply()?;
        conn.xinput_xi_select_events(
            root,
            &[EventMask {
                deviceid: Device::ALL.into(),
                mask: vec![XIEventMask::RAW_MOTION | XIEventMask::RAW_BUTTON_PRESS | XIEventMask::RAW_KEY_PRESS | XIEventMask::HIERARCHY],
            }],
        )?;
        conn.flush()?;
        let held = |conn: &x11rb::rust_connection::RustConnection| -> anyhow::Result<Vec<u16>> {
            Ok(conn
                .xinput_xi_query_device(Device::ALL)?
                .reply()?
                .infos
                .into_iter()
                .filter(|d| physical(d.type_, &String::from_utf8_lossy(&d.name)))
                .map(|d| d.deviceid)
                .collect())
        };
        let mut people = held(&conn)?;
        logln!("telling the person's own mouse and keyboard from this agent's: {} devices", people.len());
        loop {
            match conn.wait_for_event()? {
                Event::XinputRawMotion(e) | Event::XinputRawButtonPress(e) if people.contains(&e.sourceid) => super::used(false),
                Event::XinputRawKeyPress(e) if people.contains(&e.sourceid) => super::used(true),
                Event::XinputHierarchy(_) => people = held(&conn)?,
                _ => {}
            }
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn xtest_is_this_agent_and_the_rest_are_a_person() {
            assert!(!physical(DeviceType::SLAVE_POINTER, "Virtual core XTEST pointer"));
            assert!(!physical(DeviceType::SLAVE_KEYBOARD, "Virtual core XTEST keyboard"));
            assert!(physical(DeviceType::SLAVE_POINTER, "Logitech USB Optical Mouse"));
            // The viewer's pen (crate::pen) is this agent's too.
            assert!(!physical(DeviceType::SLAVE_POINTER, "Periscope Pen Pen (0)"));
            assert!(physical(DeviceType::SLAVE_KEYBOARD, "AT Translated Set 2 keyboard"));
            assert!(!physical(DeviceType::MASTER_POINTER, "Virtual core pointer"));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use periscope_stream::wire::InputEvent;

    #[test]
    fn the_person_here_wins_for_a_moment_and_is_said_once_a_burst() {
        let mut w = Watch::default();
        assert!(!holding());
        assert_eq!(w.started(), None);
        used(false);
        assert!(holding());
        assert_eq!(w.started(), Some("mouse"));
        // Still going: said once.
        used(true);
        assert_eq!(w.started(), None);
        // Letting go still goes from afar; pressing doesn't.
        assert!(passes(&InputEvent::Key { code: 30, down: false }, false));
        assert!(passes(&InputEvent::Button { code: 0x110, down: false }, false));
        assert!(!passes(&InputEvent::Key { code: 30, down: true }, false));
        assert!(!passes(&InputEvent::Move { x: 0.5, y: 0.5 }, false));
    }

    #[test]
    fn a_pen_from_afar_only_lets_go_while_the_person_here_has_it() {
        use periscope_stream::wire::pen::{CONTACT, IN_RANGE};
        let pen = |flags| InputEvent::Pen { x: 0.5, y: 0.5, pressure: if flags & CONTACT != 0 { 500 } else { 0 }, tilt_x: 0, tilt_y: 0, twist: 0, flags };
        // Gone: always (nothing stays near).
        assert!(passes(&pen(0), false) && passes(&pen(0), true));
        // Lifted off a stroke it had touching: let go.
        assert!(passes(&pen(IN_RANGE), true));
        // Hovering, not having touched: it'd move the pointer from under
        // the person's mouse.
        assert!(!passes(&pen(IN_RANGE), false));
        // Touching, or drawing on: no.
        assert!(!passes(&pen(IN_RANGE | CONTACT), false));
        assert!(!passes(&pen(IN_RANGE | CONTACT), true));
    }
}
