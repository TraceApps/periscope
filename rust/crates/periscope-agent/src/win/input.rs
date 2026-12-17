//! The viewer's pointer and keyboard on Windows, through SendInput, as if
//! from a mouse and keyboard plugged in here.
//!
//! Keys come as Linux key codes (what the viewers send every agent), which
//! are turned into the keyboard's own scan codes, so the computer's layout
//! applies as it would to a real keyboard. Text typed on a phone comes as
//! characters (keysyms) and goes in as those characters, whatever the
//! layout.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use periscope_stream::wire::InputEvent;
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::{
    GetSystemMetrics, SM_CXVIRTUALSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN, WHEEL_DELTA,
};

use crate::capture::{InputTally, Monitor, View, locate, point_virtual};
use crate::virtual_display::VirtualDisplay;

/// Starts taking the viewer's input for [monitors]; it ends with the
/// sender.
pub fn start(
    monitors: Arc<Vec<Monitor>>,
    view: Arc<Mutex<View>>,
    virtual_display: Arc<Mutex<Option<VirtualDisplay>>>,
    alive: Arc<AtomicBool>,
) -> tokio::sync::mpsc::UnboundedSender<InputEvent> {
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    let _ = std::thread::Builder::new().name("input".into()).spawn(move || {
        let mut heard = InputTally::default();
        let mut keys = Keys::default();
        let mut moved = (0.0f64, 0.0f64);
        let mut desktop_checked = std::time::Instant::now() - std::time::Duration::from_secs(1);
        let mut held = None;
        let mut blocked = Blocked::default();
        // The viewer's pen (see crate::pen): made as it first comes near;
        // the mouse where it can't be.
        let mut pen: Option<super::pen::Pen> = None;
        let mut pen_refused = false;
        let mut pen_mouse = crate::pen::AsMouse::default();
        // When the pen last said anything (a hovering pen that goes quiet
        // has gone: crate::pen::HOVER_GONE).
        let mut pen_fed = std::time::Instant::now();
        // In the monitors' own pixels (physical, as DXGI's are), whatever
        // the display scaling: the pen's place and the mouse's are those.
        // SAFETY: this thread's own setting.
        unsafe {
            use windows::Win32::UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetThreadDpiAwarenessContext};
            let _ = SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }
        loop {
            let hovering = pen.as_ref().is_some_and(|p| pen_hovering(p.was()));
            let ev = match held.take() {
                Some(ev) => ev,
                None => match next(&mut rx, hovering.then_some(pen_fed)) {
                    Next::Event(ev) => ev,
                    // Quiet too long while hovering: out of range.
                    Next::Quiet => {
                        if let Some(p) = &mut pen {
                            let _ = p.sample(0, 0, 0, 0, 0, 0, 0);
                        }
                        continue;
                    }
                    Next::Closed => break,
                },
            };
            let ev = crate::capture::fold_moves(ev, &mut rx, &mut held);
            if !alive.load(Ordering::Relaxed) {
                break;
            }
            // Input goes to the desktop that has it (UAC, the lock screen).
            if desktop_checked.elapsed() > std::time::Duration::from_millis(100) {
                desktop_checked = std::time::Instant::now();
                // The pen is lifted and let go on the desktop it was made
                // on before the thread moves (a synthetic pointer is its
                // desktop's), and made again there as it next comes near.
                if pen.is_some() && super::desktop::current_name().is_some_and(|now| moving_to(&now, &super::desktop::input_name())) {
                    logln!("pen: the desktop changes, so the pen is lifted and made again there");
                    drop(pen.take());
                    pen_refused = false;
                }
                if super::desktop::follow_input() {
                    pen = None;
                    pen_refused = false;
                }
            }
            match ev {
                InputEvent::Move { x, y } => {
                    heard.moves += 1;
                    let v = *view.lock().unwrap();
                    if point_virtual(&virtual_display, monitors.len(), v, x, y) {
                        heard.to_virtual = true;
                        continue;
                    }
                    let Some((node, px, py)) = locate(&monitors, v, x, y) else { continue };
                    let Some(m) = monitors.iter().find(|m| m.node == node) else { continue };
                    heard.last = Some((node, px, py));
                    heard.to_virtual = false;
                    move_to(f64::from(m.x) + px, f64::from(m.y) + py);
                }
                InputEvent::MoveBy { dx, dy } => {
                    heard.nudges += 1;
                    // Whole pixels, the rest kept for the next move.
                    moved.0 += dx;
                    moved.1 += dy;
                    let (ix, iy) = (moved.0.trunc(), moved.1.trunc());
                    moved = (moved.0 - ix, moved.1 - iy);
                    if ix != 0.0 || iy != 0.0 {
                        mouse(ix as i32, iy as i32, 0, MOUSEEVENTF_MOVE);
                    }
                }
                InputEvent::Button { code, down } => {
                    heard.clicks += u32::from(down);
                    button(code as u32, down);
                }
                InputEvent::Wheel { dx, dy } => {
                    // Down is positive from viewers, up is on Windows.
                    if dy != 0 {
                        mouse(0, 0, (-dy * WHEEL_DELTA as i32) as u32, MOUSEEVENTF_WHEEL);
                    }
                    if dx != 0 {
                        mouse(0, 0, (dx * WHEEL_DELTA as i32) as u32, MOUSEEVENTF_HWHEEL);
                    }
                }
                InputEvent::Key { code, down } => {
                    heard.keys += u32::from(down);
                    keys.key(code as u32, down);
                }
                InputEvent::Keysym { sym, down } => keysym(sym as u32, down),
                InputEvent::Pen { x, y, pressure, tilt_x, tilt_y, twist, flags } => {
                    pen_fed = std::time::Instant::now();
                    let v = *view.lock().unwrap();
                    let place = (!point_virtual_check(monitors.len(), v))
                        .then(|| locate(&monitors, v, x, y))
                        .flatten()
                        .and_then(|(node, px, py)| monitors.iter().find(|m| m.node == node).map(|m| (f64::from(m.x) + px, f64::from(m.y) + py)));
                    if pen.is_none() && !pen_refused && flags != 0 {
                        match super::pen::Pen::make() {
                            Ok(p) => {
                                logln!("pen: a synthetic pen for the viewer's pen");
                                pen = Some(p);
                            }
                            Err(e) => {
                                logln!("pen: no synthetic pen ({e}), so the pen is the mouse");
                                pen_refused = true;
                            }
                        }
                    }
                    // A pen, on a monitor shown (a virtual display's pointer
                    // is its own), and no mouse stroke going.
                    let took = match (&mut pen, place) {
                        (Some(p), Some((px, py))) if pen_mouse_free(&pen_mouse) => {
                            pen_took(p.sample(px.round() as i32, py.round() as i32, pressure, tilt_x, tilt_y, twist, flags))
                        }
                        _ => false,
                    };
                    match took {
                        true => heard.moves += 1,
                        // Out of the pen's reach, or Windows wouldn't take
                        // it (that sample goes as the mouse, the stroke
                        // finishing so).
                        false => {
                            // Out of the pen's reach: lifted there, the mouse here.
                            if let Some(p) = &mut pen
                                && p.was() != 0
                            {
                                let _ = p.sample(0, 0, 0, 0, 0, 0, 0);
                            }
                            for m in pen_mouse.events(x, y, flags) {
                                match m {
                                    InputEvent::Move { x, y } => {
                                        if point_virtual(&virtual_display, monitors.len(), v, x, y) {
                                            continue;
                                        }
                                        if let Some((node, px, py)) = locate(&monitors, v, x, y)
                                            && let Some(m) = monitors.iter().find(|m| m.node == node)
                                        {
                                            move_to(f64::from(m.x) + px, f64::from(m.y) + py);
                                        }
                                    }
                                    InputEvent::Button { code, down } => button(code as u32, down),
                                    _ => {}
                                }
                            }
                        }
                    }
                }
                InputEvent::BlockInput(on) => {
                    blocked.set(false, on);
                    continue;
                }
                InputEvent::Privacy(on) => {
                    blocked.set(true, on);
                    continue;
                }
                _ => continue,
            }
            heard.report(&monitors);
        }
        // Nothing left held down when the viewer goes, nor blocked (the
        // capture's ending takes the block with it: said so).
        keys.release_all();
        if let Some(up) = pen_mouse.release()
            && let InputEvent::Button { code, down } = up
        {
            button(code as u32, down);
        }
        drop(pen);
        blocked.end();
    });
    tx
}

