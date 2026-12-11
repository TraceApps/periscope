//! A Get Help device on this computer, for testing the phone's side without
//! a phone: enrolls with a help link, keeps the server's WebSocket as the
//! app does, answers the helper through [periscope_stream::host::Host], and
//! sends a moving test picture (OpenH264) where the phone sends its screen.
//! What the helper does comes out as gestures, on stdout and in HELP_LOG.
//!
//!   cargo run --example help_host -- http://127.0.0.1:28799/join/XXXXX-XXXXX
//!
//! HELP_ANSWER=yes|view|no answers the Allow question (yes by default);
//! never leaves it unanswered (the question then withdrawn when they go).
//! HELP_FILES=<folder> shares files there (Received and Shared), as the
//! phone does its own; HELP_STORAGE=<folder> shares that instead, as the
//! phone shares its storage (HELP_WRITABLE=1 to change it too). HELP_TONE=1
//! sends a tone where the phone sends its sound. HELP_STOP_AT=<bytes> stops
//! any file on its way once that much of it has gone, as the person can.

use std::io::Write;
use std::net::UdpSocket;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use openh264::OpenH264API;
use openh264::encoder::{BitRate, Encoder, EncoderConfig, FrameRate, FrameType, IntraFramePeriod, UsageType};
use openh264::formats::{RgbaSliceU8, YUVBuffer};
use periscope_stream::host::{Allow, Frame, Host, HostEvent, Request};
use periscope_stream::identity::Identity;
use periscope_stream::wire::About;
use serde_json::{Value, json};
use tungstenite::Message;
use tungstenite::client::IntoClientRequest;
use tungstenite::stream::MaybeTlsStream;

const W: u32 = 640;
const H: u32 = 400;

fn lan_ip() -> Result<String> {
    let probe = UdpSocket::bind("0.0.0.0:0")?;
    probe.connect("10.255.255.255:9")?;
    Ok(probe.local_addr()?.ip().to_string())
}

fn log(line: &str) {
    println!("{line}");
    if let Ok(path) = std::env::var("HELP_LOG")
        && let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path)
    {
        let _ = writeln!(f, "{line}");
    }
}

fn main() -> Result<()> {
    let link = std::env::args().nth(1).context("usage: help_host <server>/join/<token>")?;
    let (base, token) = link.rsplit_once("/join/").context("not a /join/ link")?;
    let identity = Identity::generate()?;
    let files = std::env::var("HELP_FILES").ok().map(std::path::PathBuf::from);
    let about = About {
        id: Some("android".into()),
        name: Some("Android 15".into()),
        version: Some("15".into()),
        host: Some("Test Phone".into()),
        encoder: Some("OpenH264 (test)".into()),
        chat: true,
        files: files.is_some(),
        ..About::default()
    };
    let enrolled: Value = ureq::post(format!("{base}/api/enroll"))
        .send_json(json!({ "token": token, "fingerprint": identity.fingerprint(), "name": "Test Phone", "about": about }))?
        .body_mut()
        .read_json()?;
    let device = enrolled["device"].as_i64().context("no device")?;
    let secret = enrolled["secret"].as_str().context("no secret")?.to_owned();
    log(&format!("enrolled as device {device}, helper {}", enrolled["owner"]));

    let host = Arc::new(Host::start(identity, about.clone(), lan_ip()?, files));
    if let Ok(root) = std::env::var("HELP_STORAGE") {
        let root = std::path::PathBuf::from(root);
        host.set_files(Some(periscope_stream::host_files::Scope {
            received: root.join("Download"),
            root,
            shared: None,
            writable: std::env::var("HELP_WRITABLE").is_ok(),
        }));
    }
    let pictures = host.clone();
    std::thread::spawn(move || pattern(&pictures));
    if std::env::var("HELP_TONE").is_ok() {
        let sound = host.clone();
        std::thread::spawn(move || tone(&sound));
    }

    let mut request = format!("{}/api/agent", base.replacen("http", "ws", 1)).into_client_request()?;
    request.headers_mut().insert("Authorization", format!("Bearer {device}.{secret}").parse()?);
    let (mut ws, _) = tungstenite::connect(request)?;
    if let MaybeTlsStream::Plain(s) = ws.get_mut() {
        s.set_read_timeout(Some(Duration::from_millis(30)))?;
    }
    ws.send(Message::text(
        json!({ "type": "hello", "about": about, "agent": { "version": env!("CARGO_PKG_VERSION"), "runs_as": "help" }, "machine": {} })
            .to_string(),
    ))?;
    let answer = match std::env::var("HELP_ANSWER").as_deref() {
        Ok("no") => Some(Allow::No),
        Ok("view") => Some(Allow::ViewOnly),
        Ok("never") => None,
        _ => Some(Allow::Yes),
    };
    loop {
        match ws.read() {
            Ok(Message::Text(t)) => {
                let m: Value = serde_json::from_str(&t).unwrap_or_default();
                if m["type"] == "connect" {
                    let id = m["id"].clone();
                    let relay = m["relay"].as_str().and_then(|r| r.parse().ok()).zip(m["token"].as_str().map(str::to_owned));
                    let stun = m["stun"].as_array().map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_owned)).collect()).unwrap_or_default();
                    let opened = host.open(Request {
                        offer: m["offer"].as_str().unwrap_or_default().to_owned(),
                        by: m["by"].as_str().unwrap_or("Someone").to_owned(),
                        ask: m["ask"].as_bool().unwrap_or(true),
                        rights: m["rights"].as_u64().unwrap_or(7) as u8,
                        relay,
                        tunnel: None,
                        stun,
                    });
                    let reply = match opened {
                        Ok(sdp) => json!({ "type": "answer", "id": id, "sdp": sdp }),
                        Err(e) => json!({ "type": "refused", "id": id, "error": format!("{e:#}") }),
                    };
                    ws.send(Message::text(reply.to_string()))?;
                }
            }
            Ok(_) => {}
            Err(tungstenite::Error::Io(e)) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => {}
            Err(e) => {
                log(&format!("server: {e}"));
                break;
            }
        }
        while let Some(e) = host.next_event(Duration::ZERO) {
            match e {
                HostEvent::Asking { by, code } => {
                    log(&format!("asking: {by} (code {code})"));
                    if let Some(a) = answer {
                        host.answer(a);
                    }
                }
                HostEvent::Watching(who, _) => {
                    log(&format!("watching: {who:?}"));
                    ws.send(Message::text(json!({ "type": "status", "viewer": who }).to_string()))?;
                }
                HostEvent::Gesture(g) => log(&format!("gesture: {g:?}")),
                HostEvent::Received { path } => log(&format!("received: {path}")),
                HostEvent::Fetched { id, path } => log(&format!("fetched {id}: {path}")),
                HostEvent::TransferStopped(id) => log(&format!("stopped {id}")),
                HostEvent::Transfers(list) => {
                    for t in &list {
                        log(&format!("on its way {}: {} {} of {:?}", t.id, t.path.display(), t.done, t.size));
                        // HELP_STOP_AT=<bytes>: the person stops any file that gets that far.
                        if std::env::var("HELP_STOP_AT").ok().and_then(|b| b.parse::<u64>().ok()).is_some_and(|at| t.done >= at) {
                            log(&format!("stopping {}", t.id));
                            host.stop_transfer(t.id);
                        }
                    }
                    if list.is_empty() {
                        log("nothing on its way");
                    }
                }
                HostEvent::Point { x, y } => log(&format!("point: {x:.2} {y:.2}")),
                HostEvent::Draw(json) => log(&format!("draw: {json}")),
                HostEvent::Chat { id, from, text, .. } => {
                    log(&format!("chat from {from}: {text}"));
                    host.chat_seen(id.clone());
                    host.chat(format!("r{id}"), "Test Phone".into(), format!("got: {text}"));
                }
                HostEvent::ChatAck { id } => log(&format!("chat {id} sent")),
                HostEvent::ChatSeen(id) => log(&format!("chat {id} seen")),
                HostEvent::ChatTyping(on) => log(&format!("helper typing: {on}")),
                HostEvent::ChatUnsent(id) => log(&format!("chat {id} not sent: nobody watching")),
            }
        }
    }
    Ok(())
}

