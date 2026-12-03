//! Opening and driving VNC sessions from Dart.
//!
//! Each session owns a thread with its own single-threaded tokio runtime.
//! Sessions are independent and few, so a runtime per session is simpler than
//! a shared executor and keeps one stalled connection from affecting another.

use std::collections::HashMap;
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use periscope_vnc::{VncInput, VncUpdate, run_session};
use tokio::sync::mpsc::{UnboundedSender, unbounded_channel};

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use crate::frb_generated::StreamSink;

pub(crate) struct LiveSession {
    pub(crate) input: UnboundedSender<VncInput>,
    /// An agent session's, rung with each input so it goes at once.
    pub(crate) bell: Option<Arc<periscope_stream::peer::Bell>>,
}

impl LiveSession {
    fn send(&self, ev: VncInput) -> Result<(), String> {
        self.input.send(ev).map_err(|_| "session has ended".to_owned())?;
        if let Some(b) = &self.bell {
            b.ring();
        }
        Ok(())
    }
}

/// Live sessions by texture. The agent's sessions (see `agent`) are here
/// too, since they take the same input.
pub(crate) fn sessions() -> &'static Mutex<HashMap<i64, Arc<LiveSession>>> {
    static SESSIONS: OnceLock<Mutex<HashMap<i64, Arc<LiveSession>>>> = OnceLock::new();
    SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Certificate decisions the session is waiting on, by texture.
fn prompts() -> &'static Mutex<HashMap<i64, Sender<bool>>> {
    static PROMPTS: OnceLock<Mutex<HashMap<i64, Sender<bool>>>> = OnceLock::new();
    PROMPTS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// As RDP's: long enough to go and compare the fingerprint on the server.
const CERTIFICATE_DECISION_TIMEOUT: Duration = Duration::from_secs(300);

fn to_bridge(update: VncUpdate) -> BridgeEvent {
    match update {
        VncUpdate::Connecting => BridgeEvent::Connecting,
        VncUpdate::Authenticating => BridgeEvent::Authenticating,
        VncUpdate::Connected { width, height } => BridgeEvent::Connected { width, height },
        VncUpdate::FirstFrame => BridgeEvent::FirstFrame,
        VncUpdate::Resized { width, height } => BridgeEvent::Resized { width, height },
        VncUpdate::Clipboard(text) => BridgeEvent::Clipboard { text },
        VncUpdate::Cursor(cursor) => cursor.into(),
        VncUpdate::Bell => BridgeEvent::Bell,
        VncUpdate::Disconnected(reason) => BridgeEvent::Disconnected { reason },
        VncUpdate::Error(message) => BridgeEvent::Error { message },
        VncUpdate::ServerVersion(version) => BridgeEvent::ServerVersion { version },
        VncUpdate::Stats(stats) => stats.into(),
        VncUpdate::DesktopName(name) => BridgeEvent::DesktopName { name },
        VncUpdate::Monitors(monitors) => BridgeEvent::Monitors {
            monitors: monitors
                .into_iter()
                .map(|(x, y, width, height)| super::session::BridgeMonitor {
                    x: x.into(),
                    y: y.into(),
                    width: width.into(),
                    height: height.into(),
                })
                .collect(),
        },
        VncUpdate::Security {
            encrypted,
            verified,
        } => BridgeEvent::Security {
            encrypted,
            verified,
        },
    }
}

