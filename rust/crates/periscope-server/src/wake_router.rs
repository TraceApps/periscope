//! Waking a computer through a router (or any SSH host on its network): the
//! same commands the app runs (lib/features/wake), so the two behave alike.
//!
//! A phone or a server in Docker can't broadcast to a sleeping computer's
//! network, but a router on it can: this lists the router's interfaces, picks
//! the ones on the computer's network and runs whichever wake tool the router
//! has (`ether-wake`, `wakeonlan`, Python) over SSH.

use std::net::Ipv4Addr;
use std::time::Duration;

use russh::ChannelMsg;
use russh::client::Handle;

use crate::gateway::Client;

/// Where routers and servers keep their admin tools, added to the search path:
/// an SSH command often gets a short one without them (Asuswrt keeps
/// `ether-wake` in /usr/sbin).
pub const SBIN_PATH: &str = "/usr/sbin:/sbin:/usr/local/sbin";

/// An IPv4 network, as `192.168.1.0/24`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Net {
    pub address: u32,
    pub prefix: u8,
}

impl Net {
    fn mask(prefix: u8) -> u32 {
        if prefix == 0 { 0 } else { u32::MAX << (32 - u32::from(prefix)) }
    }

    pub fn around(ip: u32, prefix: u8) -> Net {
        Net { address: ip & Self::mask(prefix), prefix }
    }

    pub fn contains(&self, ip: u32) -> bool {
        ip & Self::mask(self.prefix) == self.address
    }

    pub fn broadcast(&self) -> Ipv4Addr {
        Ipv4Addr::from(self.address | !Self::mask(self.prefix))
    }
}

impl std::fmt::Display for Net {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}/{}", Ipv4Addr::from(self.address), self.prefix)
    }
}

impl Net {
    /// `192.168.1.0/24` (or `192.168.1.7/24`, taken as its network), as the app
    /// writes a router's networks; None for anything else.
    pub fn parse(text: &str) -> Option<Net> {
        let (ip, bits) = text.trim().split_once('/')?;
        let ip: Ipv4Addr = ip.parse().ok()?;
        // Digits only: "+24" or " 24" isn't a prefix.
        if bits.is_empty() || bits.len() > 2 || !bits.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        let prefix: u8 = bits.parse().ok()?;
        (prefix <= 32).then(|| Net::around(u32::from(ip), prefix))
    }
}

/// One of a router's network interfaces, and the network it's on.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Interface {
    pub name: String,
    pub ip: u32,
    pub net: Net,
}

impl std::fmt::Display for Interface {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} {} {}", self.name, Ipv4Addr::from(self.ip), self.net)
    }
}

/// A private address, of the kind a home or office network uses (not the
/// internet, loopback, link-local or Tailscale's range).
fn is_lan(ip: u32) -> bool {
    ip >> 24 == 10 || ip >> 20 == (172 << 4 | 1) || ip >> 16 == (192 << 8 | 168)
}

/// Lists a machine's IPv4 interfaces, both ways a router may be able to:
/// iproute2's `ip` (Asuswrt, OpenWrt, most Linux) and `ifconfig` (older
/// firmware, BusyBox builds without `ip`). [parse_interfaces] reads either, or
/// both.
pub fn interfaces_command() -> String {
    format!("PATH=\"$PATH:{SBIN_PATH}\"; export PATH; ip -4 -o addr show 2>/dev/null; echo; ifconfig 2>/dev/null; exit 0")
}

/// A name that is safe to put in a command.
fn safe_name(name: &str) -> bool {
    (1..=32).contains(&name.len()) && name.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
}

fn mask_bits(mask: &str) -> Option<u8> {
    let n = match mask.strip_prefix("0x") {
        Some(hex) => u32::from_str_radix(hex, 16).ok()?,
        None => u32::from(mask.parse::<Ipv4Addr>().ok()?),
    };
    Some(n.leading_ones() as u8)
}

/// What follows `key` in [line], up to a space.
fn after<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let rest = &line[line.find(key)? + key.len()..];
    Some(rest.split_whitespace().next().unwrap_or(""))
}

