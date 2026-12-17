//! The agent's settings, as a page in the browser on this computer only:
//! who's connected, the paired devices, the ways in (see crate::access),
//! and diagnostics (crate::diagnostics). Opened from the tray icon. Beside
//! it, the chat page: the conversation (crate::chat) where the chat card
//! can't be shown (crate::card).
//!
//! Only this computer gets it: the request must come from the loopback
//! address and name it as its host (so another site in the browser can't
//! reach it through a name of its own), and every change carries a token
//! that only the page has (so another page can't make one).

use std::io::Read as _;
use std::sync::{Arc, Mutex};

use periscope_stream::wire::About;
use serde_json::{Value, json};

use crate::access::{Access, ONE_TIME_FOR, now};

const PAGE: &str = include_str!("settings.html");
const CHAT_PAGE: &str = include_str!("chat.html");

/// What the page shows beside what's kept: who's connected now.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Status {
    /// The device watching, by name.
    pub viewer: Option<String>,
    /// Whether the screen is taken (the desktop shows it's being shared).
    pub screen: bool,
    /// Whether the one watching is recording what's on the screen.
    pub recording: bool,
    /// Whether this session is recorded for the Periscope Server (see
    /// crate::recording).
    pub recorded: bool,
    /// Someone's asking to connect, waiting for an answer at the computer.
    pub asking: bool,
    /// Whether it's connected to its Periscope Server (None: it has none).
    pub server: Option<bool>,
    /// Files on their way, each with its Stop in the tray's menu (see
    /// files::Going::stop_label): its number and that.
    pub files: Vec<(u32, String)>,
    /// The keyboard and mouse here are blocked by the one watching (see
    /// crate::block).
    pub blocked: bool,
    /// Everyone on the computer (Together), by name, and whether each is
    /// in control; [viewer] is whoever's in control, or the first on.
    pub people: Vec<(String, bool)>,
}

/// What the tray icon shows, most pressing first: someone asking to come in
/// (an answer's wanted here), recording, someone connected, no way to the
/// server, or nothing going on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayState {
    Asking,
    Recording,
    Connected,
    Offline,
    Idle,
}

impl Status {
    pub fn tray_state(&self) -> TrayState {
        if self.asking {
            TrayState::Asking
        } else if self.viewer.is_some() && (self.recording || self.recorded) {
            TrayState::Recording
        } else if self.viewer.is_some() {
            TrayState::Connected
        } else if self.server == Some(false) {
            TrayState::Offline
        } else {
            TrayState::Idle
        }
    }

    /// The same in words, for the icon's tip and its menu.
    pub fn tray_line(&self) -> String {
        let who = self.viewer.as_deref().unwrap_or("Someone");
        match self.tray_state() {
            TrayState::Asking => "Someone is asking to connect".into(),
            TrayState::Recording if !self.recording && self.blocked => format!("{who} is connected and has blocked the keyboard and mouse; the session is recorded"),
            TrayState::Recording if !self.recording => format!("{who} is connected; the session is recorded"),
            TrayState::Recording if self.blocked => format!("{who} is connected, recording, and has blocked the keyboard and mouse"),
            TrayState::Connected if self.blocked => format!("{who} is connected and has blocked the keyboard and mouse"),
            TrayState::Recording => format!("{who} is connected and recording"),
            TrayState::Connected => format!("{who} is connected"),
            TrayState::Offline => "Nobody is connected; can't reach the Periscope Server".into(),
            TrayState::Idle => "Nobody is connected".into(),
        }
    }
}

pub struct Settings {
    token: String,
    port: u16,
    pub status: Arc<Mutex<Status>>,
    about: About,
    fingerprint: String,
    chat: crate::chat::Chat,
}

type Response = tiny_http::Response<std::io::Cursor<Vec<u8>>>;

/// A notice for the tray client of the signed-in person: the service can't
/// show one in a person's session itself, so the client asks for them.
#[derive(Debug, Clone)]
#[cfg_attr(not(windows), allow(dead_code))]
pub struct Notice {
    pub title: String,
    pub body: String,
    pub open: Option<String>,
}

#[cfg_attr(not(windows), allow(dead_code))]
static NOTICES: Mutex<std::collections::VecDeque<Notice>> = Mutex::new(std::collections::VecDeque::new());
static CLIENT_SEEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
/// When a tray client holding the chat card last asked for the
/// conversation (see /api/chat/card).
static CARD_CLIENT_SEEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
/// How long one asking for the conversation waits for it to change.
const CARD_WAIT: std::time::Duration = std::time::Duration::from_secs(20);

