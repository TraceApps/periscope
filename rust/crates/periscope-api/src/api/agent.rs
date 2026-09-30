//! Opening sessions with Periscope's own agent from Dart.
//!
//! The session screen drives these exactly as it drives VNC: the same
//! pointer, key and close calls (see `vnc`), since the agent's session is
//! registered in the same table and takes the same input.

use std::sync::Arc;

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

use periscope_stream::identity::Identity;
use periscope_stream::{Control, Me, StreamUpdate, run_session};
use tokio::sync::mpsc::UnboundedSender;
use periscope_vnc::VncInput;
use tokio::sync::mpsc::unbounded_channel;

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use super::vnc::{LiveSession, sessions};
use crate::frb_generated::StreamSink;

/// Each session's controls (which monitor to show), by texture.
fn controls() -> &'static Mutex<HashMap<i64, UnboundedSender<Control>>> {
    static CONTROLS: OnceLock<Mutex<HashMap<i64, UnboundedSender<Control>>>> = OnceLock::new();
    CONTROLS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Shows one of the machine's monitors (from 0), or all of them for a
/// negative [index]. The agent then sends just that picture.
#[flutter_rust_bridge::frb(sync)]
pub fn show_agent_monitor(texture_id: i64, index: i32) -> Result<(), String> {
    control(texture_id, Control::ShowMonitor(u16::try_from(index).ok()))
}

fn control(texture_id: i64, c: Control) -> Result<(), String> {
    controls()
        .lock()
        .unwrap()
        .get(&texture_id)
        .ok_or_else(|| "no live session".to_owned())?
        .send(c)
        .map_err(|_| "session has ended".to_owned())
}

/// The refresh rate of the screen the session is on: the agent sends up to
/// that many frames a second (fewer when this device can't decode them, or
/// the remote monitor makes fewer).
#[flutter_rust_bridge::frb(sync)]
pub fn set_agent_display_rate(texture_id: i64, rate: u32) -> Result<(), String> {
    control(texture_id, Control::DisplayRate(rate))
}

/// The size of the screen an agent session is on, in its pixels, times
/// how far it's zoomed in (see [Control::DisplaySize]).
#[flutter_rust_bridge::frb(sync)]
pub fn set_agent_display_size(texture_id: i64, width: u32, height: u32) -> Result<(), String> {
    control(texture_id, Control::DisplaySize(width, height))
}

/// Sound on or off for an agent session, without reconnecting.
pub(crate) fn set_sound(texture_id: i64, on: bool) -> Result<(), String> {
    control(texture_id, Control::Sound(on))
}

/// Pauses the picture while the session can't be seen (the app in the
/// background, or another tab in front), and starts it again.
#[flutter_rust_bridge::frb(sync)]
pub fn set_agent_paused(texture_id: i64, paused: bool) -> Result<(), String> {
    control(texture_id, Control::Paused(paused))
}

/// A new identity for this device, to keep (it holds a private key: keep it
/// with the app's secrets) and pass to every [open_agent_session].
pub fn new_agent_identity() -> Result<String, String> {
    Identity::generate()
        .map(|id| id.to_text())
        .map_err(|e| format!("{e:#}"))
}

/// Ways in, when the agent asks (see `BridgeEvent::AgentAuth`).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_pair(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::Pair)
}

/// The code the computer shows while pairing, as typed.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_pair_code(texture_id: i64, code: String) -> Result<(), String> {
    control(texture_id, Control::PairCode(code))
}

#[flutter_rust_bridge::frb(sync)]
pub fn agent_allow_once(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::Once)
}

/// The computer's password, and whether to pair this device with it.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_password(texture_id: i64, password: String, remember: bool) -> Result<(), String> {
    control(texture_id, Control::Password { password, remember })
}

#[flutter_rust_bridge::frb(sync)]
pub fn agent_one_time_code(texture_id: i64, code: String) -> Result<(), String> {
    control(texture_id, Control::OneTime(code))
}

/// Whether to go on with a computer that isn't the one remembered.
#[flutter_rust_bridge::frb(sync)]
pub fn answer_agent_certificate(texture_id: i64, trust: bool) -> Result<(), String> {
    control(texture_id, Control::Trust(trust))
}

/// The Periscope Server's answer to the session's offer (its `AgentOffer`
/// event), or why there isn't one.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_server_answer(texture_id: i64, answer: Option<String>, error: Option<String>) -> Result<(), String> {
    control(
        texture_id,
        Control::Answer(answer.ok_or_else(|| error.unwrap_or_else(|| "the server didn't answer".to_owned()))),
    )
}

