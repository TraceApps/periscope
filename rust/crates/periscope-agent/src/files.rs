//! Files, either way, for someone let in: this computer's folders listed,
//! and files sent to it or fetched from it, over a data channel of their
//! own ("files") so a big file never holds up the pointer and keys.
//!
//! The viewer asks in JSON, each request with an id of its choosing, and
//! is answered with the same id:
//! * {"op":"home"}: {"path", "downloads"}, where to start, and where
//!   files dropped on the picture go;
//! * {"op":"list","path"}: {"entries":[{"name","dir","link","size","modified"}]};
//! * {"op":"mkdir","path"}, {"op":"rename","from","to"},
//!   {"op":"delete","path"} (a folder with all in it): {"ok":true};
//! * {"op":"read","path"}: {"size"}, the file in binary messages (the id,
//!   4 bytes big-endian, then up to [CHUNK] bytes), then {"done":true};
//! * {"op":"write","path","size"} (the size when it's known):
//!   {"ready":true}, then the viewer sends
//!   the file the same way and {"op":"end","id"}: {"done":true}. It's
//!   written beside its place and moved there once whole, so a transfer cut
//!   short leaves nothing half-written behind;
//! * {"op":"cancel","id"} stops a read or a write.
//!
//! And a picture copied, either way, as a write is sent: {"op":"clipboard",
//! "id","type":"image/png","size"}, the picture in binary messages, then
//! {"op":"end","id"} from the viewer (who's answered {"ready"} and then
//! {"done"}), or {"id","done":true} from the agent, whose ids for these
//! start at [PUSHED] so they never meet the viewer's. Pictures copied here
//! go only to a viewer that asked for them, with {"op":"clipboard-images"}.
//!
//! Files copied, either way: a viewer that asked ({"op":"clipboard-files"},
//! no answer) is told of files copied here, {"op":"copied","id","files":
//! [{"path","name","dir","size"}]}, and fetches what it wants with reads.
//! Files from the viewer go to a folder of their own first ({"op":"temp"}:
//! {"path"}, written to as any other), then onto this computer's clipboard
//! as a file manager's copy: {"op":"paste","paths":[...]}: {"ok":true}.
//!
//! Printouts (Remote Printing, crate::print), to a viewer that asked
//! ({"op":"printing","on":true}; false stops them): {"op":"printed","id",
//! "name","pages","size","key"} from the agent (an id from [PUSHED] on),
//! the PDF in binary messages, then {"id","done":true}. A viewer that asked
//! with "acks": true answers each {"op":"printed","id","ok":true} once it
//! has it whole ("ok": false: it isn't a PDF); one it doesn't answer within
//! [ACK_WITHIN], or that the viewer went before answering, waits for a
//! viewer again (crate::print::again) and is sent again with the same
//! "key", which a viewer that has it already answers without showing it
//! twice. A viewer from before acknowledgments has it counted as delivered
//! once it's sent.
//!
//! Anything that fails is answered {"error"}. Files are read and written as
//! the agent's user, as someone at the keyboard would.
//!
//! The person at the computer sees each file on its way ([on_its_way]: the
//! tray, a notification) and can stop it ([stop]); the viewer is answered
//! {"error":"They stopped this transfer","stopped":true}, as a phone being
//! helped answers (periscope_stream::host_files).

use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, SyncSender, TryRecvError, channel, sync_channel};
use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant, UNIX_EPOCH};

use serde::Deserialize;

use crate::clipboard::{Clip, MOST_IMAGE};
use serde_json::{Value, json};

/// The most file bytes in one message: under the 64 KB every WebRTC end
/// takes.
pub const CHUNK: usize = 60 * 1024;

/// The first id of what the agent sends unasked.
const PUSHED: u32 = 0x8000_0000;

/// How long a viewer that acknowledges printouts has to say it has one
/// whole, once it's sent; then it's sent again.
const ACK_WITHIN: Duration = Duration::from_secs(60);

/// Printouts sent to a viewer that acknowledges them, by id, with who it is
/// (for Activity) and when the send ended; and acknowledgments that came
/// before their send was seen to end (a quick viewer), by id.
type Unacked = Arc<Mutex<Acks>>;

#[derive(Default)]
struct Acks {
    sent: HashMap<u32, (crate::print::Job, String, Instant)>,
    early: HashMap<u32, bool>,
}

/// What goes out to the viewer.
pub enum Out {
    Text(String),
    Binary(Vec<u8>),
}

/// A viewer's file requests, worked through on threads of their own.
pub struct Files {
    /// Held here alone (the list of files on their way has it weakly), so
    /// the work ends with the viewer.
    requests: Arc<Sender<In>>,
    pushed: u32,
    /// The viewer takes pictures copied here, and hears of files copied.
    images: Arc<AtomicBool>,
    copied: Arc<AtomicBool>,
    /// The viewer takes printouts (Remote Printing, see crate::print), and
    /// says it has each ("acks").
    printing: Arc<AtomicBool>,
    acks: Arc<AtomicBool>,
    /// Printouts sent and not yet said to have come (see [ACK_WITHIN]).
    unacked: Unacked,
    /// Printouts on their way to it, one after another, on a thread of
    /// their own (made with the first), sent beside the answers.
    prints: Option<Sender<(crate::print::Job, u32, String)>>,
    print_out: SyncSender<Out>,
    /// Answers and file data, for the viewer: a few at a time, so a file
    /// is read no faster than the network takes it.
    pub out: Receiver<Out>,
}

enum In {
    Text(String),
    Binary(Vec<u8>),
    /// A picture copied here, for the viewer.
    Image(u32, Vec<u8>),
    /// Files copied here, for the viewer to hear of.
    Copied(u32, Vec<String>),
    /// The person at the computer stops the viewer's [0] (see [stop]).
    Stop(u32),
}

/// A file on its way, as the person at the computer sees it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Going {
    /// Its number here, which [stop] takes: the viewer's own ids start
    /// again with each connection.
    pub key: u32,
    pub path: String,
    /// The viewer sending it here (else fetching it from here).
    pub incoming: bool,
    pub done: u64,
    pub size: Option<u64>,
}

struct Listed {
    key: u32,
    path: String,
    incoming: bool,
    done: Arc<AtomicU64>,
    size: Option<u64>,
    /// The viewer's id for it, and its work, to stop it by.
    id: u32,
    work: Weak<Sender<In>>,
}

/// Every viewer's files on their way (one viewer at a time, but kept apart
/// all the same).
static GOING: Mutex<Vec<Listed>> = Mutex::new(Vec::new());
/// Files that started since last asked ([started]), so one over between two
/// looks is still told of.
static STARTED: Mutex<Vec<Going>> = Mutex::new(Vec::new());

/// The files that started on their way since last asked, gone already or
/// not (a few at most).
pub fn started() -> Vec<Going> {
    std::mem::take(&mut *STARTED.lock().unwrap())
}
static KEYS: AtomicU32 = AtomicU32::new(0);

impl Going {
    /// Its file's name.
    pub fn name(&self) -> String {
        Path::new(&self.path).file_name().map_or_else(|| self.path.clone(), |n| n.to_string_lossy().into_owned())
    }

