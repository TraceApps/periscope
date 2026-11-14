//! The computer as a server's admin sees it on its page, on Windows: the
//! same report Linux's machine.rs makes (maker and model, processor,
//! memory, disks, battery, when it started, who's signed in, networks with
//! their addresses and MAC addresses), from the registry and Windows' own
//! calls.

use serde_json::{Value, json};
use windows::Win32::NetworkManagement::IpHelper::{
    GAA_FLAG_SKIP_ANYCAST, GAA_FLAG_SKIP_DNS_SERVER, GAA_FLAG_SKIP_MULTICAST, GetAdaptersAddresses,
    IF_TYPE_ETHERNET_CSMACD, IF_TYPE_IEEE80211, IF_TYPE_SOFTWARE_LOOPBACK, IP_ADAPTER_ADDRESSES_LH,
};
use windows::Win32::NetworkManagement::Ndis::IfOperStatusUp;
use windows::Win32::Networking::WinSock::{AF_INET, AF_INET6, AF_UNSPEC, SOCKADDR_IN, SOCKADDR_IN6};
use windows::Win32::Storage::FileSystem::{GetDiskFreeSpaceExW, GetLogicalDrives, GetVolumeInformationW};
use windows::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};
use windows::Win32::System::Registry::{HKEY, HKEY_LOCAL_MACHINE, RRF_RT_REG_SZ, RegGetValueW};
use windows::Win32::System::SystemInformation::{GetTickCount64, GlobalMemoryStatusEx, MEMORYSTATUSEX};
use windows::core::PCWSTR;

use super::wide;