/// Whether the person here has the chat card from their tray (a service has
/// no window of its own in their session): a tray client asking for the
/// conversation lately.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn card_client_here() -> bool {
    let seen = CARD_CLIENT_SEEN.load(std::sync::atomic::Ordering::Relaxed);
    seen != 0 && now().saturating_sub(seen) <= CARD_WAIT.as_secs() + 5
}

/// A setting the server's page shows was changed here: what this agent can
/// do is said to the server again (see server.rs).
pub static ABOUT_CHANGED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Queues [notice] for the tray client, when one has asked lately; false
/// when none is there (the caller shows it another way).
#[cfg_attr(not(windows), allow(dead_code))]
pub fn queue_notice(notice: Notice) -> bool {
    let seen = CLIENT_SEEN.load(std::sync::atomic::Ordering::Relaxed);
    if seen == 0 || now().saturating_sub(seen) > 6 {
        return false;
    }
    let mut q = NOTICES.lock().unwrap();
    if q.len() >= 20 {
        q.pop_front();
    }
    q.push_back(notice);
    true
}

impl Settings {
    pub fn new(port: u16, about: About, fingerprint: String, chat: crate::chat::Chat) -> Self {
        let mut bytes = [0u8; 24];
        getrandom::getrandom(&mut bytes).expect("the system has no randomness");
        Self {
            token: bytes.iter().map(|b| format!("{b:02x}")).collect(),
            port,
            status: Arc::default(),
            about,
            fingerprint,
            chat,
        }
    }

    pub fn chat_url(&self) -> String {
        format!("http://127.0.0.1:{}/chat", self.port)
    }

    pub fn url(&self) -> String {
        format!("http://127.0.0.1:{}/settings", self.port)
    }

