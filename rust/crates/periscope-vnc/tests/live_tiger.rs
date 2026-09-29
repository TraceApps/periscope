//! Live checks against the TigerVNC fixture in `tests/fixtures/vnc-tiger`:
//!
//! ```text
//! docker build -t periscope-vnc-tiger crates/periscope-vnc/tests/fixtures/vnc-tiger
//! docker run -d --rm --name periscope-vnc-tiger -p 5910:5900 periscope-vnc-tiger
//! cargo test --release -p periscope-vnc --test live_tiger -- --ignored --test-threads=1
//! ```
//!
//! Release, because the CPU check measures decoding too, and a debug build
//! decodes several times slower. `PERISCOPE_LIVE_VNC_PORT` points the
//! session check at another server (a libvncserver one, say).
//!
//! The fixture's desktop is a plasma fractal with a terminal counting in the
//! top left corner, so every decoder has detailed pixels to get right and an
//! update always follows the last.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use periscope_core::{AuthMode, ConnectionConfig, Credentials, FrameSink};
use tokio::net::TcpStream;
use vnc::{PixelFormat, VncConnector, VncEncoding, VncEvent};

const PORT: u16 = 5910;

fn port() -> u16 {
    std::env::var("PERISCOPE_LIVE_VNC_PORT")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(PORT)
}
const PASSWORD: &str = "periscope";

fn config() -> ConnectionConfig {
    ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port: port(),
        credentials: Credentials {
            username: String::new(),
            password: PASSWORD.to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::Auto,
        desktop_size: (1280, 800),
        certificate_pin: None,
        play_audio: false,
        scale_factor: None,
        quality: periscope_core::Quality::Auto,
        keyboard_layout: 0,
        shared_folder: None,
        microphone: false,
        hardware_decode: true,
        gateway: None,
        effects: Default::default(),
        monitors: Vec::new(),
    }
}

#[derive(Default)]
struct Counting {
    commits: Mutex<u32>,
    blits: Mutex<u32>,
}

impl FrameSink for Counting {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {
        *self.blits.lock().unwrap() += 1;
    }
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {
        *self.commits.lock().unwrap() += 1;
    }
}

