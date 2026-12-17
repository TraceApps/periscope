//! Recordings kept on the server (the server's recordings.rs): with Record
//! Sessions on there, every session here is recorded, whoever connects and
//! however (through the server, a share link, or straight on this network),
//! and sent to the server as it ends.
//!
//! The pictures go in as the encoder made them for the viewers (and the
//! sound as its Opus, while someone listens), nothing encoded again, into
//! an MP4 (periscope_stream::record) written on a thread of its own: the
//! stream hands each frame over and goes on, and whatever the writer hasn't
//! taken yet is capped at [QUEUED_MOST] (past it, frames are left out and
//! the recording goes on from the next keyframe). A new codec partway, or
//! [PART_MOST] of it, starts a new part.
//!
//! Each part is kept in `recordings/` beside the agent's settings, with an
//! index beside it (so a part this program didn't finish, the computer
//! restarting say, is made whole the next time it starts, and said to have
//! been cut short) and what it is (`<key>.json`). Once a session's over,
//! the parts go to the server in pieces ([upload]), carrying on where the
//! server has got to after a dropped connection or a restart of either;
//! each is removed here once it's all there. Never while someone's
//! connected: the session's network is theirs.
//!
//! Whoever's at the computer is told as a recording starts, and the tray
//! says so while it goes on; each viewer is told in About (`recorded`).
//! Never in a help session (the server doesn't ask for it there either).

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use periscope_stream::record::{Codec, Recorder};
use serde_json::{Value, json};

use crate::encode::VideoCodec;

/// The most of the pictures and sound the writer may be behind by: past
/// it, frames are left out (a disk slower than the stream).
const QUEUED_MOST: usize = 48 << 20;

/// A part is this long at most: its index stays small in memory, and each
/// file is one a player opens quickly.
const PART_MOST: Duration = Duration::from_secs(2 * 3600);

/// How long everyone may be gone before the recording ends: one whose
/// network dropped for a moment and came back goes on in the same one.
pub const GONE_FOR: Duration = Duration::from_secs(30);

/// What's waiting to be sent, at most: past it, the oldest parts go (a
/// computer that can't reach its server for weeks).
const SPOOL_MOST: u64 = 20 << 30;

/// The most of a part one request carries (the server's PIECE, less).
const PIECE: usize = 4 << 20;

/// Whether the server says to record (kept: a session while the server
/// can't be reached is recorded too).
static ON: AtomicBool = AtomicBool::new(false);
static LOADED: std::sync::Once = std::sync::Once::new();

/// Whether this computer is joined to a server: one that has left (or was
/// removed there) records nothing, whatever it was last told, as nothing
/// would send or trim what it kept.
static JOINED: AtomicBool = AtomicBool::new(false);

/// How many sessions are being recorded now, their writers not yet done
/// (uploads wait for none; a count, so one ending as the next starts
/// can't let uploads run during it).
static LIVE: AtomicUsize = AtomicUsize::new(0);

fn live() -> bool {
    LIVE.load(Ordering::SeqCst) > 0
}

/// The uploader's bell: a part finished, or the session ended.
static BELL: (Mutex<bool>, Condvar) = (Mutex::new(false), Condvar::new());

fn policy_path() -> PathBuf {
    crate::access::dir().join("recording.json")
}

/// Where parts wait to be sent.
pub fn spool() -> PathBuf {
    crate::access::dir().join("recordings")
}

/// Whether sessions here are recorded: the server said so, this computer
/// is still joined to it, and this isn't a help session.
pub fn on() -> bool {
    load();
    ON.load(Ordering::SeqCst) && JOINED.load(Ordering::SeqCst) && !crate::lock_leave::HELP.load(Ordering::Relaxed)
}

fn load() {
    LOADED.call_once(|| {
        let kept = std::fs::read_to_string(policy_path()).ok().and_then(|t| serde_json::from_str::<Value>(&t).ok());
        ON.store(kept.is_some_and(|v| v["on"] == true), Ordering::SeqCst);
        JOINED.fetch_or(crate::server::path().exists(), Ordering::SeqCst);
    });
}

/// This computer left its server, or the server doesn't know it any more:
/// nothing more is recorded, and what it was told is forgotten.
pub fn left() {
    load();
    JOINED.store(false, Ordering::SeqCst);
    ON.store(false, Ordering::SeqCst);
    let _ = std::fs::remove_file(policy_path());
}

/// The server's word (`{"type":"recording","on":…}`), kept.
pub fn set(on_now: bool) {
    load();
    let was = ON.load(Ordering::SeqCst);
    ON.store(on_now, Ordering::SeqCst);
    if was != on_now {
        logln!("the server {} this computer's sessions", if on_now { "records" } else { "no longer records" });
        if let Err(e) = crate::os::write_private(&policy_path(), json!({ "on": on_now }).to_string().as_bytes()) {
            logln!("couldn't keep whether sessions are recorded: {e:#}");
        }
    }
}

