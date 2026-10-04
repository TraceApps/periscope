//! Game controllers held at the viewer, as controllers plugged into this
//! computer: each one a virtual Xbox 360 controller, through the ViGEmBus
//! driver, which games and Steam take as the real thing. Windows has no
//! way to make one without a driver; ViGEmBus is the one game streaming
//! uses (Sunshine installs it). Without it, controllers aren't offered.

use std::collections::HashMap;

use vigem_client::{Client, TargetId, XButtons, XGamepad, Xbox360Wired};

/// What it takes for controllers to be offered here, for the log.
pub const NEEDS: &str = "Windows needs the ViGEmBus driver (github.com/nefarius/ViGEmBus/releases); once it's installed they're offered from the next connection";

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

/// The ViGEmBus driver's version, as Windows lists it among installed
/// programs ("ViGEm Bus Driver" in either uninstall list).
pub fn driver_version() -> Option<String> {
    use windows::Win32::System::Registry::{HKEY, HKEY_LOCAL_MACHINE, KEY_READ, RegCloseKey, RegEnumKeyExW, RegOpenKeyExW};
    use windows::core::{PCWSTR, PWSTR};
    const LISTS: [&str; 2] = [
        r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
        r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
    ];
    for list in LISTS {
        let path = super::wide(list);
        let mut key = HKEY::default();
        // SAFETY: the key is opened, enumerated and closed here.
        unsafe {
            if RegOpenKeyExW(HKEY_LOCAL_MACHINE, PCWSTR(path.as_ptr()), None, KEY_READ, &mut key).is_err() {
                continue;
            }
            let mut found = None;
            for index in 0.. {
                let mut name = [0u16; 256];
                let mut len = name.len() as u32;
                if RegEnumKeyExW(key, index, Some(PWSTR(name.as_mut_ptr())), &mut len, None, None, None, None).is_err() {
                    break;
                }
                let entry = format!(r"{list}\{}", String::from_utf16_lossy(&name[..len as usize]));
                if crate::machine::registry(HKEY_LOCAL_MACHINE, &entry, "DisplayName").as_deref() == Some("ViGEm Bus Driver") {
                    found = crate::machine::registry(HKEY_LOCAL_MACHINE, &entry, "DisplayVersion");
                    if found.is_some() {
                        break;
                    }
                }
            }
            let _ = RegCloseKey(key);
            if found.is_some() {
                return found;
            }
        }
    }
    None
}

/// Runs ViGEmBus's installer at [path] silently and waits: as it is when
/// this is elevated (the service), otherwise with Windows asking for an
/// administrator's approval at the computer. The code it ended with.
pub fn run_installer(path: &std::path::Path, elevated: bool) -> anyhow::Result<u32> {
    use anyhow::Context;
    const ARGS: [&str; 2] = ["/qn", "/norestart"];
    if elevated {
        let status = std::process::Command::new(path).args(ARGS).status().context("couldn't run the installer")?;
        return Ok(status.code().unwrap_or(1) as u32);
    }
    use windows::Win32::Foundation::{CloseHandle, ERROR_CANCELLED};
    use windows::Win32::System::Threading::{GetExitCodeProcess, INFINITE, WaitForSingleObject};
    use windows::Win32::UI::Shell::{SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW, ShellExecuteExW};
    use windows::Win32::UI::WindowsAndMessaging::SW_HIDE;
    use windows::core::PCWSTR;
    let file = super::wide(&path.to_string_lossy());
    let verb = super::wide("runas");
    let params = super::wide(&ARGS.join(" "));
    let mut info = SHELLEXECUTEINFOW {
        cbSize: size_of::<SHELLEXECUTEINFOW>() as u32,
        fMask: SEE_MASK_NOCLOSEPROCESS,
        lpVerb: PCWSTR(verb.as_ptr()),
        lpFile: PCWSTR(file.as_ptr()),
        lpParameters: PCWSTR(params.as_ptr()),
        nShow: SW_HIDE.0,
        ..Default::default()
    };
    // SAFETY: the strings outlive the call; the process handle is waited on and closed.
    unsafe {
        if let Err(e) = ShellExecuteExW(&mut info) {
            if e.code() == ERROR_CANCELLED.to_hresult() {
                anyhow::bail!("the administrator approval at the computer was declined");
            }
            return Err(e).context("Windows didn't run the installer");
        }
        let process = info.hProcess;
        WaitForSingleObject(process, INFINITE);
        let mut code = 1u32;
        let _ = GetExitCodeProcess(process, &mut code);
        let _ = CloseHandle(process);
        Ok(code)
    }
}
