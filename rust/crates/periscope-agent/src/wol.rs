//! Wake-on-LAN: a "magic packet" to wake a sleeping computer on the local
//! network. The server asks an online agent that shares the LAN to send it
//! (see crate::server), since the server usually can't reach that network
//! itself; the server also sends one directly when it is on the LAN.
//!
//! The packet is 6 bytes of 0xFF then the sleeping computer's MAC sixteen
//! times, broadcast over UDP. Works the same on every system.

use std::net::{Ipv4Addr, SocketAddr, UdpSocket};

use anyhow::{Context, Result, bail};

/// The magic packet for [mac] ("a1:b2:..." or "a1-b2-..."), as bytes.
pub fn magic_packet(mac: &str) -> Result<[u8; 102]> {
    let bytes = parse_mac(mac)?;
    let mut packet = [0xffu8; 102];
    for i in 0..16 {
        packet[6 + i * 6..6 + i * 6 + 6].copy_from_slice(&bytes);
    }
    Ok(packet)
}

/// A MAC address's six bytes.
pub fn parse_mac(mac: &str) -> Result<[u8; 6]> {
    let parts: Vec<&str> = mac.split([':', '-']).collect();
    if parts.len() != 6 {
        bail!("not a MAC address: {mac}");
    }
    let mut bytes = [0u8; 6];
    for (i, p) in parts.iter().enumerate() {
        bytes[i] = u8::from_str_radix(p, 16).with_context(|| format!("not a MAC address: {mac}"))?;
    }
    Ok(bytes)
}

/// Broadcasts a magic packet for [mac] on every network, to the ports
/// Wake-on-LAN uses (9, and 7 for older firmware). With [to], the address
/// it's woken at (newer servers say it), also to that network's broadcast
/// address and straight to it, as the app sends them: a broadcast to
/// 255.255.255.255 leaves only by the network card the default route uses,
/// which needn't be the one on the sleeping computer's network. What was
/// sent, for the log.
pub fn wake(mac: &str, to: Option<Ipv4Addr>) -> Result<Vec<Ipv4Addr>> {
    let packet = magic_packet(mac)?;
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).context("no socket")?;
    socket.set_broadcast(true)?;
    let mut sent = Vec::new();
    for dest in destinations(to) {
        if [9u16, 7].iter().filter(|port| socket.send_to(&packet, SocketAddr::from((dest, **port))).is_ok()).count() > 0 {
            sent.push(dest);
        }
    }
    if sent.is_empty() {
        bail!("couldn't send the wake packet");
    }
    Ok(sent)
}

/// Where a wake goes: everyone on this computer's networks, then, with [to],
/// its network's broadcast address (a /24, as the app and server take it,
/// for private addresses only: a public address's .255 is someone else's
/// machine) and [to] itself.
pub fn destinations(to: Option<Ipv4Addr>) -> Vec<Ipv4Addr> {
    let mut out = vec![Ipv4Addr::BROADCAST];
    if let Some(to) = to.filter(|t| !t.is_unspecified() && !t.is_broadcast() && !t.is_multicast() && !t.is_loopback()) {
        if to.is_private() {
            let [a, b, c, _] = to.octets();
            let network = Ipv4Addr::new(a, b, c, 255);
            if network != to {
                out.push(network);
            }
        }
        out.push(to);
    }
    out
}

/// Words in a Windows adapter's name or description that mark it as a
/// virtual machine's or container's network (Hyper-V's and WSL's vEthernet,
/// VirtualBox's and VMware's host-only networks): it lives inside the
/// computer, so a wake sent to its MAC address never reaches the computer.
const VIRTUAL_ADAPTERS: [&str; 10] =
    ["hyper-v", "vethernet", "wsl", "virtualbox", "host-only", "vmware", "vmnet", "docker", "wi-fi direct virtual", "virtual ethernet"];