enum Msg {
    Video { data: Vec<u8>, codec: Codec, micros: u64, size: (u32, u32), arrived: Instant },
    Sound { data: Vec<u8>, clock: u64, arrived: Instant },
    People(Vec<String>),
    /// Over, as of when everyone left (None: now).
    End(Option<Instant>),
}

/// A session being recorded, as the stream holds it.
pub struct Recording {
    tx: Sender<Msg>,
    /// Bytes handed to the writer it hasn't written yet.
    queued: Arc<AtomicUsize>,
    /// Frames were left out: the writer goes on from a keyframe.
    skipped: Arc<AtomicBool>,
    /// The writer wants a keyframe (to start from, or after a gap), and
    /// when one was last asked for.
    wants_key: Arc<AtomicBool>,
    asked: Option<Instant>,
    base: Instant,
    people: Vec<String>,
    /// Since when nobody's been on.
    empty_since: Option<Instant>,
}

impl Recording {
    fn start(people: Vec<String>) -> Option<Self> {
        let dir = spool();
        if let Err(e) = private_dir(&dir) {
            logln!("can't record this session: {} can't be made ({e})", dir.display());
            return None;
        }
        let (tx, rx) = channel();
        let queued = Arc::new(AtomicUsize::new(0));
        let skipped = Arc::new(AtomicBool::new(false));
        let wants_key = Arc::new(AtomicBool::new(true));
        let session = new_key();
        let w = Writer {
            dir,
            session: session.clone(),
            part: 0,
            current: None,
            people: people.clone(),
            queued: queued.clone(),
            skipped: skipped.clone(),
            wants_key: wants_key.clone(),
            dead: false,
        };
        // Counted until its writer is done (Writer::run).
        LIVE.fetch_add(1, Ordering::SeqCst);
        if let Err(e) = std::thread::Builder::new().name("recording".into()).spawn(move || w.run(rx)) {
            let _ = LIVE.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_sub(1));
            logln!("can't record this session: {e}");
            return None;
        }
        logln!("recording this session for the server ({session})");
        Some(Self { tx, queued, skipped, wants_key, asked: None, base: Instant::now(), people, empty_since: None })
    }

    fn send(&self, m: Msg, bytes: usize) {
        if self.queued.load(Ordering::Relaxed) + bytes > QUEUED_MOST {
            self.skipped.store(true, Ordering::Relaxed);
            return;
        }
        self.queued.fetch_add(bytes, Ordering::Relaxed);
        let _ = self.tx.send(m);
    }

    /// A frame as it went to the viewers.
    pub fn video(&self, data: &[u8], codec: VideoCodec, captured: Instant, size: (u32, u32)) {
        if data.is_empty() {
            return;
        }
        let codec = if codec == VideoCodec::H265 { Codec::H265 } else { Codec::H264 };
        let micros = captured.saturating_duration_since(self.base).as_micros() as u64;
        self.send(Msg::Video { data: data.to_vec(), codec, micros, size, arrived: captured }, data.len());
    }

    /// A packet of the sound, at [clock] (48 kHz).
    pub fn sound(&self, data: &[u8], clock: u64, captured: Instant) {
        self.send(Msg::Sound { data: data.to_vec(), clock, arrived: captured }, data.len());
    }

    /// Whether to make the next frame a keyframe: the writer is waiting
    /// for one. Once a second at most (each costs the viewers a moment's
    /// bitrate).
    pub fn take_key_wish(&mut self) -> bool {
        if !self.wants_key.load(Ordering::Relaxed) || self.asked.is_some_and(|t| t.elapsed() < Duration::from_secs(1)) {
            return false;
        }
        self.asked = Some(Instant::now());
        true
    }
}

impl Drop for Recording {
    fn drop(&mut self) {
        let _ = self.tx.send(Msg::End(self.empty_since));
    }
}

/// Keeps the recording in step with who's on: started with the first (when
/// the server says to record), the people in it said as they come, and
/// ended once everyone's been gone [GONE_FOR]. Whoever's at the computer is
/// told as it starts; the tray shows it.
pub fn follow(rec: &mut Option<Recording>, names: &[String], approvals: Option<&crate::approve::Approvals>, status: &Mutex<crate::settings::Status>) {
    match rec {
        None if !names.is_empty() && on() => {
            *rec = Recording::start(names.to_vec());
            if rec.is_some() {
                status.lock().unwrap().recorded = true;
                match approvals {
                    Some(a) => a.tell("Session Recorded".to_owned(), NOTICE.to_owned()),
                    // The sign-in screen, or no desktop at all: nobody there
                    // to tell. The log keeps that they weren't.
                    None => logln!("this session is recorded; nobody at the computer could be told (no desktop to show it on)"),
                }
            }
        }
        Some(r) if names.is_empty() => {
            if r.empty_since.get_or_insert_with(Instant::now).elapsed() >= GONE_FOR {
                *rec = None;
                status.lock().unwrap().recorded = false;
                logln!("the session's over: its recording goes to the server");
            }
        }
        Some(r) => {
            r.empty_since = None;
            let new: Vec<String> = names.iter().filter(|n| !r.people.contains(n)).cloned().collect();
            if !new.is_empty() {
                r.people.extend(new);
                let _ = r.tx.send(Msg::People(r.people.clone()));
            }
        }
        None => {}
    }
}

