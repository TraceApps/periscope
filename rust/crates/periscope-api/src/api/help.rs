//! Get Help: this device seen, and where allowed controlled, by someone
//! helping (periscope_stream::host). The app enrolls with the help link and
//! keeps the server's WebSocket; this answers the helper's offers, sends the
//! screen the device's encoder hands over (android.rs, from Kotlin), and
//! passes what to ask, show and do back to the app as [HelpEvent]s.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use periscope_stream::host::{Allow, Gesture, Host, HostEvent, Key, Request};
use periscope_stream::identity::Identity;
use periscope_stream::wire::About;

use crate::frb_generated::StreamSink;

/// The session, while there is one: the encoder's frames find it here.
static HOST: Mutex<Option<Arc<Host>>> = Mutex::new(None);

pub(crate) fn current() -> Option<Arc<Host>> {
    HOST.lock().unwrap().clone()
}

/// A new certificate for a help session: kept by the app for the session
/// only, its fingerprint enrolled with the server, which the helper's app
/// checks the device answering by.
pub struct HelpIdentity {
    pub text: String,
    pub fingerprint: String,
}

pub fn help_new_identity() -> anyhow::Result<HelpIdentity> {
    let id = Identity::generate()?;
    Ok(HelpIdentity { text: id.to_text(), fingerprint: id.fingerprint() })
}

/// What the app shows, asks or carries out. Places are fractions (0..1) of
/// the screen as it's sent.
pub enum HelpEvent {
    /// Someone asks to see the screen: answer with [help_answer], showing
    /// [code], which they see too.
    Asking { by: String, code: String },
    /// Who's watching now, or nobody: the server is told (In Use). With
    /// whether they only watch, as they were let in.
    Watching { by: Option<String>, view_only: bool },
    Tap { x: f64, y: f64 },
    LongPress { x: f64, y: f64, ms: u32 },
    Swipe { xs: Vec<f64>, ys: Vec<f64>, ms: u32 },
    /// Wheel notches: down and right positive.
    Scroll { x: f64, y: f64, dx: i32, dy: i32 },
    Text { text: String },
    /// "backspace", "enter", "back", "home", "recents", "notifications",
    /// "quicksettings".
    Key { key: String },
    /// A chat message from the helper ([at]: seconds since 1970).
    Chat { id: String, from: String, text: String, at: u64 },
    /// The helper's device got the person's message [id] (Sent).
    ChatAck { id: String },
    /// The helper was shown the person's message [id] and all before it.
    ChatSeen { id: String },
    /// The helper is typing, or stopped.
    ChatTyping { typing: bool },
    /// The person's message [id] didn't go: nobody's watching. Keep it and
    /// send it again once someone is.
    ChatUnsent { id: String },
    /// A file the helper sent, whole, at [path].
    Received { path: String },
    /// A file the helper started fetching from [path] ([id] as in
    /// [HelpEvent::Transfers]), told as it starts.
    Fetched { id: u32, path: String },
    /// The files on their way now (none: all done), each to stop with
    /// [help_stop_transfer].
    Transfers { transfers: Vec<HelpTransfer> },
    /// A file the person stopped, stopped before it ended.
    TransferStopped { id: u32 },
    /// The helper points at [x], [y] (fractions of the screen).
    Point { x: f64, y: f64 },
    /// The helper draws on the screen: the "D" message's JSON with "from"
    /// and "name" (see lib/features/draw/draw_logic.dart), for the overlay.
    Draw { json: String },
}

/// A file on its way: the helper sending it here ([incoming]), or fetching
/// it from here; [done] of [size] bytes (-1: not known).
pub struct HelpTransfer {
    pub id: u32,
    pub path: String,
    pub incoming: bool,
    pub done: i64,
    pub size: i64,
}

/// Starts the session's connections, known by [identity] (from
/// [help_new_identity]), telling helpers [about_json] (a wire::About);
/// [files_dir], the folder files go to and come from (empty: none). What
/// happens comes out on [sink] until [help_stop].
pub fn help_start(identity: String, about_json: String, files_dir: String, sink: StreamSink<HelpEvent>) -> anyhow::Result<()> {
    let identity = Identity::from_text(&identity).ok_or_else(|| anyhow::anyhow!("not a help identity"))?;
    let about: About = serde_json::from_str(&about_json)?;
    help_stop();
    let files = (!files_dir.is_empty()).then(|| std::path::PathBuf::from(files_dir));
    let host = Arc::new(Host::start(identity, about, lan_ip(), files));
    *HOST.lock().unwrap() = Some(host.clone());
    std::thread::Builder::new().name("periscope-help-events".into()).spawn(move || {
        // Until the session is stopped (another holds it no longer).
        while Arc::strong_count(&host) > 1 {
            if let Some(e) = host.next_event(Duration::from_millis(200))
                && sink.add(event(e)).is_err()
            {
                break;
            }
        }
    })?;
    Ok(())
}

/// Answers a helper's offer (the server's `connect` message): the answer
/// to send back. [server] is the server's address, for its relay over a
/// WebSocket.
#[allow(clippy::too_many_arguments)]
pub fn help_open(
    offer: String,
    by: String,
    ask: bool,
    rights: u8,
    relay: Option<String>,
    token: Option<String>,
    stun: Vec<String>,
    server: String,
) -> anyhow::Result<String> {
    let host = current().ok_or_else(|| anyhow::anyhow!("no help session"))?;
    let relay = relay.and_then(|r| r.parse().ok()).zip(token);
    host.open(Request {
        offer,
        by,
        ask,
        rights: rights & 7,
        tunnel: relay.as_ref().and_then(|_| periscope_stream::tunnel::url_for(&server)),
        relay,
        stun,
    })
}

