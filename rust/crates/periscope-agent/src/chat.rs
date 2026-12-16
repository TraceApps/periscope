//! Chat between whoever's connected and whoever's at the computer, for as
//! long as they're connected.
//!
//! The viewer's messages arrive on its input channel ("c" and the message
//! as JSON: an id and the text) and are acknowledged by id ("c" and
//! {"ack": id}), so one sent as the connection drops is sent again on the
//! next, and taken once. Messages from here go the other way ("c" and the
//! message: id, from, text, when) as soon as there's a viewer to hear them,
//! and a viewer from 1.0 on acknowledges them the same way (Sent here).
//! Both sides also say what their person has seen ({"seen": id}: that
//! message and every one before it) and when they're typing
//! ({"typing": true/false}), which About.chat_live tells viewers.
//!
//! At the computer, the conversation is the chat card (crate::card), drawn
//! by the agent itself; where no window can be made, a notification (with a
//! reply box where the desktop has one) and the chat page. A help session's
//! agent also prints it in its terminal window and takes a reply typed
//! there, kept until the helper is connected.
//!
//! Nothing of it is kept: it goes when the screen is let go (a minute after
//! the viewer leaves), or someone else connects, and it's never logged.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};

/// The longest message taken, in characters.
pub const MOST: usize = 2000;
/// Typing said again at most this often while it goes on.
pub const TYPING_EVERY: Duration = Duration::from_secs(3);
/// The other side's typing dots go this long after the last word of it.
pub const TYPING_FOR: Duration = Duration::from_secs(6);

#[derive(Clone, Serialize, Deserialize, Debug, PartialEq)]
pub struct Message {
    pub id: String,
    /// Who wrote it, by name.
    pub from: String,
    /// Written here, at the computer.
    pub here: bool,
    pub text: String,
    /// When (seconds since 1970).
    pub at: u64,
    /// Written here and acknowledged by the viewer (Sent).
    pub sent: bool,
}

/// What the person here is told under their last message.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Delivery {
    /// Nobody to send it to yet: it goes when they're back.
    Waiting,
    /// On its way, not yet acknowledged.
    Sending,
    Sent,
    /// Shown to the viewer's person.
    Seen,
}

impl Delivery {
    pub fn word(self, name: &str) -> String {
        match self {
            Self::Waiting => format!("Waiting for {name}"),
            Self::Sending => "Sending".to_owned(),
            Self::Sent => "Sent".to_owned(),
            Self::Seen => "Seen".to_owned(),
        }
    }
}

#[derive(Default)]
pub struct State {
    pub messages: Vec<Message>,
    /// Written here and not yet sent to the viewer.
    pub to_send: VecDeque<Message>,
    /// Seen and typing, to say to the viewer (wire lines), in order.
    pub to_say: VecDeque<String>,
    /// The viewer it's with (its fingerprint), and its name.
    with: Option<String>,
    pub viewer_name: Option<String>,
    /// The viewer's device, as its name says it ("Chrome on Android").
    pub device: Option<String>,
    /// A share link's guest (nobody in particular, let in as "Guest (link
    /// 3fK2)"): their page has no chat, and one that sends it anyway isn't
    /// heard, so a link can't be used to put notifications on the computer.
    guest: bool,
    /// The viewer is connected now (it may come back within a minute, the
    /// conversation kept for it).
    pub connected: bool,
    /// The viewer's last own message shown to their person ("seen").
    seen_upto: Option<String>,
    /// The newest viewer message said to be seen here.
    seen_said: Option<String>,
    /// Viewer messages not yet shown to the person here.
    pub unread: usize,
    /// The viewer's person is typing, until then.
    their_typing: Option<Instant>,
    /// Typing said to the viewer (true), when last.
    typing_said: Option<Instant>,
    /// Goes up with every change, for whatever shows it to notice.
    pub revision: u64,
}

pub type Chat = Arc<Mutex<State>>;

/// Called on every change (the chat card wakes to it).
static ON_CHANGE: OnceLock<Box<dyn Fn() + Send + Sync>> = OnceLock::new();

/// Sets what's called on every change (once).
pub fn on_change(f: impl Fn() + Send + Sync + 'static) {
    let _ = ON_CHANGE.set(Box::new(f));
}

impl State {
    fn changed(&mut self) {
        self.revision += 1;
        if let Some(f) = ON_CHANGE.get() {
            f();
        }
    }

