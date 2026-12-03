//! Opening and driving RDP sessions from Dart.
//!
//! Mirrors the VNC module. IronRDP's blocking client is driven on a dedicated
//! thread rather than through tokio, because the connect sequence is
//! synchronous and a thread per session is simpler than adapting it. Input is
//! handed to that thread over a channel and forwarded between reads.

use std::collections::HashMap;
use std::sync::mpsc::{Sender, channel};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use periscope_rdp::{FileClipEvent, RdpInput, RdpUpdate, ServerPlatform, run_session_with_audio};

use super::session::{BridgeEvent, BridgeRemoteFile, BridgeTransfer, SessionRequest};
use super::texture::sink_for;
use crate::frb_generated::StreamSink;

fn sessions() -> &'static Mutex<HashMap<i64, Sender<RdpInput>>> {
    static SESSIONS: OnceLock<Mutex<HashMap<i64, Sender<RdpInput>>>> = OnceLock::new();
    SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Each session's mute switch, for those playing sound.
fn mutes() -> &'static Mutex<HashMap<i64, Arc<AtomicBool>>> {
    static MUTES: OnceLock<Mutex<HashMap<i64, Arc<AtomicBool>>>> = OnceLock::new();
    MUTES.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Mutes or unmutes an RDP session's sound; an error when it has none.
pub(crate) fn set_muted(texture_id: i64, muted: bool) -> Result<(), String> {
    mutes()
        .lock()
        .unwrap()
        .get(&texture_id)
        .ok_or_else(|| "this session has no sound".to_owned())?
        .store(muted, Ordering::Relaxed);
    Ok(())
}

/// Mutes or unmutes an RDP session's microphone (see
/// [RdpInput::MicMuted]).
pub(crate) fn set_mic_muted(texture_id: i64, muted: bool) -> Result<(), String> {
    send(texture_id, RdpInput::MicMuted(muted))
}

/// Sessions paused on a certificate question, waiting for Dart's answer.
fn prompts() -> &'static Mutex<HashMap<i64, Sender<bool>>> {
    static PROMPTS: OnceLock<Mutex<HashMap<i64, Sender<bool>>>> = OnceLock::new();
    PROMPTS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// How long a session waits for the user to decide about a certificate.
/// Long enough to go and compare the fingerprint on the host itself.
const CERTIFICATE_DECISION_TIMEOUT: Duration = Duration::from_secs(300);

fn to_bridge(update: RdpUpdate) -> BridgeEvent {
    match update {
        RdpUpdate::Connecting => BridgeEvent::Connecting,
        RdpUpdate::Authenticating => BridgeEvent::Authenticating,
        RdpUpdate::Connected { width, height } => BridgeEvent::Connected { width, height },
        RdpUpdate::FirstFrame => BridgeEvent::FirstFrame,
        RdpUpdate::Disconnected(reason) => BridgeEvent::Disconnected { reason },
        RdpUpdate::Error(message) => BridgeEvent::Error { message },
        RdpUpdate::Clipboard(text) => BridgeEvent::Clipboard { text },
        RdpUpdate::Cursor(cursor) => cursor.into(),
        RdpUpdate::Resized { width, height } => BridgeEvent::Resized { width, height },
        RdpUpdate::Monitors(rects) => BridgeEvent::Monitors {
            monitors: rects
                .into_iter()
                .map(|r| super::session::BridgeMonitor {
                    x: r.x,
                    y: r.y,
                    width: r.width,
                    height: r.height,
                })
                .collect(),
        },
        RdpUpdate::Platform(os) => BridgeEvent::ServerPlatform {
            platform: match os.platform {
                ServerPlatform::Windows => "windows",
                ServerPlatform::Unix => "unix",
                ServerPlatform::Mac => "mac",
                ServerPlatform::Other => "other",
            }
            .to_owned(),
            windows_build: os.windows_build.map(u32::from),
        },
        RdpUpdate::Stats(stats) => stats.into(),
        RdpUpdate::Microphone(open) => BridgeEvent::Microphone { open },
        RdpUpdate::MicrophoneFailed => BridgeEvent::MicrophoneFailed,
        RdpUpdate::Files(FileClipEvent::Supported(supported)) => {
            BridgeEvent::FilesSupported { supported }
        }
        RdpUpdate::Files(FileClipEvent::RemoteFiles(files)) => BridgeEvent::RemoteFiles {
            files: files
                .into_iter()
                .map(|f| BridgeRemoteFile {
                    path: f.path,
                    size: f.size,
                    directory: f.directory,
                })
                .collect(),
        },
        RdpUpdate::Files(FileClipEvent::Offered(ok)) => BridgeEvent::FilesOffered { ok },
        RdpUpdate::Files(FileClipEvent::LocalCopy(paths)) => BridgeEvent::RemoteFilesHere { paths },
        RdpUpdate::Files(FileClipEvent::Progress(p)) => BridgeEvent::FileTransfer {
            progress: BridgeTransfer {
                upload: p.upload,
                done: p.done,
                total: p.total,
                files_done: p.files_done,
                files_total: p.files_total,
                finished: p.finished,
                error: p.error,
                root: p.root,
                saved: p.saved,
            },
        },
    }
}

