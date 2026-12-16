//! The chat card for a Windows service: the service has no window in the
//! person's session, so their tray (`periscope-agent tray`, which runs
//! there) holds the card, and the conversation comes from the service over
//! the same loopback web server the tray already asks (with the chat
//! page's token): `/api/chat/card?after=N` answers when it's changed from
//! revision N (or in 20 seconds), and what the person does goes back the
//! way the chat page's does (`/api/chat`, `/api/chat/typing`,
//! `/api/chat?seen=1`).

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::Deserialize;

use super::ui;
use crate::chat::{Delivery, Message, TYPING_EVERY};

/// The conversation as the service sends it (settings.rs, card_state).
#[derive(Deserialize, Debug, Default)]
pub struct Sent {
    pub name: Option<String>,
    pub device: Option<String>,
    #[serde(default)]
    pub connected: bool,
    #[serde(default)]
    pub messages: Vec<Message>,
    pub delivery: Option<Delivery>,
    pub typing_ms: Option<u64>,
    #[serde(default)]
    pub unread: usize,
    #[serde(default)]
    pub revision: u64,
    #[serde(default = "yes")]
    pub sound: bool,
    /// The notes to show now (none while someone's viewing; a service from
    /// before notes sends none).
    #[serde(default)]
    pub notes: Vec<crate::notes::Note>,
}

fn yes() -> bool {
    true
}

/// What the card shows, as last heard.
#[derive(Default)]
struct Mirror {
    sent: Sent,
    /// When the typing dots go by themselves.
    typing_until: Option<Instant>,
    heard: bool,
}

enum Act {
    Send(String),
    Typing(bool),
    Shown,
    NoteRead(String),
}

pub struct Remote {
    mirror: Mutex<Mirror>,
    acts: Mutex<Sender<Act>>,
    /// Typing said to the service (true), when last.
    typing_said: Mutex<Option<Instant>>,
    /// The newest message from the viewer said to be read, and whether
    /// that's on its way.
    shown_for: Mutex<Option<String>>,
}

/// Whether a new message plays the sound (the service's setting).
static SOUND: AtomicBool = AtomicBool::new(true);

pub fn sound() -> bool {
    SOUND.load(Ordering::Relaxed)
}

impl Remote {
    pub fn view(&self) -> ui::View {
        let m = self.mirror.lock().unwrap();
        let s = &m.sent;
        ui::View {
            name: s.name.clone().unwrap_or_else(|| "Viewer".to_owned()),
            device: s.device.clone(),
            connected: s.connected,
            messages: s.messages.clone(),
            delivery: s.delivery,
            typing: m.typing_until.is_some_and(|t| Instant::now() < t),
            unread: s.unread,
        }
    }

    pub fn notes(&self) -> Vec<ui::NoteView> {
        self.mirror.lock().unwrap().sent.notes.iter().cloned().map(ui::NoteView::from).collect()
    }

    /// Got It: gone from the card at once, and the service told.
    pub fn note_read(&self, id: &str) {
        self.mirror.lock().unwrap().sent.notes.retain(|n| n.id != id);
        let _ = self.acts.lock().unwrap().send(Act::NoteRead(id.to_owned()));
        super::wake(super::window::Wake::Notes);
    }

    pub fn typing_until(&self) -> Option<Instant> {
        self.mirror.lock().unwrap().typing_until
    }

    /// Whether it's connected, and whether the conversation is over (the
    /// card goes).
    pub fn state(&self) -> (bool, bool) {
        let m = self.mirror.lock().unwrap();
        (m.sent.connected, m.heard && m.sent.name.is_none() && m.sent.messages.is_empty())
    }

    pub fn send(&self, text: &str) {
        *self.typing_said.lock().unwrap() = None;
        let _ = self.acts.lock().unwrap().send(Act::Send(text.to_owned()));
    }

    /// The reply box changed: typing said as the agent's own chat says it
    /// (at most every few seconds while it goes on, its end once).
    pub fn typing(&self, has_text: bool, now: Instant) {
        let mut said = self.typing_said.lock().unwrap();
        if has_text {
            if said.is_none_or(|at| now.duration_since(at) >= TYPING_EVERY) {
                *said = Some(now);
                let _ = self.acts.lock().unwrap().send(Act::Typing(true));
            }
        } else if said.take().is_some() {
            let _ = self.acts.lock().unwrap().send(Act::Typing(false));
        }
    }

    /// The card is in front of the person: read, said once for each newest
    /// message from the viewer.
    pub fn shown(&self) {
        let newest = {
            let m = self.mirror.lock().unwrap();
            m.sent.messages.iter().rev().find(|m| !m.here).map(|m| m.id.clone())
        };
        let mut shown = self.shown_for.lock().unwrap();
        if newest.is_some() && *shown != newest {
            *shown = newest;
            let _ = self.acts.lock().unwrap().send(Act::Shown);
        }
    }