    /// A viewer in: the conversation is with it, a new one if it's another
    /// and nobody else is on ([others]: people on with it, Together, who
    /// share the one conversation). What was written here before anyone
    /// came (a help session's first lines) waits for them and goes now.
    pub fn begin(&mut self, fingerprint: &str, name: &str, others: bool) {
        if !others && self.with.as_deref().is_some_and(|w| w != fingerprint) {
            self.end();
        }
        self.with = Some(fingerprint.to_owned());
        // Its name as shown to people: without the device ("Jay (Chrome
        // on Android)" is Jay, on Chrome on Android).
        let (short, device) = split_name(name);
        self.viewer_name = Some(short);
        self.device = device;
        self.guest = name.starts_with("Guest (link ");
        self.connected = true;
        self.changed();
    }

    /// The viewer gone (it may be back within a minute: the conversation
    /// stays until the screen is let go).
    pub fn left(&mut self) {
        if self.connected {
            self.connected = false;
            self.their_typing = None;
            self.typing_said = None;
            self.to_say.clear();
            self.changed();
        }
    }

    /// Over: nothing of it kept.
    pub fn end(&mut self) {
        let was = self.with.is_some() || !self.messages.is_empty();
        *self = Self { revision: self.revision, ..Self::default() };
        if was {
            self.changed();
        }
    }

    /// Whether the one watching is a share link's guest, who has no chat.
    pub fn guest(&self) -> bool {
        self.guest
    }

    /// The viewer's name, or "Viewer".
    pub fn name(&self) -> &str {
        self.viewer_name.as_deref().unwrap_or("Viewer")
    }

    /// Who's on, by name alone, for the card's title ("Sam", "Sam and
    /// Jodie", "Sam, Jodie and Ann"), when more than one is (Together).
    pub fn present(&mut self, names: &[String]) {
        if names.len() < 2 {
            return;
        }
        let shown = match names {
            [a, b] => format!("{a} and {b}"),
            [rest @ .., last] => format!("{} and {last}", rest.join(", ")),
            [] => return,
        };
        if self.viewer_name.as_deref() != Some(shown.as_str()) || self.device.is_some() {
            self.viewer_name = Some(shown);
            self.device = None;
            self.changed();
        }
    }

    /// A message from the viewer: Some when it's new (one sent again after a
    /// reconnect is taken once).
    #[cfg(test)]
    pub fn from_viewer(&mut self, id: &str, text: &str) -> Option<Message> {
        let from = self.name().to_owned();
        self.from_person(id, text, &from, self.guest)
    }

    /// A message from one of several people on (Together), by name alone; a
    /// share link's guest ([guest]) isn't heard.
    pub fn from_person(&mut self, id: &str, text: &str, from: &str, guest: bool) -> Option<Message> {
        if guest {
            return None;
        }
        let text = clean(text)?;
        let id: String = id.chars().take(64).collect();
        if self.messages.iter().any(|m| !m.here && m.id == id) {
            return None;
        }
        let m = Message { id, from: from.to_owned(), here: false, text, at: crate::access::now(), sent: true };
        crate::session_report::chat(&m);
        self.messages.push(m.clone());
        self.unread += 1;
        // Their message ends their typing.
        self.their_typing = None;
        self.changed();
        Some(m)
    }

