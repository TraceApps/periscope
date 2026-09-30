//! The viewer's end of files over an agent session (the agent's files.rs
//! has the protocol): requests answered by the agent, files fetched from it
//! a chunk at a time, and files sent to it no faster than the session
//! takes them. Shared by the session loop, which carries the messages, and
//! whoever asks (the app, through its bridge); every call waits, so give
//! them a thread that may.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{Receiver, Sender, SyncSender, TrySendError, channel, sync_channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde_json::{Value, json};

/// The most file bytes in one message, as the agent sends them.
pub const CHUNK: usize = 60 * 1024;

/// How long an answer may take.
const ANSWER_WITHIN: Duration = Duration::from_secs(30);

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
    reads: HashMap<u32, Sender<Piece>>,
    /// Writes the agent gave up on, and why.
    failed_writes: HashMap<u32, String>,
    /// Pictures copied there, as they come.
    images: HashMap<u32, Vec<u8>>,
}

pub struct FilesLink {
    out: SyncSender<(bool, Vec<u8>)>,
    out_rx: Mutex<Receiver<(bool, Vec<u8>)>>,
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
        if let Some(tx) = w.answers.remove(&id) {
            let _ = tx.send(v);
        } else if let Some(e) = v["error"].as_str() {
            w.failed_writes.insert(id, e.to_owned());
        }
        None
    }

    /// The connection dropped and is being made again: whatever was under
    /// way fails, and new requests wait for the new one.
    pub fn interrupted(&self) {
        let mut w = self.waiting.lock().unwrap();
        w.answers.clear();
        for (_, r) in w.reads.drain() {
            let _ = r.send(Piece::Failed("the connection dropped".into()));
        }
        // Messages queued for the old connection go nowhere now.
        while self.next_out().is_some() {}
    }

    /// The session is over: whoever waits is told.
    pub fn closed(&self) {
        self.closed.store(true, Ordering::Relaxed);
        let mut w = self.waiting.lock().unwrap();
        w.answers.clear();
        for (_, r) in w.reads.drain() {
            let _ = r.send(Piece::Failed("the session has ended".into()));
        }
    }

    // The asking side.

    fn send(&self, binary: bool, data: Vec<u8>) -> Result<(), String> {
        let mut msg = (binary, data);
        loop {
            if self.closed.load(Ordering::Relaxed) {
                return Err("the session has ended".into());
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
        let answer = rx.recv_timeout(ANSWER_WITHIN).map_err(|_| {
            self.waiting.lock().unwrap().answers.remove(&id);
            if self.closed.load(Ordering::Relaxed) {
                "the session has ended".to_owned()
            } else {
                "the computer didn't answer".to_owned()
            }
        })?;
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
            self.send(true, msg)?;
        }
        Ok(())
    }

    /// The file sent is whole: in place once the agent has it all.
    pub fn end_write(&self, id: u32) -> Result<(), String> {
        if let Some(e) = self.waiting.lock().unwrap().failed_writes.remove(&id) {
            return Err(e);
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

    /// Stops a fetch or a send.
    pub fn cancel(&self, id: u32) {
        self.waiting.lock().unwrap().reads.remove(&id);
        self.reads.lock().unwrap().remove(&id);
        let _ = self.send(false, json!({ "op": "cancel", "id": id }).to_string().into_bytes());
    }
}

/// A new link, for [crate::Me::files].
pub fn link() -> Arc<FilesLink> {
    Arc::new(FilesLink::default())
}