/// What whoever's at the computer is told as a recording starts (the tray
/// says it while it goes on).
pub const NOTICE: &str = "This session is recorded, and the recording is kept on the Periscope Server.";

/// A new name for a session or part: 16 hex characters.
fn new_key() -> String {
    let mut raw = [0u8; 8];
    if getrandom::getrandom(&mut raw).is_err() {
        let t = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_nanos() as u64);
        raw = (t ^ u64::from(std::process::id())).to_be_bytes();
    }
    raw.iter().map(|b| format!("{b:02x}")).collect()
}

/// A part being written: its recorder and what it is.
struct Part {
    rec: Recorder,
    meta: Value,
    started: Instant,
}

struct Writer {
    dir: PathBuf,
    session: String,
    part: u32,
    current: Option<Part>,
    people: Vec<String>,
    queued: Arc<AtomicUsize>,
    skipped: Arc<AtomicBool>,
    wants_key: Arc<AtomicBool>,
    /// It couldn't write (a full disk): nothing more this session.
    dead: bool,
}

impl Writer {
    fn run(mut self, rx: Receiver<Msg>) {
        let mut end = None;
        for m in rx {
            match m {
                Msg::Video { data, codec, micros, size, arrived } => {
                    self.queued.fetch_sub(data.len(), Ordering::Relaxed);
                    self.video(&data, codec, micros, size, arrived);
                }
                Msg::Sound { data, clock, arrived } => {
                    self.queued.fetch_sub(data.len(), Ordering::Relaxed);
                    if let Some(p) = self.current.as_mut() {
                        p.rec.push_sound(&data, clock, arrived);
                    }
                }
                Msg::People(people) => {
                    self.people = people;
                    if let Some(p) = self.current.as_mut() {
                        p.meta["people"] = json!(self.people);
                    }
                }
                Msg::End(at) => {
                    end = at;
                    break;
                }
            }
        }
        self.finish_at(None, end);
        let _ = LIVE.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_sub(1));
        ring();
    }

    fn video(&mut self, data: &[u8], codec: Codec, micros: u64, size: (u32, u32), arrived: Instant) {
        if self.dead {
            return;
        }
        if let Some(p) = self.current.as_mut()
            && self.skipped.swap(false, Ordering::Relaxed)
        {
            p.rec.skipped();
            logln!("the recording fell behind: it goes on from the next keyframe");
        }
        // A part long enough: a new one, from a keyframe.
        let key = periscope_stream::record::nal_units(data).iter().any(|n| match codec {
            Codec::H264 => n[0] & 0x1f == 5,
            Codec::H265 => (16..=21).contains(&((n[0] >> 1) & 0x3f)),
        });
        if key && self.current.as_ref().is_some_and(|p| p.started.elapsed() >= PART_MOST) {
            self.finish(None);
        }
        for _ in 0..2 {
            if self.current.is_none() && !self.begin() {
                return;
            }
            let Some(p) = self.current.as_mut() else { return };
            p.rec.push_arrived(data, codec, micros, Some(size), arrived);
            if let Some((why, full)) = p.rec.failed() {
                logln!("the recording stopped: {why}");
                let cut = if full { "disk_full" } else { "failed" };
                self.finish(Some(cut));
                self.dead = true;
                return;
            }
            // A new codec ends a part: a new one, from this frame.
            if !p.rec.ended() {
                break;
            }
            self.finish(None);
        }
        if let Some(p) = self.current.as_ref() {
            self.wants_key.store(p.rec.waiting(), Ordering::Relaxed);
        }
    }

    /// A new part, with what it is written beside it.
    fn begin(&mut self) -> bool {
        self.part += 1;
        let key = format!("{}-{}", self.session, self.part);
        let made = Recorder::create(self.dir.join(format!("{key}.mp4"))).and_then(|r| r.resizing().indexed(self.dir.join(format!("{key}.idx"))));
        for ext in ["mp4", "idx"] {
            private_file(&self.dir.join(format!("{key}.{ext}")));
        }
        let rec = match made {
            Ok(r) => r,
            Err(e) => {
                logln!("can't record this session: {e}");
                self.dead = true;
                return false;
            }
        };
        let meta = json!({
            "key": key,
            "session": self.session,
            "part": self.part,
            "started": crate::access::now(),
            "people": self.people,
            "state": "recording",
        });
        write_meta(&self.dir, &key, &meta);
        self.wants_key.store(true, Ordering::Relaxed);
        self.current = Some(Part { rec, meta, started: Instant::now() });
        true
    }

    /// The part closed and kept to be sent; [cut] says why it ended early.
    fn finish(&mut self, cut: Option<&str>) {
        self.finish_at(cut, None);
    }

    /// As [finish], the last picture held only until [end] (everyone left).
    fn finish_at(&mut self, cut: Option<&str>, end: Option<Instant>) {
        let Some(Part { rec, mut meta, .. }) = self.current.take() else { return };
        let key = meta["key"].as_str().unwrap_or_default().to_owned();
        let failed = rec.failed().map(|(e, _)| e.to_owned());
        let summary = rec.finish_at(end);
        close(&self.dir, &key, &mut meta, summary, cut, failed.as_deref());
        ring();
    }
}