/// A moving bar and a frame count's worth of squares, 15 a second.
fn pattern(host: &Host) {
    let config = EncoderConfig::new()
        .bitrate(BitRate::from_bps(1_500_000))
        .max_frame_rate(FrameRate::from_hz(15.0))
        .usage_type(UsageType::ScreenContentRealTime)
        .skip_frames(false)
        .intra_frame_period(IntraFramePeriod::from_num_frames(15 * 60));
    let mut enc = Encoder::with_api_config(OpenH264API::from_source(), config).expect("an encoder");
    let start = Instant::now();
    let mut rgba = vec![0u8; (W * H * 4) as usize];
    for n in 0u64.. {
        let bar = (n * 8 % u64::from(W)) as u32;
        for y in 0..H {
            for x in 0..W {
                let i = ((y * W + x) * 4) as usize;
                let on = x.abs_diff(bar) < 20 || (y < 30 && x < (n % 64) as u32 * 10);
                let v = if on { 230 } else { 40 + (y * 120 / H) as u8 };
                rgba[i..i + 4].copy_from_slice(&[v, v / 2 + 40, 200 - v / 2, 255]);
            }
        }
        if host.take_keyframe_wish() {
            enc.force_intra_frame();
        }
        let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (W as usize, H as usize)));
        if let Ok(bits) = enc.encode(&yuv) {
            let key = bits.frame_type() == FrameType::IDR;
            let data = bits.to_vec();
            if !data.is_empty() {
                host.frame(Frame { data, key, width: W, height: H });
            }
        }
        let next = start + Duration::from_millis(66 * (n + 1));
        std::thread::sleep(next.saturating_duration_since(Instant::now()));
    }
}

/// A 440 Hz tone, 20 ms at a time, as the phone's sound comes.
fn tone(host: &Host) {
    let mut t = 0u64;
    loop {
        let pcm: Vec<i16> = (0..960)
            .flat_map(|i| {
                let v = ((t + i) as f64 * 440.0 * std::f64::consts::TAU / 48_000.0).sin() * 8000.0;
                [v as i16, v as i16]
            })
            .collect();
        t += 960;
        host.sound(&pcm);
        std::thread::sleep(Duration::from_millis(20));
    }
}
