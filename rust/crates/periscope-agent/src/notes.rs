//! Leave a Note: a short note someone working on this computer leaves for
//! whoever uses it ("Your printer driver is updated; restart when
//! convenient."). It's shown on a card at the computer (the chat card's
//! window, see card/), never while someone's viewing: at once when nobody
//! is, otherwise as the last viewer leaves. Got It dismisses it. Several
//! wait their turn, newest first, on one card ("1 of 2").
//!
//! A note comes two ways: from the server (its own table, sent whole as
//! `{"type":"notes","notes":[…]}` whenever it changes and on every hello,
//! so one deleted there goes here too), or from a viewer straight on this
//! agent ("J" on the session's channel, see wire::InputEvent::Note), which
//! only this agent keeps. The server hears what became of its own: each
//! one held here is "delivered", Got It is "read" (see [for_server]).
//!
//! Kept on disk (notes.json in the agent's folder) until Got It, so a
//! restart or an update doesn't lose one. Where no card can be shown (no
//! desktop: a Linux system service) About says so (Some(false)) and
//! nobody's offered it.

use std::collections::VecDeque;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// The longest a note may be, in characters (the server's and the
/// viewers' cap too).
pub const MOST: usize = 2000;

/// How many notes dismissed or withdrawn here are remembered, so the
/// server sending one again (its "read" never reached it) doesn't show it
/// again.
const DONE_KEPT: usize = 200;

/// A note waiting to be read.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Note {
    /// The server's number for it ("12"), or "v:" and the viewer's own
    /// for one left straight on the agent.
    pub id: String,
    /// Who left it, in full ("Sam Rivera").
    pub from: String,
    pub text: String,
    /// When it was left, in seconds since 1970.
    pub at: u64,
}

impl Note {
    /// The server's own (it hears what becomes of it).
    pub fn from_server(&self) -> bool {
        !self.id.starts_with("v:")
    }
}

/// What's kept, as kept.
#[derive(Default, Debug, Serialize, Deserialize)]
pub struct Book {
    /// Oldest first, as they came.
    #[serde(default)]
    pub notes: Vec<Note>,
    /// The server's notes read or withdrawn here, newest last.
    #[serde(default)]
    pub done: VecDeque<String>,
}

