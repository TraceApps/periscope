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
//!
//! A browser being helped (the help page sharing its screen) can't send a
//! hello: its offer names the relay as one of the viewer's ways in, so it
//! checks the relay itself. Its check (USERNAME the other way round, the
//! viewer's ufrag first) tells the relay its address, but only once the
//! check's MESSAGE-INTEGRITY proves it: signed with the viewer's ICE
//! password, which only the two ends and the server know, as ICE itself
//! checks it.
//!
//! Where UDP doesn't get through (a network that lets only web traffic
//! out, a server reached through a Cloudflare Tunnel), an end can reach the
//! relay over a WebSocket at /api/relay instead, one packet to a message
//! (the same packets, the same hello and checks): an [End] is either. An
//! agent can have both, and is sent to over UDP while it's heard from
//! there; the relay answers each hello ([ACK]), so it knows whether its UDP
//! gets through.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use tokio::net::UdpSocket;

/// How an agent's hello starts (periscope_stream::peer::RELAY_HELLO): no
/// WebRTC packet starts with 0xFF.
const HELLO: &[u8] = b"\xffPSR";

/// The relay's answer to a hello, on the way it came (an older relay sends
/// none, and its agents don't wait for one).
pub const ACK: &[u8] = b"\xffPSA";

/// An agent heard from over UDP this recently is sent to there; else over
/// its WebSocket, if it has one. Its hellos come every 10 s.
const AGENT_UDP_FRESH: Duration = Duration::from_secs(25);

/// The most WebSocket ends at once, how many may be waiting to join a session
/// (so joined ones can't be starved), and how long one may wait.
const MOST_STREAMS: usize = 512;
const MOST_UNJOINED: usize = 128;
const STREAM_UNUSED: Duration = Duration::from_secs(15);

/// One end of a session, as the relay reaches it: a UDP address, or a
/// WebSocket (by its number).
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum End {
    Udp(SocketAddr),
    Stream(u64),
}

impl std::fmt::Display for End {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            End::Udp(a) => write!(f, "{a}"),
            End::Stream(n) => write!(f, "a WebSocket (#{n})"),
        }
    }
}

/// What to do with a packet that came in.
#[derive(PartialEq, Debug)]
enum Route {
    /// Nowhere (not for any session, or turned away).
    Drop,
    /// To the session's other end.
    To(End),
    /// An agent's hello: answered with [ACK], on the way it came.
    Ack,
}

/// A session nobody used, or that has gone quiet, is let go.
const UNUSED: Duration = Duration::from_secs(30);
const IDLE: Duration = Duration::from_secs(60);

/// A viewer quiet for this long may be replaced by another address with
/// the right ufrags (its phone moved from Wi-Fi to mobile data, say).
const MOVED: Duration = Duration::from_secs(3);

/// Passed through a session, a connection that used the relay (not just
/// its checks, when the direct way won): a few seconds of any picture.
const CARRIED: u64 = 1 << 20;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Side {
    Agent,
    Viewer,
}

struct Session {
    /// The agent over UDP, and when last heard there; over a WebSocket.
    agent_udp: Option<(SocketAddr, Instant)>,
    agent_stream: Option<u64>,
    viewer: Option<End>,
    viewer_heard: Instant,
    viewer_ufrag: String,
    agent_ufrag: Option<String>,
    created: Instant,
    last: Instant,
    bytes: u64,
    /// Packets passed each way, and checks from viewer addresses turned
    /// away (one viewer address at a time): where a session that never
    /// worked stopped.
    to_agent: u64,
    to_viewer: u64,
    turned_away: u64,
    /// For a browser: the viewer's ICE password, which signs the browser's
    /// checks, from which its address is learned (no hello).
    learns_agent: Option<String>,
}

impl Session {
    fn new(viewer_ufrag: &str) -> Self {
        let now = Instant::now();
        Session {
            agent_udp: None,
            agent_stream: None,
            viewer: None,
            viewer_heard: now,
            viewer_ufrag: viewer_ufrag.to_owned(),
            agent_ufrag: None,
            created: now,
            last: now,
            bytes: 0,
            to_agent: 0,
            to_viewer: 0,
            turned_away: 0,
            learns_agent: None,
        }
    }

    /// Where the agent is sent to: over UDP while it's heard there, else
    /// its WebSocket, else the UDP address it had.
    fn agent(&self) -> Option<End> {
        match (self.agent_udp, self.agent_stream) {
            (Some((a, at)), _) if at.elapsed() < AGENT_UDP_FRESH => Some(End::Udp(a)),
            (_, Some(n)) => Some(End::Stream(n)),
            (Some((a, _)), None) => Some(End::Udp(a)),
            (None, None) => None,
        }
    }

    fn agent_heard(&self) -> bool {
        self.agent_udp.is_some() || self.agent_stream.is_some()
    }
}

#[derive(Default)]
struct Table {
    sessions: HashMap<String, Session>,
    by_addr: HashMap<End, (String, Side)>,
    /// Sessions by the agent's ufrag, for a viewer's first check.
    by_ufrag: HashMap<String, String>,
    /// The server's own address each end sends to: what's passed on to it
    /// goes out from there, or a firewall that let in the replies to what
    /// it sent (Windows Firewall, a home router) drops what comes from
    /// another of the server's addresses (one on a different network).
    reached_at: HashMap<SocketAddr, std::net::Ipv4Addr>,
    /// When a connection last went through (seconds since 1970), since the
    /// server started: the Overview's evidence the relay works.
    carried: Option<i64>,
}

impl Table {
    fn remove(&mut self, token: &str) {
        if let Some(s) = self.sessions.remove(token) {
            let agents = [s.agent_udp.map(|(a, _)| End::Udp(a)), s.agent_stream.map(End::Stream)];
            for end in agents.into_iter().chain([s.viewer]).flatten() {
                self.forget(end);
            }
            if let Some(u) = s.agent_ufrag {
                self.by_ufrag.remove(&u);
            }
            crate::log_line!(
                "relay: session over after {} s, {:.1} MB passed ({} packets to the computer, {} to the viewer; {}{}{})",
                s.created.elapsed().as_secs(),
                s.bytes as f64 / 1e6,
                s.to_agent,
                s.to_viewer,
                match (s.agent_udp.is_some(), s.agent_stream.is_some()) {
                    (true, true) => "the computer said hello over UDP and a WebSocket",
                    (true, false) => "the computer said hello",
                    (false, true) => "the computer said hello over a WebSocket",
                    (false, false) => "never heard from the computer",
                },
                if s.viewer.is_some() { ", the viewer checked in" } else { ", never heard from the viewer" },
                if s.turned_away > 0 { format!(", {} checks from its other addresses unanswered", s.turned_away) } else { String::new() },
            );
        }
    }

