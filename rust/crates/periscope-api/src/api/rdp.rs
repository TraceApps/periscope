//! Opening RDP sessions from Dart.
//!
//! Mirrors the VNC module. IronRDP's blocking client is driven on a dedicated
//! thread rather than through tokio, because the connect sequence is
//! synchronous and a thread per session is simpler than adapting it.

use periscope_rdp::{RdpUpdate, run_session};

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use crate::frb_generated::StreamSink;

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

    std::thread::Builder::new()
        .name(format!("periscope-rdp-{texture_id}"))
        .spawn(move || {
            run_session(&config, frame_sink, |update| {
                // A closed stream means Dart dropped the session.
                let _ = sink.add(to_bridge(update));
            });
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;

    Ok(())
}
