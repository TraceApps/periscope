//! The computer as a server's admin sees it on its page: its maker and
//! model, the processor, the memory, the disks and how full they are, a
//! laptop's battery, when it started, who's signed in, and its networks
//! (wired or Wi-Fi, their addresses and MAC addresses). Sent when the agent connects to
//! its server, and every so often after (the disks fill, the addresses
//! change).
//!
//! Linux here, from /proc and the C library; other systems get their own.

use std::ffi::CStr;
use std::os::unix::fs::MetadataExt as _;

use serde_json::{Value, json};

pub fn machine() -> Value {
    let cpuinfo = std::fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
    let cpu = cpuinfo
        .lines()
        .find_map(|l| l.strip_prefix("model name")?.split_once(':').map(|(_, v)| v.trim().to_owned()));
    let meminfo = std::fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let kb = |key: &str| {
        meminfo.lines().find_map(|l| {
            let v = l.strip_prefix(key)?.strip_prefix(':')?;
            v.split_whitespace().next()?.parse::<u64>().ok().map(|k| k * 1024)
        })
    };
    let boot = std::fs::read_to_string("/proc/stat")
        .ok()
        .and_then(|s| s.lines().find_map(|l| l.strip_prefix("btime ")?.trim().parse::<i64>().ok()));
    json!({
        "model": model(),
        "battery": battery(),
        "cpu": cpu,
        "cores": std::thread::available_parallelism().ok().map(|n| n.get()),
        "memory": kb("MemTotal"),
        "memory_free": kb("MemAvailable"),
        "disks": disks(),
        "boot": boot,
        "user": std::env::var("USER").ok(),
        // The person at the computer: the service (root) asks logind who's
        // in front; "" at the sign-in screen.
        "signed_in": if crate::hostd::system_mode() {
            crate::hostd::active_session().filter(|s| s.class == "user").map(|s| s.user).unwrap_or_default()
        } else {
            std::env::var("USER").unwrap_or_default()
        },
        "addresses": addresses(),
    })
}

/// Who made it and what it is, as its firmware says: "LENOVO ThinkPad X1
/// Carbon", or for a desktop built from parts, its board's maker and name.
fn model() -> Option<String> {
    let read = |f: &str| {
        std::fs::read_to_string(format!("/sys/class/dmi/id/{f}"))
            .ok()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty() && !PLACEHOLDERS.iter().any(|p| s.eq_ignore_ascii_case(p)))
    };
    const PLACEHOLDERS: [&str; 5] =
        ["To Be Filled By O.E.M.", "System Product Name", "Default string", "System manufacturer", "Not Specified"];
    let (vendor, product) = (read("sys_vendor"), read("product_name"));
    let (board_vendor, board) = (read("board_vendor"), read("board_name"));
    // A board's code as the product ("MS-7A40"), which its name says too.
    let (vendor, product) = match (product, &board) {
        (Some(p), Some(b)) if b.contains(&p) => (board_vendor.or(vendor), Some(b.clone())),
        (None, Some(b)) => (board_vendor.or(vendor), Some(b.clone())),
        (p, _) => (vendor, p),
    };
    match (vendor, product) {
        (Some(v), Some(p)) if p.starts_with(&v) => Some(p),
        (Some(v), Some(p)) => Some(format!("{v} {p}")),
        (v, p) => v.or(p),
    }
}

/// A laptop's battery: how full, and whether it's charging. Not a mouse's
/// or a keyboard's, which report theirs too.
fn battery() -> Option<Value> {
    let dir = std::fs::read_dir("/sys/class/power_supply").ok()?;
    dir.flatten().find_map(|e| {
        let read = |f: &str| std::fs::read_to_string(e.path().join(f)).ok().map(|s| s.trim().to_owned());
        if read("type").as_deref() != Some("Battery") || read("scope").as_deref() == Some("Device") {
            return None;
        }
        let level: u64 = read("capacity")?.parse().ok()?;
        Some(json!({ "level": level, "charging": read("status").as_deref() == Some("Charging") }))
    })
}

