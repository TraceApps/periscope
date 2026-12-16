//! Follow Remote Cursor and Follow Remote Window Focus: which screen the
//! pointer is on and which the window in use is on, said to each viewer
//! ("F c f") as they change. The viewer decides whether to show that screen
//! (its own choice, its own pause after a monitor picked by hand); this only
//! says where things are.
//!
//! The pointer's screen comes from the capture (its place, which X11 and
//! the desktop's portal report for drawing it), or on Windows from where
//! the pointer is on the desktop (GetCursorPos): duplication only says
//! where it is on a monitor it's watching, and a virtual display that
//! isn't shown isn't watched. The window in use
//! comes from the backend that can tell: Windows (the foreground window's
//! monitor) and X11 (_NET_ACTIVE_WINDOW, from the window manager). Wayland
//! keeps windows to the compositor: no focus there.

use std::sync::Mutex;
use std::sync::atomic::{AtomicU8, Ordering};

/// A rectangle on the desktop: left, top, width, height (the capture's
/// monitors' coordinates).
pub type Rect = (i32, i32, u32, u32);

/// What the capture running now can follow: 1 the pointer, 2 the window in
/// use.
static ABLE: AtomicU8 = AtomicU8::new(0);
/// The window in use, where it is (None: no window, or not known).
static FOCUS: Mutex<Option<Rect>> = Mutex::new(None);

/// The pointer on the desktop, when the backend says (Windows), as a
/// one-pixel rectangle; None: the capture's place says.
static POINTER: Mutex<Option<Rect>> = Mutex::new(None);

/// Said by a capture as it starts: what it can follow.
pub(crate) fn set_able(cursor: bool, focus: bool) {
    ABLE.store(u8::from(cursor) | (u8::from(focus) << 1), Ordering::Relaxed);
    if !focus {
        set_focus(None);
    }
    set_pointer(None);
}

/// What the capture running now can follow: the pointer, the window in use.
pub fn able() -> (bool, bool) {
    let a = ABLE.load(Ordering::Relaxed);
    (a & 1 != 0, a & 2 != 0)
}

/// Where the window in use is now (a backend's watch says).
pub(crate) fn set_focus(rect: Option<Rect>) {
    *FOCUS.lock().unwrap() = rect;
}

pub fn focus() -> Option<Rect> {
    *FOCUS.lock().unwrap()
}

/// Where the pointer is on the desktop now (a backend's watch says).
pub(crate) fn set_pointer(at: Option<(i32, i32)>) {
    *POINTER.lock().unwrap() = at.map(|(x, y)| (x, y, 1, 1));
}

pub fn pointer() -> Option<Rect> {
    *POINTER.lock().unwrap()
}

/// Which of [screens] [rect] is on: the one it covers most of (a window
/// across two is on the one with more of it), None when it's on none.
pub fn screen_of(screens: &[Rect], rect: Rect) -> Option<usize> {
    let (x, y, w, h) = rect;
    let area = |s: &Rect| -> i64 {
        let left = i64::from(x).max(i64::from(s.0));
        let top = i64::from(y).max(i64::from(s.1));
        let right = (i64::from(x) + i64::from(w)).min(i64::from(s.0) + i64::from(s.2));
        let bottom = (i64::from(y) + i64::from(h)).min(i64::from(s.1) + i64::from(s.3));
        (right - left).max(0) * (bottom - top).max(0)
    };
    // The first of equals, as Windows' MonitorFromWindow picks.
    let (i, most) = screens.iter().enumerate().map(|(i, s)| (i, area(s))).fold((0, 0), |best, now| if now.1 > best.1 { now } else { best });
    (most > 0).then_some(i)
}

#[cfg(test)]
mod tests {
    use super::*;

    const TWO: [Rect; 2] = [(0, 0, 1920, 1080), (1920, 0, 1280, 1024)];

    #[test]
    fn a_window_is_on_the_monitor_with_most_of_it() {
        assert_eq!(screen_of(&TWO, (100, 100, 800, 600)), Some(0));
        assert_eq!(screen_of(&TWO, (2000, 100, 800, 600)), Some(1));
        // Across the edge: more of it on the second.
        assert_eq!(screen_of(&TWO, (1800, 100, 800, 600)), Some(1));
        // Half and half: the first, as Windows picks.
        assert_eq!(screen_of(&TWO, (1520, 0, 800, 600)), Some(0));
        // Off every monitor (minimized to -32000), or nothing at all.
        assert_eq!(screen_of(&TWO, (-32000, -32000, 160, 28)), None);
        assert_eq!(screen_of(&TWO, (10, 10, 0, 0)), None);
        // A monitor left of the first.
        assert_eq!(screen_of(&[(0, 0, 1920, 1080), (-1280, 0, 1280, 1024)], (-900, 40, 300, 300)), Some(1));
    }

    #[test]
    fn what_a_capture_says_it_follows() {
        set_able(true, false);
        assert_eq!(able(), (true, false));
        set_focus(Some((1, 2, 3, 4)));
        set_able(true, false);
        assert_eq!(focus(), None);
        set_able(true, true);
        assert_eq!(able(), (true, true));
        // The pointer where a backend says, one pixel on its screen; gone
        // when a capture starts.
        set_pointer(Some((1920, 500)));
        assert_eq!(pointer().and_then(|p| screen_of(&TWO, p)), Some(1));
        set_pointer(Some((1919, 500)));
        assert_eq!(pointer().and_then(|p| screen_of(&TWO, p)), Some(0));
        set_able(true, true);
        assert_eq!(pointer(), None);
        set_able(false, false);
    }
}
