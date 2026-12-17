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
//! (169.254.0.0/16, fe80::/10: a cloud's metadata service lives there), the
//! other well-known metadata addresses ([METADATA]), the agent's own port on
//! this computer (its settings page trusts this computer's own
//! connections), and the Periscope server this agent is joined to (its
//! address and port, and its relay's: a connection from here would come
//! from a computer the server knows).
//!
//! How much: [MOST_FORWARDS] forwards, [MOST_CONNECTIONS] connections (made
//! or waiting to be) and [MOST_ASKING] adds being worked out at once per
//! viewer, and [MOST_ADDS] forwards started a minute; more is answered
//! "limit". Connections are made by up to [MOST_ASKING] threads, the rest
//! waiting their turn.

use std::collections::{HashMap, HashSet, VecDeque};
use std::io::{Error, ErrorKind};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicU16, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use periscope_stream::forward::{Counters, Pipes, why};
use serde_json::{Value, json};

/// How long connecting to a target may take.
const CONNECT_WITHIN: Duration = Duration::from_secs(8);

/// How often the settings are looked at again while forwards are open.
const CHECK_EVERY: Duration = Duration::from_secs(2);

/// One viewer's forwards at once, at most.
pub const MOST_FORWARDS: usize = 32;
/// One viewer's connections at once (made, and being made), at most.
pub const MOST_CONNECTIONS: usize = 256;
/// One viewer's adds being worked out at once (each a thread: a name
/// looked up), at most; and the threads making its connections (more wait
/// their turn, up to [MOST_CONNECTIONS]).
pub const MOST_ASKING: usize = 32;
/// Forwards one viewer may start in a minute (each one is in Activity).
pub const MOST_ADDS: usize = 60;

/// Cloud metadata services that aren't link-local (those are never
/// reached anyway): AWS's IPv6 one (docs.aws.amazon.com, "Instance
/// metadata service", fd00:ec2::254), Alibaba Cloud's (100.100.100.200),
/// Oracle Cloud's (192.0.0.192) and Azure's host (168.63.129.16, "What is
/// IP address 168.63.129.16").
const METADATA: [IpAddr; 4] = [
    IpAddr::V6(Ipv6Addr::new(0xfd00, 0xec2, 0, 0, 0, 0, 0, 0x254)),
    IpAddr::V4(Ipv4Addr::new(100, 100, 100, 200)),
    IpAddr::V4(Ipv4Addr::new(192, 0, 0, 192)),
    IpAddr::V4(Ipv4Addr::new(168, 63, 129, 16)),
];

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

/// The Periscope server this agent is joined to, as addresses (its
/// address, and its relay's): never forwarded to.
static SERVER: Mutex<Vec<SocketAddr>> = Mutex::new(Vec::new());

/// The server at [url] ("https://host:port/..."), as the addresses its name
/// has here, from now on (called as the connection to it is made).
pub fn set_server(url: &str) {
    let Some((host, port)) = host_port(url) else { return };
    let found: Vec<SocketAddr> = (host.as_str(), port).to_socket_addrs().map(Iterator::collect).unwrap_or_default();
    let mut server = SERVER.lock().unwrap();
    server.clear();
    server.extend(found.into_iter().map(|a| SocketAddr::new(a.ip().to_canonical(), a.port())));
}

/// The server's relay at [addr] as well (said with each viewer's offer).
pub fn add_relay(addr: SocketAddr) {
    let addr = SocketAddr::new(addr.ip().to_canonical(), addr.port());
    let mut server = SERVER.lock().unwrap();
    if !server.contains(&addr) && server.len() < 16 {
        server.push(addr);
    }
}

