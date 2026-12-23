//! Remote Printing against a running agent, through a Periscope Server, as
//! the app does it signed in (the app's bridge runs this same code):
//! `VIA=http://server:port/api/devices/1/connect TOKEN=<session token>
//! OUT=folder COUNT=n cargo test -p periscope-stream --test live_print --
//! --ignored --nocapture`.
//!
//! Takes printouts (PRINTING=off: asks for none) and writes each to OUT
//! as it comes, until COUNT came or SECS (60) went by. Prints "READY" once
//! the computer has said what it allows (About.printing), then a line per
//! printout: "printed NAME PAGES BYTES PATH" and the milliseconds since
//! READY. A rig prints on the computer once it sees READY.

use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::Arc;
use std::time::{Duration, Instant};

use periscope_core::{AuthMode, ConnectionConfig, Credentials, Effects, FrameSink, Quality};
use periscope_stream::{StreamUpdate, run_session};

struct Nothing;

impl FrameSink for Nothing {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {}
}

#[test]
#[ignore]
fn printouts_from_a_running_agent() {
    let via = std::env::var("VIA").expect("VIA");
    let out = std::path::PathBuf::from(std::env::var("OUT").expect("OUT"));
    let count: usize = std::env::var("COUNT").ok().and_then(|c| c.parse().ok()).unwrap_or(1);
    let secs: u64 = std::env::var("SECS").ok().and_then(|c| c.parse().ok()).unwrap_or(60);
    let printing = std::env::var("PRINTING").map_or(true, |p| p != "off");
    std::fs::create_dir_all(&out).unwrap();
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
    let files = periscope_stream::files::link();
    files.set_printing(printing);
    let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
    let (control_tx, control_rx) = tokio::sync::mpsc::unbounded_channel();
    let (got_tx, got_rx) = std::sync::mpsc::channel::<(String, Option<u32>, Vec<u8>)>();
    let (ready_tx, ready_rx) = std::sync::mpsc::channel::<Option<String>>();
    let token = std::env::var("TOKEN").expect("TOKEN");
    let answer_tx = control_tx.clone();
    let _session = {
        let files = files.clone();
        std::thread::spawn(move || {
            let mut said = false;
            run_session(
                &config,
                Arc::new(Nothing),
                |u| match u {
                    StreamUpdate::Offer(sdp) => {
                        let _ = answer_tx.send(periscope_stream::Control::Answer(post_via(&via, &token, &sdp)));
                    }
                    StreamUpdate::About(a) => {
                        println!("about: printing {:?}, files {}", a.printing, a.files);
                        if !said {
                            said = true;
                            let _ = ready_tx.send(a.printing.clone());
                        }
                    }
                    StreamUpdate::Printed { name, pages, pdf } => {
                        let _ = got_tx.send((name, pages, pdf));
                    }
                    StreamUpdate::Disconnected(r) => println!("update: Disconnected({r:?})"),
                    StreamUpdate::Error(e) => println!("update: Error({e})"),
                    _ => {}
                },
                rx,
                control_rx,
                false,
                periscope_stream::Me {
                    identity: None,
                    name: "Periscope print test".into(),
                    via_server: true,
                    stun: None,
                    files: Some(files),
                    forwards: None,
                    bell: Default::default(),
                    instance: String::new(),
                    take: false,
                },
            )
        })
    };
    let verdict = ready_rx.recv_timeout(Duration::from_secs(30)).expect("About within 30 s");
    let ready = Instant::now();
    println!("READY {}", verdict.as_deref().unwrap_or("(none: an agent from before)"));
    let mut n = 0;
    while n < count {
        let left = Duration::from_secs(secs).saturating_sub(ready.elapsed());
        let Ok((name, pages, pdf)) = got_rx.recv_timeout(left) else { break };
        n += 1;
        let path = out.join(format!("{n}-{name}"));
        std::fs::write(&path, &pdf).unwrap();
        println!("printed {name} {} {} {} after {} ms", pages.map_or("-".into(), |p| p.to_string()), pdf.len(), path.display(), ready.elapsed().as_millis());
    }
    println!("{} printouts of {count}", n);
    drop(tx);
    drop(control_tx);
}

fn post_via(url: &str, token: &str, sdp: &str) -> Result<String, String> {
    let rest = url.trim_start_matches("http://");
    let (authority, path) = rest.split_once('/').unwrap();
    let mut tcp = TcpStream::connect(authority).map_err(|e| e.to_string())?;
    write!(
        tcp,
        "POST /{path} HTTP/1.1\r\nHost: {authority}\r\nAuthorization: Bearer {token}\r\n\
         X-Periscope-Viewer: print test\r\nContent-Type: application/sdp\r\nContent-Length: {}\r\n\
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
