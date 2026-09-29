//! End-to-end color order check against a real VNC server.
//!
//! Run with the throwaway solid-red server from `tests/fixtures/vnc-color`:
//!
//! ```text
//! docker build -t periscope-vnc-color crates/periscope-vnc/tests/fixtures/vnc-color
//! docker run -d --rm --name periscope-vnc-color -p 5902:5900 periscope-vnc-color
//! cargo test -p periscope-vnc --test color_order -- --ignored
//! ```
//!
//! Verified to discriminate: requesting `PixelFormat::bgra()` instead of
//! `rgba()` makes the same red desktop decode as `[0, 0, 255]` and fail.
//!
//! A red/blue swap is invisible to every unit test and only shows up as a
//! wrongly tinted desktop, so this reads the actual decoded bytes instead.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use periscope_core::{AuthMode, ConnectionConfig, Credentials, FrameSink};

#[derive(Default)]
struct Capture {
    frame: Mutex<(u16, u16, Vec<u8>)>,
    commits: Mutex<u32>,
}

impl FrameSink for Capture {
    fn resize(&self, width: u16, height: u16) {
        *self.frame.lock().unwrap() =
            (width, height, vec![0; width as usize * height as usize * 4]);
    }

    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]) {
        let mut f = self.frame.lock().unwrap();
        let fb_w = f.0 as usize;
        for row in 0..height as usize {
            let src = row * width as usize * 4;
            let dst = ((y as usize + row) * fb_w + x as usize) * 4;
            let len = width as usize * 4;
            if dst + len <= f.2.len() && src + len <= data.len() {
                f.2[dst..dst + len].copy_from_slice(&data[src..src + len]);
            }
        }
    }

    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}

    fn commit(&self) {
        *self.commits.lock().unwrap() += 1;
    }
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-color docker server on 127.0.0.1:5902"]
async fn a_solid_red_desktop_decodes_as_rgba_red() {
    let sink = Arc::new(Capture::default());
    let config = ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port: 5902,
        credentials: Credentials {
            username: "vnc".to_owned(),
            password: "periscope".to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::Auto,
        desktop_size: (640, 480),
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
    };

    let (_tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let sink_dyn: Arc<dyn FrameSink> = sink.clone();

    // The session loops until the server hangs up, so bound it; a few seconds
    // is plenty for the first full framebuffer update.
    let _ = tokio::time::timeout(
        Duration::from_secs(6),
        periscope_vnc::run_session(&config, sink_dyn, |_| {}, rx, Box::new(|_| false)),
    )
    .await;

    assert!(
        *sink.commits.lock().unwrap() > 0,
        "no frame was ever committed"
    );

    let (w, h, data) = sink.frame.lock().unwrap().clone();
    assert_eq!((w, h), (640, 480), "unexpected framebuffer size");

    // Report the dominant color across a coarse grid rather than one pixel,
    // so a stray cursor or stipple cannot decide the result on its own.
    let mut counts: std::collections::HashMap<[u8; 3], u32> = Default::default();
    for gy in 1..10 {
        for gx in 1..10 {
            let (x, y) = (w as usize * gx / 10, h as usize * gy / 10);
            let i = (y * w as usize + x) * 4;
            *counts
                .entry([data[i], data[i + 1], data[i + 2]])
                .or_default() += 1;
        }
    }
    let (dominant, _) = counts.iter().max_by_key(|(_, n)| **n).unwrap();
    eprintln!("sampled colors: {counts:?}");
    let px = &dominant[..];
    assert_eq!(
        &px[..3],
        &[255, 0, 0],
        "expected RGBA red, got {px:?} (a value like [0, 0, 255] means red and blue are swapped)"
    );
}

/// Runs `sh -c` inside the fixture container with the X display set.
fn in_fixture(script: &str) -> String {
    let out = std::process::Command::new("docker")
        .args([
            "exec",
            "-e",
            "DISPLAY=:0",
            "periscope-vnc-color",
            "sh",
            "-c",
            script,
        ])
        .output()
        .expect("docker exec");
    String::from_utf8_lossy(&out.stdout).into_owned()
}

#[tokio::test(flavor = "current_thread")]
#[ignore = "needs the periscope-vnc-color docker server on 127.0.0.1:5902"]
async fn clipboard_text_travels_both_ways() {
    let config = ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port: 5902,
        credentials: Credentials {
            username: "vnc".to_owned(),
            password: "periscope".to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::Auto,
        desktop_size: (640, 480),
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
    };
    let sink: Arc<dyn FrameSink> = Arc::new(Capture::default());
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let received = Arc::new(Mutex::new(Vec::<String>::new()));
    let log = received.clone();

    let session = tokio::spawn(async move {
        periscope_vnc::run_session(
            &config,
            sink,
            move |u| {
                if let periscope_vnc::VncUpdate::Clipboard(t) = u {
                    log.lock().unwrap().push(t);
                }
            },
            rx,
            Box::new(|_| false),
        )
        .await;
    });
    tokio::time::sleep(Duration::from_secs(2)).await;

    // Client to server. RFB cut text is Latin-1, so keep to that here.
    tx.send(periscope_vnc::VncInput::Clipboard(
        "from the client".to_owned(),
    ))
    .unwrap();
    let mut on_server = String::new();
    for _ in 0..30 {
        tokio::time::sleep(Duration::from_millis(100)).await;
        // x11vnc keeps client cut text in the X cut buffer, which is what
        // X applications paste from when no selection owner answers.
        on_server = in_fixture("xprop -root CUT_BUFFER0");
        if on_server.contains("\"from the client\"") {
            break;
        }
    }
    assert!(
        on_server.contains("\"from the client\""),
        "server cut buffer: {on_server}"
    );

    // Server to client.
    // Setting the root cut buffer is what x11vnc watches for changes and
    // forwards to viewers.
    in_fixture("xprop -root -f CUT_BUFFER0 8s -set CUT_BUFFER0 'from the server'");
    let mut arrived = false;
    // x11vnc polls the selection rather than being told, so allow a while.
    for _ in 0..100 {
        tokio::time::sleep(Duration::from_millis(100)).await;
        if received
            .lock()
            .unwrap()
            .iter()
            .any(|t| t == "from the server")
        {
            arrived = true;
            break;
        }
    }
    assert!(arrived, "client received {:?}", received.lock().unwrap());

    drop(tx);
    session.abort();
}