    /// The page's answer to [req], or None when it isn't the page's.
    pub fn handle(&self, req: &mut tiny_http::Request) -> Option<Response> {
        let url = req.url().to_owned();
        if url != "/settings" && url != "/chat" && !url.starts_with("/api/") {
            return None;
        }
        if !self.local(req) {
            return Some(text(403, "Only on this computer."));
        }
        // Who's connected and what to tell whoever sits here: for the tray
        // client, which any person on this computer may run. Nothing in it
        // changes anything.
        if url == "/api/status" {
            CLIENT_SEEN.store(now(), std::sync::atomic::Ordering::Relaxed);
            let status = self.status.lock().unwrap().clone();
            let notes: Vec<_> = NOTICES
                .lock()
                .unwrap()
                .drain(..)
                .map(|n| json!({ "title": n.title, "body": n.body, "open": n.open }))
                .collect();
            let people: Vec<_> = status.people.iter().map(|(name, control)| json!({ "name": name, "control": control })).collect();
            let body = json!({
                "viewer": status.viewer,
                "people": people,
                "screen": status.screen,
                "recording": status.recording,
                "recorded": status.recorded,
                "asking": status.asking,
                "server": status.server,
                "files": status.files.iter().map(|(key, label)| json!({ "key": key, "label": label })).collect::<Vec<_>>(),
                "blocked": status.blocked,
                "version": env!("CARGO_PKG_VERSION"),
                "build": crate::update::build(),
                "notes": notes,
            });
            return Some(
                tiny_http::Response::from_data(body.to_string().into_bytes())
                    .with_header(header("Content-Type", "application/json"))
                    .with_header(header("Cache-Control", "no-store")),
            );
        }
        // A file on its way stopped from the tray of whoever sits here (the
        // service's own tray can't be, see win/tray.rs): theirs to stop, as
        // the tray's Stop is, so no administrator is needed.
        if url == "/api/stop-file" {
            // The tray's own header: a page in a browser here can't send it
            // without asking first, which nothing here answers.
            let tray = req.headers().iter().any(|h| h.field.equiv("X-Periscope-Tray"));
            if *req.method() != tiny_http::Method::Post || !tray {
                return Some(text(405, "No."));
            }
            let mut body = String::new();
            let _ = req.as_reader().take(1024).read_to_string(&mut body);
            let key = serde_json::from_str::<Value>(&body).ok().and_then(|v| v["key"].as_u64()).and_then(|k| u32::try_from(k).ok());
            return Some(match key {
                Some(key) if crate::files::stop(key) => text(200, "Stopped."),
                Some(_) => text(410, "That file isn't on its way any more."),
                None => text(400, "Which file?"),
            });
        }
        // Chat with whoever's connected isn't a setting: it's how the person
        // at the computer talks back. Anyone here may open it and reply, so it
        // sits ahead of the administrator gate below (still only from this
        // computer, and with the page's token).
        if url == "/chat" {
            let page = CHAT_PAGE.replace("{{TOKEN}}", &self.token);
            return Some(
                tiny_http::Response::from_data(page.into_bytes())
                    .with_header(header("Content-Type", "text/html; charset=utf-8"))
                    .with_header(header("Cache-Control", "no-store")),
            );
        }
        if url == "/api/chat" || url == "/api/chat?seen=1" || url == "/api/chat/typing" || url == "/api/chat/note-read" || url.starts_with("/api/chat/card") {
            let token_ok = req
                .headers()
                .iter()
                .any(|h| h.field.equiv("X-Periscope-Token") && h.value.as_str() == self.token);
            if !token_ok {
                return Some(text(403, "Open the chat from the agent's tray icon."));
            }
            // The chat card in the tray client of whoever sits here: the
            // conversation as the card shows it, when it's changed from
            // [after] (waiting up to CARD_WAIT for that).
            if let Some(query) = url.strip_prefix("/api/chat/card") {
                let after = query.strip_prefix("?after=").and_then(|n| n.parse::<u64>().ok());
                CARD_CLIENT_SEEN.store(now(), std::sync::atomic::Ordering::Relaxed);
                let until = std::time::Instant::now() + CARD_WAIT;
                while after.is_some_and(|a| a == self.card_revision()) && std::time::Instant::now() < until {
                    std::thread::sleep(std::time::Duration::from_millis(50));
                }
                CARD_CLIENT_SEEN.store(now(), std::sync::atomic::Ordering::Relaxed);
                return Some(self.card_state());
            }
            return Some(match req.method() {
                tiny_http::Method::Get => {
                    // The page is in front of the person: read.
                    if url.ends_with("?seen=1") {
                        self.chat.lock().unwrap().shown();
                    }
                    self.chat_state()
                }
                // Got It on a note, on the card in the tray (card::remote).
                tiny_http::Method::Post if url == "/api/chat/note-read" => {
                    let mut body = String::new();
                    let _ = req.as_reader().take(128).read_to_string(&mut body);
                    crate::notes::read(body.trim());
                    self.chat_state()
                }
                tiny_http::Method::Post if url == "/api/chat/typing" => {
                    let mut body = String::new();
                    let _ = req.as_reader().take(16).read_to_string(&mut body);
                    self.chat.lock().unwrap().typing(body.trim() == "on", std::time::Instant::now());
                    self.chat_state()
                }
                tiny_http::Method::Post => {
                    let mut body = String::new();
                    let _ = req.as_reader().take(16 * 1024).read_to_string(&mut body);
                    if self.status.lock().unwrap().viewer.is_none() {
                        text(409, "Nobody's connected to chat with.")
                    } else {
                        self.chat.lock().unwrap().from_here(&body);
                        self.chat_state()
                    }
                }
                _ => text(405, "No."),
            });
        }
        // The service's settings change who may take over this computer, so
        // only an administrator on it may open them.
        // Never the agent itself (a port forward connecting here for a
        // viewer), though it runs as root or SYSTEM. A program relaying
        // here is judged as that program (see BACKLOG).
        #[cfg(target_os = "linux")]
        if crate::hostd::system_mode()
            && (!req
                .remote_addr()
                .and_then(|a| crate::hostd::connection_owner(a.port(), self.port))
                .is_some_and(crate::hostd::is_admin_uid)
                || req.remote_addr().is_some_and(|a| crate::hostd::connection_is_ours(a.port(), self.port)))
        {
            return Some(text(
                403,
                "Only an administrator on this computer can change Periscope Agent's settings. Open http://127.0.0.1:8740/settings from an administrator's account.",
            ));
        }
        #[cfg(windows)]
        if crate::win::paths::service_mode()
            && !req
                .remote_addr()
                .is_some_and(|a| crate::win::session::loopback_peer_is_admin(a.port(), self.port))
        {
            return Some(text(
                403,
                "Only an administrator on this computer can change Periscope Agent's settings. Open http://127.0.0.1:8740/settings from an administrator's account.",
            ));
        }
        if url == "/settings" {
            let page = PAGE.replace("{{TOKEN}}", &self.token);
            return Some(
                tiny_http::Response::from_data(page.into_bytes())
                    .with_header(header("Content-Type", "text/html; charset=utf-8"))
                    .with_header(header("Cache-Control", "no-store")),
            );
        }
        let token_ok = req
            .headers()
            .iter()
            .any(|h| h.field.equiv("X-Periscope-Token") && h.value.as_str() == self.token);
        if !token_ok {
            return Some(text(403, "Open the settings from the agent's tray icon."));
        }
        let mut body = String::new();
        let _ = req.as_reader().take(16 * 1024).read_to_string(&mut body);
        let mut access = Access::load();
        let mut printing = None;
        // One log, to copy or save as a file.
        if *req.method() == tiny_http::Method::Get
            && let Some(id) = url.strip_prefix("/api/log?id=")
        {
            return Some(match crate::logs::read(id) {
                Some(log) => tiny_http::Response::from_data(log.into_bytes())
                    .with_header(header("Content-Type", "text/plain; charset=utf-8"))
                    .with_header(header("Content-Disposition", &format!("attachment; filename=\"periscope-agent-{id}.log\"")))
                    .with_header(header("Cache-Control", "no-store")),
                None => text(404, "That log is gone."),
            });
        }
        let changed = match (req.method(), url.as_str()) {
            (tiny_http::Method::Get, "/api/state") => false,
            (tiny_http::Method::Post, "/api/ask-every-time") => {
                access.ask_every_time = body.trim() == "on";
                true
            }
            (tiny_http::Method::Post, "/api/connection-notices") => {
                access.quiet_connections = body.trim() != "on";
                ABOUT_CHANGED.store(true, std::sync::atomic::Ordering::Relaxed);
                true
            }
            // Allow Run Command: the server is told at once (what it can do).
            (tiny_http::Method::Post, "/api/run-command") => {
                access.run_command_off = body.trim() != "on";
                ABOUT_CHANGED.store(true, std::sync::atomic::Ordering::Relaxed);
                logln!("Allow Run Command turned {} at this computer", if access.run_command_off { "off" } else { "on" });
                true
            }
            // Allow Port Forwarding, and to other computers: forwards open
            // now that are no longer allowed stop within seconds.
            (tiny_http::Method::Post, "/api/forwarding") => {
                access.forward_off = body.trim() != "on";
                logln!("Allow Port Forwarding turned {} at this computer", if access.forward_off { "off" } else { "on" });
                true
            }
            (tiny_http::Method::Post, "/api/forwarding-others") => {
                access.forward_others = body.trim() == "on";
                logln!("Allow Forwarding to Other Computers turned {} at this computer", if access.forward_others { "on" } else { "off" });
                true
            }
            // Allow Remote Printing: the printer follows, where this agent
            // can add and remove it (see crate::print).
            (tiny_http::Method::Post, "/api/printing") => {
                access.print_off = body.trim() != "on";
                logln!("Allow Remote Printing turned {} at this computer", if access.print_off { "off" } else { "on" });
                // The printer follows once the setting is kept (below):
                // viewers told before that would read the old one.
                printing = Some(!access.print_off);
                true
            }
            (tiny_http::Method::Post, "/api/chat-sound") => {
                access.chat_sound_off = body.trim() != "on";
                true
            }
            (tiny_http::Method::Post, "/api/password") => {
                if body.chars().count() < 8 {
                    return Some(text(400, "A password needs at least 8 characters."));
                }
                if access.set_password(Some(&body)).is_err() {
                    return Some(text(500, "The password couldn't be kept."));
                }
                true
            }
            (tiny_http::Method::Delete, "/api/password") => {
                let _ = access.set_password(None);
                true
            }
            // Upgrade to Full Access, from here (the computer's page on the
            // server has it too).
            (tiny_http::Method::Post, "/api/upgrade") => {
                crate::upgrade::start("Someone at this computer");
                false
            }
            (tiny_http::Method::Post, "/api/diagnostics") => {
                match body.trim() {
                    "keep" => crate::diagnostics::keep(),
                    "on" => crate::diagnostics::set(crate::diagnostics::FOR_MINUTES),
                    _ => crate::diagnostics::set(0),
                }
                false
            }
            // The logs kept: a session or a run of the agent each.
            (tiny_http::Method::Get, "/api/logs") => {
                return Some(
                    tiny_http::Response::from_data(serde_json::Value::from(crate::logs::list()).to_string().into_bytes())
                        .with_header(header("Content-Type", "application/json"))
                        .with_header(header("Cache-Control", "no-store")),
                );
            }
            (tiny_http::Method::Post, "/api/code") => {
                access.new_one_time();
                true
            }
            (tiny_http::Method::Delete, "/api/code") => {
                access.one_time = None;
                true
            }
            // Answered first, then done: uninstalling ends this program.
            (tiny_http::Method::Post, "/api/uninstall") => {
                let forget = body.trim() == "forget";
                // The service: its removal is started now (a moment from
                // now, so this answer gets out first), and one that can't be
                // is said on the page rather than "uninstalled" with the
                // service still running.
                #[cfg(target_os = "linux")]
                if crate::hostd::system_mode()
                    && let Err(e) = crate::hostd::uninstall_detached_in(forget, crate::hostd::UNINSTALL_AFTER)
                {
                    return Some(text(500, &format!("The service couldn't be removed ({e:#}). Run sudo periscope-agent uninstall-service at this computer.")));
                }
                #[cfg(windows)]
                if crate::win::paths::service_mode()
                    && let Err(e) = crate::win::system::uninstall_detached_in(forget, crate::win::system::UNINSTALL_AFTER)
                {
                    return Some(text(500, &format!("The service couldn't be removed ({e:#}). Run periscope-agent uninstall-service as an administrator.")));
                }
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_millis(800));
                    #[cfg(target_os = "linux")]
                    if crate::hostd::system_mode() {
                        return;
                    }
                    #[cfg(windows)]
                    if crate::win::paths::service_mode() {
                        return;
                    }
                    crate::uninstall::uninstall(forget, crate::uninstall::By::Here);
                    crate::logs::exit(0);
                });
                return Some(
                    tiny_http::Response::from_data(b"{\"ok\":true}".to_vec())
                        .with_header(header("Content-Type", "application/json")),
                );
            }
            (tiny_http::Method::Post, "/api/unpair") => {
                let before = access.devices.len();
                access.devices.retain(|d| d.fingerprint != body.trim());
                crate::joining::forget_direct();
                before != access.devices.len()
            }
            _ => return Some(text(404, "Not found")),
        };
        if changed && access.save().is_err() {
            return Some(text(500, "The settings couldn't be kept."));
        }
        if let Some(on) = printing {
            crate::print::setting_changed(on);
        }
        Some(self.state(&access))
    }

    fn chat_state(&self) -> Response {
        let chat = self.chat.lock().unwrap();
        let body = json!({
            "with": chat.viewer_name,
            "delivery": chat.delivery().map(|d| d.word(chat.name())),
            "typing": chat.typing_now(std::time::Instant::now()),
            "connected": self.status.lock().unwrap().viewer.is_some(),
            "messages": chat.messages,
            "revision": chat.revision,
        });
        tiny_http::Response::from_data(body.to_string().into_bytes())
            .with_header(header("Content-Type", "application/json"))
            .with_header(header("Cache-Control", "no-store"))
    }

    /// What the card in the tray follows: the conversation's changes and
    /// the notes' (and whether someone's viewing), together.
    fn card_revision(&self) -> u64 {
        self.chat.lock().unwrap().revision + crate::notes::revision()
    }

    /// The conversation as the chat card shows it (see card::remote), and
    /// the notes to show now: none while someone's viewing.
    fn card_state(&self) -> Response {
        let revision = self.card_revision();
        let notes = if crate::notes::viewing() { Vec::new() } else { crate::notes::waiting() };
        let chat = self.chat.lock().unwrap();
        let now = std::time::Instant::now();
        let body = json!({
            "name": chat.viewer_name,
            "device": chat.device,
            "connected": chat.connected,
            "messages": chat.messages,
            "delivery": chat.delivery(),
            "typing_ms": chat.typing_until().filter(|_| chat.typing_now(now)).map(|t| t.duration_since(now).as_millis() as u64),
            "unread": chat.unread,
            "revision": revision,
            "sound": crate::access::chat_sound(),
            "notes": notes,
        });
        tiny_http::Response::from_data(body.to_string().into_bytes())
            .with_header(header("Content-Type", "application/json"))
            .with_header(header("Cache-Control", "no-store"))
    }

    /// Whether [req] comes from this computer, by an address of its own.
    fn local(&self, req: &tiny_http::Request) -> bool {
        let from_here = req.remote_addr().is_some_and(|a| a.ip().is_loopback());
        let host = req
            .headers()
            .iter()
            .find(|h| h.field.equiv("Host"))
            .map(|h| h.value.as_str().to_owned())
            .unwrap_or_default();
        let named_here = [
            format!("127.0.0.1:{}", self.port),
            format!("localhost:{}", self.port),
            format!("[::1]:{}", self.port),
        ]
        .contains(&host);
        from_here && named_here
    }

    fn state(&self, access: &Access) -> Response {
        let status = self.status.lock().unwrap().clone();
        let t = now();
        let devices: Vec<_> = access
            .devices
            .iter()
            .map(|d| {
                json!({
                    "fingerprint": d.fingerprint,
                    "name": d.name,
                    "paired": t.saturating_sub(d.paired),
                    "lastSeen": t.saturating_sub(d.last_seen),
                })
            })
            .collect();
        let code = access.one_time_code().map(|c| {
            let until = access.one_time.as_ref().map_or(0, |(_, u)| *u);
            json!({ "code": c, "left": until.saturating_sub(t), "for": ONE_TIME_FOR.as_secs() })
        });
        let people: Vec<_> = status.people.iter().map(|(name, control)| json!({ "name": name, "control": control })).collect();
        let body = json!({
            "viewer": status.viewer,
            "people": people,
            "screen": status.screen,
            "devices": devices,
            "askEveryTime": access.ask_every_time,
            "connectionNotices": !access.quiet_connections,
            "password": access.password.is_some(),
            "code": code,
            "about": self.about,
            "fingerprint": self.fingerprint,
            "version": env!("CARGO_PKG_VERSION"),
            "server": crate::server::load().map(|e| e.url),
            "diagnosticsMinutes": crate::diagnostics::minutes_left(),
            "diagnosticsKept": crate::diagnostics::kept(),
            "chatSound": !access.chat_sound_off,
            "runCommand": !access.run_command_off,
            "forwarding": !access.forward_off,
            "forwardingOthers": access.forward_others,
            "printing": !access.print_off,
            "printingState": crate::print::state_words(),
            "runsAs": crate::server::runs_as(false),
            "upgradeState": crate::upgrade::progress().state,
            "upgradeDetail": crate::upgrade::progress().detail,
        });
        tiny_http::Response::from_data(body.to_string().into_bytes())
            .with_header(header("Content-Type", "application/json"))
            .with_header(header("Cache-Control", "no-store"))
    }
}

