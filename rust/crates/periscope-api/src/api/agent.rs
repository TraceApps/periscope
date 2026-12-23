//! Opening sessions with Periscope's own agent from Dart.
//!
//! The session screen drives these exactly as it drives VNC: the same
//! pointer, key and close calls (see `vnc`), since the agent's session is
//! registered in the same table and takes the same input.

use std::sync::Arc;

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

use periscope_stream::files::FilesLink;
use periscope_stream::identity::Identity;
use periscope_stream::{Control, Me, StreamUpdate, run_session};
use tokio::sync::mpsc::UnboundedSender;
use periscope_vnc::VncInput;
use tokio::sync::mpsc::unbounded_channel;

use super::session::{BridgeEvent, SessionRequest};
use super::texture::sink_for;
use super::vnc::{LiveSession, sessions};
use crate::frb_generated::StreamSink;

/// A session's controls, and its bell, rung with each so the session acts
/// on it at once rather than on its loop's next turn.
#[derive(Clone)]
pub(crate) struct ControlLine {
    tx: UnboundedSender<Control>,
    bell: Arc<periscope_stream::peer::Bell>,
}

impl ControlLine {
    pub(crate) fn send(&self, c: Control) -> Result<(), ()> {
        self.tx.send(c).map_err(|_| ())?;
        self.bell.ring();
        Ok(())
    }
    // The controller watch's (gamepads.rs), which Android doesn't have.
    #[cfg_attr(target_os = "android", allow(dead_code))]
    pub(crate) fn is_closed(&self) -> bool {
        self.tx.is_closed()
    }
}

/// Each session's controls (which monitor to show), by texture.
fn controls() -> &'static Mutex<HashMap<i64, ControlLine>> {
    static CONTROLS: OnceLock<Mutex<HashMap<i64, ControlLine>>> = OnceLock::new();
    CONTROLS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Whether each session takes this computer's controllers now (its tab in
/// front, not View Only), by texture; off until the app says. Linux's and
/// Windows' (see gamepads.rs); Android's are the app's own.
#[cfg(not(target_os = "android"))]
fn pads_on() -> &'static Mutex<HashMap<i64, Arc<std::sync::atomic::AtomicBool>>> {
    static ON: OnceLock<Mutex<HashMap<i64, Arc<std::sync::atomic::AtomicBool>>>> = OnceLock::new();
    ON.get_or_init(|| Mutex::new(HashMap::new()))
}

/// The video codec to ask for in the next sessions: "h264", or "auto" for
/// H.265 where this device decodes it in hardware and the computer encodes it.
/// Live sessions are told too, and the computer changes what it sends
/// where it can (H.265 only where the session offered it).
#[flutter_rust_bridge::frb(sync)]
pub fn set_video_codec(pref: String) {
    periscope_stream::set_video_codec(&pref);
    for c in controls().lock().unwrap().values() {
        let _ = c.send(Control::Codec);
    }
}

/// Frame Pacing for every agent session, live and to come: how long a
/// picture may wait, in milliseconds, to even out a bumpy network (0 shows
/// each as it comes; Game Mode always does).
#[flutter_rust_bridge::frb(sync)]
pub fn set_frame_pacing(ms: u32) {
    periscope_stream::set_frame_pacing(ms);
}

/// Starts feeding a recording what an agent session receives, or stops
/// (None). An error when there's no such session.
pub(crate) fn record(texture_id: i64, tap: Option<periscope_stream::record::RecordTap>) -> Result<(), String> {
    control(texture_id, Control::Record(tap))
}

/// Whether the session takes this computer's controllers now: only while
/// its tab is in front and it isn't View Only, so a controller plays on one
/// computer at a time, and never while only watching. Off unplugs them
/// there.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_gamepads_on(texture_id: i64, enabled: bool) {
    #[cfg(not(target_os = "android"))]
    if let Some(flag) = pads_on().lock().unwrap().get(&texture_id) {
        flag.store(enabled, std::sync::atomic::Ordering::Relaxed);
    }
    #[cfg(target_os = "android")]
    let _ = (texture_id, enabled);
}

