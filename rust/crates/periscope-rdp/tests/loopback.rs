//! End to end against a real RDP server running in this process.
//!
//! Proves three things no unit test can: that the client completes a full
//! connection sequence, that decoded pixels come out RGBA (a solid red desktop
//! must read back as red, not blue), and that pointer and keyboard input reach
//! the server as the events that were sent.

use std::net::{SocketAddr, TcpListener};
use std::num::{NonZeroU16, NonZeroUsize};
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use bytes::Bytes;
use ironrdp::server::{
    BitmapUpdate, Credentials, DesktopSize, DisplayUpdate, KeyboardEvent, MouseEvent, PixelFormat,
    RdpServer, RdpServerDisplay, RdpServerDisplayUpdates, RdpServerInputHandler, ServerResult,
    TlsIdentityCtx,
};
use periscope_core::{AuthMode, ConnectionConfig, FrameSink};
use periscope_rdp::{RdpInput, RdpUpdate, run_session};

const WIDTH: u16 = 640;
const HEIGHT: u16 = 480;
const USER: &str = "loopback";
const PASSWORD: &str = "loopback-password";

#[derive(Debug, Clone, PartialEq, Eq)]
enum Seen {
    Move(u16, u16),
    Button { pressed: bool },
    Key { code: u8, pressed: bool },
}

#[derive(Clone, Default)]
struct Recorder(Arc<Mutex<Vec<Seen>>>);

impl RdpServerInputHandler for Recorder {
    fn keyboard(&mut self, event: KeyboardEvent) {
        let seen = match event {
            KeyboardEvent::Pressed { code, .. } => Seen::Key {
                code,
                pressed: true,
            },
            KeyboardEvent::Released { code, .. } => Seen::Key {
                code,
                pressed: false,
            },
            _ => return,
        };
        self.0.lock().unwrap().push(seen);
    }

    fn mouse(&mut self, event: MouseEvent) {
        let seen = match event {
            MouseEvent::Move { x, y } => Seen::Move(x, y),
            MouseEvent::Button { pressed, .. } => Seen::Button { pressed },
            _ => return,
        };
        self.0.lock().unwrap().push(seen);
    }
}

struct RedDesktop;

struct OneFrame {
    sent: bool,
}

#[async_trait::async_trait]
impl RdpServerDisplayUpdates for OneFrame {
    async fn next_update(&mut self) -> ServerResult<Option<DisplayUpdate>> {
        if self.sent {
            // Nothing more to draw; park rather than end the stream, which
            // the server would read as the display going away.
            std::future::pending::<()>().await;
        }
        self.sent = true;

        // BgrA32 lays bytes out as B, G, R, A, so red is [0, 0, 255, 255].
        let pixel = [0u8, 0, 255, 255];
        let data: Vec<u8> = pixel
            .iter()
            .copied()
            .cycle()
            .take(usize::from(WIDTH) * usize::from(HEIGHT) * 4)
            .collect();

        Ok(Some(DisplayUpdate::Bitmap(BitmapUpdate {
            x: 0,
            y: 0,
            width: NonZeroU16::new(WIDTH).unwrap(),
            height: NonZeroU16::new(HEIGHT).unwrap(),
            format: PixelFormat::BgrA32,
            data: Bytes::from(data),
            stride: NonZeroUsize::new(usize::from(WIDTH) * 4).unwrap(),
        })))
    }
}

#[async_trait::async_trait]
impl RdpServerDisplay for RedDesktop {
    async fn size(&mut self) -> DesktopSize {
        DesktopSize {
            width: WIDTH,
            height: HEIGHT,
        }
    }

    async fn updates(&mut self) -> ServerResult<Box<dyn RdpServerDisplayUpdates>> {
        Ok(Box::new(OneFrame { sent: false }))
    }
}

/// Keeps the most recent committed framebuffer.
#[derive(Default)]
struct Capture {
    size: Mutex<(u16, u16)>,
    pixels: Mutex<Vec<u8>>,
    commits: Mutex<u32>,
}

impl FrameSink for Capture {
    fn resize(&self, width: u16, height: u16) {
        *self.size.lock().unwrap() = (width, height);
        *self.pixels.lock().unwrap() = vec![0; usize::from(width) * usize::from(height) * 4];
    }

    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]) {
        let (fw, _) = *self.size.lock().unwrap();
        let mut pixels = self.pixels.lock().unwrap();
        let row = usize::from(width) * 4;
        for r in 0..usize::from(height) {
            let dst = ((usize::from(y) + r) * usize::from(fw) + usize::from(x)) * 4;
            if let Some(target) = pixels.get_mut(dst..dst + row) {
                target.copy_from_slice(&data[r * row..(r + 1) * row]);
            }
        }
    }

    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}

    fn commit(&self) {
        *self.commits.lock().unwrap() += 1;
    }
}

impl Capture {
    fn centre_pixel(&self) -> [u8; 4] {
        let (w, h) = *self.size.lock().unwrap();
        let i = ((usize::from(h) / 2) * usize::from(w) + usize::from(w) / 2) * 4;
        let p = self.pixels.lock().unwrap();
        [p[i], p[i + 1], p[i + 2], p[i + 3]]
    }
}