/// The IPv4 interfaces in the output of [interfaces_command], each once, with
/// names that are safe to pass back to the router.
pub fn parse_interfaces(output: &str) -> Vec<Interface> {
    let mut out: Vec<Interface> = Vec::new();
    let mut add = |name: &str, ip: &str, prefix: Option<u8>| {
        let name = name.split('@').next().unwrap_or("").trim_end_matches(':');
        let (Ok(ip), Some(prefix)) = (ip.parse::<Ipv4Addr>(), prefix) else { return };
        if prefix > 32 || !safe_name(name) {
            return;
        }
        let ip = u32::from(ip);
        let i = Interface { name: name.to_owned(), ip, net: Net::around(ip, prefix) };
        if !out.iter().any(|o| o.name == i.name && o.ip == i.ip) {
            out.push(i);
        }
    };
    let mut current: Option<String> = None;
    for line in output.lines() {
        // `2: eth0    inet 10.0.0.2/24 ...`
        let words: Vec<&str> = line.split_whitespace().collect();
        if words.len() >= 4 && words[0].ends_with(':') && words[0][..words[0].len() - 1].bytes().all(|b| b.is_ascii_digit()) && words[2] == "inet" {
            if let Some((ip, bits)) = words[3].split_once('/') {
                add(words[1], ip, bits.parse().ok());
            }
            current = None;
            continue;
        }
        if line.trim().is_empty() {
            current = None;
            continue;
        }
        // ifconfig: a block per interface, its name first on an unindented line.
        if !line.starts_with(' ') && !line.starts_with('\t') {
            current = words.first().map(|w| (*w).to_owned());
        }
        let Some(name) = current.clone() else { continue };
        // BusyBox: `inet addr:192.168.40.1  Bcast:...  Mask:255.255.255.0`
        if let (Some(ip), Some(mask)) = (after(line, "inet addr:"), after(line, "Mask:")) {
            add(&name, ip, mask_bits(mask));
            continue;
        }
        // net-tools: `inet 172.20.4.10  netmask 255.255.252.0`
        if line.trim_start().starts_with("inet ")
            && let (Some(ip), Some(mask)) = (after(line, "inet "), after(line, "netmask "))
        {
            add(&name, ip, mask_bits(mask));
        }
    }
    out
}

/// Bridges a machine makes for its own containers and virtual machines
/// (Docker, libvirt), which no sleeping computer is on.
fn virtual_bridge(name: &str) -> bool {
    let br_hash = name.strip_prefix("br-").is_some_and(|h| h.len() == 12 && h.bytes().all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase()));
    let docker = name.strip_prefix("docker").is_some_and(|r| r.bytes().next().is_some_and(|b| b.is_ascii_digit()));
    br_hash || docker || ["virbr", "veth", "lxc", "cni", "podman"].iter().any(|p| name.starts_with(p))
}

/// An interface a sleeping machine could be on: a private network, not the
/// internet, loopback, a VPN's single address or a container bridge.
fn wakeable(i: &Interface) -> bool {
    is_lan(i.ip) && i.net.prefix < 31 && !virtual_bridge(&i.name)
}

/// The networks worth waking on, from a router's interfaces: its LAN sides,
/// each once (the app's `lanNetworks`).
pub fn lan_networks(interfaces: &[Interface]) -> Vec<Net> {
    let mut nets: Vec<Net> = Vec::new();
    for i in interfaces.iter().filter(|i| wakeable(i)) {
        if !nets.contains(&i.net) {
            nets.push(i.net);
        }
    }
    nets
}

/// A router machines wake through (Account, Wake Routers; the app's Settings,
/// Wake), as a person's `wake_routers` pref keeps it: a saved SSH host's id,
/// and the networks it serves (none known yet: its own address's /24).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RouterEntry {
    pub id: String,
    pub networks: Vec<Net>,
    /// Set by hand, so reading the router's interfaces doesn't replace them.
    pub manual: bool,
}

impl RouterEntry {
    /// The networks it serves, falling back to [address]'s /24.
    pub fn served(&self, address: &str) -> Vec<Net> {
        if !self.networks.is_empty() {
            return self.networks.clone();
        }
        address.trim().parse::<Ipv4Addr>().map(|ip| vec![Net::around(u32::from(ip), 24)]).unwrap_or_default()
    }
}

