//! Asking a public address service (STUN, RFC 8489) what a socket looks
//! like from the internet: for connecting two ends that are each behind a
//! router, straight to each other, without a relay. Each end tells the
//! other the address it learns here, and both send to it; a router that
//! keeps one public port per socket, whoever it talks to (most home
//! routers, and many carriers' shared ones), lets the packets through.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, ToSocketAddrs, UdpSocket};
use std::time::{Duration, Instant};

/// Asked when nothing else is said: Cloudflare's and Google's, free and
/// answering from near everywhere.
pub const DEFAULT_SERVERS: &[&str] = &["stun.cloudflare.com:3478", "stun.l.google.com:19302"];

/// The services a viewer asks when its Periscope Server names none (one
/// from before servers told the app their list): [DEFAULT_SERVERS], or none
/// when PERISCOPE_STUN=off in this device's own environment (the server's
/// own switch, for a test rig that must not reach the internet). A server
/// that names its list is followed instead: see [viewer_servers].
pub fn default_servers() -> Vec<String> {
    viewer_servers_with(None, off_here())
}

/// The services a viewer asks in a session through a Periscope Server:
/// exactly the server's own list ([named]: its PERISCOPE_STUN, empty when
/// that's off or every connection is relayed), as the agent and the browser
/// viewer follow it; [default_servers] when the server named none (None: a
/// server from before it did). None at all with PERISCOPE_STUN=off in this
/// device's own environment, whatever the server names.
pub fn viewer_servers(named: Option<&[String]>) -> Vec<String> {
    viewer_servers_with(named, off_here())
}

/// PERISCOPE_STUN=off in this device's own environment.
fn off_here() -> bool {
    std::env::var("PERISCOPE_STUN").is_ok_and(|v| v.eq_ignore_ascii_case("off"))
}

/// [viewer_servers], with this device's own switch ([off]) given.
fn viewer_servers_with(named: Option<&[String]>, off: bool) -> Vec<String> {
    match named {
        _ if off => Vec::new(),
        Some(named) => named.to_vec(),
        None => DEFAULT_SERVERS.iter().map(|s| (*s).to_owned()).collect(),
    }
}

const COOKIE: u32 = 0x2112_a442;

/// How long to wait for an answer: a connection that can't learn its
/// address goes on without it (on the same network, or through a relay).
const WAIT: Duration = Duration::from_millis(800);

/// How long finding where the services are may take. A name server that's
/// slow or gone holds a lookup 10 s or more (5 s a try, twice, for each
/// name server listed), and a connection being made waited for each name in
/// turn: over the 20 s the server gives an agent to answer. A name not found
/// in time is left out of this connection, still looked up meanwhile, for
/// the next.
const FIND_WITHIN: Duration = Duration::from_secs(1);

/// How long what a lookup found is kept: names looked up again every few
/// minutes, not for each connection; a lookup that found nothing, again
/// soon.
const KEEP_FOUND: Duration = Duration::from_secs(300);
const KEEP_NOT_FOUND: Duration = Duration::from_secs(30);

/// Each name as last looked up: its addresses (kept from an earlier lookup
/// when the last found none: a name server gone doesn't move the services),
/// when, whether that lookup found any, and whether another is under way.
#[derive(Default)]
struct Name {
    addrs: Vec<SocketAddr>,
    at: Option<Instant>,
    found: bool,
    looking: bool,
}

impl Name {
    /// Looked up lately enough not to look again.
    fn fresh(&self) -> bool {
        self.at.is_some_and(|at| at.elapsed() < if self.found { KEEP_FOUND } else { KEEP_NOT_FOUND })
    }
}

type Found = std::collections::HashMap<String, Name>;
static FOUND: std::sync::Mutex<Option<Found>> = std::sync::Mutex::new(None);
static FOUND_NOW: std::sync::Condvar = std::sync::Condvar::new();

/// Where [servers] ("host:port") are, in [local]'s address family, as far
/// as found within [FIND_WITHIN].
pub fn targets(servers: &[String], local: SocketAddr) -> Vec<SocketAddr> {
    find(servers, FIND_WITHIN, |s| s.to_socket_addrs().map(Iterator::collect).unwrap_or_default())
        .into_iter()
        .filter_map(|addrs| addrs.into_iter().find(|a| a.is_ipv4() == local.is_ipv4()))
        .collect()
}

