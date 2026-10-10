//! The agent's settings, as a page in the browser on this computer only:
//! who's connected, a chat with them (crate::chat), the paired devices, the
//! ways in (see crate::access), and diagnostics (crate::diagnostics).
//! Opened from the tray icon.
//!
//! Only this computer gets it: the request must come from the loopback
//! address and name it as its host (so another site in the browser can't
//! reach it through a name of its own), and every change carries a token
//! that only the page has (so another page can't make one).

use std::io::Read as _;
use std::sync::{Arc, Mutex};

use periscope_stream::wire::About;
use serde_json::json;

use crate::access::{Access, ONE_TIME_FOR, now};

const PAGE: &str = include_str!("settings.html");

/// What the page shows beside what's kept: who's connected now.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Status {
    /// The device watching, by name.
    pub viewer: Option<String>,
    /// Whether the screen is taken (the desktop shows it's being shared).
    pub screen: bool,
    /// Whether the one watching is recording what's on the screen.
    pub recording: bool,
    /// Someone's asking to connect, waiting for an answer at the computer.
    pub asking: bool,
    /// Whether it's connected to its Periscope Server (None: it has none).
    pub server: Option<bool>,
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
        } else if self.viewer.is_some() && self.recording {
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

    pub fn url(&self) -> String {
        format!("http://127.0.0.1:{}/settings", self.port)
    }

    /// The page's answer to [req], or None when it isn't the page's.
    pub fn handle(&self, req: &mut tiny_http::Request) -> Option<Response> {
        let url = req.url().to_owned();
        if url != "/settings" && !url.starts_with("/api/") {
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
            let body = json!({
                "viewer": status.viewer,
                "screen": status.screen,
                "recording": status.recording,
                "asking": status.asking,
                "server": status.server,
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
        // The service's settings change who may take over this computer, so
        // only an administrator on it may open them.
        #[cfg(target_os = "linux")]
        if crate::hostd::system_mode()
            && !req
                .remote_addr()
                .and_then(|a| crate::hostd::connection_owner(a.port(), self.port))
                .is_some_and(crate::hostd::is_admin_uid)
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
            // The conversation with whoever's connected, and a message to them.
            (tiny_http::Method::Get, "/api/chat") => return Some(self.chat_state()),
            (tiny_http::Method::Post, "/api/chat") => {
                if self.status.lock().unwrap().viewer.is_none() {
                    return Some(text(409, "Nobody's connected to chat with."));
                }
                self.chat.lock().unwrap().from_here(&body);
                return Some(self.chat_state());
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
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_millis(800));
                    #[cfg(target_os = "linux")]
                    if crate::hostd::system_mode() {
                        let _ = crate::hostd::uninstall_detached(forget);
                        return;
                    }
                    #[cfg(windows)]
                    if crate::win::paths::service_mode() {
                        let _ = crate::win::system::uninstall_detached(forget);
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
        Some(self.state(&access))
    }

    fn chat_state(&self) -> Response {
        let chat = self.chat.lock().unwrap();
        let body = json!({
            "with": chat.viewer_name,
            "connected": self.status.lock().unwrap().viewer.is_some(),
            "messages": chat.messages,
            "revision": chat.revision,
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
        let body = json!({
            "viewer": status.viewer,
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
            "chatRevision": self.chat.lock().unwrap().revision,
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
        assert_eq!(s.tray_state(), TrayState::Connected);
        s.viewer = None;
        assert_eq!(s.tray_state(), TrayState::Offline);
        s.server = None;
        assert_eq!(s.tray_state(), TrayState::Idle);
        assert_eq!(s.tray_line(), "Nobody is connected");
    }
}