/// Each session's files (see periscope_stream::files), by texture.
fn links() -> &'static Mutex<HashMap<i64, Arc<FilesLink>>> {
    static LINKS: OnceLock<Mutex<HashMap<i64, Arc<FilesLink>>>> = OnceLock::new();
    LINKS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn link(texture_id: i64) -> Result<Arc<FilesLink>, String> {
    links().lock().unwrap().get(&texture_id).cloned().ok_or_else(|| "no live session".to_owned())
}

/// A request about the computer's files, in JSON (the agent's files.rs
/// has them: home, list, mkdir, rename, delete); its answer, in JSON.
/// Waits for it.
pub fn agent_files_ask(texture_id: i64, request: String) -> Result<String, String> {
    let request = serde_json::from_str(&request).map_err(|e| e.to_string())?;
    link(texture_id)?.ask(request).map(|v| v.to_string())
}

/// A file being fetched from the computer: its id, and its size.
pub struct AgentFileRead {
    pub id: u32,
    pub size: i64,
}

/// Starts fetching [path] from the computer.
pub fn agent_files_start_read(texture_id: i64, path: String) -> Result<AgentFileRead, String> {
    let (id, size) = link(texture_id)?.start_read(&path)?;
    Ok(AgentFileRead { id, size: size as i64 })
}

/// Whether a transfer's [error] is the other end's person stopping it (a
/// phone being helped, periscope_stream::host_files), not a failure.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_files_stopped_there(error: String) -> bool {
    error == periscope_stream::host_files::STOPPED
}

/// The next part of a file being fetched; none once it's all come. Waits
/// for it.
pub fn agent_files_read_chunk(texture_id: i64, id: u32) -> Result<Option<Vec<u8>>, String> {
    link(texture_id)?.read_chunk(id)
}

/// Starts sending a file to [path] on the computer ([size] bytes, when
/// known): its id.
pub fn agent_files_start_write(texture_id: i64, path: String, size: Option<i64>) -> Result<u32, String> {
    link(texture_id)?.start_write(&path, size.and_then(|s| u64::try_from(s).ok()))
}

/// The next part of a file being sent; waits while the session has enough
/// in hand.
pub fn agent_files_write_chunk(texture_id: i64, id: u32, data: Vec<u8>) -> Result<(), String> {
    link(texture_id)?.write_chunk(id, &data)
}

/// The file sent is whole; waits until the computer has it in place.
pub fn agent_files_end_write(texture_id: i64, id: u32) -> Result<(), String> {
    link(texture_id)?.end_write(id)
}

/// Remote Printing for this session: printouts from the computer come
/// here (AgentPrinted), or no longer; kept for each connection after.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_printing(texture_id: i64, on: bool) -> Result<(), String> {
    link(texture_id)?.set_printing(on);
    Ok(())
}

/// A picture copied here (PNG) onto the agent's computer's clipboard.
/// Waits until it's there.
pub fn agent_clipboard_image(texture_id: i64, png: Vec<u8>) -> Result<(), String> {
    link(texture_id)?.send_image(&png)
}

/// The mouse moved this far while captured (Android's pointer capture), as
/// the mouse reported it.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_move_by(texture_id: i64, dx: f64, dy: f64) -> Result<(), String> {
    if !dx.is_finite() || !dy.is_finite() {
        return Ok(());
    }
    control(texture_id, Control::MoveBy(dx.clamp(-10_000.0, 10_000.0) as f32, dy.clamp(-10_000.0, 10_000.0) as f32))
}

/// A phone or tablet's own button, for one being helped: "back", "home",
/// "recents" or "notifications".
#[flutter_rust_bridge::frb(sync)]
pub fn agent_nav(texture_id: i64, button: String) -> Result<(), String> {
    let Some(nav) = periscope_stream::wire::Nav::from_word(&button) else { return Ok(()) };
    control(texture_id, Control::Nav(nav))
}

/// A line for the computer's log, as the browser viewer sends them: what
/// this device found ("controller seen: ...").
#[flutter_rust_bridge::frb(sync)]
pub fn agent_note(texture_id: i64, text: String) -> Result<(), String> {
    control(texture_id, Control::Note(text))
}

