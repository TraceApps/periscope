//! The picture over HTTPS, for a browser whose WebRTC can't get through (a
//! network that lets only web traffic out, a server behind a Cloudflare
//! Tunnel): the server views the computer itself, as the app does, through
//! its own relay, and passes on what comes, as it came, over the browser's
//! WebSocket (/api/devices/{id}/bridge, or a share link's), which the
//! viewer decodes with WebCodecs. Nothing is decoded or made again here.
//!
//! The browser's first message says who it is and the data channels it
//! opened ({"t":"start","viewer","h265","channels":[{id,label,ordered,
//! maxRetransmits}]}); the server answers with the session's offer and
//! the agent's answer ({"t":"sdp"}), from which the viewer reckons its
//! sign-in code as it would for its own connection. Then, each way:
//! * binary "D" + channel (2 bytes) + 1 if binary + the message: a data
//!   channel's message;
//! * from the server, "V" + flags (1 a keyframe, 2 H.265) + the time it
//!   was captured (8 bytes, microseconds) + the frame (Annex B), and "A" +
//!   time + an Opus packet;
//! * text, {"t":"open"|"close","id"} for a channel, {"t":"state"} for the
//!   connection to the computer, {"t":"key"} from the viewer for a fresh
//!   picture, {"t":"ping"} answered with {"t":"pong"}.
//!
//! A browser that can't keep up (its link slower than the computer's
//! picture) has frames dropped until the next keyframe, and the computer
//! is asked for fewer frames a second until it can.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;
use std::sync::mpsc::{Receiver, TryRecvError};
use std::time::{Duration, Instant};

use axum::extract::ws::{Message, WebSocket};
use axum::extract::{Path, State, WebSocketUpgrade};
use axum::http::HeaderMap;
use axum::response::{IntoResponse, Response};
use serde_json::{Value, json};
use str0m::channel::{ChannelConfig, ChannelId, Reliability};
use str0m::media::{Direction, KeyframeRequestKind, MediaKind, Mid};
use str0m::{Event, IceConnectionState};

use crate::App;
use crate::activity::{Actor, ClientIp};
use crate::auth::{ApiError, User};

/// Frames waiting for the browser's link: past this, frames are dropped
/// until the next keyframe.
const MEDIA_QUEUE: usize = 48;

/// The fewest frames a second asked of the computer for a slow link.
const SLOWEST: u32 = 10;

/// A browser's message to the session, in order.
enum In {
    Data { id: u16, binary: bool, data: Vec<u8> },
    Open { id: u16, config: ChannelConfig },
    Close(u16),
    Key,
}

/// A computer the person may connect to, by its id.
pub async fn device(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    headers: HeaderMap,
    ip: ClientIp,
    ws: WebSocketUpgrade,
) -> Response {
    let (name, access, rights) = match crate::connect::reachable(&app, &user, id) {
        Ok(found) => found,
        Err(e) => return e.into_response(),
    };
    let a = app.clone();
    upgrade(ws, app, move |offer, viewer| async move {
        let by = crate::connect::label_with(viewer.as_deref(), &user.name);
        crate::connect::open_session(&a, &headers, &ip, id, &name, Actor::User(&user), by, access == "ask", rights, offer, || {}).await
    })
}

/// A share link's guest.
pub async fn share(State(app): State<Arc<App>>, headers: HeaderMap, ip: ClientIp, Path(token): Path<String>, ws: WebSocketUpgrade) -> Response {
    if let Err(e) = app.limits.check(&ip, crate::guard::Guess::Code) {
        return e.into_response();
    }
    let a = app.clone();
    upgrade(ws, app, move |offer, viewer| async move { crate::share::bridged(&a, &headers, &ip, &token, offer, viewer).await })
}

fn upgrade<F, Fut>(ws: WebSocketUpgrade, app: Arc<App>, start: F) -> Response
where
    F: FnOnce(String, Option<String>) -> Fut + Send + 'static,
    Fut: std::future::Future<Output = Result<String, ApiError>> + Send,
{
    // Room for a file's chunk on a data channel.
    ws.max_message_size(1 << 20).on_upgrade(move |socket| async move {
        if let Err(e) = run(app, socket, start).await {
            crate::log_line!("bridge: {e:#}");
        }
    })
}

