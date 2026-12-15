//! One end of a WebRTC connection over UDP, driven by hand: str0m does the
//! protocol and leaves the sockets and the clock to us, which is what lets
//! the agent send a frame the moment it's encoded.

use std::io::ErrorKind;
use std::net::{SocketAddr, UdpSocket};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::Result;
use str0m::net::{Protocol, Receive};
use str0m::{Candidate, Event, Input, Output, Rtc};

pub struct Peer {
    pub rtc: Rtc,
    socket: UdpSocket,
    buf: Vec<u8>,
    /// Datagrams sent and received, for saying where a connection stalled.
    pub sent: u64,
    pub received: u64,
    /// Of [received], how many came through a Periscope Server's relay.
    pub received_relayed: u64,
    /// When a datagram last arrived.
    heard: Instant,
    relay: Option<Relay>,
    /// Where the other end's packets last came from.
    from: Option<SocketAddr>,
    /// The public address services asked: their late answers (a second
    /// one, after the first was taken) are no packet from the other end.
    stun_servers: Vec<SocketAddr>,
    /// Another thread's way to cut a wait short (see [Peer::waker]), and
    /// the address its nudges come from.
    waker: Option<Waker>,
}

/// Cuts a [Peer::step] short from another thread (a frame encoded, a sound
/// packet ready): a datagram to the peer's own socket, which its wait is
/// already watching, so nothing waits on a timer for it.
#[derive(Clone)]
pub struct Waker {
    socket: Arc<UdpSocket>,
    from: SocketAddr,
    /// A nudge is on its way and not yet taken: one is enough, however
    /// many rings (they'd otherwise pile up in the socket while the loop
    /// is busy, crowding out the other end's packets).
    pending: Arc<std::sync::atomic::AtomicBool>,
}

impl Waker {
    pub fn wake(&self) {
        // A nudge that couldn't go (the buffer full, say) isn't pending, or
        // this peer would never be woken early again.
        if !self.pending.swap(true, std::sync::atomic::Ordering::AcqRel) && self.socket.send(&[0]).is_err() {
            self.pending.store(false, std::sync::atomic::Ordering::Release);
        }
    }
}

/// Where a [Waker] goes once there's a peer to wake: handed to the threads
/// that ring it before the peer exists (or between peers).
pub struct Bell(Mutex<Option<Waker>>);

impl Bell {
    pub const fn new() -> Self {
        Self(Mutex::new(None))
    }

    pub fn set(&self, waker: Option<Waker>) {
        *self.0.lock().unwrap() = waker;
    }

    /// Wakes the peer, if there is one.
    pub fn ring(&self) {
        if let Some(w) = self.0.lock().unwrap().as_ref() {
            w.wake();
        }
    }
}

impl Default for Bell {
    fn default() -> Self {
        Self::new()
    }
}

/// A Periscope Server relaying for this end (see [Peer::relay_through]).
struct Relay {
    addr: SocketAddr,
    /// An agent's hello (a viewer says none).
    hello: Option<Vec<u8>>,
    next: Instant,
    /// When something last came from the relay over UDP (its answer to a
    /// hello, or a packet passed on): its UDP gets through.
    udp_heard: Option<Instant>,
    /// The relay over a WebSocket, for when it doesn't (see [crate::tunnel]).
    tunnel: Option<crate::tunnel::Tunnel>,
}

/// The relay's answer to a hello (the server's relay.rs ACK).
const RELAY_ACK: &[u8] = b"\xffPSA";

/// Heard from over UDP this recently, the relay is sent to there; else
/// through its tunnel, once that works.
const RELAY_UDP_FRESH: Duration = Duration::from_secs(25);

/// How a relay hello starts: no WebRTC packet starts with 0xFF, so the
/// relay tells them apart (the server's relay.rs).
pub const RELAY_HELLO: &[u8] = b"\xffPSR";

/// How often the relay hears from this end, keeping its way through the
/// home router open.
const RELAY_EVERY: Duration = Duration::from_secs(10);

/// A packet that couldn't go, as if lost on the way (and sent again if it
/// matters): no room just now, or a firewall on this computer that lets no
/// UDP out, or no way to that address from here. Not the end of the
/// connection, which may well go another way (the relay's tunnel, another
/// of the other end's addresses).
/// A failed read that says nothing came, not that the connection is over.
/// Windows fails a UDP socket's next read with "connection reset" when
/// something it sent was answered "port unreachable" (a connection check
/// to an address of the other end's that isn't its any more): that says
/// one address is no good, which the checks find out for themselves.
fn nothing_came(e: &std::io::Error) -> bool {
    matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut | ErrorKind::ConnectionReset)
}

