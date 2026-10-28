//! The viewer's end of files over an agent session (the agent's files.rs
//! has the protocol): requests answered by the agent, files fetched from it
//! a chunk at a time, and files sent to it no faster than the session
//! takes them. Shared by the session loop, which carries the messages, and
//! whoever asks (the app, through its bridge); every call waits, so give
//! them a thread that may.

use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{Receiver, Sender, SyncSender, TrySendError, channel, sync_channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::{Value, json};

/// The most file bytes in one message, as the agent sends them.
pub const CHUNK: usize = 60 * 1024;

/// How long an answer may take.
const ANSWER_WITHIN: Duration = Duration::from_secs(30);

/// The most an answer may be in one message: half what str0m holds for a
/// data channel at once (128 KiB across its streams, unacknowledged data
/// included), so a part always fits beside a file's chunk.
pub const ANSWER_MOST: usize = 60 * 1024;

/// The most any message on the files channel may be: one bigger than this
/// can never be taken (str0m holds no more), so it's dropped rather than
/// holding up everything behind it.
pub const MESSAGE_MOST: usize = 120 * 1024;

/// [answer] as the messages it goes in: one, or for a folder too long for
/// one, its entries over several with the same id, each but the last
/// saying `"more": true` (the asking side puts them back together).
pub fn answer_parts(mut answer: Value) -> Vec<String> {
    let whole = answer.to_string();
    if whole.len() <= ANSWER_MOST || !answer["entries"].is_array() {
        return vec![whole];
    }
    // The entries taken out once, the rest of the answer kept as it is.
    let entries = match answer.get_mut("entries").map(Value::take) {
        Some(Value::Array(entries)) => entries,
        _ => return vec![whole],
    };
    let part = |chunk: Vec<Value>, more: bool| {
        let mut part = answer.clone();
        part["entries"] = Value::Array(chunk);
        if more {
            part["more"] = json!(true);
        }
        part.to_string()
    };
    let mut parts = Vec::new();
    let mut chunk: Vec<Value> = Vec::new();
    let mut size = 0;
    for e in entries {
        let len = e.to_string().len() + 1;
        if !chunk.is_empty() && size + len > ANSWER_MOST - 256 {
            parts.push(part(std::mem::take(&mut chunk), true));
            size = 0;
        }
        size += len;
        chunk.push(e);
    }
    parts.push(part(chunk, false));
    parts
}

/// Something copied on the computer, as its agent says: a file or folder.
#[derive(Debug, Clone, PartialEq)]
pub struct Copied {
    pub path: String,
    pub name: String,
    pub dir: bool,
    pub size: Option<u64>,
}

/// What the agent sends unasked: files copied there, or a picture copied
/// there (PNG).
#[derive(Debug, Clone, PartialEq)]
pub enum Pushed {
    Copied(Vec<Copied>),
    Image(Vec<u8>),
}

/// A file being fetched, as it comes.
enum Piece {
    Data(Vec<u8>),
    Done,
    Failed(String),
}

#[derive(Default)]
struct Waiting {
    answers: HashMap<u32, Sender<Value>>,
    /// A long folder's entries so far (see [answer_parts]).
    partial: HashMap<u32, Vec<Value>>,
    reads: HashMap<u32, Sender<Piece>>,
    /// Writes the agent gave up on, and why.
    failed_writes: HashMap<u32, String>,
    /// Writes under way: failed at once when the connection drops, so the
    /// rest of a file isn't sent for nothing.
    writes: HashSet<u32>,
    /// Pictures copied there, as they come.
    images: HashMap<u32, Vec<u8>>,
}

pub struct FilesLink {
    out: SyncSender<(bool, Vec<u8>)>,
    out_rx: Mutex<Receiver<(bool, Vec<u8>)>>,
    /// Cancels, which go ahead of everything queued and never wait for
    /// room (one is asked for from the app's own thread).
    urgent: Mutex<VecDeque<Vec<u8>>>,
    waiting: Mutex<Waiting>,
    reads: Mutex<HashMap<u32, Receiver<Piece>>>,
    next: AtomicU32,
    closed: AtomicBool,
}

impl Default for FilesLink {
    fn default() -> Self {
        // A few megabytes queued for the session at most.
        let (out, out_rx) = sync_channel(64);
        Self {
            out,
            out_rx: Mutex::new(out_rx),
            urgent: Mutex::default(),
            waiting: Mutex::default(),
            reads: Mutex::default(),
            next: AtomicU32::new(1),
            closed: AtomicBool::new(false),
        }
    }
}

impl FilesLink {
    // The session's side.

    /// The next message for the agent, if there is one.
    pub fn next_out(&self) -> Option<(bool, Vec<u8>)> {
        if let Some(cancel) = self.urgent.lock().unwrap().pop_front() {
            return Some((false, cancel));
        }
        self.out_rx.lock().unwrap().try_recv().ok()
    }

    /// Files and pictures copied on the computer are to be sent (see
    /// [incoming]).
    pub fn watch_copied(&self) {
        let _ = self.out.try_send((false, br#"{"op":"clipboard-files"}"#.to_vec()));
        let _ = self.out.try_send((false, br#"{"op":"clipboard-images"}"#.to_vec()));
    }

    /// A message from the agent; what was copied on the computer, when
    /// that's what it says.
    pub fn incoming(&self, binary: bool, data: &[u8]) -> Option<Pushed> {
        let mut w = self.waiting.lock().unwrap();
        if binary {
            if data.len() < 4 {
                return None;
            }
            let id = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
            if let Some(r) = w.reads.get(&id) {
                let _ = r.send(Piece::Data(data[4..].to_vec()));
            } else if let Some(image) = w.images.get_mut(&id) {
                image.extend_from_slice(&data[4..]);
            }
            return None;
        }
        let v = serde_json::from_slice::<Value>(data).ok()?;
        // A picture copied there: its parts follow, then its end.
        if v["op"] == "clipboard" && v["type"] == "image/png" {
            let id = v["id"].as_u64().and_then(|i| u32::try_from(i).ok())?;
            w.images.insert(id, Vec::new());
            return None;
        }
        if v["done"].as_bool() == Some(true)
            && let Some(image) = v["id"].as_u64().and_then(|i| u32::try_from(i).ok()).and_then(|id| w.images.remove(&id))
        {
            return Some(Pushed::Image(image));
        }
        if v["op"] == "copied" {
            return Some(Pushed::Copied(
                v["files"]
                    .as_array()?
                    .iter()
                    .filter_map(|f| {
                        Some(Copied {
                            path: f["path"].as_str()?.to_owned(),
                            name: f["name"].as_str()?.to_owned(),
                            dir: f["dir"].as_bool().unwrap_or(false),
                            size: f["size"].as_u64(),
                        })
                    })
                    .collect(),
            ));
        }
        let id = v["id"].as_u64().and_then(|i| u32::try_from(i).ok())?;
        if let Some(r) = w.reads.get(&id) {
            if let Some(e) = v["error"].as_str() {
                let _ = r.send(Piece::Failed(e.to_owned()));
                w.reads.remove(&id);
            } else if v["done"].as_bool() == Some(true) {
                let _ = r.send(Piece::Done);
                w.reads.remove(&id);
            } else if let Some(tx) = w.answers.remove(&id) {
                // The size, first.
                let _ = tx.send(v);
            }
            return None;
        }
        if v["more"].as_bool() == Some(true) && w.answers.contains_key(&id) {
            // More to come: kept until the last part.
            let part = v["entries"].as_array().cloned().unwrap_or_default();
            w.partial.entry(id).or_default().extend(part);
            return None;
        }
        if let Some(tx) = w.answers.remove(&id) {
            let mut v = v;
            if let Some(mut entries) = w.partial.remove(&id) {
                entries.extend(v["entries"].as_array().cloned().unwrap_or_default());
                v["entries"] = Value::Array(entries);
            }
            let _ = tx.send(v);
        } else if let Some(e) = v["error"].as_str() {
            w.failed_writes.insert(id, e.to_owned());
        }
        None
    }

    /// The connection dropped and is being made again: whatever was under
    /// way fails, sends too (the agent on the new connection has never
    /// heard of them), and new requests wait for the new one.
    pub fn interrupted(&self) {
        self.fail_all("the connection dropped");
        // Messages queued for the old connection go nowhere now.
        while self.next_out().is_some() {}
    }

    /// The session is over: whoever waits is told.
    pub fn closed(&self) {
        self.closed.store(true, Ordering::Relaxed);
        self.fail_all("the session has ended");
    }

    fn fail_all(&self, why: &str) {
        let mut w = self.waiting.lock().unwrap();
        w.answers.clear();
        w.partial.clear();
        for (_, r) in w.reads.drain() {
            let _ = r.send(Piece::Failed(why.into()));
        }
        let writes: Vec<u32> = w.writes.drain().collect();
        for id in writes {
            w.failed_writes.insert(id, why.into());
        }
    }

    // The asking side.

    fn send(&self, binary: bool, data: Vec<u8>) -> Result<(), String> {
        self.send_for(None, binary, data)
    }

    /// [send], for the write [id] when given: given up as soon as that
    /// write fails (the connection dropped, or it was canceled), not after
    /// the session has room again.
    fn send_for(&self, id: Option<u32>, binary: bool, data: Vec<u8>) -> Result<(), String> {
        let mut msg = (binary, data);
        loop {
            if self.closed.load(Ordering::Relaxed) {
                return Err("the session has ended".into());
            }
            if let Some(id) = id
                && let Some(e) = self.waiting.lock().unwrap().failed_writes.remove(&id)
            {
                return Err(e);
            }
            match self.out.try_send(msg) {
                Ok(()) => return Ok(()),
                Err(TrySendError::Full(m)) => {
                    msg = m;
                    std::thread::sleep(Duration::from_millis(2));
                }
                Err(TrySendError::Disconnected(_)) => return Err("the session has ended".into()),
            }
        }
    }

    fn ask_as(&self, id: u32, mut request: Value) -> Result<Value, String> {
        let (tx, rx) = channel();
        self.waiting.lock().unwrap().answers.insert(id, tx);
        request["id"] = json!(id);
        self.send(false, request.to_string().into_bytes())?;
        // Waited for while it answers: a long folder's parts, still coming,
        // give it longer.
        let mut had = 0;
        let answer = loop {
            match rx.recv_timeout(ANSWER_WITHIN) {
                Ok(answer) => break answer,
                Err(_) => {
                    let mut w = self.waiting.lock().unwrap();
                    let now = w.partial.get(&id).map_or(0, Vec::len);
                    if now > had && !self.closed.load(Ordering::Relaxed) {
                        had = now;
                        continue;
                    }
                    w.answers.remove(&id);
                    w.partial.remove(&id);
                    return Err(if self.closed.load(Ordering::Relaxed) {
                        "the session has ended".to_owned()
                    } else {
                        "the computer didn't answer".to_owned()
                    });
                }
            }
        };
        match answer["error"].as_str() {
            Some(e) => Err(e.to_owned()),
            None => Ok(answer),
        }
    }

    /// A request (see the agent's files.rs), answered.
    pub fn ask(&self, request: Value) -> Result<Value, String> {
        self.ask_as(self.next.fetch_add(1, Ordering::Relaxed), request)
    }

    /// Starts fetching [path]: its id, and its size.
    pub fn start_read(&self, path: &str) -> Result<(u32, u64), String> {
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        let (tx, rx) = channel();
        self.waiting.lock().unwrap().reads.insert(id, tx);
        self.reads.lock().unwrap().insert(id, rx);
        match self.ask_as(id, json!({ "op": "read", "path": path })) {
            Ok(v) => Ok((id, v["size"].as_u64().unwrap_or(0))),
            Err(e) => {
                self.waiting.lock().unwrap().reads.remove(&id);
                self.reads.lock().unwrap().remove(&id);
                Err(e)
            }
        }
    }

    /// The next part of a file being fetched; None once it's all come.
    pub fn read_chunk(&self, id: u32) -> Result<Option<Vec<u8>>, String> {
        let rx = self.reads.lock().unwrap().remove(&id).ok_or("nothing is being fetched")?;
        match rx.recv_timeout(ANSWER_WITHIN) {
            Ok(Piece::Data(d)) => {
                self.reads.lock().unwrap().insert(id, rx);
                Ok(Some(d))
            }
            Ok(Piece::Done) => Ok(None),
            Ok(Piece::Failed(e)) => Err(e),
            Err(_) if self.closed.load(Ordering::Relaxed) => Err("the session has ended".into()),
            Err(_) => {
                self.cancel(id);
                Err("the computer stopped sending".into())
            }
        }
    }

    /// Starts sending a file to [path] ([size] bytes, when known): its id.
    pub fn start_write(&self, path: &str, size: Option<u64>) -> Result<u32, String> {
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        self.ask_as(id, json!({ "op": "write", "path": path, "size": size }))?;
        self.waiting.lock().unwrap().writes.insert(id);
        Ok(id)
    }

    /// The next part of a file being sent; waits while the session has
    /// enough in hand.
    pub fn write_chunk(&self, id: u32, data: &[u8]) -> Result<(), String> {
        if let Some(e) = self.waiting.lock().unwrap().failed_writes.remove(&id) {
            return Err(e);
        }
        for part in data.chunks(CHUNK) {
            let mut msg = Vec::with_capacity(4 + part.len());
            msg.extend_from_slice(&id.to_be_bytes());
            msg.extend_from_slice(part);
            self.send_for(Some(id), true, msg)?;
        }
        Ok(())
    }

    /// The file sent is whole: in place once the agent has it all.
    pub fn end_write(&self, id: u32) -> Result<(), String> {
        {
            let mut w = self.waiting.lock().unwrap();
            if let Some(e) = w.failed_writes.remove(&id) {
                return Err(e);
            }
            w.writes.remove(&id);
        }
        self.ask_as(id, json!({ "op": "end" })).map(|_| ())
    }

    /// A picture copied here, onto the computer's clipboard (PNG).
    pub fn send_image(&self, png: &[u8]) -> Result<(), String> {
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        self.ask_as(id, json!({ "op": "clipboard", "type": "image/png", "size": png.len() }))?;
        self.write_chunk(id, png)?;
        self.end_write(id)
    }

    /// Stops a fetch or a send, never waiting: a send held up for room
    /// gives up at once, and the agent hears before anything queued.
    pub fn cancel(&self, id: u32) {
        {
            let mut w = self.waiting.lock().unwrap();
            w.reads.remove(&id);
            if w.writes.remove(&id) {
                w.failed_writes.insert(id, "canceled".into());
            }
        }
        self.reads.lock().unwrap().remove(&id);
        if !self.closed.load(Ordering::Relaxed) {
            self.urgent.lock().unwrap().push_back(json!({ "op": "cancel", "id": id }).to_string().into_bytes());
        }
    }
}

/// A new link, for [crate::Me::files].
pub fn link() -> Arc<FilesLink> {
    Arc::new(FilesLink::default())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_long_folder_in_parts_is_one_answer() {
        let link = Arc::new(FilesLink::default());
        let asking = {
            let link = link.clone();
            std::thread::spawn(move || link.ask(json!({ "op": "list", "path": "/big" })))
        };
        // The request goes out; the agent answers it in parts.
        let id = loop {
            if let Some((false, data)) = link.next_out() {
                break serde_json::from_slice::<Value>(&data).unwrap()["id"].as_u64().unwrap();
            }
            std::thread::sleep(Duration::from_millis(1));
        };
        let entries: Vec<Value> = (0..3000).map(|i| json!({ "name": format!("file-{i:05}-with-a-longish-name.jpg"), "dir": false, "size": i })).collect();
        let parts = answer_parts(json!({ "id": id, "entries": entries }));
        assert!(parts.len() > 1);
        for part in &parts {
            assert!(link.incoming(false, part.as_bytes()).is_none());
        }
        let answer = asking.join().unwrap().unwrap();
        let got = answer["entries"].as_array().unwrap();
        assert_eq!(got.len(), 3000);
        assert_eq!(got[2999]["name"], "file-02999-with-a-longish-name.jpg");
        assert!(answer.get("more").is_none() || answer["more"] != true);
    }

    /// A write started, as the agent would answer it.
    fn writing(link: &Arc<FilesLink>) -> u32 {
        let starting = {
            let link = link.clone();
            std::thread::spawn(move || link.start_write("/tmp/x", Some(10 << 20)))
        };
        let id = loop {
            if let Some((false, data)) = link.next_out() {
                break serde_json::from_slice::<Value>(&data).unwrap()["id"].as_u64().unwrap();
            }
            std::thread::sleep(Duration::from_millis(1));
        };
        link.incoming(false, json!({ "id": id, "ready": true }).to_string().as_bytes());
        starting.join().unwrap().unwrap()
    }

    #[test]
    fn a_send_held_up_while_reconnecting_fails_as_the_connection_drops() {
        let link = Arc::new(FilesLink::default());
        let id = writing(&link);
        // Nothing takes the messages (the connection is being made again):
        // the queue fills and the send waits.
        let sending = {
            let link = link.clone();
            std::thread::spawn(move || link.write_chunk(id, &vec![0u8; 8 << 20]))
        };
        std::thread::sleep(Duration::from_millis(100));
        assert!(!sending.is_finished());
        link.interrupted();
        let started = std::time::Instant::now();
        assert_eq!(sending.join().unwrap(), Err("the connection dropped".to_owned()));
        assert!(started.elapsed() < Duration::from_secs(1));
        // And the next part isn't sent either.
        assert!(link.write_chunk(id, b"more").is_err() || link.end_write(id).is_err());
    }

    #[test]
    fn cancel_never_waits_and_goes_ahead_of_whats_queued() {
        let link = Arc::new(FilesLink::default());
        let id = writing(&link);
        let sending = {
            let link = link.clone();
            std::thread::spawn(move || link.write_chunk(id, &vec![0u8; 8 << 20]))
        };
        std::thread::sleep(Duration::from_millis(100));
        // From the app's own thread: back at once though the queue is full.
        let started = std::time::Instant::now();
        link.cancel(id);
        assert!(started.elapsed() < Duration::from_millis(50));
        assert!(sending.join().unwrap().is_err());
        let (binary, first) = link.next_out().unwrap();
        assert!(!binary);
        assert_eq!(serde_json::from_slice::<Value>(&first).unwrap(), json!({ "op": "cancel", "id": id }));
    }

    #[test]
    fn a_short_answer_is_one_message_as_it_was() {
        let v = json!({ "id": 1, "entries": [{ "name": "a" }] });
        assert_eq!(answer_parts(v.clone()), vec![v.to_string()]);
        let v = json!({ "id": 2, "ok": true });
        assert_eq!(answer_parts(v.clone()), vec![v.to_string()]);
    }
}