    /// Its Stop in the tray's menu: "Stop Receiving report.pdf (3.2 MB of
    /// 10.0 MB)".
    pub fn stop_label(&self) -> String {
        let how = if self.incoming { "Receiving" } else { "Sending" };
        let far = match self.size {
            Some(size) => format!("{} of {}", amount(self.done), amount(size)),
            None => amount(self.done),
        };
        format!("Stop {how} {} ({far})", self.name())
    }
}

/// [bytes] as the app and the browser say them (powers of 1024).
pub fn amount(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut value = bytes as f64;
    let mut unit = 0;
    while value >= 1024.0 && unit < UNITS.len() - 1 {
        value /= 1024.0;
        unit += 1;
    }
    let digits = if unit == 0 || value >= 100.0 { 0 } else { 1 };
    format!("{value:.digits$} {}", UNITS[unit])
}

/// What the person at the computer is told of [going], by [who]: "Jo is
/// sending report.pdf to this computer."
pub fn telling(who: &str, going: &[Going]) -> String {
    let sending = going.iter().filter(|g| g.incoming).count();
    let fetching = going.len() - sending;
    let what = |n: usize, incoming: bool| match (n, going.iter().find(|g| g.incoming == incoming)) {
        (1, Some(g)) => g.name(),
        _ => format!("{n} files"),
    };
    match (sending, fetching) {
        (0, 0) => String::new(),
        (_, 0) => format!("{who} is sending {} to this computer.", what(sending, true)),
        (0, _) => format!("{who} is downloading {} from this computer.", what(fetching, false)),
        _ => format!("{who} is sending {} to this computer and downloading {} from it.", what(sending, true), what(fetching, false)),
    }
}

/// Every file on its way stopped (the notification's Stop, /stop in a help
/// session's window).
pub fn stop_all() {
    for g in on_its_way() {
        stop(g.key);
    }
}

/// The files on their way now, in the order they started.
pub fn on_its_way() -> Vec<Going> {
    GOING
        .lock()
        .unwrap()
        .iter()
        .map(|l| Going { key: l.key, path: l.path.clone(), incoming: l.incoming, done: l.done.load(Ordering::Relaxed), size: l.size })
        .collect()
}

/// The person at the computer stops [key]: nothing more of it goes, what
/// came of it is gone, and the viewer is told. False when it had ended.
pub fn stop(key: u32) -> bool {
    let found = GOING.lock().unwrap().iter().find(|l| l.key == key).map(|l| (l.id, l.work.clone()));
    let Some((id, work)) = found else { return false };
    work.upgrade().is_some_and(|w| w.send(In::Stop(id)).is_ok())
}

/// A place in [GOING], given up when dropped (finished, stopped, failed,
/// or the viewer gone).
struct Ticket {
    key: u32,
    /// How it ended, for a help session's report ([Ticket::ended]).
    outcome: AtomicU8,
    name: String,
    incoming: bool,
    size: Option<u64>,
    done: Arc<AtomicU64>,
}

/// How a file on its way ended (a help session's report says it).
struct Outcome;

impl Outcome {
    const DONE: u8 = 1;
    const STOPPED: u8 = 2;
    const CANCELED: u8 = 3;
    const FAILED: u8 = 4;
}

impl Ticket {
    /// It ended so (the first said is kept).
    fn ended(&self, how: u8) {
        let _ = self.outcome.compare_exchange(0, how, Ordering::Relaxed, Ordering::Relaxed);
    }

    fn new(id: u32, path: &Path, incoming: bool, size: Option<u64>, work: &Weak<Sender<In>>) -> (Self, Arc<AtomicU64>) {
        let key = KEYS.fetch_add(1, Ordering::Relaxed).wrapping_add(1);
        let done = Arc::new(AtomicU64::new(0));
        {
            let mut started = STARTED.lock().unwrap();
            if started.len() < 100 {
                started.push(Going { key, path: path.display().to_string(), incoming, done: 0, size });
            }
        }
        GOING.lock().unwrap().push(Listed {
            key,
            path: path.display().to_string(),
            incoming,
            done: done.clone(),
            size,
            id,
            work: work.clone(),
        });
        let name = path.file_name().map_or_else(|| path.display().to_string(), |n| n.to_string_lossy().into_owned());
        (Self { key, outcome: AtomicU8::new(0), name, incoming, size, done: done.clone() }, done)
    }
}

impl Drop for Ticket {
    fn drop(&mut self) {
        GOING.lock().unwrap().retain(|l| l.key != self.key);
        let outcome = match self.outcome.load(Ordering::Relaxed) {
            Outcome::DONE => "done",
            Outcome::STOPPED => "stopped",
            Outcome::CANCELED => "canceled",
            _ => "failed",
        };
        crate::session_report::file(&self.name, self.incoming, self.size, self.done.load(Ordering::Relaxed), outcome);
    }
}

/// What the viewer is told of a file the person at the computer stopped.
fn stopped(id: u32) -> Value {
    json!({ "id": id, "error": periscope_stream::host_files::STOPPED, "stopped": true })
}

#[derive(Deserialize)]
struct Request {
    op: String,
    #[serde(default)]
    id: u32,
    path: Option<String>,
    from: Option<String>,
    to: Option<String>,
    size: Option<u64>,
    #[serde(rename = "type")]
    kind: Option<String>,
    paths: Option<Vec<String>>,
    on: Option<bool>,
    acks: Option<bool>,
    ok: Option<bool>,
}

/// A file being written: where it goes, and the part written so far.
struct Writing {
    to: PathBuf,
    part: PathBuf,
    file: File,
    written: u64,
    /// As the viewer said, when it knew.
    size: Option<u64>,
    /// Its place in the list the person at the computer sees, and how far
    /// it's come there.
    _listed: Ticket,
    shown: Arc<AtomicU64>,
}

impl Files {
    /// With [clip], pictures copied at the viewer go on this computer's
    /// clipboard.
    pub fn start(clip: Option<Sender<Clip>>) -> Self {
        let (requests, rx) = channel();
        let requests = Arc::new(requests);
        let (out, out_rx) = sync_channel(32);
        let images = Arc::new(AtomicBool::new(false));
        let copied = Arc::new(AtomicBool::new(false));
        let printing = Arc::new(AtomicBool::new(false));
        let acks = Arc::new(AtomicBool::new(false));
        let unacked = Unacked::default();
        let wants = (images.clone(), copied.clone(), printing.clone(), acks.clone(), unacked.clone());
        let me = Arc::downgrade(&requests);
        let print_out = out.clone();
        std::thread::Builder::new()
            .name("files".into())
            .spawn(move || work(rx, &me, out, clip, &wants.0, &wants.1, (&wants.2, &wants.3, &wants.4)))
            .expect("a thread for files");
        Self { requests, pushed: PUSHED, images, copied, printing, acks, unacked, prints: None, print_out, out: out_rx }
    }

    /// Whether the viewer takes printouts.
    pub fn wants_printing(&self) -> bool {
        self.printing.load(Ordering::Relaxed)
    }