fn free_port() -> u16 {
    TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port()
}

fn write_identity(dir: &std::path::Path) -> TlsIdentityCtx {
    let cert = rcgen::generate_simple_self_signed(vec!["localhost".to_owned()]).unwrap();
    let cert_path = dir.join("cert.pem");
    let key_path = dir.join("key.pem");
    std::fs::write(&cert_path, cert.cert.pem()).unwrap();
    std::fs::write(&key_path, cert.signing_key.serialize_pem()).unwrap();
    TlsIdentityCtx::init_from_paths(&cert_path, &key_path).unwrap()
}

fn wait_for(deadline: Duration, mut done: impl FnMut() -> bool) -> bool {
    let start = Instant::now();
    while start.elapsed() < deadline {
        if done() {
            return true;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    done()
}

#[test]
fn renders_red_and_delivers_input() {
    // RUST_LOG=debug shows both ends of the handshake when this fails.
    let _ = tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .with_test_writer()
        .try_init();
    let dir = std::env::temp_dir().join(format!("periscope-loopback-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let identity = write_identity(&dir);

    let port = free_port();
    let addr: SocketAddr = ([127, 0, 0, 1], port).into();
    let recorder = Recorder::default();
    let seen = recorder.0.clone();

    // The server future holds an Rc, so it runs on a thread of its own with a
    // single-threaded runtime rather than on a shared pool.
    std::thread::spawn(move || {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        tokio::task::LocalSet::new().block_on(&runtime, async move {
            let mut server = RdpServer::builder()
                .with_addr(addr)
                .with_tls(identity.make_acceptor().unwrap())
                .with_input_handler(recorder)
                .with_display_handler(RedDesktop)
                .build();
            server.set_credentials(Some(Credentials {
                username: USER.to_owned(),
                password: PASSWORD.to_owned(),
                domain: None,
            }));
            let _ = server.run().await;
        });
    });

    // Give the listener a moment to bind before dialling.
    assert!(
        wait_for(Duration::from_secs(5), || std::net::TcpStream::connect(
            addr
        )
        .is_ok()),
        "server never started listening"
    );

    let config = ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port,
        credentials: periscope_core::Credentials {
            username: USER.to_owned(),
            password: PASSWORD.to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::TlsOnly,
        desktop_size: (WIDTH, HEIGHT),
    };

    let capture = Arc::new(Capture::default());
    let sink: Arc<dyn FrameSink> = capture.clone();
    let updates = Arc::new(Mutex::new(Vec::<String>::new()));
    let log = updates.clone();
    let (tx, rx) = channel::<RdpInput>();

    let client = std::thread::spawn(move || {
        run_session(
            &config,
            sink,
            |u| log.lock().unwrap().push(format!("{u:?}")),
            rx,
        );
    });

    let first_frame = || {
        updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u == &format!("{:?}", RdpUpdate::FirstFrame))
    };
    assert!(
        wait_for(Duration::from_secs(15), first_frame),
        "no first frame; updates: {:?}",
        updates.lock().unwrap()
    );

    let centre = capture.centre_pixel();
    assert_eq!(&centre[..3], &[255, 0, 0], "expected red, got {centre:?}");

    tx.send(RdpInput::PointerMove { x: 100, y: 50 }).unwrap();
    tx.send(RdpInput::Button {
        button: 0,
        down: true,
    })
    .unwrap();
    tx.send(RdpInput::Button {
        button: 0,
        down: false,
    })
    .unwrap();
    tx.send(RdpInput::Key {
        scancode: 0x1E,
        down: true,
    })
    .unwrap();
    tx.send(RdpInput::Key {
        scancode: 0x1E,
        down: false,
    })
    .unwrap();

    let expected = [
        Seen::Move(100, 50),
        Seen::Button { pressed: true },
        Seen::Button { pressed: false },
        Seen::Key {
            code: 0x1E,
            pressed: true,
        },
        Seen::Key {
            code: 0x1E,
            pressed: false,
        },
    ];
    let all_seen = || {
        let got = seen.lock().unwrap();
        expected.iter().all(|e| got.contains(e))
    };
    assert!(
        wait_for(Duration::from_secs(5), all_seen),
        "server saw {:?}",
        seen.lock().unwrap()
    );

    // Order matters: a click has to arrive after the move that positions it.
    let got = seen.lock().unwrap().clone();
    let at = |e: &Seen| got.iter().position(|g| g == e).unwrap();
    assert!(at(&expected[0]) < at(&expected[1]));
    assert!(at(&expected[1]) < at(&expected[2]));
    assert!(at(&expected[3]) < at(&expected[4]));

    // Dropping the sender is how the UI closes a session.
    drop(tx);
    let start = Instant::now();
    while !client.is_finished() && start.elapsed() < Duration::from_secs(5) {
        std::thread::sleep(Duration::from_millis(20));
    }
    assert!(
        client.is_finished(),
        "session did not exit after the input channel closed"
    );

    let _ = std::fs::remove_dir_all(&dir);
}