/// The system's disk and, when it's another one, the home folder's: their
/// size and what's free.
fn disks() -> Vec<Value> {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/".to_owned());
    let dev = |p: &str| std::fs::metadata(p).ok().map(|m| m.dev());
    let mut places = vec!["/".to_owned()];
    if dev(&home).is_some() && dev(&home) != dev("/") {
        places.push(home);
    }
    places
        .into_iter()
        .filter_map(|place| {
            let path = std::ffi::CString::new(place.clone()).ok()?;
            // SAFETY: statvfs fills in plain data for a valid path.
            let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
            if unsafe { libc::statvfs(path.as_ptr(), &mut s) } != 0 {
                return None;
            }
            let block = s.f_frsize as u64;
            Some(json!({ "path": place, "size": s.f_blocks as u64 * block, "free": s.f_bavail as u64 * block }))
        })
        .collect()
}

/// Its addresses, by network: not the loopback's, a link's own (fe80::),
/// or containers' and virtual machines' bridges and taps (see
/// wol::linux_interface_kind).
fn addresses() -> Vec<Value> {
    let mut out = Vec::new();
    let mut list: *mut libc::ifaddrs = std::ptr::null_mut();
    // SAFETY: getifaddrs hands back a list freed with freeifaddrs, below.
    if unsafe { libc::getifaddrs(&mut list) } != 0 {
        return out;
    }
    let mut at = list;
    while !at.is_null() {
        // SAFETY: a node of the list, alive until it's freed.
        let a = unsafe { &*at };
        at = a.ifa_next;
        if a.ifa_addr.is_null() {
            continue;
        }
        // SAFETY: the name is a C string in the node.
        let name = unsafe { CStr::from_ptr(a.ifa_name) }.to_string_lossy().into_owned();
        // Not the loopback, or containers' and virtual machines' networks.
        let sys = std::path::Path::new("/sys/class/net").join(&name);
        let Some(kind) = crate::wol::linux_interface_kind(
            &name,
            sys.join("wireless").exists(),
            std::fs::read_to_string(sys.join("type")).is_ok_and(|t| t.trim() == "1"),
        ) else {
            continue;
        };
        // SAFETY: the family says which kind of address it is.
        let address = match unsafe { (*a.ifa_addr).sa_family } as i32 {
            libc::AF_INET => {
                let sin = unsafe { &*(a.ifa_addr as *const libc::sockaddr_in) };
                std::net::IpAddr::from(u32::from_be(sin.sin_addr.s_addr).to_be_bytes())
            }
            libc::AF_INET6 => {
                let sin6 = unsafe { &*(a.ifa_addr as *const libc::sockaddr_in6) };
                std::net::IpAddr::from(sin6.sin6_addr.s6_addr)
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
        // Its hardware address, for waking it over the network (a VPN's
        // has none).
        let mac = std::fs::read_to_string(sys.join("address"))
            .ok()
            .map(|m| m.trim().to_owned())
            .filter(|m| !m.is_empty() && m != "00:00:00:00:00:00");
        out.push(json!({ "network": name, "address": address.to_string(), "kind": kind, "mac": mac }));
    }
    // SAFETY: the list getifaddrs made.
    unsafe { libc::freeifaddrs(list) };
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn this_computer_is_described() {
        let m = machine();
        logln!("{m:#}");
        assert!(m["cores"].as_u64().is_some_and(|n| n > 0));
        assert!(m["memory"].as_u64().is_some_and(|n| n > 0));
        assert!(m["boot"].as_i64().is_some_and(|t| t > 1_000_000_000));
        let disks = m["disks"].as_array().unwrap();
        assert!(disks.iter().any(|d| d["path"] == "/" && d["size"].as_u64() > d["free"].as_u64()));
    }
}
