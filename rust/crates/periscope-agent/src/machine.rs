//! The computer as a server's admin sees it on its page: its maker and
//! model, the processor, the memory, the disks and how full they are, a
//! laptop's battery, when it started, who's signed in, and its networks
//! (wired or Wi-Fi, their addresses and MAC addresses). Sent when the agent connects to
//! its server, and every so often after (the disks fill, the addresses
//! change).
//!
//! Linux here, from /proc and the C library; other systems get their own.

use std::ffi::CStr;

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
    let mounts = std::fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    real_disks(&mounts, &labels())
        .into_iter()
        .filter_map(|d| {
            let path = std::ffi::CString::new(d.mount.clone()).ok()?;
            // SAFETY: statvfs fills in plain data for a valid path.
            let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
            if unsafe { libc::statvfs(path.as_ptr(), &mut s) } != 0 {
                return None;
            }
            let block = s.f_frsize as u64;
            let size = s.f_blocks as u64 * block;
            // A boot or EFI partition, and the like: not a disk to fill.
            (size >= 1 << 30).then(|| {
                json!({ "path": d.mount, "label": d.label, "system": d.system, "size": size, "free": s.f_bavail as u64 * block })
            })
        })
        .collect()
}

/// A disk (a partition, a volume) the computer keeps files on.
#[derive(Debug, PartialEq)]
struct Disk {
    /// Where it's mounted: "/" when it holds the system, else its own
    /// place ("/mnt/Storage").
    mount: String,
    /// Its filesystem's label ("Storage"), as a file manager names it.
    label: Option<String>,
    /// The system is on it.
    system: bool,
}

/// The real disks in [mounts] (/proc/self/mounts), one per device: btrfs
/// subvolumes ("/", "/home", "/var/log" from one partition) and bind mounts
/// are one disk, named by [labels] (device to label). Not memory, loop
/// files (snaps), network shares, or places that aren't someone's files
/// (/boot, containers' own).
fn real_disks(mounts: &str, labels: &std::collections::HashMap<String, String>) -> Vec<Disk> {
    const FILESYSTEMS: [&str; 11] = ["ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "zfs", "bcachefs", "ntfs", "ntfs3", "exfat"];
    const NOT_FILES: [&str; 9] = ["/boot", "/efi", "/snap", "/var/lib/docker", "/var/lib/containers", "/run", "/proc", "/sys", "/dev"];
    let unescape = |p: &str| p.replace("\\040", " ").replace("\\011", "\t").replace("\\134", "\\");
    let mut by_device: Vec<(String, Disk)> = Vec::new();
    for line in mounts.lines() {
        let mut f = line.split_whitespace();
        let (Some(device), Some(mount), Some(kind)) = (f.next(), f.next(), f.next()) else { continue };
        let mount = unescape(mount);
        let real = device.starts_with("/dev/")
            && !device.starts_with("/dev/loop")
            && !device.starts_with("/dev/zram")
            && !device.starts_with("/dev/ram")
            && (FILESYSTEMS.contains(&kind) || kind == "fuseblk" || kind == "vfat");
        if !real || NOT_FILES.iter().any(|n| mount == *n || mount.starts_with(&format!("{n}/"))) {
            continue;
        }
        let system = mount == "/";
        match by_device.iter_mut().find(|(d, _)| d == device) {
            // The same device again: kept at "/" if it's there, else at its
            // shortest place.
            Some((_, disk)) => {
                if system || (!disk.system && mount.len() < disk.mount.len()) {
                    disk.mount = mount;
                }
                disk.system |= system;
            }
            None => by_device.push((device.to_owned(), Disk { mount, label: labels.get(device).cloned(), system })),
        }
    }
    let mut out: Vec<Disk> = by_device.into_iter().map(|(_, d)| d).collect();
    // The system's first, then by where they're mounted.
    out.sort_by(|a, b| b.system.cmp(&a.system).then_with(|| a.mount.cmp(&b.mount)));
    out
}

/// Each device's filesystem label, from /dev/disk/by-label.
fn labels() -> std::collections::HashMap<String, String> {
    let mut out = std::collections::HashMap::new();
    for entry in std::fs::read_dir("/dev/disk/by-label").into_iter().flatten().flatten() {
        // Labels with spaces and slashes are escaped there ("\x20").
        let name = entry.file_name().to_string_lossy().replace("\\x20", " ").replace("\\x2f", "/");
        if let Ok(device) = std::fs::canonicalize(entry.path()) {
            out.insert(device.to_string_lossy().into_owned(), name);
        }
    }
    out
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

#[cfg(test)]
mod disk_tests {
    use super::*;

    #[test]
    fn one_disk_per_device_named_as_a_file_manager_names_it() {
        // An Arch desktop: btrfs subvolumes of one NVMe partition, its EFI
        // partition, two more drives, a snap, a tmpfs and a network share.
        let mounts = "\
/dev/nvme0n1p2 / btrfs rw,noatime,subvol=/@ 0 0
proc /proc proc rw 0 0
tmpfs /tmp tmpfs rw 0 0
/dev/nvme0n1p2 /home btrfs rw,noatime,subvol=/@home 0 0
/dev/nvme0n1p2 /var/cache/pacman/pkg btrfs rw,subvol=/@pkg 0 0
/dev/nvme0n1p2 /var/log btrfs rw,subvol=/@log 0 0
/dev/nvme0n1p1 /boot vfat rw 0 0
/dev/sda1 /mnt/Virtual_Machines btrfs rw 0 0
/dev/sdb1 /mnt/Storage btrfs rw 0 0
/dev/loop3 /snap/core/123 squashfs ro 0 0
//nas/share /mnt/nas cifs rw 0 0
/dev/sdc1 /media/sam/USB\\040Stick exfat rw 0 0
";
        let labels: std::collections::HashMap<String, String> = [
            ("/dev/nvme0n1p2", "ArchLinux"),
            ("/dev/sda1", "Virtual_Machines"),
            ("/dev/sdb1", "Storage"),
        ]
        .into_iter()
        .map(|(d, l)| (d.to_owned(), l.to_owned()))
        .collect();
        let got = real_disks(mounts, &labels);
        assert_eq!(
            got,
            vec![
                Disk { mount: "/".into(), label: Some("ArchLinux".into()), system: true },
                Disk { mount: "/media/sam/USB Stick".into(), label: None, system: false },
                Disk { mount: "/mnt/Storage".into(), label: Some("Storage".into()), system: false },
                Disk { mount: "/mnt/Virtual_Machines".into(), label: Some("Virtual_Machines".into()), system: false },
            ]
        );
    }

    /// What this computer reports (`cargo test -p periscope-agent -- --ignored --nocapture this_computers_disks`).
    #[test]
    #[ignore]
    fn this_computers_disks() {
        println!("{}", serde_json::to_string_pretty(&disks()).unwrap());
    }

    #[test]
    fn a_separate_home_partition_is_its_own_disk() {
        let mounts = "/dev/sda2 / ext4 rw 0 0\n/dev/sda3 /home ext4 rw 0 0\n";
        let got = real_disks(mounts, &Default::default());
        assert_eq!(got.iter().map(|d| (d.mount.as_str(), d.system)).collect::<Vec<_>>(), vec![("/", true), ("/home", false)]);
    }
}