    /// [sent] heard from the service: whether anything changed, and
    /// whether a new message from the viewer came with it (the card opens
    /// for it, as it does in the agent itself).
    fn take(&self, sent: Sent) -> (bool, bool, bool) {
        let mut m = self.mirror.lock().unwrap();
        let notes = sent.notes != m.sent.notes;
        let ids = |s: &Sent| s.messages.iter().filter(|m| !m.here).map(|m| m.id.clone()).collect::<Vec<_>>();
        let before = ids(&m.sent);
        let arrived = ids(&sent).iter().any(|id| !before.contains(id)) && sent.unread > 0;
        let changed = !m.heard || sent.revision != m.sent.revision;
        m.typing_until = sent.typing_ms.map(|ms| Instant::now() + Duration::from_millis(ms));
        SOUND.store(sent.sound, Ordering::Relaxed);
        m.sent = sent;
        m.heard = true;
        (changed, arrived, notes)
    }
}

/// Starts following the service's conversation on [port].
pub fn start(port: u16) -> Arc<Remote> {
    let (tx, rx) = channel();
    let remote = Arc::new(Remote {
        mirror: Mutex::default(),
        acts: Mutex::new(tx),
        typing_said: Mutex::default(),
        shown_for: Mutex::default(),
    });
    let token = Arc::new(Mutex::new(String::new()));
    {
        let (remote, token) = (remote.clone(), token.clone());
        std::thread::Builder::new().name("chat-follow".into()).spawn(move || follow(port, &remote, &token)).ok();
    }
    std::thread::Builder::new().name("chat-act".into()).spawn(move || act(port, rx, &token)).ok();
    remote
}

fn agent() -> ureq::Agent {
    ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(30)))
        .http_status_as_error(false)
        .build()
        .new_agent()
}

/// The chat page's token, from the page (anyone on this computer may open
/// it, so the tray may too).
fn fetch_token(agent: &ureq::Agent, port: u16) -> Option<String> {
    let page = agent
        .get(&format!("http://127.0.0.1:{port}/chat"))
        .header("Host", &format!("127.0.0.1:{port}"))
        .call()
        .ok()?
        .body_mut()
        .read_to_string()
        .ok()?;
    token_in(&page)
}

/// The token in the chat page (`const TOKEN = '...'`).
pub fn token_in(page: &str) -> Option<String> {
    let rest = page.split("const TOKEN = '").nth(1)?;
    let token = rest.split('\'').next()?;
    (!token.is_empty() && token.chars().all(|c| c.is_ascii_alphanumeric())).then(|| token.to_owned())
}

fn follow(port: u16, remote: &Remote, token: &Mutex<String>) {
    let agent = agent();
    let mut revision: Option<u64> = None;
    loop {
        let t = token.lock().unwrap().clone();
        if t.is_empty() {
            match fetch_token(&agent, port) {
                Some(t) => *token.lock().unwrap() = t,
                None => std::thread::sleep(Duration::from_secs(2)),
            }
            continue;
        }
        let url = match revision {
            Some(r) => format!("http://127.0.0.1:{port}/api/chat/card?after={r}"),
            None => format!("http://127.0.0.1:{port}/api/chat/card"),
        };
        let answer = agent.get(&url).header("Host", &format!("127.0.0.1:{port}")).header("X-Periscope-Token", &t).call();
        match answer {
            Ok(mut r) if r.status() == 200 => match r.body_mut().read_json::<Sent>() {
                Ok(sent) => {
                    revision = Some(sent.revision);
                    let (changed, arrived, notes) = remote.take(sent);
                    if notes {
                        super::wake(super::window::Wake::Notes);
                    }
                    if arrived {
                        super::arrived();
                    } else if changed {
                        super::wake(super::window::Wake::Changed);
                    }
                }
                Err(_) => std::thread::sleep(Duration::from_secs(1)),
            },
            // A new service (a new token): asked for again.
            Ok(r) if r.status() == 403 => {
                token.lock().unwrap().clear();
                revision = None;
            }
            _ => std::thread::sleep(Duration::from_secs(2)),
        }
    }
}