    fn forget(&mut self, end: End) {
        self.by_addr.remove(&end);
        if let End::Udp(a) = end {
            self.reached_at.remove(&a);
        }
    }

    /// A WebSocket end gone: out of whatever session it was in.
    fn stream_closed(&mut self, n: u64) {
        let end = End::Stream(n);
        if let Some((token, side)) = self.by_addr.remove(&end)
            && let Some(s) = self.sessions.get_mut(&token)
        {
            match side {
                Side::Agent if s.agent_stream == Some(n) => s.agent_stream = None,
                Side::Viewer if s.viewer == Some(end) => s.viewer = None,
                _ => {}
            }
        }
    }

    /// [from], an end of a session, sent to the server's address [to]: what
    /// goes to it goes out from there.
    fn reached(&mut self, from: SocketAddr, to: Option<std::net::Ipv4Addr>) {
        if let Some(to) = to
            && self.by_addr.contains_key(&End::Udp(from))
        {
            self.reached_at.insert(from, to);
        }
    }

    /// Where a packet from [from] goes, if anywhere.
    fn route(&mut self, packet: &[u8], from: End) -> Route {
        let now = Instant::now();
        if let Some(token) = packet.strip_prefix(HELLO) {
            let Ok(token) = std::str::from_utf8(token) else { return Route::Drop };
            let Some(s) = self.sessions.get_mut(token) else { return Route::Drop };
            // One UDP address and one WebSocket at a time: a new one takes
            // the old one's place.
            let old = match from {
                End::Udp(a) => s.agent_udp.replace((a, now)).map(|(o, _)| End::Udp(o)),
                End::Stream(n) => s.agent_stream.replace(n).map(End::Stream),
            };
            s.last = now;
            if old != Some(from) {
                if let Some(old) = old {
                    self.forget(old);
                }
                self.by_addr.insert(from, (token.to_owned(), Side::Agent));
            }
            return Route::Ack;
        }
        if let Some((token, side)) = self.by_addr.get(&from) {
            let side = *side;
            let Some(s) = self.sessions.get_mut(token) else { return Route::Drop };
            s.last = now;
            s.bytes += packet.len() as u64;
            if let (Side::Agent, End::Udp(a)) = (side, from)
                && s.agent_udp.is_some_and(|(u, _)| u == a)
            {
                s.agent_udp = Some((a, now));
            }
            let carried = s.bytes >= CARRIED && s.agent_heard() && s.viewer.is_some();
            let to = match side {
                Side::Agent => s.viewer,
                Side::Viewer => {
                    s.viewer_heard = now;
                    s.agent()
                }
            };
            if to.is_some() {
                match side {
                    Side::Agent => s.to_viewer += 1,
                    Side::Viewer => s.to_agent += 1,
                }
            }
            if carried {
                self.carried = Some(crate::auth::now());
            }
            return to.map_or(Route::Drop, Route::To);
        }
        // A viewer's first check, from an end not seen yet.
        let Some((agent_ufrag, viewer_ufrag)) = stun_username(packet).and_then(|u| u.split_once(':')) else { return Route::Drop };
        let Some(token) = self.by_ufrag.get(agent_ufrag).cloned() else {
            return self.browser_check(packet, from, agent_ufrag, viewer_ufrag, now);
        };
        let Some(s) = self.sessions.get_mut(&token) else { return Route::Drop };
        if s.viewer_ufrag != viewer_ufrag {
            return Route::Drop;
        }
        // UDP is better than the viewer's WebSocket (no waiting on a lost
        // packet's resend): a check over it takes the WebSocket's place,
        // however lately that was heard (it may have just won the race).
        let udp_over_stream = matches!((s.viewer, from), (Some(End::Stream(_)), End::Udp(_)));
        if s.viewer.is_some() && s.viewer_heard.elapsed() < MOVED && !udp_over_stream {
            // One viewer end at a time; its other ends' checks go unanswered,
            // and the one that works is the one it uses.
            s.turned_away += 1;
            return Route::Drop;
        }
        let old = s.viewer.replace(from);
        s.viewer_heard = now;
        s.last = now;
        let agent = s.agent();
        if agent.is_some() {
            s.to_agent += 1;
        }
        if let Some(old) = old {
            self.forget(old);
        }
        self.by_addr.insert(from, (token, Side::Viewer));
        agent.map_or(Route::Drop, Route::To)
    }
}

impl Table {
    /// A browser's check of the relay (USERNAME `<viewer>:<browser>`, the
    /// other way round from a viewer's), signed with the viewer's ICE
    /// password: where the browser is. Unsigned or wrongly signed, it's
    /// dropped. One address at a time, as for a viewer; the check goes on to
    /// the viewer once that's known.
    fn browser_check(&mut self, packet: &[u8], from: End, viewer_ufrag: &str, agent_ufrag: &str, now: Instant) -> Route {
        let End::Udp(addr) = from else { return Route::Drop };
        // The browser's ufrag isn't known until its answer has come back,
        // and it checks the relay before that: the signature, which only
        // the two ends and the server could make, is the proof.
        let Some((token, s)) = self.sessions.iter_mut().find(|(_, s)| {
            s.viewer_ufrag == viewer_ufrag
                && s.agent_ufrag.as_deref().is_none_or(|a| a == agent_ufrag)
                && s.learns_agent.as_deref().is_some_and(|pwd| stun_signed(packet, pwd))
        }) else {
            return Route::Drop;
        };
        if s.agent_udp.is_some_and(|(_, at)| at.elapsed() < MOVED) {
            s.turned_away += 1;
            return Route::Drop;
        }
        let token = token.clone();
        let old = s.agent_udp.replace((addr, now)).map(|(o, _)| End::Udp(o));
        s.last = now;
        let viewer = s.viewer;
        if viewer.is_some() {
            s.to_viewer += 1;
        }
        if let Some(old) = old {
            self.forget(old);
        }
        self.by_addr.insert(from, (token, Side::Agent));
        viewer.map_or(Route::Drop, Route::To)
    }
}