async fn run<F, Fut>(app: Arc<App>, mut ws: WebSocket, start: F) -> anyhow::Result<()>
where
    F: FnOnce(String, Option<String>) -> Fut,
    Fut: std::future::Future<Output = Result<String, ApiError>>,
{
    let first = tokio::time::timeout(Duration::from_secs(15), ws.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let hello: Value = serde_json::from_str(&text).unwrap_or_default();
    if hello["t"] != "start" {
        return Ok(());
    }
    let Some(relay) = app.relay.clone() else {
        say(&mut ws, json!({ "t": "error", "message": "This server has no relay to reach the computer through.", "final": true })).await;
        return Ok(());
    };
    let viewer = hello["viewer"].as_str().map(str::to_owned);
    let h265 = hello["h265"].as_bool().unwrap_or(false);

    // The session's own end, on this machine: it reaches the computer
    // through the relay on loopback, whichever way the computer reaches the
    // relay (UDP, or its own WebSocket).
    let mut peer = periscope_stream::peer::Peer::viewer("127.0.0.1", None, h265)?;
    let mut api = peer.rtc.sdp_api();
    let video = api.add_media(MediaKind::Video, Direction::RecvOnly, None, None, None);
    let sound = api.add_media(MediaKind::Audio, Direction::RecvOnly, None, None, None);
    let mut channels: HashMap<u16, ChannelId> = HashMap::new();
    for c in hello["channels"].as_array().into_iter().flatten() {
        let (Some(id), Some(config)) = (c["id"].as_u64(), channel_config(c)) else { continue };
        channels.insert(id as u16, api.add_channel_with_config(config));
    }
    let (offer, pending) = api.apply().ok_or_else(|| anyhow::anyhow!("no offer"))?;
    let offer = offer.to_sdp_string();

    let answer = match start(offer.clone(), viewer).await {
        Ok(answer) => answer,
        Err(ApiError(status, message)) => {
            // Signed out, not theirs, a link that's gone: not worth trying again.
            let last = matches!(status.as_u16(), 401 | 403 | 404 | 410);
            say(&mut ws, json!({ "t": "error", "message": message, "final": last })).await;
            return Ok(());
        }
    };
    let here: SocketAddr = format!("127.0.0.1:{}", relay.port).parse()?;
    let local = crate::relay::with_relays(&answer, &[here], true);
    let local: String = local.lines().filter(|l| !l.starts_with("a=x-periscope-relay:")).map(|l| format!("{l}\r\n")).collect();
    peer.rtc.sdp_api().accept_answer(pending, str0m::change::SdpAnswer::from_sdp_string(&local)?)?;
    say(&mut ws, json!({ "t": "sdp", "offer": offer, "answer": answer })).await;

    let waker = peer.waker()?;
    let (to_session, from_ws) = std::sync::mpsc::channel::<In>();
    let (control, mut control_rx) = tokio::sync::mpsc::unbounded_channel::<Message>();
    let (media, mut media_rx) = tokio::sync::mpsc::channel::<Message>(MEDIA_QUEUE);
    let session = tokio::task::spawn_blocking(move || {
        let said = control.clone();
        let mut s = Session { peer: Some(peer), video: Some(video), sound: Some(sound), channels, control: Some(control), media: Some(media) };
        if let Err(e) = s.run(&from_ws) {
            crate::log_line!("bridge: the session ended: {e:#}");
        }
        let _ = said.send(Message::Text(json!({ "t": "state", "state": "failed" }).to_string().into()));
    });

    loop {
        tokio::select! {
            biased;
            out = control_rx.recv() => match out {
                Some(m) => { if ws.send(m).await.is_err() { break; } }
                None => break,
            },
            got = ws.recv() => match got {
                Some(Ok(m)) => {
                    match parse(m) {
                        Some(Parsed::In(i)) => { if to_session.send(i).is_err() { break; } waker.wake(); }
                        Some(Parsed::Ping(at)) => { let _ = ws.send(Message::Text(json!({ "t": "pong", "at": at }).to_string().into())).await; }
                        Some(Parsed::Closed) => break,
                        None => {}
                    }
                }
                _ => break,
            },
            out = media_rx.recv() => match out {
                Some(m) => { if ws.send(m).await.is_err() { break; } }
                None => break,
            },
        }
    }
    // The browser's gone: so is the session (its loop sees the channel close).
    drop(to_session);
    waker.wake();
    let _ = session.await;
    Ok(())
}

enum Parsed {
    In(In),
    Ping(Value),
    Closed,
}

fn parse(m: Message) -> Option<Parsed> {
    match m {
        Message::Binary(b) if b.len() >= 4 && b[0] == b'D' => Some(Parsed::In(In::Data { id: u16::from_be_bytes([b[1], b[2]]), binary: b[3] == 1, data: b[4..].to_vec() })),
        Message::Text(t) => {
            let v: Value = serde_json::from_str(&t).ok()?;
            match v["t"].as_str()? {
                "open" => Some(Parsed::In(In::Open { id: v["id"].as_u64()? as u16, config: channel_config(&v)? })),
                "close" => Some(Parsed::In(In::Close(v["id"].as_u64()? as u16))),
                "key" => Some(Parsed::In(In::Key)),
                "ping" => Some(Parsed::Ping(v["at"].clone())),
                _ => None,
            }
        }
        Message::Close(_) => Some(Parsed::Closed),
        _ => None,
    }
}

/// A data channel as the browser asked for it.
fn channel_config(c: &Value) -> Option<ChannelConfig> {
    Some(ChannelConfig {
        label: c["label"].as_str()?.chars().take(200).collect(),
        ordered: c["ordered"].as_bool().unwrap_or(true),
        reliability: match c["maxRetransmits"].as_u64() {
            Some(n) => Reliability::MaxRetransmits { retransmits: n.min(u64::from(u16::MAX)) as u16 },
            None => Reliability::Reliable,
        },
        ..Default::default()
    })
}

async fn say(ws: &mut WebSocket, v: Value) {
    let _ = ws.send(Message::Text(v.to_string().into())).await;
}

/// The server's end of a bridged session.
#[derive(Default)]
struct Session {
    peer: Option<periscope_stream::peer::Peer>,
    video: Option<Mid>,
    sound: Option<Mid>,
    channels: HashMap<u16, ChannelId>,
    control: Option<tokio::sync::mpsc::UnboundedSender<Message>>,
    media: Option<tokio::sync::mpsc::Sender<Message>>,
}

impl Session {
    fn run(&mut self, from_ws: &Receiver<In>) -> anyhow::Result<()> {
        let mut peer = self.peer.take().ok_or_else(|| anyhow::anyhow!("no peer"))?;
        let control = self.control.clone().ok_or_else(|| anyhow::anyhow!("no way out"))?;
        let media = self.media.clone().ok_or_else(|| anyhow::anyhow!("no way out"))?;
        let (video, sound) = (self.video, self.sound);
        let text = |v: Value| control.send(Message::Text(v.to_string().into())).is_ok();
        let mut by_cid: HashMap<ChannelId, u16> = self.channels.iter().map(|(b, c)| (*c, *b)).collect();
        let mut owe_key = true;
        let mut asked_key: Option<Instant> = None;
        let mut dropping = false;
        // Frames a second: what the browser wants, and the most its link
        // takes (raised again while nothing's dropped).
        let mut wanted: Option<u32> = None;
        let mut cap: Option<u32> = None;
        let mut capped_at = Instant::now();
        let mut last_drop: Option<Instant> = None;
        let mut input: Option<ChannelId> = None;
        let started = Instant::now();
        let mut connected = false;
        loop {
            loop {
                match from_ws.try_recv() {
                    Ok(In::Data { id, binary, data }) => {
                        let Some(&cid) = self.channels.get(&id) else { continue };
                        // The frame rate the browser wants, held to what its link takes.
                        let data = match (binary, std::str::from_utf8(&data).ok().and_then(|t| t.strip_prefix("r ")).and_then(|r| r.trim().parse::<u32>().ok())) {
                            (false, Some(rate)) => {
                                wanted = Some(rate);
                                format!("r {}", cap.map_or(rate, |c| c.min(rate))).into_bytes()
                            }
                            _ => data,
                        };
                        if let Some(mut ch) = peer.rtc.channel(cid) {
                            let _ = ch.write(binary, &data);
                        }
                    }
                    Ok(In::Open { id, config }) => {
                        let cid = peer.rtc.direct_api().create_data_channel(config);
                        self.channels.insert(id, cid);
                        by_cid.insert(cid, id);
                    }
                    Ok(In::Close(id)) => {
                        if let Some(cid) = self.channels.remove(&id) {
                            by_cid.remove(&cid);
                            peer.rtc.direct_api().close_data_channel(cid);
                        }
                    }
                    Ok(In::Key) => owe_key = true,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => return Ok(()),
                }
            }
            if !connected && started.elapsed() > Duration::from_secs(30) {
                anyhow::bail!("the computer was never reached");
            }
            for e in peer.step(Instant::now() + Duration::from_millis(20))? {
                match e {
                    Event::Connected => {
                        connected = true;
                        text(json!({ "t": "state", "state": "connected" }));
                    }
                    Event::IceConnectionStateChange(IceConnectionState::Disconnected) if connected => {
                        text(json!({ "t": "state", "state": "disconnected" }));
                    }
                    Event::IceConnectionStateChange(IceConnectionState::Connected | IceConnectionState::Completed) if connected => {
                        text(json!({ "t": "state", "state": "connected" }));
                    }
                    Event::ChannelOpen(cid, label) => {
                        if label.starts_with("input") {
                            input = Some(cid);
                        }
                        if let Some(id) = by_cid.get(&cid) {
                            text(json!({ "t": "open", "id": id }));
                        }
                    }
                    Event::ChannelClose(cid) => {
                        if let Some(id) = by_cid.remove(&cid) {
                            self.channels.remove(&id);
                            text(json!({ "t": "close", "id": id }));
                        }
                    }
                    Event::ChannelData(d) => {
                        let Some(id) = by_cid.get(&d.id) else { continue };
                        let data = if !d.binary && Some(d.id) == input { relabel_path(&d.data) } else { d.data };
                        let mut out = Vec::with_capacity(4 + data.len());
                        out.push(b'D');
                        out.extend_from_slice(&id.to_be_bytes());
                        out.push(u8::from(d.binary));
                        out.extend_from_slice(&data);
                        if control.send(Message::Binary(out.into())).is_err() {
                            return Ok(());
                        }
                    }
                    Event::MediaData(m) if Some(m.mid) == video => {
                        let h265 = m.params.spec().codec == str0m::format::Codec::H265;
                        let key = periscope_stream::starts_fresh(&m.data, h265);
                        if !m.contiguous {
                            owe_key = true;
                        }
                        // Waiting for a keyframe after a drop: nothing else decodes.
                        if dropping && !key {
                            continue;
                        }
                        let mut out = Vec::with_capacity(10 + m.data.len());
                        out.push(b'V');
                        out.push(u8::from(key) | (u8::from(h265) << 1));
                        out.extend_from_slice(&m.time.as_micros().to_be_bytes());
                        out.extend_from_slice(&m.data);
                        match media.try_send(Message::Binary(out.into())) {
                            Ok(()) => dropping = false,
                            Err(tokio::sync::mpsc::error::TrySendError::Full(_)) => {
                                // The browser's link is behind: a fresh start
                                // when it catches up, and fewer frames a second.
                                dropping = true;
                                owe_key = true;
                                last_drop = Some(Instant::now());
                                if capped_at.elapsed() > Duration::from_secs(2) {
                                    let now = cap.or(wanted).unwrap_or(60);
                                    cap = Some((now / 2).max(SLOWEST));
                                    capped_at = Instant::now();
                                    send_rate(&mut peer, input, wanted, cap);
                                }
                            }
                            Err(_) => return Ok(()),
                        }
                    }
                    Event::MediaData(m) if Some(m.mid) == sound => {
                        let mut out = Vec::with_capacity(9 + m.data.len());
                        out.push(b'A');
                        out.extend_from_slice(&m.time.as_micros().to_be_bytes());
                        out.extend_from_slice(&m.data);
                        // Sound with no room is lost, as on a network.
                        let _ = media.try_send(Message::Binary(out.into()));
                    }
                    _ => {}
                }
            }
            // Room again for a while: back up toward what the browser wants.
            if let (Some(c), Some(w)) = (cap, wanted)
                && c < w
                && last_drop.is_none_or(|d| d.elapsed() > Duration::from_secs(5))
                && capped_at.elapsed() > Duration::from_secs(5)
            {
                cap = Some((c * 3 / 2).min(w));
                capped_at = Instant::now();
                send_rate(&mut peer, input, wanted, cap);
            }
            if owe_key
                && asked_key.is_none_or(|t| t.elapsed() > Duration::from_millis(300))
                && let Some(mid) = video
                && let Some(mut writer) = peer.rtc.writer(mid)
            {
                let _ = writer.request_keyframe(None, KeyframeRequestKind::Pli);
                asked_key = Some(Instant::now());
                owe_key = false;
            }
        }
    }
}

/// Asks the computer for the frame rate the browser wants, held to [cap].
fn send_rate(peer: &mut periscope_stream::peer::Peer, input: Option<ChannelId>, wanted: Option<u32>, cap: Option<u32>) {
    let Some(rate) = wanted.or(cap).map(|w| cap.map_or(w, |c| c.min(w))) else { return };
    if let Some(cid) = input
        && let Some(mut ch) = peer.rtc.channel(cid)
    {
        let _ = ch.write(false, format!("r {rate}").as_bytes());
    }
}

/// The computer's reports ("q {json}") with the way through as the browser
/// is reached, over HTTPS through this server, rather than the server's own.
fn relabel_path(data: &[u8]) -> Vec<u8> {
    let Ok(text) = std::str::from_utf8(data) else { return data.to_vec() };
    if !text.contains("\"path\"") {
        return data.to_vec();
    }
    text.split('\n')
        .map(|line| match line.strip_prefix("q ").and_then(|j| serde_json::from_str::<Value>(j).ok()) {
            Some(mut q) => {
                q["path"] = json!("relay-web");
                format!("q {q}")
            }
            None => line.to_owned(),
        })
        .collect::<Vec<_>>()
        .join("\n")
        .into_bytes()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_way_through_is_the_browsers() {
        let out = relabel_path(b"q {\"path\":\"relay\",\"rtt\":12}\nM 0 0 1920 1080");
        let text = String::from_utf8(out).unwrap();
        let (q, rest) = text.split_once('\n').unwrap();
        let q: Value = serde_json::from_str(q.strip_prefix("q ").unwrap()).unwrap();
        assert_eq!((q["path"].as_str(), q["rtt"].as_u64(), rest), (Some("relay-web"), Some(12), "M 0 0 1920 1080"));
        assert_eq!(relabel_path(b"h ok"), b"h ok");
    }

    #[test]
    fn a_browsers_channels_are_kept_as_asked() {
        let input = channel_config(&json!({ "label": "input?o=1" })).unwrap();
        assert_eq!((input.label.as_str(), input.ordered, input.reliability), ("input?o=1", true, Reliability::Reliable));
        let moves = channel_config(&json!({ "label": "moves", "ordered": false, "maxRetransmits": 0 })).unwrap();
        assert_eq!((moves.ordered, moves.reliability), (false, Reliability::MaxRetransmits { retransmits: 0 }));
        assert!(channel_config(&json!({})).is_none());
    }

    #[test]
    fn a_browsers_messages_are_read() {
        let Some(Parsed::In(In::Data { id, binary, data })) = parse(Message::Binary(vec![b'D', 0, 3, 1, 9, 8].into())) else { panic!() };
        assert_eq!((id, binary, data), (3, true, vec![9, 8]));
        assert!(matches!(parse(Message::Text(r#"{"t":"key"}"#.into())), Some(Parsed::In(In::Key))));
        assert!(matches!(parse(Message::Text(r#"{"t":"open","id":2,"label":"files"}"#.into())), Some(Parsed::In(In::Open { id: 2, .. }))));
        assert!(parse(Message::Binary(vec![b'D', 0].into())).is_none());
    }
}