/// Points at [x], [y] (fractions of the picture) on a phone being helped,
/// while only watching: a circle shows there for a moment.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_point(texture_id: i64, x: f64, y: f64) -> Result<(), String> {
    if !x.is_finite() || !y.is_finite() {
        return Ok(());
    }
    control(texture_id, Control::Point { x, y })
}

/// Asks the agent for a virtual display the size of this screen, [width] x
/// [height] of its pixels at [scale] (its device pixel ratio), shown alone;
/// a [width] of 0 is done with it.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_virtual_display(texture_id: i64, width: u32, height: u32, scale: f64) -> Result<(), String> {
    let asked = (width > 0).then_some((width, height, if scale.is_finite() { scale.clamp(1.0, 4.0) } else { 1.0 }));
    control(texture_id, Control::VirtualDisplay(asked))
}

/// Game Mode on or off: smooth motion before sharp pictures, the least
/// delay, and the virtual display (when it's shown) as the primary
/// display, where games open.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_game_mode(texture_id: i64, enabled: bool) -> Result<(), String> {
    control(texture_id, Control::GameMode(enabled))
}

/// The keyboard and mouse at the computer blocked (only the viewer's input
/// works there), or not: answered with BridgeEvent::AgentInputBlock.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_block_input(texture_id: i64, blocked: bool) -> Result<(), String> {
    control(texture_id, Control::BlockInput(blocked))
}

/// Privacy Mode on or off at the computer (its monitors show a page while
/// this viewer sees the desktop; its keyboard, mouse and sound held):
/// answered with BridgeEvent::AgentPrivacy.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_privacy(texture_id: i64, on: bool) -> Result<(), String> {
    control(texture_id, Control::Privacy(on))
}

/// Lock on Disconnect for this session: the computer locks when it leaves
/// (only its owner or an admin may; answered with a fresh
/// BridgeEvent::AgentAbout saying it).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_lock_on_leave(texture_id: i64, locks: bool) -> Result<(), String> {
    control(texture_id, Control::LockOnLeave(locks))
}

/// A chat message to whoever's at the agent's computer, with an [id] made
/// here (unique): it's sent again after a reconnect until it's
/// acknowledged (BridgeEvent::AgentChatAck), and taken there once.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_chat(texture_id: i64, id: String, text: String) -> Result<(), String> {
    let text = text.trim();
    if text.is_empty() {
        return Ok(());
    }
    control(texture_id, Control::Chat { id, text: text.chars().take(2000).collect() })
}

/// Whoever's at the computer's chat message [id], and every one before it,
/// was shown to the person here (the chat open, the window in front). Said
/// only to an agent whose About has chat_live; otherwise nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_chat_seen(texture_id: i64, id: String) -> Result<(), String> {
    control(texture_id, Control::ChatSeen(id))
}

/// The person here is typing a chat message, or stopped (chat_live only).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_chat_typing(texture_id: i64, typing: bool) -> Result<(), String> {
    control(texture_id, Control::ChatTyping(typing))
}

/// Leave a Note for whoever uses the agent's computer, straight on the
/// agent (a session through a server leaves it there instead): kept by
/// the agent, shown on a card once nobody's viewing. Only where About's
/// notes is true.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_leave_note(texture_id: i64, id: String, text: String) -> Result<(), String> {
    let text = text.trim();
    if text.is_empty() {
        return Ok(());
    }
    control(texture_id, Control::LeaveNote { id, text: text.chars().take(2000).collect() })
}

/// Drawing on the computer's screen in Draw: a stroke's batch, an undo, a
/// clear or Keep, as the JSON object the agent takes ("D", see
/// lib/features/draw/draw_logic.dart). Taken while only watching too.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_draw(texture_id: i64, json: String) -> Result<(), String> {
    control(texture_id, Control::Draw(json))
}

/// Join those on the computer, watching (Together): the answer to its In
/// Use question.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_join(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::Join)
}