/// Opens a VNC session, rendering into `texture_id` and streaming lifecycle
/// events back to Dart.
///
/// Returns once the session has been started; the stream stays open until the
/// session ends.
///
/// Every failure, including a request that fails validation, arrives as an
/// `Error` event on the stream. flutter_rust_bridge delivers this function's
/// own `Err` on a future the Dart side does not await, so returning one left
/// the session screen at "Connecting" forever.
pub fn open_vnc_session(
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
        .insert(texture_id, Arc::new(LiveSession { input: tx, bell: None }));

    std::thread::Builder::new()
        .name(format!("periscope-vnc-{texture_id}"))
        .spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            {
                Ok(r) => r,
                Err(e) => {
                    let _ = sink.add(BridgeEvent::Error {
                        message: format!("could not start runtime: {e}"),
                    });
                    return;
                }
            };

            let previous = config.certificate_pin.clone();
            let asker = sink.clone();
            // Asked only for VeNCrypt with a certificate that isn't the
            // pinned one; the session waits before sending any password.
            let trust = Box::new(move |certificate: &periscope_core::tls::ServerCertificate| {
                let (answer_tx, answer_rx) = channel::<bool>();
                prompts().lock().unwrap().insert(texture_id, answer_tx);
                let asked = asker.add(BridgeEvent::Certificate {
                    sha256: certificate.sha256.clone(),
                    subject: certificate.subject.clone(),
                    issuer: certificate.issuer.clone(),
                    not_after: certificate.not_after.clone(),
                    previous: previous.clone(),
                });
                // No answer, a closed session or a timeout all mean no.
                let trusted = asked.is_ok()
                    && answer_rx
                        .recv_timeout(CERTIFICATE_DECISION_TIMEOUT)
                        .unwrap_or(false);
                prompts().lock().unwrap().remove(&texture_id);
                trusted
            });

            let told = sink.clone();
            crate::guarded::guarded(
                || {
                    runtime.block_on(async move {
                        run_session(
                            &config,
                            frame_sink,
                            |update| {
                                // A closed stream means Dart dropped the session, so
                                // there is nobody left to tell.
                                let _ = sink.add(to_bridge(update));
                            },
                            rx,
                            trust,
                        )
                        .await;
                    })
                },
                |message| {
                    let _ = told.add(BridgeEvent::Error { message });
                },
            );

            sessions().lock().unwrap().remove(&texture_id);
            prompts().lock().unwrap().remove(&texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;

    Ok(())
}

fn live(texture_id: i64) -> Result<Arc<LiveSession>, String> {
    sessions()
        .lock()
        .unwrap()
        .get(&texture_id)
        .cloned()
        .ok_or_else(|| format!("no live session for texture {texture_id}"))
}

/// Pointer position and button mask, in remote framebuffer coordinates.
/// Bits 0 to 2 left, middle, right; 3 to 6 the wheel; 7 back; 8 forward.
#[flutter_rust_bridge::frb(sync)]
pub fn send_pointer(texture_id: i64, x: u16, y: u16, buttons: u16) -> Result<(), String> {
    live(texture_id)?.send(VncInput::PointerMove { x, y, buttons })
}

/// A key press or release, as an X11 keysym, with the key's XT scancode in
/// QEMU's form (0 when unknown) for servers that take it.
#[flutter_rust_bridge::frb(sync)]
pub fn send_key(texture_id: i64, keysym: u32, down: bool, keycode: u32) -> Result<(), String> {
    live(texture_id)?.send(VncInput::Key { keysym, down, keycode })
}

/// Offers local clipboard text to the server.
#[flutter_rust_bridge::frb(sync)]
pub fn send_vnc_clipboard(texture_id: i64, text: String) -> Result<(), String> {
    live(texture_id)?.send(VncInput::Clipboard(text))
}

/// Asks the server to make the remote desktop this size, where it allows
/// that (a virtual desktop such as TigerVNC's; a real screen can't change).
#[flutter_rust_bridge::frb(sync)]
pub fn resize_vnc_desktop(texture_id: i64, width: u16, height: u16) -> Result<(), String> {
    live(texture_id)?.send(VncInput::Resize { width, height })
}

/// The user's decision on a VNC server's certificate (see
/// `BridgeEvent::Certificate`).
pub fn answer_vnc_certificate(texture_id: i64, trust: bool) -> Result<(), String> {
    let answer = prompts()
        .lock()
        .unwrap()
        .remove(&texture_id)
        .ok_or_else(|| "no certificate question is waiting".to_owned())?;
    answer
        .send(trust)
        .map_err(|_| "the session stopped waiting".to_owned())
}

/// Ends a session. Dropping the input channel unblocks the session loop.
pub fn close_vnc_session(texture_id: i64) -> Result<(), String> {
    sessions().lock().unwrap().remove(&texture_id);
    // A certificate question still open is answered no, so the session
    // stops waiting.
    prompts().lock().unwrap().remove(&texture_id);
    Ok(())
}