/// The person here's answer: "yes", "view" (see only) or "no".
#[flutter_rust_bridge::frb(sync)]
pub fn help_answer(answer: String) {
    if let Some(h) = current() {
        h.answer(match answer.as_str() {
            "yes" => Allow::Yes,
            "view" => Allow::ViewOnly,
            _ => Allow::No,
        });
    }
}

/// A chat message from the person here, [id] made by the app (the same
/// when it's sent again).
#[flutter_rust_bridge::frb(sync)]
pub fn help_chat(id: String, from: String, text: String) {
    if let Some(h) = current() {
        h.chat(id, from, text);
    }
}

/// The person here was shown the helper's message [id] and all before it.
#[flutter_rust_bridge::frb(sync)]
pub fn help_chat_seen(id: String) {
    if let Some(h) = current() {
        h.chat_seen(id);
    }
}

/// The person here is typing, or stopped (true at most every 3 s).
#[flutter_rust_bridge::frb(sync)]
pub fn help_chat_typing(typing: bool) {
    if let Some(h) = current() {
        h.chat_typing(typing);
    }
}

/// The person here stops a file on its way: the helper is told.
#[flutter_rust_bridge::frb(sync)]
pub fn help_stop_transfer(id: u32) {
    if let Some(h) = current() {
        h.stop_transfer(id);
    }
}

/// What helpers are told of this device, changed (control turned on or
/// off).
#[flutter_rust_bridge::frb(sync)]
pub fn help_set_about(about_json: String) {
    if let (Some(h), Ok(about)) = (current(), serde_json::from_str::<About>(&about_json)) {
        h.set_about(about);
    }
}

/// Ends the session: the helper is told, everything stops.
#[flutter_rust_bridge::frb(sync)]
pub fn help_stop() {
    let host = HOST.lock().unwrap().take();
    if let Some(h) = host {
        h.stop();
    }
}

/// What the helper may reach of the device's files, changed: everything
/// under [root] (read only unless [writable]), what they send going to
/// [received], the person's picked files in [shared] (empty: none). An
/// empty [root]: nothing.
pub fn help_set_files(root: String, received: String, shared: String, writable: bool) {
    let scope = (!root.is_empty()).then(|| periscope_stream::host_files::Scope {
        root: root.into(),
        received: received.into(),
        shared: (!shared.is_empty()).then(|| shared.into()),
        writable,
    });
    if let Some(host) = current() {
        host.set_files(scope);
    }
}

fn event(e: HostEvent) -> HelpEvent {
    match e {
        HostEvent::Asking { by, code } => HelpEvent::Asking { by, code },
        HostEvent::Watching(by, view_only) => HelpEvent::Watching { by, view_only },
        HostEvent::Chat { id, from, text, at } => HelpEvent::Chat { id, from, text, at },
        HostEvent::ChatAck { id } => HelpEvent::ChatAck { id },
        HostEvent::ChatSeen(id) => HelpEvent::ChatSeen { id },
        HostEvent::ChatTyping(typing) => HelpEvent::ChatTyping { typing },
        HostEvent::ChatUnsent(id) => HelpEvent::ChatUnsent { id },
        HostEvent::Received { path } => HelpEvent::Received { path },
        HostEvent::Fetched { id, path } => HelpEvent::Fetched { id, path },
        HostEvent::TransferStopped(id) => HelpEvent::TransferStopped { id },
        HostEvent::Transfers(list) => HelpEvent::Transfers {
            transfers: list
                .into_iter()
                .map(|t| HelpTransfer {
                    id: t.id,
                    path: t.path.display().to_string(),
                    incoming: t.incoming,
                    done: t.done as i64,
                    size: t.size.map_or(-1, |s| s as i64),
                })
                .collect(),
        },
        HostEvent::Point { x, y } => HelpEvent::Point { x, y },
        HostEvent::Draw(json) => HelpEvent::Draw { json },
        HostEvent::Gesture(g) => match g {
            Gesture::Tap { x, y } => HelpEvent::Tap { x, y },
            Gesture::LongPress { x, y, ms } => HelpEvent::LongPress { x, y, ms },
            Gesture::Swipe { points, ms } => HelpEvent::Swipe {
                xs: points.iter().map(|p| p.0).collect(),
                ys: points.iter().map(|p| p.1).collect(),
                ms,
            },
            Gesture::Scroll { x, y, dx, dy } => HelpEvent::Scroll { x, y, dx, dy },
            Gesture::Text(text) => HelpEvent::Text { text },
            Gesture::Key(k) => HelpEvent::Key {
                key: match k {
                    Key::Backspace => "backspace",
                    Key::Enter => "enter",
                    Key::Back => "back",
                    Key::Home => "home",
                    Key::Recents => "recents",
                    Key::Notifications => "notifications",
                    Key::QuickSettings => "quicksettings",
                }
                .to_owned(),
            },
        },
    }
}

/// This device's address on its network, as others would reach it.
fn lan_ip() -> String {
    std::net::UdpSocket::bind("0.0.0.0:0")
        .and_then(|s| {
            // No packet is sent: connecting a UDP socket only picks the route.
            s.connect("10.255.255.255:9")?;
            s.local_addr()
        })
        .map_or_else(|_| "0.0.0.0".to_owned(), |a| a.ip().to_string())
}