fn header(name: &str, value: &str) -> tiny_http::Header {
    tiny_http::Header::from_bytes(name.as_bytes(), value.as_bytes()).expect("a valid header")
}

fn text(status: u16, message: &str) -> Response {
    tiny_http::Response::from_data(message.as_bytes().to_vec())
        .with_status_code(status)
        .with_header(header("Content-Type", "text/plain; charset=utf-8"))
}

#[cfg(test)]
mod tray_state_tests {
    use super::*;

    #[test]
    fn the_most_pressing_state_shows() {
        let mut s = Status { viewer: Some("Jay".into()), recording: true, asking: true, server: Some(false), ..Default::default() };
        assert_eq!(s.tray_state(), TrayState::Asking);
        s.asking = false;
        assert_eq!(s.tray_state(), TrayState::Recording);
        assert_eq!(s.tray_line(), "Jay is connected and recording");
        s.recording = false;
        s.recorded = true;
        assert_eq!(s.tray_line(), "Jay is connected; the session is recorded");
        assert_eq!(s.tray_state(), TrayState::Recording);
        s.recorded = false;
        assert_eq!(s.tray_state(), TrayState::Connected);
        s.viewer = None;
        assert_eq!(s.tray_state(), TrayState::Offline);
        s.server = None;
        assert_eq!(s.tray_state(), TrayState::Idle);
        assert_eq!(s.tray_line(), "Nobody is connected");
    }
}

