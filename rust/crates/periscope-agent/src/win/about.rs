//! What this computer is, on Windows: the edition and version, the build,
//! the graphics card, and how the picture is encoded. The shared about.rs
//! fills in the rest (files, controllers, and so on).

use periscope_stream::wire::About;
use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;

use super::machine::registry;

pub fn system() -> About {
    let cv = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
    // "Windows 11 Pro". The product name still says "Windows 10" on 11, so
    // the build number decides which it is (11 is build 22000 and up).
    let mut name = registry(HKEY_LOCAL_MACHINE, cv, "ProductName").unwrap_or_else(|| "Windows".to_owned());
    let build: u32 = registry(HKEY_LOCAL_MACHINE, cv, "CurrentBuildNumber").and_then(|b| b.parse().ok()).unwrap_or(0);
    if build >= 22000 {
        name = name.replace("Windows 10", "Windows 11");
    }
    // "23H2", and the full build like "22631.4169".
    let display = registry(HKEY_LOCAL_MACHINE, cv, "DisplayVersion");
    let ubr: Option<u32> = registry(HKEY_LOCAL_MACHINE, cv, "UBR").and_then(|u| u.parse().ok());
    let kernel = Some(match ubr {
        Some(ubr) => format!("Windows build {build}.{ubr}"),
        None => format!("Windows build {build}"),
    });
    let gpu = graphics_card();
    About {
        id: Some("windows".to_owned()),
        name: Some(name),
        version: display,
        kernel,
        arch: Some(arch()),
        host: hostname(),
        desktop: None,
        session: None,
        encoder: Some(match &gpu {
            Some(_) => "H.264 on the graphics card".to_owned(),
            None => "H.264".to_owned(),
        }),
        gpu,
        ..About::default()
    }
}

/// The main graphics card's name, from the registry's list of display
/// adapters (the first with a name).
fn graphics_card() -> Option<String> {
    let base = r"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}";
    for i in 0..8 {
        if let Some(name) = registry(HKEY_LOCAL_MACHINE, &format!("{base}\\{i:04}"), "DriverDesc") {
            return Some(name);
        }
    }
    None
}

fn arch() -> String {
    match std::env::var("PROCESSOR_ARCHITECTURE").as_deref() {
        Ok("AMD64") => "x86_64".to_owned(),
        Ok("ARM64") => "aarch64".to_owned(),
        Ok("x86") => "x86".to_owned(),
        Ok(other) => other.to_owned(),
        Err(_) => "x86_64".to_owned(),
    }
}

fn hostname() -> Option<String> {
    std::env::var("COMPUTERNAME").ok().filter(|h| !h.is_empty())
}
