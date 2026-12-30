//! What this computer is, for the viewer: the system and its version, the
//! desktop, and what the picture is made with. The app shows the system's
//! logo on the host and the rest in the session's details, and picks what
//! fits it (Ctrl+Alt+Del is a Windows thing).
//!
//! The system part is each OS's own (Linux from os-release, uname and the
//! desktop's tools; Windows in win/about.rs); the rest, what the agent can
//! do, is shared.

use periscope_stream::wire::About;

#[cfg(target_os = "linux")]
use std::process::Command;
#[cfg(target_os = "linux")]
use std::time::Duration;

pub fn about() -> About {
    let mut about = system();
    about.files = true;
    about.moves = true;
    about.gamepads = crate::gamepad::available();
    about.gamepad_driver = crate::controller_support::installed();
    about.gamepad_driver_action = crate::controller_support::action().map(str::to_owned);
    about.display_driver = crate::display_support::installed();
    about.display_driver_action = crate::display_support::action().map(str::to_owned);
    about.connection_notices = Some(!crate::access::Access::load().quiet_connections);
    // None for a help session (never locked), as the server's later
    // About says (server.rs fresh).
    about.lock_on_disconnect = crate::lock_leave::possible().then(|| crate::access::Access::load().lock_on_disconnect);
    about.virtual_display = crate::virtual_display::available();
    // A viewer's pen as a pen here, or why not (see crate::pen).
    let pen = crate::pen::possible();
    about.pen = Some(pen.is_ok());
    about.pen_why = pen.err().map(str::to_owned);
    // Said where there's someone to chat with (see serve.rs).
    about.chat = false;
    about.game_mode = false;
    about
}

#[cfg(windows)]
fn system() -> About {
    crate::win::about::system()
}

#[cfg(target_os = "linux")]
fn system() -> About {
    let release = std::fs::read_to_string("/etc/os-release")
        .or_else(|_| std::fs::read_to_string("/usr/lib/os-release"))
        .unwrap_or_default();
    let field = |key: &str| {
        release.lines().find_map(|l| {
            let v = l.strip_prefix(key)?.strip_prefix('=')?;
            Some(v.trim().trim_matches('"').to_owned()).filter(|v| !v.is_empty())
        })
    };
    let uname = uname();
    About {
        id: Some(field("ID").unwrap_or_else(|| "linux".to_owned())),
        name: field("PRETTY_NAME").or_else(|| field("NAME")).or_else(|| Some("Linux".to_owned())),
        version: field("VERSION_ID"),
        kernel: uname.as_ref().map(|u| format!("{} {}", u.0, u.1)),
        arch: uname.as_ref().map(|u| u.2.clone()),
        host: uname.as_ref().map(|u| u.3.clone()),
        desktop: desktop(),
        session: std::env::var("XDG_SESSION_TYPE").ok().map(|s| match s.as_str() {
            "wayland" => "Wayland".to_owned(),
            "x11" => "X11".to_owned(),
            other => other.to_owned(),
        }),
        gpu: crate::gpu::gpu().and_then(|g| g.name()).or_else(nvidia_name),
        encoder: Some(if crate::gpu::gpu().is_some() {
            if crate::encode::hevc_available() {
                "H.264 and H.265 on the graphics card (VAAPI)".to_owned()
            } else {
                "H.264 on the graphics card (VAAPI)".to_owned()
            }
        } else if crate::encode::nvidia() && crate::encode::hevc_available() {
            "H.264 and H.265 on the graphics card (NVIDIA NVENC)".to_owned()
        } else {
            "H.264".to_owned()
        }),
        ..About::default()
    }
}

/// The NVIDIA card's name, as its own driver says it.
#[cfg(target_os = "linux")]
fn nvidia_name() -> Option<String> {
    std::fs::read_dir("/proc/driver/nvidia/gpus").ok()?.flatten().find_map(|card| {
        let said = std::fs::read_to_string(card.path().join("information")).ok()?;
        nvidia_model(&said)
    })
}