#[cfg(test)]
mod chat_route_tests {
    use super::*;
    use std::io::Write as _;
    use std::net::TcpStream;

    // One HTTP/1.1 request to the test server, returning (status line, body).
    fn request(port: u16, method: &str, path: &str, token: Option<&str>, body: Option<&str>) -> (String, String) {
        let mut s = TcpStream::connect(("127.0.0.1", port)).unwrap();
        let mut head = format!("{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n");
        if let Some(t) = token {
            head.push_str(&format!("X-Periscope-Token: {t}\r\n"));
        }
        if let Some(b) = body {
            head.push_str(&format!("Content-Type: text/plain\r\nContent-Length: {}\r\n", b.len()));
        }
        head.push_str("\r\n");
        if let Some(b) = body {
            head.push_str(b);
        }
        s.write_all(head.as_bytes()).unwrap();
        let mut raw = String::new();
        s.read_to_string(&mut raw).unwrap();
        let (headers, body) = raw.split_once("\r\n\r\n").unwrap_or((&raw, ""));
        (headers.lines().next().unwrap_or("").to_owned(), body.to_owned())
    }

    #[test]
    fn the_person_at_the_computer_can_open_chat_and_reply() {
        // A real server on loopback, served by handle() exactly as the agent does.
        let server = std::sync::Arc::new(tiny_http::Server::http("127.0.0.1:0").unwrap());
        let port = server.server_addr().to_ip().unwrap().port();
        let chat: crate::chat::Chat = std::sync::Arc::default();
        let settings = std::sync::Arc::new(Settings::new(port, crate::about::about(), "fp".to_owned(), chat.clone()));
        // Someone's connected, so a reply is allowed.
        chat.lock().unwrap().begin("AA", "Ann (Firefox on Linux)", false);
        settings.status.lock().unwrap().viewer = Some("Ann".to_owned());
        let token = settings.token.clone();
        {
            let (server, settings) = (server.clone(), settings.clone());
            std::thread::spawn(move || {
                for mut req in server.incoming_requests() {
                    match settings.handle(&mut req) {
                        Some(resp) => req.respond(resp).ok(),
                        None => req.respond(text(404, "no")).ok(),
                    };
                }
            });
        }

        // The chat page itself: served to anyone on the computer, token baked in.
        let (status, page) = request(port, "GET", "/chat", None, None);
        assert!(status.contains("200"), "{status}");
        assert!(page.contains(&token) && !page.contains("{{TOKEN}}"));
        assert!(page.contains("Chat"));

        // The conversation, read with the page's token.
        let (status, state) = request(port, "GET", "/api/chat", Some(&token), None);
        assert!(status.contains("200"), "{status}");
        assert!(state.contains("\"revision\"") && state.contains("Ann"));

        // Without the token: refused, but not with the administrator message.
        let (status, _) = request(port, "GET", "/api/chat", None, None);
        assert!(status.contains("403"));

        // A reply from the computer goes to the viewer.
        let (status, state) = request(port, "POST", "/api/chat", Some(&token), Some("on my way"));
        assert!(status.contains("200"), "{status}");
        assert!(state.contains("on my way"));
        let chat = chat.lock().unwrap();
        assert!(chat.messages.iter().any(|m| m.here && m.text == "on my way"));
        assert_eq!(chat.to_send.len(), 1);
        drop(chat);

        // The card in a service's tray: the conversation as the card shows
        // it, then again as soon as it changes (and only then).
        let (status, card) = request(port, "GET", "/api/chat/card", Some(&token), None);
        assert!(status.contains("200"), "{status}");
        let card: Value = serde_json::from_str(&card).unwrap();
        assert_eq!(card["name"], "Ann");
        assert_eq!(card["delivery"], "Sending");
        assert!(card_client_here());
        let revision = card["revision"].as_u64().unwrap();
        let waiting = std::thread::spawn(move || {
            let started = std::time::Instant::now();
            let (_, card) = request(port, "GET", &format!("/api/chat/card?after={revision}"), Some(&token), None);
            (started.elapsed(), serde_json::from_str::<Value>(&card).unwrap())
        });
        std::thread::sleep(std::time::Duration::from_millis(400));
        settings.chat.lock().unwrap().from_viewer("v1", "thanks");
        let (took, card) = waiting.join().unwrap();
        assert!(took >= std::time::Duration::from_millis(350) && took < std::time::Duration::from_secs(5), "{took:?}");
        assert!(card["revision"].as_u64().unwrap() > revision);
        assert_eq!(card["unread"], 1);
        assert_eq!(card["messages"].as_array().unwrap().last().unwrap()["text"], "thanks");
        // Without the token: nothing.
        let (status, _) = request(port, "GET", "/api/chat/card", None, None);
        assert!(status.contains("403"));
    }
}