    /// A printout for the viewer ([by]: who it is, for Activity): sent
    /// after any before it; one that can't be (the viewer went), or that a
    /// viewer which acknowledges them doesn't say came (see [ACK_WITHIN]),
    /// waits for another (crate::print::again).
    pub fn push_print(&mut self, job: crate::print::Job, by: String) {
        self.pushed = self.pushed.wrapping_add(1).max(PUSHED);
        let prints = self.prints.get_or_insert_with(|| {
            let (tx, rx) = channel::<(crate::print::Job, u32, String)>();
            let out = self.print_out.clone();
            let (acks, unacked) = (self.acks.clone(), self.unacked.clone());
            std::thread::Builder::new()
                .name("printouts".into())
                .spawn(move || send_prints(&rx, &out, &acks, &unacked, ACK_WITHIN))
                .expect("a thread for printouts");
            tx
        });
        if let Err(std::sync::mpsc::SendError((job, _, _))) = prints.send((job, self.pushed, by)) {
            crate::print::again(job);
        }
    }

    /// Whether the viewer hears of files copied here.
    pub fn wants_copied(&self) -> bool {
        self.copied.load(Ordering::Relaxed)
    }

    /// Files copied on this computer, for the viewer to hear of.
    pub fn push_copied(&mut self, paths: Vec<String>) {
        crate::session_report::clipboard(false, "files");
        self.pushed = self.pushed.wrapping_add(1).max(PUSHED);
        let _ = self.requests.send(In::Copied(self.pushed, paths));
    }

    /// Whether the viewer takes pictures copied here.
    pub fn wants_images(&self) -> bool {
        self.images.load(Ordering::Relaxed)
    }

    /// A picture copied on this computer, for the viewer's clipboard.
    pub fn push_image(&mut self, png: Vec<u8>) {
        crate::session_report::clipboard(false, "picture");
        self.pushed = self.pushed.wrapping_add(1).max(PUSHED);
        let _ = self.requests.send(In::Image(self.pushed, png));
    }

    pub fn text(&self, msg: &str) {
        let _ = self.requests.send(In::Text(msg.to_owned()));
    }

    pub fn binary(&self, data: &[u8]) {
        let _ = self.requests.send(In::Binary(data.to_vec()));
    }

    /// The next thing for the viewer, if one's ready.
    pub fn next(&self) -> Option<Out> {
        match self.out.try_recv() {
            Ok(o) => Some(o),
            Err(TryRecvError::Empty | TryRecvError::Disconnected) => None,
        }
    }
}