/// What the input thread waits for next.
enum Next {
    Event(InputEvent),
    /// A hovering pen said nothing for [crate::pen::HOVER_GONE].
    Quiet,
    Closed,
}

/// The next event; while a pen hovers (last heard at [pen_fed]), waited
/// for only until it's been quiet too long.
fn next(rx: &mut tokio::sync::mpsc::UnboundedReceiver<InputEvent>, pen_fed: Option<std::time::Instant>) -> Next {
    let Some(fed) = pen_fed else {
        return rx.blocking_recv().map_or(Next::Closed, Next::Event);
    };
    loop {
        match rx.try_recv() {
            Ok(ev) => return Next::Event(ev),
            Err(tokio::sync::mpsc::error::TryRecvError::Disconnected) => return Next::Closed,
            Err(tokio::sync::mpsc::error::TryRecvError::Empty) if fed.elapsed() >= crate::pen::HOVER_GONE => return Next::Quiet,
            Err(tokio::sync::mpsc::error::TryRecvError::Empty) => std::thread::sleep(std::time::Duration::from_millis(20)),
        }
    }
}

/// Whether input moves from desktop [now] to [input] (named; "?": one
/// this agent can't open, where it stays).
fn moving_to(now: &str, input: &str) -> bool {
    input != "?" && input != now
}

