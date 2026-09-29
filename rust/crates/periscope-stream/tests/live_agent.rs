//! Against a running agent: `AGENT=host:port cargo test -p periscope-stream
//! --test live_agent -- --ignored --nocapture`.

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};

use periscope_core::{AuthMode, ConnectionConfig, Credentials, Effects, FrameSink, Quality};
use periscope_stream::{StreamUpdate, run_session};

struct Count(AtomicUsize, std::sync::Mutex<(u16, u16, Vec<u8>)>);

impl FrameSink for Count {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, w: u16, h: u16, data: &[u8]) {
        // The last whole picture, for DUMP.
        *self.1.lock().unwrap() = (w, h, data.to_vec());
    }
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {
        self.0.fetch_add(1, Ordering::Relaxed);
    }
}

#[test]
#[ignore]
fn connects_to_a_running_agent() {
    let target = std::env::var("AGENT").unwrap_or_else(|_| "127.0.0.1:8740".into());
    let (host, port) = target.rsplit_once(':').unwrap();
    let config = ConnectionConfig {
        host: host.into(),
        port: port.parse().unwrap(),
        credentials: Credentials {
            username: String::new(),
            password: String::new(),
            domain: None,
        },
        auth_mode: AuthMode::Auto,
        desktop_size: (1920, 1080),
        certificate_pin: None,
        play_audio: false,
        scale_factor: None,
        quality: Quality::default(),
        keyboard_layout: 0,
        shared_folder: None,
        microphone: false,
        hardware_decode: false,
        gateway: None,
        effects: Effects::default(),
        monitors: Vec::new(),
    };
    let frames = Arc::new(Count(AtomicUsize::new(0), Default::default()));
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let (control_tx, control_rx) = tokio::sync::mpsc::unbounded_channel();
    // Monitor 1 after a couple of seconds, then all of them again.
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_secs(2));
        println!("-> monitor 1");
        let _ = control_tx.send(periscope_stream::Control::ShowMonitor(Some(0)));
        std::thread::sleep(std::time::Duration::from_secs(2));
        println!("-> all monitors");
        let _ = control_tx.send(periscope_stream::Control::ShowMonitor(None));
    });
    // Ends the session after a few seconds by closing the input.
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_secs(6));
        drop(tx);
    });
    run_session(
        &config,
        frames.clone(),
        |u: StreamUpdate| match u {
            StreamUpdate::Cursor(periscope_core::CursorUpdate::Shape(s)) => {
                println!("update: cursor {}x{} hotspot {},{}", s.width, s.height, s.hot_x, s.hot_y)
            }
            StreamUpdate::Stats { fps, width, height, .. } => println!("stats: {fps:.0} fps {width}x{height}"),
            u => println!("update: {u:?}"),
        },
        rx,
        control_rx,
        false,
    );
    println!("frames: {}", frames.0.load(Ordering::Relaxed));
    // DUMP=path.ppm keeps the last picture, to look at.
    if let Ok(path) = std::env::var("DUMP") {
        let (w, h, rgba) = &*frames.1.lock().unwrap();
        let mut ppm = format!("P6 {w} {h} 255\n").into_bytes();
        for px in rgba.chunks_exact(4) {
            ppm.extend_from_slice(&px[..3]);
        }
        std::fs::write(path, ppm).unwrap();
    }
}