/// Opens an RDP session rendering into `texture_id`.
///
/// Every failure, including a request that fails validation, arrives as an
/// `Error` event on the stream. flutter_rust_bridge delivers this function's
/// own `Err` on a future the Dart side does not await, so returning one left
/// the session screen at "Connecting" forever.
pub fn open_rdp_session(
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

    let (tx, rx) = channel::<RdpInput>();
    sessions().lock().unwrap().insert(texture_id, tx);
    let audio = config.play_audio.then(|| {
        let muted = Arc::new(AtomicBool::new(false));
        mutes().lock().unwrap().insert(texture_id, muted.clone());
        periscope_rdp::muteable_audio(muted)
    });
    let previous = request.certificate_pin.clone();

    std::thread::Builder::new()
        .name(format!("periscope-rdp-{texture_id}"))
        .spawn(move || {
            let events = sink.clone();
            let told = sink.clone();
            crate::guarded::guarded(|| run_session_with_audio(
                &config,
                frame_sink,
                |update| {
                    // A closed stream means Dart dropped the session.
                    let _ = events.add(to_bridge(update));
                },
                |certificate| {
                    let (answer_tx, answer_rx) = channel::<bool>();
                    prompts().lock().unwrap().insert(texture_id, answer_tx);
                    let asked = sink.add(BridgeEvent::Certificate {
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
                },
                rx,
                audio,
            ), |message| {
                let _ = told.add(BridgeEvent::Error { message });
            });
            sessions().lock().unwrap().remove(&texture_id);
            mutes().lock().unwrap().remove(&texture_id);
            prompts().lock().unwrap().remove(&texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;

    Ok(())
}

/// Input calls are synchronous (`frb(sync)`): each only queues onto the
/// session's channel, and running them on the bridge's thread pool let a
/// key's release overtake its press. The remote then saw a key held down and
/// repeated it, typing one letter many times.
fn send(texture_id: i64, input: RdpInput) -> Result<(), String> {
    let guard = sessions().lock().unwrap();
    let tx = guard
        .get(&texture_id)
        .ok_or_else(|| format!("no live RDP session for texture {texture_id}"))?;
    tx.send(input).map_err(|_| "session has ended".to_owned())
}

/// Pointer position in remote desktop coordinates.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_pointer(texture_id: i64, x: u16, y: u16) -> Result<(), String> {
    send(texture_id, RdpInput::PointerMove { x, y })
}

/// The mouse moved by [dx], [dy] while captured for a game: relative
/// movement where the server takes it, else the pointer moved by as much.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_move_by(texture_id: i64, dx: i32, dy: i32) -> Result<(), String> {
    send(texture_id, RdpInput::PointerMoveBy { dx, dy, at: None })
}

/// Mouse button: 0 left, 1 middle, 2 right, 3 back, 4 forward.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_button(texture_id: i64, button: u8, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Button { button, down })
}

/// Wheel rotation. 120 units is one notch; positive is away from the user.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_wheel(texture_id: i64, vertical: bool, units: i16) -> Result<(), String> {
    send(texture_id, RdpInput::Wheel { vertical, units })
}

/// A physical key as a PS/2 set 1 scancode, extended keys as `0xE0xx`.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_key(texture_id: i64, scancode: u16, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Key { scancode, down })
}

/// A character with no physical key behind it, such as soft-keyboard text.
/// Releases a typed key once more, in case the first release reached the
/// desktop before its press; see `RdpInput::ReleaseAgain`.
#[flutter_rust_bridge::frb(sync)]
pub fn release_rdp_key_again(texture_id: i64, scancode: u16) -> Result<(), String> {
    send(texture_id, RdpInput::ReleaseAgain { scancode })
}

#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_unicode(texture_id: i64, codepoint: u32, down: bool) -> Result<(), String> {
    send(texture_id, RdpInput::Unicode { codepoint, down })
}

/// Asks the server to resize the desktop to `width` x `height` pixels at
/// `scale` percent. Servers without dynamic resize ignore it.
#[flutter_rust_bridge::frb(sync)]
pub fn resize_rdp_desktop(
    texture_id: i64,
    width: u32,
    height: u32,
    scale: Option<u32>,
) -> Result<(), String> {
    send(
        texture_id,
        RdpInput::Resize {
            width,
            height,
            scale,
        },
    )
}

/// Offers local clipboard text to the server.
#[flutter_rust_bridge::frb(sync)]
pub fn send_rdp_clipboard(texture_id: i64, text: String) -> Result<(), String> {
    send(texture_id, RdpInput::Clipboard(text))
}

/// Saves the files the remote copied (see `BridgeEvent::RemoteFiles`) into
/// `dir`. Progress arrives as `BridgeEvent::FileTransfer`.
#[flutter_rust_bridge::frb(sync)]
pub fn save_rdp_files(texture_id: i64, dir: String) -> Result<(), String> {
    send(texture_id, RdpInput::SaveFiles(dir))
}

/// Stops saving the remote's files.
#[flutter_rust_bridge::frb(sync)]
pub fn cancel_rdp_files(texture_id: i64) -> Result<(), String> {
    send(texture_id, RdpInput::CancelFiles)
}

/// Puts local files on the remote's clipboard, to paste there.
#[flutter_rust_bridge::frb(sync)]
pub fn offer_rdp_files(texture_id: i64, paths: Vec<String>) -> Result<(), String> {
    send(texture_id, RdpInput::OfferFiles(paths))
}

/// Answers a `BridgeEvent::Certificate` question.
pub fn answer_rdp_certificate(texture_id: i64, trust: bool) -> Result<(), String> {
    let tx = prompts()
        .lock()
        .unwrap()
        .remove(&texture_id)
        .ok_or_else(|| "no certificate question is waiting".to_owned())?;
    tx.send(trust).map_err(|_| "session has ended".to_owned())
}

/// Ends a session. Dropping the senders is what stops the session thread,
/// including one paused on a certificate question.
pub fn close_rdp_session(texture_id: i64) -> Result<(), String> {
    sessions().lock().unwrap().remove(&texture_id);
    prompts().lock().unwrap().remove(&texture_id);
    Ok(())
}