/// Each of [servers]' addresses: an address as it is, a name as [lookup]
/// (on a thread of its own) finds it, or as an earlier lookup found it when
/// this one doesn't finish within [within] (see [FIND_WITHIN]); nothing for
/// a name never found.
fn find(servers: &[String], within: Duration, lookup: fn(&str) -> Vec<SocketAddr>) -> Vec<Vec<SocketAddr>> {
    let until = Instant::now() + within;
    let names: Vec<&String> = servers.iter().filter(|s| s.parse::<SocketAddr>().is_err()).collect();
    let mut found = FOUND.lock().unwrap();
    let f = found.get_or_insert_with(Found::new);
    for name in &names {
        let n = f.entry(name.to_string()).or_default();
        // Being looked up already (by another connection): waited for too.
        if n.fresh() || n.looking {
            continue;
        }
        let name = name.to_string();
        n.looking = std::thread::Builder::new()
            .name("stun lookup".into())
            .spawn(move || {
                /// What the lookup found, said however it ends: a lookup
                /// that panics is one that found nothing, never one still
                /// under way that every later connection waits out.
                struct Looked {
                    name: String,
                    addrs: Vec<SocketAddr>,
                }
                impl Drop for Looked {
                    fn drop(&mut self) {
                        let mut found = FOUND.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
                        let n = found.get_or_insert_with(Found::new).entry(std::mem::take(&mut self.name)).or_default();
                        n.found = !self.addrs.is_empty();
                        if n.found {
                            n.addrs = std::mem::take(&mut self.addrs);
                        }
                        n.at = Some(Instant::now());
                        n.looking = false;
                        FOUND_NOW.notify_all();
                    }
                }
                let mut looked = Looked { name, addrs: Vec::new() };
                looked.addrs = lookup(&looked.name);
            })
            .is_ok();
    }
    loop {
        let f = found.get_or_insert_with(Found::new);
        if names.iter().all(|n| f.get(n.as_str()).is_none_or(|n| !n.looking)) {
            break;
        }
        let Some(left) = until.checked_duration_since(Instant::now()) else { break };
        found = FOUND_NOW.wait_timeout(found, left).unwrap().0;
    }
    let f = found.get_or_insert_with(Found::new);
    servers
        .iter()
        .map(|s| match s.parse::<SocketAddr>() {
            Ok(addr) => vec![addr],
            Err(_) => f.get(s).map(|n| n.addrs.clone()).unwrap_or_default(),
        })
        .collect()
}

/// [socket]'s address as the internet sees it, asked of the services at
/// [targets]; None when none answers in time.
pub fn ask(socket: &UdpSocket, targets: &[SocketAddr]) -> Option<SocketAddr> {
    if targets.is_empty() {
        return None;
    }
    let mut id = [0u8; 12];
    getrandom::getrandom(&mut id).ok()?;
    let request = binding_request(&id);
    let before = socket.read_timeout().ok().flatten();
    let _ = socket.set_read_timeout(Some(Duration::from_millis(100)));
    let started = Instant::now();
    let mut sent: Option<Instant> = None;
    let mut buf = [0u8; 576];
    let found = loop {
        // Again every 250 ms, in case one was lost.
        if sent.is_none_or(|t| t.elapsed() > Duration::from_millis(250)) {
            for t in targets {
                let _ = socket.send_to(&request, t);
            }
            sent = Some(Instant::now());
        }
        if started.elapsed() > WAIT {
            break None;
        }
        if let Ok((n, _)) = socket.recv_from(&mut buf)
            && let Some(addr) = parse_response(&buf[..n], &id)
        {
            break Some(addr);
        }
    };
    let _ = socket.set_read_timeout(before);
    found
}

fn binding_request(id: &[u8; 12]) -> Vec<u8> {
    let mut p = Vec::with_capacity(20);
    p.extend_from_slice(&0x0001u16.to_be_bytes());
    p.extend_from_slice(&0u16.to_be_bytes());
    p.extend_from_slice(&COOKIE.to_be_bytes());
    p.extend_from_slice(id);
    p
}

