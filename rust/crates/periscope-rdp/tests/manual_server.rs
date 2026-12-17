//! A throwaway RDP server for watching what a client really sends, from a
//! phone or the Android emulator (which reaches this machine by its host alias):
//!
//! ```text
//! cargo test -p periscope-rdp --test manual_server -- --ignored --nocapture
//! ```
//!
//! Listens on 0.0.0.0:3391 for ten minutes with a plain desktop, accepts
//! any credentials, and prints every keyboard event with the time since the
//! last one, so stuck or out-of-order keys are plain to see. Also prints
//! the size the client asks for at connect and on every resize (a phone
//! rotating, a foldable unfolding).

use std::num::{NonZeroU16, NonZeroUsize};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use bytes::Bytes;
use ironrdp::displaycontrol::pdu::DisplayControlMonitorLayout;
use ironrdp::server::{
    BitmapUpdate, DesktopSize, DisplayUpdate, KeyboardEvent, MouseEvent, PixelFormat, RdpServer,
    RdpServerDisplay, RdpServerDisplayUpdates, RdpServerInputHandler, ServerResult, TlsIdentityCtx,
};

static LAST: Mutex<Option<Instant>> = Mutex::new(None);

struct Printer;

impl RdpServerInputHandler for Printer {
    fn keyboard(&mut self, event: KeyboardEvent) {
        let now = Instant::now();
        let gap = LAST
            .lock()
            .unwrap()
            .replace(now)
            .map_or(0, |t| now.duration_since(t).as_millis());
        eprintln!("KEY +{gap:>5}ms {event:?}");
    }

    fn mouse(&mut self, event: MouseEvent) {
        // Moves would drown everything else out.
        if !matches!(event, MouseEvent::Move { .. } | MouseEvent::RelMove { .. }) {
            eprintln!("MOUSE {event:?}");
        }
    }
}

struct Plain;

struct Once(bool);

#[async_trait::async_trait]
impl RdpServerDisplayUpdates for Once {
    async fn next_update(&mut self) -> ServerResult<Option<DisplayUpdate>> {
        if self.0 {
            std::future::pending::<()>().await;
        }
        self.0 = true;
        let (w, h) = (800u16, 600u16);
        let data: Vec<u8> = [90u8, 60, 30, 255]
            .iter()
            .copied()
            .cycle()
            .take(usize::from(w) * usize::from(h) * 4)
            .collect();
        Ok(Some(DisplayUpdate::Bitmap(BitmapUpdate {
            x: 0,
            y: 0,
            width: NonZeroU16::new(w).unwrap(),
            height: NonZeroU16::new(h).unwrap(),
            format: PixelFormat::BgrA32,
            data: Bytes::from(data),
            stride: NonZeroUsize::new(usize::from(w) * 4).unwrap(),
        })))
    }
}

#[async_trait::async_trait]
impl RdpServerDisplay for Plain {
    async fn size(&mut self) -> DesktopSize {
        DesktopSize {
            width: 800,
            height: 600,
        }
    }

    async fn updates(&mut self, _ctx: ironrdp_server::DisplayContext) -> ServerResult<Box<dyn RdpServerDisplayUpdates>> {
        Ok(Box::new(Once(false)))
    }

    async fn request_initial_size(&mut self, client_size: DesktopSize) -> DesktopSize {
        eprintln!("SIZE initial {}x{}", client_size.width, client_size.height);
        self.size().await
    }

    fn request_layout(&mut self, layout: DisplayControlMonitorLayout) {
        for m in layout.monitors() {
            let (w, h) = m.dimensions();
            eprintln!("SIZE resize {w}x{h}");
        }
    }
}

#[test]
#[ignore = "manual: serves on 0.0.0.0:3391 for ten minutes"]
fn serve_and_print_keys() {
    let dir = std::env::temp_dir().join("periscope-manual-server");
    std::fs::create_dir_all(&dir).unwrap();
    let cert = rcgen::generate_simple_self_signed(vec!["localhost".to_owned()]).unwrap();
    std::fs::write(dir.join("cert.pem"), cert.cert.pem()).unwrap();
    std::fs::write(dir.join("key.pem"), cert.signing_key.serialize_pem()).unwrap();
    // IronRDP's server builds its TLS from the process's default crypto
    // provider; with the whole workspace built, rustls has two (aws-lc-rs
    // and ring) and won't guess, so the test names one.
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    let identity =
        TlsIdentityCtx::init_from_paths(&dir.join("cert.pem"), &dir.join("key.pem")).unwrap();

    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    runtime.block_on(tokio::task::LocalSet::new().run_until(async move {
        let serve = async {
            loop {
                let mut server = RdpServer::builder()
                    .with_addr("0.0.0.0:3391".parse::<std::net::SocketAddr>().unwrap())
                    .with_tls(identity.make_acceptor().unwrap())
                    .with_input_handler(Printer)
                    .with_display_handler(Plain)
                    .build();
                eprintln!("listening on 0.0.0.0:3391");
                let _ = server.run().await;
            }
        };
        let _ = tokio::time::timeout(Duration::from_secs(600), serve).await;
    }));
}
