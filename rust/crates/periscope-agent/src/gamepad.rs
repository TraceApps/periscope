//! Game controllers held at the viewer, as controllers plugged into this
//! computer: each one a virtual Xbox 360 controller (Linux's uinput), which
//! games, Steam and the desktop all know. It uses Microsoft's own USB ids and
//! the buttons and axes Linux's Xbox driver (xpad) gives a real one, so
//! games map it as they would the real thing.
//!
//! The viewer sends a controller's whole state when it changes (see
//! [periscope_stream::wire::InputEvent::Gamepad]), in the web's standard
//! layout; it goes when the viewer says so, or leaves.
//!
//! uinput is the kernel's, and needs write access to /dev/uinput: desktops
//! with Steam or KDE Connect give the signed-in user that already.

use std::collections::HashMap;

use evdev::uinput::VirtualDevice;
use evdev::{AbsInfo, AbsoluteAxisCode, AttributeSet, BusType, EventType, InputEvent, InputId, KeyCode, UinputAbsSetup};

/// What it takes for controllers to be offered here, for the log.
pub const NEEDS: &str = "the agent can't open /dev/uinput: a udev rule or the input group gives the signed-in user that";

/// Whether controllers can be made here.
pub fn available() -> bool {
    std::fs::OpenOptions::new().write(true).open("/dev/uinput").is_ok()
}

/// A controller's state: the web's standard buttons as bits (A, B, X, Y,
/// the bumpers, the triggers as buttons, Back, Start, the sticks' clicks,
/// the D-pad, Home), the sticks from -32767 to 32767 (up and left
/// negative), the triggers from 0 to 255.
#[derive(Clone, Copy, PartialEq, Eq, Default, Debug)]
pub struct State {
    pub buttons: u32,
    pub sticks: [i16; 4],
    pub triggers: [u8; 2],
}

/// The standard layout's buttons, by bit, as xpad names them (6 and 7 are
/// the triggers, sent as axes; 12 to 15 the D-pad, a hat).
const BUTTONS: [(u32, KeyCode); 11] = [
    (0, KeyCode::BTN_SOUTH),
    (1, KeyCode::BTN_EAST),
    (2, KeyCode::BTN_NORTH),
    (3, KeyCode::BTN_WEST),
    (4, KeyCode::BTN_TL),
    (5, KeyCode::BTN_TR),
    (8, KeyCode::BTN_SELECT),
    (9, KeyCode::BTN_START),
    (10, KeyCode::BTN_THUMBL),
    (11, KeyCode::BTN_THUMBR),
    (16, KeyCode::BTN_MODE),
];

fn bit(buttons: u32, n: u32) -> bool {
    buttons & (1 << n) != 0
}

/// The D-pad as a hat: -1, 0 or 1 each way.
fn hat(buttons: u32) -> (i32, i32) {
    let x = i32::from(bit(buttons, 15)) - i32::from(bit(buttons, 14));
    let y = i32::from(bit(buttons, 13)) - i32::from(bit(buttons, 12));
    (x, y)
}

fn make(pad: u8) -> std::io::Result<VirtualDevice> {
    let mut keys = AttributeSet::<KeyCode>::new();
    for (_, key) in BUTTONS {
        keys.insert(key);
    }
    let stick = AbsInfo::new(0, -32768, 32767, 16, 128, 0);
    let trigger = AbsInfo::new(0, 0, 255, 0, 0, 0);
    let hat = AbsInfo::new(0, -1, 1, 0, 0, 0);
    let name = format!("Microsoft X-Box 360 pad {pad} (Periscope)");
    let mut builder = VirtualDevice::builder()?
        .name(&name)
        .input_id(InputId::new(BusType::BUS_USB, 0x045e, 0x028e, 0x0114))
        .with_keys(&keys)?;
    for (axis, info) in [
        (AbsoluteAxisCode::ABS_X, stick),
        (AbsoluteAxisCode::ABS_Y, stick),
        (AbsoluteAxisCode::ABS_RX, stick),
        (AbsoluteAxisCode::ABS_RY, stick),
        (AbsoluteAxisCode::ABS_Z, trigger),
        (AbsoluteAxisCode::ABS_RZ, trigger),
        (AbsoluteAxisCode::ABS_HAT0X, hat),
        (AbsoluteAxisCode::ABS_HAT0Y, hat),
    ] {
        builder = builder.with_absolute_axis(&UinputAbsSetup::new(axis, info))?;
    }
    builder.build()
}

