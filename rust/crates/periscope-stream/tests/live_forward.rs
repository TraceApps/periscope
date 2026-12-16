//! Port Forwarding against a running agent, through a Periscope Server, as
//! the app does it signed in (the app's bridge runs this same code):
//! `VIA=http://server:port/api/devices/1/connect TOKEN=<session token>
//! cargo test -p periscope-stream --test live_forward -- --ignored --nocapture`.
//!
//! What it does, by what's set:
//! * WEB=port: a web server on the computer's 127.0.0.1 with "/" (an
//!   index page) and "/big.bin"; BIG_SHA=its SHA-256 (a 50 MB download is
//!   checked and timed), PARALLEL=n connections at once;
//! * OTHER=host:port: another computer's service, OTHERS=on|off (whether
//!   Allow Forwarding to Other Computers is on there);
//! * AGENT_PORT=port: the agent's own (refused), OWN=its address there too;
//! * KEEP=port: one left on until the session ends, SECS=s from then.
//! * EXPECT=rights|off|help: the computer refuses this viewer outright.
//!
//! Prints one line per check, "PASS ..." or "FAIL ...", and numbers.

use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::Arc;
use std::time::{Duration, Instant};

use periscope_core::{AuthMode, ConnectionConfig, Credentials, Effects, FrameSink, Quality};
use periscope_stream::{StreamUpdate, run_session};
use sha2::Digest;

struct Nothing;

impl FrameSink for Nothing {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {}
}

/// GET [path] through 127.0.0.1:[port]: the body, and how long it took.
fn get(port: u16, path: &str) -> std::io::Result<(Vec<u8>, Duration)> {
    let started = Instant::now();
    let mut s = TcpStream::connect(("127.0.0.1", port))?;
    s.set_read_timeout(Some(Duration::from_secs(60)))?;
    write!(s, "GET {path} HTTP/1.0\r\nHost: 127.0.0.1:{port}\r\n\r\n")?;
    let mut all = Vec::new();
    s.read_to_end(&mut all)?;
    let at = all.windows(4).position(|w| w == b"\r\n\r\n").map_or(0, |p| p + 4);
    Ok((all[at..].to_vec(), started.elapsed()))
}

fn check(ok: bool, what: &str, detail: impl std::fmt::Display) -> bool {
    println!("{} {what}: {detail}", if ok { "PASS" } else { "FAIL" });
    ok
}