fn to_bridge(update: StreamUpdate) -> BridgeEvent {
    match update {
        StreamUpdate::Connecting => BridgeEvent::Connecting,
        StreamUpdate::Connected { width, height } => BridgeEvent::Connected { width, height },
        StreamUpdate::FirstFrame => BridgeEvent::FirstFrame,
        StreamUpdate::Resized { width, height } => BridgeEvent::Resized { width, height },
        StreamUpdate::Cursor(cursor) => cursor.into(),
        StreamUpdate::Stats {
            fps,
            kbps,
            width,
            height,
            decoder,
        } => BridgeEvent::Stats {
            fps,
            kbps,
            rtt_ms: None,
            codec: Some(decoder),
            width,
            height,
        },
        StreamUpdate::Monitors(list) => BridgeEvent::Monitors {
            monitors: list
                .into_iter()
                .map(|m| super::session::BridgeMonitor {
                    x: m.x,
                    y: m.y,
                    width: m.width,
                    height: m.height,
                })
                .collect(),
        },
        StreamUpdate::Clipboard(text) => BridgeEvent::Clipboard { text },
        StreamUpdate::Auth {
            state,
            methods,
            code,
        } => BridgeEvent::AgentAuth {
            state,
            methods,
            code,
        },
        StreamUpdate::Certificate {
            fingerprint,
            previous,
        } => BridgeEvent::Certificate {
            sha256: fingerprint,
            subject: "Periscope Agent".to_owned(),
            issuer: "Periscope Agent".to_owned(),
            not_after: String::new(),
            previous: Some(previous),
        },
        StreamUpdate::Trusted(sha256) => BridgeEvent::AgentTrusted { sha256 },
        StreamUpdate::Offer(sdp) => BridgeEvent::AgentOffer { sdp },
        StreamUpdate::About(a) => BridgeEvent::AgentAbout {
            os_id: a.id,
            os_name: a.name,
            os_version: a.version,
            kernel: a.kernel,
            arch: a.arch,
            host: a.host,
            desktop: a.desktop,
            session: a.session,
            gpu: a.gpu,
            encoder: a.encoder,
        },
        StreamUpdate::Disconnected(reason) => BridgeEvent::Disconnected { reason },
        StreamUpdate::Error(message) => BridgeEvent::Error { message },
    }
}

/// Opens a session with a machine's Periscope agent, rendering into
/// `texture_id` and streaming lifecycle events back. Every failure arrives
/// as an `Error` event, as VNC's do.
///
/// `identity` is this device's, from [new_agent_identity] and kept by the
/// app (pairing lasts as long as it does); `device_name` is what the
/// computer shows when it asks about this device. With `via_server`, the
/// request's host is a Periscope Server's: the session sends an
/// `AgentOffer` event for the app to take there, and waits for
/// [agent_server_answer].
pub fn open_agent_session(
    request: SessionRequest,
    texture_id: i64,
    identity: String,
    device_name: String,
    via_server: bool,
    sink: StreamSink<BridgeEvent>,
) -> Result<(), String> {
    let me = Me {
        identity: Identity::from_text(&identity),
        name: device_name,
        via_server,
    };
    if let Err(message) = start(request, texture_id, sink.clone(), me) {
        let _ = sink.add(BridgeEvent::Error { message });
    }
    Ok(())
}

fn start(
    request: SessionRequest,
    texture_id: i64,
    sink: StreamSink<BridgeEvent>,
    me: Me,
) -> Result<(), String> {
    if let Some(problem) = super::session::validate_session_request(request.clone()) {
        return Err(problem);
    }
    let frame_sink = sink_for(texture_id)?;
    let config = request.to_config();
    let (tx, rx) = unbounded_channel::<VncInput>();
    let (control_tx, control_rx) = unbounded_channel::<Control>();
    controls().lock().unwrap().insert(texture_id, control_tx);
    sessions()
        .lock()
        .unwrap()
        .insert(texture_id, Arc::new(LiveSession { input: tx }));

    std::thread::Builder::new()
        .name(format!("periscope-agent-{texture_id}"))
        .spawn(move || {
            let hardware = config.hardware_decode;
            run_session(
                &config,
                frame_sink,
                |update| {
                    let _ = sink.add(to_bridge(update));
                },
                rx,
                control_rx,
                hardware,
                me,
            );
            sessions().lock().unwrap().remove(&texture_id);
            controls().lock().unwrap().remove(&texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;
    Ok(())
}
