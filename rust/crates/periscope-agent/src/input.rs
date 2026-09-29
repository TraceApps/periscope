//! Input from a viewer, as short text messages on a WebRTC data channel,
//! turned into the desktop's own pointer and keyboard events.
//!
//! Messages: `m x y` (pointer to x, y as fractions of the screen), `b n 1|0`
//! (button n down or up: 0 left, 1 middle, 2 right, as the browser numbers
//! them), `w dx dy` (wheel steps), `k Code 1|0` (a key by the browser's
//! KeyboardEvent.code, down or up).

/// One thing the viewer did.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum InputEvent {
    /// Pointer moved to x, y, each 0 to 1 across the screen.
    Move { x: f64, y: f64 },
    /// A button, by Linux's evdev code.
    Button { code: i32, down: bool },
    /// Scrolled, in wheel steps; down and right positive.
    Wheel { dx: i32, dy: i32 },
    /// A key, by Linux's evdev code.
    Key { code: i32, down: bool },
}

pub fn parse(msg: &str) -> Option<InputEvent> {
    let mut parts = msg.split_ascii_whitespace();
    let kind = parts.next()?;
    let a = parts.next()?;
    let b = parts.next()?;
    Some(match kind {
        "m" => InputEvent::Move {
            x: a.parse::<f64>().ok()?.clamp(0.0, 1.0),
            y: b.parse::<f64>().ok()?.clamp(0.0, 1.0),
        },
        "b" => InputEvent::Button {
            code: match a {
                "0" => BTN_LEFT,
                "1" => BTN_MIDDLE,
                "2" => BTN_RIGHT,
                "3" => BTN_SIDE,
                "4" => BTN_EXTRA,
                _ => return None,
            },
            down: b == "1",
        },
        "w" => InputEvent::Wheel {
            dx: a.parse().ok()?,
            dy: b.parse().ok()?,
        },
        "k" => InputEvent::Key {
            code: evdev_key(a)?,
            down: b == "1",
        },
        _ => return None,
    })
}

const BTN_LEFT: i32 = 0x110;
const BTN_RIGHT: i32 = 0x111;
const BTN_MIDDLE: i32 = 0x112;
const BTN_SIDE: i32 = 0x113;
const BTN_EXTRA: i32 = 0x114;

/// A key by the browser's KeyboardEvent.code (the key's place on the
/// keyboard, whatever the layout) as Linux's evdev code.
pub fn evdev_key(code: &str) -> Option<i32> {
    if let Some(c) = code.strip_prefix("Key").filter(|c| c.len() == 1) {
        // evdev numbers letters by their place on a QWERTY keyboard.
        const LETTERS: &str = "abcdefghijklmnopqrstuvwxyz";
        const CODES: [i32; 26] = [
            30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22,
            47, 17, 45, 21, 44,
        ];
        let i = LETTERS.find(c.to_ascii_lowercase().chars().next()?)?;
        return Some(CODES[i]);
    }
    if let Some(d) = code.strip_prefix("Digit").and_then(|d| d.parse::<i32>().ok()) {
        return Some(if d == 0 { 11 } else { d + 1 });
    }
    if let Some(n) = code.strip_prefix('F').and_then(|n| n.parse::<i32>().ok()) {
        return match n {
            1..=10 => Some(58 + n),
            11 => Some(87),
            12 => Some(88),
            13..=24 => Some(183 + n - 13),
            _ => None,
        };
    }
    Some(match code {
        "Escape" => 1,
        "Minus" => 12,
        "Equal" => 13,
        "Backspace" => 14,
        "Tab" => 15,
        "BracketLeft" => 26,
        "BracketRight" => 27,
        "Enter" => 28,
        "ControlLeft" => 29,
        "Semicolon" => 39,
        "Quote" => 40,
        "Backquote" => 41,
        "ShiftLeft" => 42,
        "Backslash" => 43,
        "Comma" => 51,
        "Period" => 52,
        "Slash" => 53,
        "ShiftRight" => 54,
        "NumpadMultiply" => 55,
        "AltLeft" => 56,
        "Space" => 57,
        "CapsLock" => 58,
        "NumLock" => 69,
        "ScrollLock" => 70,
        "Numpad7" => 71,
        "Numpad8" => 72,
        "Numpad9" => 73,
        "NumpadSubtract" => 74,
        "Numpad4" => 75,
        "Numpad5" => 76,
        "Numpad6" => 77,
        "NumpadAdd" => 78,
        "Numpad1" => 79,
        "Numpad2" => 80,
        "Numpad3" => 81,
        "Numpad0" => 82,
        "NumpadDecimal" => 83,
        "IntlBackslash" => 86,
        "NumpadEnter" => 96,
        "ControlRight" => 97,
        "NumpadDivide" => 98,
        "PrintScreen" => 99,
        "AltRight" => 100,
        "Home" => 102,
        "ArrowUp" => 103,
        "PageUp" => 104,
        "ArrowLeft" => 105,
        "ArrowRight" => 106,
        "End" => 107,
        "ArrowDown" => 108,
        "PageDown" => 109,
        "Insert" => 110,
        "Delete" => 111,
        "Pause" => 119,
        "MetaLeft" => 125,
        "MetaRight" => 126,
        "ContextMenu" => 127,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_map_to_evdev() {
        assert_eq!(evdev_key("KeyA"), Some(30));
        assert_eq!(evdev_key("KeyZ"), Some(44));
        assert_eq!(evdev_key("KeyQ"), Some(16));
        assert_eq!(evdev_key("Digit1"), Some(2));
        assert_eq!(evdev_key("Digit0"), Some(11));
        assert_eq!(evdev_key("F1"), Some(59));
        assert_eq!(evdev_key("F12"), Some(88));
        assert_eq!(evdev_key("Enter"), Some(28));
        assert_eq!(evdev_key("Nonsense"), None);
    }

    #[test]
    fn messages_parse() {
        assert_eq!(parse("m 0.5 1.5"), Some(InputEvent::Move { x: 0.5, y: 1.0 }));
        assert_eq!(
            parse("b 2 1"),
            Some(InputEvent::Button { code: BTN_RIGHT, down: true })
        );
        assert_eq!(parse("w 0 -3"), Some(InputEvent::Wheel { dx: 0, dy: -3 }));
        assert_eq!(
            parse("k KeyA 0"),
            Some(InputEvent::Key { code: 30, down: false })
        );
        assert_eq!(parse("x"), None);
    }
}