/// The printouts thread: each sent in turn; counted as delivered once the
/// viewer says it came (or, from a viewer from before acknowledgments, once
/// sent); put back for a viewer again when the viewer goes, or doesn't say
/// within [within].
fn send_prints(rx: &Receiver<(crate::print::Job, u32, String)>, out: &SyncSender<Out>, acks: &AtomicBool, unacked: &Unacked, within: Duration) {
    use std::sync::mpsc::RecvTimeoutError;
    loop {
        // Not said to have come in time: sent again.
        let late: Vec<u32> = unacked.lock().unwrap().sent.iter().filter(|(_, (_, _, at))| at.elapsed() >= within).map(|(id, _)| *id).collect();
        for id in late {
            if let Some((job, _, _)) = unacked.lock().unwrap().sent.remove(&id) {
                logln!("printing: the viewer didn't say {} came", job.name);
                crate::print::again(job);
            }
        }
        match rx.recv_timeout(Duration::from_secs(1)) {
            Ok((job, id, by)) => {
                // Turned off at the computer since it was taken.
                if !crate::print::allowed() {
                    crate::print::refused_off(job);
                    continue;
                }
                if !send_print(out, id, &job) {
                    crate::print::again(job);
                    // What's left goes back too, in order.
                    for (job, _, _) in rx.try_iter() {
                        crate::print::again(job);
                    }
                    break;
                }
                if !acks.load(Ordering::Relaxed) {
                    crate::print::delivered(&job, &by);
                    continue;
                }
                let mut a = unacked.lock().unwrap();
                match a.early.remove(&id) {
                    Some(ok) => {
                        drop(a);
                        settled(job, &by, ok);
                    }
                    None => {
                        a.sent.insert(id, (job, by, Instant::now()));
                    }
                }
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }
    }
    // The viewer went: what it didn't say came waits for another.
    let left: Vec<u32> = unacked.lock().unwrap().sent.keys().copied().collect();
    for id in left {
        if let Some((job, _, _)) = unacked.lock().unwrap().sent.remove(&id) {
            crate::print::again(job);
        }
    }
}

/// The viewer says printout [id] came whole ([ok]), or that it isn't one
/// it takes (not a PDF).
fn acknowledged(unacked: &Unacked, id: u32, ok: bool) {
    let mut a = unacked.lock().unwrap();
    let Some((job, by, _)) = a.sent.remove(&id) else {
        // Before its send was seen to end: kept for when it is (a few, for
        // printouts this viewer was sent).
        if id >= PUSHED && a.early.len() < 64 {
            a.early.insert(id, ok);
        }
        return;
    };
    drop(a);
    settled(job, &by, ok);
}

/// A printout the viewer said came ([ok]) or refused.
fn settled(job: crate::print::Job, by: &str, ok: bool) {
    if ok {
        crate::print::delivered(&job, by);
    } else {
        crate::print::refused_by_viewer(job);
    }
}

/// A printout to the viewer as [id]: what it is, the PDF, its end. False
/// if the viewer went.
fn send_print(out: &SyncSender<Out>, id: u32, job: &crate::print::Job) -> bool {
    let head = json!({ "op": "printed", "id": id, "name": job.name, "pages": job.pages, "size": job.pdf.len(), "key": job.key });
    give(out, Out::Text(head.to_string())).is_ok()
        && job.pdf.chunks(CHUNK).all(|part| {
            let mut msg = Vec::with_capacity(4 + part.len());
            msg.extend_from_slice(&id.to_be_bytes());
            msg.extend_from_slice(part);
            give(out, Out::Binary(msg)).is_ok()
        })
        && give(out, Out::Text(json!({ "id": id, "done": true }).to_string())).is_ok()
}

fn work(
    requests: Receiver<In>,
    me: &Weak<Sender<In>>,
    out: SyncSender<Out>,
    clip: Option<Sender<Clip>>,
    images: &AtomicBool,
    copied: &AtomicBool,
    (printing, acks, unacked): (&AtomicBool, &AtomicBool, &Unacked),
) {
    // Files are the person's at the computer, never SYSTEM's (see os.rs).
    let person = crate::os::act_as_person();
    let mut writing: HashMap<u32, Writing> = HashMap::new();
    // Pictures copied at the viewer, as they come.
    let mut clipping: HashMap<u32, Vec<u8>> = HashMap::new();
    // Reads going, each with what's become of it (see [Reading]).
    let mut reading: HashMap<u32, Arc<AtomicU8>> = HashMap::new();
    let answer = |id: u32, mut v: Value| {
        v["id"] = json!(id);
        // A folder too long for one message goes in several.
        periscope_stream::files::answer_parts(v).into_iter().all(|part| give(&out, Out::Text(part)).is_ok())
    };
    while let Ok(msg) = requests.recv() {
        match msg {
            In::Image(id, png) => {
                let sent = answer(id, json!({ "op": "clipboard", "type": "image/png", "size": png.len() }))
                    && png.chunks(CHUNK).all(|part| {
                        let mut msg = Vec::with_capacity(4 + part.len());
                        msg.extend_from_slice(&id.to_be_bytes());
                        msg.extend_from_slice(part);
                        give(&out, Out::Binary(msg)).is_ok()
                    })
                    && answer(id, json!({ "done": true }));
                if !sent {
                    break;
                }
            }
            In::Copied(id, paths) => {
                let files: Vec<Value> = paths
                    .iter()
                    .filter_map(|p| {
                        let meta = std::fs::metadata(p).ok()?;
                        Some(json!({
                            "path": p,
                            "name": Path::new(p).file_name()?.to_string_lossy(),
                            "dir": meta.is_dir(),
                            "size": if meta.is_dir() { None } else { Some(meta.len()) },
                        }))
                    })
                    .collect();
                if !files.is_empty() && !answer(id, json!({ "op": "copied", "files": files })) {
                    break;
                }
            }
            In::Binary(data) => {
                if data.len() < 4 {
                    continue;
                }
                let id = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
                if let Some(picture) = clipping.get_mut(&id) {
                    picture.extend_from_slice(&data[4..]);
                    if picture.len() > MOST_IMAGE {
                        clipping.remove(&id);
                        answer(id, json!({ "error": "The picture is too big" }));
                    }
                    continue;
                }
                let Some(w) = writing.get_mut(&id) else { continue };
                let result = w.file.write_all(&data[4..]);
                w.written += (data.len() - 4) as u64;
                w.shown.store(w.written, Ordering::Relaxed);
                if let Err(e) = result.and_then(|()| {
                    if w.size.is_some_and(|s| w.written > s) {
                        Err(std::io::Error::other("more than the size said"))
                    } else {
                        Ok(())
                    }
                }) {
                    let w = writing.remove(&id).unwrap();
                    w._listed.ended(Outcome::FAILED);
                    let _ = std::fs::remove_file(&w.part);
                    answer(id, json!({ "error": said(&e) }));
                }
            }
            In::Stop(id) => {
                // A read still going says so itself, after what it's sent
                // and in place of its end (one sender for it, in order).
                if let Some(read) = reading.remove(&id) {
                    read.store(Reading::STOPPED, Ordering::Relaxed);
                }
                let wrote = writing.remove(&id).map(|w| {
                    w._listed.ended(Outcome::STOPPED);
                    drop(w.file);
                    let _ = std::fs::remove_file(&w.part);
                });
                if wrote.is_some() && !answer(id, stopped(id)) {
                    break;
                }
            }
            In::Text(text) => {
                let Ok(r) = serde_json::from_str::<Request>(&text) else { continue };
                reading.retain(|_, read| Arc::strong_count(read) > 1);
                let id = r.id;
                if let Err(why) = &person {
                    answer(id, json!({ "error": why }));
                    continue;
                }
                let reply = match r.op.as_str() {
                    "home" => Ok(json!({
                        "path": home().display().to_string(),
                        "downloads": downloads().display().to_string(),
                        // A read can be held back and let go on again
                        // ("pause", "resume"), for a viewer that can't
                        // save a file as fast as it arrives.
                        "pause": true,
                    })),
                    "list" => need(&r.path).and_then(list),
                    "mkdir" => need(&r.path).and_then(|p| std::fs::create_dir(p).map_err(|e| said(&e))).map(ok),
                    "rename" => match (&r.from, &r.to) {
                        (Some(from), Some(to)) => rename(from, to).map(ok),
                        _ => Err("from and to are needed".into()),
                    },
                    "delete" => need(&r.path).and_then(delete).map(ok),
                    "read" => match need(&r.path).and_then(|p| open(p).map(|(f, size)| (f, size, p))) {
                        Ok((file, size, path)) => {
                            let stop = Arc::new(AtomicU8::new(Reading::GOING));
                            reading.insert(id, stop.clone());
                            if !answer(id, json!({ "size": size })) {
                                break;
                            }
                            let out = out.clone();
                            let listed = Ticket::new(id, Path::new(path), false, Some(size), me);
                            std::thread::spawn(move || send_file(id, file, out, &stop, listed));
                            continue;
                        }
                        Err(e) => Err(e),
                    },
                    "write" => need(&r.path).and_then(|p| start_writing(p, r.size, id, me)).map(|w| {
                        // The same id again: what it was writing goes.
                        if let Some(old) = writing.insert(id, w) {
                            drop(old.file);
                            let _ = std::fs::remove_file(&old.part);
                        }
                        json!({ "ready": true })
                    }),
                    "clipboard" if r.kind.as_deref() == Some("image/png") => match &clip {
                        Some(_) if r.size.is_none_or(|s| s <= MOST_IMAGE as u64) => {
                            clipping.insert(id, Vec::new());
                            Ok(json!({ "ready": true }))
                        }
                        Some(_) => Err("The picture is too big".into()),
                        None => Err("This computer's clipboard can't be reached".into()),
                    },
                    "end" => match (clipping.remove(&id), writing.remove(&id)) {
                        (Some(png), _) => {
                            crate::session_report::clipboard(true, "picture");
                            if let Some(c) = &clip {
                                let _ = c.send(Clip::Image(png));
                            }
                            Ok(json!({ "done": true }))
                        }
                        (None, Some(w)) => finish(w).map(|()| json!({ "done": true })),
                        (None, None) => Err("nothing is being written".into()),
                    },
                    "clipboard-images" => {
                        images.store(true, Ordering::Relaxed);
                        continue;
                    }
                    "clipboard-files" => {
                        copied.store(true, Ordering::Relaxed);
                        continue;
                    }
                    // Remote Printing on or off for this viewer (on unless
                    // it says "on": false); never answered, as the above.
                    "printing" => {
                        printing.store(r.on != Some(false), Ordering::Relaxed);
                        acks.store(r.acks == Some(true), Ordering::Relaxed);
                        continue;
                    }
                    // A printout came (or isn't taken): never answered.
                    "printed" => {
                        acknowledged(unacked, id, r.ok == Some(true));
                        continue;
                    }
                    "temp" => temp_folder().map(|p| json!({ "path": p.display().to_string() })),
                    "paste" => match (&clip, r.paths.as_deref()) {
                        (Some(c), Some(paths))
                            if !paths.is_empty() && paths.iter().all(|p| Path::new(p).is_absolute() && Path::new(p).exists()) =>
                        {
                            crate::session_report::clipboard(true, "files");
                            let _ = c.send(Clip::Files(paths.to_vec()));
                            Ok(json!({ "ok": true }))
                        }
                        (None, _) => Err("This computer's clipboard can't be reached".into()),
                        _ => Err("Those files aren't there".into()),
                    },
                    // Nothing is answered: the read just waits, or goes on.
                    "pause" | "resume" => {
                        if let Some(read) = reading.get(&id) {
                            let (from, to) = if r.op == "pause" { (Reading::GOING, Reading::PAUSED) } else { (Reading::PAUSED, Reading::GOING) };
                            let _ = read.compare_exchange(from, to, Ordering::Relaxed, Ordering::Relaxed);
                        }
                        continue;
                    }
                    "cancel" => {
                        if let Some(read) = reading.remove(&id) {
                            read.store(Reading::CANCELED, Ordering::Relaxed);
                        }
                        if let Some(w) = writing.remove(&id) {
                            w._listed.ended(Outcome::CANCELED);
                            drop(w.file);
                            let _ = std::fs::remove_file(&w.part);
                        }
                        clipping.remove(&id);
                        continue;
                    }
                    _ => continue,
                };
                let sent = match reply {
                    Ok(v) => answer(id, v),
                    Err(e) => answer(id, json!({ "error": e })),
                };
                if !sent {
                    break;
                }
            }
        }
    }
    // The viewer's gone: nothing's left half-written.
    for (_, w) in writing {
        drop(w.file);
        let _ = std::fs::remove_file(&w.part);
    }
    for (_, read) in reading {
        read.store(Reading::CANCELED, Ordering::Relaxed);
    }
}

fn ok(_: ()) -> Value {
    json!({ "ok": true })
}

fn need(path: &Option<String>) -> Result<&str, String> {
    path.as_deref().filter(|p| Path::new(p).is_absolute()).ok_or_else(|| "a full path is needed".into())
}

/// An error as someone reads it: "No such file or directory", without
/// the "(os error 2)".
fn said(e: &std::io::Error) -> String {
    let s = e.to_string();
    match s.find(" (os error") {
        Some(i) => s[..i].to_owned(),
        None => s,
    }
}

pub use crate::os::{downloads, home};

fn list(path: &str) -> Result<Value, String> {
    let mut entries = Vec::new();
    for e in std::fs::read_dir(path).map_err(|e| said(&e))?.flatten() {
        // A file still on its way (see [start_writing]) isn't there yet.
        if periscope_stream::host_files::is_part(&e.file_name().to_string_lossy()) {
            continue;
        }
        let Ok(meta) = e.metadata() else { continue };
        let link = meta.file_type().is_symlink();
        // A link to a folder opens as one; one to nothing stays a file.
        let target = if link { std::fs::metadata(e.path()).ok() } else { None };
        let shown = target.as_ref().unwrap_or(&meta);
        let modified = shown
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_secs());
        entries.push(json!({
            "name": e.file_name().to_string_lossy(),
            "dir": shown.is_dir(),
            "link": link,
            "size": if shown.is_dir() { None } else { Some(shown.len()) },
            "modified": modified,
        }));
    }
    Ok(json!({ "entries": entries }))
}