/// "https://host:port/path" as (host, port), the scheme's port when none.
fn host_port(url: &str) -> Option<(String, u16)> {
    let (scheme, rest) = url.split_once("://")?;
    let authority = rest.split(['/', '?', '#']).next()?.rsplit('@').next()?;
    let default = if scheme.eq_ignore_ascii_case("https") || scheme.eq_ignore_ascii_case("wss") { 443 } else { 80 };
    if let Some(v6) = authority.strip_prefix('[') {
        let (host, after) = v6.split_once(']')?;
        let port = after.strip_prefix(':').map_or(Some(default), |p| p.parse().ok())?;
        return Some((host.to_owned(), port));
    }
    match authority.rsplit_once(':') {
        Some((host, port)) => Some((host.to_owned(), port.parse().ok()?)),
        None => Some((authority.to_owned(), default)),
    }
}

/// What's never reached from this agent: its own port, and its server.
#[derive(Debug, Clone, Default)]
pub struct Own {
    pub port: u16,
    pub server: Vec<SocketAddr>,
}

fn own() -> Own {
    Own { port: OWN_PORT.load(Ordering::Relaxed), server: SERVER.lock().unwrap().clone() }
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
pub fn vet(host: &str, port: u16, policy: Policy, own: &Own, resolve: impl Fn(&str, u16) -> std::io::Result<Vec<SocketAddr>>) -> Result<Vec<SocketAddr>, &'static str> {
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
        match allowed(ip, port, policy, own) {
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
fn allowed(ip: IpAddr, port: u16, policy: Policy, own: &Own) -> Result<(), &'static str> {
    let never = match ip {
        IpAddr::V4(v4) => v4.is_unspecified() || v4.is_broadcast() || v4.is_multicast() || v4.is_link_local(),
        IpAddr::V6(v6) => v6.is_unspecified() || v6.is_multicast() || v6.is_unicast_link_local(),
    };
    if never || METADATA.contains(&ip) {
        return Err(why::BLOCKED);
    }
    // An IPv4 address through NAT64 (64:ff9b::/96) is the address it
    // carries: judged as that too.
    if let IpAddr::V6(v6) = ip
        && v6.segments()[..6] == [0x64, 0xff9b, 0, 0, 0, 0]
    {
        let o = v6.octets();
        let v4 = IpAddr::V4(Ipv4Addr::new(o[12], o[13], o[14], o[15]));
        allowed(v4, port, policy, own)?;
    }
    if port == own.port && own_address(ip) {
        return Err(why::BLOCKED);
    }
    // The server: its own address, or, where it's on this computer, any
    // of this computer's (it may listen on every one).
    if own.server.iter().any(|s| s.port() == port && (s.ip() == ip || (own_address(s.ip()) && own_address(ip)))) {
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
    /// As asked: host, port, and the port on the viewer's device.
    asked: (String, u16, u16),
    /// "localhost:8080", as asked (for Activity).
    label: String,
    local: u16,
    addrs: Vec<SocketAddr>,
    /// Somewhere other than this computer.
    others: bool,
    counters: Arc<Counters>,
    conns: Vec<u32>,
}

/// A connection to make, waiting its turn.
struct Open {
    f: u32,
    c: u32,
    addrs: Vec<SocketAddr>,
    counters: Arc<Counters>,
}

/// A forward started or stopped, for Activity.
#[derive(Debug, Clone, PartialEq)]
pub struct Told {
    pub on: bool,
    pub by: String,
    pub target: String,
    pub local: u16,
    /// Started to a name: the addresses it had here, which were checked
    /// and are the ones connected to ("192.0.2.20:80, [2001:db8::20]:80").
    pub addrs: Option<String>,
}

/// Activity waiting for the server, at most this many (the oldest go).
const FOR_SERVER_MOST: usize = 500;

static FOR_SERVER: Mutex<VecDeque<Told>> = Mutex::new(VecDeque::new());

/// What's waiting for the server, oldest first, each handed to [send] and
/// let go only once it went: one that fails stays, with every one after
/// it, for the next connection.
pub fn send_to_server<E>(mut send: impl FnMut(&Told) -> Result<(), E>) -> Result<(), E> {
    loop {
        let Some(next) = FOR_SERVER.lock().unwrap().front().cloned() else { return Ok(()) };
        send(&next)?;
        let mut q = FOR_SERVER.lock().unwrap();
        if q.front() == Some(&next) {
            q.pop_front();
        }
    }
}

fn tell_server(told: Told) {
    logln!("port forwarding: {} {} {}{} (port {} on their device)", told.by, if told.on { "forwards to" } else { "stopped forwarding to" }, told.target, told.addrs.as_ref().map(|a| format!(" ({a})")).unwrap_or_default(), told.local);
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= FOR_SERVER_MOST {
        q.pop_front();
        if let Some(n) = crate::logs::now_and_then("forward activity", Duration::from_secs(60)) {
            logln!("port forwarding: the server's been away a while; the oldest Activity let go{}", crate::logs::more(n));
        }
    }
    q.push_back(told);
}

/// The addresses a name had, for Activity: None for an address typed as
/// one (the target says it already).
fn reached(host: &str, addrs: &[SocketAddr]) -> Option<String> {
    let host = host.trim().trim_start_matches('[').trim_end_matches(']');
    if host.parse::<IpAddr>().is_ok() {
        return None;
    }
    let mut shown: Vec<String> = addrs.iter().take(4).map(ToString::to_string).collect();
    if addrs.len() > 4 {
        shown.push(format!("{} more", addrs.len() - 4));
    }
    Some(shown.join(", "))
}

/// One viewer's forwards and their connections.
pub struct Forwards {
    pipes: Arc<Pipes>,
    targets: Arc<Mutex<HashMap<u32, Target>>>,
    /// Connections being made or waiting to be (their numbers), and adds
    /// being worked out.
    opening: Arc<Mutex<HashSet<u32>>>,
    adding: Arc<AtomicUsize>,
    /// Connections waiting for a thread to make them, and the threads
    /// making them now (both under the queue's lock).
    queue: Arc<Mutex<(VecDeque<Open>, usize)>>,
    /// When forwards were last started, for [MOST_ADDS].
    added: Mutex<VecDeque<Instant>>,
    /// Who, for Activity.
    by: String,
    /// Not for this viewer at all: why.
    refused: Option<&'static str>,
    checked: Instant,
    /// What the computer allows, as read now (the settings; tests' own).
    policy: fn() -> Policy,
    own: fn() -> Own,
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
            opening: Arc::default(),
            adding: Arc::default(),
            queue: Arc::default(),
            added: Mutex::default(),
            by,
            refused,
            checked: Instant::now(),
            policy,
            own,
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

    /// Requests being worked out now (adds and opens).
    #[cfg(test)]
    fn asking(&self) -> usize {
        self.adding.load(Ordering::SeqCst) + self.opening.lock().unwrap().len()
    }

    /// Threads making connections now.
    #[cfg(test)]
    fn makers(&self) -> usize {
        self.queue.lock().unwrap().1
    }

    pub fn text(&self, text: &str) {
        let Ok(v) = serde_json::from_str::<Value>(text) else { return };
        if self.refused.is_none() && self.pipes.control(&v) {
            return;
        }
        // Asking faster than the answers can go: not even answered (a
        // forward stopped is still stopped: nothing to answer).
        if v["op"] != "remove" && self.pipes.backlog() >= periscope_stream::forward::URGENT_MOST / 2 {
            if let Some(n) = crate::logs::now_and_then("forward flood", Duration::from_secs(10)) {
                logln!("port forwarding: {} asks faster than the answers go; let go{}", self.by, crate::logs::more(n));
            }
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
                let asked = (host.clone(), port, local);
                {
                    let t = self.targets.lock().unwrap();
                    match t.get(&f) {
                        // Told again after a drop: the same one, as it is.
                        Some(x) if x.asked == asked => {
                            self.pipes.say(json!({ "f": f, "ok": true }));
                            return;
                        }
                        // The same number somewhere else: never retargeted.
                        Some(_) => {
                            self.pipes.say(json!({ "f": f, "error": why::BLOCKED }));
                            return;
                        }
                        None if t.len() >= MOST_FORWARDS => {
                            self.pipes.say(json!({ "f": f, "error": why::LIMIT }));
                            return;
                        }
                        None => {}
                    }
                }
                if self.adding.load(Ordering::SeqCst) >= MOST_ASKING || !self.may_add() {
                    self.pipes.say(json!({ "f": f, "error": why::LIMIT }));
                    return;
                }
                let (pipes, targets, by, adding) = (self.pipes.clone(), self.targets.clone(), self.by.clone(), self.adding.clone());
                let (policy, own) = (self.policy, self.own);
                adding.fetch_add(1, Ordering::SeqCst);
                // A name is looked up, which may take a while: not on the
                // session's loop.
                let started = std::thread::Builder::new().name("forward add".into()).spawn(move || {
                    let vetted = vet(&host, port, policy(), &own(), resolve);
                    let answer = match vetted {
                        Ok(addrs) => {
                            let label = if host.contains(':') { format!("[{host}]:{port}") } else { format!("{host}:{port}") };
                            let others = addrs.iter().any(|a| !a.ip().is_loopback());
                            let mut t = targets.lock().unwrap();
                            match t.get(&f) {
                                Some(x) if x.asked == asked => json!({ "f": f, "ok": true }),
                                Some(_) => json!({ "f": f, "error": why::BLOCKED }),
                                None if t.len() >= MOST_FORWARDS => json!({ "f": f, "error": why::LIMIT }),
                                None => {
                                    tell_server(Told { on: true, by, target: label.clone(), local, addrs: reached(&host, &addrs) });
                                    t.insert(f, Target { asked, label, local, addrs, others, counters: Arc::default(), conns: Vec::new() });
                                    json!({ "f": f, "ok": true })
                                }
                            }
                        }
                        Err(why) => json!({ "f": f, "error": why }),
                    };
                    adding.fetch_sub(1, Ordering::SeqCst);
                    pipes.say(answer);
                });
                if started.is_err() {
                    self.adding.fetch_sub(1, Ordering::SeqCst);
                    self.pipes.say(json!({ "f": f, "error": why::LIMIT }));
                }
            }
            Some("remove") => {
                let Some(f) = num("f") else { return };
                let gone = self.targets.lock().unwrap().remove(&f);
                if let Some(t) = gone {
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
                let now = (self.policy)();
                if !now.on || (others && !now.others) {
                    self.pipes.say(json!({ "c": c, "error": if now.on { why::OTHERS } else { why::OFF } }));
                    return;
                }
                {
                    let mut opening = self.opening.lock().unwrap();
                    // A number in use, or being made: never a second one
                    // with it (it would outlive the session).
                    if opening.contains(&c) || self.pipes.has(c) {
                        drop(opening);
                        self.pipes.say(json!({ "c": c, "error": why::BLOCKED }));
                        return;
                    }
                    if opening.len() + self.pipes.len() >= MOST_CONNECTIONS {
                        drop(opening);
                        self.pipes.say(json!({ "c": c, "error": why::LIMIT }));
                        return;
                    }
                    opening.insert(c);
                }
                let mut queue = self.queue.lock().unwrap();
                queue.0.push_back(Open { f, c, addrs, counters });
                if queue.1 < MOST_ASKING {
                    let (pipes, targets, opening, jobs) = (self.pipes.clone(), self.targets.clone(), self.opening.clone(), self.queue.clone());
                    let started = std::thread::Builder::new().name("forward open".into()).spawn(move || {
                        loop {
                            let job = {
                                let mut q = jobs.lock().unwrap();
                                match q.0.pop_front() {
                                    Some(job) => job,
                                    None => {
                                        q.1 -= 1;
                                        return;
                                    }
                                }
                            };
                            let answer = Self::connect(&pipes, &targets, job.f, job.c, &job.addrs, job.counters);
                            opening.lock().unwrap().remove(&job.c);
                            if let Some(answer) = answer {
                                pipes.say(answer);
                            }
                        }
                    });
                    match started {
                        Ok(_) => queue.1 += 1,
                        // None could start: those waiting with no thread
                        // to make them are refused.
                        Err(_) if queue.1 == 0 => {
                            let refused: Vec<u32> = queue.0.drain(..).map(|o| o.c).collect();
                            drop(queue);
                            for c in refused {
                                self.opening.lock().unwrap().remove(&c);
                                self.pipes.say(json!({ "c": c, "error": why::LIMIT }));
                            }
                        }
                        Err(_) => {}
                    }
                }
            }
            _ => {}
        }
    }

    /// Whether another forward may start this minute ([MOST_ADDS]),
    /// counted if so.
    fn may_add(&self) -> bool {
        let mut added = self.added.lock().unwrap();
        while added.front().is_some_and(|t| t.elapsed() >= Duration::from_secs(60)) {
            added.pop_front();
        }
        if added.len() >= MOST_ADDS {
            return false;
        }
        added.push_back(Instant::now());
        true
    }

    /// Connection [c] to forward [f], made at the first of [addrs] that
    /// answers and carried from then on; the answer for the viewer (None
    /// once it's carried and told).
    fn connect(pipes: &Arc<Pipes>, targets: &Mutex<HashMap<u32, Target>>, f: u32, c: u32, addrs: &[SocketAddr], counters: Arc<Counters>) -> Option<Value> {
        // Stopped while it waited its turn (by the viewer, a setting at the
        // computer, the viewer gone): never made.
        if !targets.lock().unwrap().contains_key(&f) {
            return Some(json!({ "c": c, "error": why::ENDED }));
        }
        let mut last = Error::new(ErrorKind::NotFound, "no address");
        for a in addrs {
            match TcpStream::connect_timeout(a, CONNECT_WITHIN) {
                Ok(stream) => {
                    // Stopped meanwhile: not carried.
                    let mut t = targets.lock().unwrap();
                    let Some(target) = t.get_mut(&f) else {
                        return Some(json!({ "c": c, "error": why::ENDED }));
                    };
                    if !pipes.adopt(c, stream, counters) {
                        return Some(json!({ "c": c, "error": why::BLOCKED }));
                    }
                    target.conns.retain(|x| pipes.has(*x));
                    target.conns.push(c);
                    drop(t);
                    pipes.say(json!({ "c": c, "ok": true }));
                    pipes.read(c);
                    return None;
                }
                Err(e) => last = e,
            }
        }
        logln!("port forwarding: couldn't connect to {addrs:?}: {last}");
        Some(json!({ "c": c, "error": why::REFUSED }))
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
        tell_server(Told { on: false, by: self.by.clone(), target: t.label, local: t.local, addrs: None });
    }

    /// Now and then: a setting turned off at the computer meanwhile stops
    /// what it no longer allows.
    pub fn tick(&mut self) {
        if self.checked.elapsed() < CHECK_EVERY {
            return;
        }
        self.checked = Instant::now();
        if self.targets.lock().unwrap().is_empty() {
            return;
        }
        self.tick_with((self.policy)());
    }

    /// Stops every forward [now] doesn't allow. Always looked at, never
    /// only on a change since last time: a setting changed while nothing
    /// was forwarded is still the setting.
    fn tick_with(&self, now: Policy) {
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
            tell_server(Told { on: false, by: self.by.clone(), target: t.label, local: t.local, addrs: None });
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
        vet(host, port, p, &Own { port: 8740, server: Vec::new() }, names).map(|v| v.iter().map(ToString::to_string).collect())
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
            // Clouds' metadata services that aren't link-local.
            assert_eq!(vet_("fd00:ec2::254", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("100.100.100.200", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("192.0.0.192", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("168.63.129.16", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("::ffff:100.100.100.200", 80, p), Err(why::BLOCKED));
            // Through NAT64.
            assert_eq!(vet_("64:ff9b::a9fe:a9fe", 80, p), Err(why::BLOCKED));
            assert_eq!(vet_("64:ff9b::6464:64c8", 80, p), Err(why::BLOCKED));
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

    #[test]
    fn the_server_this_agent_is_joined_to_is_never_reached() {
        let s = |a: &str| a.parse::<SocketAddr>().unwrap();
        // Elsewhere: that address and port only.
        let own = Own { port: 8740, server: vec![s("192.0.2.5:443"), s("192.0.2.5:3478")] };
        let vet2 = |h: &str, port: u16| vet(h, port, LAN, &own, names).map(|v| v.len());
        assert_eq!(vet2("192.0.2.5", 443), Err(why::BLOCKED));
        assert_eq!(vet2("::ffff:192.0.2.5", 443), Err(why::BLOCKED));
        assert_eq!(vet2("192.0.2.5", 3478), Err(why::BLOCKED));
        assert_eq!(vet2("192.0.2.5", 22), Ok(1));
        assert_eq!(vet2("192.0.2.6", 443), Ok(1));
        // On this computer: every address of it, at that port.
        let own = Own { port: 8740, server: vec![s("127.0.0.1:8080")] };
        for p in [LOCAL, LAN] {
            assert_eq!(vet("localhost", 8080, p, &own, names), Err(why::BLOCKED));
            assert_eq!(vet("::1", 8080, p, &own, names), Err(why::BLOCKED));
            assert_eq!(vet("127.0.0.2", 8080, p, &own, names), Err(why::BLOCKED));
            assert_eq!(vet("localhost", 8081, p, &own, names).map(|v| v.len()), Ok(2));
        }
    }

    #[test]
    fn the_servers_address_is_read_from_its_url() {
        assert_eq!(host_port("https://periscope.example.com"), Some(("periscope.example.com".into(), 443)));
        assert_eq!(host_port("http://192.0.2.5:8080/"), Some(("192.0.2.5".into(), 8080)));
        assert_eq!(host_port("https://[2001:db8::5]:8443/path?x"), Some(("2001:db8::5".into(), 8443)));
        assert_eq!(host_port("http://[2001:db8::5]"), Some(("2001:db8::5".into(), 80)));
        assert_eq!(host_port("periscope.example.com"), None);
    }

    #[test]
    fn activity_says_the_addresses_a_name_had() {
        let a = |v: &[&str]| v.iter().map(|x| x.parse::<SocketAddr>().unwrap()).collect::<Vec<_>>();
        assert_eq!(reached("localhost", &a(&["[::1]:8080", "127.0.0.1:8080"])).as_deref(), Some("[::1]:8080, 127.0.0.1:8080"));
        assert_eq!(reached("nas.example.com", &a(&["192.0.2.20:80"])).as_deref(), Some("192.0.2.20:80"));
        assert_eq!(reached("192.0.2.20", &a(&["192.0.2.20:80"])), None);
        assert_eq!(reached("[::1]", &a(&["[::1]:80"])), None);
        let many = a(&["192.0.2.1:80", "192.0.2.2:80", "192.0.2.3:80", "192.0.2.4:80", "192.0.2.5:80", "192.0.2.6:80"]);
        assert_eq!(reached("many.example.com", &many).as_deref(), Some("192.0.2.1:80, 192.0.2.2:80, 192.0.2.3:80, 192.0.2.4:80, 2 more"));
    }

    /// A viewer's forwards with the computer allowing what [policy] says.
    fn forwards(policy: fn() -> Policy) -> Forwards {
        let mut f = Forwards::new("Mia".into(), crate::joining::rights::ALL | crate::joining::rights::FORWARD, false);
        f.policy = policy;
        f.own = || Own { port: 8740, server: Vec::new() };
        f
    }

    /// The next [n] answers (text) for the viewer, within a few seconds.
    fn answers(f: &Forwards, n: usize) -> Vec<Value> {
        let by = Instant::now() + Duration::from_secs(20);
        let mut got = Vec::new();
        while got.len() < n && Instant::now() < by {
            match f.next() {
                Some((false, m)) => got.push(serde_json::from_slice::<Value>(&m).unwrap()),
                Some(_) => {}
                None => std::thread::sleep(Duration::from_millis(2)),
            }
        }
        got
    }

    fn add(f: &Forwards, id: u32, host: &str, port: u16) -> Value {
        f.text(&json!({ "op": "add", "f": id, "host": host, "port": port, "local": 9000 + id }).to_string());
        answers(f, 1).pop().unwrap()
    }

    #[test]
    fn a_setting_turned_off_while_nothing_was_forwarded_still_stops_what_comes_after() {
        let f = forwards(|| LAN);
        // Looked at with nothing forwarded: Allow Forwarding to Other
        // Computers off then (once, it was the setting seen and kept).
        f.tick_with(LOCAL);
        f.tick_with(LAN);
        assert_eq!(add(&f, 1, "192.0.2.20", 80), json!({ "f": 1, "ok": true }));
        assert_eq!(add(&f, 2, "127.0.0.1", 22), json!({ "f": 2, "ok": true }));
        // The same setting as before: still stops the one going elsewhere.
        f.tick_with(LOCAL);
        assert_eq!(answers(&f, 1), [json!({ "op": "stopped", "f": 1, "error": "others" })]);
        assert_eq!(f.targets.lock().unwrap().keys().copied().collect::<Vec<_>>(), [2]);
        f.tick_with(OFF);
        assert_eq!(answers(&f, 1), [json!({ "op": "stopped", "f": 2, "error": "off" })]);
    }

    #[test]
    fn a_forward_told_again_is_the_same_one_and_never_retargeted() {
        let f = forwards(|| LAN);
        assert_eq!(add(&f, 1, "127.0.0.1", 8080), json!({ "f": 1, "ok": true }));
        f.targets.lock().unwrap().get_mut(&1).unwrap().conns.push(77);
        // The same again (after a drop): fine, its connections kept.
        assert_eq!(add(&f, 1, "127.0.0.1", 8080), json!({ "f": 1, "ok": true }));
        assert_eq!(f.targets.lock().unwrap()[&1].conns, [77]);
        // The same number somewhere else: refused, the first as it was.
        assert_eq!(add(&f, 1, "192.0.2.20", 80), json!({ "f": 1, "error": "blocked" }));
        let t = &f.targets.lock().unwrap()[&1];
        assert_eq!((t.label.as_str(), t.addrs.len(), t.conns.len()), ("127.0.0.1:8080", 1, 1));
    }

    /// A service here that takes every connection and holds it.
    fn service() -> (u16, Arc<Mutex<Vec<TcpStream>>>) {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        let held: Arc<Mutex<Vec<TcpStream>>> = Arc::default();
        let h = held.clone();
        std::thread::spawn(move || {
            for s in l.incoming().flatten() {
                h.lock().unwrap().push(s);
            }
        });
        (port, held)
    }

    #[test]
    fn a_connection_number_in_use_is_refused_and_the_first_kept() {
        let f = forwards(|| LOCAL);
        let (port, held) = service();
        assert_eq!(add(&f, 1, "127.0.0.1", port), json!({ "f": 1, "ok": true }));
        f.text(r#"{"op":"open","f":1,"c":5}"#);
        assert_eq!(answers(&f, 1), [json!({ "c": 5, "ok": true })]);
        f.text(r#"{"op":"open","f":1,"c":5}"#);
        assert_eq!(answers(&f, 1), [json!({ "c": 5, "error": "blocked" })]);
        assert_eq!(f.pipes.len(), 1);
        std::thread::sleep(Duration::from_millis(100));
        assert_eq!(held.lock().unwrap().len(), 1, "no second connection made");
        // Its forward stopped: the one connection ends with it.
        f.text(r#"{"op":"remove","f":1}"#);
        assert!(f.pipes.is_empty());
    }

    #[test]
    fn a_connection_waiting_its_turn_for_a_forward_since_stopped_is_never_made() {
        let (port, held) = service();
        let pipes = Pipes::new(|| {});
        let targets: Mutex<HashMap<u32, Target>> = Mutex::default();
        let addrs = [SocketAddr::from(([127, 0, 0, 1], port))];
        assert_eq!(Forwards::connect(&pipes, &targets, 1, 7, &addrs, Arc::default()), Some(json!({ "c": 7, "error": "ended" })));
        std::thread::sleep(Duration::from_millis(100));
        assert!(held.lock().unwrap().is_empty() && pipes.is_empty());
    }

    #[test]
    fn forwards_are_limited_per_viewer() {
        let f = forwards(|| LAN);
        for id in 1..=MOST_FORWARDS as u32 {
            assert_eq!(add(&f, id, "127.0.0.1", 1000 + id as u16), json!({ "f": id, "ok": true }));
        }
        assert_eq!(add(&f, 99, "127.0.0.1", 80), json!({ "f": 99, "error": "limit" }));
        // One stopped: room for one more.
        f.text(r#"{"op":"remove","f":1}"#);
        assert_eq!(add(&f, 100, "127.0.0.1", 80), json!({ "f": 100, "ok": true }));
        // Started and stopped over and over: so many a minute, then no more.
        let g = forwards(|| LAN);
        let mut said = Vec::new();
        for id in 1..=(MOST_ADDS as u32 + 5) {
            said.push(add(&g, id, "127.0.0.1", 80)["error"].as_str().map(str::to_owned));
            g.text(&json!({ "op": "remove", "f": id }).to_string());
        }
        assert!(said[..MOST_ADDS].iter().all(Option::is_none), "{said:?}");
        assert!(said[MOST_ADDS..].iter().all(|e| e.as_deref() == Some("limit")), "{said:?}");
    }

    #[test]
    fn a_flood_of_connections_is_held_to_the_limits() {
        let f = forwards(|| LOCAL);
        let (port, held) = service();
        assert_eq!(add(&f, 1, "127.0.0.1", port), json!({ "f": 1, "ok": true }));
        let n = 1000u32;
        for c in 0..n {
            f.text(&json!({ "op": "open", "f": 1, "c": 100 + c }).to_string());
        }
        // Answered first, the rest as they connect: every one answered.
        let (mut ok, mut limit) = (0usize, 0usize);
        let mut seen = 0;
        while seen < n {
            assert!(f.makers() <= MOST_ASKING, "{} making connections", f.makers());
            let got = answers(&f, 1);
            assert_eq!(got.len(), 1, "answered {seen} of {n}");
            seen += 1;
            if got[0]["ok"] == true {
                ok += 1;
            } else {
                assert_eq!(got[0]["error"], "limit", "{got:?}");
                limit += 1;
            }
        }
        // As many as allowed made (the rest of a burst waits its turn for
        // a thread, never refused for that), the others refused.
        assert_eq!((ok, limit), (MOST_CONNECTIONS, n as usize - MOST_CONNECTIONS));
        assert_eq!(f.pipes.len(), MOST_CONNECTIONS);
        std::thread::sleep(Duration::from_millis(100));
        assert_eq!(held.lock().unwrap().len(), MOST_CONNECTIONS);
        // Never more threads making them than allowed, and none left.
        assert_eq!((f.asking(), f.makers()), (0, 0));
        // Carried to the most: another is refused at once.
        f.text(r#"{"op":"open","f":1,"c":9999}"#);
        assert_eq!(answers(&f, 1), [json!({ "c": 9999, "error": "limit" })]);
    }

    #[test]
    fn activity_waits_for_the_server_and_none_is_lost_to_a_failed_send() {
        let told = |n: u16| Told { on: true, by: "F5 test".into(), target: format!("localhost:{n}"), local: n, addrs: None };
        for n in 1..=3 {
            tell_server(told(n));
        }
        // The connection fails at the second.
        let mut sent = Vec::new();
        let r = send_to_server(|t| {
            if t.by != "F5 test" {
                return Ok(());
            }
            if t.local == 2 {
                return Err("gone");
            }
            sent.push(t.local);
            Ok(())
        });
        assert_eq!((r, sent.clone()), (Err("gone"), vec![1]));
        // The next connection sends the rest, in order.
        sent.clear();
        send_to_server(|t| {
            if t.by == "F5 test" {
                sent.push(t.local);
            }
            Ok::<(), ()>(())
        })
        .unwrap();
        assert_eq!(sent, [2, 3]);
    }
}
