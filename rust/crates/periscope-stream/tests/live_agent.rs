//! Against a running agent: `AGENT=host:port cargo test -p periscope-stream
//! --test live_agent -- --ignored --nocapture`.
//!
//! Or through a Periscope Server, as the app does it signed in:
//! `VIA=http://server:8090/api/devices/1/connect TOKEN=<session token>`.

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
    let via = std::env::var("VIA").ok();
    let target = match &via {
        // The server's host and port, from "http://host:port/api/...".
        Some(url) => url.trim_start_matches("http://").split('/').next().unwrap().to_owned(),
        None => std::env::var("AGENT").unwrap_or_else(|_| "127.0.0.1:8740".into()),
    };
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
        // SOUND=1 asks for the agent's sound (and plays it here).
        play_audio: std::env::var_os("SOUND").is_some(),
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
    // How it asks to be let in, when the agent asks: AUTH=pair, once,
    // password:<password>, password+:<password> (and pair) or code:<code>.
    let auth = std::env::var("AUTH").unwrap_or_else(|_| "pair".into());
    let auth_tx = control_tx.clone();
    let answer_tx = control_tx.clone();
    // An identity kept between runs (IDENTITY=path), so pairing lasts.
    let identity = std::env::var("IDENTITY").ok().map(|path| {
        std::fs::read_to_string(&path)
            .ok()
            .and_then(|t| periscope_stream::identity::Identity::from_text(&t))
            .unwrap_or_else(|| {
                let id = periscope_stream::identity::Identity::generate().unwrap();
                std::fs::write(&path, id.to_text()).unwrap();
                id
            })
    });
    // RATE=120 says the screen here refreshes that often.
    if let Some(rate) = std::env::var("RATE").ok().and_then(|r| r.parse().ok()) {
        let _ = control_tx.send(periscope_stream::Control::DisplayRate(rate));
    }
    // Monitor 1 after a couple of seconds, then all of them again.
    std::thread::spawn(move || {
        // MUTE=1 turns the sound off after three seconds.
        if std::env::var_os("MUTE").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(3));
            println!("-> mute");
            let _ = control_tx.send(periscope_stream::Control::Sound(false));
            return;
        }
        if std::env::var_os("MOVE").is_some() {
            drop(control_tx);
            return;
        }
        std::thread::sleep(std::time::Duration::from_secs(2));
        println!("-> monitor 1");
        let _ = control_tx.send(periscope_stream::Control::ShowMonitor(Some(0)));
        std::thread::sleep(std::time::Duration::from_secs(2));
        println!("-> all monitors");
        let _ = control_tx.send(periscope_stream::Control::ShowMonitor(None));
    });
    // Ends the session after a few seconds by closing the input. MOVE=1
    // sweeps the pointer across the screen meanwhile.
    std::thread::spawn(move || {
        // CLIP=text puts that on the computer's clipboard.
        if let Ok(text) = std::env::var("CLIP") {
            std::thread::sleep(std::time::Duration::from_secs(1));
            println!("-> clipboard");
            let _ = tx.send(periscope_vnc::VncInput::Clipboard(text));
        }
        if std::env::var_os("MOVE").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(1));
            // Every monitor is shown (2560x720 for two side by side): the
            // middle of the left one, then of the right one.
            for (x, y) in [(640u16, 360u16), (1920, 360), (640, 360)] {
                println!("-> pointer to {x},{y}");
                let _ = tx.send(periscope_vnc::VncInput::PointerMove { x, y, buttons: 0 });
                std::thread::sleep(std::time::Duration::from_millis(1500));
            }
        } else {
            std::thread::sleep(std::time::Duration::from_secs(6));
        }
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
            StreamUpdate::Offer(sdp) => {
                let answer = post_via(via.as_deref().unwrap(), &std::env::var("TOKEN").unwrap(), &sdp);
                println!("server answered: {}", answer.as_ref().map_or_else(|e| e.clone(), |a| format!("{} bytes", a.len())));
                let _ = answer_tx.send(periscope_stream::Control::Answer(answer));
            }
            StreamUpdate::Auth { state, methods, code } => {
                println!("auth: {state} {methods:?} code {code}");
                // Pairing: the code as the agent's log has it (AGENT_LOG),
                // with CODE_OFFSET added to it to try a wrong one.
                if state == "enter" {
                    let log = std::fs::read_to_string(std::env::var("AGENT_LOG").unwrap()).unwrap();
                    let code = log.lines().rev().find_map(|l| l.strip_prefix("pairing code: ")).unwrap();
                    let offset: u32 = std::env::var("CODE_OFFSET").ok().and_then(|o| o.parse().ok()).unwrap_or(0);
                    let n: u32 = code.replace(' ', "").parse().unwrap();
                    let typed = format!("{:06}", (n + offset) % 1_000_000);
                    println!("typing {typed}");
                    let _ = auth_tx.send(periscope_stream::Control::PairCode(typed));
                }
                if state == "ask" || state == "wrong" && auth.starts_with("password") {
                    use periscope_stream::Control;
                    let c = match auth.split_once(':') {
                        Some(("password", p)) => Control::Password { password: p.into(), remember: false },
                        Some(("password+", p)) => Control::Password { password: p.into(), remember: true },
                        Some(("code", c)) => Control::OneTime(c.into()),
                        _ if auth == "once" => Control::Once,
                        _ => Control::Pair,
                    };
                    if state == "ask" {
                        let _ = auth_tx.send(c);
                    }
                }
            }
            u => println!("update: {u:?}"),
        },
        rx,
        control_rx,
        false,
        periscope_stream::Me {
            identity,
            name: "Periscope test".into(),
            via_server: via.is_some(),
        },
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

/// The offer to a Periscope Server, signed in with [token] (plain HTTP).
fn post_via(url: &str, token: &str, sdp: &str) -> Result<String, String> {
    use std::io::{Read, Write};
    let rest = url.trim_start_matches("http://");
    let (authority, path) = rest.split_once('/').unwrap();
    let mut tcp = std::net::TcpStream::connect(authority).map_err(|e| e.to_string())?;
    write!(
        tcp,
        "POST /{path} HTTP/1.1\r\nHost: {authority}\r\nAuthorization: Bearer {token}\r\n\
         X-Periscope-Viewer: live test\r\nContent-Type: application/sdp\r\nContent-Length: {}\r\n\
         Connection: close\r\n\r\n{sdp}",
        sdp.len()
    )
    .map_err(|e| e.to_string())?;
    let mut response = String::new();
    tcp.read_to_string(&mut response).map_err(|e| e.to_string())?;
    let (head, body) = response.split_once("\r\n\r\n").ok_or("cut off")?;
    if !head.starts_with("HTTP/1.1 200") {
        return Err(format!("{head}: {body}"));
    }
    Ok(body.to_owned())
}