/// The same for VPNs that show themselves as Ethernet adapters.
const VPN_ADAPTERS: [&str; 6] = ["tap-windows", "openvpn", "wireguard", "tailscale", "zerotier", "wintun"];

/// What kind of network a Windows adapter is on, for the machine report:
/// "wifi", "wired", "virtual" (a virtual machine's or WSL's, which a wake
/// can't use) or "vpn". [wifi] and [ethernet] are what its interface type
/// says; [name] is its friendly name ("vEthernet (WSL)") and [description]
/// the driver's ("Hyper-V Virtual Ethernet Adapter").
#[cfg_attr(not(windows), allow(dead_code))]
pub fn windows_adapter_kind(wifi: bool, ethernet: bool, name: &str, description: &str) -> &'static str {
    let text = format!("{name} {description}").to_lowercase();
    if VIRTUAL_ADAPTERS.iter().any(|w| text.contains(w)) {
        "virtual"
    } else if VPN_ADAPTERS.iter().any(|w| text.contains(w)) {
        "vpn"
    } else if wifi {
        "wifi"
    } else if ethernet {
        "wired"
    } else {
        "vpn"
    }
}

/// Where Hyper-V's external switch carries the computer's own network, its
/// vEthernet adapter has the computer's address (and the network card's MAC)
/// and the card itself has none: so when nothing wired or Wi-Fi has an IPv4
/// address, a vEthernet that isn't Hyper-V's own Default Switch or WSL's
/// counts as wired again.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn keep_external_switch(addresses: &mut [serde_json::Value]) {
    let v4 = |a: &serde_json::Value| a["address"].as_str().is_some_and(|s| s.parse::<Ipv4Addr>().is_ok());
    if addresses.iter().any(|a| matches!(a["kind"].as_str(), Some("wired" | "wifi")) && v4(a)) {
        return;
    }
    for a in addresses.iter_mut() {
        let name = a["network"].as_str().unwrap_or("").to_lowercase();
        if a["kind"] == "virtual" && name.starts_with("vethernet (") && !name.contains("default switch") && !name.contains("wsl") {
            a["kind"] = "wired".into();
        }
    }
}