/// A pen near the screen and not touching it.
fn pen_hovering(flags: u8) -> bool {
    use periscope_stream::wire::pen::{CONTACT, IN_RANGE};
    flags & IN_RANGE != 0 && flags & CONTACT == 0
}

/// Whether Windows took a pen sample (said in the log now and then when
/// it didn't).
fn pen_took(r: windows::core::Result<()>) -> bool {
    match r {
        Ok(()) => true,
        Err(e) => {
            if let Some(skipped) = crate::logs::now_and_then("pen lost", std::time::Duration::from_secs(10)) {
                logln!("pen: Windows took nothing ({e}), so that goes as the mouse{}", crate::logs::more(skipped));
            }
            false
        }
    }
}

/// Whether the virtual display (after the [monitors] monitors) is what's
/// shown: its pointer is its own, and the pen is the mouse there.
fn point_virtual_check(monitors: usize, view: View) -> bool {
    view == View::One(monitors)
}

/// No pen stroke going as the mouse (one finishes as it started).
fn pen_mouse_free(m: &crate::pen::AsMouse) -> bool {
    !m.holding()
}

/// The keyboard and mouse here blocked, by the input thread: Windows lets
/// only the thread that blocked them send input, so it's the one that does.
/// For two reasons, each on or off by itself: Block Keyboard and Mouse
/// (see crate::block) and Privacy Mode (crate::privacy); blocked while
/// either is on. Ctrl+Alt+Del lets them go whatever happens, as does the
/// thread ending; a watcher notices the first and says so for each.
#[derive(Default)]
struct Blocked {
    watcher: Option<(Arc<AtomicBool>, Arc<AtomicBool>, std::thread::JoinHandle<()>)>,
    /// Block Keyboard and Mouse and Privacy Mode, each on or not (the
    /// watcher clears both when they're taken back).
    why: Arc<Mutex<Why>>,
}

#[derive(Default, Clone, Copy)]
struct Why {
    block: bool,
    privacy: bool,
}

impl Why {
    fn any(self) -> bool {
        self.block || self.privacy
    }
}

/// Said for one of the reasons.
fn tell(privacy: bool, state: periscope_stream::wire::InputBlock) {
    use crate::privacy::Held;
    use periscope_stream::wire::InputBlock;
    if !privacy {
        crate::block::said(state);
        return;
    }
    crate::privacy::said(match state {
        InputBlock::On => Held::On,
        InputBlock::Off => Held::Off,
        InputBlock::TakenBack => Held::TakenBack,
        InputBlock::Refused(why) => Held::Refused(why),
    });
}

