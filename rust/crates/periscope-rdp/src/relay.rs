//! Reads a live session's connection on a thread of its own, so the
//! server's round-trip probes are answered the moment they arrive.
//!
//! Servers pace their frame rate by how quickly those probes come back
//! (krdp: half of 1000 / (round trip x frames in flight)). Read on the
//! session thread, a probe waits for whatever frame is being decoded, and
//! the server takes that wait for network delay: on a phone, a 6 ms network
//! measured as 20 ms or more, and a third of the frame rate. Here the
//! reader answers probes itself and passes everything else, in order, to
//! the session, which reads and writes a [Relay] as it did the connection.

use std::collections::VecDeque;
use std::io::{self, Read, Write};
use std::net::TcpStream;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, SyncSender, sync_channel};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use bytes::BytesMut;
use ironrdp_core::{Decode as _, ReadCursor, WriteBuf};
use ironrdp_pdu::rdp::autodetect::{
    AutoDetectReqPdu, AutoDetectRequest, AutoDetectResponse, AutoDetectRspPdu,
};
use ironrdp_pdu::rdp::headers::{BasicSecurityHeader, BasicSecurityHeaderFlags};

/// How often an idle reader checks whether the session has ended.
const IDLE_CHECK: Duration = Duration::from_millis(250);

/// PDUs read ahead of the session, at most. Past this the reader waits and
/// the server's sends back up in TCP, as they would without a reader: a
/// server that paces itself that way (plain bitmap updates, rather than
/// frames it waits to have acknowledged) must not be able to run the
/// session seconds behind, or fill memory, while the device catches up.
const READ_AHEAD: usize = 256;

/// The TLS connection both threads share: the reader decrypts, the session
/// (and the reader, for probes) encrypts and sends.
struct Tls {
    conn: rustls::ClientConnection,
    sock: TcpStream,
}

impl Tls {
    fn send(&mut self, mut data: &[u8]) -> io::Result<()> {
        while !data.is_empty() {
            // rustls takes only so much unsent at once; what it holds goes
            // out before the rest goes in.
            match self.conn.writer().write(data)? {
                0 => self.flush()?,
                n => data = &data[n..],
            }
        }
        self.flush()
    }

    fn flush(&mut self) -> io::Result<()> {
        while self.conn.wants_write() {
            self.conn.write_tls(&mut self.sock)?;
        }
        Ok(())
    }
}

fn lock(tls: &Mutex<Tls>) -> MutexGuard<'_, Tls> {
    tls.lock().unwrap_or_else(|e| e.into_inner())
}

/// The session's side: a stream of the server's PDUs, probes taken out, and
/// a way to send.
pub(crate) struct Relay {
    tls: Arc<Mutex<Tls>>,
    incoming: Receiver<io::Result<Vec<u8>>>,
    chunk: Vec<u8>,
    pos: usize,
    /// How long a read waits before `WouldBlock`, as a socket's read
    /// timeout would; None waits forever.
    timeout: Option<Duration>,
    socket: TcpStream,
    stop: Arc<AtomicBool>,
}

/// Which PDUs are probes, and where their answers go.
#[derive(Clone, Copy)]
pub(crate) struct Probes {
    pub user_channel: u16,
    pub message_channel: Option<u16>,
}