/// Tailscale's range (100.64.0.0/10), reached directly rather than woken
/// through a router.
fn is_tailscale(ip: u32) -> bool {
    ip >> 22 == (100 << 2 | 1)
}

/// Which of [present] (routers whose saved host is there, in order, each with
/// its host's address) wakes a machine at [target], as the app's
/// `wakeRelayFor` decides: the one serving the machine's network; none for a
/// known address no router serves, unless a router's networks haven't been
/// read yet, when the first still does; the first for an unknown address; and
/// none for a Tailscale address.
pub fn choose_router(present: &[(RouterEntry, String)], target: Option<Ipv4Addr>) -> Option<usize> {
    let ip = target.map(u32::from);
    if ip.is_some_and(is_tailscale) || present.is_empty() {
        return None;
    }
    if let Some(ip) = ip {
        if let Some(i) = present.iter().position(|(r, address)| r.served(address).iter().any(|n| n.contains(ip))) {
            return Some(i);
        }
        if present.iter().all(|(r, _)| !r.networks.is_empty()) {
            return None;
        }
    }
    Some(0)
}

/// Why [choose_router] chose [chosen] (or none) of [present] for [target],
/// in a few words, for the server's log.
pub fn router_reason(present: &[(RouterEntry, String)], target: Option<Ipv4Addr>, chosen: Option<usize>) -> String {
    let nets = |(r, address): &(RouterEntry, String)| r.served(address).iter().map(Net::to_string).collect::<Vec<_>>().join(", ");
    if present.is_empty() {
        return "none of the Wake Routers is a saved SSH host any more".to_owned();
    }
    let ip = target.map(u32::from);
    match (chosen, ip) {
        (_, Some(ip)) if is_tailscale(ip) => "a Tailscale address is reached directly".to_owned(),
        (Some(i), Some(ip)) => match present[i].0.served(&present[i].1).into_iter().find(|n| n.contains(ip)) {
            Some(n) => format!("matched network {n}"),
            None => "default: the first router, as some routers' networks aren't known yet".to_owned(),
        },
        (Some(_), None) => "default: the first router, as the computer's address isn't known".to_owned(),
        (None, Some(_)) => format!(
            "none serves {}; they serve {}",
            target.map(|t| t.to_string()).unwrap_or_default(),
            present.iter().map(nets).collect::<Vec<_>>().join("; ")
        ),
        (None, None) => "none chosen".to_owned(),
    }
}

/// Where a router should send a machine's magic packet: the interfaces on the
/// machine's network, or, where its address isn't known or none match, every
/// LAN side.
pub fn interfaces_to_wake(interfaces: &[Interface], target: Option<u32>) -> Vec<Interface> {
    let lan: Vec<Interface> = interfaces.iter().filter(|i| wakeable(i)).cloned().collect();
    if let Some(t) = target {
        let matched: Vec<Interface> = lan.iter().filter(|i| i.net.contains(t)).cloned().collect();
        if !matched.is_empty() {
            return matched;
        }
    }
    lan
}