/// Control among the people on the computer (Together): "ask", "take",
/// "release", or "give", "no" (Not Now), "remove" or "hand" (Hand Over, a
/// help session) with [person].
#[flutter_rust_bridge::frb(sync)]
pub fn agent_together(texture_id: i64, action: String, person: Option<u32>) -> Result<(), String> {
    use periscope_stream::wire::Together;
    let t = match (action.as_str(), person) {
        ("ask", _) => Together::Ask,
        ("take", _) => Together::Take,
        ("release", _) => Together::Release,
        ("give", Some(p)) => Together::Give(p),
        ("no", Some(p)) => Together::NotNow(p),
        ("remove", Some(p)) => Together::Remove(p),
        ("hand", Some(p)) => Together::HandOver(p),
        _ => return Err(format!("not a Together action: {action}")),
    };
    control(texture_id, Control::Together(t))
}

/// This device's pointer left the picture, while watching (Together): its
/// named pointer goes for the others.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_point_gone(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::PointGone)
}

/// A soft two-note chime for a chat message, through this device's sound
/// output (nothing where there's none).
pub fn chat_chime() {
    std::thread::spawn(periscope_stream::chat_chime);
}

/// Disconnecting on purpose, just before the session's closed (see
/// [Control::Leave]).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_leave(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::Leave)
}

/// A game controller's state (Android's, which the app reads): its number,
/// the web's standard buttons as bits, the sticks from -32767 to 32767 (down
/// and right positive), the triggers from 0 to 255.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_gamepad(texture_id: i64, pad: u8, buttons: u32, sticks: Vec<i32>, triggers: Vec<i32>) -> Result<(), String> {
    let stick = |i: usize| sticks.get(i).map_or(0, |v| (*v).clamp(-32767, 32767) as i16);
    let trigger = |i: usize| triggers.get(i).map_or(0, |v| (*v).clamp(0, 255) as u8);
    control(
        texture_id,
        Control::Gamepad {
            pad: pad.min(15),
            buttons,
            sticks: [stick(0), stick(1), stick(2), stick(3)],
            triggers: [trigger(0), trigger(1)],
        },
    )
}

/// A game controller unplugged (Android's).
#[flutter_rust_bridge::frb(sync)]
pub fn agent_gamepad_gone(texture_id: i64, pad: u8) -> Result<(), String> {
    control(texture_id, Control::GamepadGone(pad.min(15)))
}

/// Stops fetching or sending a file.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_files_cancel(texture_id: i64, id: u32) -> Result<(), String> {
    link(texture_id)?.cancel(id);
    Ok(())
}

/// A frame's pen samples, as the agent's "i" lines, one per line (see
/// pen_logic.dart): sent in order on the input channel, as a pen there
/// (an agent with About.pen). Lines that aren't a pen's are left out.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_pen(texture_id: i64, lines: String) -> Result<(), String> {
    let lines: Vec<&str> = lines.lines().filter(|l| matches!(periscope_stream::wire::parse(l), Some(periscope_stream::wire::InputEvent::Pen { .. }))).collect();
    if lines.is_empty() {
        return Ok(());
    }
    control(texture_id, Control::Pen(lines.join("\n")))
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