/// The mapped address in a Binding success response to request [id].
fn parse_response(p: &[u8], id: &[u8; 12]) -> Option<SocketAddr> {
    if p.len() < 20 || p[0..2] != [0x01, 0x01] || p[4..8] != COOKIE.to_be_bytes() || &p[8..20] != id {
        return None;
    }
    let end = (20 + u16::from_be_bytes([p[2], p[3]]) as usize).min(p.len());
    let mut i = 20;
    let mut plain = None;
    while i + 4 <= end {
        let kind = u16::from_be_bytes([p[i], p[i + 1]]);
        let len = u16::from_be_bytes([p[i + 2], p[i + 3]]) as usize;
        let value = p.get(i + 4..i + 4 + len)?;
        match kind {
            // XOR-MAPPED-ADDRESS, as every current server sends.
            0x0020 => return address(value, true, id),
            // MAPPED-ADDRESS, from old ones.
            0x0001 => plain = address(value, false, id),
            _ => {}
        }
        i += 4 + len.div_ceil(4) * 4;
    }
    plain
}

fn address(v: &[u8], xored: bool, id: &[u8; 12]) -> Option<SocketAddr> {
    let family = *v.get(1)?;
    let mut port = u16::from_be_bytes([*v.get(2)?, *v.get(3)?]);
    let cookie = COOKIE.to_be_bytes();
    if xored {
        port ^= (COOKIE >> 16) as u16;
    }
    let ip = match family {
        0x01 => {
            let mut b: [u8; 4] = v.get(4..8)?.try_into().ok()?;
            if xored {
                for (x, c) in b.iter_mut().zip(cookie) {
                    *x ^= c;
                }
            }
            IpAddr::V4(Ipv4Addr::from(b))
        }
        0x02 => {
            let mut b: [u8; 16] = v.get(4..20)?.try_into().ok()?;
            if xored {
                for (x, c) in b.iter_mut().zip(cookie.iter().chain(id)) {
                    *x ^= c;
                }
            }
            IpAddr::V6(Ipv6Addr::from(b))
        }
        _ => return None,
    };
    Some(SocketAddr::new(ip, port))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn slow(name: &str) -> Vec<SocketAddr> {
        // A name server that's gone: the lookup waits out its tries.
        std::thread::sleep(Duration::from_secs(if name.starts_with("slow") { 3 } else { 0 }));
        vec!["198.51.100.7:3478".parse().unwrap()]
    }

    #[test]
    fn a_slow_name_server_holds_a_connection_up_only_so_long() {
        let servers = vec!["slow-a.example:3478".to_owned(), "203.0.113.9:3478".to_owned(), "quick-a.example:3478".to_owned()];
        let began = Instant::now();
        let found = find(&servers, Duration::from_millis(300), slow);
        let took = began.elapsed();
        assert!(took >= Duration::from_millis(250) && took < Duration::from_millis(1500), "took {took:?}");
        // The slow name left out; an address as it is, and the quick name.
        assert_eq!(found, vec![vec![], vec!["203.0.113.9:3478".parse().unwrap()], vec!["198.51.100.7:3478".parse().unwrap()]]);
        // The lookup went on meanwhile: the next connection has it at once.
        std::thread::sleep(Duration::from_millis(3200));
        let began = Instant::now();
        assert_eq!(find(&servers[..1], Duration::from_secs(5), slow), vec![vec!["198.51.100.7:3478".parse::<SocketAddr>().unwrap()]]);
        assert!(began.elapsed() < Duration::from_millis(100), "took {:?}", began.elapsed());
    }

    #[test]
    fn a_name_found_before_is_used_while_it_cant_be_found_again() {
        let name = "kept-d.example:3478".to_owned();
        FOUND.lock().unwrap().get_or_insert_with(Found::new).insert(
            name.clone(),
            Name { addrs: vec!["198.51.100.8:3478".parse().unwrap()], at: Some(Instant::now() - KEEP_FOUND), found: true, looking: false },
        );
        // Its name server has gone: looked up again, finding nothing.
        fn gone(_: &str) -> Vec<SocketAddr> {
            std::thread::sleep(Duration::from_millis(400));
            Vec::new()
        }
        let began = Instant::now();
        let kept = vec![vec!["198.51.100.8:3478".parse::<SocketAddr>().unwrap()]];
        assert_eq!(find(std::slice::from_ref(&name), Duration::from_millis(100), gone), kept);
        assert!(began.elapsed() < Duration::from_millis(350), "took {:?}", began.elapsed());
        std::thread::sleep(Duration::from_millis(500));
        assert_eq!(find(std::slice::from_ref(&name), Duration::from_millis(100), gone), kept);
    }

    #[test]
    fn a_lookup_that_panics_is_one_that_found_nothing() {
        fn broken(_: &str) -> Vec<SocketAddr> {
            std::thread::sleep(Duration::from_millis(50));
            panic!("a lookup that fails badly");
        }
        let name = "broken-e.example:3478".to_owned();
        let began = Instant::now();
        // Waited for only as long as it took, not the whole while.
        assert_eq!(find(std::slice::from_ref(&name), Duration::from_secs(5), broken), vec![Vec::<SocketAddr>::new()]);
        assert!(began.elapsed() < Duration::from_secs(2), "took {:?}", began.elapsed());
        let found = FOUND.lock().unwrap();
        let n = &found.as_ref().unwrap()[&name];
        assert!(!n.looking && !n.found && n.at.is_some());
    }

    #[test]
    fn names_found_in_time_wait_for_nothing_more() {
        let servers = vec!["quick-b.example:3478".to_owned(), "quick-c.example:3478".to_owned()];
        let began = Instant::now();
        let found = find(&servers, Duration::from_secs(5), slow);
        assert!(began.elapsed() < Duration::from_millis(500), "took {:?}", began.elapsed());
        assert_eq!(found.iter().map(Vec::len).collect::<Vec<_>>(), [1, 1]);
    }

    #[test]
    fn a_viewer_asks_the_servers_list_and_the_defaults_only_when_it_names_none() {
        let own = vec!["192.0.2.53:3478".to_owned()];
        // The server's list, and nothing beside it.
        assert_eq!(viewer_servers_with(Some(&own), false), own);
        // Off on the server, or every connection relayed: nobody is asked.
        assert_eq!(viewer_servers_with(Some(&[]), false), Vec::<String>::new());
        // A server from before it named its list: the defaults, as before.
        assert_eq!(viewer_servers_with(None, false), DEFAULT_SERVERS);
        // Off in this device's own environment: none, whatever the server names.
        assert_eq!(viewer_servers_with(Some(&own), true), Vec::<String>::new());
        assert_eq!(viewer_servers_with(None, true), Vec::<String>::new());
    }

    #[test]
    fn targets_are_in_the_sockets_family() {
        let servers = vec!["203.0.113.9:3478".to_owned(), "[2001:db8::9]:3478".to_owned()];
        assert_eq!(targets(&servers, "192.0.2.10:5000".parse().unwrap()), vec!["203.0.113.9:3478".parse::<SocketAddr>().unwrap()]);
        assert_eq!(targets(&servers, "[2001:db8::10]:5000".parse().unwrap()), vec!["[2001:db8::9]:3478".parse::<SocketAddr>().unwrap()]);
    }

    #[test]
    fn a_response_gives_the_mapped_address() {
        let id = [9u8; 12];
        // 203.0.113.7:40000, XORed as a server sends it.
        let port = 40000u16 ^ (COOKIE >> 16) as u16;
        let ip: Vec<u8> = [203u8, 0, 113, 7].iter().zip(COOKIE.to_be_bytes()).map(|(a, c)| a ^ c).collect();
        let mut attr = vec![0x00, 0x20, 0x00, 0x08, 0x00, 0x01];
        attr.extend_from_slice(&port.to_be_bytes());
        attr.extend_from_slice(&ip);
        let mut p = vec![0x01, 0x01];
        p.extend_from_slice(&(attr.len() as u16).to_be_bytes());
        p.extend_from_slice(&COOKIE.to_be_bytes());
        p.extend_from_slice(&id);
        p.extend_from_slice(&attr);
        assert_eq!(parse_response(&p, &id), Some("203.0.113.7:40000".parse().unwrap()));
        // Another request's answer doesn't count.
        assert_eq!(parse_response(&p, &[1u8; 12]), None);
    }
}