#[test]
#[ignore]
fn forwards_through_a_running_agent() {
    let via = std::env::var("VIA").expect("VIA");
    let target = via.trim_start_matches("http://").split('/').next().unwrap().to_owned();
    let (host, port) = target.rsplit_once(':').unwrap();
    let config = ConnectionConfig {
        host: host.into(),
        port: port.parse().unwrap(),
        credentials: Credentials { username: String::new(), password: String::new(), domain: None },
        auth_mode: AuthMode::Auto,
        desktop_size: (1280, 720),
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
    let link = periscope_stream::forward::link();
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let (control_tx, control_rx) = tokio::sync::mpsc::unbounded_channel();
    let token = std::env::var("TOKEN").expect("TOKEN");
    let answer_tx = control_tx.clone();
    let session = {
        let link = link.clone();
        std::thread::spawn(move || {
            run_session(
                &config,
                Arc::new(Nothing),
                |u| match u {
                    // Through the server, as the app takes the offer there.
                    StreamUpdate::Offer(sdp) => {
                        let _ = answer_tx.send(periscope_stream::Control::Answer(post_via(&via, &token, &sdp)));
                    }
                    StreamUpdate::About(a) => println!("about: forwards {:?}", a.forwards),
                    StreamUpdate::Disconnected(r) => println!("update: Disconnected({r:?})"),
                    StreamUpdate::Error(e) => println!("update: Error({e})"),
                    _ => {}
                },
                rx,
                control_rx,
                false,
                periscope_stream::Me {
                    identity: None,
                    name: "Periscope forward test".into(),
                    via_server: true,
                    files: None,
                    forwards: Some(link),
                    bell: Default::default(),
                    instance: String::new(),
                    take: false,
                },
            )
        })
    };
    let mut ok = true;
    let free = periscope_stream::forward::free_port;
    if let Ok(expect) = std::env::var("EXPECT") {
        let r = link.add("localhost", 22, free(0));
        ok &= check(r.as_ref().err().map(String::as_str) == Some(expect.as_str()), "refused outright", format!("{r:?}"));
    }
    if let Some(web) = std::env::var("WEB").ok().and_then(|p| p.parse::<u16>().ok()) {
        let local = free(web);
        let f = link.add("localhost", web, local);
        ok &= check(f.is_ok(), "forward to this computer", format!("localhost:{web} on 127.0.0.1:{local}: {f:?}"));
        let page = get(local, "/");
        ok &= check(page.as_ref().is_ok_and(|(b, _)| String::from_utf8_lossy(b).contains("Periscope forward rig")), "the page through it", format!("{:?}", page.as_ref().map(|(b, t)| (b.len(), *t))));
        if let Ok(want) = std::env::var("BIG_SHA") {
            for round in 1..=3 {
                match get(local, "/big.bin") {
                    Ok((body, took)) => {
                        let sha = format!("{:x}", sha2::Sha256::digest(&body));
                        let mbit = body.len() as f64 * 8.0 / took.as_secs_f64() / 1e6;
                        ok &= check(sha == want, "50 MB download", format!("round {round}: {} bytes in {:.2} s, {mbit:.0} Mbit/s, sha256 {sha}", body.len(), took.as_secs_f64()));
                    }
                    Err(e) => ok &= check(false, "50 MB download", e),
                }
            }
        }
        if let Some(n) = std::env::var("PARALLEL").ok().and_then(|n| n.parse::<usize>().ok()) {
            let started = Instant::now();
            let all: Vec<_> = (0..n).map(|i| std::thread::spawn(move || get(local, &format!("/?n={i}")))).collect();
            // While they're open: the forward counts them.
            std::thread::sleep(Duration::from_millis(30));
            let most = link.list().iter().map(|f| f.connections).max().unwrap_or(0);
            let good = all.into_iter().filter_map(|h| h.join().ok()).filter(|r| r.as_ref().is_ok_and(|(b, _)| String::from_utf8_lossy(b).contains("Periscope forward rig"))).count();
            ok &= check(good == n, "parallel connections", format!("{good} of {n} pages in {:.2} s (up to {most} open at once)", started.elapsed().as_secs_f64()));
        }
        let listed = link.list();
        println!("listed: {listed:?}");
        if let Ok(f) = f {
            link.remove(f.id);
            std::thread::sleep(Duration::from_millis(200));
            ok &= check(TcpStream::connect(("127.0.0.1", local)).is_err(), "stopped: its port is closed", local);
        }
    }
    if let Ok(other) = std::env::var("OTHER") {
        let (h, p) = other.rsplit_once(':').unwrap();
        let p: u16 = p.parse().unwrap();
        let local = free(0);
        let r = link.add(h, p, local);
        if std::env::var("OTHERS").as_deref() == Ok("on") {
            ok &= check(r.is_ok(), "another computer, allowed", format!("{other}: {r:?}"));
            let page = get(local, "/");
            ok &= check(page.as_ref().is_ok_and(|(b, _)| String::from_utf8_lossy(b).contains("another computer")), "its page through it", format!("{:?}", page.map(|(b, _)| String::from_utf8_lossy(&b).trim().to_owned())));
        } else {
            ok &= check(r.as_ref().err().map(String::as_str) == Some("others"), "another computer, not allowed", format!("{other}: {r:?}"));
            ok &= check(TcpStream::connect(("127.0.0.1", local)).is_err(), "refused: no port left open here", local);
        }
    }
    if let Some(agent) = std::env::var("AGENT_PORT").ok().and_then(|p| p.parse::<u16>().ok()) {
        for (h, p) in [("localhost", agent), ("127.0.0.1", agent), ("::ffff:127.0.0.1", agent), ("0.0.0.0", 80), ("169.254.169.254", 80), ("ff02::1", 80)] {
            let r = link.add(h, p, free(0));
            ok &= check(r.as_ref().err().map(String::as_str) == Some("blocked"), "never forwarded", format!("{h}:{p}: {r:?}"));
        }
        // OWN=address: the agent's own port on its address on the network.
        if let Ok(own) = std::env::var("OWN") {
            let r = link.add(&own, agent, free(0));
            ok &= check(r.as_ref().err().map(String::as_str) == Some("blocked"), "never forwarded", format!("{own}:{agent}: {r:?}"));
        }
        let r = link.add("nowhere.invalid", 80, free(0));
        ok &= check(r.as_ref().err().map(String::as_str) == Some("unknown"), "a name the computer can't find", format!("{r:?}"));
    }
    // KEEP=port: one left on, to see the session's end close it.
    let kept = std::env::var("KEEP").ok().and_then(|p| p.parse::<u16>().ok()).map(|web| {
        let local = free(web);
        let f = link.add("localhost", web, local);
        ok &= check(f.is_ok() && get(local, "/").is_ok(), "one left on", local);
        local
    });
    let secs = std::env::var("SECS").ok().and_then(|s| s.parse().ok()).unwrap_or(1);
    std::thread::sleep(Duration::from_secs(secs));
    println!("before the end: {:?}", link.list());
    // The session ends: every listener closes.
    drop(tx);
    drop(control_tx);
    let _ = session.join();
    if let Some(local) = kept {
        ok &= check(TcpStream::connect(("127.0.0.1", local)).is_err(), "the session ended: its port closed", local);
    }
    println!("{}", if ok { "ALL PASS" } else { "SOME FAILED" });
    assert!(ok);
}

/// The server's answer to [sdp], as the app takes it there.
fn post_via(url: &str, token: &str, sdp: &str) -> Result<String, String> {
    let rest = url.trim_start_matches("http://");
    let (authority, path) = rest.split_once('/').unwrap();
    let mut tcp = TcpStream::connect(authority).map_err(|e| e.to_string())?;
    write!(
        tcp,
        "POST /{path} HTTP/1.1\r\nHost: {authority}\r\nAuthorization: Bearer {token}\r\n\
         X-Periscope-Viewer: forward test\r\nContent-Type: application/sdp\r\nContent-Length: {}\r\n\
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