/// Take over from whoever is watching, as the person said to (Connect
/// Anyway, when the agent says someone else is: an `AgentAuth` of "busy").
#[flutter_rust_bridge::frb(sync)]
pub fn agent_take(texture_id: i64) -> Result<(), String> {
    control(texture_id, Control::Take)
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
        StreamUpdate::Reconnecting => BridgeEvent::AgentReconnecting,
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
            decode_ms,
            dropped,
            gaps,
        } => BridgeEvent::Stats {
            fps,
            kbps,
            rtt_ms: None,
            codec: Some(decoder),
            decode_ms: Some(decode_ms),
            width,
            height,
            dropped: Some(dropped),
            gaps: Some(gaps),
        },
        StreamUpdate::VirtualDisplay(screen) => BridgeEvent::AgentVirtualDisplay { screen },
        StreamUpdate::Follow { cursor, focus } => BridgeEvent::AgentFollow { cursor, focus },
        StreamUpdate::SignInScreen(up) => BridgeEvent::AgentSignInScreen { up },
        StreamUpdate::PicturesOnCard(on) => BridgeEvent::AgentPicturesOnCard { from_card: on },
        StreamUpdate::InputBlock(state) => {
            use periscope_stream::wire::InputBlock;
            let (state, why) = match state {
                InputBlock::On => ("on", None),
                InputBlock::Off => ("off", None),
                InputBlock::TakenBack => ("taken", None),
                InputBlock::Refused(why) => ("refused", Some(why)),
            };
            BridgeEvent::AgentInputBlock { state: state.to_owned(), why }
        }
        StreamUpdate::Privacy(state) => {
            use periscope_stream::wire::Privacy;
            let (state, why, words) = match state {
                Privacy::On => ("on", None, None),
                Privacy::Off => ("off", None, None),
                Privacy::EndedThere => ("taken", None, None),
                Privacy::EndedAway => ("away", None, None),
                Privacy::Showing(true) => ("showing", None, None),
                Privacy::Showing(false) => ("covered", None, None),
                Privacy::Refused { why, words } => ("refused", Some(why), Some(words)),
            };
            BridgeEvent::AgentPrivacy { state: state.to_owned(), why, words }
        }
        StreamUpdate::Handoff(device) => BridgeEvent::AgentHandoff { device },
        StreamUpdate::Chat(m) => BridgeEvent::AgentChat { id: m.id, from: m.from, text: m.text, at: m.at as i64 },
        StreamUpdate::ChatAck(id) => BridgeEvent::AgentChatAck { id },
        StreamUpdate::ChatSeen(id) => BridgeEvent::AgentChatSeen { id },
        StreamUpdate::ChatTyping(typing) => BridgeEvent::AgentChatTyping { typing },
        StreamUpdate::Draw(json) => BridgeEvent::AgentDraw { json },
        StreamUpdate::People(people) => BridgeEvent::AgentPeople { json: serde_json::to_string(&people).unwrap_or_default() },
        StreamUpdate::PersonPointer { id, at } => {
            let (x, y) = at.unwrap_or_default();
            BridgeEvent::AgentPersonPointer { id, x: f64::from(x), y: f64::from(y), shown: at.is_some() }
        }
        StreamUpdate::Goings(g) => BridgeEvent::AgentGoings { json: serde_json::to_string(&g).unwrap_or_default() },
        StreamUpdate::Pointer(at) => {
            let (x, y) = at.unwrap_or_default();
            BridgeEvent::AgentPointer { x: f64::from(x), y: f64::from(y), shown: at.is_some() }
        }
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
        StreamUpdate::ClipboardImage(png) => BridgeEvent::AgentClipboardImage { png },
        StreamUpdate::Printed { name, pages, pdf } => BridgeEvent::AgentPrinted { name, pages, pdf },
        StreamUpdate::ControllerSeen(description) => BridgeEvent::AgentControllerSeen { description },
        StreamUpdate::FilesCopied(list) => BridgeEvent::AgentFilesCopied {
            files: list
                .into_iter()
                .map(|c| super::session::AgentCopiedFile {
                    path: c.path,
                    name: c.name,
                    directory: c.dir,
                    size: c.size.map(|s| s as i64),
                })
                .collect(),
        },
        StreamUpdate::Quality(q) => BridgeEvent::AgentQuality {
            level: q.level,
            rtt_ms: q.rtt,
            loss: q.loss,
            kbps: q.kbps,
            full_kbps: q.full_kbps,
            fps: q.fps,
            full_fps: q.full_fps,
            side: q.side,
            path: q.path,
        },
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
            files: a.files,
            gamepads: a.gamepads,
            virtual_display: a.virtual_display,
            chat: a.chat,
            chat_live: a.chat_live,
            game_mode: a.game_mode,
            block_input: a.block_input,
            lock_on_disconnect: a.lock_on_disconnect,
            limits: a.limits,
            points: a.points,
            draws: a.draws,
            draws_in_picture: a.draws_in_picture,
            privacy: a.privacy,
            privacy_why: a.privacy_why,
            privacy_name: a.privacy_name,
            viewers: a.viewers,
            notes: a.notes,
            follows_cursor: a.follows_cursor,
            follows_focus: a.follows_focus,
            forwards: a.forwards,
            pen: a.pen,
            pen_why: a.pen_why,
            recorded: a.recorded,
            printing: a.printing,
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
/// [agent_server_answer]; `stun` is then the server's own list of public
/// address services (from its list of computers; empty when it has them
/// off), asked instead of the defaults, or None when the server named none
/// (an older one), which asks the defaults. `instance` names this session
/// to the agent (kept by the app for as long as the session's screen is
/// open, so a reconnect is the same session back); `take` says the person
/// chose to take over from whoever is watching (Connect Here, Connect
/// Anyway).
#[allow(clippy::too_many_arguments)]
pub fn open_agent_session(
    request: SessionRequest,
    texture_id: i64,
    identity: String,
    device_name: String,
    via_server: bool,
    stun: Option<Vec<String>>,
    instance: String,
    take: bool,
    sink: StreamSink<BridgeEvent>,
) -> Result<(), String> {
    let files = periscope_stream::files::link();
    links().lock().unwrap().insert(texture_id, files.clone());
    let forwards = periscope_stream::forward::link();
    super::forward::register(texture_id, forwards.clone());
    let me = Me {
        identity: Identity::from_text(&identity),
        name: device_name,
        via_server,
        stun,
        files: Some(files),
        forwards: Some(forwards),
        bell: Default::default(),
        instance,
        take,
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
    let control_tx = ControlLine { tx: control_tx, bell: me.bell.clone() };
    // This computer's game controllers, to the agent's (Android's come from
    // the app, agent_gamepad), while the app says so (agent_gamepads_on).
    #[cfg(not(target_os = "android"))]
    {
        let on = Arc::new(std::sync::atomic::AtomicBool::new(false));
        pads_on().lock().unwrap().insert(texture_id, on.clone());
        super::gamepads::watch(control_tx.clone(), on);
    }
    controls().lock().unwrap().insert(texture_id, control_tx);
    sessions()
        .lock()
        .unwrap()
        .insert(texture_id, Arc::new(LiveSession { input: tx, bell: Some(me.bell.clone()) }));

    std::thread::Builder::new()
        .name(format!("periscope-agent-{texture_id}"))
        .spawn(move || {
            let hardware = config.hardware_decode;
            let told = sink.clone();
            crate::guarded::guarded(
                || {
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
                    )
                },
                |message| {
                    let _ = told.add(BridgeEvent::Error { message });
                },
            );
            sessions().lock().unwrap().remove(&texture_id);
            controls().lock().unwrap().remove(&texture_id);
            #[cfg(not(target_os = "android"))]
            pads_on().lock().unwrap().remove(&texture_id);
            links().lock().unwrap().remove(&texture_id);
            // Its listeners close, even after a panic.
            super::forward::unregister(texture_id);
        })
        .map_err(|e| format!("could not spawn session thread: {e}"))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Where the pointer and the window in use are, and whether the
    /// computer can say, reach the app: Follow Remote Cursor and Focus.
    #[test]
    fn follow_and_what_it_can_follow() {
        assert!(matches!(
            to_bridge(StreamUpdate::Follow { cursor: Some(1), focus: None }),
            BridgeEvent::AgentFollow { cursor: Some(1), focus: None }
        ));
        let about = periscope_stream::wire::About { follows_cursor: Some(true), follows_focus: Some(false), ..Default::default() };
        match to_bridge(StreamUpdate::About(about)) {
            BridgeEvent::AgentAbout { follows_cursor, follows_focus, .. } => assert_eq!((follows_cursor, follows_focus), (Some(true), Some(false))),
            _ => panic!("not an About"),
        }
    }

    /// Whether the computer shows a viewer's drawing (and whether it's in
    /// its picture) reaches the app: without it the app never offers Draw.
    #[test]
    fn about_says_whether_drawing_shows() {
        let about = periscope_stream::wire::About { draws: true, draws_in_picture: false, ..Default::default() };
        match to_bridge(StreamUpdate::About(about)) {
            BridgeEvent::AgentAbout { draws, draws_in_picture, .. } => assert!(draws && !draws_in_picture),
            _ => panic!("not an About"),
        }
        match to_bridge(StreamUpdate::About(periscope_stream::wire::About { draws_in_picture: true, ..Default::default() })) {
            BridgeEvent::AgentAbout { draws, draws_in_picture, .. } => assert!(!draws && draws_in_picture),
            _ => panic!("not an About"),
        }
    }
}