    /// A message written here, to go to the viewer (now, or when one's
    /// connected).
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
            sent: false,
        };
        crate::session_report::chat(&m);
        self.messages.push(m.clone());
        self.to_send.push_back(m.clone());
        // Sent: no longer typing.
        if self.typing_said.take().is_some() && self.connected {
            self.to_say.push_back(periscope_stream::wire::chat_typing(false));
        }
        self.changed();
        Some(m)
    }

    /// The viewer acknowledged the message [id] from here: Sent. Whether it
    /// was one.
    pub fn acked(&mut self, id: &str) -> bool {
        let Some(m) = self.messages.iter_mut().find(|m| m.here && m.id == id && !m.sent) else { return false };
        m.sent = true;
        self.changed();
        true
    }

    /// The viewer's person saw the message [id] from here, and every one
    /// before it.
    pub fn seen_by_viewer(&mut self, id: &str) {
        let Some(at) = self.messages.iter().position(|m| m.here && m.id == id) else { return };
        // Seen after one seen later is old news.
        if let Some(before) = self.seen_upto.as_ref().and_then(|s| self.messages.iter().position(|m| m.here && &m.id == s))
            && before >= at
        {
            return;
        }
        for m in self.messages[..=at].iter_mut().filter(|m| m.here) {
            m.sent = true;
        }
        self.seen_upto = Some(id.to_owned());
        self.changed();
    }

    /// The viewer's person is typing, or stopped.
    pub fn their_typing(&mut self, on: bool, now: Instant) {
        let was = self.their_typing.is_some();
        self.their_typing = on.then(|| now + TYPING_FOR);
        if was || on {
            self.changed();
        }
    }

    /// Whether the viewer's person is typing at [now] (the dots).
    pub fn typing_now(&self, now: Instant) -> bool {
        self.connected && self.their_typing.is_some_and(|until| now < until)
    }

    /// When the dots go by themselves, if they're up.
    pub fn typing_until(&self) -> Option<Instant> {
        self.their_typing.filter(|_| self.connected)
    }

    /// The person here was shown the conversation (the card open, not
    /// minimized; the chat page in front): their unread are read, and the
    /// viewer is told, once for its newest message.
    pub fn shown(&mut self) {
        let newest = self.messages.iter().rev().find(|m| !m.here).map(|m| m.id.clone());
        let mut changed = std::mem::take(&mut self.unread) > 0;
        if let Some(id) = newest
            && self.seen_said.as_ref() != Some(&id)
            && self.connected
        {
            self.to_say.push_back(periscope_stream::wire::chat_seen(&id));
            self.seen_said = Some(id);
            changed = true;
        }
        if changed {
            self.changed();
        }
    }

    /// The reply box here: [has_text] after a change at [now] (typed, or
    /// emptied). Typing is said at most every [TYPING_EVERY] while it goes
    /// on, and its end once, when the box is emptied.
    pub fn typing(&mut self, has_text: bool, now: Instant) {
        if !self.connected {
            return;
        }
        if has_text {
            if self.typing_said.is_none_or(|at| now.duration_since(at) >= TYPING_EVERY) {
                self.typing_said = Some(now);
                self.to_say.push_back(periscope_stream::wire::chat_typing(true));
                self.changed();
            }
        } else if self.typing_said.take().is_some() {
            self.to_say.push_back(periscope_stream::wire::chat_typing(false));
            self.changed();
        }
    }

    /// What the person here is told under their last message, if the last
    /// message is theirs.
    pub fn delivery(&self) -> Option<Delivery> {
        let last = self.messages.last().filter(|m| m.here)?;
        let seen = self.seen_upto.as_ref().is_some_and(|s| {
            let at = self.messages.iter().position(|m| m.here && &m.id == s);
            at.is_some_and(|at| at + 1 >= self.messages.len())
        });
        Some(if seen {
            Delivery::Seen
        } else if last.sent {
            Delivery::Sent
        } else if self.connected {
            Delivery::Sending
        } else {
            Delivery::Waiting
        })
    }

    /// A notification for what's unread ([unread] at least one): the
    /// message itself when it's one, "3 new messages" (the latest under it)
    /// when it's more, so a burst never shows as only its last.
    pub fn note(&self) -> Option<(String, String)> {
        let last = self.messages.iter().rev().find(|m| !m.here)?;
        Some(match self.unread {
            0 => return None,
            1 => (format!("Message from {}", last.from), last.text.clone()),
            n => (format!("{n} new messages"), format!("{}: {}", last.from, last.text)),
        })
    }
}

