//! Game controllers held at the viewer, as controllers plugged into this
//! computer: each one a virtual Xbox 360 controller, through the ViGEmBus
//! driver, which games and Steam take as the real thing. Windows has no
//! way to make one without a driver; ViGEmBus is the one game streaming
//! uses (Sunshine installs it). Without it, controllers aren't offered.

use std::collections::HashMap;

use vigem_client::{Client, TargetId, XButtons, XGamepad, Xbox360Wired};

/// Whether controllers can be made here: the driver is installed.
pub fn available() -> bool {
    Client::connect().is_ok()
}

/// A controller's state, as on Linux: the web's standard buttons as bits,
/// the sticks from -32767 to 32767 (up and left negative), the triggers
/// from 0 to 255.
#[derive(Clone, Copy, PartialEq, Eq, Default, Debug)]
pub struct State {
    pub buttons: u32,
    pub sticks: [i16; 4],
    pub triggers: [u8; 2],
}

/// The standard layout's buttons, by bit, as XInput's (6 and 7 are the
/// triggers, sent as axes).
const BUTTONS: [(u32, u16); 15] = [
    (0, XButtons::A),
    (1, XButtons::B),
    (2, XButtons::X),
    (3, XButtons::Y),
    (4, XButtons::LB),
    (5, XButtons::RB),
    (8, XButtons::BACK),
    (9, XButtons::START),
    (10, XButtons::LTHUMB),
    (11, XButtons::RTHUMB),
    (12, XButtons::UP),
    (13, XButtons::DOWN),
    (14, XButtons::LEFT),
    (15, XButtons::RIGHT),
    (16, XButtons::GUIDE),
];

/// [state] as XInput has it: up is positive there.
fn report(state: State) -> XGamepad {
    let raw = BUTTONS.iter().filter(|(n, _)| state.buttons & (1 << n) != 0).fold(0u16, |acc, (_, b)| acc | b);
    let up = |v: i16| v.saturating_neg();
    XGamepad {
        buttons: XButtons { raw },
        left_trigger: state.triggers[0],
        right_trigger: state.triggers[1],
        thumb_lx: state.sticks[0],
        thumb_ly: up(state.sticks[1]),
        thumb_rx: state.sticks[2],
        thumb_ry: up(state.sticks[3]),
    }
}

/// A viewer's controllers, plugged in as they first move and unplugged
/// with it.
#[derive(Default)]
pub struct Pads {
    pads: HashMap<u8, Xbox360Wired<Client>>,
    /// Said once: controllers can't be made here.
    refused: bool,
}

impl Pads {
    pub fn update(&mut self, pad: u8, now: State) {
        if !self.pads.contains_key(&pad) {
            if self.refused {
                return;
            }
            let made = Client::connect().map_err(|e| e.to_string()).and_then(|client| {
                let mut target = Xbox360Wired::new(client, TargetId::XBOX360_WIRED);
                target.plugin().map_err(|e| e.to_string())?;
                target.wait_ready().map_err(|e| e.to_string())?;
                Ok(target)
            });
            match made {
                Ok(target) => {
                    eprintln!("controller {pad} plugged in");
                    self.pads.insert(pad, target);
                }
                Err(e) => {
                    eprintln!("no controller: {e} (Windows needs the ViGEmBus driver for game controllers)");
                    self.refused = true;
                    return;
                }
            }
        }
        if let Some(target) = self.pads.get_mut(&pad) {
            let _ = target.update(&report(now));
        }
    }

    pub fn unplug(&mut self, pad: u8) {
        if let Some(mut target) = self.pads.remove(&pad) {
            let _ = target.unplug();
            eprintln!("controller {pad} unplugged");
        }
    }
}
