//! One end of a WebRTC connection over UDP, driven by hand: str0m does the
//! protocol and leaves the sockets and the clock to us, which is what lets
//! the agent send a frame the moment it's encoded.

use std::io::ErrorKind;
use std::net::UdpSocket;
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
}

impl Peer {
    /// A peer on a fresh UDP port of [ip].
    pub fn new(ip: &str) -> Result<Self> {
        let socket = UdpSocket::bind(format!("{ip}:0"))?;
        // Room for a keyframe's worth of packets while nobody's reading.
        let sock = socket2::SockRef::from(&socket);
        let _ = sock.set_recv_buffer_size(4 << 20);
        let _ = sock.set_send_buffer_size(4 << 20);
        let mut rtc = Rtc::builder()
            // A frame waits for a missing packet among up to this many
            // behind it. str0m's 30 is smaller than a 1080p keyframe, so
            // every keyframe counted as a loss, was asked for again, and
            // counted as a loss again.
            .set_reordering_size_video(2000)
            // And for no longer than this: time enough for a resend or two
            // on a home network, where str0m's 2 s froze the picture.
            .set_reordering_timeout_video(Some(Duration::from_millis(150)))
            // Room for a whole keyframe and its resends.
            .set_send_buffer_video(3000)
            .build(Instant::now());
        rtc.add_local_candidate(Candidate::host(socket.local_addr()?, "udp")?)
            .ok_or_else(|| anyhow::anyhow!("candidate refused"))?;
        Ok(Self {
            rtc,
            socket,
            buf: vec![0; 2000],
            sent: 0,
            received: 0,
        })
    }

    /// Sends what's due, then waits for the network until [deadline] (or
    /// str0m's own next timer, if sooner), handing it what arrives. Returns
    /// the events that came out.
    pub fn run_until(&mut self, deadline: Instant) -> Result<Vec<Event>> {
        let mut events = Vec::new();
        loop {
            let timeout = match self.rtc.poll_output()? {
                Output::Timeout(t) => t,
                Output::Transmit(t) => {
                    self.socket.send_to(&t.contents, t.destination)?;
                    self.sent += 1;
                    continue;
                }
                Output::Event(e) => {
                    events.push(e);
                    continue;
                }
            };
            let now = Instant::now();
            if now >= deadline {
                return Ok(events);
            }
            let wait = timeout.min(deadline).saturating_duration_since(now);
            if wait.is_zero() {
                self.rtc.handle_input(Input::Timeout(now))?;
                continue;
            }
            self.socket
                .set_read_timeout(Some(wait.max(Duration::from_micros(100))))?;
            self.buf.resize(2000, 0);
            let input = match self.socket.recv_from(&mut self.buf) {
                Ok((n, source)) => {
                    self.received += 1;
                    self.buf.truncate(n);
                    Input::Receive(
                        Instant::now(),
                        Receive {
                            proto: Protocol::Udp,
                            source,
                            destination: self.socket.local_addr()?,
                            contents: self.buf.as_slice().try_into()?,
                        },
                    )
                }
                Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                    Input::Timeout(Instant::now())
                }
                Err(e) => return Err(e.into()),
            };
            self.rtc.handle_input(input)?;
        }
    }
}
