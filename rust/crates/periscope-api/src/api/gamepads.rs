//! Game controllers on this computer (Linux, Windows), for an agent
//! session: each one's state goes to the agent's computer whenever it
//! changes, where it plays as a controller plugged in there. Android's come
//! from the app's own side (MainActivity, then [super::agent::agent_gamepad]).

use std::collections::HashMap;
use std::time::Duration;

use gilrs::{Axis, Button, Gilrs};
use periscope_stream::Control;

/// The web's standard layout, by bit, which the agent reads (see its
/// gamepad.rs).
const BUTTONS: [(Button, u32); 17] = [
    (Button::South, 0),
    (Button::East, 1),
    (Button::West, 2),
    (Button::North, 3),
    (Button::LeftTrigger, 4),
    (Button::RightTrigger, 5),
    (Button::LeftTrigger2, 6),
    (Button::RightTrigger2, 7),
    (Button::Select, 8),
    (Button::Start, 9),
    (Button::LeftThumb, 10),
    (Button::RightThumb, 11),
    (Button::DPadUp, 12),
    (Button::DPadDown, 13),
    (Button::DPadLeft, 14),
    (Button::DPadRight, 15),
    (Button::Mode, 16),
];

/// Watches the controllers for as long as the session takes [controls],
/// sending them while [on] (its tab in front, not View Only): off, they're
/// unplugged there, and plugged in again, whole, when it's on again.
pub(crate) fn watch(controls: super::agent::ControlLine, on: std::sync::Arc<std::sync::atomic::AtomicBool>) {
    let _ = std::thread::Builder::new().name("gamepads".into()).spawn(move || {
        let mut gilrs = match Gilrs::new() {
            Ok(g) => g,
            Err(e) => {
                tracing::info!("no game controllers: {e}");
                return;
            }
        };
        let mut sent: HashMap<u8, Control> = HashMap::new();
        // Controllers said to the app already (touched once this session).
        let mut seen = std::collections::HashSet::new();
        loop {
            if controls.is_closed() {
                return;
            }
            // Woken by the first change, or every so often to notice the
            // session's gone.
            let first = gilrs.next_event_blocking(Some(Duration::from_millis(200)));
            let mut touched: Vec<gilrs::GamepadId> = first.into_iter().filter(|e| pressed(&e.event)).map(|e| e.id).collect();
            while let Some(e) = gilrs.next_event() {
                if pressed(&e.event) {
                    touched.push(e.id);
                }
            }
            // The first time each is touched, as a browser finds them: the
            // app says whether it plays there, whatever [on] is.
            for id in touched {
                if seen.insert(id) {
                    let pad = gilrs.gamepad(id);
                    let layout = if matches!(pad.mapping_source(), gilrs::MappingSource::None) { "own" } else { "standard" };
                    let _ = controls.send(Control::ControllerSeen(format!("{} ({layout} layout)", pad.name())));
                }
            }
            if !on.load(std::sync::atomic::Ordering::Relaxed) {
                for (pad, _) in sent.drain() {
                    let _ = controls.send(Control::GamepadGone(pad));
                }
                continue;
            }
            let mut here = Vec::new();
            for (id, pad) in gilrs.gamepads() {
                if !pad.is_connected() {
                    continue;
                }
                let Ok(n) = u8::try_from(usize::from(id)).map(|n| n.min(15)) else { continue };
                here.push(n);
                let mut buttons = 0u32;
                for (button, bit) in BUTTONS {
                    if pad.is_pressed(button) {
                        buttons |= 1 << bit;
                    }
                }
                let stick = |axis, flip: f32| (pad.value(axis) * flip * 32767.0).round() as i16;
                let trigger = |button| {
                    (pad.button_data(button).map_or(0.0, |d| d.value()) * 255.0).round() as u8
                };
                // gilrs has up as positive; the web, and the agent, down.
                let state = Control::Gamepad {
                    pad: n,
                    buttons,
                    sticks: [
                        stick(Axis::LeftStickX, 1.0),
                        stick(Axis::LeftStickY, -1.0),
                        stick(Axis::RightStickX, 1.0),
                        stick(Axis::RightStickY, -1.0),
                    ],
                    triggers: [trigger(Button::LeftTrigger2), trigger(Button::RightTrigger2)],
                };
                if sent.get(&n) != Some(&state) && controls.send(state.clone()).is_ok() {
                    sent.insert(n, state);
                }
            }
            sent.retain(|n, _| {
                let still = here.contains(n);
                if !still {
                    let _ = controls.send(Control::GamepadGone(*n));
                }
                still
            });
        }
    });
}

/// Whether [event] is someone using the controller (a button, a stick
/// pushed well over), not one plugged in or out or a stick's drift: what
/// "touched" means to the notice, as a browser finds a controller only
/// once it's used.
fn pressed(event: &gilrs::EventType) -> bool {
    match event {
        gilrs::EventType::ButtonPressed(..) => true,
        gilrs::EventType::ButtonChanged(_, v, _) | gilrs::EventType::AxisChanged(_, v, _) => v.abs() > 0.5,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn plugging_in_or_out_isnt_using_it() {
        for e in [gilrs::EventType::Connected, gilrs::EventType::Disconnected, gilrs::EventType::Dropped] {
            assert!(!super::pressed(&e), "{e:?}");
        }
    }
}