fn lost(e: &std::io::Error) -> bool {
    matches!(
        e.kind(),
        ErrorKind::WouldBlock
            | ErrorKind::PermissionDenied
            | ErrorKind::NetworkUnreachable
            | ErrorKind::HostUnreachable
            | ErrorKind::AddrNotAvailable
            // Windows, for a send after an earlier one was refused.
            | ErrorKind::ConnectionReset
    )
}

impl Relay {
    fn udp_fresh(&self) -> bool {
        self.udp_heard.is_some_and(|h| h.elapsed() < RELAY_UDP_FRESH)
    }
}

impl Peer {
    /// A peer on a fresh UDP port of [ip], known by [identity] (a new one
    /// each time without).
    pub fn new(ip: &str, identity: Option<&crate::identity::Identity>) -> Result<Self> {
        Self::reporting(ip, identity, None)
    }

    /// As [new], with what the other end reports of the connection (its
    /// losses, the round trip) out as events [every] so often: for the end
    /// sending the picture, to fit it to the network.
    pub fn reporting(
        ip: &str,
        identity: Option<&crate::identity::Identity>,
        every: Option<Duration>,
    ) -> Result<Self> {
        Self::make(ip, identity, every, None)
    }

    /// The viewing end's peer (the app's): offers H.264, and H.265 when
    /// this device [h265]-decodes it, the codecs its decoders take, so the
    /// agent never picks another.
    pub fn viewer(ip: &str, identity: Option<&crate::identity::Identity>, h265: bool) -> Result<Self> {
        Self::make(ip, identity, None, Some(h265))
    }

    fn make(
        ip: &str,
        identity: Option<&crate::identity::Identity>,
        every: Option<Duration>,
        viewer_h265: Option<bool>,
    ) -> Result<Self> {
        let socket = UdpSocket::bind(format!("{ip}:0"))?;
        // Room for a keyframe's worth of packets while nobody's reading.
        let sock = socket2::SockRef::from(&socket);
        let _ = sock.set_recv_buffer_size(4 << 20);
        let _ = sock.set_send_buffer_size(4 << 20);
        let mut config = Rtc::builder()
            // A frame waits for a missing packet among up to this many
            // behind it. str0m's 30 is smaller than a 1080p keyframe, so
            // every keyframe counted as a loss, was asked for again, and
            // counted as a loss again.
            .set_reordering_size_video(2000)
            // How long a frame with a gap is waited on is str0m's own since
            // 0.25: until its resends have had their chance (a few round
            // trips) and a whole frame is behind it, so a home network's
            // gap holds the picture for tens of milliseconds, not its old 2 s.
            // Room for a whole keyframe and its resends.
            .set_send_buffer_video(3000)
            .set_stats_interval(every);
        if let Some(h265) = viewer_h265 {
            config = config.enable_h265(h265).enable_av1(false).enable_vp8(false).enable_vp9(false);
        }
        if let Some(id) = identity {
            config = config.set_dtls_cert(id.0.clone());
        }
        let mut rtc = config.build(Instant::now());
        rtc.add_local_candidate(Candidate::host(socket.local_addr()?, "udp")?)
            .ok_or_else(|| anyhow::anyhow!("candidate refused"))?;
        Ok(Self {
            rtc,
            socket,
            buf: vec![0; 2000],
            sent: 0,
            received: 0,
            received_relayed: 0,
            heard: Instant::now(),
            relay: None,
            from: None,
            stun_servers: Vec::new(),
            waker: None,
        })
    }

    /// A way for other threads to cut this peer's [step] short.
    pub fn waker(&mut self) -> Result<Waker> {
        if let Some(w) = &self.waker {
            return Ok(w.clone());
        }
        // From the same address to it: always on this computer, so no
        // firewall between. A socket on every address is reached locally.
        let mut to = self.socket.local_addr()?;
        if to.ip().is_unspecified() {
            to.set_ip(match to {
                SocketAddr::V4(_) => std::net::Ipv4Addr::LOCALHOST.into(),
                SocketAddr::V6(_) => std::net::Ipv6Addr::LOCALHOST.into(),
            });
        }
        let socket = UdpSocket::bind(SocketAddr::new(to.ip(), 0))?;
        socket.connect(to)?;
        socket.set_nonblocking(true)?;
        let w = Waker { from: socket.local_addr()?, socket: Arc::new(socket), pending: Default::default() };
        self.waker = Some(w.clone());
        Ok(w)
    }