/// Closes [key]'s part after [summary] (or makes it whole from its index
/// when it couldn't be finished), and keeps what it is to be sent.
fn close(dir: &Path, key: &str, meta: &mut Value, summary: Result<periscope_stream::record::Summary, String>, cut: Option<&str>, failed: Option<&str>) {
    let (mp4, idx) = (dir.join(format!("{key}.mp4")), dir.join(format!("{key}.idx")));
    let summary = summary.or_else(|e| {
        if !mp4.exists() {
            return Err(e);
        }
        periscope_stream::record::recover(&mp4, &idx).map_err(|_| e)
    });
    // The index goes only once what the part is has been written (below):
    // a crash in between still leaves what makes it whole.
    meta["ended"] = json!(crate::access::now());
    meta["state"] = json!("done");
    // Ended as its pictures do (not when the recording was let go, up to
    // GONE_FOR after everyone left).
    if let (Ok(sum), Some(started)) = (&summary, meta["started"].as_i64()) {
        meta["ended"] = json!(started + sum.seconds.round() as i64);
    }
    if let Some(c) = cut {
        meta["cut"] = json!(c);
    }
    match summary {
        Ok(s) => {
            meta["seconds"] = json!(s.seconds);
            meta["frames"] = json!(s.frames);
            meta["codec"] = json!(if s.codec == Codec::H265 { "h265" } else { "h264" });
            meta["width"] = json!(s.width);
            meta["height"] = json!(s.height);
            meta["sound"] = json!(s.sound);
            meta["size"] = json!(std::fs::metadata(&mp4).map_or(0, |m| m.len()));
            logln!("recording part {key} kept: {} frames, {:.0} s", s.frames, s.seconds);
        }
        Err(e) => {
            let _ = std::fs::remove_file(&mp4);
            // Nothing recorded at all (nobody was on long enough for a
            // picture): nothing to send. A failure is said to the server.
            if cut.is_none() && failed.is_none() {
                let _ = std::fs::remove_file(dir.join(format!("{key}.json")));
                let _ = std::fs::remove_file(&idx);
                logln!("recording part {key}: nothing to keep ({e})");
                return;
            }
            meta["size"] = json!(0);
            meta["seconds"] = json!(0);
            logln!("recording part {key} couldn't be kept: {e}");
        }
    }
    write_meta(dir, key, meta);
    let _ = std::fs::remove_file(&idx);
}

fn write_meta(dir: &Path, key: &str, meta: &Value) {
    if let Err(e) = crate::os::write_private(&dir.join(format!("{key}.json")), meta.to_string().as_bytes()) {
        logln!("couldn't keep what recording {key} is: {e:#}");
    }
}

/// The spool folder, made so only this user (or the service) reads it: a
/// person's agent keeps it in their home, which others may see into.
fn private_dir(dir: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(dir)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

/// A file in it, readable by this user only (Windows: the folder's own
/// permissions keep it).
fn private_file(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
    }
    #[cfg(not(unix))]
    let _ = path;
}

fn ring() {
    *BELL.0.lock().unwrap() = true;
    BELL.1.notify_all();
}

/// The parts waiting here, oldest first: (key, what it is).
fn waiting(dir: &Path) -> Vec<(String, Value)> {
    let mut out: Vec<(String, Value)> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            let key = name.strip_suffix(".json")?.to_owned();
            let meta: Value = serde_json::from_str(&std::fs::read_to_string(e.path()).ok()?).ok()?;
            Some((key, meta))
        })
        .collect();
    out.sort_by_key(|(_, m)| (m["started"].as_u64().unwrap_or(0), m["part"].as_u64().unwrap_or(0)));
    out
}

