//! The computer as a server's admin sees it on its page: the processor, the
//! memory, the disks and how full they are, when it started, who's signed
//! in, and its addresses on its networks. Sent when the agent connects to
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
        "cpu": cpu,
        "cores": std::thread::available_parallelism().ok().map(|n| n.get()),
        "memory": kb("MemTotal"),
        "memory_free": kb("MemAvailable"),
        "disks": disks(),
        "boot": boot,
        "user": std::env::var("USER").ok(),
        "addresses": addresses(),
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
/// or containers' and virtual machines' bridges.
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
        if ["lo", "docker", "veth", "br-", "virbr", "vnet"].iter().any(|p| name.starts_with(p)) {
            continue;
        }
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
        out.push(json!({ "network": name, "address": address.to_string() }));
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
        assert!(m["cores"].as_u64().is_some_and(|n| n > 0));
        assert!(m["memory"].as_u64().is_some_and(|n| n > 0));
        assert!(m["boot"].as_i64().is_some_and(|t| t > 1_000_000_000));
        let disks = m["disks"].as_array().unwrap();
        assert!(disks.iter().any(|d| d["path"] == "/" && d["size"].as_u64() > d["free"].as_u64()));
    }
}
