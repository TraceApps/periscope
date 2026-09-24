//! Connects to an RDP server and reports what happens, for debugging a
//! server Periscope will not talk to:
//!
//! ```text
//! PROBE_ADDR=127.0.0.1:3392 PROBE_USER=test PROBE_PASS=secret \
//!   cargo run -p periscope-rdp --example probe
//! ```
//!
//! Trusts any certificate. Set PROBE_AUTH=tls for TLS-only sign-in, and
//! PROBE_KEYS=1 to type "hello" once the picture arrives.

use std::sync::Arc;
use std::time::Duration;

use periscope_core::{AuthMode, ConnectionConfig, Credentials, FrameSink, Quality};
use periscope_rdp::{RdpInput, RdpUpdate, run_session_with_audio};

struct Null;
impl FrameSink for Null {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {}
}

fn main() {
    let env = |k: &str| std::env::var(k).unwrap_or_default();
    let addr = env("PROBE_ADDR");
    let (host, port) = addr.rsplit_once(':').expect("PROBE_ADDR=host:port");
    let config = ConnectionConfig {
        host: host.to_owned(),
        port: port.parse().unwrap(),
        credentials: Credentials {
            username: env("PROBE_USER"),
            password: env("PROBE_PASS"),
            domain: None,
        },
        auth_mode: if env("PROBE_AUTH") == "tls" { AuthMode::TlsOnly } else { AuthMode::Auto },
        desktop_size: (1280, 800),
        certificate_pin: None,
        play_audio: false,
        scale_factor: None,
        quality: Quality::Auto,
    };
    let (tx, rx) = std::sync::mpsc::channel();
    let typing = env("PROBE_KEYS") == "1";
    let session = std::thread::spawn(move || {
        run_session_with_audio(
            &config,
            Arc::new(Null),
            move |u| {
                println!("{u:?}");
                if typing && matches!(u, RdpUpdate::FirstFrame) {
                    for sc in [0x23u16, 0x12, 0x26, 0x26, 0x18] {
                        let _ = tx.send(RdpInput::Key { scancode: sc, down: true });
                        let _ = tx.send(RdpInput::Key { scancode: sc, down: false });
                    }
                }
            },
            |c| {
                println!("certificate {} {}", c.subject, c.sha256);
                true
            },
            rx,
            None,
        );
    });
    std::thread::sleep(Duration::from_secs(12));
    drop(session);
    std::process::exit(0);
}
