//! The relay: for a computer and a viewer that can't reach each other
//! directly (both behind home routers, say), the server passes their
//! packets between them, one UDP port for every connection.
//!
//! Nothing here needs to understand WebRTC, and nothing is decrypted: the
//! agent's answer names this port as one more way to reach it, at the
//! lowest priority, so a direct way wins whenever there is one. Then:
//! * the agent sends a hello from its end of the connection (0xFF "PSR"
//!   and the session's token), and keeps sending one, which tells the
//!   relay its address as the internet sees it;
//! * the viewer's first connectivity check (a STUN request whose USERNAME
//!   names both ends' ICE ufrags, which only the two ends and the server
//!   know) tells the relay the viewer's;
//! * from then on, what comes from one goes to the other.
//!
//! To the agent, the viewer seems to be at the relay's address, and so
//! does the agent to the viewer: to each, a plain peer.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use tokio::net::UdpSocket;

/// How an agent's hello starts (periscope_stream::peer::RELAY_HELLO): no
/// WebRTC packet starts with 0xFF.
const HELLO: &[u8] = b"\xffPSR";

/// A session nobody used, or that has gone quiet, is let go.
const UNUSED: Duration = Duration::from_secs(30);
const IDLE: Duration = Duration::from_secs(60);

/// A viewer quiet for this long may be replaced by another address with
/// the right ufrags (its phone moved from Wi-Fi to mobile data, say).
const MOVED: Duration = Duration::from_secs(3);

#[derive(Clone, Copy, PartialEq, Debug)]
enum Side {
    Agent,
    Viewer,
}

struct Session {
    agent: Option<SocketAddr>,
    viewer: Option<SocketAddr>,
    viewer_heard: Instant,
    viewer_ufrag: String,
    agent_ufrag: Option<String>,
    created: Instant,
    last: Instant,
    bytes: u64,
}

#[derive(Default)]
struct Table {
    sessions: HashMap<String, Session>,
    by_addr: HashMap<SocketAddr, (String, Side)>,
    /// Sessions by the agent's ufrag, for a viewer's first check.
    by_ufrag: HashMap<String, String>,
}

impl Table {
    fn remove(&mut self, token: &str) {
        if let Some(s) = self.sessions.remove(token) {
            for addr in [s.agent, s.viewer].into_iter().flatten() {
                self.by_addr.remove(&addr);
            }
            if let Some(u) = s.agent_ufrag {
                self.by_ufrag.remove(&u);
            }
            crate::log_line!(
                "relay: session over after {} s, {:.1} MB passed",
                s.created.elapsed().as_secs(),
                s.bytes as f64 / 1e6
            );
        }
    }

    /// Where a packet from [from] goes, if anywhere.
    fn route(&mut self, packet: &[u8], from: SocketAddr) -> Option<SocketAddr> {
        let now = Instant::now();
        if let Some(token) = packet.strip_prefix(HELLO) {
            let token = std::str::from_utf8(token).ok()?;
            let s = self.sessions.get_mut(token)?;
            if s.agent != Some(from) {
                if let Some(old) = s.agent.replace(from) {
                    self.by_addr.remove(&old);
                }
                self.by_addr.insert(from, (token.to_owned(), Side::Agent));
            }
            s.last = now;
            return None;
        }
        if let Some((token, side)) = self.by_addr.get(&from) {
            let s = self.sessions.get_mut(token)?;
            s.last = now;
            s.bytes += packet.len() as u64;
            return match side {
                Side::Agent => s.viewer,
                Side::Viewer => {
                    s.viewer_heard = now;
                    s.agent
                }
            };
        }
        // A viewer's first check, from an address not seen yet.
        let (agent_ufrag, viewer_ufrag) = stun_username(packet)?.split_once(':')?;
        let token = self.by_ufrag.get(agent_ufrag)?.clone();
        let s = self.sessions.get_mut(&token)?;
        if s.viewer_ufrag != viewer_ufrag {
            return None;
        }
        if s.viewer.is_some() && s.viewer_heard.elapsed() < MOVED {
            // One viewer address at a time; its other addresses' checks go
            // unanswered, and the one that works is the one it uses.
            return None;
        }
        if let Some(old) = s.viewer.replace(from) {
            self.by_addr.remove(&old);
        }
        s.viewer_heard = now;
        s.last = now;
        self.by_addr.insert(from, (token, Side::Viewer));
        s.agent
    }
}

pub struct Relay {
    table: Mutex<Table>,
    /// The UDP port it's on.
    pub port: u16,
}

