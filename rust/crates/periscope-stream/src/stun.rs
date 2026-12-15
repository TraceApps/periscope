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

/// The services a viewer asks: [DEFAULT_SERVERS], or none when
/// PERISCOPE_STUN=off (the server's own switch, for a test rig that must
/// not reach the internet).
pub fn default_servers() -> Vec<String> {
    if std::env::var("PERISCOPE_STUN").is_ok_and(|v| v.eq_ignore_ascii_case("off")) {
        return Vec::new();
    }
    DEFAULT_SERVERS.iter().map(|s| (*s).to_owned()).collect()
}

const COOKIE: u32 = 0x2112_a442;

/// How long to wait for an answer: a connection that can't learn its
/// address goes on without it (on the same network, or through a relay).
const WAIT: Duration = Duration::from_millis(800);

/// Where [servers] ("host:port") are, in [local]'s address family.
pub fn targets(servers: &[String], local: SocketAddr) -> Vec<SocketAddr> {
    servers
        .iter()
        .filter_map(|s| s.to_socket_addrs().ok()?.find(|a| a.is_ipv4() == local.is_ipv4()))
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