/// What the server's told: (its id, "delivered" or "read").
pub type Report = (String, &'static str);

impl Book {
    /// The server's notes, all of them still to be read ([sent]): new ones
    /// kept, ones it no longer has dropped (deleted there), each one held
    /// said to be delivered and each one read here (its word lost on the
    /// way) said to be read again. Whether anything changed here.
    pub fn sync(&mut self, sent: Vec<Note>, reports: &mut Vec<Report>) -> bool {
        let before = self.notes.len();
        let ids: Vec<String> = sent.iter().map(|n| n.id.clone()).collect();
        self.notes.retain(|n| !n.from_server() || ids.contains(&n.id));
        let mut changed = self.notes.len() != before;
        for n in sent {
            if self.done.contains(&n.id) {
                reports.push((n.id, "read"));
                continue;
            }
            if !self.notes.iter().any(|m| m.id == n.id) {
                self.notes.push(clean(n));
                changed = true;
            }
        }
        for n in self.notes.iter().filter(|n| n.from_server()) {
            reports.push((n.id.clone(), "delivered"));
        }
        changed
    }

    /// A note from a viewer straight on the agent: kept (once, by its id).
    pub fn left(&mut self, id: &str, from: &str, text: &str, at: u64) -> bool {
        let id = format!("v:{id}");
        if self.notes.iter().any(|n| n.id == id) || self.done.contains(&id) {
            return false;
        }
        self.notes.push(clean(Note { id, from: from.to_owned(), text: text.to_owned(), at }));
        true
    }

    /// Got It on [id]: gone, and the server told (its own).
    pub fn read(&mut self, id: &str, reports: &mut Vec<Report>) -> bool {
        let Some(at) = self.notes.iter().position(|n| n.id == id) else { return false };
        let n = self.notes.remove(at);
        if n.from_server() {
            reports.push((n.id.clone(), "read"));
        }
        self.done.push_back(n.id);
        while self.done.len() > DONE_KEPT {
            self.done.pop_front();
        }
        true
    }

    /// Newest first, as the card shows them.
    pub fn newest_first(&self) -> Vec<Note> {
        let mut all = self.notes.clone();
        all.sort_by(|a, b| b.at.cmp(&a.at));
        all
    }
}

/// A note as it's kept: no longer than [MOST], its lines' ends as typed.
fn clean(mut n: Note) -> Note {
    let text = n.text.trim().replace("\r\n", "\n");
    n.text = text.chars().take(MOST).collect();
    n.from = n.from.trim().chars().take(200).collect();
    if n.from.is_empty() {
        n.from = "Someone".to_owned();
    }
    n
}

static BOOK: Mutex<Option<Book>> = Mutex::new(None);
static REPORTS: Mutex<Vec<Report>> = Mutex::new(Vec::new());
/// Changes with every change, for the card in a Windows service's tray
/// (settings.rs, card_state).
static REVISION: AtomicU64 = AtomicU64::new(1);
/// Someone's viewing (serve.rs): no note shows then.
static VIEWING: AtomicBool = AtomicBool::new(false);

fn path() -> std::path::PathBuf {
    crate::os::config_dir().join("notes.json")
}

fn with<R>(f: impl FnOnce(&mut Book) -> R) -> R {
    let mut book = BOOK.lock().unwrap();
    let b = book.get_or_insert_with(|| std::fs::read_to_string(path()).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default());
    f(b)
}

/// Kept on disk, and the card told.
fn changed() {
    let text = with(|b| serde_json::to_string_pretty(b).unwrap_or_default());
    if let Err(e) = crate::os::write_private(&path(), text.as_bytes()) {
        logln!("couldn't keep the notes: {e:#}");
    }
    REVISION.fetch_add(1, Ordering::Relaxed);
    crate::card::notes_changed();
}

/// Whether a note can be shown here (About::notes): where the chat card
/// can be, or a Windows service's tray holds it.
pub fn possible() -> bool {
    crate::card::possible_here()
}

/// The server's notes for this computer (its "notes" message).
pub fn from_server(m: &Value) {
    let sent: Vec<Note> = m["notes"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|n| {
                    Some(Note {
                        id: n["id"].as_i64().map(|i| i.to_string()).or_else(|| n["id"].as_str().map(str::to_owned))?,
                        from: n["from"].as_str().unwrap_or("Someone").to_owned(),
                        text: n["text"].as_str()?.to_owned(),
                        at: n["at"].as_u64().unwrap_or_else(crate::access::now),
                    })
                })
                .collect()
        })
        .unwrap_or_default();
    let count = sent.len();
    let mut reports = Vec::new();
    let new = with(|b| b.sync(sent, &mut reports));
    REPORTS.lock().unwrap().extend(reports);
    if new {
        logln!("notes from the server: {count} to read");
        changed();
    }
}

/// A note from [from], a viewer straight on the agent.
pub fn left(id: &str, from: &str, text: &str) {
    if text.trim().is_empty() {
        return;
    }
    if with(|b| b.left(id, from, text, crate::access::now())) {
        logln!("{from} left a note");
        changed();
    }
}

/// Got It, at the computer.
pub fn read(id: &str) {
    let mut reports = Vec::new();
    if with(|b| b.read(id, &mut reports)) {
        REPORTS.lock().unwrap().extend(reports);
        logln!("a note was read");
        changed();
    }
}

/// Notes kept from before this started: shown once nobody's viewing.
pub fn startup() {
    let n = waiting().len();
    if n > 0 {
        logln!("{n} note{} kept from before, to show", if n == 1 { "" } else { "s" });
        crate::card::notes_changed();
    }
}

/// The notes waiting, newest first.
pub fn waiting() -> Vec<Note> {
    with(|b| b.newest_first())
}