    /// A datagram from [source] that's this end's own nudge, not the other
    /// end's. Taken: the next ring sends another.
    fn is_nudge(&self, source: SocketAddr) -> bool {
        let Some(w) = self.waker.as_ref().filter(|w| w.from == source) else { return false };
        w.pending.store(false, std::sync::atomic::Ordering::Release);
        true
    }

    /// Throws away what has arrived and not been taken in yet, as if lost
    /// on the way: for tests of what a lost packet does.
    #[doc(hidden)]
    pub fn lose_what_arrived(&mut self) {
        let mut buf = [0u8; 2000];
        if self.socket.set_nonblocking(true).is_ok() {
            while self.socket.recv_from(&mut buf).is_ok() {}
            let _ = self.socket.set_nonblocking(false);
        }
    }

    /// How long nothing at all has come from the other end. A live viewer
    /// is never quiet for long (it reports on the picture and checks the
    /// connection every few seconds), so a long silence is one that went
    /// without saying so: a phone put away, a tab closed, a network lost.
    pub fn silent_for(&self) -> Duration {
        self.heard.elapsed()
    }

    /// How the other end is reached: "relay" through a Periscope Server
    /// ("relay-web" over its WebSocket, where UDP doesn't get through), "lan"
    /// on a private network, or "internet" straight across it.
    pub fn path(&self) -> &'static str {
        let Some(from) = self.from else { return "" };
        if self.relay.as_ref().is_some_and(|r| r.addr == from) {
            return if self.tunneled() { "relay-web" } else { "relay" };
        }
        let private = match from.ip() {
            std::net::IpAddr::V4(ip) => ip.is_private() || ip.is_loopback() || ip.is_link_local(),
            std::net::IpAddr::V6(ip) => {
                ip.is_loopback() || ip.is_unique_local() || ip.is_unicast_link_local()
            }
        };
        if private { "lan" } else { "internet" }
    }

    /// Reachable from across the internet too, where the routers between
    /// allow it: the address this end's socket has there, asked of public
    /// address [servers] (see [crate::stun]), offered to the other end
    /// beside its own. Returns it; None when it couldn't be learned, or is
    /// no different (no router between).
    pub fn learn_public_address(&mut self, servers: &[String]) -> Option<SocketAddr> {
        let base = self.socket.local_addr().ok()?;
        self.stun_servers = crate::stun::targets(servers, base);
        let public = crate::stun::ask(&self.socket, &self.stun_servers)?;
        if public == base {
            return None;
        }
        let candidate = Candidate::server_reflexive(public, base, "udp").ok()?;
        self.rtc.add_local_candidate(candidate)?;
        Some(public)
    }

    /// Reached through a Periscope Server's relay at [addr] as well: it
    /// learns this end's address (as the internet sees it) from a hello
    /// carrying the session's [token], sent now and every few seconds
    /// after, and passes the other end's packets on to it.
    pub fn relay_through(&mut self, addr: SocketAddr, token: &str) -> Result<()> {
        let mut hello = RELAY_HELLO.to_vec();
        hello.extend_from_slice(token.as_bytes());
        // A firewall here that lets no UDP out refuses it: the relay's
        // tunnel is the way then (see [tunnel_to_relay]).
        let _ = self.socket.send_to(&hello, addr);
        self.relay = Some(Relay {
            addr,
            hello: Some(hello),
            next: Instant::now() + RELAY_EVERY,
            udp_heard: None,
            tunnel: None,
        });
        Ok(())
    }

    /// The relay (see [relay_through]) over a WebSocket at [url] as well,
    /// for when UDP doesn't get through: its hello goes that way too, and
    /// the relay is reached through it once it works and UDP doesn't.
    pub fn tunnel_to_relay(&mut self, url: String) -> Result<()> {
        let waker = self.waker()?;
        let Some(r) = self.relay.as_mut() else { anyhow::bail!("no relay to tunnel to") };
        r.tunnel = Some(crate::tunnel::Tunnel::open(url, r.hello.clone(), waker));
        Ok(())
    }

    /// A viewer's way to the relay at [addr] over a WebSocket at [url]
    /// (the server names both in its answer, see [crate::tunnel::named_in]),
    /// for when its UDP doesn't get through.
    pub fn relay_tunnel_for_viewer(&mut self, addr: SocketAddr, url: String) -> Result<()> {
        let waker = self.waker()?;
        self.relay = Some(Relay {
            addr,
            hello: None,
            next: Instant::now() + RELAY_EVERY,
            udp_heard: None,
            tunnel: Some(crate::tunnel::Tunnel::open(url, None, waker)),
        });
        Ok(())
    }

    /// Whether the relay is reached through its WebSocket now.
    pub fn tunneled(&self) -> bool {
        self.relay.as_ref().is_some_and(|r| r.tunnel.as_ref().is_some_and(|t| t.proven()) && !r.udp_fresh())
    }

    /// [contents] to [to]: through the relay's tunnel when that's the way
    /// (the relay not heard over UDP, the tunnel working), else over UDP.
    /// Both until the tunnel has shown it works: either may be the one.
    fn transmit(&self, contents: &[u8], to: SocketAddr) -> std::io::Result<usize> {
        if let Some(r) = &self.relay
            && r.addr == to
            && let Some(t) = &r.tunnel
            && !r.udp_fresh()
        {
            t.send(contents);
            if t.proven() {
                return Ok(contents.len());
            }
        }
        self.socket.send_to(contents, to)
    }

    /// Hands str0m what came through the relay's tunnel. Whether anything did.
    fn take_tunnel(&mut self, events: &mut Vec<Event>) -> Result<bool> {
        let Some((addr, packets)) = self.relay.as_ref().and_then(|r| Some((r.addr, r.tunnel.as_ref()?.take()))) else {
            return Ok(false);
        };
        let destination = self.socket.local_addr()?;
        let mut any = false;
        for packet in packets {
            if packet.starts_with(RELAY_ACK) {
                continue;
            }
            any = true;
            self.note_arrival(addr);
            let Ok(contents) = packet.as_slice().try_into() else { continue };
            self.rtc.handle_input(Input::Receive(Instant::now(), Receive { proto: Protocol::Udp, source: addr, destination, contents }))?;
            self.poll(events)?;
        }
        Ok(any)
    }

    /// A datagram from [source] that's only the relay saying its UDP gets
    /// through (its answer to a hello): noted, and nothing more.
    /// [ack]: the datagram is an answer to a hello.
    fn is_relay_ack(&mut self, source: SocketAddr, ack: bool) -> bool {
        match self.relay.as_mut() {
            Some(r) if r.addr == source => {
                r.udp_heard = Some(Instant::now());
                ack
            }
            _ => false,
        }
    }

    /// Sends what's due, then waits for the network until [deadline] (or
    /// str0m's own next timer, if sooner), handing it what arrives. Returns
    /// the events that came out.
    pub fn run_until(&mut self, deadline: Instant) -> Result<Vec<Event>> {
        self.run(deadline, false)
    }

    /// As [run_until], but back as soon as there's something to act on:
    /// events out of what arrived, or a nudge from the [waker]. What the
    /// sending loops use, so a frame or a key press never waits out the rest
    /// of a timer.
    pub fn step(&mut self, deadline: Instant) -> Result<Vec<Event>> {
        self.run(deadline, true)
    }

    fn run(&mut self, deadline: Instant, early: bool) -> Result<Vec<Event>> {
        let mut events = Vec::new();
        // Packets already here are taken in even when there's no time to
        // wait, or a peer given none would never hear anything.
        let mut drained = false;
        // Timers due by now, handled even when there's no time to wait: a
        // peer polled without waiting (one joining while another watches)
        // would otherwise never send its connectivity checks, and reach
        // nobody across the internet. A few at most, so it can't spin.
        let mut timers = 0;
        loop {
            let timeout = match self.rtc.poll_output()? {
                Output::Timeout(t) => t,
                Output::Transmit(t) => {
                    if let Err(e) = self.transmit(&t.contents, t.destination)
                        && !lost(&e)
                    {
                        return Err(e.into());
                    }
                    self.sent += 1;
                    continue;
                }
                Output::Event(e) => {
                    events.push(e);
                    continue;
                }
            };
            let now = Instant::now();
            if let Some(r) = self.relay.as_mut()
                && now >= r.next
            {
                r.next = now + RELAY_EVERY;
                if let Some(hello) = &r.hello {
                    let _ = self.socket.send_to(hello, r.addr);
                    // Through the tunnel too: the relay keeps it as the way
                    // to this end while UDP's quiet (and the WebSocket open).
                    if let Some(t) = &r.tunnel {
                        t.send(hello);
                    }
                }
            }
            if now >= deadline || (early && !events.is_empty()) {
                if timeout <= now && timers < 16 {
                    timers += 1;
                    self.rtc.handle_input(Input::Timeout(now))?;
                    continue;
                }
                if !drained {
                    drained = true;
                    if self.take_waiting(&mut events)? {
                        continue;
                    }
                }
                return Ok(events);
            }
            let wait = timeout.min(deadline).saturating_duration_since(now);
            if wait.is_zero() {
                self.rtc.handle_input(Input::Timeout(now))?;
                continue;
            }
            let input = match self.recv_within(wait) {
                Ok(Some((_, source))) if self.stun_servers.contains(&source) => continue,
                Ok(Some((_, source))) if self.is_nudge(source) => {
                    // What the relay's tunnel brought, if that's what rang.
                    self.take_tunnel(&mut events)?;
                    if early {
                        // Back with whatever else is already here.
                        self.take_waiting(&mut events)?;
                        return Ok(events);
                    }
                    continue;
                }
                Ok(Some((n, source))) => {
                    let ack = self.buf[..n].starts_with(RELAY_ACK);
                    if self.is_relay_ack(source, ack) {
                        continue;
                    }
                    self.note_arrival(source);
                    self.buf.truncate(n);
                    // Anything that isn't WebRTC (a stray datagram) is
                    // dropped, not the end of the connection.
                    let Ok(contents) = self.buf.as_slice().try_into() else {
                        continue;
                    };
                    Input::Receive(
                        Instant::now(),
                        Receive {
                            proto: Protocol::Udp,
                            source,
                            destination: self.socket.local_addr()?,
                            contents,
                        },
                    )
                }
                Ok(None) => Input::Timeout(Instant::now()),
                Err(e) => return Err(e.into()),
            };
            self.rtc.handle_input(input)?;
        }
    }

    /// The next datagram, waiting up to [wait] for one; None when none came.
    /// Linux and Android wait to the microsecond (a socket's own timeout
    /// counts in the kernel's ticks, 4 ms on some phones).
    fn recv_within(&mut self, wait: Duration) -> std::io::Result<Option<(usize, SocketAddr)>> {
        #[cfg(any(target_os = "linux", target_os = "android"))]
        {
            use std::os::fd::AsRawFd;
            let mut fd = libc::pollfd { fd: self.socket.as_raw_fd(), events: libc::POLLIN, revents: 0 };
            let wait = wait.max(Duration::from_micros(50));
            let ts = libc::timespec { tv_sec: wait.as_secs() as libc::time_t, tv_nsec: wait.subsec_nanos() as libc::c_long };
            // SAFETY: one pollfd that lives across the call, and a timespec.
            let n = unsafe { libc::ppoll(&mut fd, 1, &ts, std::ptr::null()) };
            if n < 0 {
                let e = std::io::Error::last_os_error();
                return if e.kind() == ErrorKind::Interrupted { Ok(None) } else { Err(e) };
            }
            if n == 0 {
                return Ok(None);
            }
            // Without waiting even so: a datagram can be dropped between the
            // two (a bad checksum), and a blocking read would then hang.
            self.buf.resize(2000, 0);
            // SAFETY: u8 and MaybeUninit<u8> share a layout, and a read only
            // writes into it.
            let buf = unsafe { &mut *(self.buf.as_mut_slice() as *mut [u8] as *mut [std::mem::MaybeUninit<u8>]) };
            match socket2::SockRef::from(&self.socket).recv_from_with_flags(buf, libc::MSG_DONTWAIT) {
                Ok((n, from)) => Ok(from.as_socket().map(|from| (n, from))),
                Err(e) if e.kind() == ErrorKind::WouldBlock => Ok(None),
                Err(e) => Err(e),
            }
        }
        #[cfg(not(any(target_os = "linux", target_os = "android")))]
        {
            self.socket.set_read_timeout(Some(wait.max(Duration::from_micros(100))))?;
            self.buf.resize(2000, 0);
            match self.socket.recv_from(&mut self.buf) {
                Ok(got) => Ok(Some(got)),
                Err(e) if nothing_came(&e) => Ok(None),
                Err(e) => Err(e),
            }
        }
    }

    /// A datagram from the other end came from [source].
    fn note_arrival(&mut self, source: SocketAddr) {
        self.received += 1;
        if self.relay.as_ref().is_some_and(|r| r.addr == source) {
            self.received_relayed += 1;
        }
        self.heard = Instant::now();
        self.from = Some(source);
    }

    /// Sends what str0m has to send and keeps its events, up to its next
    /// timer.
    fn poll(&mut self, events: &mut Vec<Event>) -> Result<()> {
        loop {
            match self.rtc.poll_output()? {
                Output::Timeout(_) => return Ok(()),
                Output::Transmit(t) => {
                    // The socket doesn't wait here: a packet it has no room
                    // for is lost, as any may be, and sent again if it matters.
                    match self.transmit(&t.contents, t.destination) {
                        Err(e) if !lost(&e) => return Err(e.into()),
                        _ => self.sent += 1,
                    }
                }
                Output::Event(e) => events.push(e),
            }
        }
    }

    /// Hands str0m whatever has arrived, without waiting, letting it work
    /// through each (sending what that brings, and keeping its events)
    /// before the next: its secure layer holds only a few dozen packets,
    /// which a busy data channel fills. Whether there was anything.
    fn take_waiting(&mut self, events: &mut Vec<Event>) -> Result<bool> {
        let mut any = self.take_tunnel(events)?;
        self.socket.set_nonblocking(true)?;
        let result = loop {
            self.buf.resize(2000, 0);
            match self.socket.recv_from(&mut self.buf) {
                Ok((_, source)) if self.stun_servers.contains(&source) || self.is_nudge(source) => {}
                Ok((n, source)) if {
                    let ack = self.buf[..n].starts_with(RELAY_ACK);
                    self.is_relay_ack(source, ack)
                } => {}
                Ok((n, source)) => {
                    any = true;
                    self.note_arrival(source);
                    self.buf.truncate(n);
                    let destination = self.socket.local_addr()?;
                    let Ok(contents) = self.buf.as_slice().try_into() else {
                        continue;
                    };
                    let input = Input::Receive(
                        Instant::now(),
                        Receive {
                            proto: Protocol::Udp,
                            source,
                            destination,
                            contents,
                        },
                    );
                    if let Err(e) = self.rtc.handle_input(input).map_err(anyhow::Error::from).and_then(|()| self.poll(events)) {
                        break Err(e);
                    }
                }
                // One address refused (Windows says so here): on to the next
                // datagram waiting.
                Err(e) if e.kind() == ErrorKind::ConnectionReset => {}
                Err(e) if nothing_came(&e) => break Ok(any),
                Err(e) => break Err(e.into()),
            }
        };
        self.socket.set_nonblocking(false)?;
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_refused_address_is_not_the_end_of_the_connection() {
        // What Windows gives a UDP read after a "port unreachable".
        assert!(nothing_came(&ErrorKind::ConnectionReset.into()));
        assert!(nothing_came(&ErrorKind::WouldBlock.into()));
        assert!(!nothing_came(&ErrorKind::PermissionDenied.into()));
        // The real thing: sent to a port nothing listens on, then read.
        // (Linux doesn't fail an unconnected socket's read for it; Windows
        // did, and the session ended while connecting.)
        let mut peer = Peer::new("127.0.0.1", None).unwrap();
        let closed = {
            let s = UdpSocket::bind("127.0.0.1:0").unwrap();
            s.local_addr().unwrap()
        };
        peer.socket.send_to(b"anyone?", closed).unwrap();
        std::thread::sleep(Duration::from_millis(50));
        peer.run_until(Instant::now() + Duration::from_millis(50)).unwrap();
    }

    #[test]
    fn a_nudge_cuts_a_step_short_but_not_a_run() {
        let mut peer = Peer::new("127.0.0.1", None).unwrap();
        let waker = peer.waker().unwrap();
        // A new peer's own first events, out of the way.
        peer.run_until(Instant::now() + Duration::from_millis(10)).unwrap();
        let ringer = waker.clone();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(20));
            ringer.wake();
        });
        let start = Instant::now();
        peer.step(start + Duration::from_secs(2)).unwrap();
        let took = start.elapsed();
        assert!(took >= Duration::from_millis(15) && took < Duration::from_millis(500), "step took {took:?}");

        // run_until keeps to its deadline; the nudge is no packet.
        waker.wake();
        let start = Instant::now();
        let events = peer.run_until(start + Duration::from_millis(60)).unwrap();
        assert!(start.elapsed() >= Duration::from_millis(55));
        assert!(events.is_empty());
        assert_eq!(peer.received, 0, "a nudge isn't counted as the other end");
    }
}
