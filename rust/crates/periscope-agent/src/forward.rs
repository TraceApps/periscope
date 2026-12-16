//! Port Forwarding at the computer (the protocol is periscope_stream's
//! forward.rs): a viewer's port reaches a service here, or near here, as
//! the agent connects to it for them.
//!
//! Who may: the computer's owner or an admin, as the server vouches
//! (joining::rights::FORWARD), never in a help session, never someone come
//! in straight (paired, the password: the server decides). What they may
//! reach: this computer itself (its loopback) while Allow Port Forwarding
//! is on (it is by default), and other computers only once Allow
//! Forwarding to Other Computers is on too (it's off by default). Every
//! target is checked as the addresses its name has here, not the name, and
//! the connection goes to those addresses, never the name looked up again.
//! Never: every address (0.0.0.0, ::), a broadcast or multicast, link-local
//! (169.254.0.0/16, fe80::/10: a cloud's metadata service lives there), or
//! the agent's own port on this computer (its settings page trusts this
//! computer's own connections).

use std::collections::HashMap;
use std::io::{Error, ErrorKind};
use std::net::{IpAddr, SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicU16, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use periscope_stream::forward::{Counters, Pipes, why};
use serde_json::{Value, json};

/// How long connecting to a target may take.
const CONNECT_WITHIN: Duration = Duration::from_secs(8);

/// How often the settings are looked at again while forwards are open.
const CHECK_EVERY: Duration = Duration::from_secs(2);

/// What the person at the computer allows (the settings page).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Policy {
    /// Allow Port Forwarding.
    pub on: bool,
    /// Allow Forwarding to Other Computers.
    pub others: bool,
}

pub fn policy() -> Policy {
    let a = crate::access::Access::load();
    Policy { on: !a.forward_off, others: a.forward_others }
}

/// The agent's own port (its web server: viewers, and its settings page).
static OWN_PORT: AtomicU16 = AtomicU16::new(8740);

pub fn set_own_port(port: u16) {
    OWN_PORT.store(port, Ordering::Relaxed);
}

/// Whether [ip] is one of this computer's own addresses (one a socket can
/// be bound to here).
fn own_address(ip: IpAddr) -> bool {
    ip.is_loopback() || UdpSocket::bind((ip, 0)).is_ok()
}

/// What About says of forwarding to a viewer with [rights]: "local",
/// "lan", or why not.
pub fn verdict(rights: u8, help: bool) -> String {
    if help {
        return why::HELP.into();
    }
    if rights & crate::joining::rights::FORWARD == 0 {
        return why::RIGHTS.into();
    }
    match policy() {
        Policy { on: false, .. } => why::OFF.into(),
        Policy { others: true, .. } => "lan".into(),
        _ => "local".into(),
    }
}

/// The addresses [host]:[port] may be reached at for a viewer, as
/// [resolve] finds them here, or why not ([why]).
pub fn vet(host: &str, port: u16, policy: Policy, own_port: u16, resolve: impl Fn(&str, u16) -> std::io::Result<Vec<SocketAddr>>) -> Result<Vec<SocketAddr>, &'static str> {
    if !policy.on {
        return Err(why::OFF);
    }
    let host = host.trim().trim_start_matches('[').trim_end_matches(']');
    if host.is_empty() || port == 0 || host.len() > 253 {
        return Err(why::BLOCKED);
    }
    let found = resolve(host, port).map_err(|_| why::UNKNOWN)?;
    if found.is_empty() {
        return Err(why::UNKNOWN);
    }
    let mut ok = Vec::new();
    let mut refusal = None;
    for a in found {
        let ip = a.ip().to_canonical();
        match allowed(ip, port, policy, own_port) {
            Ok(()) => ok.push(SocketAddr::new(ip, port)),
            Err(e) => {
                refusal.get_or_insert(e);
            }
        }
    }
    if ok.is_empty() {
        return Err(refusal.unwrap_or(why::BLOCKED));
    }
    Ok(ok)
}

/// Whether one address may be reached.
fn allowed(ip: IpAddr, port: u16, policy: Policy, own_port: u16) -> Result<(), &'static str> {
    let never = match ip {
        IpAddr::V4(v4) => v4.is_unspecified() || v4.is_broadcast() || v4.is_multicast() || v4.is_link_local(),
        IpAddr::V6(v6) => v6.is_unspecified() || v6.is_multicast() || v6.is_unicast_link_local(),
    };
    if never {
        return Err(why::BLOCKED);
    }
    if port == own_port && own_address(ip) {
        return Err(why::BLOCKED);
    }
    if !ip.is_loopback() && !policy.others {
        return Err(why::OTHERS);
    }
    Ok(())
}

fn resolve(host: &str, port: u16) -> std::io::Result<Vec<SocketAddr>> {
    Ok((host, port).to_socket_addrs()?.collect())
}