pub fn revision() -> u64 {
    REVISION.load(Ordering::Relaxed)
}

/// Someone's viewing, or nobody is now (serve.rs).
pub fn set_viewing(on: bool) {
    if VIEWING.swap(on, Ordering::Relaxed) != on {
        REVISION.fetch_add(1, Ordering::Relaxed);
        crate::card::notes_changed();
    }
}

pub fn viewing() -> bool {
    VIEWING.load(Ordering::Relaxed)
}

/// What became of the server's notes, for it (server.rs sends these).
pub fn for_server() -> Vec<Value> {
    let mut seen: Vec<Report> = Vec::new();
    for r in std::mem::take(&mut *REPORTS.lock().unwrap()) {
        if !seen.contains(&r) {
            seen.push(r);
        }
    }
    seen.into_iter().map(|(id, state)| json!({ "type": "note_status", "id": id.parse::<i64>().map_or(Value::String(id.clone()), Value::from), "state": state })).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn note(id: &str, at: u64) -> Note {
        Note { id: id.into(), from: "Sam Rivera".into(), text: format!("note {id}"), at }
    }

    /// The server's set is the truth for its own notes: new ones kept and
    /// said delivered, ones it dropped (deleted there) gone, ones read here
    /// said read again; a viewer's own note is never touched by it.
    #[test]
    fn the_server_s_notes_follow_its_set() {
        let mut b = Book::default();
        let mut r = Vec::new();
        assert!(b.sync(vec![note("1", 10), note("2", 20)], &mut r));
        assert_eq!(r, vec![("1".to_owned(), "delivered"), ("2".to_owned(), "delivered")]);
        assert!(b.left("abc", "Kim", "From the viewer", 30));
        assert!(!b.left("abc", "Kim", "From the viewer", 30), "once");
        assert_eq!(b.newest_first().iter().map(|n| n.id.as_str()).collect::<Vec<_>>(), ["v:abc", "2", "1"]);
        // Got It on 1: read, said so; sent again (the word was lost): read again, not shown.
        r.clear();
        assert!(b.read("1", &mut r));
        assert_eq!(r, vec![("1".to_owned(), "read")]);
        r.clear();
        assert!(!b.sync(vec![note("1", 10), note("2", 20)], &mut r));
        assert!(r.contains(&("1".to_owned(), "read")) && r.contains(&("2".to_owned(), "delivered")));
        assert_eq!(b.notes.len(), 2);
        // 2 deleted on the server: gone here; the viewer's stays.
        r.clear();
        assert!(b.sync(vec![], &mut r));
        assert_eq!(b.newest_first().iter().map(|n| n.id.as_str()).collect::<Vec<_>>(), ["v:abc"]);
        // The viewer's read: nothing for the server.
        r.clear();
        assert!(b.read("v:abc", &mut r));
        assert!(r.is_empty());
        assert!(!b.read("v:abc", &mut r));
    }

    #[test]
    fn a_note_is_kept_trimmed_and_capped() {
        let mut b = Book::default();
        b.left("x", "  ", &format!("  {}\r\nend  ", "a".repeat(MOST + 50)), 1);
        let n = &b.notes[0];
        assert_eq!(n.text.chars().count(), MOST);
        assert_eq!(n.from, "Someone");
        assert!(!n.text.contains('\r'));
    }

    #[test]
    fn what_s_kept_reads_back() {
        let mut b = Book::default();
        let mut r = Vec::new();
        b.sync(vec![note("7", 5)], &mut r);
        b.read("7", &mut r);
        b.left("q", "Kim", "hi", 6);
        let text = serde_json::to_string(&b).unwrap();
        let back: Book = serde_json::from_str(&text).unwrap();
        assert_eq!(back.notes, b.notes);
        assert_eq!(back.done, b.done);
        // From before anything was kept: empty.
        let empty: Book = serde_json::from_str("{}").unwrap();
        assert!(empty.notes.is_empty());
    }
}
