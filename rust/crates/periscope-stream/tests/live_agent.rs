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
        // PIN=fingerprint: the computer must answer with that certificate.
        certificate_pin: std::env::var("PIN").ok(),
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
        // GAME=1: Game Mode on, then off.
        if std::env::var_os("GAME").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(2));
            println!("-> game mode on");
            let _ = control_tx.send(periscope_stream::Control::GameMode(true));
            std::thread::sleep(std::time::Duration::from_secs(3));
            println!("-> game mode off");
            let _ = control_tx.send(periscope_stream::Control::GameMode(false));
            return;
        }
        // CHAT=1: a message to whoever's at the computer.
        if std::env::var_os("CHAT").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(2));
            println!("-> chat");
            let _ = control_tx.send(periscope_stream::Control::Chat { id: "live1".into(), text: "Hello from the test".into() });
            std::thread::sleep(std::time::Duration::from_secs(5));
            return;
        }
        // VIRTUAL=1: a virtual display for a phone's screen, then done with it.
        if std::env::var_os("VIRTUAL").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(2));
            println!("-> virtual display for 2400x1080 at 2.625x");
            let _ = control_tx.send(periscope_stream::Control::VirtualDisplay(Some((2400, 1080, 2.625))));
            std::thread::sleep(std::time::Duration::from_secs(4));
            println!("-> done with it");
            let _ = control_tx.send(periscope_stream::Control::VirtualDisplay(None));
            return;
        }
        // FOLLOW=secs: monitor 1 shown, then the agent's "F" (where its
        // pointer and window in use are) printed as they come, for that long.
        if let Some(secs) = std::env::var("FOLLOW").ok().and_then(|s| s.parse::<u64>().ok()) {
            std::thread::sleep(std::time::Duration::from_secs(2));
            // VIRTUAL_TOO=1: a computer with one monitor gets a second, a
            // virtual display, first.
            if std::env::var_os("VIRTUAL_TOO").is_some() {
                println!("-> virtual display for 1920x1080");
                let _ = control_tx.send(periscope_stream::Control::VirtualDisplay(Some((1920, 1080, 1.0))));
                std::thread::sleep(std::time::Duration::from_secs(6));
            }
            println!("-> monitor 1");
            let _ = control_tx.send(periscope_stream::Control::ShowMonitor(Some(0)));
            // DRAG=1: this viewer's own captured mouse moving the pointer
            // past Monitor 1's right edge and back: DRAG_STEPS moves of 150
            // pixels each way, 10 unless set.
            if std::env::var_os("DRAG").is_some() {
                let steps: u32 = std::env::var("DRAG_STEPS").ok().and_then(|s| s.parse().ok()).unwrap_or(10);
                std::thread::sleep(std::time::Duration::from_secs(2));
                for (dx, what) in [(150.0, "right"), (-150.0, "back left")] {
                    println!("-> mouse moved {} {what} at {:?}", steps * 150, std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_millis());
                    for _ in 0..steps {
                        let _ = control_tx.send(periscope_stream::Control::MoveBy(dx, 0.0));
                        std::thread::sleep(std::time::Duration::from_millis(30));
                    }
                    std::thread::sleep(std::time::Duration::from_secs(2));
                }
            }
            std::thread::sleep(std::time::Duration::from_secs(secs));
            return;
        }
        // PEN=file: a pen's frames, as the app sends them (agent_pen): the
        // file's lines, a blank line between frames, one frame every 16 ms
        // (a line "monitor N" shows that monitor first, "wait MS" waits,
        // "pause 1" or "pause 0" says the app went out of sight or back),
        // after a couple of seconds.
        if let Ok(path) = std::env::var("PEN") {
            std::thread::sleep(std::time::Duration::from_secs(2));
            let text = std::fs::read_to_string(path).unwrap();
            for frame in text.split("\n\n").map(str::trim).filter(|f| !f.is_empty()) {
                if let Some(n) = frame.strip_prefix("monitor ") {
                    println!("-> monitor {n}");
                    let _ = control_tx.send(periscope_stream::Control::ShowMonitor(n.trim().parse::<i32>().ok().and_then(|n| u16::try_from(n).ok())));
                    std::thread::sleep(std::time::Duration::from_secs(2));
                    continue;
                }
                // "pause 1" / "pause 0": the app sent to the back, and back.
                if let Some(p) = frame.strip_prefix("pause ") {
                    println!("-> paused {}", p.trim());
                    let _ = control_tx.send(periscope_stream::Control::Paused(p.trim() == "1"));
                    continue;
                }
                if let Some(ms) = frame.strip_prefix("wait ") {
                    std::thread::sleep(std::time::Duration::from_millis(ms.trim().parse().unwrap_or(0)));
                    continue;
                }
                println!("-> pen at {:?}: {}", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_millis(), frame.replace('\n', " | "));
                let _ = control_tx.send(periscope_stream::Control::Pen(frame.to_owned()));
                std::thread::sleep(std::time::Duration::from_millis(16));
            }
            std::thread::sleep(std::time::Duration::from_secs(2));
            return;
        }
        // NUDGE=1: the captured mouse's moves, 100 pixels right in five.
        if std::env::var_os("NUDGE").is_some() {
            std::thread::sleep(std::time::Duration::from_secs(2));
            println!("-> mouse moved 100 right");
            for _ in 0..5 {
                let _ = control_tx.send(periscope_stream::Control::MoveBy(20.0, 0.0));
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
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
            // SECS=n for a longer session (6 s otherwise).
            let secs = std::env::var("SECS").ok().and_then(|s| s.parse().ok()).unwrap_or(6);
            std::thread::sleep(std::time::Duration::from_secs(secs));
        }
        drop(tx);
    });
    let link = periscope_stream::files::link();
    run_session(
        &config,
        frames.clone(),
        |u: StreamUpdate| match u {
            StreamUpdate::Cursor(periscope_core::CursorUpdate::Shape(s)) => {
                println!("update: cursor {}x{} hotspot {},{}", s.width, s.height, s.hot_x, s.hot_y)
            }
            StreamUpdate::Stats { fps, width, height, .. } => println!("stats: {fps:.0} fps {width}x{height}"),
            StreamUpdate::Pointer(at) => println!("pointer: {at:?}"),
            StreamUpdate::VirtualDisplay(at) => println!("virtual display: {at:?}"),
            StreamUpdate::Follow { cursor, focus } => println!("follow: pointer on {cursor:?}, window in use on {focus:?} at {:?}", std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_millis()),
            StreamUpdate::Chat(m) => println!("chat from {}: {}", m.from, m.text),
            StreamUpdate::ChatAck(id) => println!("chat got there: {id}"),
            StreamUpdate::ChatSeen(id) => println!("chat seen there: {id}"),
            StreamUpdate::ChatTyping(on) => println!("typing there: {on}"),
            StreamUpdate::ClipboardImage(png) => println!("update: clipboard picture {} bytes", png.len()),
            StreamUpdate::Printed { name, pages, pdf } => println!("update: printout {name}, {pages:?} pages, {} bytes", pdf.len()),
            StreamUpdate::Offer(sdp) => {
                // OFFER_FILE=path: the offer handed to another program (the
                // app's own code, in a rig test) as path.offer, and its
                // answer read back from path.answer ("ERR why" for none).
                let answer = match std::env::var("OFFER_FILE") {
                    Ok(path) => hand_over(&path, &sdp),
                    Err(_) => post_via(via.as_deref().unwrap(), &std::env::var("TOKEN").unwrap(), &sdp),
                };
                println!("server answered: {}", answer.as_ref().map_or_else(|e| e.clone(), |a| format!("{} bytes", a.len())));
                let _ = answer_tx.send(periscope_stream::Control::Answer(answer));
            }
            StreamUpdate::Auth { state, methods, code } => {
                println!("auth: {state} {methods:?} code {code}");
                // FILES=folder on the computer: a file there and back once in.
                if state == "ok"
                    && let Ok(dir) = std::env::var("FILES")
                {
                    let link = link.clone();
                    std::thread::spawn(move || files_round_trip(&link, &dir));
                }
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
            stun: None,
            files: Some(link.clone()),
            forwards: None,
            bell: Default::default(),
            instance: String::new(),
            take: false,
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

/// [sdp] written to [path].offer for another program to take to the
/// server, and the answer it writes to [path].answer (a minute at most).
fn hand_over(path: &str, sdp: &str) -> Result<String, String> {
    let answer = format!("{path}.answer");
    let _ = std::fs::remove_file(&answer);
    std::fs::write(format!("{path}.offer.part"), sdp).map_err(|e| e.to_string())?;
    std::fs::rename(format!("{path}.offer.part"), format!("{path}.offer")).map_err(|e| e.to_string())?;
    for _ in 0..600 {
        if let Ok(text) = std::fs::read_to_string(&answer) {
            return match text.strip_prefix("ERR ") {
                Some(why) => Err(why.to_owned()),
                None => Ok(text),
            };
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    Err("no answer came".into())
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

/// A 20 MB file (MB=n for another size) sent to [dir] on the computer, listed, fetched back and
/// compared, then deleted.
fn files_round_trip(link: &periscope_stream::files::FilesLink, dir: &str) {
    use serde_json::json;
    let home = link.ask(json!({ "op": "home" }));
    println!("files: home {home:?}");
    // MB=n for another size.
    let mb: u32 = std::env::var("MB").ok().and_then(|s| s.parse().ok()).unwrap_or(20);
    let data: Vec<u8> = (0..mb * 1_000_000).map(|i| (i.wrapping_mul(2_654_435_761) >> 24) as u8).collect();
    let path = format!("{dir}/live-test.bin");
    let started = std::time::Instant::now();
    let id = link.start_write(&path, Some(data.len() as u64)).unwrap();
    for part in data.chunks(256 * 1024) {
        link.write_chunk(id, part).unwrap();
    }
    link.end_write(id).unwrap();
    let up = started.elapsed().as_secs_f64();
    let listed = link.ask(json!({ "op": "list", "path": dir })).unwrap();
    let started = std::time::Instant::now();
    let (id, size) = link.start_read(&path).unwrap();
    let mut back = Vec::new();
    // SLOW=ms: each part taken that long after the last (a disk slower
    // than the connection); how much ever waited is said.
    let slow = std::env::var("SLOW").ok().and_then(|s| s.parse().ok()).map(std::time::Duration::from_millis);
    let mut most = 0;
    while let Some(part) = link.read_chunk(id).unwrap() {
        back.extend_from_slice(&part);
        most = most.max(link.unread(id));
        if let Some(slow) = slow {
            std::thread::sleep(slow);
        }
    }
    println!("files: at most {most} bytes waited to be taken");
    let down = started.elapsed().as_secs_f64();
    println!(
        "files: sent in {up:.2} s ({:.0} Mbit/s), fetched {size} bytes in {down:.2} s ({:.0} Mbit/s), same: {}, listed: {}",
        f64::from(mb) * 8.0 / up,
        f64::from(mb) * 8.0 / down,
        back == data,
        listed["entries"].as_array().map_or(0, |e| e.len())
    );
    println!("files: delete {:?}", link.ask(json!({ "op": "delete", "path": path })));
    // PICTURE=file.png: onto the computer's clipboard.
    if let Ok(picture) = std::env::var("PICTURE") {
        let png = std::fs::read(picture).unwrap();
        println!("files: picture sent {:?}, {} bytes", link.send_image(&png), png.len());
    }
    println!("files: missing {:?}", link.ask(json!({ "op": "list", "path": "/no/such/folder" })));
}