/// What kind of network a Linux interface is on, for the machine report, or
/// None to leave it out: the loopback, and the bridges and taps containers
/// and virtual machines use (Docker, libvirt, VMware, VirtualBox). [wireless]
/// and [ethernet] are what /sys/class/net says of it.
#[cfg_attr(windows, allow(dead_code))]
pub fn linux_interface_kind(name: &str, wireless: bool, ethernet: bool) -> Option<&'static str> {
    if ["lo", "docker", "veth", "br-", "virbr", "vnet", "tap", "vmnet", "vboxnet"].iter().any(|p| name.starts_with(p)) {
        return None;
    }
    Some(if ["wg", "tun", "tailscale", "zt"].iter().any(|p| name.starts_with(p)) {
        "vpn"
    } else if wireless {
        "wifi"
    } else if ethernet {
        "wired"
    } else {
        "vpn"
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_magic_packet_is_ff_then_the_mac_sixteen_times() {
        let p = magic_packet("01:23:45:67:89:ab").unwrap();
        assert_eq!(&p[..6], &[0xff; 6]);
        assert_eq!(&p[6..12], &[0x01, 0x23, 0x45, 0x67, 0x89, 0xab]);
        assert_eq!(&p[96..102], &[0x01, 0x23, 0x45, 0x67, 0x89, 0xab]);
        assert!(magic_packet("nope").is_err());
        // Dashes too.
        assert_eq!(parse_mac("AA-BB-CC-DD-EE-FF").unwrap(), [0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]);
    }

    #[test]
    fn a_wake_goes_to_its_network_and_straight_to_it_when_the_server_says_where() {
        let ip = |s: &str| s.parse::<Ipv4Addr>().unwrap();
        // An older server: the broadcast only, as before.
        assert_eq!(destinations(None), vec![Ipv4Addr::BROADCAST]);
        // The app's three: everyone, its network's .255, and it.
        assert_eq!(destinations(Some(ip("192.168.1.106"))), vec![Ipv4Addr::BROADCAST, ip("192.168.1.255"), ip("192.168.1.106")]);
        // A public address: never its .255, which is someone else's.
        assert_eq!(destinations(Some(ip("203.0.113.7"))), vec![Ipv4Addr::BROADCAST, ip("203.0.113.7")]);
        // Nothing sent twice, and nothing that isn't a computer.
        assert_eq!(destinations(Some(ip("192.168.41.255"))), vec![Ipv4Addr::BROADCAST, ip("192.168.41.255")]);
        assert_eq!(destinations(Some(ip("0.0.0.0"))), vec![Ipv4Addr::BROADCAST]);
        assert_eq!(destinations(Some(ip("127.0.0.1"))), vec![Ipv4Addr::BROADCAST]);
    }

    #[test]
    fn virtual_adapters_are_not_taken_for_the_computers_network() {
        let k = windows_adapter_kind;
        assert_eq!(k(false, true, "Ethernet", "Intel(R) Ethernet Controller I225-V"), "wired");
        assert_eq!(k(true, false, "Wi-Fi", "Intel(R) Wi-Fi 6E AX211 160MHz"), "wifi");
        assert_eq!(k(false, true, "vEthernet (Default Switch)", "Hyper-V Virtual Ethernet Adapter"), "virtual");
        assert_eq!(k(false, true, "vEthernet (WSL (Hyper-V firewall))", "Hyper-V Virtual Ethernet Adapter #2"), "virtual");
        assert_eq!(k(false, true, "Ethernet 3", "VirtualBox Host-Only Ethernet Adapter"), "virtual");
        assert_eq!(k(false, true, "VMware Network Adapter VMnet8", "VMware Virtual Ethernet Adapter for VMnet8"), "virtual");
        assert_eq!(k(true, false, "Local Area Connection* 2", "Microsoft Wi-Fi Direct Virtual Adapter #2"), "virtual");
        assert_eq!(k(false, true, "OpenVPN TAP", "TAP-Windows Adapter V9"), "vpn");
        assert_eq!(k(false, false, "Tailscale", "Tailscale Tunnel"), "vpn");

        let mut external = vec![
            serde_json::json!({ "network": "vEthernet (Default Switch)", "address": "172.20.48.1", "kind": "virtual" }),
            serde_json::json!({ "network": "vEthernet (External)", "address": "192.168.41.60", "kind": "virtual" }),
        ];
        keep_external_switch(&mut external);
        assert_eq!(external[0]["kind"], "virtual");
        assert_eq!(external[1]["kind"], "wired", "an external switch carries the computer's own network");
        let mut usual = vec![
            serde_json::json!({ "network": "Ethernet", "address": "192.168.41.60", "kind": "wired" }),
            serde_json::json!({ "network": "vEthernet (External)", "address": "10.0.9.2", "kind": "virtual" }),
        ];
        keep_external_switch(&mut usual);
        assert_eq!(usual[1]["kind"], "virtual");
    }

    #[test]
    fn linux_vm_and_container_networks_are_left_out() {
        let k = linux_interface_kind;
        assert_eq!(k("enp5s0", false, true), Some("wired"));
        assert_eq!(k("br0", false, true), Some("wired"));
        assert_eq!(k("wlp3s0", true, true), Some("wifi"));
        assert_eq!(k("wg0", false, false), Some("vpn"));
        assert_eq!(k("tailscale0", false, false), Some("vpn"));
        for skipped in ["lo", "docker0", "veth1a2b", "br-0123456789ab", "virbr0", "vnet3", "tap0", "vmnet8", "vboxnet0"] {
            assert_eq!(k(skipped, false, true), None, "{skipped}");
        }
    }
}
