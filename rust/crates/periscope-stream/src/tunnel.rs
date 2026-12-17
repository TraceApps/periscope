//! The relay over a WebSocket, for an end whose UDP doesn't get through
//! (a network that lets only web traffic out, a server behind a Cloudflare
//! Tunnel): the same packets a [crate::peer::Peer] would send the relay over
//! UDP, one to a binary message, to the server's /api/relay (the server's
//! relay.rs), and what comes back handed to the peer as if it had come from
//! the relay's UDP address. str0m never knows: to it, the relay is a peer at
//! an address, whichever way its packets go.

use std::collections::VecDeque;
use std::io::ErrorKind;
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, SyncSender, TryRecvError, sync_channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use tungstenite::Message;

use crate::peer::Waker;

/// How long reaching the server may take.
const CONNECT_WITHIN: Duration = Duration::from_secs(8);

/// How long the tunnel's thread waits for a packet from the server before
/// looking for ones to send: what a packet going out may wait.
const POLL: Duration = Duration::from_millis(2);

/// A WebSocket to the relay, on its own thread while this lives.
pub struct Tunnel {
    out: SyncSender<Vec<u8>>,
    inbox: Arc<Mutex<VecDeque<Vec<u8>>>>,
    /// Something came back through it: it works.
    proven: Arc<AtomicBool>,
}

impl Tunnel {
    /// Opens one to [url] (ws:// or wss://, the server's /api/relay),
    /// sending [first] once it's open (an agent's hello) and ringing [wake]
    /// whenever packets arrive. One that can't be opened (an older server,
    /// one out of reach) just never proves itself.
    pub fn open(url: String, first: Option<Vec<u8>>, wake: Waker) -> Self {
        // A second or so of a picture, then packets are dropped, as over UDP.
        let (out, rx) = sync_channel(1024);
        let inbox: Arc<Mutex<VecDeque<Vec<u8>>>> = Arc::default();
        let proven = Arc::new(AtomicBool::new(false));
        let (i, p) = (inbox.clone(), proven.clone());
        let _ = std::thread::Builder::new().name("relay tunnel".into()).spawn(move || {
            if let Err(e) = run(&url, first, &rx, &i, &p, &wake) {
                tracing::debug!("relay tunnel to {url}: {e:#}");
            }
        });
        Self { out, inbox, proven }
    }

    /// Sends [packet] to the relay; one it has no room for is lost.
    pub fn send(&self, packet: &[u8]) {
        let _ = self.out.try_send(packet.to_vec());
    }

    /// Whether anything has come back through it.
    pub fn proven(&self) -> bool {
        self.proven.load(Ordering::Acquire)
    }

    /// What has arrived since last asked.
    pub fn take(&self) -> Vec<Vec<u8>> {
        self.inbox.lock().unwrap().drain(..).collect()
    }
}

fn run(
    url: &str,
    first: Option<Vec<u8>>,
    rx: &Receiver<Vec<u8>>,
    inbox: &Mutex<VecDeque<Vec<u8>>>,
    proven: &AtomicBool,
    wake: &Waker,
) -> anyhow::Result<()> {
    let parsed = url::Url::parse(url)?;
    let host = parsed.host_str().ok_or_else(|| anyhow::anyhow!("no host"))?.to_owned();
    let port = parsed.port_or_known_default().ok_or_else(|| anyhow::anyhow!("no port"))?;
    let addr = (host.as_str(), port).to_socket_addrs()?.next().ok_or_else(|| anyhow::anyhow!("{host} not found"))?;
    let tcp = TcpStream::connect_timeout(&addr, CONNECT_WITHIN)?;
    let _ = tcp.set_nodelay(true);
    tcp.set_read_timeout(Some(CONNECT_WITHIN))?;
    let raw = tcp.try_clone()?;
    let (mut ws, _) = tungstenite::client_tls_with_config(url, tcp, None, Some(connector(parsed.scheme() == "wss")))
        .map_err(|e| anyhow::anyhow!("{e}"))?;
    raw.set_read_timeout(Some(POLL))?;
    if let Some(first) = first {
        ws.send(Message::Binary(first.into()))?;
    }
    loop {
        let mut wrote = false;
        loop {
            match rx.try_recv() {
                Ok(packet) => {
                    ws.write(Message::Binary(packet.into()))?;
                    wrote = true;
                }
                Err(TryRecvError::Empty) => break,
                // The peer is gone: so is the tunnel.
                Err(TryRecvError::Disconnected) => return Ok(()),
            }
        }
        if wrote {
            ws.flush()?;
        }
        match ws.read() {
            Ok(Message::Binary(packet)) => {
                inbox.lock().unwrap().push_back(packet.to_vec());
                proven.store(true, Ordering::Release);
                wake.wake();
            }
            Ok(Message::Close(_)) => return Ok(()),
            Ok(_) => {}
            Err(tungstenite::Error::Io(e)) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                // A ping's answer, queued by the read, goes out now.
                let _ = ws.flush();
            }
            Err(e) => return Err(e.into()),
        }
    }
}