/// Parts this program didn't finish (it ended mid-session: the computer
/// restarted, the agent was stopped or crashed): made whole from their
/// index, and said to have been cut short.
pub fn recover_unfinished(dir: &Path) {
    for (key, mut meta) in waiting(dir) {
        if meta["state"] != "recording" {
            continue;
        }
        logln!("recording part {key} wasn't finished: making it whole");
        // Each part on its own: one that can't be made whole (its index
        // spoiled) is said as cut short, and the rest still go.
        let (mp4, idx) = (dir.join(format!("{key}.mp4")), dir.join(format!("{key}.idx")));
        let summary = std::panic::catch_unwind(|| periscope_stream::record::recover(&mp4, &idx)).unwrap_or_else(|_| Err("its index couldn't be read".to_owned()));
        close(dir, &key, &mut meta, summary, Some("restarted"), Some("unfinished"));
    }
}

/// How many times the server may refuse a part (its own answer, in its
/// words) before it's given up: an answer from something in between (a
/// sign-in proxy, a gateway) is never taken for the server's.
const REFUSED_MOST: u32 = 3;

/// What's left free on the spool's disk, whatever waits: past it, the
/// oldest parts go unsent.
const KEEP_FREE: u64 = 1 << 30;

/// Starts sending the parts here to the server, from now until the agent
/// ends: what was left unfinished first made whole.
pub fn start_uploads(e: crate::server::Enrollment) {
    load();
    JOINED.store(true, Ordering::SeqCst);
    let dir = spool();
    let _ = std::thread::Builder::new().name("recordings".into()).spawn(move || {
        // Kept from before this was private: made so now.
        if dir.exists() {
            let _ = private_dir(&dir);
            for f in std::fs::read_dir(&dir).into_iter().flatten().flatten() {
                private_file(&f.path());
            }
        }
        recover_unfinished(&dir);
        let mut backoff = Duration::from_secs(10);
        let mut refused: std::collections::HashMap<String, u32> = std::collections::HashMap::new();
        loop {
            let done = |dir: &Path| -> Vec<(String, Value)> { waiting(dir).into_iter().filter(|(_, m)| m["state"] == "done").collect() };
            trim(&dir, &done(&dir), free_space(&dir));
            let parts = done(&dir);
            let mut wait = Duration::from_secs(300);
            if !parts.is_empty() && !live() {
                for (key, meta) in &parts {
                    if live() {
                        break;
                    }
                    let gone = || {
                        for ext in ["mp4", "json", "idx"] {
                            let _ = std::fs::remove_file(dir.join(format!("{key}.{ext}")));
                        }
                    };
                    let result = match upload(&e, &dir, key, meta) {
                        // Refused: given up only once it's been said a few times.
                        Err(Sent::Never(why)) => {
                            let n = refused.entry(key.clone()).or_default();
                            *n += 1;
                            if *n >= REFUSED_MOST { Err(Sent::Never(why)) } else { Err(Sent::Later(format!("{why}; refused {n} of {REFUSED_MOST} times"))) }
                        }
                        other => other,
                    };
                    match result {
                        Ok(()) => {
                            gone();
                            refused.remove(key);
                            backoff = Duration::from_secs(10);
                        }
                        Err(Sent::Never(why)) => {
                            logln!("recording part {key} can't go to the server ({why}): removed");
                            gone();
                            refused.remove(key);
                        }
                        Err(Sent::Later(why)) => {
                            logln!("recording part {key} didn't go yet ({why}): trying again in {} s", backoff.as_secs());
                            wait = backoff;
                            backoff = (backoff * 2).min(Duration::from_secs(600));
                            break;
                        }
                    }
                }
            }
            let (lock, bell) = &BELL;
            let rung = lock.lock().unwrap();
            let (mut rung, _) = bell.wait_timeout_while(rung, wait, |r| !*r).unwrap();
            *rung = false;
        }
    });
}

/// The most that may wait here: [SPOOL_MOST], and on a disk running out
/// of room, what leaves [KEEP_FREE] free ([waiting] is on it already).
fn most_waiting(waiting: u64, free: Option<u64>) -> u64 {
    free.map_or(SPOOL_MOST, |f| SPOOL_MOST.min((waiting + f).saturating_sub(KEEP_FREE)))
}

/// Past [most_waiting], the oldest parts go unsent. Each is still said to
/// the server (as a recording that was dropped: nothing of it kept), so
/// whoever looks there knows a session went unrecorded.
fn trim(dir: &Path, parts: &[(String, Value)], free: Option<u64>) {
    let mut total: u64 = parts.iter().map(|(_, m)| m["size"].as_u64().unwrap_or(0)).sum();
    let most = most_waiting(total, free);
    for (key, meta) in parts {
        if total <= most {
            break;
        }
        let size = meta["size"].as_u64().unwrap_or(0);
        if size == 0 {
            continue;
        }
        logln!("recording part {key} removed unsent: more is waiting for the server than this computer may keep ({} GB)", most >> 30);
        for ext in ["mp4", "idx"] {
            let _ = std::fs::remove_file(dir.join(format!("{key}.{ext}")));
        }
        let mut dropped = meta.clone();
        dropped["size"] = json!(0);
        dropped["cut"] = json!("dropped");
        write_meta(dir, key, &dropped);
        total = total.saturating_sub(size);
    }
}