impl Probes {
    /// The response to [frame], if it is a round-trip probe.
    fn answer(&self, frame: &[u8]) -> Option<Vec<u8>> {
        let channel = self.message_channel?;
        let ctx = ironrdp_pdu::mcs::decode_send_data_indication(frame).ok()?;
        if ctx.channel_id != channel {
            return None;
        }
        // As IronRDP tells message-channel PDUs apart: by the security
        // header's flags, less the two the spec says to ignore.
        let header = BasicSecurityHeader::decode(&mut ReadCursor::new(ctx.user_data)).ok()?;
        let flags = header.flags.difference(
            BasicSecurityHeaderFlags::RESET_SEQNO | BasicSecurityHeaderFlags::IGNORE_SEQNO,
        );
        if flags != BasicSecurityHeaderFlags::AUTODETECT_REQ {
            return None;
        }
        let request = ironrdp_core::decode::<AutoDetectReqPdu>(ctx.user_data).ok()?;
        let AutoDetectRequest::RttRequest {
            sequence_number, ..
        } = request.request
        else {
            return None;
        };
        let response = AutoDetectRspPdu::new(AutoDetectResponse::RttResponse { sequence_number });
        let mut out = WriteBuf::new();
        ironrdp_pdu::mcs::encode_send_data_request(self.user_channel, channel, &response, &mut out)
            .ok()?;
        Some(out.into_inner())
    }
}

impl Relay {
    /// Takes over [stream], with [leftover] (bytes already read past the
    /// last PDU) first in line.
    pub(crate) fn start(
        stream: rustls::StreamOwned<rustls::ClientConnection, TcpStream>,
        leftover: BytesMut,
        probes: Probes,
        timeout: Option<Duration>,
    ) -> io::Result<Self> {
        let rustls::StreamOwned { mut conn, sock } = stream;
        // Anything decrypted and not yet read comes after the leftover.
        let mut pending = leftover;
        drain_plaintext(&mut conn, &mut pending)?;

        let reader = sock.try_clone()?;
        let socket = sock.try_clone()?;
        // Shared by every handle to the socket; the reader wakes this often
        // to see whether it should stop.
        reader.set_read_timeout(Some(IDLE_CHECK))?;
        let tls = Arc::new(Mutex::new(Tls { conn, sock }));
        let stop = Arc::new(AtomicBool::new(false));
        let (tx, incoming) = sync_channel(READ_AHEAD);
        {
            let tls = tls.clone();
            let stop = stop.clone();
            std::thread::Builder::new()
                .name("rdp-reader".to_owned())
                .spawn(move || {
                    if let Err(e) = read_loop(&tls, reader, &tx, pending, probes, &stop) {
                        let _ = tx.send(Err(e));
                    }
                })?;
        }
        Ok(Self {
            tls,
            incoming,
            chunk: Vec::new(),
            pos: 0,
            timeout,
            socket,
            stop,
        })
    }

    /// The connection's socket, for its round trip.
    pub(crate) fn socket(&self) -> &TcpStream {
        &self.socket
    }
}

impl Drop for Relay {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}

impl Read for Relay {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.pos >= self.chunk.len() {
            let next = match self.timeout {
                Some(t) => self.incoming.recv_timeout(t),
                None => self
                    .incoming
                    .recv()
                    .map_err(|_| RecvTimeoutError::Disconnected),
            };
            match next {
                Ok(Ok(chunk)) => {
                    self.chunk = chunk;
                    self.pos = 0;
                }
                Ok(Err(e)) => return Err(e),
                Err(RecvTimeoutError::Timeout) => {
                    return Err(io::Error::new(io::ErrorKind::WouldBlock, "no data yet"));
                }
                // The reader has stopped: the server closed the connection.
                Err(RecvTimeoutError::Disconnected) => return Ok(0),
            }
        }
        let n = buf.len().min(self.chunk.len() - self.pos);
        buf[..n].copy_from_slice(&self.chunk[self.pos..self.pos + n]);
        self.pos += n;
        Ok(n)
    }
}

impl Write for Relay {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        lock(&self.tls).send(buf)?;
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        lock(&self.tls).flush()
    }
}

/// Moves what [conn] has decrypted onto the end of [pending]. False once
/// the server has closed the connection cleanly.
fn drain_plaintext(
    conn: &mut rustls::ClientConnection,
    pending: &mut BytesMut,
) -> io::Result<bool> {
    let mut plain = [0u8; 16 * 1024];
    loop {
        match conn.reader().read(&mut plain) {
            Ok(0) => return Ok(false),
            Ok(n) => pending.extend_from_slice(&plain[..n]),
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(true),
            Err(e) => return Err(e),
        }
    }
}