/// The TLS to the relay's WebSocket, or none for a plain one (ws://, tests).
/// A provider is named outright (aws-lc-rs, for the post-quantum key
/// exchange X25519MLKEM768): rustls's implicit builder panics in a process
/// that links both aws-lc-rs and ring (the app does) with no default
/// installed.
fn connector(secure: bool) -> tungstenite::Connector {
    use std::sync::{Arc, OnceLock};
    if !secure {
        return tungstenite::Connector::Plain;
    }
    static CONFIG: OnceLock<Arc<rustls::ClientConfig>> = OnceLock::new();
    let config = CONFIG.get_or_init(|| {
        let mut roots = rustls::RootCertStore::empty();
        roots.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
        Arc::new(
            rustls::ClientConfig::builder_with_provider(Arc::new(rustls::crypto::aws_lc_rs::default_provider()))
                .with_safe_default_protocol_versions()
                .expect("aws-lc-rs supports the default TLS versions")
                .with_root_certificates(roots)
                .with_no_client_auth(),
        )
    });
    tungstenite::Connector::Rustls(config.clone())
}

/// The server's relay WebSocket for its address [base] (http(s)://host,
/// what the agent joined or the viewer reached it at).
pub fn url_for(base: &str) -> Option<String> {
    let base = base.trim_end_matches('/');
    let rest = base.strip_prefix("https://").map(|r| format!("wss://{r}")).or_else(|| base.strip_prefix("http://").map(|r| format!("ws://{r}")))?;
    Some(format!("{rest}/api/relay"))
}

/// The relay tunnel the server named in its answer ([crate::peer]'s
/// viewer finds the relay this way): its URL, from the line the server
/// adds ("a=x-periscope-relay:wss://..."), and the preferred relay
/// address (the candidate it names "psrelay").
pub fn named_in(answer: &str) -> Option<(String, std::net::SocketAddr)> {
    let url = answer.lines().find_map(|l| l.trim().strip_prefix("a=x-periscope-relay:"))?.trim().to_owned();
    let addr = answer.lines().find_map(|l| {
        let mut f = l.trim().strip_prefix("a=candidate:psrelay ")?.split_whitespace();
        // component, transport, priority, address, port
        let (_, _, _, ip, port) = (f.next()?, f.next()?, f.next()?, f.next()?, f.next()?);
        format!("{ip}:{port}").parse().ok().or_else(|| format!("[{ip}]:{port}").parse().ok())
    })?;
    Some((url, addr))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_secure_connector_builds_without_a_process_default_provider() {
        // What panicked before the fix: in a build that also links aws-lc-rs
        // (the app's), rustls's implicit builder needs an installed default.
        // builder_with_provider(aws-lc-rs) doesn't, so this never panics.
        let tungstenite::Connector::Rustls(config) = connector(true) else { panic!("not TLS") };
        assert!(matches!(connector(false), tungstenite::Connector::Plain));
        // Post-quantum first, as rustls prefers it (ring had none).
        assert_eq!(config.crypto_provider().kx_groups[0].name(), rustls::NamedGroup::X25519MLKEM768);
    }

    // Live, on purpose only: the TLS handshake to a relay at
    // PERISCOPE_TLS_PROBE (wss://127.0.0.1:port/ in front of `openssl
    // s_server -trace`, whose log shows the key exchange used). A test
    // certificate isn't trusted, so this ends at the certificate check.
    #[test]
    #[ignore]
    fn reaches_a_tls_relay() {
        let url = std::env::var("PERISCOPE_TLS_PROBE").expect("PERISCOPE_TLS_PROBE=wss://127.0.0.1:port/");
        // As run() opens it: the same connector over a plain TCP connection.
        let parsed = url::Url::parse(&url).unwrap();
        let tcp = TcpStream::connect((parsed.host_str().unwrap(), parsed.port().unwrap())).unwrap();
        let err = tungstenite::client_tls_with_config(url.as_str(), tcp, None, Some(connector(true))).unwrap_err();
        eprintln!("tunnel TLS ended: {err}");
        assert!(err.to_string().contains("certificate"), "{err}");
    }

    #[test]
    fn the_relay_websocket_is_beside_the_server() {
        assert_eq!(url_for("https://periscope.example.com/").as_deref(), Some("wss://periscope.example.com/api/relay"));
        assert_eq!(url_for("http://192.0.2.4:28740").as_deref(), Some("ws://192.0.2.4:28740/api/relay"));
        assert_eq!(url_for("ftp://x"), None);
    }

    #[test]
    fn an_answer_names_its_relay() {
        let answer = "v=0\r\na=x-periscope-relay:wss://periscope.example.com/api/relay\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\n\
            a=candidate:1 1 udp 2130706431 192.0.2.7 5000 typ host\r\n\
            a=candidate:psrelay 1 udp 2 203.0.113.1 28740 typ host\r\n\
            a=candidate:psrelay1 1 udp 1 192.0.2.4 28740 typ host\r\n";
        assert_eq!(
            named_in(answer),
            Some(("wss://periscope.example.com/api/relay".to_owned(), "203.0.113.1:28740".parse().unwrap()))
        );
        assert_eq!(named_in("v=0\r\na=candidate:psrelay 1 udp 1 203.0.113.1 28740 typ host\r\n"), None);
    }
}