/// Room left on the disk [dir] is on, where the system says.
fn free_space(dir: &Path) -> Option<u64> {
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::ffi::OsStrExt as _;
        let path = std::ffi::CString::new(dir.as_os_str().as_bytes()).ok()?;
        // SAFETY: statvfs fills in plain data for a valid path.
        let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
        if unsafe { libc::statvfs(path.as_ptr(), &mut s) } != 0 {
            return None;
        }
        Some(s.f_bavail as u64 * s.f_frsize as u64)
    }
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt as _;
        let w: Vec<u16> = dir.as_os_str().encode_wide().chain(Some(0)).collect();
        let mut free = 0u64;
        // SAFETY: a plain path, and a number filled in.
        unsafe { windows::Win32::Storage::FileSystem::GetDiskFreeSpaceExW(windows::core::PCWSTR(w.as_ptr()), Some(&mut free), None, None) }.ok()?;
        Some(free)
    }
    #[cfg(not(any(target_os = "linux", windows)))]
    {
        let _ = dir;
        None
    }
}

enum Sent {
    /// It may go later (no network, the server busy or restarting, or an
    /// answer that isn't the server's own).
    Later(String),
    /// The server won't take it (too big, not this computer's), in its
    /// own words.
    Never(String),
}

/// Sends part [key] to the server, from wherever the server has got to.
fn upload(e: &crate::server::Enrollment, dir: &Path, key: &str, meta: &Value) -> Result<(), Sent> {
    let auth = format!("Bearer {}.{}", e.device, e.secret);
    let agent = || ureq::Agent::new_with_config(ureq::Agent::config_builder().http_status_as_error(false).timeout_global(Some(Duration::from_secs(120))).build());
    let mut body = meta.clone();
    body["now"] = json!(crate::access::now());
    let answer = |r: Result<ureq::http::Response<ureq::Body>, ureq::Error>| -> Result<(u16, Value), Sent> {
        let mut r = r.map_err(|err| Sent::Later(err.to_string()))?;
        let status = r.status().as_u16();
        let v: Value = r.body_mut().read_json().unwrap_or(Value::Null);
        Ok((status, v))
    };
    let (status, v) = answer(agent().post(&format!("{}/api/agent/recordings", e.url)).header("Authorization", &auth).send_json(&body))?;
    match verdict(status, &v, &[400, 401, 403, 409, 413]) {
        Some(Ok(())) => {}
        Some(Err(why)) => return Err(why),
        None => return Err(Sent::Later(why(&v, status))),
    }
    if v["done"] == true {
        return Ok(());
    }
    let mut at = v["received"].as_u64().unwrap_or(0);
    let size = meta["size"].as_u64().unwrap_or(0);
    use std::io::{Read as _, Seek as _};
    let mut f = std::fs::File::open(dir.join(format!("{key}.mp4"))).map_err(|err| Sent::Never(format!("its file is gone: {err}")))?;
    let mut buf = vec![0u8; PIECE];
    while at < size {
        f.seek(std::io::SeekFrom::Start(at)).map_err(|err| Sent::Later(err.to_string()))?;
        let n = (size - at).min(PIECE as u64) as usize;
        f.read_exact(&mut buf[..n]).map_err(|err| Sent::Never(format!("its file is short: {err}")))?;
        let (status, v) = answer(agent().put(&format!("{}/api/agent/recordings/{key}?at={at}", e.url)).header("Authorization", &auth).header("Content-Type", "application/octet-stream").send(&buf[..n]))?;
        match status {
            200 if v["done"] == true => return Ok(()),
            200 | 409 if v["received"].is_u64() => at = v["received"].as_u64().unwrap_or(at),
            _ => match verdict(status, &v, &[400, 401, 404]) {
                Some(Err(why)) => return Err(why),
                _ => return Err(Sent::Later(why(&v, status))),
            },
        }
        // A session started meanwhile: the rest waits for it to end.
        if live() {
            return Err(Sent::Later("a session started".to_owned()));
        }
    }
    Ok(())
}

/// What the server said, in its words or as its status.
fn why(v: &Value, status: u16) -> String {
    v["error"].as_str().map_or_else(|| format!("the server answered {status}"), str::to_owned)
}