/// The Model line of what the driver says of a card.
#[cfg(target_os = "linux")]
fn nvidia_model(said: &str) -> Option<String> {
    let model = said.lines().find_map(|l| l.strip_prefix("Model:"))?.trim();
    (!model.is_empty()).then(|| model.to_owned())
}

/// System, release, machine and node name, as uname gives them.
#[cfg(target_os = "linux")]
fn uname() -> Option<(String, String, String, String)> {
    // SAFETY: utsname is plain data, filled in by uname.
    let mut u: libc::utsname = unsafe { std::mem::zeroed() };
    if unsafe { libc::uname(&mut u) } != 0 {
        return None;
    }
    let s = |f: &[libc::c_char]| {
        let bytes: Vec<u8> = f.iter().take_while(|c| **c != 0).map(|c| *c as u8).collect();
        String::from_utf8_lossy(&bytes).into_owned()
    };
    Some((s(&u.sysname), s(&u.release), s(&u.machine), s(&u.nodename)))
}

/// The desktop and its version.
#[cfg(target_os = "linux")]
fn desktop() -> Option<String> {
    let current = std::env::var("XDG_CURRENT_DESKTOP").ok()?;
    let first = current.split(':').next().unwrap_or(&current).to_owned();
    // The running shell says at once over D-Bus; its command takes seconds.
    let version = |cmd: &str, bus: (&str, &str, &str, &str)| -> Option<String> {
        dbus_string(bus).or_else(|| {
            let out = run(cmd, &["--version"])?;
            out.split_whitespace().last().map(str::to_owned)
        })
    };
    Some(match first.as_str() {
        "KDE" => match version(
            "plasmashell",
            ("org.kde.plasmashell", "/MainApplication", "org.qtproject.Qt.QCoreApplication", "applicationVersion"),
        ) {
            Some(v) => format!("KDE Plasma {v}"),
            None => "KDE Plasma".to_owned(),
        },
        "GNOME" => match version(
            "gnome-shell",
            ("org.gnome.Shell", "/org/gnome/Shell", "org.gnome.Shell", "ShellVersion"),
        ) {
            Some(v) => format!("GNOME {v}"),
            None => "GNOME".to_owned(),
        },
        other => other.to_owned(),
    })
}

#[cfg(target_os = "linux")]
/// A string property on the session bus: (service, path, interface, name).
fn dbus_string((service, path, interface, name): (&str, &str, &str, &str)) -> Option<String> {
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().ok()?;
    // The whole of it in the time: a session bus that takes the connection
    // and never answers would otherwise hold the agent's start for good.
    runtime.block_on(async {
        tokio::time::timeout(Duration::from_millis(500), async {
            let conn = zbus::Connection::session().await.ok()?;
            let proxy = zbus::Proxy::new(&conn, service, path, interface).await.ok()?;
            proxy.get_property::<String>(name).await.ok()
        })
        .await
        .ok()?
    })
}

/// A command's first line of output, given a couple of seconds.
#[cfg(target_os = "linux")]
fn run(cmd: &str, args: &[&str]) -> Option<String> {
    let mut child = Command::new(cmd)
        .args(args)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .spawn()
        .ok()?;
    let deadline = std::time::Instant::now() + Duration::from_secs(2);
    loop {
        if child.try_wait().ok()?.is_some() {
            break;
        }
        if std::time::Instant::now() > deadline {
            let _ = child.kill();
            let _ = child.wait();
            return None;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    let out = child.wait_with_output().ok()?;
    String::from_utf8(out.stdout)
        .ok()?
        .lines()
        .next()
        .map(str::to_owned)
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    #[test]
    fn an_nvidia_card_goes_by_its_model() {
        let said = "Model: \t\t NVIDIA GeForce RTX 4090\nIRQ:   \t\t 121\nGPU Firmware: \t 595.71.05\n";
        assert_eq!(super::nvidia_model(said).as_deref(), Some("NVIDIA GeForce RTX 4090"));
        assert_eq!(super::nvidia_model("IRQ: 121\n"), None);
    }
}