fn rename(from: &str, to: &str) -> Result<(), String> {
    if !Path::new(from).is_absolute() || !Path::new(to).is_absolute() {
        return Err("a full path is needed".into());
    }
    if Path::new(to).symlink_metadata().is_ok() {
        return Err("Something by that name is already there".into());
    }
    std::fs::rename(from, to).map_err(|e| said(&e))
}

fn delete(path: &str) -> Result<(), String> {
    let meta = std::fs::symlink_metadata(path).map_err(|e| said(&e))?;
    // A link goes, never what it points at.
    if meta.is_dir() {
        std::fs::remove_dir_all(path)
    } else {
        std::fs::remove_file(path)
    }
    .map_err(|e| said(&e))
}

fn open(path: &str) -> Result<(File, u64), String> {
    let file = File::open(path).map_err(|e| said(&e))?;
    let meta = file.metadata().map_err(|e| said(&e))?;
    if meta.is_dir() {
        return Err("That's a folder".into());
    }
    Ok((file, meta.len()))
}

/// [listed]: its place in the list the person at the computer sees, given
/// up as it ends.
fn send_file(id: u32, mut file: File, out: SyncSender<Out>, stop: &AtomicU8, listed: (Ticket, Arc<AtomicU64>)) {
    let (listed, shown) = listed;
    let mut buf = vec![0u8; CHUNK];
    loop {
        match stop.load(Ordering::Relaxed) {
            Reading::CANCELED => {
                listed.ended(Outcome::CANCELED);
                return;
            }
            Reading::STOPPED => {
                listed.ended(Outcome::STOPPED);
                let _ = give(&out, Out::Text(stopped(id).to_string()));
                return;
            }
            // Held back by the viewer: nothing read or sent until it says
            // go on (or cancels, or goes).
            Reading::PAUSED => {
                std::thread::sleep(std::time::Duration::from_millis(20));
                continue;
            }
            _ => {}
        }
        match file.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                let mut msg = Vec::with_capacity(4 + n);
                msg.extend_from_slice(&id.to_be_bytes());
                msg.extend_from_slice(&buf[..n]);
                if give(&out, Out::Binary(msg)).is_err() {
                    return;
                }
                shown.fetch_add(n as u64, Ordering::Relaxed);
            }
            Err(e) => {
                let _ = give(&out, Out::Text(json!({ "id": id, "error": said(&e) }).to_string()));
                return;
            }
        }
    }
    // Stopped at the computer as the last piece went: said so, not done.
    let end = if stop.load(Ordering::Relaxed) == Reading::STOPPED {
        listed.ended(Outcome::STOPPED);
        stopped(id)
    } else {
        listed.ended(Outcome::DONE);
        json!({ "id": id, "done": true })
    };
    let _ = give(&out, Out::Text(end.to_string()));
}

/// What's become of a read, kept between its thread and the worker.
struct Reading;

impl Reading {
    const GOING: u8 = 0;
    /// The viewer stopped it (or went): nothing more is said.
    const CANCELED: u8 = 1;
    /// The person at the computer stopped it: the viewer is told.
    const STOPPED: u8 = 2;
    /// The viewer asked it to wait (it can't save as fast as this sends).
    const PAUSED: u8 = 3;
}

/// A new folder for files sent to paste, in the agent's cache; ones from
/// more than a day ago go (they're pasted long since).
fn temp_folder() -> Result<PathBuf, String> {
    let base = crate::os::cache_dir().join("sent");
    if let Ok(old) = std::fs::read_dir(&base) {
        for e in old.flatten() {
            let stale = e
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age.as_secs() > 86_400);
            if stale {
                let _ = std::fs::remove_dir_all(e.path());
            }
        }
    }
    let mut id = [0u8; 6];
    let _ = getrandom::getrandom(&mut id);
    let name: String = id.iter().map(|b| format!("{b:02x}")).collect();
    let dir = base.join(name);
    std::fs::create_dir_all(&dir).map_err(|e| said(&e))?;
    Ok(dir)
}

/// [id] and [work]: the viewer's id for it and its work, for the list the
/// person at the computer sees.
fn start_writing(path: &str, size: Option<u64>, id: u32, work: &Weak<Sender<In>>) -> Result<Writing, String> {
    let to = PathBuf::from(path);
    let dir = to.parent().ok_or("a full path is needed")?;
    // A folder sent whole: its folders made as they come.
    std::fs::create_dir_all(dir).map_err(|e| said(&e))?;
    let name = to.file_name().ok_or("a file name is needed")?.to_string_lossy();
    if to.is_dir() {
        return Err("A folder by that name is already there".into());
    }
    let part = dir.join(periscope_stream::host_files::part_name(&name));
    let file = File::create(&part).map_err(|e| said(&e))?;
    let (_listed, shown) = Ticket::new(id, &to, true, size, work);
    Ok(Writing { to, part, file, written: 0, size, _listed, shown })
}