/// A forward the viewer started: where it goes, as asked and as checked.
struct Target {
    /// "localhost:8080", as asked (for Activity).
    label: String,
    local: u16,
    addrs: Vec<SocketAddr>,
    /// Somewhere other than this computer.
    others: bool,
    counters: Arc<Counters>,
    conns: Vec<u32>,
}

/// A forward started or stopped, for Activity.
#[derive(Debug, Clone, PartialEq)]
pub struct Told {
    pub on: bool,
    pub by: String,
    pub target: String,
    pub local: u16,
}

static FOR_SERVER: Mutex<Vec<Told>> = Mutex::new(Vec::new());

/// What's waiting for the server, taken.
pub fn for_server() -> Vec<Told> {
    std::mem::take(&mut *FOR_SERVER.lock().unwrap())
}

fn tell_server(told: Told) {
    logln!("port forwarding: {} {} {} (port {} on their device)", told.by, if told.on { "forwards to" } else { "stopped forwarding to" }, told.target, told.local);
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 50 {
        q.remove(0);
    }
    q.push(told);
}

/// One viewer's forwards and their connections.
pub struct Forwards {
    pipes: Arc<Pipes>,
    targets: Arc<Mutex<HashMap<u32, Target>>>,
    /// Who, for Activity.
    by: String,
    /// Not for this viewer at all: why.
    refused: Option<&'static str>,
    checked: Instant,
    seen: Policy,
}

impl Forwards {
    pub fn new(by: String, rights: u8, help: bool) -> Self {
        let refused = if help {
            Some(why::HELP)
        } else if rights & crate::joining::rights::FORWARD == 0 {
            Some(why::RIGHTS)
        } else {
            None
        };
        Self {
            pipes: Pipes::new(crate::serve::ring),
            targets: Arc::default(),
            by,
            refused,
            checked: Instant::now(),
            seen: policy(),
        }
    }

    /// The next message for the viewer.
    pub fn next(&self) -> Option<(bool, Vec<u8>)> {
        self.pipes.next_out()
    }

    pub fn binary(&self, data: &[u8]) {
        if self.refused.is_none() {
            self.pipes.data(data);
        }
    }

    pub fn text(&self, text: &str) {
        let Ok(v) = serde_json::from_str::<Value>(text) else { return };
        if self.refused.is_none() && self.pipes.control(&v) {
            return;
        }
        let num = |k: &str| v[k].as_u64().and_then(|n| u32::try_from(n).ok());
        match v["op"].as_str() {
            Some("add") => {
                let Some(f) = num("f") else { return };
                if let Some(why) = self.refused {
                    self.pipes.say(json!({ "f": f, "error": why }));
                    return;
                }
                let host = v["host"].as_str().unwrap_or("").chars().take(253).collect::<String>();
                let port = v["port"].as_u64().and_then(|p| u16::try_from(p).ok()).unwrap_or(0);
                let local = v["local"].as_u64().and_then(|p| u16::try_from(p).ok()).unwrap_or(0);
                let (pipes, targets, by) = (self.pipes.clone(), self.targets.clone(), self.by.clone());
                // A name is looked up, which may take a while: not on the
                // session's loop.
                std::thread::spawn(move || match vet(&host, port, policy(), OWN_PORT.load(Ordering::Relaxed), resolve) {
                    Ok(addrs) => {
                        let label = if host.contains(':') { format!("[{host}]:{port}") } else { format!("{host}:{port}") };
                        let others = addrs.iter().any(|a| !a.ip().is_loopback());
                        let mut t = targets.lock().unwrap();
                        // Told again after a drop: the same one, not noted twice.
                        if !t.contains_key(&f) {
                            tell_server(Told { on: true, by, target: label.clone(), local });
                        }
                        t.insert(f, Target { label, local, addrs, others, counters: Arc::default(), conns: Vec::new() });
                        pipes.say(json!({ "f": f, "ok": true }));
                    }
                    Err(why) => pipes.say(json!({ "f": f, "error": why })),
                });
            }
            Some("remove") => {
                let Some(f) = num("f") else { return };
                if let Some(t) = self.targets.lock().unwrap().remove(&f) {
                    self.stop(t, None);
                }
            }
            Some("open") => {
                let (Some(f), Some(c)) = (num("f"), num("c")) else { return };
                let target = self.targets.lock().unwrap().get(&f).map(|t| (t.addrs.clone(), t.others, t.counters.clone()));
                let Some((addrs, others, counters)) = target else {
                    self.pipes.say(json!({ "c": c, "error": why::ENDED }));
                    return;
                };
                let now = policy();
                if !now.on || (others && !now.others) {
                    self.pipes.say(json!({ "c": c, "error": if now.on { why::OTHERS } else { why::OFF } }));
                    return;
                }
                let (pipes, targets) = (self.pipes.clone(), self.targets.clone());
                std::thread::spawn(move || {
                    let mut last = Error::new(ErrorKind::NotFound, "no address");
                    for a in &addrs {
                        match TcpStream::connect_timeout(a, CONNECT_WITHIN) {
                            Ok(stream) => {
                                // Stopped meanwhile: not carried.
                                let mut t = targets.lock().unwrap();
                                let Some(target) = t.get_mut(&f) else {
                                    pipes.say(json!({ "c": c, "error": why::ENDED }));
                                    return;
                                };
                                target.conns.push(c);
                                drop(t);
                                if pipes.adopt(c, stream, counters) {
                                    pipes.say(json!({ "c": c, "ok": true }));
                                    pipes.read(c);
                                }
                                return;
                            }
                            Err(e) => last = e,
                        }
                    }
                    logln!("port forwarding: couldn't connect to {addrs:?}: {last}");
                    pipes.say(json!({ "c": c, "error": why::REFUSED }));
                });
            }
            _ => {}
        }
    }