/// "Jay (Chrome on Android)": Jay, and Chrome on Android.
pub(crate) fn split_name(name: &str) -> (String, Option<String>) {
    let short = name.split(" (").next().unwrap_or(name).trim().to_owned();
    let device = name
        .rsplit_once(" (")
        .and_then(|(_, d)| d.strip_suffix(')'))
        .map(str::trim)
        .filter(|d| !d.is_empty() && !d.starts_with("link "))
        .map(str::to_owned);
    (short, device)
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
    fn several_people_share_one_conversation() {
        let mut c = State::default();
        c.begin("AA", "Sam (Chrome on Windows)", false);
        c.from_here("Hi");
        // Jodie joins: the conversation goes on, with both named.
        c.begin("BB", "Jodie (Pixel 10)", true);
        assert_eq!(c.messages.len(), 1);
        c.present(&["Sam".into(), "Jodie".into()]);
        assert_eq!(c.name(), "Sam and Jodie");
        assert_eq!(c.device, None);
        c.present(&["Sam".into(), "Jodie".into(), "Ann".into()]);
        assert_eq!(c.name(), "Sam, Jodie and Ann");
        // Each says who wrote it; a guest isn't heard.
        assert_eq!(c.from_person("1", "Hello", "Jodie", false).unwrap().from, "Jodie");
        assert!(c.from_person("2", "Hey", "Guest", true).is_none());
        // Someone else on their own: a new conversation.
        c.begin("CC", "Ann", false);
        assert!(c.messages.is_empty());
    }

    #[test]
    fn a_share_link_s_guest_has_no_chat() {
        let mut c = State::default();
        c.begin("fp", "Guest (link 3fK2)", false);
        assert!(c.guest());
        // What its page sends isn't taken (and so isn't acknowledged).
        assert!(c.from_viewer("m1", "hello").is_none());
        c.begin("fp2", "Jay (Chrome on Linux)", false);
        assert!(!c.guest());
        assert!(c.from_viewer("m2", "hello").is_some());
    }

    #[test]
    fn a_message_sent_again_is_taken_once() {
        let mut chat = State::default();
        chat.begin("AA", "Jay (Chrome on Android)", false);
        let m = chat.from_viewer("1", "  hello  ").unwrap();
        assert_eq!((m.from.as_str(), m.text.as_str()), ("Jay", "hello"));
        assert!(chat.from_viewer("1", "hello").is_none());
        assert!(chat.from_viewer("2", "   ").is_none());
        // A reply here goes out.
        chat.from_here("hi").unwrap();
        assert_eq!(chat.to_send.len(), 1);
        // The same viewer back: the same conversation; another: a new one.
        chat.begin("AA", "Jay (Chrome on Android)", false);
        assert_eq!(chat.messages.len(), 2);
        chat.begin("BB", "Ann", false);
        assert!(chat.messages.is_empty() && chat.to_send.is_empty());
        // A share link's guest isn't heard, whatever their page sends.
        chat.begin("CC", "Guest (link 3fK2) (Chrome on Linux)", false);
        assert!(chat.from_viewer("9", "click this").is_none());
        // Someone called Guest who signed in is.
        chat.begin("DD", "Guest (Chrome on Linux)", false);
        assert!(chat.from_viewer("9", "hello").is_some());
    }

    #[test]
    fn lines_written_before_anyone_comes_wait_for_them() {
        let mut chat = State::default();
        chat.from_here("are you there?").unwrap();
        assert_eq!(chat.delivery(), Some(Delivery::Waiting));
        // The helper connects: the line is still there, and goes.
        chat.begin("AA", "Jay (Chrome on Linux)", false);
        assert_eq!(chat.to_send.len(), 1);
        assert_eq!(chat.delivery(), Some(Delivery::Sending));
        // Someone else after Jay: a new conversation.
        chat.begin("BB", "Ann", false);
        assert!(chat.messages.is_empty() && chat.to_send.is_empty());
    }

    #[test]
    fn sent_then_seen_under_the_last_message_only() {
        let mut chat = State::default();
        chat.begin("AA", "Jay (Chrome on Android)", false);
        assert_eq!(chat.delivery(), None);
        let a = chat.from_here("one").unwrap();
        let b = chat.from_here("two").unwrap();
        assert_eq!(chat.delivery(), Some(Delivery::Sending));
        // The first acknowledged: the last still on its way.
        assert!(chat.acked(&a.id));
        assert!(!chat.acked(&a.id));
        assert_eq!(chat.delivery(), Some(Delivery::Sending));
        assert!(chat.acked(&b.id));
        assert_eq!(chat.delivery(), Some(Delivery::Sent));
        // Seen up to the first only: the last is Sent.
        chat.seen_by_viewer(&a.id);
        assert_eq!(chat.delivery(), Some(Delivery::Sent));
        chat.seen_by_viewer(&b.id);
        assert_eq!(chat.delivery(), Some(Delivery::Seen));
        // An older seen arriving late changes nothing.
        chat.seen_by_viewer(&a.id);
        assert_eq!(chat.delivery(), Some(Delivery::Seen));
        // A seen covers the ones before it, acknowledged or not.
        let c = chat.from_here("three").unwrap();
        let d = chat.from_here("four").unwrap();
        chat.seen_by_viewer(&d.id);
        assert!(chat.messages.iter().find(|m| m.id == c.id).unwrap().sent);
        // Their answer last: nothing under it.
        chat.from_viewer("v1", "ok").unwrap();
        assert_eq!(chat.delivery(), None);
        // Gone: what's written now waits.
        chat.left();
        chat.from_here("still there?").unwrap();
        assert_eq!(chat.delivery(), Some(Delivery::Waiting));
        assert_eq!(Delivery::Waiting.word("Jay"), "Waiting for Jay");
    }

    #[test]
    fn seen_is_said_once_for_the_newest_and_clears_unread() {
        let mut chat = State::default();
        chat.begin("AA", "Jay", false);
        chat.from_viewer("v1", "hi").unwrap();
        chat.from_viewer("v2", "there").unwrap();
        assert_eq!(chat.unread, 2);
        chat.shown();
        assert_eq!(chat.unread, 0);
        assert_eq!(chat.to_say.drain(..).collect::<Vec<_>>(), vec![periscope_stream::wire::chat_seen("v2")]);
        // Shown again with nothing new: nothing said.
        chat.shown();
        assert!(chat.to_say.is_empty());
        // Its own messages are never said seen by itself: only theirs.
        chat.from_here("hello").unwrap();
        chat.shown();
        assert!(chat.to_say.is_empty());
        chat.from_viewer("v3", "again").unwrap();
        chat.shown();
        assert_eq!(chat.to_say.pop_front(), Some(periscope_stream::wire::chat_seen("v3")));
    }

    #[test]
    fn typing_is_said_every_three_seconds_and_its_end_once() {
        let mut chat = State::default();
        chat.begin("AA", "Jay", false);
        let t = Instant::now();
        chat.typing(true, t);
        chat.typing(true, t + Duration::from_secs(1));
        chat.typing(true, t + Duration::from_secs(2));
        assert_eq!(chat.to_say.len(), 1);
        chat.typing(true, t + Duration::from_secs(3));
        assert_eq!(chat.to_say.len(), 2);
        // Emptied: false, once.
        chat.typing(false, t + Duration::from_secs(4));
        chat.typing(false, t + Duration::from_secs(5));
        let said: Vec<_> = chat.to_say.drain(..).collect();
        use periscope_stream::wire::chat_typing;
        assert_eq!(said, vec![chat_typing(true), chat_typing(true), chat_typing(false)]);
        // Sending ends it too.
        chat.typing(true, t + Duration::from_secs(6));
        chat.from_here("done").unwrap();
        let said: Vec<_> = chat.to_say.drain(..).collect();
        assert_eq!(said, vec![chat_typing(true), chat_typing(false)]);
        // Nobody connected: nothing said.
        chat.left();
        chat.typing(true, t + Duration::from_secs(10));
        assert!(chat.to_say.is_empty());
    }

    #[test]
    fn their_typing_goes_after_six_seconds_or_with_their_message() {
        let mut chat = State::default();
        chat.begin("AA", "Jay", false);
        let t = Instant::now();
        chat.their_typing(true, t);
        assert!(chat.typing_now(t + Duration::from_secs(5)));
        assert!(!chat.typing_now(t + Duration::from_secs(6)));
        chat.their_typing(true, t);
        chat.their_typing(false, t + Duration::from_secs(1));
        assert!(!chat.typing_now(t + Duration::from_secs(1)));
        chat.their_typing(true, t);
        chat.from_viewer("v1", "hi").unwrap();
        assert!(!chat.typing_now(t));
        chat.their_typing(true, t);
        chat.left();
        assert!(!chat.typing_now(t));
    }

    #[test]
    fn a_burst_is_counted_in_its_notification() {
        let mut chat = State::default();
        chat.begin("AA", "Jay (Chrome on Android)", false);
        assert_eq!(chat.note(), None);
        chat.from_viewer("v1", "hi").unwrap();
        assert_eq!(chat.note(), Some(("Message from Jay".to_owned(), "hi".to_owned())));
        chat.from_viewer("v2", "are you there").unwrap();
        chat.from_viewer("v3", "hello?").unwrap();
        assert_eq!(chat.note(), Some(("3 new messages".to_owned(), "Jay: hello?".to_owned())));
        chat.shown();
        assert_eq!(chat.note(), None);
    }

    #[test]
    fn names_and_devices() {
        assert_eq!(split_name("Jay (Chrome on Android)"), ("Jay".to_owned(), Some("Chrome on Android".to_owned())));
        assert_eq!(split_name("Jodie Rivera (Jodie's Tab S9 Ultra)"), ("Jodie Rivera".to_owned(), Some("Jodie's Tab S9 Ultra".to_owned())));
        assert_eq!(split_name("Ann"), ("Ann".to_owned(), None));
        assert_eq!(split_name("Guest (link 3fK2)"), ("Guest".to_owned(), None));
    }
}