impl Blocked {
    /// Block Keyboard and Mouse ([privacy] false) or Privacy Mode on or off.
    fn set(&mut self, privacy: bool, on: bool) {
        use periscope_stream::wire::InputBlock;
        // Taken back at the computer since: already working again (the
        // watcher cleared both and said so).
        if self.watcher.as_ref().is_some_and(|(_, taken, _)| taken.load(Ordering::Relaxed)) {
            self.stop_watching();
        }
        let was = *self.why.lock().unwrap();
        let mut now = was;
        if privacy {
            now.privacy = on;
        } else {
            now.block = on;
        }
        match (was.any(), now.any()) {
            (false, true) => {
                super::desktop::follow_input();
                // SAFETY: a plain call; this thread is the one that sends input.
                match unsafe { BlockInput(true) } {
                    Ok(()) => {
                        logln!("input at the computer blocked{}", if privacy { " (Privacy Mode)" } else { "" });
                        let (stop, taken) = (Arc::new(AtomicBool::new(false)), Arc::new(AtomicBool::new(false)));
                        let (s, t, w) = (stop.clone(), taken.clone(), self.why.clone());
                        *self.why.lock().unwrap() = now;
                        match std::thread::Builder::new().name("block watch".into()).spawn(move || watch(&s, &t, &w)) {
                            Ok(thread) => {
                                self.watcher = Some((stop, taken, thread));
                                tell(privacy, InputBlock::On);
                            }
                            Err(_) => {
                                *self.why.lock().unwrap() = Why::default();
                                // SAFETY: as above.
                                let _ = unsafe { BlockInput(false) };
                                tell(privacy, InputBlock::Refused("The keyboard and mouse couldn't be blocked.".into()));
                            }
                        }
                    }
                    Err(e) => {
                        logln!("couldn't block input: {e}");
                        tell(privacy, InputBlock::Refused(format!("Windows wouldn't block the keyboard and mouse: {}.", e.message())));
                    }
                }
            }
            (true, false) => {
                self.stop_watching();
                *self.why.lock().unwrap() = now;
                // SAFETY: as above.
                let _ = unsafe { BlockInput(false) };
                logln!("input at the computer unblocked");
                tell(privacy, InputBlock::Off);
            }
            // Still blocked for the other reason, or already as asked.
            _ => {
                *self.why.lock().unwrap() = now;
                tell(privacy, if on { InputBlock::On } else { InputBlock::Off });
            }
        }
    }

    /// Let go as the input thread ends, not as anyone asked.
    fn end(&mut self) {
        if self.watcher.is_some() {
            self.stop_watching();
            // SAFETY: a plain call; this thread blocked them.
            let _ = unsafe { BlockInput(false) };
            let why = std::mem::take(&mut *self.why.lock().unwrap());
            if why.block {
                crate::block::ended();
            }
            if why.privacy {
                crate::privacy::said(crate::privacy::Held::Ended);
            }
        }
    }

    fn stop_watching(&mut self) {
        if let Some((stop, _, thread)) = self.watcher.take() {
            stop.store(true, Ordering::Relaxed);
            let _ = thread.join();
        }
    }
}

/// Watches for the keyboard and mouse taken back (Ctrl+Alt+Del) until
/// [stop]: blocking them from here fails while they're still blocked, and
/// works once they aren't, when they're let go again at once and [taken]
/// is set, and each reason [why] had is told.
fn watch(stop: &AtomicBool, taken: &AtomicBool, why: &Mutex<Why>) {
    use periscope_stream::wire::InputBlock;
    while !stop.load(Ordering::Relaxed) {
        std::thread::sleep(std::time::Duration::from_millis(250));
        if stop.load(Ordering::Relaxed) {
            break;
        }
        super::desktop::follow_input();
        // SAFETY: plain calls; let go at once by the thread that took them.
        if unsafe { BlockInput(true) }.is_ok() {
            let _ = unsafe { BlockInput(false) };
            logln!("Ctrl+Alt+Del at the computer: its keyboard and mouse work again");
            taken.store(true, Ordering::Relaxed);
            let had = std::mem::take(&mut *why.lock().unwrap());
            if had.block {
                tell(false, InputBlock::TakenBack);
            }
            if had.privacy {
                tell(true, InputBlock::TakenBack);
            }
            break;
        }
    }
}

/// The pointer to [x], [y] on the desktop (its pixels).
pub(crate) fn move_to(x: f64, y: f64) {
    // SAFETY: plain metrics.
    let (vx, vy, vw, vh) = unsafe {
        (
            GetSystemMetrics(SM_XVIRTUALSCREEN),
            GetSystemMetrics(SM_YVIRTUALSCREEN),
            GetSystemMetrics(SM_CXVIRTUALSCREEN).max(2),
            GetSystemMetrics(SM_CYVIRTUALSCREEN).max(2),
        )
    };
    // Absolute moves are 0 to 65535 across the whole desktop.
    let nx = ((x - f64::from(vx)) * 65535.0 / f64::from(vw - 1)).round() as i32;
    let ny = ((y - f64::from(vy)) * 65535.0 / f64::from(vh - 1)).round() as i32;
    mouse(nx, ny, 0, MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK);
}

fn mouse(dx: i32, dy: i32, data: u32, flags: MOUSE_EVENT_FLAGS) {
    let input = INPUT {
        r#type: INPUT_MOUSE,
        Anonymous: INPUT_0 { mi: MOUSEINPUT { dx, dy, mouseData: data, dwFlags: flags, time: 0, dwExtraInfo: 0 } },
    };
    // SAFETY: one input, sized as asked.
    unsafe { SendInput(&[input], std::mem::size_of::<INPUT>() as i32) };
}