    /// Ends [t]'s connections and notes it stopped; the viewer is told
    /// why when it wasn't the one to stop it.
    fn stop(&self, t: Target, why: Option<(u32, &str)>) {
        for c in &t.conns {
            self.pipes.end(*c, true);
        }
        if let Some((f, why)) = why {
            self.pipes.say(json!({ "op": "stopped", "f": f, "error": why }));
        }
        tell_server(Told { on: false, by: self.by.clone(), target: t.label, local: t.local });
    }

    /// Now and then: a setting turned off at the computer meanwhile stops
    /// what it no longer allows.
    pub fn tick(&mut self) {
        if self.checked.elapsed() < CHECK_EVERY || self.targets.lock().unwrap().is_empty() {
            return;
        }
        self.checked = Instant::now();
        let now = policy();
        if now == self.seen {
            return;
        }
        self.seen = now;
        let going: Vec<(u32, Target)> = {
            let mut t = self.targets.lock().unwrap();
            let ids: Vec<u32> = t.iter().filter(|(_, x)| !now.on || (x.others && !now.others)).map(|(id, _)| *id).collect();
            ids.into_iter().filter_map(|id| t.remove(&id).map(|x| (id, x))).collect()
        };
        for (f, t) in going {
            logln!("port forwarding: {} stopped, as it's no longer allowed here", t.label);
            self.stop(t, Some((f, if now.on { why::OTHERS } else { why::OFF })));
        }
    }
}

impl Drop for Forwards {
    /// The viewer's gone: its forwards stop with it.
    fn drop(&mut self) {
        let targets: Vec<Target> = self.targets.lock().unwrap().drain().map(|(_, t)| t).collect();
        for t in targets {
            tell_server(Told { on: false, by: self.by.clone(), target: t.label, local: t.local });
        }
        self.pipes.close();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LOCAL: Policy = Policy { on: true, others: false };
    const LAN: Policy = Policy { on: true, others: true };
    const OFF: Policy = Policy { on: false, others: true };

    /// A resolver that knows a few names, as a DNS server might answer.
    fn names(host: &str, port: u16) -> std::io::Result<Vec<SocketAddr>> {
        let ips: Vec<IpAddr> = match host {
            "localhost" => vec!["::1".parse().unwrap(), "127.0.0.1".parse().unwrap()],
            "nas.example.com" => vec!["192.0.2.20".parse().unwrap()],
            // A name made to point back home, and one pointing at both.
            "sneaky.example.com" => vec!["127.0.0.1".parse().unwrap()],
            "mixed.example.com" => vec!["198.51.100.7".parse().unwrap(), "127.0.0.1".parse().unwrap()],
            "metadata.example.com" => vec!["169.254.169.254".parse().unwrap()],
            h => match h.parse::<IpAddr>() {
                Ok(ip) => vec![ip],
                Err(_) => return Err(Error::new(ErrorKind::NotFound, "no such name")),
            },
        };
        Ok(ips.into_iter().map(|ip| SocketAddr::new(ip, port)).collect())
    }

    fn vet_(host: &str, port: u16, p: Policy) -> Result<Vec<String>, &'static str> {
        vet(host, port, p, 8740, names).map(|v| v.iter().map(ToString::to_string).collect())
    }