pub struct Relay {
    table: Mutex<Table>,
    /// The UDP port it's on.
    pub port: u16,
    socket: std::sync::OnceLock<Arc<UdpSocket>>,
    /// The WebSocket ends, by number: where what's passed to each goes.
    streams: Mutex<HashMap<u64, tokio::sync::mpsc::Sender<Vec<u8>>>>,
    next_stream: std::sync::atomic::AtomicU64,
}

impl Relay {
    /// When a connection last went through the relay since the server
    /// started (seconds since 1970).
    pub fn last_carried(&self) -> Option<i64> {
        self.table.lock().unwrap().carried
    }

    pub async fn start(port: u16) -> Result<Arc<Self>> {
        let socket = std::net::UdpSocket::bind(("0.0.0.0", port))
            .with_context(|| format!("can't relay on UDP port {port}"))?;
        // Which of the server's addresses each packet came to, so what's
        // passed on goes out from the one the other end knows.
        #[cfg(target_os = "linux")]
        if let Err(e) = pktinfo::enable(&socket) {
            crate::log_line!("relay: can't tell which address packets come to ({e}); replies go out from the system's choice");
        }
        // Room for a keyframe's burst from either end, as the ends have:
        // the system's default (200 KB or so) overflows at 1080p.
        let sock = socket2::SockRef::from(&socket);
        let _ = sock.set_recv_buffer_size(4 << 20);
        let _ = sock.set_send_buffer_size(4 << 20);
        socket.set_nonblocking(true)?;
        // The port it's on (the one asked for, or the system's pick for 0).
        let port = socket.local_addr()?.port();
        let socket = UdpSocket::from_std(socket)?;
        let relay = Arc::new(Self {
            table: Mutex::default(),
            port,
            socket: std::sync::OnceLock::new(),
            streams: Mutex::default(),
            next_stream: std::sync::atomic::AtomicU64::new(1),
        });
        let socket = Arc::new(socket);
        let _ = relay.socket.set(socket.clone());
        let mut narrow = Narrow::from_env();
        let r = relay.clone();
        tokio::spawn(async move {
            let mut buf = vec![0u8; 2048];
            loop {
                let Ok((n, from, arrived_at)) = recv(&socket, &mut buf).await else {
                    continue;
                };
                let (route, from_agent, out_from) = {
                    let mut table = r.table.lock().unwrap();
                    let route = table.route(&buf[..n], End::Udp(from));
                    table.reached(from, arrived_at);
                    let out_from = match route {
                        Route::To(End::Udp(t)) => table.reached_at.get(&t).copied(),
                        Route::Ack => arrived_at,
                        _ => None,
                    };
                    (route, table.by_addr.get(&End::Udp(from)).is_some_and(|(_, s)| *s == Side::Agent), out_from)
                };
                match route {
                    Route::Drop => {}
                    Route::Ack => {
                        let _ = send(&socket, ACK, from, out_from).await;
                    }
                    Route::To(End::Stream(id)) => r.to_stream(id, &buf[..n]),
                    Route::To(End::Udp(to)) => match narrow.as_mut().filter(|_| from_agent) {
                        Some(narrow) => narrow.pass(&socket, buf[..n].to_vec(), to, out_from),
                        None => {
                            let _ = send(&socket, &buf[..n], to, out_from).await;
                        }
                    },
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
        self.table.lock().unwrap().sessions.insert(token.clone(), Session::new(viewer_ufrag));
        token
    }

    /// The same for a browser being helped, which can't say hello: the
    /// relay learns it from its checks, signed with [viewer_pwd] (the
    /// offer's ICE password).
    pub fn open_for_browser(&self, viewer_ufrag: &str, viewer_pwd: &str) -> String {
        let token = crate::auth::token(16);
        let mut session = Session::new(viewer_ufrag);
        session.learns_agent = Some(viewer_pwd.to_owned());
        self.table.lock().unwrap().sessions.insert(token.clone(), session);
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

    /// [data] to WebSocket end [n], if it's still there and has room (a
    /// packet it can't take is lost, as over UDP).
    fn to_stream(&self, n: u64, data: &[u8]) {
        if let Some(tx) = self.streams.lock().unwrap().get(&n) {
            let _ = tx.try_send(data.to_vec());
        }
    }

    /// A new WebSocket end: its number, and what's passed to it. None when
    /// there are too many already.
    fn stream_open(&self) -> Option<(u64, tokio::sync::mpsc::Receiver<Vec<u8>>)> {
        let mut streams = self.streams.lock().unwrap();
        if streams.len() >= MOST_STREAMS {
            return None;
        }
        // Not so many waiting to join that a real session can't get a slot:
        // one abuser cycling sockets can't take them all.
        let joined = {
            let table = self.table.lock().unwrap();
            streams.keys().filter(|n| table.by_addr.contains_key(&End::Stream(**n))).count()
        };
        if streams.len() - joined >= MOST_UNJOINED {
            return None;
        }
        let n = self.next_stream.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        // A second or so of a picture, then packets are dropped.
        let (tx, rx) = tokio::sync::mpsc::channel(1024);
        streams.insert(n, tx);
        Some((n, rx))
    }

    /// A packet from WebSocket end [n].
    async fn stream_packet(&self, n: u64, packet: &[u8]) {
        let (route, out_from) = {
            let mut table = self.table.lock().unwrap();
            let route = table.route(packet, End::Stream(n));
            let out_from = match route {
                Route::To(End::Udp(t)) => table.reached_at.get(&t).copied(),
                _ => None,
            };
            (route, out_from)
        };
        match route {
            Route::Drop => {}
            Route::Ack => self.to_stream(n, ACK),
            Route::To(End::Stream(to)) => self.to_stream(to, packet),
            Route::To(End::Udp(to)) => {
                if let Some(socket) = self.socket.get() {
                    let _ = send(socket, packet, to, out_from).await;
                }
            }
        }
    }

    fn stream_closed(&self, n: u64) {
        self.streams.lock().unwrap().remove(&n);
        self.table.lock().unwrap().stream_closed(n);
    }

    /// Whether WebSocket end [n] is in a session.
    fn stream_joined(&self, n: u64) -> bool {
        self.table.lock().unwrap().by_addr.contains_key(&End::Stream(n))
    }
}

/// The relay over a WebSocket (/api/relay), for an end UDP doesn't get
/// through for: each binary message one packet, each way. Nothing is asked
/// of it but what UDP asks (a hello's token, a check's ufrags); one that
/// joins no session in a while is let go.
pub async fn tunnel(axum::extract::State(app): axum::extract::State<Arc<crate::App>>, ws: axum::extract::WebSocketUpgrade) -> axum::response::Response {
    use axum::response::IntoResponse as _;
    let Some(relay) = app.relay.clone() else {
        return (axum::http::StatusCode::NOT_FOUND, "This server has no relay.").into_response();
    };
    upgrade(relay, ws)
}

fn upgrade(relay: Arc<Relay>, ws: axum::extract::WebSocketUpgrade) -> axum::response::Response {
    ws.max_message_size(4096).on_upgrade(move |socket| run_tunnel(relay, socket))
}

async fn run_tunnel(relay: Arc<Relay>, mut socket: axum::extract::ws::WebSocket) {
    use axum::extract::ws::Message;
    let Some((n, mut rx)) = relay.stream_open() else {
        let _ = socket.send(Message::Close(None)).await;
        return;
    };
    let opened = Instant::now();
    let mut check = tokio::time::interval(Duration::from_secs(5));
    loop {
        tokio::select! {
            got = socket.recv() => match got {
                Some(Ok(Message::Binary(packet))) if packet.len() <= 2048 => relay.stream_packet(n, &packet).await,
                Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break,
                Some(Ok(_)) => {}
            },
            out = rx.recv() => match out {
                Some(packet) => {
                    if socket.send(Message::Binary(packet.into())).await.is_err() {
                        break;
                    }
                }
                None => break,
            },
            _ = check.tick() => {
                if opened.elapsed() > STREAM_UNUSED && !relay.stream_joined(n) {
                    break;
                }
            }
        }
    }
    relay.stream_closed(n);
}

/// A datagram: its length, who sent it, and (where the system says) which of
/// the server's addresses it was sent to.
async fn recv(socket: &UdpSocket, buf: &mut [u8]) -> std::io::Result<(usize, SocketAddr, Option<std::net::Ipv4Addr>)> {
    #[cfg(target_os = "linux")]
    {
        use std::os::fd::AsRawFd as _;
        let fd = socket.as_raw_fd();
        socket.async_io(tokio::io::Interest::READABLE, || pktinfo::recv(fd, buf)).await
    }
    #[cfg(not(target_os = "linux"))]
    {
        let (n, from) = socket.recv_from(buf).await?;
        Ok((n, from, None))
    }
}

/// [data] to [to], from the server's address [from] when known (else the
/// system's choice).
async fn send(socket: &UdpSocket, data: &[u8], to: SocketAddr, from: Option<std::net::Ipv4Addr>) -> std::io::Result<usize> {
    #[cfg(target_os = "linux")]
    if let (Some(from), SocketAddr::V4(to)) = (from, to) {
        use std::os::fd::AsRawFd as _;
        let fd = socket.as_raw_fd();
        // An address the machine no longer has (its lease changed): sent
        // from the system's choice instead.
        if let Ok(n) = socket.async_io(tokio::io::Interest::WRITABLE, || pktinfo::send(fd, data, to, from)).await {
            return Ok(n);
        }
    }
    let _ = from;
    socket.send_to(data, to).await
}

/// IP_PKTINFO (Linux): the address a datagram came to, and sending one from
/// a chosen address of the machine's, on one socket bound to all of them.
#[cfg(target_os = "linux")]
mod pktinfo {
    use std::io;
    use std::mem::{size_of, zeroed};
    use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};
    use std::os::fd::{AsRawFd as _, RawFd};

    /// Room for one IP_PKTINFO control message, aligned as cmsghdr wants.
    #[repr(C, align(8))]
    struct Control([u8; 64]);

    pub fn enable(socket: &std::net::UdpSocket) -> io::Result<()> {
        let on: libc::c_int = 1;
        // SAFETY: a valid socket and a c_int option value of the size given.
        let r = unsafe {
            libc::setsockopt(
                socket.as_raw_fd(),
                libc::IPPROTO_IP,
                libc::IP_PKTINFO,
                (&on as *const libc::c_int).cast(),
                size_of::<libc::c_int>() as libc::socklen_t,
            )
        };
        if r == 0 { Ok(()) } else { Err(io::Error::last_os_error()) }
    }

    pub fn recv(fd: RawFd, buf: &mut [u8]) -> io::Result<(usize, SocketAddr, Option<Ipv4Addr>)> {
        // SAFETY: recvmsg fills the buffers msghdr points at, all of which
        // outlive the call and are the sizes given; the control messages are
        // read with the CMSG macros within msg_controllen.
        unsafe {
            let mut name: libc::sockaddr_storage = zeroed();
            let mut iov = libc::iovec { iov_base: buf.as_mut_ptr().cast(), iov_len: buf.len() };
            let mut control = Control([0; 64]);
            let mut msg: libc::msghdr = zeroed();
            msg.msg_name = (&mut name as *mut libc::sockaddr_storage).cast();
            msg.msg_namelen = size_of::<libc::sockaddr_storage>() as libc::socklen_t;
            msg.msg_iov = &mut iov;
            msg.msg_iovlen = 1;
            msg.msg_control = control.0.as_mut_ptr().cast();
            msg.msg_controllen = control.0.len() as _;
            let n = libc::recvmsg(fd, &mut msg, 0);
            if n < 0 {
                return Err(io::Error::last_os_error());
            }
            let from = match i32::from(name.ss_family) {
                libc::AF_INET => {
                    let sin = &*(&name as *const libc::sockaddr_storage).cast::<libc::sockaddr_in>();
                    SocketAddr::V4(SocketAddrV4::new(Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr)), u16::from_be(sin.sin_port)))
                }
                libc::AF_INET6 => {
                    let sin6 = &*(&name as *const libc::sockaddr_storage).cast::<libc::sockaddr_in6>();
                    SocketAddr::V6(std::net::SocketAddrV6::new(
                        sin6.sin6_addr.s6_addr.into(),
                        u16::from_be(sin6.sin6_port),
                        sin6.sin6_flowinfo,
                        sin6.sin6_scope_id,
                    ))
                }
                _ => return Err(io::Error::other("a datagram from an unknown kind of address")),
            };
            let mut to = None;
            let mut c = libc::CMSG_FIRSTHDR(&msg);
            while !c.is_null() {
                if (*c).cmsg_level == libc::IPPROTO_IP && (*c).cmsg_type == libc::IP_PKTINFO {
                    let info = std::ptr::read_unaligned(libc::CMSG_DATA(c).cast::<libc::in_pktinfo>());
                    to = Some(Ipv4Addr::from(u32::from_be(info.ipi_addr.s_addr)));
                }
                c = libc::CMSG_NXTHDR(&msg, c);
            }
            // Only a machine's own unicast address can be sent from.
            Ok((n as usize, from, to.filter(|a| !a.is_unspecified() && !a.is_broadcast() && !a.is_multicast())))
        }
    }

    pub fn send(fd: RawFd, data: &[u8], to: SocketAddrV4, from: Ipv4Addr) -> io::Result<usize> {
        // SAFETY: sendmsg reads the buffers msghdr points at, all alive and
        // the sizes given; the one control message is written with the CMSG
        // macros inside a buffer sized by CMSG_SPACE.
        unsafe {
            let mut name: libc::sockaddr_in = zeroed();
            name.sin_family = libc::AF_INET as libc::sa_family_t;
            name.sin_port = to.port().to_be();
            name.sin_addr = libc::in_addr { s_addr: u32::from(*to.ip()).to_be() };
            let mut iov = libc::iovec { iov_base: data.as_ptr() as *mut _, iov_len: data.len() };
            let mut control = Control([0; 64]);
            let space = libc::CMSG_SPACE(size_of::<libc::in_pktinfo>() as u32) as usize;
            let mut msg: libc::msghdr = zeroed();
            msg.msg_name = (&mut name as *mut libc::sockaddr_in).cast();
            msg.msg_namelen = size_of::<libc::sockaddr_in>() as libc::socklen_t;
            msg.msg_iov = &mut iov;
            msg.msg_iovlen = 1;
            msg.msg_control = control.0.as_mut_ptr().cast();
            msg.msg_controllen = space as _;
            let c = libc::CMSG_FIRSTHDR(&msg);
            (*c).cmsg_level = libc::IPPROTO_IP;
            (*c).cmsg_type = libc::IP_PKTINFO;
            (*c).cmsg_len = libc::CMSG_LEN(size_of::<libc::in_pktinfo>() as u32) as _;
            let info = libc::in_pktinfo {
                ipi_ifindex: 0,
                ipi_spec_dst: libc::in_addr { s_addr: u32::from(from).to_be() },
                ipi_addr: libc::in_addr { s_addr: 0 },
            };
            std::ptr::write_unaligned(libc::CMSG_DATA(c).cast::<libc::in_pktinfo>(), info);
            let n = libc::sendmsg(fd, &msg, 0);
            if n < 0 { Err(io::Error::last_os_error()) } else { Ok(n as usize) }
        }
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

/// Whether STUN message [p] carries a MESSAGE-INTEGRITY made with ICE
/// password [pwd] (RFC 8489 section 14.5: HMAC-SHA1 over the message up to
/// that attribute, its length counting the attribute).
fn stun_signed(p: &[u8], pwd: &str) -> bool {
    use hmac::Mac as _;
    if p.len() < 20 || p[4..8] != [0x21, 0x12, 0xa4, 0x42] {
        return false;
    }
    let end = (20 + u16::from_be_bytes([p[2], p[3]]) as usize).min(p.len());
    let mut i = 20;
    while i + 4 <= end {
        let kind = u16::from_be_bytes([p[i], p[i + 1]]);
        let len = u16::from_be_bytes([p[i + 2], p[i + 3]]) as usize;
        if kind == 0x0008 {
            let Some(given) = p.get(i + 4..i + 24).filter(|_| len == 20) else { return false };
            let mut header = [0u8; 20];
            header.copy_from_slice(&p[..20]);
            header[2..4].copy_from_slice(&((i + 24 - 20) as u16).to_be_bytes());
            let Ok(mut mac) = hmac::Hmac::<sha1::Sha1>::new_from_slice(pwd.as_bytes()) else { return false };
            mac.update(&header);
            mac.update(&p[20..i]);
            return mac.verify_slice(given).is_ok();
        }
        i += 4 + len.div_ceil(4) * 4;
    }
    false
}

/// A session description's ICE password.
pub fn ice_pwd(sdp: &str) -> Option<String> {
    sdp.lines()
        .find_map(|l| l.trim().strip_prefix("a=ice-pwd:"))
        .map(str::to_owned)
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

/// An offer for a browser being helped, with the relay at [addrs] as more of
/// the viewer's ways in (after the viewer's own, in each media section), so
/// the browser checks it and the relay learns where it is. With [only], the
/// viewer's own go (relay-only testing).
pub fn offer_with_relays(sdp: &str, addrs: &[SocketAddr], only: bool) -> String {
    let ours: Vec<String> = addrs
        .iter()
        .enumerate()
        .map(|(i, addr)| format!("a=candidate:psrelay{i} 1 udp {} {} {} typ host", addrs.len() - i, addr.ip(), addr.port()))
        .collect();
    let mut out: Vec<String> = Vec::new();
    let mut in_media = false;
    let mut end_of_candidates = false;
    let close = |out: &mut Vec<String>, end_of_candidates: &mut bool| {
        out.extend(ours.iter().cloned());
        if std::mem::take(end_of_candidates) {
            out.push("a=end-of-candidates".to_owned());
        }
    };
    for line in sdp.lines().map(|l| l.trim_end_matches('\r')).filter(|l| !l.is_empty()) {
        if line.starts_with("m=") {
            if in_media {
                close(&mut out, &mut end_of_candidates);
            }
            in_media = true;
        }
        if line == "a=end-of-candidates" {
            end_of_candidates = true;
            continue;
        }
        if only && line.starts_with("a=candidate:") {
            continue;
        }
        out.push(line.to_owned());
    }
    if in_media {
        close(&mut out, &mut end_of_candidates);
    }
    let mut s = out.join("\r\n");
    s.push_str("\r\n");
    s
}

/// [sdp] naming the relay's WebSocket at [url] for an end whose UDP doesn't
/// get through (the app's peer finds it, periscope_stream::tunnel::named_in):
/// a session-level line, before the first media section, which a browser
/// passes over.
pub fn with_tunnel(sdp: &str, url: &str) -> String {
    let line = format!("a=x-periscope-relay:{url}\r\n");
    match sdp.find("\r\nm=").or_else(|| sdp.find("\nm=")) {
        Some(i) => {
            let at = i + if sdp[i..].starts_with("\r\n") { 2 } else { 1 };
            format!("{}{line}{}", &sdp[..at], &sdp[at..])
        }
        None => format!("{sdp}{line}"),
    }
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

    fn pass(&mut self, socket: &Arc<UdpSocket>, packet: Vec<u8>, to: SocketAddr, from: Option<std::net::Ipv4Addr>) {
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
            let _ = send(&socket, &packet, to, from).await;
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
        t.sessions.insert(
            "tok".into(),
            Session { agent_ufrag: Some("agt".into()), ..Session::new("vwr") },
        );
        t.by_ufrag.insert("agt".into(), "tok".into());

        let (agent, viewer, stranger) = (End::Udp(agent), End::Udp(viewer), End::Udp(stranger));
        // A hello is answered.
        assert_eq!(t.route(b"\xffPSRtok", agent), Route::Ack);
        assert_eq!(t.route(b"\xffPSRnobody", stranger), Route::Drop);
        // Wrong ufrags, or none, go nowhere.
        assert_eq!(t.route(&binding("agt:someone"), stranger), Route::Drop);
        assert_eq!(t.route(b"\x16\xfe\xfd junk", stranger), Route::Drop);
        // The viewer's check reaches the agent, and the answer comes back.
        assert_eq!(t.route(&binding("agt:vwr"), viewer), Route::To(agent));
        assert_eq!(t.route(b"anything", agent), Route::To(viewer));
        assert_eq!(t.route(b"anything", viewer), Route::To(agent));
        // Checks alone aren't a connection carried; a picture's worth is.
        assert_eq!(t.carried, None);
        let frame = vec![0u8; 1200];
        for _ in 0..=(CARRIED as usize / frame.len()) {
            t.route(&frame, agent);
        }
        assert!(t.carried.is_some());
        // A second address with the right ufrags waits while the first is heard.
        assert_eq!(t.route(&binding("agt:vwr"), stranger), Route::Drop);
        t.remove("tok");
        assert_eq!(t.route(b"anything", viewer), Route::Drop);
    }

    /// RFC 5769's sample request: USERNAME "evtj:h6vY", signed with
    /// "VOkJxbRl1RmTxUk/WvJxBt".
    fn rfc5769_request() -> Vec<u8> {
        let hex = "000100582112a442b7e7a701bc34d686fa87dfae802200105354554e207465737420636c69656e74\
                   002400046e0001ff80290008932ff9b151263b36000600096576746a3a68367659202020\
                   000800149aeaa70cbfd8cb56781ef2b5b2d3f249c1b571a280280004e57a3bcf";
        (0..hex.len()).step_by(2).map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap()).collect()
    }

    #[test]
    fn a_checks_signature_is_its_ice_password_s() {
        let p = rfc5769_request();
        assert_eq!(stun_username(&p), Some("evtj:h6vY"));
        assert!(stun_signed(&p, "VOkJxbRl1RmTxUk/WvJxBt"));
        assert!(!stun_signed(&p, "VOkJxbRl1RmTxUk/WvJxBu"));
        let mut changed = p.clone();
        changed[47] ^= 1;
        assert!(!stun_signed(&changed, "VOkJxbRl1RmTxUk/WvJxBt"));
        // No signature at all.
        assert!(!stun_signed(&binding("evtj:h6vY"), "VOkJxbRl1RmTxUk/WvJxBt"));
    }

    /// A browser being helped can't say hello: the relay learns it from its
    /// own check of the relay, only when signed with the viewer's password,
    /// and only in a session opened for a browser.
    #[test]
    fn a_browser_is_learned_from_its_signed_check() {
        let browser = End::Udp("203.0.113.5:40000".parse().unwrap());
        let viewer = End::Udp("198.51.100.9:50000".parse().unwrap());
        let stranger = End::Udp("192.0.2.1:1234".parse().unwrap());
        // The viewer's ufrag is "evtj", the browser's "h6vY".
        let mut t = Table::default();
        // Before its answer is back (its ufrag not known yet): learned all
        // the same.
        t.sessions.insert("tok".into(), Session { learns_agent: Some("VOkJxbRl1RmTxUk/WvJxBt".into()), ..Session::new("evtj") });
        assert_eq!(t.route(&rfc5769_request(), browser), Route::Drop);
        assert_eq!(t.sessions["tok"].agent(), Some(browser));
        // Once its answer is back, a check naming another ufrag isn't it.
        let mut t = Table::default();
        t.sessions.insert(
            "tok".into(),
            Session { agent_ufrag: Some("other".into()), learns_agent: Some("VOkJxbRl1RmTxUk/WvJxBt".into()), ..Session::new("evtj") },
        );
        assert_eq!(t.route(&rfc5769_request(), browser), Route::Drop);
        assert!(t.sessions["tok"].agent_udp.is_none());
        let mut t = Table::default();
        t.sessions.insert(
            "tok".into(),
            Session { agent_ufrag: Some("h6vY".into()), learns_agent: Some("VOkJxbRl1RmTxUk/WvJxBt".into()), ..Session::new("evtj") },
        );
        t.by_ufrag.insert("h6vY".into(), "tok".into());
        // Unsigned, from anyone: nothing learned.
        assert_eq!(t.route(&binding("evtj:h6vY"), stranger), Route::Drop);
        assert!(t.sessions["tok"].agent_udp.is_none());
        // Signed: the browser, though there's no viewer to pass it to yet.
        assert_eq!(t.route(&rfc5769_request(), browser), Route::Drop);
        assert_eq!(t.sessions["tok"].agent(), Some(browser));
        // Then the viewer's check reaches it, and the two talk.
        assert_eq!(t.route(&binding("h6vY:evtj"), viewer), Route::To(browser));
        assert_eq!(t.route(b"anything", browser), Route::To(viewer));
        assert_eq!(t.route(b"anything", viewer), Route::To(browser));
        // Another signed address waits while the first is heard.
        assert_eq!(t.route(&rfc5769_request(), stranger), Route::Drop);
        assert_eq!(t.sessions["tok"].agent(), Some(browser));

        // A computer's session never learns its agent this way.
        let mut t = Table::default();
        t.sessions.insert("tok".into(), Session { agent_ufrag: Some("h6vY".into()), ..Session::new("evtj") });
        t.by_ufrag.insert("h6vY".into(), "tok".into());
        assert_eq!(t.route(&rfc5769_request(), browser), Route::Drop);
        assert!(t.sessions["tok"].agent_udp.is_none());
    }

    #[test]
    fn a_browsers_offer_names_the_relay_in_each_section() {
        let offer = "v=0\r\no=- 1 2 IN IP4 0.0.0.0\r\na=group:BUNDLE 0 1\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=mid:0\r\na=candidate:1 1 udp 1 198.51.100.9 50000 typ srflx raddr 0.0.0.0 rport 0\r\na=end-of-candidates\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=mid:1\r\n";
        let relays: [SocketAddr; 2] = ["203.0.113.1:28740".parse().unwrap(), "192.0.2.4:28740".parse().unwrap()];
        // Relay-only: the viewer's own are gone.
        let only = offer_with_relays(offer, &relays, true);
        assert!(!only.contains("198.51.100.9") && only.contains("psrelay1"), "{only}");
        let out = offer_with_relays(offer, &relays, false);
        let lines: Vec<&str> = out.lines().collect();
        let relay0 = "a=candidate:psrelay0 1 udp 2 203.0.113.1 28740 typ host";
        let relay1 = "a=candidate:psrelay1 1 udp 1 192.0.2.4 28740 typ host";
        assert_eq!(lines.iter().filter(|l| **l == relay0).count(), 2, "{out}");
        // After the viewer's own, before its end-of-candidates, still in its section.
        let i = lines.iter().position(|l| *l == relay0).unwrap();
        assert_eq!(&lines[i - 1..i + 3], &["a=candidate:1 1 udp 1 198.51.100.9 50000 typ srflx raddr 0.0.0.0 rport 0", relay0, relay1, "a=end-of-candidates"]);
        assert_eq!(lines[i + 3], "m=application 9 UDP/DTLS/SCTP webrtc-datachannel");
        assert!(out.ends_with(&format!("{relay1}\r\n")));
        assert!(out.starts_with("v=0\r\no=- 1 2 IN IP4 0.0.0.0\r\na=group:BUNDLE 0 1\r\n"));
    }

    /// A viewer whose WebSocket reached the relay first moves to UDP as soon
    /// as a check comes that way (a WebSocket never takes UDP's place).
    #[test]
    fn a_viewer_moves_from_its_websocket_to_udp() {
        let mut t = Table::default();
        t.sessions.insert("tok".into(), Session { agent_ufrag: Some("agt".into()), ..Session::new("vwr") });
        t.by_ufrag.insert("agt".into(), "tok".into());
        let agent = End::Udp("203.0.113.5:40000".parse().unwrap());
        assert_eq!(t.route(b"\xffPSRtok", agent), Route::Ack);
        let (ws, udp, udp2) = (End::Stream(1), End::Udp("198.51.100.9:50000".parse().unwrap()), End::Udp("198.51.100.9:50001".parse().unwrap()));
        assert_eq!(t.route(&binding("agt:vwr"), ws), Route::To(agent));
        assert_eq!(t.route(&binding("agt:vwr"), udp), Route::To(agent));
        assert_eq!(t.route(b"anything", agent), Route::To(udp));
        // The WebSocket is let go; another UDP address still waits its turn.
        assert_eq!(t.route(b"anything", ws), Route::Drop);
        assert_eq!(t.route(&binding("agt:vwr"), udp2), Route::Drop);
        assert_eq!(t.route(&binding("agt:vwr"), ws), Route::Drop);
    }

    /// An end over a WebSocket is an end like any: a viewer on one reaches
    /// an agent on UDP, and an agent with both is sent to over UDP while
    /// it's heard there, over its WebSocket once it isn't.
    #[test]
    fn websocket_ends_join_udp_ones() {
        let mut t = Table::default();
        t.sessions.insert("tok".into(), Session { agent_ufrag: Some("agt".into()), ..Session::new("vwr") });
        t.by_ufrag.insert("agt".into(), "tok".into());
        let agent_udp = End::Udp("203.0.113.5:40000".parse().unwrap());
        let (agent_ws, viewer_ws) = (End::Stream(1), End::Stream(2));
        assert_eq!(t.route(b"\xffPSRtok", agent_udp), Route::Ack);
        assert_eq!(t.route(b"\xffPSRtok", agent_ws), Route::Ack);
        assert_eq!(t.route(&binding("agt:vwr"), viewer_ws), Route::To(agent_udp));
        assert_eq!(t.route(b"frame", agent_ws), Route::To(viewer_ws));
        assert_eq!(t.route(b"input", viewer_ws), Route::To(agent_udp));
        // UDP gone quiet: the agent's WebSocket.
        t.sessions.get_mut("tok").unwrap().agent_udp = Some(("203.0.113.5:40000".parse().unwrap(), Instant::now() - AGENT_UDP_FRESH));
        assert_eq!(t.route(b"input", viewer_ws), Route::To(agent_ws));
        // Heard over UDP again: back to it.
        assert_eq!(t.route(b"rtcp", agent_udp), Route::To(viewer_ws));
        assert_eq!(t.route(b"input", viewer_ws), Route::To(agent_udp));
        // The viewer's WebSocket closed: nothing goes to it.
        t.stream_closed(2);
        assert_eq!(t.route(b"frame", agent_udp), Route::Drop);
        // An agent only ever on a WebSocket.
        t.stream_closed(1);
        t.sessions.get_mut("tok").unwrap().agent_udp = None;
        t.forget(agent_udp);
        assert_eq!(t.route(b"\xffPSRtok", End::Stream(3)), Route::Ack);
        assert_eq!(t.route(&binding("agt:vwr"), End::Udp("198.51.100.9:50000".parse().unwrap())), Route::To(End::Stream(3)));
        t.remove("tok");
        assert!(t.by_addr.is_empty());
    }

    /// What's passed on goes out from the address the other end sent to,
    /// not whichever the system would pick (on a server with several, the
    /// one on another network, which a firewall there drops).
    #[cfg(target_os = "linux")]
    #[test]
    fn replies_go_out_from_the_address_they_were_sent_to() {
        let relay = std::net::UdpSocket::bind("0.0.0.0:0").unwrap();
        pktinfo::enable(&relay).unwrap();
        let port = relay.local_addr().unwrap().port();
        let end = std::net::UdpSocket::bind("127.0.0.5:0").unwrap();
        end.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
        relay.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
        use std::os::fd::AsRawFd as _;
        let mut buf = [0u8; 64];
        for to in ["127.0.0.2", "127.0.0.3"] {
            end.send_to(b"hello", (to, port)).unwrap();
            let (n, from, arrived_at) = pktinfo::recv(relay.as_raw_fd(), &mut buf).unwrap();
            assert_eq!(&buf[..n], b"hello");
            assert_eq!(from, end.local_addr().unwrap());
            assert_eq!(arrived_at, Some(to.parse().unwrap()));
            let SocketAddr::V4(back) = from else { panic!() };
            pktinfo::send(relay.as_raw_fd(), b"back", back, arrived_at.unwrap()).unwrap();
            let (n, source) = end.recv_from(&mut buf).unwrap();
            assert_eq!(&buf[..n], b"back");
            assert_eq!(source, format!("{to}:{port}").parse().unwrap());
        }
    }

    #[test]
    fn the_address_each_end_reached_is_kept_while_it_is_in_a_session() {
        let mut t = Table::default();
        let agent: SocketAddr = "192.168.122.119:40000".parse().unwrap();
        let stranger: SocketAddr = "192.0.2.1:1234".parse().unwrap();
        t.sessions.insert(
            "tok".into(),
            Session { agent_ufrag: Some("agt".into()), ..Session::new("vwr") },
        );
        t.route(b"\xffPSRtok", End::Udp(agent));
        t.reached(agent, Some("198.51.100.159".parse().unwrap()));
        t.reached(stranger, Some("198.51.100.159".parse().unwrap()));
        assert_eq!(t.reached_at.get(&agent), Some(&"198.51.100.159".parse().unwrap()));
        assert!(!t.reached_at.contains_key(&stranger));
        t.remove("tok");
        assert!(t.reached_at.is_empty());
    }

    /// A computer and a viewer whose UDP gets nowhere (the relay's address
    /// for both is one that drops it), each with only the relay's way in,
    /// still connect: through the relay's WebSocket at both ends, with
    /// str0m's own encryption and a data channel across.
    #[tokio::test(flavor = "multi_thread")]
    async fn peers_with_no_udp_connect_through_websockets() {
        assert_eq!(connect_through_relay(false).await, ("over the WebSocket".to_owned(), "relay-web", true));
    }

    /// Where the relay's UDP gets through, that's the way: the WebSockets
    /// open, and carry nothing past the first moments.
    #[tokio::test(flavor = "multi_thread")]
    async fn peers_whose_udp_gets_through_use_it() {
        assert_eq!(connect_through_relay(true).await, ("over the WebSocket".to_owned(), "relay", false));
    }

    /// A viewer and a computer each reaching the relay over UDP ([udp]) or
    /// not, with both tunnels open: what the computer got, how it was
    /// reached, and whether both ends went through their tunnels.
    async fn connect_through_relay(udp: bool) -> (String, &'static str, bool) {
        use periscope_stream::peer::Peer;
        use str0m::Event;
        let relay = Relay::start(0).await.unwrap();
        let r = relay.clone();
        let router = axum::Router::new().route(
            "/api/relay",
            axum::routing::get(move |ws: axum::extract::WebSocketUpgrade| {
                let r = r.clone();
                async move { upgrade(r, ws) }
            }),
        );
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("ws://{}/api/relay", listener.local_addr().unwrap());
        tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });

        let done = tokio::task::spawn_blocking(move || -> anyhow::Result<(String, &'static str, bool)> {
            // UDP to the discard port goes nowhere, nothing listening.
            let nowhere: SocketAddr = if udp { format!("127.0.0.1:{}", relay.port).parse().unwrap() } else { "127.0.0.1:9".parse().unwrap() };
            let strip = |sdp: &str| sdp.lines().filter(|l| !l.starts_with("a=candidate:")).map(|l| format!("{l}\r\n")).collect::<String>();
            let mut viewer = Peer::viewer("127.0.0.1", None, false)?;
            let mut api = viewer.rtc.sdp_api();
            let channel = api.add_channel("input".into());
            let (offer, pending) = api.apply().unwrap();
            let offer = strip(&offer.to_sdp_string());
            let token = relay.open(&ice_ufrag(&offer).unwrap());

            let mut agent = Peer::new("127.0.0.1", None)?;
            agent.relay_through(nowhere, &token)?;
            agent.tunnel_to_relay(url.clone())?;
            let answer = agent.rtc.sdp_api().accept_offer(str0m::change::SdpOffer::from_sdp_string(&offer)?)?.to_sdp_string();
            relay.answered(&token, &ice_ufrag(&answer).unwrap());
            let answer = with_tunnel(&with_relays(&answer, &[nowhere], true), &url);
            let (named_url, named_addr) = periscope_stream::tunnel::named_in(&answer).unwrap();
            viewer.relay_tunnel_for_viewer(named_addr, named_url)?;
            viewer.rtc.sdp_api().accept_answer(pending, str0m::change::SdpAnswer::from_sdp_string(&answer)?)?;

            let until = Instant::now() + Duration::from_secs(15);
            let mut sent = false;
            while Instant::now() < until {
                for e in viewer.step(Instant::now() + Duration::from_millis(5))? {
                    if let Event::ChannelOpen(id, _) = e
                        && id == channel
                        && !sent
                    {
                        viewer.rtc.channel(id).unwrap().write(false, b"over the WebSocket")?;
                        sent = true;
                    }
                }
                for e in agent.step(Instant::now() + Duration::from_millis(5))? {
                    if let Event::ChannelData(d) = e {
                        // Both ends send both ways until the relay's UDP
                        // answers (by design): a moment's tunnel at the start,
                        // on a busy machine, isn't the way they settle on.
                        let settle = Instant::now() + Duration::from_secs(3);
                        while udp && (viewer.tunneled() || agent.tunneled()) && Instant::now() < settle {
                            viewer.step(Instant::now() + Duration::from_millis(5))?;
                            agent.step(Instant::now() + Duration::from_millis(5))?;
                        }
                        return Ok((String::from_utf8_lossy(&d.data).into_owned(), agent.path(), viewer.tunneled() || agent.tunneled()));
                    }
                }
            }
            anyhow::bail!("never connected (viewer tunneled {}, agent tunneled {})", viewer.tunneled(), agent.tunneled())
        })
        .await
        .unwrap()
        .unwrap();
        done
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