/// A shell command that wakes [mac] from wherever it runs, with whichever tool
/// that machine has: `wakeonlan` or `wol` on most Linux machines, `ether-wake`
/// on routers (ASUS firmware bridges its LAN as `br0`, OpenWrt as `br-lan`), or
/// Python as a last resort.
///
/// With [interfaces] (and their networks' [broadcasts]), it sends there first:
/// every one of them, so a router with a VLAN per network reaches the machine
/// on its own VLAN rather than only the main LAN. Only if that sends nothing
/// does it fall back to the first tool and interface that work.
///
/// Each tool is simply tried rather than looked up first: a router's BusyBox
/// shell may have no `command -v`, and "not found" (exit 127) just moves on.
/// Exits 0 once one works, 1 if a tool ran but none succeeded, and 127 if
/// there was nothing to send with.
///
/// [mac] must be six colon-separated lowercase hex pairs, which is what keeps
/// it safe to put in a command; so are the interface names and addresses.
pub fn wake_command(mac: &str, interfaces: &[String], broadcasts: &[Ipv4Addr]) -> Option<String> {
    let b = mac.as_bytes();
    let mac_ok = b.len() == 17 && b.iter().enumerate().all(|(i, c)| if i % 3 == 2 { *c == b':' } else { matches!(c, b'0'..=b'9' | b'a'..=b'f') });
    if !mac_ok || !interfaces.iter().all(|i| safe_name(i)) {
        return None;
    }
    let hex = mac.replace(':', "");
    let python = |to: &str| {
        format!(
            "python3 -c \"import socket;s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.setsockopt(socket.SOL_SOCKET,socket.SO_BROADCAST,1);s.sendto(b'\\\\xff'*6+bytes.fromhex('{hex}')*16,('{to}',9))\""
        )
    };
    let targeted = if interfaces.is_empty() {
        String::new()
    } else {
        let mut t = String::from("s() { \"$@\" >/dev/null 2>&1; r=$?; [ $r -eq 0 ] && ok=1; [ $r -ne 0 ] && [ $r -ne 127 ] && f=1; }; ");
        t += &format!("for w in ether-wake etherwake; do for i in {}; do s $w -i \"$i\" \"$m\"; done; done; ", interfaces.join(" "));
        t += "[ $ok -eq 1 ] && exit 0; ";
        for b in broadcasts {
            t += &format!("s wakeonlan -i {b} \"$m\"; ");
        }
        t += "[ $ok -eq 1 ] && exit 0; ";
        for b in broadcasts {
            t += &format!("s {}; ", python(&b.to_string()));
        }
        t += "[ $ok -eq 1 ] && exit 0; ";
        t
    };
    Some(format!(
        "PATH=\"$PATH:{SBIN_PATH}\"; export PATH; m={mac}; f=0; ok=0; {targeted}\
         t() {{ \"$@\" >/dev/null 2>&1; r=$?; [ $r -eq 0 ] && exit 0; [ $r -ne 127 ] && f=1; }}; \
         t wakeonlan \"$m\"; t wol \"$m\"; \
         for w in ether-wake etherwake; do for i in br0 br-lan eth0 $(ls /sys/class/net 2>/dev/null); do t $w -i \"$i\" \"$m\"; done; done; \
         t {}; \
         [ $f -eq 1 ] && {{ echo \"a wake tool ran but failed (PATH=$PATH)\" >&2; exit 1; }}; \
         echo \"no wake tool (PATH=$PATH)\" >&2; exit 127",
        python("255.255.255.255")
    ))
}


/// Where a wake through a host went, for saying so.
pub struct Sent {
    /// The interfaces it was sent on (empty: it tried every tool and interface
    /// it could find).
    pub on: Vec<String>,
    /// The interfaces the host has, as it listed them.
    pub seen: Vec<String>,
    /// The same, to keep the networks a router serves from.
    pub listed: Vec<Interface>,
}

/// Why a wake through a host didn't go.
pub enum Failure {
    /// Nothing there to send with (exit 127).
    NoTool,
    /// A tool ran and none worked.
    Failed(String),
    /// The connection or the command itself.
    Broken(String),
}

impl Failure {
    pub fn message(&self, host: &str) -> String {
        match self {
            Failure::NoTool => format!("{host} has no way to send a wake. Install wakeonlan or etherwake there."),
            Failure::Failed(detail) if detail.is_empty() => format!("{host} couldn't send the wake."),
            Failure::Failed(detail) => format!("{host} couldn't send the wake: {detail}"),
            Failure::Broken(why) => format!("{host}: {why}"),
        }
    }
}

impl std::fmt::Display for Failure {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message("the host"))
    }
}

/// Runs [cmd] and reads its output and exit status (None if it gave none), up
/// to [limit].
pub(crate) async fn exec(session: &Handle<Client>, cmd: &str, limit: Duration) -> Result<(Option<u32>, String, String), String> {
    let mut channel = session.channel_open_session().await.map_err(|_| "the connection is gone".to_owned())?;
    channel.exec(true, cmd).await.map_err(|_| "it wouldn't run the command".to_owned())?;
    let (mut out, mut err, mut status) = (String::new(), String::new(), None);
    let read = async {
        loop {
            match channel.wait().await {
                Some(ChannelMsg::Data { data }) => out.push_str(&String::from_utf8_lossy(&data)),
                Some(ChannelMsg::ExtendedData { data, .. }) => err.push_str(&String::from_utf8_lossy(&data)),
                Some(ChannelMsg::ExitStatus { exit_status }) => status = Some(exit_status),
                Some(ChannelMsg::Close) | None => break,
                _ => {}
            }
        }
    };
    tokio::time::timeout(limit, read).await.map_err(|_| "it didn't answer in time".to_owned())?;
    Ok((status, out, err.trim().to_owned()))
}