impl Relay {
    pub async fn start(port: u16) -> Result<Arc<Self>> {
        let socket = std::net::UdpSocket::bind(("0.0.0.0", port))
            .with_context(|| format!("can't relay on UDP port {port}"))?;
        // Room for a keyframe's burst from either end, as the ends have:
        // the system's default (200 KB or so) overflows at 1080p.
        let sock = socket2::SockRef::from(&socket);
        let _ = sock.set_recv_buffer_size(4 << 20);
        let _ = sock.set_send_buffer_size(4 << 20);
        socket.set_nonblocking(true)?;
        let socket = UdpSocket::from_std(socket)?;
        let relay = Arc::new(Self {
            table: Mutex::default(),
            port,
        });
        let socket = Arc::new(socket);
        let mut narrow = Narrow::from_env();
        let r = relay.clone();
        tokio::spawn(async move {
            let mut buf = vec![0u8; 2048];
            loop {
                let Ok((n, from)) = socket.recv_from(&mut buf).await else {
                    continue;
                };
                let (to, from_agent) = {
                    let mut table = r.table.lock().unwrap();
                    let to = table.route(&buf[..n], from);
                    (to, table.by_addr.get(&from).is_some_and(|(_, s)| *s == Side::Agent))
                };
                let Some(to) = to else { continue };
                match narrow.as_mut().filter(|_| from_agent) {
                    Some(narrow) => narrow.pass(&socket, buf[..n].to_vec(), to),
                    None => {
                        let _ = socket.send_to(&buf[..n], to).await;
                    }
                }
            }
        });
        let r = relay.clone();
        tokio::spawn(async move {
            let mut every = tokio::time::interval(Duration::from_secs(10));
            loop {
                every.tick().await;
                let mut table = r.table.lock().unwrap();
                let over: Vec<String> = table
                    .sessions
                    .iter()
                    .filter(|(_, s)| {
                        (s.viewer.is_none() && s.created.elapsed() > UNUSED) || s.last.elapsed() > IDLE
                    })
                    .map(|(t, _)| t.clone())
                    .collect();
                for token in over {
                    table.remove(&token);
                }
            }
        });
        Ok(relay)
    }

    /// A new session for a viewer whose offer has [viewer_ufrag]: its token.
    pub fn open(&self, viewer_ufrag: &str) -> String {
        let token = crate::auth::token(16);
        let now = Instant::now();
        self.table.lock().unwrap().sessions.insert(
            token.clone(),
            Session {
                agent: None,
                viewer: None,
                viewer_heard: now,
                viewer_ufrag: viewer_ufrag.to_owned(),
                agent_ufrag: None,
                created: now,
                last: now,
                bytes: 0,
            },
        );
        token
    }

    /// The agent answered, with [agent_ufrag].
    pub fn answered(&self, token: &str, agent_ufrag: &str) {
        let mut table = self.table.lock().unwrap();
        if let Some(s) = table.sessions.get_mut(token) {
            s.agent_ufrag = Some(agent_ufrag.to_owned());
            table.by_ufrag.insert(agent_ufrag.to_owned(), token.to_owned());
        }
    }

    pub fn close(&self, token: &str) {
        self.table.lock().unwrap().remove(token);
    }
}

/// A STUN Binding request's USERNAME.
fn stun_username(p: &[u8]) -> Option<&str> {
    if p.len() < 20 || p[0..2] != [0, 1] || p[4..8] != [0x21, 0x12, 0xa4, 0x42] {
        return None;
    }
    let end = (20 + u16::from_be_bytes([p[2], p[3]]) as usize).min(p.len());
    let mut i = 20;
    while i + 4 <= end {
        let kind = u16::from_be_bytes([p[i], p[i + 1]]);
        let len = u16::from_be_bytes([p[i + 2], p[i + 3]]) as usize;
        let value = p.get(i + 4..i + 4 + len)?;
        if kind == 0x0006 {
            return std::str::from_utf8(value).ok();
        }
        i += 4 + len.div_ceil(4) * 4;
    }
    None
}

/// A session description's ICE ufrag.
pub fn ice_ufrag(sdp: &str) -> Option<String> {
    sdp.lines()
        .find_map(|l| l.trim().strip_prefix("a=ice-ufrag:"))
        .map(str::to_owned)
}

/// [sdp] with the relay at [addr] as one more way in, at the lowest
/// priority, in each section that lists candidates. With [only], the
/// section's own candidates go, leaving the relay (for testing it).
#[cfg(test)]
pub fn with_relay(sdp: &str, addr: SocketAddr, only: bool) -> String {
    with_relays(sdp, &[addr], only)
}

/// The same with several ways in to the relay (the server's address outside,
/// and on its own networks), the first preferred.
pub fn with_relays(sdp: &str, addrs: &[SocketAddr], only: bool) -> String {
    let ours = addrs
        .iter()
        .enumerate()
        .map(|(i, addr)| {
            let foundation = if i == 0 { String::new() } else { i.to_string() };
            format!("a=candidate:psrelay{foundation} 1 udp {} {} {} typ host", addrs.len() - i, addr.ip(), addr.port())
        })
        .collect::<Vec<_>>()
        .join("\r\n");
    let mut out: Vec<&str> = Vec::new();
    let mut pending = false;
    for line in sdp.lines() {
        let line = line.trim_end_matches('\r');
        let candidate = line.starts_with("a=candidate:");
        if pending && !candidate {
            out.push(&ours);
            pending = false;
        }
        if candidate {
            pending = true;
            if only {
                continue;
            }
        }
        out.push(line);
    }
    if pending {
        out.push(&ours);
    }
    let mut s = out.join("\r\n");
    s.push_str("\r\n");
    s
}

