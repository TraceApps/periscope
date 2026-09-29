//! Opening sessions with Periscope's own agent from Dart.
//!
//! The session screen drives these exactly as it drives VNC: the same
//! pointer, key and close calls (see `vnc`), since the agent's session is
//! registered in the same table and takes the same input.

use std::sync::Arc;

use periscope_stream::{StreamUpdate, run_session};
use periscope_vnc::VncInput;
use tokio::sync::mpsc::unbounded_channel;

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use super::vnc::{LiveSession, sessions};
use crate::frb_generated::StreamSink;

fn to_bridge(update: StreamUpdate) -> BridgeEvent {
    match update {
        StreamUpdate::Connecting => BridgeEvent::Connecting,
        StreamUpdate::Connected { width, height } => BridgeEvent::Connected { width, height },
        StreamUpdate::FirstFrame => BridgeEvent::FirstFrame,
        StreamUpdate::Resized { width, height } => BridgeEvent::Resized { width, height },
        StreamUpdate::CursorDefault => BridgeEvent::CursorDefault,
        StreamUpdate::Stats {
            fps,
            kbps,
            width,
            height,
        } => BridgeEvent::Stats {
            fps,
            kbps,
            rtt_ms: None,
            codec: Some("H.264".to_owned()),
            width,
            height,
        },
        StreamUpdate::Disconnected(reason) => BridgeEvent::Disconnected { reason },
        StreamUpdate::Error(message) => BridgeEvent::Error { message },
    }
}

/// Opens a session with a machine's Periscope agent, rendering into
/// `texture_id` and streaming lifecycle events back. Every failure arrives
/// as an `Error` event, as VNC's do.
pub fn open_agent_session(
    request: SessionRequest,
    texture_id: i64,
    sink: StreamSink<BridgeEvent>,
) -> Result<(), String> {
    if let Err(message) = start(request, texture_id, sink.clone()) {
        let _ = sink.add(BridgeEvent::Error { message });
    }
    Ok(())
}

fn start(
    request: SessionRequest,
    texture_id: i64,
    sink: StreamSink<BridgeEvent>,
) -> Result<(), String> {
    if let Some(problem) = super::session::validate_session_request(request.clone()) {
        return Err(problem);
    }
    let frame_sink = sink_for(texture_id)?;
    let config = request.to_config();
    let (tx, rx) = unbounded_channel::<VncInput>();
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
                hardware,
            );
            sessions().lock().unwrap().remove(&texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;
    Ok(())
}