pub fn machine() -> Value {
    let mut memory = MEMORYSTATUSEX { dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
    // SAFETY: a struct sized as asked.
    let memory = unsafe { GlobalMemoryStatusEx(&mut memory) }.ok().map(|_| memory);
    // SAFETY: no arguments.
    let up = unsafe { GetTickCount64() } / 1000;
    let boot = crate::access::now().saturating_sub(up);
    let (addresses, cards) = adapters();
    json!({
        "model": model(),
        "battery": battery(),
        "cpu": registry(HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString")
            .map(|s| s.trim().to_owned()),
        "cores": std::thread::available_parallelism().ok().map(|n| n.get()),
        "memory": memory.map(|m| m.ullTotalPhys),
        "memory_free": memory.map(|m| m.ullAvailPhys),
        "disks": disks(),
        "boot": boot,
        "user": super::session::user_name(),
        // The person at the computer (the service's own account isn't one).
        "signed_in": if super::paths::service_mode() { super::session::console_user_name() } else { super::session::user_name().unwrap_or_default() },
        "addresses": addresses,
        "cards": cards,
    })
}

/// A string value from the registry.
pub fn registry(root: HKEY, key: &str, name: &str) -> Option<String> {
    let (k, n) = (wide(key), wide(name));
    let mut buf = [0u16; 512];
    let mut size = (buf.len() * 2) as u32;
    // SAFETY: the buffer's size is given in bytes.
    unsafe {
        RegGetValueW(root, PCWSTR(k.as_ptr()), PCWSTR(n.as_ptr()), RRF_RT_REG_SZ, None, Some(buf.as_mut_ptr().cast()), Some(&mut size))
            .ok()
            .ok()?;
    }
    Some(super::from_wide(&buf)).filter(|s| !s.is_empty())
}

/// Who made it and what it is, as its firmware says.
fn model() -> Option<String> {
    const PLACEHOLDERS: [&str; 6] = [
        "To Be Filled By O.E.M.",
        "System Product Name",
        "Default string",
        "System manufacturer",
        "Not Specified",
        "Standard PC (Q35 + ICH9, 2009)",
    ];
    let bios = r"HARDWARE\DESCRIPTION\System\BIOS";
    let read = |name: &str| {
        registry(HKEY_LOCAL_MACHINE, bios, name)
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty() && !PLACEHOLDERS.iter().any(|p| s.eq_ignore_ascii_case(p)))
    };
    let (vendor, product) = (read("SystemManufacturer"), read("SystemProductName"));
    let (vendor, product) = match product {
        Some(p) => (vendor, Some(p)),
        None => (read("BaseBoardManufacturer").or(vendor), read("BaseBoardProduct")),
    };
    match (vendor, product) {
        (Some(v), Some(p)) if p.starts_with(&v) => Some(p),
        (Some(v), Some(p)) => Some(format!("{v} {p}")),
        (v, p) => v.or(p),
    }
}

/// A laptop's battery: how full, and whether it's charging.
fn battery() -> Option<Value> {
    let mut s = SYSTEM_POWER_STATUS::default();
    // SAFETY: a struct filled in by the call.
    unsafe { GetSystemPowerStatus(&mut s) }.ok()?;
    // 128: no battery; 255: unknown.
    if s.BatteryFlag & 128 != 0 || s.BatteryFlag == 255 || s.BatteryLifePercent > 100 {
        return None;
    }
    Some(json!({ "level": s.BatteryLifePercent, "charging": s.BatteryFlag & 8 != 0 }))
}

/// Each fixed disk with a letter: its size, what's free, its name (the
/// volume label, "" for none) and whether Windows is on it.
fn disks() -> Vec<Value> {
    // SAFETY: no arguments.
    let letters = unsafe { GetLogicalDrives() };
    let system = std::env::var("SystemDrive").unwrap_or_else(|_| "C:".to_owned()).to_ascii_uppercase();
    (0..26u8)
        .filter(|i| letters & (1 << i) != 0)
        .filter_map(|i| {
            let root = format!("{}:\\", (b'A' + i) as char);
            let w = wide(&root);
            // Only fixed disks: not CDs, network shares or card readers.
            // SAFETY: a plain path.
            if unsafe { windows::Win32::Storage::FileSystem::GetDriveTypeW(PCWSTR(w.as_ptr())) } != 3 {
                return None;
            }
            let (mut free, mut total) = (0u64, 0u64);
            // SAFETY: plain numbers filled in.
            unsafe { GetDiskFreeSpaceExW(PCWSTR(w.as_ptr()), Some(&mut free), Some(&mut total), None) }.ok()?;
            let mut name = [0u16; 261];
            // SAFETY: a plain path and a buffer of its stated size; the rest left out.
            let label = unsafe { GetVolumeInformationW(PCWSTR(w.as_ptr()), Some(&mut name), None, None, None, None) }
                .ok()
                .map(|_| String::from_utf16_lossy(&name[..name.iter().position(|c| *c == 0).unwrap_or(name.len())]).trim().to_owned())
                .unwrap_or_default();
            let is_system = root[..2].eq_ignore_ascii_case(&system);
            Some(json!({ "path": root, "size": total, "free": free, "label": label, "system": is_system }))
        })
        .collect()
}

/// Its addresses, by network: not the loopback's, a link's own, or virtual
/// machines' adapters that aren't up; and its wired cards, up or not (a
/// wired card whose link isn't up yet is still the one Wake-on-LAN
/// reaches; Wi-Fi doesn't wake a sleeping computer).
fn adapters() -> (Vec<Value>, Vec<Value>) {
    let mut out = Vec::new();
    let mut cards = Vec::new();
    let mut size = 16_000u32;
    let mut buf: Vec<u64> = Vec::new();
    // SAFETY: the list is read within the buffer it was written to, sized
    // by the call (which says when it needs more).
    unsafe {
        for _ in 0..3 {
            buf = vec![0u64; size as usize / 8 + 1];
            let ret = GetAdaptersAddresses(
                AF_UNSPEC.0 as u32,
                GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
                None,
                Some(buf.as_mut_ptr().cast()),
                &mut size,
            );
            if ret == 0 {
                break;
            }
            if ret != 111 {
                // Anything but "buffer too small".
                return (out, cards);
            }
        }
        let mut at = buf.as_ptr() as *const IP_ADAPTER_ADDRESSES_LH;
        while !at.is_null() {
            let a = &*at;
            at = a.Next;
            if a.IfType == IF_TYPE_SOFTWARE_LOOPBACK {
                continue;
            }
            let name = a.FriendlyName.to_string().unwrap_or_default();
            // Hyper-V's and WSL's vEthernet, VirtualBox's and VMware's
            // host-only networks are Ethernet to Windows, but a wake sent to
            // their MAC address never reaches the computer.
            let kind = crate::wol::windows_adapter_kind(
                a.IfType == IF_TYPE_IEEE80211,
                a.IfType == IF_TYPE_ETHERNET_CSMACD,
                &name,
                &a.Description.to_string().unwrap_or_default(),
            );
            let mac = (a.PhysicalAddressLength == 6)
                .then(|| a.PhysicalAddress[..6].iter().map(|b| format!("{b:02x}")).collect::<Vec<_>>().join(":"))
                .filter(|m| m != "00:00:00:00:00:00");
            // Its wired cards, up or not (see adapters).
            if kind == "wired"
                && let Some(mac) = &mac
            {
                cards.push(json!({ "network": name, "kind": kind, "mac": mac }));
            }
            if a.OperStatus != IfOperStatusUp {
                continue;
            }
            let mut u = a.FirstUnicastAddress;
            while !u.is_null() {
                let ua = &*u;
                u = ua.Next;
                let sa = ua.Address.lpSockaddr;
                if sa.is_null() {
                    continue;
                }
                let address = match (*sa).sa_family {
                    AF_INET => {
                        let sin = &*(sa as *const SOCKADDR_IN);
                        std::net::IpAddr::from(sin.sin_addr.S_un.S_addr.to_ne_bytes())
                    }
                    AF_INET6 => {
                        let sin6 = &*(sa as *const SOCKADDR_IN6);
                        std::net::IpAddr::from(sin6.sin6_addr.u.Byte)
                    }
                    _ => continue,
                };
                let link_local = match address {
                    std::net::IpAddr::V6(v6) => v6.segments()[0] & 0xffc0 == 0xfe80,
                    std::net::IpAddr::V4(v4) => v4.is_link_local(),
                };
                if address.is_loopback() || link_local {
                    continue;
                }
                out.push(json!({ "network": name, "address": address.to_string(), "kind": kind, "mac": mac }));
            }
        }
    }
    crate::wol::keep_external_switch(&mut out);
    (out, cards)
}