/// Splits whole PDUs off the front of [pending].
fn split_pdus(
    pending: &mut BytesMut,
    out: &mut VecDeque<(ironrdp_pdu::Action, BytesMut)>,
) -> io::Result<()> {
    loop {
        match ironrdp_pdu::find_size(pending) {
            Ok(Some(info)) if pending.len() >= info.length => {
                out.push_back((info.action, pending.split_to(info.length)));
            }
            Ok(_) => return Ok(()),
            Err(e) => return Err(io::Error::new(io::ErrorKind::InvalidData, e.to_string())),
        }
    }
}

fn read_loop(
    tls: &Mutex<Tls>,
    mut sock: TcpStream,
    tx: &SyncSender<io::Result<Vec<u8>>>,
    mut pending: BytesMut,
    probes: Probes,
    stop: &AtomicBool,
) -> io::Result<()> {
    let mut cipher = vec![0u8; 64 * 1024];
    let mut pdus = VecDeque::new();
    let mut open = true;
    loop {
        split_pdus(&mut pending, &mut pdus)?;
        for (action, pdu) in pdus.drain(..) {
            if action == ironrdp_pdu::Action::X224
                && let Some(answer) = probes.answer(&pdu)
            {
                lock(tls).send(&answer)?;
                continue;
            }
            if tx.send(Ok(pdu.to_vec())).is_err() {
                return Ok(());
            }
        }
        if !open || stop.load(Ordering::Relaxed) {
            return Ok(());
        }

        // Off the lock: the session can send while this waits.
        let n = match sock.read(&mut cipher) {
            Ok(0) => return Ok(()),
            Ok(n) => n,
            Err(e)
                if matches!(
                    e.kind(),
                    io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut
                ) =>
            {
                continue;
            }
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };
        let mut tls = lock(tls);
        let mut ciphertext = &cipher[..n];
        while !ciphertext.is_empty() {
            tls.conn.read_tls(&mut ciphertext)?;
            if let Err(e) = tls.conn.process_new_packets() {
                // Sends the alert telling the server why, where it can.
                let _ = tls.flush();
                return Err(io::Error::new(io::ErrorKind::InvalidData, e));
            }
            open = drain_plaintext(&mut tls.conn, &mut pending)? && open;
        }
        // Whatever TLS itself has to say back (a key update, say).
        tls.flush()?;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn probe(sequence_number: u16, channel: u16) -> Vec<u8> {
        // Continuous detection, as krdp sends during a session.
        let request = AutoDetectReqPdu::new(AutoDetectRequest::RttRequest {
            sequence_number,
            request_type: 0x0001,
        });
        let pdu = ironrdp_pdu::mcs::SendDataIndication {
            initiator_id: 1002,
            channel_id: channel,
            user_data: ironrdp_core::encode_vec(&request).unwrap().into(),
        };
        ironrdp_core::encode_vec(&ironrdp_pdu::x224::X224(pdu)).unwrap()
    }

    #[test]
    fn a_round_trip_probe_is_answered_with_its_sequence_number() {
        let probes = Probes {
            user_channel: 1007,
            message_channel: Some(1008),
        };
        let answer = probes.answer(&probe(42, 1008)).expect("an answer");
        let ironrdp_pdu::x224::X224(request) = ironrdp_core::decode::<
            ironrdp_pdu::x224::X224<ironrdp_pdu::mcs::SendDataRequest<'_>>,
        >(&answer)
        .unwrap();
        assert_eq!(request.initiator_id, 1007);
        assert_eq!(request.channel_id, 1008);
        let response = ironrdp_core::decode::<AutoDetectRspPdu>(&request.user_data).unwrap();
        assert!(matches!(
            response.response,
            AutoDetectResponse::RttResponse {
                sequence_number: 42
            }
        ));
    }

    #[test]
    fn a_probe_on_another_channel_is_left_for_the_session() {
        let probes = Probes {
            user_channel: 1007,
            message_channel: Some(1008),
        };
        assert!(probes.answer(&probe(1, 1003)).is_none());
        let none = Probes {
            user_channel: 1007,
            message_channel: None,
        };
        assert!(none.answer(&probe(1, 1008)).is_none());
    }

    /// A server that writes [total] bytes of 1 KiB PDUs as fast as it may,
    /// counting what it got written into [written].
    fn flooding_server(
        total: usize,
        written: Arc<std::sync::atomic::AtomicUsize>,
    ) -> std::net::SocketAddr {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        std::thread::spawn(move || {
            let cert = rcgen::generate_simple_self_signed(vec!["localhost".to_owned()]).unwrap();
            let key = rustls::pki_types::PrivateKeyDer::try_from(cert.signing_key.serialize_der())
                .unwrap();
            let config = rustls::ServerConfig::builder_with_provider(Arc::new(
                rustls::crypto::aws_lc_rs::default_provider(),
            ))
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![cert.cert.der().clone()], key)
            .unwrap();
            let (sock, _) = listener.accept().unwrap();
            let conn = rustls::ServerConnection::new(Arc::new(config)).unwrap();
            let mut tls = rustls::StreamOwned::new(conn, sock);
            // TPKT: version 3, then the whole length, 1024.
            let mut pdu = vec![0u8; 1024];
            pdu[..4].copy_from_slice(&[3, 0, 4, 0]);
            while written.load(Ordering::Relaxed) < total {
                if tls.write_all(&pdu).is_err() {
                    return;
                }
                written.fetch_add(pdu.len(), Ordering::Relaxed);
            }
            let _ = tls.flush();
        });
        addr
    }

    // Without a limit the reader would take everything the server sends
    // while the session is busy: seconds of backlog and unbounded memory
    // with a server that paces itself by TCP.
    #[test]
    fn a_session_that_falls_behind_holds_the_server_back() {
        const TOTAL: usize = 64 << 20;
        let written = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let addr = flooding_server(TOTAL, written.clone());
        let tcp = TcpStream::connect(addr).unwrap();
        let (tls, _, _) = crate::tls_upgrade(tcp, "localhost".to_owned()).unwrap();
        let probes = Probes {
            user_channel: 1007,
            message_channel: None,
        };
        let mut relay = Relay::start(
            tls,
            BytesMut::new(),
            probes,
            Some(Duration::from_millis(50)),
        )
        .unwrap();

        // The session reads nothing for a while.
        std::thread::sleep(Duration::from_millis(1500));
        let ahead = written.load(Ordering::Relaxed);
        assert!(
            ahead < TOTAL / 4,
            "the server got {} MiB out with nobody reading",
            ahead >> 20
        );

        // Then catches up, and everything arrives, whole.
        let mut got = 0usize;
        let mut buf = vec![0u8; 64 * 1024];
        let started = std::time::Instant::now();
        while got < TOTAL && started.elapsed() < Duration::from_secs(60) {
            match relay.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => got += n,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
                Err(e) => panic!("read failed: {e}"),
            }
        }
        assert_eq!(got, TOTAL);
    }

    #[test]
    fn pdus_are_split_whole_and_a_partial_one_waits() {
        let one = probe(1, 1008);
        let two = probe(2, 1008);
        let mut pending = BytesMut::new();
        pending.extend_from_slice(&one);
        pending.extend_from_slice(&two[..5]);
        let mut out = VecDeque::new();
        split_pdus(&mut pending, &mut out).unwrap();
        assert_eq!(out.len(), 1);
        assert_eq!(&out[0].1[..], &one[..]);
        pending.extend_from_slice(&two[5..]);
        split_pdus(&mut pending, &mut out).unwrap();
        assert_eq!(out.len(), 2);
        assert!(pending.is_empty());
    }
}