    #[test]
    fn this_computer_is_its_loopback_in_every_spelling() {
        assert_eq!(vet_("localhost", 8080, LOCAL), Ok(vec!["[::1]:8080".into(), "127.0.0.1:8080".into()]));
        assert_eq!(vet_("127.0.0.1", 8080, LOCAL), Ok(vec!["127.0.0.1:8080".into()]));
        assert_eq!(vet_("127.0.0.53", 53, LOCAL), Ok(vec!["127.0.0.53:53".into()]));
        assert_eq!(vet_("::1", 8080, LOCAL), Ok(vec!["[::1]:8080".into()]));
        assert_eq!(vet_("[::1]", 8080, LOCAL), Ok(vec!["[::1]:8080".into()]));
        // An IPv4 loopback written as IPv6: the address it is.
        assert_eq!(vet_("::ffff:127.0.0.1", 8080, LOCAL), Ok(vec!["127.0.0.1:8080".into()]));
        assert_eq!(vet_("  localhost ", 22, LOCAL).map(|v| v.len()), Ok(2));
    }

    #[test]
    fn other_computers_only_once_allowed_and_by_the_address_a_name_has() {
        assert_eq!(vet_("192.0.2.20", 80, LOCAL), Err(why::OTHERS));
        assert_eq!(vet_("nas.example.com", 80, LOCAL), Err(why::OTHERS));
        assert_eq!(vet_("::ffff:192.0.2.20", 80, LOCAL), Err(why::OTHERS));
        assert_eq!(vet_("2001:db8::20", 80, LOCAL), Err(why::OTHERS));
        assert_eq!(vet_("192.0.2.20", 80, LAN), Ok(vec!["192.0.2.20:80".into()]));
        assert_eq!(vet_("nas.example.com", 80, LAN), Ok(vec!["192.0.2.20:80".into()]));
        // A name is judged by where it points: one pointing home is home.
        assert_eq!(vet_("sneaky.example.com", 80, LOCAL), Ok(vec!["127.0.0.1:80".into()]));
        // One pointing both ways keeps only what's allowed, and the
        // connection goes there, not to the name looked up again.
        assert_eq!(vet_("mixed.example.com", 80, LOCAL), Ok(vec!["127.0.0.1:80".into()]));
        assert_eq!(vet_("nowhere.example.com", 80, LAN), Err(why::UNKNOWN));
    }

    #[test]
    fn some_addresses_are_never_reached() {
        for p in [LOCAL, LAN] {
            assert_eq!(vet_("0.0.0.0", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("::", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("255.255.255.255", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("224.0.0.1", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("ff02::1", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("169.254.169.254", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("metadata.example.com", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("fe80::1", 80, p), Err(why::BLOCKED));
            // The agent's own port, its settings page among it.
            assert_eq!(vet_("localhost", 8740, p), Err(why::BLOCKED));
            assert_eq!(vet_("127.0.0.1", 8740, p), Err(why::BLOCKED));
            assert_eq!(vet_("::ffff:127.0.0.1", 8740, p), Err(why::BLOCKED));
            assert_eq!(vet_("", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("localhost", 0, p), Err(why::BLOCKED));
        }
        // Another computer's agent is another computer's.
        assert_eq!(vet_("192.0.2.20", 8740, LAN), Ok(vec!["192.0.2.20:8740".into()]));
    }

    #[test]
    fn nothing_at_all_with_forwarding_off() {
        assert_eq!(vet_("localhost", 8080, OFF), Err(why::OFF));
        assert_eq!(vet_("192.0.2.20", 80, OFF), Err(why::OFF));
    }

    #[test]
    fn about_says_who_may_and_why_not() {
        use crate::joining::rights::{ALL, FORWARD, MANAGE};
        assert_eq!(verdict(ALL | MANAGE, false), why::RIGHTS);
        assert_eq!(verdict(ALL | FORWARD, true), why::HELP);
        assert!(["local", "lan", "off"].contains(&verdict(ALL | FORWARD, false).as_str()));
    }

    /// The agent's end, driven as a viewer would: a refused add is
    /// answered with why, and the connection's never made.
    #[test]
    fn one_without_the_right_is_answered_why() {
        let f = Forwards::new("Mia".into(), crate::joining::rights::ALL, false);
        f.text(r#"{"op":"add","f":1,"host":"localhost","port":80,"local":8080}"#);
        let (_, m) = f.next().unwrap();
        assert_eq!(serde_json::from_slice::<Value>(&m).unwrap(), json!({ "f": 1, "error": "rights" }));
        f.text(r#"{"op":"open","f":1,"c":2}"#);
        let (_, m) = f.next().unwrap();
        assert_eq!(serde_json::from_slice::<Value>(&m).unwrap(), json!({ "c": 2, "error": "ended" }));
        let h = Forwards::new("Helper".into(), crate::joining::rights::ALL | crate::joining::rights::FORWARD, true);
        h.text(r#"{"op":"add","f":1,"host":"localhost","port":80,"local":8080}"#);
        let (_, m) = h.next().unwrap();
        assert_eq!(serde_json::from_slice::<Value>(&m).unwrap(), json!({ "f": 1, "error": "help" }));
    }
}
