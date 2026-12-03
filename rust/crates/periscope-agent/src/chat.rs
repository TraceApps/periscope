//! Chat between whoever's connected and whoever's at the computer, for as
//! long as they're connected.
//!
//! The viewer's messages arrive on its input channel ("c" and the message
//! as JSON: an id and the text) and are acknowledged by id ("c" and
//! {"ack": id}), so one sent as the connection drops is sent again on the
//! next, and taken once. Messages from here go the other way ("c" and the
//! message: id, from, text, when) as soon as there's a viewer to hear them.
//!
//! At the computer, each message is a notification with a reply box where
//! the desktop has one (KDE Plasma's), and the conversation is on the
//! settings page (opened from the notification or the tray icon); a help
//! session's agent prints it in its terminal window instead, and takes a
//! reply typed there.
//!
//! Nothing of it is kept: it goes when the screen is let go, or someone
//! else connects, and it's never logged.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex};

use serde::Serialize;

/// The longest message taken, in characters.
pub const MOST: usize = 2000;

#[derive(Clone, Serialize, Debug, PartialEq)]
pub struct Message {
    pub id: String,
    /// Who wrote it, by name.
    pub from: String,
    /// Written here, at the computer.
    pub here: bool,
    pub text: String,
    /// When (seconds since 1970).
    pub at: u64,
}

#[derive(Default)]
pub struct State {
    pub messages: Vec<Message>,
    /// Written here and not yet sent to the viewer.
    pub to_send: VecDeque<Message>,
    /// The viewer it's with (its fingerprint), and its name.
    with: Option<String>,
    pub viewer_name: Option<String>,
    /// A share link's guest (nobody in particular, let in as "Guest (link
    /// 3fK2)"): their page has no chat, and one that sends it anyway isn't
    /// heard, so a link can't be used to put notifications on the computer.
    guest: bool,
    /// Goes up with every message, for the settings page to notice.
    pub revision: u64,
}

pub type Chat = Arc<Mutex<State>>;

impl State {
    /// A viewer in: the conversation is with it, a new one if it's another.
    pub fn begin(&mut self, fingerprint: &str, name: &str) {
        if self.with.as_deref() != Some(fingerprint) {
            self.end();
            self.with = Some(fingerprint.to_owned());
        }
        // Its name as shown to people: without the device ("Jay (Chrome
        // on Android)" is Jay).
        self.viewer_name = Some(name.split(" (").next().unwrap_or(name).trim().to_owned());
        self.guest = name.starts_with("Guest (link ");
    }

    /// Over: nothing of it kept.
    pub fn end(&mut self) {
        let was = !self.messages.is_empty();
        *self = Self { revision: self.revision + u64::from(was), ..Self::default() };
    }

    /// Whether the one watching is a share link's guest, who has no chat.
    pub fn guest(&self) -> bool {
        self.guest
    }

    /// A message from the viewer: Some when it's new (one sent again after a
    /// reconnect is taken once).
    pub fn from_viewer(&mut self, id: &str, text: &str) -> Option<Message> {
        if self.guest {
            return None;
        }
        let text = clean(text)?;
        if self.messages.iter().any(|m| !m.here && m.id == id) {
            return None;
        }
        let m = Message {
            id: id.chars().take(64).collect(),
            from: self.viewer_name.clone().unwrap_or_else(|| "Viewer".to_owned()),
            here: false,
            text,
            at: crate::access::now(),
        };
        self.messages.push(m.clone());
        self.revision += 1;
        Some(m)
    }

    /// A message written here, to go to the viewer.
    pub fn from_here(&mut self, text: &str) -> Option<Message> {
        let text = clean(text)?;
        let mut id = [0u8; 9];
        getrandom::getrandom(&mut id).expect("the system has no randomness");
        let m = Message {
            id: id.iter().map(|b| format!("{b:02x}")).collect(),
            from: local_name(),
            here: true,
            text,
            at: crate::access::now(),
        };
        self.messages.push(m.clone());
        self.to_send.push_back(m.clone());
        self.revision += 1;
        Some(m)
    }
}

/// [text] trimmed and cut to [MOST], or None when there's nothing.
fn clean(text: &str) -> Option<String> {
    let text = text.trim();
    (!text.is_empty()).then(|| text.chars().take(MOST).collect())
}

/// Who's at the computer, as the viewer sees them.
pub fn local_name() -> String {
    crate::os::local_name()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_share_link_s_guest_has_no_chat() {
        let mut c = State::default();
        c.begin("fp", "Guest (link 3fK2)");
        assert!(c.guest());
        // What its page sends isn't taken (and so isn't acknowledged).
        assert!(c.from_viewer("m1", "hello").is_none());
        c.begin("fp2", "Jay (Chrome on Linux)");
        assert!(!c.guest());
        assert!(c.from_viewer("m2", "hello").is_some());
    }

    #[test]
    fn a_message_sent_again_is_taken_once() {
        let mut chat = State::default();
        chat.begin("AA", "Jay (Chrome on Android)");
        let m = chat.from_viewer("1", "  hello  ").unwrap();
        assert_eq!((m.from.as_str(), m.text.as_str()), ("Jay", "hello"));
        assert!(chat.from_viewer("1", "hello").is_none());
        assert!(chat.from_viewer("2", "   ").is_none());
        // A reply here goes out.
        chat.from_here("hi").unwrap();
        assert_eq!(chat.to_send.len(), 1);
        // The same viewer back: the same conversation; another: a new one.
        chat.begin("AA", "Jay (Chrome on Android)");
        assert_eq!(chat.messages.len(), 2);
        chat.begin("BB", "Ann");
        assert!(chat.messages.is_empty() && chat.to_send.is_empty());
        // A share link's guest isn't heard, whatever their page sends.
        chat.begin("CC", "Guest (link 3fK2) (Chrome on Linux)");
        assert!(chat.from_viewer("9", "click this").is_none());
        // Someone called Guest who signed in is.
        chat.begin("DD", "Guest (Chrome on Linux)");
        assert!(chat.from_viewer("9", "hello").is_some());
    }
}