/// A mouse button, by Linux's code for it.
fn button(code: u32, down: bool) {
    const BTN_LEFT: u32 = 0x110;
    let Some(n) = code.checked_sub(BTN_LEFT) else { return };
    let (flags, data) = match (n, down) {
        (0, true) => (MOUSEEVENTF_LEFTDOWN, 0),
        (0, false) => (MOUSEEVENTF_LEFTUP, 0),
        (1, true) => (MOUSEEVENTF_RIGHTDOWN, 0),
        (1, false) => (MOUSEEVENTF_RIGHTUP, 0),
        (2, true) => (MOUSEEVENTF_MIDDLEDOWN, 0),
        (2, false) => (MOUSEEVENTF_MIDDLEUP, 0),
        // Back and forward (side and extra).
        (3, true) => (MOUSEEVENTF_XDOWN, 1),
        (3, false) => (MOUSEEVENTF_XUP, 1),
        (4, true) => (MOUSEEVENTF_XDOWN, 2),
        (4, false) => (MOUSEEVENTF_XUP, 2),
        _ => return,
    };
    mouse(0, 0, data, flags);
}

/// The keys held down, so none stays down when the viewer leaves.
#[derive(Default)]
struct Keys {
    down: std::collections::HashSet<u32>,
}

impl Keys {
    fn key(&mut self, code: u32, down: bool) {
        if down {
            self.down.insert(code);
        } else {
            self.down.remove(&code);
        }
        scancode_key(code, down);
    }

    fn release_all(&mut self) {
        for code in std::mem::take(&mut self.down) {
            scancode_key(code, false);
        }
    }
}

/// A key by Linux's code, as its scan code.
fn scancode_key(code: u32, down: bool) {
    // Pause is a sequence of its own (E1 1D 45), down only.
    if code == 119 {
        if down {
            for (scan, flags) in [(0x1D, KEYEVENTF_SCANCODE), (0x45, KEYEVENTF_SCANCODE)] {
                send_key(VIRTUAL_KEY(0), scan, flags);
            }
            for (scan, flags) in [(0x1D, KEYEVENTF_SCANCODE), (0x45, KEYEVENTF_SCANCODE)] {
                send_key(VIRTUAL_KEY(0), scan, flags | KEYEVENTF_KEYUP);
            }
        }
        return;
    }
    let Some((scan, extended)) = scancode(code) else { return };
    let mut flags = KEYEVENTF_SCANCODE;
    if extended {
        flags |= KEYEVENTF_EXTENDEDKEY;
    }
    if !down {
        flags |= KEYEVENTF_KEYUP;
    }
    send_key(VIRTUAL_KEY(0), scan, flags);
}

fn send_key(vk: VIRTUAL_KEY, scan: u16, flags: KEYBD_EVENT_FLAGS) {
    let input = INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: vk, wScan: scan, dwFlags: flags, time: 0, dwExtraInfo: 0 } },
    };
    // SAFETY: one input, sized as asked.
    unsafe { SendInput(&[input], std::mem::size_of::<INPUT>() as i32) };
}

/// Linux's key code as a PC keyboard's scan code, and whether it's one of
/// the extended keys (E0). The first 88 are the same numbers.
fn scancode(code: u32) -> Option<(u16, bool)> {
    Some(match code {
        1..=83 => (code as u16, false),
        86 => (0x56, false),
        87 => (0x57, false),
        88 => (0x58, false),
        96 => (0x1C, true),  // keypad Enter
        97 => (0x1D, true),  // right Ctrl
        98 => (0x35, true),  // keypad /
        99 => (0x37, true),  // Print Screen
        100 => (0x38, true), // right Alt (AltGr)
        102 => (0x47, true), // Home
        103 => (0x48, true), // Up
        104 => (0x49, true), // Page Up
        105 => (0x4B, true), // Left
        106 => (0x4D, true), // Right
        107 => (0x4F, true), // End
        108 => (0x50, true), // Down
        109 => (0x51, true), // Page Down
        110 => (0x52, true), // Insert
        111 => (0x53, true), // Delete
        113 => (0x20, true), // Mute
        114 => (0x2E, true), // Volume Down
        115 => (0x30, true), // Volume Up
        117 => (0x59, false), // keypad =
        121 => (0x7E, false), // keypad , (Brazilian)
        122 => (0x72, false), // Hangul/English
        123 => (0x71, false), // Hanja
        124 => (0x7D, false), // Yen
        125 => (0x5B, true), // left Windows
        126 => (0x5C, true), // right Windows
        127 => (0x5D, true), // Menu
        163 => (0x19, true), // Next Track
        164 => (0x22, true), // Play/Pause
        165 => (0x10, true), // Previous Track
        166 => (0x24, true), // Stop
        89 => (0x73, false), // Ro
        92 => (0x79, false), // Henkan
        93 => (0x70, false), // Katakana/Hiragana
        94 => (0x7B, false), // Muhenkan
        183..=194 => ((0x64 + code - 183) as u16, false), // F13 to F24
        _ => return None,
    })
}

