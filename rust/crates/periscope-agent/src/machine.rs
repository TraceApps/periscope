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
        "cards": cards(),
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

/// The computer's disks, the system's first: their size and what's free.
fn disks() -> Vec<Value> {
    let mounts = std::fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    // /dev/mapper/vg-root and /dev/dm-0 are one device (LVM, LUKS): named as
    // /dev/disk/by-label names it.
    let canonical = |device: &str| std::fs::canonicalize(device).map(|p| p.to_string_lossy().into_owned()).unwrap_or_else(|_| device.to_owned());
    real_disks(&mounts, &labels(), canonical)
        .into_iter()
        .filter_map(|d| {
            let path = std::ffi::CString::new(d.at.clone()).ok()?;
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

/// A disk (a partition, a volume, a ZFS pool) the computer keeps files on.
#[derive(Debug, PartialEq)]
struct Disk {
    /// Where it's mounted, as it's shown: "/" when it holds the system, else
    /// its own place ("/mnt/Storage").
    mount: String,
    /// Where it's measured: the same, but for a system that runs from a
    /// read-only image over it (Fedora Atomic's /sysroot).
    at: String,
    /// Its filesystem's label ("Storage"), as a file manager names it.
    label: Option<String>,
    /// The system is on it.
    system: bool,
}

/// The real disks in [mounts] (/proc/self/mounts), one per device: btrfs
/// subvolumes ("/", "/home", "/var/log" from one partition), a ZFS pool's
/// datasets and bind mounts are one disk, named by [labels] (device to
/// label; [canonical] turns a device's name into the one they're kept
/// by). Not memory, loop files (snaps), network shares, or places that
/// aren't someone's files (/boot, /etc's bind-mounted files, containers'
/// own); drives a file manager mounts (/media, /run/media) are.
fn real_disks(mounts: &str, labels: &std::collections::HashMap<String, String>, canonical: impl Fn(&str) -> String) -> Vec<Disk> {
    const FILESYSTEMS: [&str; 11] = ["ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "zfs", "bcachefs", "ntfs", "ntfs3", "exfat"];
    const NOT_FILES: [&str; 10] = ["/boot", "/efi", "/etc", "/snap", "/var/lib/docker", "/var/lib/containers", "/run", "/proc", "/sys", "/dev"];
    let under = |mount: &str, place: &str| mount == place || mount.starts_with(&format!("{place}/"));
    let mut by_device: Vec<(String, Disk)> = Vec::new();
    for line in mounts.lines() {
        let mut f = line.split_whitespace();
        let (Some(device), Some(mount), Some(kind)) = (f.next(), f.next(), f.next()) else { continue };
        let mount = unescape_octal(mount);
        let block = device.starts_with("/dev/") && !["/dev/loop", "/dev/zram", "/dev/ram"].iter().any(|d| device.starts_with(d));
        let real = match kind {
            // A dataset of a pool ("rpool/ROOT/ubuntu"): the pool's the disk.
            "zfs" => !device.starts_with('/'),
            _ => block && (FILESYSTEMS.contains(&kind) || kind == "fuseblk" || kind == "vfat"),
        };
        let files = under(&mount, "/run/media") || !NOT_FILES.iter().any(|n| under(&mount, n));
        if !real || !files {
            continue;
        }
        let device = if kind == "zfs" { format!("zfs:{}", device.split('/').next().unwrap_or(device)) } else { canonical(device) };
        // The system's disk: "/", or what a read-only system image is laid
        // over (Fedora Atomic, Silverblue: "/" is composefs).
        let system = mount == "/" || mount == "/sysroot";
        let shown = if system { "/".to_owned() } else { mount.clone() };
        match by_device.iter_mut().find(|(d, _)| *d == device) {
            // The same device again: kept at "/" if it's there, else at its
            // shortest place.
            Some((_, disk)) => {
                if (system && (!disk.system || mount == "/")) || (!disk.system && !system && mount.len() < disk.mount.len()) {
                    disk.mount = shown;
                    disk.at = mount;
                }
                disk.system |= system;
            }
            None => {
                let label = labels.get(&device).cloned();
                by_device.push((device, Disk { mount: shown, at: mount, label, system }));
            }
        }
    }
    let mut out: Vec<Disk> = by_device.into_iter().map(|(_, d)| d).collect();
    // The system's first, then by where they're mounted.
    out.sort_by(|a, b| b.system.cmp(&a.system).then_with(|| a.mount.cmp(&b.mount)));
    out
}

/// A mount point as /proc/self/mounts writes it, with a space, tab, newline
/// or backslash as \NNN (octal).
fn unescape_octal(p: &str) -> String {
    let b = p.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'\\' && i + 3 < b.len() && b[i + 1..i + 4].iter().all(|c| (b'0'..=b'7').contains(c)) {
            out.push(((b[i + 1] - b'0') << 6) | ((b[i + 2] - b'0') << 3) | (b[i + 3] - b'0'));
            i += 4;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// A label as /dev/disk/by-label names it, with what can't be in a file
/// name as \xHH.
fn unescape_hex(name: &str) -> String {
    let b = name.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        let hex = b.get(i + 2..i + 4).and_then(|h| std::str::from_utf8(h).ok()).and_then(|h| u8::from_str_radix(h, 16).ok());
        match hex {
            Some(byte) if b[i] == b'\\' && b[i + 1] == b'x' => {
                out.push(byte);
                i += 4;
            }
            _ => {
                out.push(b[i]);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Each device's filesystem label, from /dev/disk/by-label, by the device's
/// real name (/dev/dm-0 for an LVM volume).
fn labels() -> std::collections::HashMap<String, String> {
    let mut out = std::collections::HashMap::new();
    for entry in std::fs::read_dir("/dev/disk/by-label").into_iter().flatten().flatten() {
        let name = unescape_hex(&entry.file_name().to_string_lossy());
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

/// Its wired network cards, with or without an address: a wired card whose
/// link isn't up yet (just after waking, Wi-Fi often comes first) is still
/// the one Wake-on-LAN reaches, so the server's told it's there. Real cards
/// only (with a device behind them), not bridges, dummies or a container
/// network's; Wi-Fi isn't listed, as it doesn't wake a sleeping computer.
fn cards() -> Vec<Value> {
    let mut out = Vec::new();
    for entry in std::fs::read_dir("/sys/class/net").into_iter().flatten().flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let sys = entry.path();
        let Some(kind) = crate::wol::linux_interface_kind(
            &name,
            sys.join("wireless").exists(),
            std::fs::read_to_string(sys.join("type")).is_ok_and(|t| t.trim() == "1"),
        ) else {
            continue;
        };
        if kind != "wired" || !sys.join("device").exists() {
            continue;
        }
        let Some(mac) = std::fs::read_to_string(sys.join("address"))
            .ok()
            .map(|m| m.trim().to_owned())
            .filter(|m| !m.is_empty() && m != "00:00:00:00:00:00")
        else {
            continue;
        };
        out.push(json!({ "network": name, "kind": kind, "mac": mac }));
    }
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
        // In a container (CI's agent tests) "/" is an overlay, not a disk.
        let mounts = std::fs::read_to_string("/proc/self/mounts").unwrap_or_default();
        let overlay = mounts.lines().any(|l| l.starts_with("overlay ") && l.split(' ').nth(1) == Some("/"));
        assert!(overlay || disks.iter().any(|d| d["path"] == "/" && d["size"].as_u64() > d["free"].as_u64()));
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
        let got = real_disks(mounts, &labels, str::to_owned);
        assert_eq!(
            got,
            vec![
                disk("/", Some("ArchLinux"), true),
                disk("/media/sam/USB Stick", None, false),
                disk("/mnt/Storage", Some("Storage"), false),
                disk("/mnt/Virtual_Machines", Some("Virtual_Machines"), false),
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
        let got = real_disks(mounts, &Default::default(), str::to_owned);
        assert_eq!(got.iter().map(|d| (d.mount.as_str(), d.system)).collect::<Vec<_>>(), vec![("/", true), ("/home", false)]);
    }

    fn disk(mount: &str, label: Option<&str>, system: bool) -> Disk {
        Disk { mount: mount.into(), at: mount.into(), label: label.map(str::to_owned), system }
    }

    fn shown(got: &[Disk]) -> Vec<(&str, bool)> {
        got.iter().map(|d| (d.mount.as_str(), d.system)).collect()
    }

    #[test]
    fn a_zfs_root_is_one_disk_per_pool() {
        // Ubuntu on ZFS: the system and home are datasets of rpool; a second
        // pool holds the media.
        let mounts = "\
rpool/ROOT/ubuntu_abc / zfs rw 0 0
rpool/USERDATA/home_abc /home zfs rw 0 0
rpool/ROOT/ubuntu_abc/var/log /var/log zfs rw 0 0
bpool/BOOT/ubuntu_abc /boot zfs rw 0 0
tank/media /tank/media zfs rw 0 0
";
        assert_eq!(shown(&real_disks(mounts, &Default::default(), str::to_owned)), vec![("/", true), ("/tank/media", false)]);
    }

    #[test]
    fn drives_a_file_manager_mounted_under_run_media_are_listed() {
        let mounts = "/dev/sda2 / ext4 rw 0 0\nrun /run tmpfs rw 0 0\n/dev/sdb1 /run/media/sam/Backup\\040Drive ext4 rw 0 0\n/dev/sdc1 /run/user/1000/doc fuseblk rw 0 0\n";
        assert_eq!(shown(&real_disks(mounts, &Default::default(), str::to_owned)), vec![("/", true), ("/run/media/sam/Backup Drive", false)]);
    }

    #[test]
    fn an_lvm_volume_gets_its_label_by_its_real_device() {
        let mounts = "/dev/mapper/vg-root / ext4 rw 0 0\n/dev/mapper/vg-data /srv/data xfs rw 0 0\n";
        let labels = [("/dev/dm-0", "System"), ("/dev/dm-1", "Data")].into_iter().map(|(d, l)| (d.to_owned(), l.to_owned())).collect();
        let real = |d: &str| match d {
            "/dev/mapper/vg-root" => "/dev/dm-0".to_owned(),
            "/dev/mapper/vg-data" => "/dev/dm-1".to_owned(),
            other => other.to_owned(),
        };
        assert_eq!(real_disks(mounts, &labels, real), vec![disk("/", Some("System"), true), disk("/srv/data", Some("Data"), false)]);
    }

    #[test]
    fn a_system_image_over_sysroot_and_a_containers_files_arent_disks_of_their_own() {
        // Fedora Atomic: "/" is composefs over the real disk at /sysroot,
        // with /etc and /var bound from it.
        let mounts = "\
composefs / overlay ro 0 0
/dev/nvme0n1p3 /sysroot btrfs ro,subvol=/root 0 0
/dev/nvme0n1p3 /etc btrfs rw,subvol=/root 0 0
/dev/nvme0n1p3 /var btrfs rw,subvol=/root 0 0
/dev/nvme0n1p3 /var/home btrfs rw,subvol=/home 0 0
/dev/nvme0n1p2 /boot ext4 rw 0 0
";
        let got = real_disks(mounts, &Default::default(), str::to_owned);
        assert_eq!(got, vec![Disk { mount: "/".into(), at: "/sysroot".into(), label: None, system: true }]);
        // The agent in a container: its files bound in one by one.
        let mounts = "overlay / overlay rw 0 0\n/dev/sda2 /etc/hosts ext4 rw 0 0\n/dev/sda2 /etc/resolv.conf ext4 rw 0 0\n";
        assert_eq!(real_disks(mounts, &Default::default(), str::to_owned), vec![]);
    }

    #[test]
    fn escaped_names_are_read_back() {
        assert_eq!(unescape_octal("/mnt/My\\040Disk\\011x\\012y\\134z"), "/mnt/My Disk\tx\ny\\z");
        assert_eq!(unescape_octal("/mnt/plain\\9"), "/mnt/plain\\9");
        assert_eq!(unescape_hex("My\\x20Disk\\x2fOld\\x28A\\x29"), "My Disk/Old(A)");
        assert_eq!(unescape_hex("Odd\\x"), "Odd\\x");
    }
}
