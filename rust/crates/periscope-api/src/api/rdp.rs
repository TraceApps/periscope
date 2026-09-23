//! Opening and driving RDP sessions from Dart.
//!
//! Mirrors the VNC module. IronRDP's blocking client is driven on a dedicated
//! thread rather than through tokio, because the connect sequence is
//! synchronous and a thread per session is simpler than adapting it. Input is
//! handed to that thread over a channel and forwarded between reads.

use std::collections::HashMap;
use std::sync::mpsc::{Sender, channel};
use std::sync::{Mutex, OnceLock};

use periscope_rdp::{RdpInput, RdpUpdate, run_session};

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use crate::frb_generated::StreamSink;

fn sessions() -> &'static Mutex<HashMap<i64, Sender<RdpInput>>> {
    static SESSIONS: OnceLock<Mutex<HashMap<i64, Sender<RdpInput>>>> = OnceLock::new();
    SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn to_bridge(update: RdpUpdate) -> BridgeEvent {
    match update {
        RdpUpdate::Connecting => BridgeEvent::Connecting,
        RdpUpdate::Authenticating => BridgeEvent::Authenticating,
        RdpUpdate::Connected { width, height } => BridgeEvent::Connected { width, height },
        RdpUpdate::FirstFrame => BridgeEvent::FirstFrame,
        RdpUpdate::Disconnected(reason) => BridgeEvent::Disconnected { reason },
        RdpUpdate::Error(message) => BridgeEvent::Error { message },
    }
}

/// Opens an RDP session rendering into `texture_id`.
pub fn open_rdp_session(
    request: SessionRequest,
    texture_id: i64,
    sink: StreamSink<BridgeEvent>,
) -> Result<(), String> {
    if let Some(problem) = super::session::validate_session_request(request.clone()) {
        return Err(problem);
    }

    let frame_sink = sink_for(texture_id)?;
    let config = request.to_config();

    let (tx, rx) = channel::<RdpInput>();
    sessions().lock().unwrap().insert(texture_id, tx);

    std::thread::Builder::new()
        .name(format!("periscope-rdp-{texture_id}"))
        .spawn(move || {
            run_session(
                &config,
                frame_sink,
                |update| {
                    // A closed stream means Dart dropped the session.
                    let _ = sink.add(to_bridge(update));
                },
                rx,
            );
            sessions().lock().unwrap().remove(&texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;

    Ok(())
}

fn send(texture_id: i64, input: RdpInput) -> Result<(), String> {
    let guard = sessions().lock().unwrap();
    let tx = guard
        .get(&texture_id)
        .ok_or_else(|| format!("no live RDP session for texture {texture_id}"))?;
    tx.send(input).map_err(|_| "session has ended".to_owned())
}

/// Pointer position in remote desktop coordinates.
pub fn send_rdp_pointer(texture_id: i64, x: u16, y: u16) -> Result<(), String> {
    send(texture_id, RdpInput::PointerMove { x, y })
}

/// Mouse button: 0 left, 1 middle, 2 right.
pub fn send_rdp_button(texture_id: i64, button: u8, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Button { button, down })
}

/// Wheel rotation. 120 units is one notch; positive is away from the user.
pub fn send_rdp_wheel(texture_id: i64, vertical: bool, units: i16) -> Result<(), String> {
    send(texture_id, RdpInput::Wheel { vertical, units })
}

/// A physical key as a PS/2 set 1 scancode, extended keys as `0xE0xx`.
pub fn send_rdp_key(texture_id: i64, scancode: u16, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Key { scancode, down })
}

/// A character with no physical key behind it, such as soft-keyboard text.
pub fn send_rdp_unicode(texture_id: i64, codepoint: u32, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Unicode { codepoint, down })
}

/// Ends a session. Dropping the sender is what stops the session thread.
pub fn close_rdp_session(texture_id: i64) -> Result<(), String> {
    sessions().lock().unwrap().remove(&texture_id);
    Ok(())
}