/// A keysym (X11's names for keys and characters, what phones' keyboards
/// send): the keys with names by their virtual key, characters as
/// themselves.
fn keysym(sym: u32, down: bool) {
    let up = if down { KEYBD_EVENT_FLAGS(0) } else { KEYEVENTF_KEYUP };
    if let Some(vk) = named_key(sym) {
        let ext = matches!(
            vk,
            VK_INSERT | VK_DELETE | VK_HOME | VK_END | VK_PRIOR | VK_NEXT | VK_LEFT | VK_RIGHT | VK_UP | VK_DOWN | VK_RCONTROL | VK_RMENU | VK_LWIN | VK_RWIN | VK_APPS
        );
        send_key(vk, 0, up | if ext { KEYEVENTF_EXTENDEDKEY } else { KEYBD_EVENT_FLAGS(0) });
        return;
    }
    let ch = match sym {
        0x20..=0x7e | 0xa0..=0xff => char::from_u32(sym),
        0x0100_0000.. => char::from_u32(sym - 0x0100_0000),
        _ => None,
    };
    let Some(ch) = ch else { return };
    let mut units = [0u16; 2];
    for unit in ch.encode_utf16(&mut units) {
        send_key(VIRTUAL_KEY(0), *unit, KEYEVENTF_UNICODE | up);
    }
}

fn named_key(sym: u32) -> Option<VIRTUAL_KEY> {
    Some(match sym {
        0xff08 => VK_BACK,
        0xff09 => VK_TAB,
        0xff0d => VK_RETURN,
        0xff1b => VK_ESCAPE,
        0xffff => VK_DELETE,
        0xff50 => VK_HOME,
        0xff51 => VK_LEFT,
        0xff52 => VK_UP,
        0xff53 => VK_RIGHT,
        0xff54 => VK_DOWN,
        0xff55 => VK_PRIOR,
        0xff56 => VK_NEXT,
        0xff57 => VK_END,
        0xff63 => VK_INSERT,
        0xff67 => VK_APPS,
        0xff8d => VK_RETURN,
        0xffbe..=0xffc9 => VIRTUAL_KEY(VK_F1.0 + (sym - 0xffbe) as u16),
        0xffe1 => VK_LSHIFT,
        0xffe2 => VK_RSHIFT,
        0xffe3 => VK_LCONTROL,
        0xffe4 => VK_RCONTROL,
        0xffe5 => VK_CAPITAL,
        0xffe9 => VK_LMENU,
        0xffea => VK_RMENU,
        0xffeb => VK_LWIN,
        0xffec => VK_RWIN,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn linux_key_codes_are_scan_codes() {
        // Letters and digits are the same numbers.
        assert_eq!(scancode(30), Some((0x1E, false))); // A
        assert_eq!(scancode(2), Some((0x02, false))); // 1
        // The arrows and the right-hand modifiers are extended.
        assert_eq!(scancode(103), Some((0x48, true)));
        assert_eq!(scancode(100), Some((0x38, true)));
        assert_eq!(scancode(125), Some((0x5B, true)));
        assert_eq!(scancode(9999), None);
    }

    #[test]
    fn the_pen_is_let_go_before_a_desktop_it_can_reach() {
        assert!(moving_to("Default", "Winlogon"));
        assert!(!moving_to("Default", "Default"));
        // A UAC prompt a person's own agent can't open: it stays, pen and all.
        assert!(!moving_to("Default", "?"));
        use periscope_stream::wire::pen::{CONTACT, IN_RANGE};
        assert!(pen_hovering(IN_RANGE) && !pen_hovering(IN_RANGE | CONTACT) && !pen_hovering(0));
    }
}