fn finish(w: Writing) -> Result<(), String> {
    let Writing { to, part, mut file, written, size, _listed: listed, .. } = w;
    let result = if let Some(size) = size.filter(|s| *s != written) {
        Err(format!("Only {written} of {size} bytes came"))
    } else {
        file.flush().and_then(|()| file.sync_all()).map_err(|e| said(&e))
    };
    drop(file);
    let result = match result.and_then(|()| std::fs::rename(&part, &to).map_err(|e| said(&e))) {
        Ok(()) => Ok(()),
        Err(e) => {
            let _ = std::fs::remove_file(&part);
            Err(e)
        }
    };
    listed.ended(if result.is_ok() { Outcome::DONE } else { Outcome::FAILED });
    result
}

#[cfg(test)]
mod tests {

    #[test]
    fn a_printout_waits_until_the_viewer_says_it_came() {
        use crate::print::{Job, Told};
        let _one = crate::print::TESTS.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let _ = crate::print::drain_waiting();
        let _ = crate::print::told();
        let (tx, rx) = channel();
        let (out, out_rx) = sync_channel(64);
        let acks = Arc::new(AtomicBool::new(true));
        let unacked = Unacked::default();
        let thread = {
            let (acks, unacked) = (acks.clone(), unacked.clone());
            std::thread::spawn(move || send_prints(&rx, &out, &acks, &unacked, Duration::from_millis(300)))
        };
        // What the viewer gets of one: its head (with its key), the PDF, its end.
        let got = |want: u32| -> String {
            let Ok(Out::Text(head)) = out_rx.recv_timeout(Duration::from_secs(5)) else { panic!("no head") };
            let head: Value = serde_json::from_str(&head).unwrap();
            assert_eq!((head["op"].as_str(), head["id"].as_u64()), (Some("printed"), Some(u64::from(want))));
            assert!(matches!(out_rx.recv_timeout(Duration::from_secs(5)), Ok(Out::Binary(_))));
            let Ok(Out::Text(end)) = out_rx.recv_timeout(Duration::from_secs(5)) else { panic!("no end") };
            assert!(end.contains(r#""done":true"#));
            head["key"].as_str().unwrap().to_owned()
        };
        // Kept for its acknowledgment once the send has ended.
        let kept = |id: u32| {
            let until = Instant::now() + Duration::from_secs(5);
            while !unacked.lock().unwrap().sent.contains_key(&id) && Instant::now() < until {
                std::thread::sleep(Duration::from_millis(5));
            }
        };
        let waited_for = || {
            let until = Instant::now() + Duration::from_secs(5);
            while !crate::print::any_waiting() && Instant::now() < until {
                std::thread::sleep(Duration::from_millis(20));
            }
            crate::print::drain_waiting()
        };
        let job = Job::new("Report.pdf".into(), "sam".into(), b"%PDF-1.7 report".to_vec()).unwrap();
        let key = job.key.clone();
        tx.send((job, PUSHED + 1, "Sam Rivera (Periscope app)".into())).unwrap();
        assert_eq!(got(PUSHED + 1), key);
        // Not said to have come in time: it waits for a viewer again, the same key.
        let back = waited_for();
        assert_eq!(back.iter().map(|j| j.key.clone()).collect::<Vec<_>>(), [key.clone()]);
        assert!(crate::print::told().is_empty(), "not said to have gone anywhere");
        // Sent again and said to have come: delivered, once.
        tx.send((back.into_iter().next().unwrap(), PUSHED + 2, "Sam Rivera (Periscope app)".into())).unwrap();
        assert_eq!(got(PUSHED + 2), key);
        kept(PUSHED + 2);
        acknowledged(&unacked, PUSHED + 2, true);
        acknowledged(&unacked, PUSHED + 2, true);
        assert_eq!(crate::print::told(), vec![Told::Sent { name: "Report.pdf".into(), by: "Sam Rivera".into() }]);
        // Refused by the viewer (not a PDF to it): let go, and said.
        tx.send((Job::new("Odd.pdf".into(), "sam".into(), b"%PDF-1.7".to_vec()).unwrap(), PUSHED + 3, "Sam Rivera (Periscope app)".into())).unwrap();
        got(PUSHED + 3);
        kept(PUSHED + 3);
        acknowledged(&unacked, PUSHED + 3, false);
        assert_eq!(crate::print::told(), vec![Told::Nobody { name: "Odd.pdf".into() }]);
        // The viewer goes before saying: it waits for another.
        tx.send((Job::new("Late.pdf".into(), "sam".into(), b"%PDF-1.7".to_vec()).unwrap(), PUSHED + 4, "Sam Rivera (Periscope app)".into())).unwrap();
        got(PUSHED + 4);
        kept(PUSHED + 4);
        drop(tx);
        thread.join().unwrap();
        assert_eq!(crate::print::drain_waiting().iter().map(|j| j.name.clone()).collect::<Vec<_>>(), ["Late.pdf"]);
        // A viewer from before acknowledgments: delivered once sent.
        let (tx, rx) = channel();
        let (out, out_rx) = sync_channel(64);
        acks.store(false, Ordering::Relaxed);
        let thread = {
            let (acks, unacked) = (acks.clone(), unacked.clone());
            std::thread::spawn(move || send_prints(&rx, &out, &acks, &unacked, Duration::from_millis(300)))
        };
        tx.send((Job::new("Old.pdf".into(), "sam".into(), b"%PDF-1.7".to_vec()).unwrap(), PUSHED + 5, "Mia Chen (Chrome on Linux)".into())).unwrap();
        for _ in 0..3 {
            out_rx.recv_timeout(Duration::from_secs(5)).unwrap();
        }
        drop(tx);
        thread.join().unwrap();
        assert_eq!(crate::print::told(), vec![Told::Sent { name: "Old.pdf".into(), by: "Mia Chen".into() }]);
        assert!(unacked.lock().unwrap().sent.is_empty());
        // Said to have come before its send was seen to end: delivered
        // all the same, once it is.
        let (tx, rx) = channel();
        let (out, out_rx) = sync_channel(64);
        acks.store(true, Ordering::Relaxed);
        acknowledged(&unacked, PUSHED + 6, true);
        let thread = {
            let (acks, unacked) = (acks.clone(), unacked.clone());
            std::thread::spawn(move || send_prints(&rx, &out, &acks, &unacked, Duration::from_secs(60)))
        };
        tx.send((Job::new("Quick.pdf".into(), "sam".into(), b"%PDF-1.7".to_vec()).unwrap(), PUSHED + 6, "Sam Rivera (Periscope app)".into())).unwrap();
        for _ in 0..3 {
            out_rx.recv_timeout(Duration::from_secs(5)).unwrap();
        }
        drop(tx);
        thread.join().unwrap();
        assert_eq!(crate::print::told(), vec![Told::Sent { name: "Quick.pdf".into(), by: "Sam Rivera".into() }]);
        assert!(unacked.lock().unwrap().sent.is_empty() && !unacked.lock().unwrap().early.contains_key(&(PUSHED + 6)));
    }
    use super::*;
    use std::time::{Duration, Instant};

    fn wait(files: &Files) -> Out {
        let until = Instant::now() + Duration::from_secs(5);
        loop {
            if let Some(o) = files.next() {
                return o;
            }
            assert!(Instant::now() < until, "no answer");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    fn answer(files: &Files) -> Value {
        match wait(files) {
            Out::Text(t) => serde_json::from_str(&t).unwrap(),
            Out::Binary(_) => panic!("binary where an answer was due"),
        }
    }

    #[test]
    fn a_file_on_its_way_isnt_listed() {
        let dir = std::env::temp_dir().join(format!("periscope-files-part-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let files = Files::start(None);
        files.text(&json!({"op":"write","id":4,"path":dir.join("report.pdf"),"size":10}).to_string());
        assert_eq!(answer(&files)["ready"], true);
        std::fs::write(dir.join("old.periscope-part"), b"").unwrap();
        std::fs::write(dir.join("kept.txt"), b"").unwrap();
        assert!(dir.join(".report.pdf.periscope-part").exists());
        files.text(&json!({"op":"list","id":5,"path":dir}).to_string());
        let listed = answer(&files);
        let names: Vec<&str> = listed["entries"].as_array().unwrap().iter().map(|e| e["name"].as_str().unwrap()).collect();
        assert_eq!(names, ["kept.txt"]);
        files.text(&json!({"op":"cancel","id":4}).to_string());
        drop(files);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_folder_too_long_for_one_message_comes_in_parts() {
        let dir = std::env::temp_dir().join(format!("periscope-files-big-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        for i in 0..4000 {
            std::fs::write(dir.join(format!("IMG_{i:06}_a_longish_photo_name.jpg")), b"").unwrap();
        }
        let files = Files::start(None);
        files.text(&json!({"op":"list","id":3,"path":dir}).to_string());
        let mut names = 0;
        loop {
            let part = answer(&files);
            assert_eq!(part["id"], 3);
            assert!(part.to_string().len() <= periscope_stream::files::ANSWER_MOST);
            names += part["entries"].as_array().unwrap().len();
            if part["more"] != true {
                break;
            }
        }
        assert_eq!(names, 4000);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// [path] on its way, as the person at the computer sees it.
    fn going(path: &Path) -> Option<Going> {
        on_its_way().into_iter().find(|g| Path::new(&g.path) == path)
    }

    fn until(mut done: impl FnMut() -> bool) {
        let at = Instant::now();
        while !done() {
            assert!(at.elapsed() < Duration::from_secs(5), "waited too long");
            std::thread::sleep(Duration::from_millis(2));
        }
    }

    #[test]
    fn the_person_at_the_computer_sees_each_file_on_its_way_and_can_stop_it() {
        let dir = std::env::temp_dir().join(format!("periscope-files-going-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let files = Files::start(None);

        // Sent here: listed with how far it's come.
        let to = dir.join("up.bin");
        files.text(&json!({"op":"write","id":1,"path":to,"size":CHUNK * 10}).to_string());
        assert_eq!(answer(&files), json!({"id":1,"ready":true}));
        let mut msg = 1u32.to_be_bytes().to_vec();
        msg.extend_from_slice(&vec![3u8; CHUNK]);
        files.binary(&msg);
        until(|| going(&to).is_some_and(|g| g.done == CHUNK as u64));
        let g = going(&to).unwrap();
        assert!(g.incoming);
        assert_eq!(g.size, Some(CHUNK as u64 * 10));
        // Stopped there: the viewer is told, nothing of it stays, the rest
        // of it goes nowhere.
        assert!(stop(g.key));
        assert_eq!(
            answer(&files),
            json!({"id":1,"error":periscope_stream::host_files::STOPPED,"stopped":true})
        );
        assert!(going(&to).is_none());
        files.binary(&msg);
        files.text(r#"{"op":"end","id":1}"#);
        assert!(answer(&files)["error"].is_string());
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0);
        assert!(!stop(g.key));
        // Over already, it's still among those that started: a file over
        // between two looks is told of all the same.
        assert!(started().iter().any(|s| Path::new(&s.path) == to && s.incoming));
        let first = g.key;

        // Fetched from here: listed as going out, stopped part way.
        let from = dir.join("big.bin");
        std::fs::write(&from, vec![5u8; CHUNK * 64]).unwrap();
        files.text(&json!({"op":"read","id":1,"path":from}).to_string());
        assert_eq!(answer(&files), json!({"id":1,"size":CHUNK * 64}));
        let g = going(&from).expect("listed");
        assert!(!g.incoming);
        // The viewer's id again (1), a new number here.
        assert_ne!(g.key, first);
        assert!(stop(g.key));
        // Its pieces already on their way come first, then the answer.
        let told = loop {
            match wait(&files) {
                Out::Binary(_) => {}
                Out::Text(t) => break serde_json::from_str::<Value>(&t).unwrap(),
            }
        };
        assert_eq!(told["error"], periscope_stream::host_files::STOPPED);
        assert_eq!(told["stopped"], true);
        until(|| {
            while files.next().is_some() {}
            going(&from).is_none()
        });
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_read_held_back_sends_nothing_until_it_goes_on() {
        let dir = std::env::temp_dir().join(format!("periscope-files-pause-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let from = dir.join("big.bin");
        let size = CHUNK * 100 + 5;
        std::fs::write(&from, vec![7u8; size]).unwrap();
        let files = Files::start(None);
        // It says it can, so a viewer knows to ask.
        files.text(r#"{"op":"home","id":1}"#);
        assert_eq!(answer(&files)["pause"], true);
        files.text(&json!({"op":"read","id":2,"path":from}).to_string());
        assert_eq!(answer(&files), json!({"id":2,"size":size}));
        files.text(r#"{"op":"pause","id":2}"#);
        // What was already queued drains; then nothing more comes.
        let mut got = 0;
        let quiet = loop {
            let at = Instant::now();
            let mut seen = false;
            while at.elapsed() < Duration::from_millis(300) {
                if let Some(o) = files.next() {
                    match o {
                        Out::Binary(b) => got += b.len() - 4,
                        Out::Text(t) => panic!("ended while held: {t}"),
                    }
                    seen = true;
                }
                std::thread::sleep(Duration::from_millis(2));
            }
            if !seen {
                break got;
            }
        };
        assert!(quiet < size, "held back part way ({quiet} of {size})");
        files.text(r#"{"op":"resume","id":2}"#);
        loop {
            match wait(&files) {
                Out::Binary(b) => got += b.len() - 4,
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap(), json!({"id":2,"done":true}));
                    break;
                }
            }
        }
        assert_eq!(got, size, "all of it, once");
        // Held back and then canceled: it ends there, nothing more sent.
        files.text(&json!({"op":"read","id":3,"path":from}).to_string());
        answer(&files);
        files.text(r#"{"op":"pause","id":3}"#);
        files.text(r#"{"op":"cancel","id":3}"#);
        // A chunk already read when the cancel came may still be on its way
        // (the viewer drops it, the read being gone): what's left drains
        // until it's been quiet a while, with no answer among it.
        let mut quiet_since = Instant::now();
        while quiet_since.elapsed() < Duration::from_millis(300) {
            if let Some(o) = files.next() {
                assert!(matches!(o, Out::Binary(_)), "no answer after a cancel");
                quiet_since = Instant::now();
            }
            std::thread::sleep(Duration::from_millis(2));
        }
        std::thread::sleep(Duration::from_millis(200));
        assert!(files.next().is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn files_on_their_way_are_said_as_the_app_says_them() {
        assert_eq!(amount(0), "0 B");
        assert_eq!(amount(1023), "1023 B");
        assert_eq!(amount(3_355_443), "3.2 MB");
        assert_eq!(amount(10 * 1024 * 1024), "10.0 MB");
        assert_eq!(amount(150 * 1024 * 1024), "150 MB");
        let g = |key, path: &str, incoming, size| Going { key, path: path.into(), incoming, done: 3_355_443, size };
        assert_eq!(g(1, "/home/jo/report.pdf", true, Some(10 * 1024 * 1024)).stop_label(), "Stop Receiving report.pdf (3.2 MB of 10.0 MB)");
        assert_eq!(g(1, "/home/jo/report.pdf", false, None).stop_label(), "Stop Sending report.pdf (3.2 MB)");
        let one = [g(1, "/a/report.pdf", true, None)];
        assert_eq!(telling("Jo", &one), "Jo is sending report.pdf to this computer.");
        let some = [g(1, "/a/x", false, None), g(2, "/a/y", false, None)];
        assert_eq!(telling("Jo", &some), "Jo is downloading 2 files from this computer.");
        let both = [g(1, "/a/x", true, None), g(2, "/a/y", false, None)];
        assert_eq!(telling("Jo", &both), "Jo is sending x to this computer and downloading y from it.");
    }

    #[test]
    fn a_file_goes_there_and_back() {
        let dir = std::env::temp_dir().join(format!("periscope-files-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let (clip, clipped) = channel();
        let mut files = Files::start(Some(clip));
        let path = dir.join("hello.bin");
        let data: Vec<u8> = (0..150_000u32).map(|i| (i % 251) as u8).collect();

        files.text(&json!({"op":"write","id":7,"path":path,"size":data.len()}).to_string());
        assert_eq!(answer(&files), json!({"id":7,"ready":true}));
        for chunk in data.chunks(CHUNK) {
            let mut msg = 7u32.to_be_bytes().to_vec();
            msg.extend_from_slice(chunk);
            files.binary(&msg);
        }
        // Not there under its name until it's whole.
        assert!(!path.exists());
        files.text(r#"{"op":"end","id":7}"#);
        assert_eq!(answer(&files), json!({"id":7,"done":true}));
        assert_eq!(std::fs::read(&path).unwrap(), data);

        files.text(&json!({"op":"list","id":8,"path":dir}).to_string());
        let list = answer(&files);
        assert_eq!(list["entries"][0]["name"], "hello.bin");
        assert_eq!(list["entries"][0]["size"], 150_000);

        files.text(&json!({"op":"read","id":9,"path":path}).to_string());
        assert_eq!(answer(&files), json!({"id":9,"size":150_000}));
        let mut back = Vec::new();
        loop {
            match wait(&files) {
                Out::Binary(b) => {
                    assert_eq!(&b[..4], &9u32.to_be_bytes());
                    back.extend_from_slice(&b[4..]);
                }
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap(), json!({"id":9,"done":true}));
                    break;
                }
            }
        }
        assert_eq!(back, data);

        // A write cut short leaves nothing behind.
        let other = dir.join("cut.bin");
        files.text(&json!({"op":"write","id":10,"path":other,"size":10}).to_string());
        answer(&files);
        files.binary(&[0, 0, 0, 10, 1, 2, 3]);
        files.text(r#"{"op":"end","id":10}"#);
        assert!(answer(&files)["error"].as_str().unwrap().contains("Only 3 of 10"));
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);

        files.text(&json!({"op":"rename","id":11,"from":path,"to":dir.join("renamed.bin")}).to_string());
        assert_eq!(answer(&files), json!({"id":11,"ok":true}));
        files.text(&json!({"op":"delete","id":12,"path":dir}).to_string());
        assert_eq!(answer(&files), json!({"id":12,"ok":true}));
        assert!(!dir.exists());
        files.text(r#"{"op":"list","id":13,"path":"relative/path"}"#);
        assert!(answer(&files)["error"].is_string());

        // A picture copied at the viewer, onto this computer's clipboard.
        let png: Vec<u8> = (0..100_000u32).map(|i| (i % 7) as u8).collect();
        files.text(&json!({"op":"clipboard","id":14,"type":"image/png","size":png.len()}).to_string());
        assert_eq!(answer(&files), json!({"id":14,"ready":true}));
        for part in png.chunks(CHUNK) {
            let mut msg = 14u32.to_be_bytes().to_vec();
            msg.extend_from_slice(part);
            files.binary(&msg);
        }
        files.text(r#"{"op":"end","id":14}"#);
        assert_eq!(answer(&files), json!({"id":14,"done":true}));
        assert_eq!(clipped.recv_timeout(Duration::from_secs(1)).unwrap(), Clip::Image(png.clone()));

        // And one copied here, to a viewer that takes them.
        assert!(!files.wants_images());
        files.text(r#"{"op":"clipboard-images"}"#);
        files.text(r#"{"op":"home","id":15}"#);
        answer(&files);
        assert!(files.wants_images());
        files.push_image(png.clone());
        let first = answer(&files);
        assert_eq!(first["op"], "clipboard");
        assert!(first["id"].as_u64().unwrap() > u64::from(PUSHED));
        let mut back = Vec::new();
        loop {
            match wait(&files) {
                Out::Binary(b) => back.extend_from_slice(&b[4..]),
                Out::Text(t) => {
                    assert_eq!(serde_json::from_str::<Value>(&t).unwrap()["done"], true);
                    break;
                }
            }
        }
        assert_eq!(back, png);

        // Files sent to paste: a folder of their own, written to (folders
        // made as they come), then onto the clipboard.
        files.text(r#"{"op":"temp","id":16}"#);
        let temp = answer(&files)["path"].as_str().unwrap().to_owned();
        let inner = format!("{temp}/Folder/inside.txt");
        files.text(&json!({"op":"write","id":17,"path":inner,"size":2}).to_string());
        answer(&files);
        files.binary(&[0, 0, 0, 17, b'h', b'i']);
        files.text(r#"{"op":"end","id":17}"#);
        assert_eq!(answer(&files)["done"], true);
        files.text(&json!({"op":"paste","id":18,"paths":[format!("{temp}/Folder")]}).to_string());
        assert_eq!(answer(&files)["ok"], true);
        assert_eq!(clipped.recv_timeout(Duration::from_secs(1)).unwrap(), Clip::Files(vec![format!("{temp}/Folder")]));
        files.text(r#"{"op":"paste","id":19,"paths":["/no/such/file"]}"#);
        assert!(answer(&files)["error"].is_string());

        // Files copied here, told to a viewer that asked.
        assert!(!files.wants_copied());
        files.text(r#"{"op":"clipboard-files"}"#);
        files.text(r#"{"op":"home","id":20}"#);
        answer(&files);
        files.push_copied(vec![inner.clone(), format!("{temp}/Folder")]);
        let told = answer(&files);
        assert_eq!(told["op"], "copied");
        assert_eq!(told["files"][0]["name"], "inside.txt");
        assert_eq!(told["files"][0]["size"], 2);
        assert_eq!(told["files"][1]["dir"], true);
        let _ = std::fs::remove_dir_all(&temp);
    }
}

/// Out to the viewer, and the loop sending it woken (a request waits on
/// each answer).
fn give(out: &SyncSender<Out>, o: Out) -> Result<(), std::sync::mpsc::SendError<Out>> {
    let sent = out.send(o);
    crate::serve::ring();
    sent
}