/// CPU time this thread has used, from /proc (Linux only, like the fixture).
fn thread_cpu() -> Duration {
    let stat = std::fs::read_to_string("/proc/thread-self/stat").unwrap();
    // Fields after the command name, which is in parentheses and may hold
    // spaces; utime and stime are the 14th and 15th fields overall.
    let rest = &stat[stat.rfind(')').unwrap() + 2..];
    let fields: Vec<u64> = rest
        .split(' ')
        .skip(11)
        .take(2)
        .map(|f| f.parse().unwrap())
        .collect();
    // Clock ticks, 100 a second on every Linux Periscope runs on.
    Duration::from_millis((fields[0] + fields[1]) * 10)
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn a_session_waits_instead_of_spinning() {
    let sink = Arc::new(Counting::default());
    let sink_dyn: Arc<dyn FrameSink> = sink.clone();
    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let first_frame = Arc::new(Mutex::new(false));
    let seen = first_frame.clone();

    let before = thread_cpu();
    let _ = tokio::time::timeout(
        Duration::from_secs(8),
        periscope_vnc::run_session(
            &config(),
            sink_dyn,
            move |update| {
                if matches!(update, periscope_vnc::VncUpdate::FirstFrame) {
                    *seen.lock().unwrap() = true;
                }
            },
            rx,
            Box::new(|_| false),
        ),
    )
    .await;
    let used = thread_cpu() - before;
    let commits = *sink.commits.lock().unwrap();
    let blits = *sink.blits.lock().unwrap();
    eprintln!("8 s session: {used:?} of CPU, {commits} pictures shown, {blits} rectangles");

    assert!(*first_frame.lock().unwrap(), "no first frame");
    // The terminal ticks twice a second, so the pictures keep coming...
    if port() == PORT {
        assert!(commits >= 8, "only {commits} pictures in 8 s");
    }
    // ...but between them the session sleeps. The old loop polled without
    // waiting and used a whole core (8 s of CPU here); now it's under 0.1 s.
    assert!(used < Duration::from_millis(1000), "used {used:?} of CPU");
}

/// Connects asking for one encoding (and Raw, which is always allowed) and
/// returns the first whole picture.
async fn first_picture(encodings: &[VncEncoding]) -> (u16, u16, Vec<u8>) {
    let tcp = TcpStream::connect(("127.0.0.1", PORT)).await.unwrap();
    let mut connector = VncConnector::new(tcp)
        .set_auth_method(async { Ok(PASSWORD.to_owned()) })
        .set_pixel_format(PixelFormat::rgba());
    for &encoding in encodings {
        connector = connector.add_encoding(encoding);
    }
    let client = connector
        .add_encoding(VncEncoding::Raw)
        .build()
        .unwrap()
        .try_start()
        .await
        .unwrap()
        .finish()
        .unwrap();

    let (mut width, mut height, mut frame) = (0u16, 0u16, Vec::new());
    loop {
        let event = tokio::time::timeout(Duration::from_secs(10), client.recv_event())
            .await
            .expect("no picture in 10 s")
            .unwrap();
        match event {
            VncEvent::SetResolution(screen) => {
                (width, height) = (screen.width, screen.height);
                frame = vec![0; usize::from(width) * usize::from(height) * 4];
            }
            VncEvent::RawImage(rect, data) => {
                for row in 0..usize::from(rect.height) {
                    let len = usize::from(rect.width) * 4;
                    let src = row * len;
                    let dst = ((usize::from(rect.y) + row) * usize::from(width)
                        + usize::from(rect.x))
                        * 4;
                    frame[dst..dst + len].copy_from_slice(&data[src..src + len]);
                }
            }
            VncEvent::UpdateEnd => break,
            VncEvent::Error(e) => panic!("{encodings:?}: {e}"),
            _ => {}
        }
    }
    let _ = client.close().await;
    (width, height, frame)
}

/// Pixels that differ between two pictures, leaving out the counting
/// terminal in the corner (and the alpha byte, which servers leave unset).
fn differences(a: &(u16, u16, Vec<u8>), b: &(u16, u16, Vec<u8>)) -> usize {
    assert_eq!((a.0, a.1), (b.0, b.1));
    let width = usize::from(a.0);
    a.2.as_chunks::<4>()
        .0
        .iter()
        .zip(b.2.as_chunks::<4>().0)
        .enumerate()
        .filter(|(i, (p, q))| {
            let (x, y) = (i % width, i / width);
            !(x < 400 && y < 150) && p[..3] != q[..3]
        })
        .count()
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn every_encoding_draws_the_same_picture_as_raw() {
    let reference = first_picture(&[]).await;
    assert!(
        reference.2.as_chunks::<4>().0.iter().any(|p| p[..3] != [0, 0, 0]),
        "the reference picture is blank"
    );
    for encodings in [
        &[VncEncoding::Hextile][..],
        &[VncEncoding::Zlib],
        &[VncEncoding::Zrle],
        // Tight without a JPEG quality level stays lossless.
        &[VncEncoding::Tight, VncEncoding::compress_level(6)],
    ] {
        let picture = first_picture(encodings).await;
        let wrong = differences(&reference, &picture);
        eprintln!("{encodings:?}: {wrong} pixels differ");
        assert_eq!(wrong, 0, "{encodings:?} drew a different picture");
    }
}


/// Runs `sh -c` in the fixture with its display set.
fn in_fixture(script: &str) -> String {
    let out = std::process::Command::new("docker")
        .args(["exec", "-e", "DISPLAY=:1", "periscope-vnc-tiger", "sh", "-c", script])
        .output()
        .expect("docker exec");
    String::from_utf8_lossy(&out.stdout).into_owned() + &String::from_utf8_lossy(&out.stderr)
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn a_resolution_change_resizes_the_session() {
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let updates = Arc::new(Mutex::new(Vec::new()));
    let log = updates.clone();
    let config = config();
    let session = periscope_vnc::run_session(
        &config,
        sink,
        move |update| log.lock().unwrap().push(format!("{update:?}")),
        rx,
        Box::new(|_| false),
    );
    let change = async {
        tokio::time::sleep(Duration::from_secs(2)).await;
        eprintln!("{}", in_fixture("xrandr -s 1024x768"));
        tokio::time::sleep(Duration::from_secs(3)).await;
        eprintln!("{}", in_fixture("xrandr -s 1280x800"));
        tokio::time::sleep(Duration::from_secs(2)).await;
    };
    tokio::select! {
        _ = session => {}
        _ = change => {}
    }
    let updates = updates.lock().unwrap();
    let interesting: Vec<_> = updates
        .iter()
        .filter(|u| !u.starts_with("Stats") && !u.starts_with("Cursor"))
        .collect();
    eprintln!("{interesting:#?}");
    assert!(
        !updates.iter().any(|u| u.starts_with("Disconnected")),
        "the session ended"
    );
    assert!(updates.iter().any(|u| u.contains("Resized { width: 1024, height: 768 }")));
    assert!(updates.iter().any(|u| u.contains("Resized { width: 1280, height: 800 }")));
}

/// Signs in to a fixture started with `-e SECURITY=...` on `port` and
/// returns what the session reported, up to its first picture.
async fn sign_in(port: u16, username: &str, trust: bool) -> Vec<String> {
    sign_in_with(port, username, PASSWORD, trust).await
}

async fn sign_in_with(port: u16, username: &str, password: &str, trust: bool) -> Vec<String> {
    let mut config = config();
    config.port = port;
    config.credentials.username = username.to_owned();
    config.credentials.password = password.to_owned();
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let updates = Arc::new(Mutex::new(Vec::new()));
    let log = updates.clone();
    let asked = Arc::new(Mutex::new(Vec::new()));
    let asked_log = asked.clone();
    let _ = tokio::time::timeout(
        Duration::from_secs(6),
        periscope_vnc::run_session(
            &config,
            sink,
            move |update| log.lock().unwrap().push(format!("{update:?}")),
            rx,
            Box::new(move |certificate| {
                asked_log.lock().unwrap().push(certificate.subject.clone());
                trust
            }),
        ),
    )
    .await;
    let mut updates = updates.lock().unwrap().clone();
    updates.retain(|u| !u.starts_with("Stats") && !u.starts_with("Cursor"));
    for subject in asked.lock().unwrap().iter() {
        updates.push(format!("asked about {subject}"));
    }
    eprintln!("{port}: {updates:#?}");
    updates
}

/// The TLS fixtures:
///
/// ```text
/// docker run -d --rm --name periscope-vnc-tls -e SECURITY=TLSVnc -p 5911:5900 periscope-vnc-tiger
/// docker run -d --rm --name periscope-vnc-x509 -e SECURITY=X509Vnc -p 5912:5900 periscope-vnc-tiger
/// docker run -d --rm --name periscope-vnc-plain -e SECURITY=X509Plain -p 5913:5900 periscope-vnc-tiger
/// ```
#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the TLSVnc fixture on 127.0.0.1:5911"]
async fn anonymous_tls_encrypts_the_session() {
    let updates = sign_in(5911, "", false).await;
    assert!(updates.iter().any(|u| u == "Security { encrypted: true, verified: false }"));
    assert!(updates.iter().any(|u| u == "FirstFrame"), "no picture over TLS");
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the X509Vnc fixture on 127.0.0.1:5912"]
async fn a_certificate_is_asked_about_and_can_be_declined() {
    let declined = sign_in(5912, "", false).await;
    assert!(declined.iter().any(|u| u == "asked about CN=periscope-test"));
    assert!(declined.iter().any(|u| u == "Error(\"certificate not trusted\")"));
    assert!(!declined.iter().any(|u| u == "FirstFrame"));

    let trusted = sign_in(5912, "", true).await;
    assert!(trusted.iter().any(|u| u == "Security { encrypted: true, verified: true }"));
    assert!(trusted.iter().any(|u| u == "FirstFrame"));
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the X509Plain fixture on 127.0.0.1:5913"]
async fn an_account_signs_in_over_tls() {
    let updates = sign_in(5913, "periscope", true).await;
    assert!(updates.iter().any(|u| u == "FirstFrame"), "account sign-in failed");
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn the_desktop_can_be_asked_to_match_a_window() {
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let updates = Arc::new(Mutex::new(Vec::new()));
    let log = updates.clone();
    let config = config();
    let session = periscope_vnc::run_session(
        &config,
        sink,
        move |update| log.lock().unwrap().push(format!("{update:?}")),
        rx,
        Box::new(|_| false),
    );
    let ask = async {
        tokio::time::sleep(Duration::from_secs(2)).await;
        // Two quick ones: the second waits for the first, then goes.
        tx.send(periscope_vnc::VncInput::Resize { width: 1000, height: 700 }).unwrap();
        tx.send(periscope_vnc::VncInput::Resize { width: 1100, height: 720 }).unwrap();
        tokio::time::sleep(Duration::from_secs(3)).await;
        // Back as it was, for the other tests.
        tx.send(periscope_vnc::VncInput::Resize { width: 1280, height: 800 }).unwrap();
        tokio::time::sleep(Duration::from_secs(2)).await;
    };
    tokio::select! {
        _ = session => {}
        _ = ask => {}
    }
    let updates = updates.lock().unwrap();
    let resized: Vec<_> = updates.iter().filter(|u| u.starts_with("Resized")).collect();
    eprintln!("{resized:#?}");
    assert!(!updates.iter().any(|u| u.starts_with("Disconnected")));
    assert_eq!(
        resized.last().map(|s| s.as_str()),
        Some("Resized { width: 1280, height: 800 }")
    );
    assert!(resized.iter().any(|u| u.contains("1100, height: 720")));
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn clipboard_text_in_any_language_travels_both_ways() {
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let received = Arc::new(Mutex::new(Vec::<String>::new()));
    let log = received.clone();
    let config = config();
    let session = periscope_vnc::run_session(
        &config,
        sink,
        move |update| {
            if let periscope_vnc::VncUpdate::Clipboard(text) = update {
                log.lock().unwrap().push(text);
            }
        },
        rx,
        Box::new(|_| false),
    );
    let exchange = async {
        tokio::time::sleep(Duration::from_secs(2)).await;
        // This device to the server.
        tx.send(periscope_vnc::VncInput::Clipboard(
            "na\u{ef}ve \u{2713} \u{65e5}\u{672c}\nsecond line".to_owned(),
        ))
        .unwrap();
        tokio::time::sleep(Duration::from_secs(2)).await;
        // Off this thread: reading it makes the server ask the session for
        // the text, and the session runs here.
        let there = tokio::task::spawn_blocking(|| in_fixture("xclip -o -selection clipboard"))
            .await
            .unwrap();
        // The server to this device.
        // xclip stays behind to hold the selection; with its output left
        // open, docker exec would wait for it forever.
        tokio::task::spawn_blocking(|| {
            in_fixture(
                "printf 'caf\\303\\251 \\342\\234\\223' | xclip -selection clipboard >/dev/null 2>&1",
            )
        })
        .await
        .unwrap();
        tokio::time::sleep(Duration::from_secs(2)).await;
        there
    };
    let there = tokio::select! {
        _ = session => String::new(),
        there = exchange => there,
    };
    let received = received.lock().unwrap();
    eprintln!("on the server: {there:?}\nreceived: {received:?}");
    assert_eq!(there, "na\u{ef}ve \u{2713} \u{65e5}\u{672c}\nsecond line");
    assert!(received.iter().any(|t| t == "caf\u{e9} \u{2713}"));
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn the_server_takes_keys_by_position() {
    // The server confirms QEMU key events with an empty rectangle...
    let tcp = TcpStream::connect(("127.0.0.1", PORT)).await.unwrap();
    let client = VncConnector::new(tcp)
        .set_auth_method(async { Ok(PASSWORD.to_owned()) })
        .set_pixel_format(PixelFormat::rgba())
        .add_encoding(VncEncoding::Raw)
        .add_encoding(VncEncoding::QemuExtendedKeyEventPseudo)
        .build()
        .unwrap()
        .try_start()
        .await
        .unwrap()
        .finish()
        .unwrap();
    let mut confirmed = false;
    while let Ok(Ok(event)) =
        tokio::time::timeout(Duration::from_secs(3), client.recv_event()).await
    {
        if matches!(event, VncEvent::Supports(VncEncoding::QemuExtendedKeyEventPseudo)) {
            confirmed = true;
            break;
        }
    }
    assert!(confirmed, "TigerVNC didn't confirm QEMU key events");
    // ...and takes one (Shift+A by scancode) without dropping the session.
    for (keysym, keycode, down) in [
        (0xFFE1, 0x2A, true),
        (0x41, 0x1E, true),
        (0x41, 0x1E, false),
        (0xFFE1, 0x2A, false),
    ] {
        client
            .input(vnc::X11Event::QemuKeyEvent {
                keysym,
                keycode,
                down,
            })
            .await
            .unwrap();
    }
    client.input(vnc::X11Event::Refresh).await.unwrap();
    let still_there = tokio::time::timeout(Duration::from_secs(3), async {
        loop {
            match client.recv_event().await {
                Ok(VncEvent::UpdateEnd) => return true,
                Ok(VncEvent::Error(_)) | Err(_) => return false,
                Ok(_) => {}
            }
        }
    })
    .await
    .unwrap_or(false);
    assert!(still_there, "the server hung up after a QEMU key event");
    let _ = client.close().await;
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn a_desktop_of_two_monitors_offers_each() {
    use vnc::{DesktopLayout, ScreenLayout};
    // Make the fixture's desktop two monitors side by side, as a TigerVNC
    // viewer spanning two screens would.
    let set = async |layout: DesktopLayout| {
        let tcp = TcpStream::connect(("127.0.0.1", PORT)).await.unwrap();
        let client = VncConnector::new(tcp)
            .set_auth_method(async { Ok(PASSWORD.to_owned()) })
            .set_pixel_format(PixelFormat::rgba())
            .add_encoding(VncEncoding::Raw)
            .add_encoding(VncEncoding::ExtendedDesktopSizePseudo)
            .build()
            .unwrap()
            .try_start()
            .await
            .unwrap()
            .finish()
            .unwrap();
        let drain = client.clone();
        let events = tokio::spawn(async move { while drain.recv_event().await.is_ok() {} });
        tokio::time::sleep(Duration::from_millis(500)).await;
        let result = client.set_desktop_layout(layout).await;
        // The drain waits holding the client, which close needs.
        events.abort();
        let _ = events.await;
        let _ = client.close().await;
        result
    };
    let screen = |id, x| ScreenLayout {
        id,
        x,
        y: 0,
        width: 1280,
        height: 800,
        flags: 0,
    };
    let two = set(DesktopLayout {
        width: 2560,
        height: 800,
        screens: vec![screen(1, 0), screen(2, 1280)],
    })
    .await;
    eprintln!("two screens: {two:?}");

    let updates = Arc::new(Mutex::new(Vec::new()));
    let log = updates.clone();
    let config = config();
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let _ = tokio::time::timeout(
        Duration::from_secs(3),
        periscope_vnc::run_session(
            &config,
            sink,
            move |update| log.lock().unwrap().push(format!("{update:?}")),
            rx,
            Box::new(|_| false),
        ),
    )
    .await;

    // Back to one, for the other tests.
    let one = set(DesktopLayout {
        width: 1280,
        height: 800,
        screens: vec![screen(1, 0)],
    })
    .await;
    eprintln!("one screen: {one:?}");

    let updates = updates.lock().unwrap();
    let monitors: Vec<_> = updates.iter().filter(|u| u.starts_with("Monitors")).collect();
    eprintln!("{monitors:?}");
    assert_eq!(
        monitors.first().map(|s| s.as_str()),
        Some("Monitors([(0, 0, 1280, 800), (1280, 0, 1280, 800)])")
    );
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn continuous_updates_arrive_unasked_while_fences_are_answered() {
    let tcp = TcpStream::connect(("127.0.0.1", PORT)).await.unwrap();
    let client = VncConnector::new(tcp)
        .set_auth_method(async { Ok(PASSWORD.to_owned()) })
        .set_pixel_format(PixelFormat::rgba())
        .add_encoding(VncEncoding::Raw)
        .add_encoding(VncEncoding::ContinuousUpdatesPseudo)
        .add_encoding(VncEncoding::FencePseudo)
        .build()
        .unwrap()
        .try_start()
        .await
        .unwrap()
        .finish()
        .unwrap();
    let (mut updates, mut fences, mut on) = (0, 0, false);
    let started = std::time::Instant::now();
    while started.elapsed() < Duration::from_secs(6) {
        let Ok(Ok(event)) =
            tokio::time::timeout(Duration::from_secs(1), client.recv_event()).await
        else {
            continue;
        };
        match event {
            VncEvent::EndOfContinuousUpdates => {
                on = true;
                client.input(vnc::X11Event::ContinuousUpdates(true)).await.unwrap();
            }
            VncEvent::Fence { flags, payload } if flags & (1 << 31) != 0 => {
                fences += 1;
                client
                    .input(vnc::X11Event::Fence {
                        flags: flags & 0b111,
                        payload,
                    })
                    .await
                    .unwrap();
            }
            // Never asked for: no Refresh is sent anywhere in this test.
            VncEvent::UpdateEnd if on => updates += 1,
            _ => {}
        }
    }
    let _ = client.close().await;
    eprintln!("{updates} updates unasked, {fences} fences answered");
    assert!(on, "the server didn't offer continuous updates");
    // The terminal ticks twice a second for about six seconds.
    assert!(updates >= 8, "only {updates} updates came unasked");
}

/// The RSA-AES fixtures:
///
/// ```text
/// docker run -d --rm --name periscope-vnc-ra2 -e SECURITY=RA2 -p 5914:5900 periscope-vnc-tiger
/// docker run -d --rm --name periscope-vnc-ra2-256 -e SECURITY=RA2_256 -p 5915:5900 periscope-vnc-tiger
/// docker run -d --rm --name periscope-vnc-ra2ne -e SECURITY=RA2ne -p 5916:5900 periscope-vnc-tiger
/// ```
#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the RSA-AES fixtures on 127.0.0.1:5914 to 5916"]
async fn rsa_aes_signs_in_with_the_key_asked_about() {
    let declined = sign_in(5914, "", false).await;
    assert!(declined.iter().any(|u| u.starts_with("asked about RSA key")));
    assert!(declined.iter().any(|u| u == "Error(\"certificate not trusted\")"));

    // TigerVNC keeps only the first 8 characters of a VNC password, and
    // RSA-AES compares the whole one with those (its own viewer fails
    // here). The session tries once more with the first 8, and doesn't ask
    // about the key again.
    let password = PASSWORD;
    assert!(password.len() > 8);
    for port in [5914, 5915] {
        let updates = sign_in_with(port, "", password, true).await;
        assert_eq!(
            updates.iter().filter(|u| u.starts_with("asked about")).count(),
            1,
            "{port}: {updates:?}"
        );
        assert!(
            updates.iter().any(|u| u == "Security { encrypted: true, verified: true }"),
            "{port}: {updates:?}"
        );
        assert!(updates.iter().any(|u| u == "FirstFrame"), "{port}: no picture");
    }
    // Only the sign-in encrypted.
    let updates = sign_in_with(5916, "", password, true).await;
    assert!(updates.iter().any(|u| u == "Security { encrypted: false, verified: false }"));
    assert!(updates.iter().any(|u| u == "FirstFrame"));
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-tiger docker server on 127.0.0.1:5910"]
async fn the_desktop_name_comes_through() {
    let sink: Arc<dyn FrameSink> = Arc::new(Counting::default());
    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let names = Arc::new(Mutex::new(Vec::new()));
    let n = names.clone();
    let config = config();
    let _ = tokio::time::timeout(
        Duration::from_secs(3),
        periscope_vnc::run_session(
            &config,
            sink,
            move |update| {
                if let periscope_vnc::VncUpdate::DesktopName(name) = update {
                    n.lock().unwrap().push(name);
                }
            },
            rx,
            Box::new(|_| false),
        ),
    )
    .await;
    // TigerVNC names it after the user and host, "root@<container>".
    let names = names.lock().unwrap();
    assert!(names.iter().any(|n| n.starts_with("root@")), "{names:?}");
}