fn act(port: u16, acts: Receiver<Act>, token: &Mutex<String>) {
    let agent = agent();
    for a in acts {
        let t = token.lock().unwrap().clone();
        let base = format!("http://127.0.0.1:{port}");
        let host = format!("127.0.0.1:{port}");
        let done = match a {
            Act::Send(text) => agent.post(&format!("{base}/api/chat")).header("Host", &host).header("X-Periscope-Token", &t).send(text.as_str()),
            Act::Typing(on) => {
                agent.post(&format!("{base}/api/chat/typing")).header("Host", &host).header("X-Periscope-Token", &t).send(if on { "on" } else { "off" })
            }
            Act::Shown => agent.get(&format!("{base}/api/chat?seen=1")).header("Host", &host).header("X-Periscope-Token", &t).call(),
            Act::NoteRead(id) => agent.post(&format!("{base}/api/chat/note-read")).header("Host", &host).header("X-Periscope-Token", &t).send(id.as_str()),
        };
        if let Err(e) = done {
            logln!("the chat card couldn't reach the service: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sent(json: serde_json::Value) -> Sent {
        serde_json::from_value(json).unwrap()
    }

    fn remote() -> (Arc<Remote>, Receiver<Act>) {
        let (tx, rx) = channel();
        let r = Arc::new(Remote { mirror: Mutex::default(), acts: Mutex::new(tx), typing_said: Mutex::default(), shown_for: Mutex::default() });
        (r, rx)
    }

    #[test]
    fn the_token_is_read_from_the_chat_page() {
        assert_eq!(token_in("<script>\nconst TOKEN = 'ab12cd';\n").as_deref(), Some("ab12cd"));
        assert_eq!(token_in("const TOKEN = '{{TOKEN}}';"), None);
        assert_eq!(token_in("nothing"), None);
    }

    /// What the service sends shows as the agent's own card would show it,
    /// a new message from the viewer opens the card, and a change of
    /// anything else only redraws it.
    #[test]
    fn the_service_s_conversation_drives_the_card() {
        let (r, _rx) = remote();
        let msg = |id: &str, here: bool| serde_json::json!({ "id": id, "from": if here { "Sam" } else { "Ann" }, "here": here, "text": "hi", "at": 1, "sent": true });
        let (changed, arrived, _) = r.take(sent(serde_json::json!({
            "name": "Ann Lee", "device": "Firefox on Linux", "connected": true,
            "messages": [msg("v1", false)], "delivery": null, "typing_ms": 4000, "unread": 1, "revision": 3, "sound": false,
        })));
        assert!(changed && arrived);
        let v = r.view();
        assert_eq!((v.name.as_str(), v.device.as_deref(), v.connected, v.unread, v.typing), ("Ann Lee", Some("Firefox on Linux"), true, 1, true));
        assert!(!r.mirror.lock().unwrap().sent.sound, "the service says no sound");
        // A reply from here and its Seen: changed, nothing new arrived.
        let (changed, arrived, _) = r.take(sent(serde_json::json!({
            "name": "Ann Lee", "connected": true, "messages": [msg("v1", false), msg("h1", true)], "delivery": "Seen", "unread": 0, "revision": 5,
        })));
        assert!(changed && !arrived);
        assert_eq!(r.view().delivery, Some(Delivery::Seen));
        assert!(!r.view().typing);
        // The same again (the wait ran out): nothing to do.
        let (changed, arrived, _) = r.take(sent(serde_json::json!({
            "name": "Ann Lee", "connected": true, "messages": [msg("v1", false), msg("h1", true)], "delivery": "Seen", "unread": 0, "revision": 5,
        })));
        assert!(!changed && !arrived);
        // A note to show (nobody's viewing now): the card hears it.
        let (_, _, notes) = r.take(sent(serde_json::json!({
            "name": "Ann Lee", "connected": true, "messages": [msg("v1", false), msg("h1", true)], "delivery": "Seen", "unread": 0, "revision": 7,
            "notes": [{ "id": "12", "from": "Sam Rivera", "text": "Printer's updated.", "at": 5 }],
        })));
        assert!(notes);
        assert_eq!(r.notes()[0].from, "Sam Rivera");
        // Over: the card goes.
        r.take(sent(serde_json::json!({ "name": null, "connected": false, "messages": [], "revision": 6 })));
        assert_eq!(r.state(), (false, true));
    }

    /// What the person does goes to the service once, not on every frame
    /// or every key.
    #[test]
    fn the_card_s_doings_go_to_the_service_sparingly() {
        let (r, rx) = remote();
        let msg = |id: &str| serde_json::json!({ "id": id, "from": "Ann", "here": false, "text": "hi", "at": 1, "sent": true });
        r.take(sent(serde_json::json!({ "name": "Ann", "connected": true, "messages": [msg("v1")], "unread": 1, "revision": 1 })));
        r.shown();
        r.shown();
        r.shown();
        let now = Instant::now();
        r.typing(true, now);
        r.typing(true, now + Duration::from_millis(500));
        r.typing(false, now + Duration::from_secs(1));
        r.typing(false, now + Duration::from_secs(2));
        r.send("on my way");
        let acts: Vec<String> = rx
            .try_iter()
            .map(|a| match a {
                Act::Send(t) => format!("send {t}"),
                Act::Typing(on) => format!("typing {on}"),
                Act::Shown => "shown".to_owned(),
                Act::NoteRead(id) => format!("read {id}"),
            })
            .collect();
        assert_eq!(acts, ["shown", "typing true", "typing false", "send on my way"]);
        // A newer message: read again.
        r.take(sent(serde_json::json!({ "name": "Ann", "connected": true, "messages": [msg("v1"), msg("v2")], "unread": 1, "revision": 2 })));
        r.shown();
        assert_eq!(rx.try_iter().count(), 1);
    }
}
