//! Connects to an RDP server and reports what happens, for debugging a
//! server Periscope will not talk to:
//!
//! ```text
//! PROBE_ADDR=127.0.0.1:3392 PROBE_USER=test PROBE_PASS=secret \
//!   cargo run -p periscope-rdp --example probe
//! ```
//!
//! Trusts any certificate. Set PROBE_AUTH=tls for TLS-only sign-in,
//! PROBE_KEYS=1 to type "hello" once the picture arrives, and PROBE_MOVE_BY=1
//! to put the pointer at 400,300 and then move it as a captured mouse does,
//! by 100,50 three times (a server that takes relative events ends at
//! 700,450; one that doesn't, at 10,10, where each move says it reckons).
//! PROBE_GATEWAY=host:port (with PROBE_GATEWAY_USER and _PASS) goes through
//! an RD Gateway. PROBE_SHARE=<folder> shares that folder as the remote's drive "probe".

use std::sync::Arc;
use std::time::Duration;

use periscope_core::{AuthMode, ConnectionConfig, Credentials, FrameSink, Quality};
use periscope_rdp::{RdpInput, RdpUpdate, run_session_with_audio};

/// Keeps the latest picture, for PROBE_SHOT.
#[derive(Default)]
struct Keep(std::sync::Mutex<(u16, u16, Vec<u8>)>);
impl FrameSink for Keep {
    fn resize(&self, w: u16, h: u16) {
        *self.0.lock().unwrap() = (w, h, vec![0; usize::from(w) * usize::from(h) * 4]);
    }
    fn blit(&self, x: u16, y: u16, w: u16, h: u16, data: &[u8]) {
        let mut g = self.0.lock().unwrap();
        let (fw, fh, ref mut buf) = *g;
        for row in 0..usize::from(h) {
            let ty = usize::from(y) + row;
            if ty >= usize::from(fh) {
                break;
            }
            let n = usize::from(w).min(usize::from(fw).saturating_sub(usize::from(x))) * 4;
            let src = &data[row * usize::from(w) * 4..][..n];
            let at = (ty * usize::from(fw) + usize::from(x)) * 4;
            buf[at..at + n].copy_from_slice(src);
        }
    }
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {}
}

fn main() {
    // RUST_LOG=info shows what the session decided (the relative mouse, say).
    tracing_subscriber::fmt().with_env_filter(tracing_subscriber::EnvFilter::from_default_env()).init();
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
        auth_mode: if env("PROBE_AUTH") == "tls" {
            AuthMode::TlsOnly
        } else {
            AuthMode::Auto
        },
        desktop_size: (1280, 800),
        certificate_pin: None,
        play_audio: false,
        scale_factor: None,
        quality: Quality::Auto,
        keyboard_layout: 0,
        // PROBE_SHARE=/some/folder shares it, as the remote's drive "probe".
        shared_folder: std::env::var("PROBE_SHARE").ok().map(|path| periscope_core::SharedFolder { name: "probe".into(), path }),
        microphone: false,
        hardware_decode: true,
        gateway: (!env("PROBE_GATEWAY").is_empty()).then(|| periscope_core::Gateway {
            endpoint: env("PROBE_GATEWAY"),
            username: env("PROBE_GATEWAY_USER"),
            password: env("PROBE_GATEWAY_PASS"),
        }),
        effects: Default::default(),
        monitors: Vec::new(),
    };
    let (tx, rx) = std::sync::mpsc::channel();
    let typing = env("PROBE_KEYS") == "1";
    let moving = env("PROBE_MOVE_BY") == "1";
    let sink = Arc::new(Keep::default());
    let shot = sink.clone();
    let session = std::thread::spawn(move || {
        run_session_with_audio(
            &config,
            sink,
            move |u| {
                println!("{u:?}");
                if moving && matches!(u, RdpUpdate::FirstFrame) {
                    let tx = tx.clone();
                    std::thread::spawn(move || {
                        std::thread::sleep(Duration::from_secs(2));
                        let _ = tx.send(RdpInput::PointerMove { x: 400, y: 300 });
                        for _ in 0..3 {
                            std::thread::sleep(Duration::from_millis(300));
                            let _ = tx.send(RdpInput::PointerMoveBy { dx: 100, dy: 50, at: Some((10, 10)) });
                        }
                    });
                }
                if typing && matches!(u, RdpUpdate::FirstFrame) {
                    // "hello" at a person's pace, each key a press and its
                    // release together, as Periscope sends typed text.
                    let tx = tx.clone();
                    std::thread::spawn(move || {
                        std::thread::sleep(Duration::from_secs(2));
                        for sc in [0x23u16, 0x12, 0x26, 0x26, 0x18] {
                            let _ = tx.send(RdpInput::Key {
                                scancode: sc,
                                down: true,
                            });
                            let _ = tx.send(RdpInput::Key {
                                scancode: sc,
                                down: false,
                            });
                            std::thread::sleep(Duration::from_millis(150));
                        }
                    });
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
    let path = env("PROBE_SHOT");
    if !path.is_empty() {
        let g = shot.0.lock().unwrap();
        let (w, h, ref rgba) = *g;
        let mut ppm = format!("P6\n{w} {h}\n255\n").into_bytes();
        for px in rgba.as_chunks::<4>().0 {
            ppm.extend_from_slice(&px[..3]);
        }
        std::fs::write(&path, ppm).unwrap();
        println!("saved {path}");
    }
    drop(session);
    std::process::exit(0);
}