/// For testing how the agent copes with a slow network: what it sends
/// through the relay goes no faster than PERISCOPE_RELAY_TEST_KBPS
/// ("kbit/s" or "kbit/s,ms" with a delay added), queued as a slow link's
/// router would, and dropped when the queue is full.
struct Narrow {
    /// Bytes a second.
    rate: f64,
    delay: Duration,
    /// When the link is free again, with everything queued sent.
    free: Instant,
}

/// The longest a packet waits in the narrow link's queue.
const NARROW_QUEUE: Duration = Duration::from_millis(150);

impl Narrow {
    fn from_env() -> Option<Self> {
        let v = std::env::var("PERISCOPE_RELAY_TEST_KBPS").ok()?;
        let (kbps, ms) = v.split_once(',').unwrap_or((&v, "0"));
        let kbps: f64 = kbps.trim().parse().ok()?;
        let ms: u64 = ms.trim().parse().ok()?;
        crate::log_line!("relay: agents' packets narrowed to {kbps} kbit/s, {ms} ms (testing)");
        Some(Self {
            rate: kbps * 1000.0 / 8.0,
            delay: Duration::from_millis(ms),
            free: Instant::now(),
        })
    }

    fn pass(&mut self, socket: &Arc<UdpSocket>, packet: Vec<u8>, to: SocketAddr) {
        let now = Instant::now();
        let start = self.free.max(now);
        if start - now > NARROW_QUEUE {
            return;
        }
        self.free = start + Duration::from_secs_f64(packet.len() as f64 / self.rate);
        let at = tokio::time::Instant::from_std(self.free + self.delay);
        let socket = socket.clone();
        tokio::spawn(async move {
            tokio::time::sleep_until(at).await;
            let _ = socket.send_to(&packet, to).await;
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn binding(username: &str) -> Vec<u8> {
        let mut attr = vec![0, 6];
        attr.extend_from_slice(&(username.len() as u16).to_be_bytes());
        attr.extend_from_slice(username.as_bytes());
        while attr.len() % 4 != 0 {
            attr.push(0);
        }
        let mut p = vec![0, 1];
        p.extend_from_slice(&(attr.len() as u16).to_be_bytes());
        p.extend_from_slice(&[0x21, 0x12, 0xa4, 0x42]);
        p.extend_from_slice(&[7; 12]);
        p.extend_from_slice(&attr);
        p
    }

    #[test]
    fn packets_find_their_way() {
        let mut t = Table::default();
        let agent: SocketAddr = "203.0.113.5:40000".parse().unwrap();
        let viewer: SocketAddr = "198.51.100.9:50000".parse().unwrap();
        let stranger: SocketAddr = "192.0.2.1:1234".parse().unwrap();
        let now = Instant::now();
        t.sessions.insert(
            "tok".into(),
            Session {
                agent: None,
                viewer: None,
                viewer_heard: now,
                viewer_ufrag: "vwr".into(),
                agent_ufrag: Some("agt".into()),
                created: now,
                last: now,
                bytes: 0,
            },
        );
        t.by_ufrag.insert("agt".into(), "tok".into());

        assert_eq!(t.route(b"\xffPSRtok", agent), None);
        // Wrong ufrags, or none, go nowhere.
        assert_eq!(t.route(&binding("agt:someone"), stranger), None);
        assert_eq!(t.route(b"\x16\xfe\xfd junk", stranger), None);
        // The viewer's check reaches the agent, and the answer comes back.
        assert_eq!(t.route(&binding("agt:vwr"), viewer), Some(agent));
        assert_eq!(t.route(b"anything", agent), Some(viewer));
        assert_eq!(t.route(b"anything", viewer), Some(agent));
        // A second address with the right ufrags waits while the first is heard.
        assert_eq!(t.route(&binding("agt:vwr"), stranger), None);
        t.remove("tok");
        assert_eq!(t.route(b"anything", viewer), None);
    }

    #[test]
    fn relay_goes_last_in_each_section() {
        let sdp = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=ice-ufrag:abcd\r\na=candidate:1 1 udp 2130706431 10.0.0.2 5000 typ host\r\na=end-of-candidates\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=mid:1\r\n";
        let addr: SocketAddr = "203.0.113.1:8080".parse().unwrap();
        let out = with_relay(sdp, addr, false);
        assert!(out.contains(
            "10.0.0.2 5000 typ host\r\na=candidate:psrelay 1 udp 1 203.0.113.1 8080 typ host\r\na=end-of-candidates"
        ));
        assert_eq!(out.matches("psrelay").count(), 1);
        assert!(!with_relay(sdp, addr, true).contains("10.0.0.2"));
        assert_eq!(ice_ufrag(sdp).as_deref(), Some("abcd"));
    }
}