/// An answer: taken (200), refused by the server itself ([never], with its
/// own JSON error: anything else in between, a sign-in proxy's 401 page or
/// a gateway's 400, may pass), or neither (None: try again later).
fn verdict(status: u16, v: &Value, never: &[u16]) -> Option<Result<(), Sent>> {
    match status {
        200 => Some(Ok(())),
        s if never.contains(&s) && v["error"].is_string() => Some(Err(Sent::Never(why(v, s)))),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("periscope-agent-rec-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    const SPS: [u8; 8] = [0x67, 0x64, 0x00, 0x1f, 0xac, 0xd9, 0x40, 0x50];
    const PPS: [u8; 4] = [0x68, 0xeb, 0xe3, 0xcb];

    fn annexb(nals: &[&[u8]]) -> Vec<u8> {
        nals.iter().flat_map(|n| [&[0u8, 0, 0, 1][..], n].concat()).collect()
    }

    fn writer(d: &Path) -> Writer {
        Writer {
            dir: d.to_path_buf(),
            session: "0123456789abcdef".into(),
            part: 0,
            current: None,
            people: vec!["Sam (Chrome on Linux)".into()],
            queued: Arc::default(),
            skipped: Arc::default(),
            wants_key: Arc::new(AtomicBool::new(true)),
            dead: false,
        }
    }

    #[test]
    fn a_session_is_kept_in_parts_with_who_was_in_it() {
        let d = dir("parts");
        let mut w = writer(&d);
        let t = Instant::now();
        w.video(&annexb(&[&[0x41, 1]]), Codec::H264, 0, (640, 480), t);
        assert!(w.wants_key.load(Ordering::Relaxed), "it waits for a keyframe");
        w.video(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 10_000, (640, 480), t);
        assert!(!w.wants_key.load(Ordering::Relaxed));
        w.video(&annexb(&[&[0x41, 2]]), Codec::H264, 43_333, (640, 480), t);
        // A new size goes on in the same part.
        w.video(&annexb(&[&SPS, &PPS, &[0x65, 3]]), Codec::H264, 76_666, (800, 600), t);
        w.people.push("Kim (Periscope for Android)".into());
        if let Some(p) = w.current.as_mut() {
            p.meta["people"] = json!(w.people);
        }
        // H.265 now: a second part, from its keyframe.
        w.video(&annexb(&[&[0x40, 1, 0x0c], &[0x42, 1, 1, 1, 0x60, 0, 0, 0, 0x90, 0, 0, 0, 0, 0, 0x5d], &[0x44, 1, 0xc1], &[0x26, 1, 0xaf]]), Codec::H265, 100_000, (800, 600), t);
        w.video(&annexb(&[&[0x02, 1, 0xd0]]), Codec::H265, 133_333, (800, 600), t);
        w.finish(None);
        let parts = waiting(&d);
        assert_eq!(parts.len(), 2);
        let (k1, m1) = &parts[0];
        assert_eq!(k1, "0123456789abcdef-1");
        assert_eq!((m1["state"].as_str(), m1["frames"].as_u64(), m1["codec"].as_str()), (Some("done"), Some(3), Some("h264")));
        assert_eq!(m1["people"], json!(["Sam (Chrome on Linux)", "Kim (Periscope for Android)"]));
        assert_eq!(m1["size"].as_u64(), Some(std::fs::metadata(d.join(format!("{k1}.mp4"))).unwrap().len()));
        assert!(!d.join(format!("{k1}.idx")).exists());
        assert_eq!((parts[1].1["part"].as_u64(), parts[1].1["codec"].as_str()), (Some(2), Some("h265")));
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn a_part_left_unfinished_is_made_whole_and_said_to_be_cut_short() {
        let d = dir("unfinished");
        let mut w = writer(&d);
        let t = Instant::now();
        w.video(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 0, (640, 480), t);
        for i in 1..10u64 {
            w.video(&annexb(&[&[0x41, i as u8]]), Codec::H264, i * 33_333, (640, 480), t);
        }
        // The program ends here, as with a crash: written out, not finished.
        let p = w.current.take().unwrap();
        drop(p.rec);
        recover_unfinished(&d);
        let parts = waiting(&d);
        assert_eq!(parts.len(), 1);
        assert_eq!((parts[0].1["cut"].as_str(), parts[0].1["state"].as_str()), (Some("restarted"), Some("done")));
        assert!(parts[0].1["frames"].as_u64().unwrap() >= 1);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn nobody_on_long_enough_for_a_picture_leaves_nothing() {
        let d = dir("nothing");
        let mut w = writer(&d);
        w.video(&annexb(&[&[0x41, 1]]), Codec::H264, 0, (640, 480), Instant::now());
        w.finish(None);
        assert!(waiting(&d).is_empty());
        assert_eq!(std::fs::read_dir(&d).unwrap().count(), 0);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn past_the_most_waiting_the_oldest_parts_go_and_the_server_is_told() {
        let d = dir("trim");
        let parts: Vec<(String, Value)> = (1..=3)
            .map(|i| {
                let key = format!("k-{i}");
                let meta = json!({ "key": key, "state": "done", "size": SPOOL_MOST / 2, "seconds": 7200.0, "people": ["Sam"] });
                std::fs::write(d.join(format!("{key}.json")), meta.to_string()).unwrap();
                std::fs::write(d.join(format!("{key}.mp4")), "mp4").unwrap();
                (key, meta)
            })
            .collect();
        trim(&d, &parts, None);
        // The oldest's picture goes; what it was stays, to be said to the
        // server as dropped (nothing of it kept).
        assert!(!d.join("k-1.mp4").exists());
        let told: Value = serde_json::from_str(&std::fs::read_to_string(d.join("k-1.json")).unwrap()).unwrap();
        assert_eq!((told["size"].as_u64(), told["cut"].as_str(), told["people"].clone()), (Some(0), Some("dropped"), json!(["Sam"])));
        assert!(d.join("k-2.mp4").exists() && d.join("k-3.mp4").exists());
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn a_disk_running_out_of_room_keeps_less_waiting() {
        // Plenty of room: the most there is.
        assert_eq!(most_waiting(0, Some(500 << 30)), SPOOL_MOST);
        assert_eq!(most_waiting(0, None), SPOOL_MOST);
        // 3 GB waiting and 1.5 GB free: what leaves 1 GB free, 3.5 GB.
        assert_eq!(most_waiting(3 << 30, Some(3 << 29)), 7 << 29);
        // Nothing free at all: nothing past what keeps it free.
        assert_eq!(most_waiting(1 << 29, Some(0)), 0);
        assert!(free_space(&std::env::temp_dir()).is_some_and(|f| f > 0) || cfg!(not(any(target_os = "linux", windows))));
    }

    #[test]
    fn only_the_servers_own_refusal_gives_a_part_up() {
        let theirs = json!({ "error": "That isn't this computer's recording." });
        assert!(matches!(verdict(409, &theirs, &[409]), Some(Err(Sent::Never(_)))));
        // A sign-in proxy's page, or a gateway's: not the server's words.
        assert!(verdict(401, &Value::Null, &[401]).is_none());
        assert!(verdict(400, &json!({ "message": "Bad Gateway" }), &[400]).is_none());
        // Busy (still arriving), or broken: later.
        assert!(verdict(429, &json!({ "error": "wait" }), &[400]).is_none());
        assert!(matches!(verdict(200, &Value::Null, &[]), Some(Ok(()))));
    }

    #[test]
    fn a_session_ending_as_the_next_starts_still_holds_the_uploads() {
        // Two writers at once (one finishing, one started): uploads wait
        // until both are done.
        let d = dir("live");
        let (tx1, rx1) = channel();
        let (tx2, rx2) = channel();
        LIVE.fetch_add(2, Ordering::SeqCst);
        let first = std::thread::spawn({
            let w = writer(&d);
            move || w.run(rx1)
        });
        let _ = tx1.send(Msg::End(None));
        first.join().unwrap();
        assert!(live(), "the second still counts");
        let second = std::thread::spawn({
            let w = writer(&d);
            move || w.run(rx2)
        });
        drop(tx2);
        second.join().unwrap();
        let _ = std::fs::remove_dir_all(&d);
    }

    #[cfg(unix)]
    #[test]
    fn the_spool_is_this_users_alone() {
        use std::os::unix::fs::PermissionsExt as _;
        let d = dir("private").join("recordings");
        private_dir(&d).unwrap();
        let mut w = writer(&d);
        w.video(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 0, (640, 480), Instant::now());
        let mode = |p: &Path| std::fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(&d), 0o700);
        for f in std::fs::read_dir(&d).unwrap().flatten() {
            assert_eq!(mode(&f.path()), 0o600, "{}", f.path().display());
        }
        w.finish(None);
        let _ = std::fs::remove_dir_all(d.parent().unwrap());
    }

    #[test]
    fn a_crash_as_a_part_closes_still_leaves_it_whole() {
        // What it is is written before its index goes: the index is still
        // there once the description says done.
        let d = dir("close-order");
        let mut w = writer(&d);
        let t = Instant::now();
        w.video(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 0, (640, 480), t);
        w.video(&annexb(&[&[0x41, 2]]), Codec::H264, 33_333, (640, 480), t);
        let p = w.current.take().unwrap();
        let key = p.meta["key"].as_str().unwrap().to_owned();
        drop(p.rec);
        // A spoiled index (as from a disk that lost its last write): the
        // part is said cut short and the uploader goes on.
        let idx = d.join(format!("{key}.idx"));
        let mut bytes = std::fs::read(&idx).unwrap();
        bytes.extend_from_slice(&[b'V', 1, 0, 0, 0, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xf0]);
        std::fs::write(&idx, bytes).unwrap();
        recover_unfinished(&d);
        let parts = waiting(&d);
        assert_eq!(parts.len(), 1);
        assert_eq!(parts[0].1["state"], "done");
        assert!(!idx.exists());
        let _ = std::fs::remove_dir_all(&d);
    }
}