/// What changed between [was] and [now], as input events (the sync after
/// them is the device's).
fn changes(was: State, now: State) -> Vec<InputEvent> {
    let mut out = Vec::new();
    for (n, key) in BUTTONS {
        if bit(was.buttons, n) != bit(now.buttons, n) {
            out.push(InputEvent::new(EventType::KEY.0, key.code(), i32::from(bit(now.buttons, n))));
        }
    }
    let axes = [
        AbsoluteAxisCode::ABS_X,
        AbsoluteAxisCode::ABS_Y,
        AbsoluteAxisCode::ABS_RX,
        AbsoluteAxisCode::ABS_RY,
    ];
    for (i, axis) in axes.iter().enumerate() {
        if was.sticks[i] != now.sticks[i] {
            out.push(InputEvent::new(EventType::ABSOLUTE.0, axis.0, i32::from(now.sticks[i])));
        }
    }
    for (i, axis) in [AbsoluteAxisCode::ABS_Z, AbsoluteAxisCode::ABS_RZ].iter().enumerate() {
        if was.triggers[i] != now.triggers[i] {
            out.push(InputEvent::new(EventType::ABSOLUTE.0, axis.0, i32::from(now.triggers[i])));
        }
    }
    let (wx, wy) = hat(was.buttons);
    let (nx, ny) = hat(now.buttons);
    if wx != nx {
        out.push(InputEvent::new(EventType::ABSOLUTE.0, AbsoluteAxisCode::ABS_HAT0X.0, nx));
    }
    if wy != ny {
        out.push(InputEvent::new(EventType::ABSOLUTE.0, AbsoluteAxisCode::ABS_HAT0Y.0, ny));
    }
    out
}

/// A viewer's controllers, plugged in as they first move and unplugged
/// with it.
#[derive(Default)]
pub struct Pads {
    pads: HashMap<u8, (VirtualDevice, State)>,
    /// Said once: controllers can't be made here.
    refused: bool,
}

impl Pads {
    pub fn update(&mut self, pad: u8, now: State) {
        if !self.pads.contains_key(&pad) {
            if self.refused {
                return;
            }
            match make(pad) {
                Ok(device) => {
                    eprintln!("controller {pad} plugged in");
                    self.pads.insert(pad, (device, State::default()));
                }
                Err(e) => {
                    eprintln!(
                        "no controller: {e} (games need write access to /dev/uinput, which Steam's \
                         or KDE Connect's device rules give)"
                    );
                    self.refused = true;
                    return;
                }
            }
        }
        let Some((device, was)) = self.pads.get_mut(&pad) else { return };
        let events = changes(*was, now);
        if !events.is_empty() && device.emit(&events).is_ok() {
            *was = now;
        }
    }

    pub fn unplug(&mut self, pad: u8) {
        if self.pads.remove(&pad).is_some() {
            eprintln!("controller {pad} unplugged");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_change_is_sent_as_what_moved() {
        let was = State::default();
        // A pressed, the left stick up, the right trigger half in, the
        // D-pad up and right.
        let now = State {
            buttons: 1 | (1 << 12) | (1 << 15),
            sticks: [0, -32767, 0, 0],
            triggers: [0, 128],
        };
        let events = changes(was, now);
        let find = |t: EventType, c: u16| events.iter().find(|e| e.event_type() == t && e.code() == c).map(|e| e.value());
        assert_eq!(find(EventType::KEY, KeyCode::BTN_SOUTH.code()), Some(1));
        assert_eq!(find(EventType::ABSOLUTE, AbsoluteAxisCode::ABS_Y.0), Some(-32767));
        assert_eq!(find(EventType::ABSOLUTE, AbsoluteAxisCode::ABS_RZ.0), Some(128));
        assert_eq!(find(EventType::ABSOLUTE, AbsoluteAxisCode::ABS_HAT0X.0), Some(1));
        assert_eq!(find(EventType::ABSOLUTE, AbsoluteAxisCode::ABS_HAT0Y.0), Some(-1));
        assert_eq!(events.len(), 5);
        // Nothing moved: nothing sent.
        assert!(changes(now, now).is_empty());
    }
}