/// The IPv4 interfaces of the host [session] is signed in to.
pub async fn list_interfaces(session: &Handle<Client>) -> Result<Vec<Interface>, String> {
    let (_, out, _) = exec(session, &interfaces_command(), Duration::from_secs(10)).await?;
    Ok(parse_interfaces(&out))
}

/// [mac] in the one spelling [wake_command] takes (six lowercase pairs with
/// colons), from any of the usual ones; None if it isn't a MAC address.
pub fn normal_mac(mac: &str) -> Option<String> {
    let hex: String = mac.chars().filter(|c| c.is_ascii_hexdigit()).collect::<String>().to_ascii_lowercase();
    let only_separators = mac.chars().all(|c| c.is_ascii_hexdigit() || matches!(c, ':' | '-' | '.' | ' '));
    (hex.len() == 12 && only_separators).then(|| hex.as_bytes().chunks(2).map(|p| std::str::from_utf8(p).unwrap()).collect::<Vec<_>>().join(":"))
}

/// Sends [mac]'s magic packet from the host [session] is signed in to, on the
/// interface(s) on [target]'s network, as the app does; and says each step in
/// [trace]: the interfaces it has, the ones chosen, the command, and how it
/// ended.
pub async fn send(session: &Handle<Client>, mac: &str, target: Option<Ipv4Addr>, trace: &mut crate::server_log::WakeTrace) -> Result<Sent, Failure> {
    let listed = match list_interfaces(session).await {
        Ok(listed) => listed,
        Err(why) => {
            trace.line(format!("interfaces: couldn't list them ({why})"));
            Vec::new()
        }
    };
    let seen: Vec<String> = listed.iter().map(|i| i.to_string()).collect();
    if !seen.is_empty() {
        trace.line(format!("interfaces: {}", seen.join("; ")));
    }
    let on = interfaces_to_wake(&listed, target.map(u32::from));
    let matched = target.is_some_and(|t| on.iter().any(|i| i.net.contains(u32::from(t))));
    trace.line(match (on.is_empty(), matched) {
        (true, _) => "chosen: none, so every tool and interface it has".to_owned(),
        (false, true) => format!("chosen: {} (on the computer's network)", on.iter().map(|i| i.name.as_str()).collect::<Vec<_>>().join(", ")),
        (false, false) => format!("chosen: {} (every LAN side: none is on the computer's network)", on.iter().map(|i| i.name.as_str()).collect::<Vec<_>>().join(", ")),
    });
    let names: Vec<String> = on.iter().map(|i| i.name.clone()).collect();
    let broadcasts: Vec<Ipv4Addr> = on.iter().map(|i| i.net.broadcast()).collect();
    let cmd = wake_command(mac, &names, &broadcasts).ok_or_else(|| Failure::Broken("that MAC address can't be sent to".into()))?;
    trace.line(format!("command: {cmd}"));
    let (status, _, err) = match exec(session, &cmd, Duration::from_secs(20)).await {
        Ok(done) => done,
        Err(why) => {
            trace.line(format!("command didn't finish: {why}"));
            return Err(Failure::Broken(why));
        }
    };
    trace.line(format!(
        "exit {}{}",
        status.map(|s| s.to_string()).unwrap_or_else(|| "status unknown".into()),
        if err.is_empty() { String::new() } else { format!(", stderr: {err}") }
    ));
    match status {
        Some(0) => Ok(Sent { on: names, seen, listed }),
        Some(127) => Err(Failure::NoTool),
        _ => Err(Failure::Failed(err)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ASUS_IP: &str = "\
1: lo    inet 127.0.0.1/8 scope host lo\\       valid_lft forever preferred_lft forever
2: eth0    inet 203.0.113.7/24 brd 203.0.113.255 scope global eth0\\       valid_lft forever preferred_lft forever
5: br0    inet 192.168.50.1/24 brd 192.168.50.255 scope global br0\\       valid_lft forever preferred_lft forever
9: br1    inet 192.168.101.1/24 brd 192.168.101.255 scope global br1\\       valid_lft forever preferred_lft forever
12: tailscale0    inet 100.90.1.2/32 scope global tailscale0\\       valid_lft forever preferred_lft forever
";
    const BUSYBOX: &str = "\
br0       Link encap:Ethernet  HWaddr 00:11:22:33:44:55
          inet addr:192.168.40.1  Bcast:192.168.40.255  Mask:255.255.255.0
          UP BROADCAST RUNNING MULTICAST  MTU:1500  Metric:1

vlan20    Link encap:Ethernet  HWaddr 00:11:22:33:44:56
          inet addr:10.0.20.1  Bcast:10.0.20.255  Mask:255.255.255.0

lo        Link encap:Local Loopback
          inet addr:127.0.0.1  Mask:255.0.0.0
";
    const NET_TOOLS: &str = "\
enp3s0: flags=4163<UP,BROADCAST,RUNNING,MULTICAST>  mtu 1500
        inet 172.20.4.10  netmask 255.255.252.0  broadcast 172.20.7.255
        ether 00:11:22:33:44:57  txqueuelen 1000  (Ethernet)

lo: flags=73<UP,LOOPBACK,RUNNING>  mtu 65536
        inet 127.0.0.1  netmask 255.0.0.0
";

    fn ip(s: &str) -> u32 {
        u32::from(s.parse::<Ipv4Addr>().unwrap())
    }

    fn shown(i: &[Interface]) -> Vec<String> {
        i.iter().map(|x| format!("{} {}", x.name, x.net)).collect()
    }

    fn names(i: &[Interface]) -> Vec<&str> {
        i.iter().map(|x| x.name.as_str()).collect()
    }

    #[test]
    fn networks_match_and_broadcast() {
        let n = Net::around(ip("192.168.20.7"), 24);
        assert_eq!(n.to_string(), "192.168.20.0/24");
        assert!(n.contains(ip("192.168.20.200")));
        assert!(!n.contains(ip("192.168.21.1")));
        assert_eq!(n.broadcast().to_string(), "192.168.20.255");
        assert_eq!(Net::around(ip("172.20.4.10"), 22).broadcast().to_string(), "172.20.7.255");
    }

    #[test]
    fn ip_output_gives_every_interface_and_its_network() {
        let i = parse_interfaces(ASUS_IP);
        assert_eq!(shown(&i), ["lo 127.0.0.0/8", "eth0 203.0.113.0/24", "br0 192.168.50.0/24", "br1 192.168.101.0/24", "tailscale0 100.90.1.2/32"]);
        // Only the LAN sides: not the internet, loopback or Tailscale.
        assert_eq!(names(&interfaces_to_wake(&i, None)), ["br0", "br1"]);
    }

    #[test]
    fn both_kinds_of_ifconfig_output_parse() {
        assert_eq!(shown(&parse_interfaces(BUSYBOX)), ["br0 192.168.40.0/24", "vlan20 10.0.20.0/24", "lo 127.0.0.0/8"]);
        assert_eq!(shown(&parse_interfaces(NET_TOOLS)), ["enp3s0 172.20.4.0/22", "lo 127.0.0.0/8"]);
    }

    #[test]
    fn container_bridges_are_not_networks_to_wake_on() {
        let docker = "\
2: enp37s0    inet 192.168.40.10/24 brd 192.168.40.255 scope global enp37s0
3: virbr0    inet 192.168.122.1/24 brd 192.168.122.255 scope global virbr0
4: docker0    inet 172.17.0.1/16 brd 172.17.255.255 scope global docker0
5: br-5016369055c5    inet 172.20.0.1/16 brd 172.20.255.255 scope global br-5016369055c5
";
        assert_eq!(names(&interfaces_to_wake(&parse_interfaces(docker), None)), ["enp37s0"]);
    }

    #[test]
    fn ip_and_ifconfig_together_list_each_once() {
        assert_eq!(parse_interfaces(&format!("{BUSYBOX}\n{BUSYBOX}")).len(), 3);
    }

    /// A router running Asuswrt whose LAN is 192.168.40.x and which reaches
    /// 192.168.41.x through another router: that network isn't one of its own, so
    /// it isn't offered as one to wake on.
    #[test]
    fn an_asus_router_lists_only_its_own_networks() {
        let out = "\
1: lo    inet 127.0.0.1/8 brd 127.255.255.255 scope host lo
1: lo    inet 127.0.1.1/8 brd 127.255.255.255 scope host secondary lo:0
8: vlan2    inet 192.168.12.103/24 brd 192.168.12.255 scope global vlan2
10: br0    inet 192.168.40.1/24 brd 192.168.40.255 scope global br0

br0       Link encap:Ethernet  HWaddr 00:00:5E:00:53:D8
          inet addr:192.168.40.1  Bcast:192.168.40.255  Mask:255.255.255.0
eth0      Link encap:Ethernet  HWaddr 00:00:5E:00:53:D8
lo        Link encap:Local Loopback
          inet addr:127.0.0.1  Mask:255.0.0.0
lo:0      Link encap:Local Loopback
          inet addr:127.0.1.1  Mask:255.0.0.0
vlan2     Link encap:Ethernet  HWaddr 00:00:5E:00:53:D8
          inet addr:192.168.12.103  Bcast:192.168.12.255  Mask:255.255.255.0
";
        let i = parse_interfaces(out);
        assert_eq!(names(&interfaces_to_wake(&i, Some(ip("192.168.40.10")))), ["br0"]);
        assert!(!i.iter().any(|x| x.net.contains(ip("192.168.41.60"))));
    }

    #[test]
    fn a_name_that_could_run_something_is_dropped() {
        assert!(parse_interfaces("3: br0;reboot    inet 192.168.1.1/24 brd 192.168.1.255 scope global x").is_empty());
    }

    #[test]
    fn a_machine_on_a_vlan_is_woken_on_that_side() {
        let i = parse_interfaces(ASUS_IP);
        assert_eq!(names(&interfaces_to_wake(&i, Some(ip("192.168.101.23")))), ["br1"]);
        assert_eq!(names(&interfaces_to_wake(&i, None)), ["br0", "br1"]);
        assert_eq!(names(&interfaces_to_wake(&i, Some(ip("172.16.1.1")))), ["br0", "br1"]);
    }

    #[test]
    fn networks_parse_as_the_app_writes_them() {
        assert_eq!(Net::parse("192.168.1.0/24").unwrap().to_string(), "192.168.1.0/24");
        assert_eq!(Net::parse("192.168.1.7/24").unwrap().to_string(), "192.168.1.0/24");
        assert_eq!(Net::parse("10.0.0.0/8").unwrap().prefix, 8);
        for bad in ["192.168.1.0", "192.168.1.0/33", "192.168.1/24", "x/24", "192.168.1.0/+4", "192.168.1.0/", "192.168.1.0/24/1"] {
            assert!(Net::parse(bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn a_routers_lan_networks_are_its_lan_sides_once() {
        let mut i = parse_interfaces(ASUS_IP);
        i.extend(parse_interfaces(ASUS_IP));
        let nets: Vec<String> = lan_networks(&i).iter().map(|n| n.to_string()).collect();
        assert_eq!(nets, ["192.168.50.0/24", "192.168.101.0/24"]);
    }

    #[test]
    fn macs_are_spelled_the_one_way() {
        assert_eq!(normal_mac("AA-BB-CC-DD-EE-0F").as_deref(), Some("aa:bb:cc:dd:ee:0f"));
        assert_eq!(normal_mac("aabb.ccdd.ee0f").as_deref(), Some("aa:bb:cc:dd:ee:0f"));
        assert!(normal_mac("aa:bb:cc:dd:ee").is_none());
        assert!(normal_mac("aa:bb:cc:dd:ee:ff;x").is_none());
    }

    fn router(id: &str, nets: &[&str]) -> RouterEntry {
        RouterEntry { id: id.into(), networks: nets.iter().map(|n| Net::parse(n).unwrap()).collect(), manual: false }
    }

    fn at(s: &str) -> Option<Ipv4Addr> {
        Some(s.parse().unwrap())
    }

    /// The same rules as the app's wakeRelayFor (test/wake_relay_test.dart).
    #[test]
    fn the_router_serving_a_machines_network_wakes_it() {
        let home = (router("home", &["192.168.1.0/24", "192.168.20.0/24"]), "192.168.1.1".to_owned());
        let office = (router("office", &["10.0.5.0/24"]), "10.0.5.1".to_owned());
        let both = [home.clone(), office.clone()];
        // Its network's router, VLANs included.
        assert_eq!(choose_router(&both, at("10.0.5.30")), Some(1));
        assert_eq!(choose_router(&both, at("192.168.20.9")), Some(0));
        // A known address on none of them: none (it's on another network).
        assert_eq!(choose_router(&both, at("172.16.0.4")), None);
        // An unknown address: the first.
        assert_eq!(choose_router(&both, None), Some(0));
        // Tailscale is reached directly.
        assert_eq!(choose_router(&both, at("100.101.102.103")), None);
        // No routers, none.
        assert_eq!(choose_router(&[], at("192.168.1.5")), None);
    }

    #[test]
    fn a_router_with_no_networks_read_serves_its_own_24_and_keeps_the_first_as_the_fallback() {
        let unread = (router("r", &[]), "192.168.7.1".to_owned());
        let office = (router("office", &["10.0.5.0/24"]), "10.0.5.1".to_owned());
        let list = [office.clone(), unread.clone()];
        // Its own address's /24.
        assert_eq!(choose_router(&list, at("192.168.7.40")), Some(1));
        // Matching none, while one's networks are unread: the first still does.
        assert_eq!(choose_router(&list, at("172.16.0.4")), Some(0));
        // A router named rather than at an address has no /24 to guess.
        let named = [(router("n", &[]), "router.lan".to_owned())];
        assert_eq!(choose_router(&named, at("192.168.7.40")), Some(0));
    }

    #[test]
    fn the_log_says_why_a_router_was_chosen() {
        let home = (router("home", &["192.168.1.0/24"]), "192.168.1.1".to_owned());
        let unread = (router("r", &[]), "router.lan".to_owned());
        let why = |list: &[(RouterEntry, String)], t: Option<Ipv4Addr>| router_reason(list, t, choose_router(list, t));
        assert_eq!(why(std::slice::from_ref(&home), at("192.168.1.9")), "matched network 192.168.1.0/24");
        assert_eq!(why(std::slice::from_ref(&home), at("192.168.41.60")), "none serves 192.168.41.60; they serve 192.168.1.0/24");
        assert_eq!(why(&[unread.clone(), home.clone()], at("192.168.41.60")), "default: the first router, as some routers' networks aren't known yet");
        assert_eq!(why(std::slice::from_ref(&home), None), "default: the first router, as the computer's address isn't known");
        assert_eq!(why(std::slice::from_ref(&home), at("100.101.102.103")), "a Tailscale address is reached directly");
    }

    #[test]
    fn the_command_only_takes_safe_values() {
        assert!(wake_command("aa:bb:cc:dd:ee:ff", &[], &[]).is_some());
        assert!(wake_command("AA:BB:CC:DD:EE:FF", &[], &[]).is_none());
        assert!(wake_command("aa:bb:cc:dd:ee:ff; reboot", &[], &[]).is_none());
        assert!(wake_command("aa:bb:cc:dd:ee:ff", &["br0;reboot".into()], &[]).is_none());
        let cmd = wake_command("aa:bb:cc:dd:ee:ff", &["br0".into(), "br1".into()], &["192.168.50.255".parse().unwrap()]).unwrap();
        assert!(cmd.contains("for i in br0 br1;"));
        assert!(cmd.contains("wakeonlan -i 192.168.50.255"));
        assert!(cmd.contains("fromhex('aabbccddeeff')"));
        assert!(cmd.ends_with("exit 127"));
    }

    /// The command really runs under a shell, and exits 127 where there is
    /// nothing to send with (no tool, no Python): the same three outcomes the
    /// app reports.
    #[test]
    fn the_command_is_valid_shell() {
        let cmd = wake_command("aa:bb:cc:dd:ee:ff", &["br0".into()], &["192.168.50.255".parse().unwrap()]).unwrap();
        let ok = std::process::Command::new("sh").arg("-n").arg("-c").arg(&cmd).status().unwrap();
        assert!(ok.success());
    }
}
