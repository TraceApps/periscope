//! The agent's log, kept small enough to read whole: a file per session
//! (from a viewer's first offer until [GRACE] after the last one has gone,
//! so a try and its retries are one session) and one per run of the agent
//! for what happens between sessions. Each is at most [MOST] bytes: past
//! that, its start (how it began) and its newest lines are kept, with a
//! line saying how many were dropped between them. A line said again
//! straight after itself is counted, not written again. The newest
//! [KEPT_SESSIONS] sessions and [KEPT_RUNS] runs are kept, at most
//! [KEPT_BYTES] altogether; the server and the settings page list them
//! ([list]) and fetch one at a time ([read]).
//!
//! Every line goes through [logln!]: to the log, and to the terminal or the
//! journal as well, except where the output is itself a file (the installed
//! Windows agent, see crate::service::log_to_file). A process that keeps no
//! log (a help session, a command) only prints.

use std::collections::VecDeque;
use std::fs::File;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{Value, json};

/// One log at most: about 75,000 words of a language model's reading, so a
/// whole session can be handed to one with room to spare.
pub const MOST: usize = 256 << 10;

/// How much of a log's start is kept when it fills: how the session began.
const HEAD: usize = 64 << 10;

/// Room kept for the line that says how many were dropped.
const MARKER_ROOM: usize = 160;

const KEPT_SESSIONS: usize = 20;
const KEPT_RUNS: usize = 10;
const KEPT_BYTES: u64 = 5 << 20;

/// How long after the last viewer has gone a session stays open, so a
/// viewer coming back (or trying again) is the same session.
const GRACE: Duration = Duration::from_secs(30);

/// Lines from before the log is started (an update check), kept for it.
const EARLY: usize = 200;

/// A line for the log (and the terminal or journal): `logln!("…{x}")`, as
/// with `eprintln!`.
macro_rules! logln {
    ($($arg:tt)*) => {
        $crate::logs::line(&format!($($arg)*))
    };
}

static STORE: Mutex<Option<Store>> = Mutex::new(None);
static EARLY_LINES: Mutex<Vec<(SystemTime, String)>> = Mutex::new(Vec::new());
/// Viewers joining or watching now, said by the stream's loop.
static VIEWERS: AtomicUsize = AtomicUsize::new(0);
/// The output is a file already (the installed Windows agent's): lines
/// aren't printed as well, or they'd be kept twice.
static OUTPUT_IS_FILE: AtomicBool = AtomicBool::new(false);

thread_local! {
    /// Whose offer this thread is answering ([for_offer]): its lines say so.
    static OFFER: std::cell::RefCell<Option<String>> = const { std::cell::RefCell::new(None) };
}

/// [f], answering [by]'s offer (named [named], "Sam, offer 12"): it goes
/// to a session that names [by] (one is opened, if the one it came in
/// ended while it waited its turn), and each of its lines starts with
/// [named], so offers answered at once never read as one.
pub fn for_offer<T>(by: &str, named: &str, f: impl FnOnce() -> T) -> T {
    // The process-wide store is one test's alone (see its tests).
    if !cfg!(test) {
        session_starts();
        viewer_named(by);
    }
    struct Done;
    impl Drop for Done {
        fn drop(&mut self) {
            OFFER.with(|o| o.borrow_mut().take());
        }
    }
    OFFER.with(|o| *o.borrow_mut() = Some(named.to_owned()));
    let _done = Done;
    f()
}

/// [text] as a line of the offer this thread is answering, if it is one.
fn offer_line(text: &str) -> Option<String> {
    OFFER.with(|o| o.borrow().as_ref().map(|n| format!("{n}: {text}")))
}

/// A line: to the log when there is one, and printed.
pub fn line(text: &str) {
    let named = offer_line(text);
    let text = named.as_deref().unwrap_or(text);
    // A help session's own log, for its report (crate::session_report).
    crate::session_report::log_line(text);
    let now = SystemTime::now();
    let mut store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    match store.as_mut() {
        Some(s) => {
            s.note(text, now);
            if !OUTPUT_IS_FILE.load(Ordering::Relaxed) {
                eprintln!("{text}");
            }
        }
        None => {
            // Periscope Help's window: its output is this session's log
            // file, which session_report writes (stamped) already.
            if !(OUTPUT_IS_FILE.load(Ordering::Relaxed) && crate::session_report::on()) {
                eprintln!("{text}");
            }
            let mut early = EARLY_LINES.lock().unwrap_or_else(|e| e.into_inner());
            if early.len() < EARLY {
                early.push((now, text.to_owned()));
            }
        }
    }
}

/// This process's output goes to a file of its own (the installed Windows
/// agent's, and Periscope Help's session log).
pub fn output_is_file() {
    OUTPUT_IS_FILE.store(true, Ordering::Relaxed);
}

/// For a line that can come with every frame or every input (a failure
/// that goes on): Some with how many were let go since the last, at most
/// once each [every] for each [key]; None to let this one go.
pub fn now_and_then(key: &'static str, every: Duration) -> Option<u64> {
    static LAST: Mutex<Vec<(&'static str, Instant, u64)>> = Mutex::new(Vec::new());
    let mut last = LAST.lock().unwrap_or_else(|e| e.into_inner());
    match last.iter_mut().find(|(k, _, _)| *k == key) {
        Some((_, when, skipped)) if when.elapsed() < every => {
            *skipped += 1;
            None
        }
        Some((_, when, skipped)) => {
            *when = Instant::now();
            Some(std::mem::take(skipped))
        }
        None => {
            last.push((key, Instant::now(), 0));
            Some(0)
        }
    }
}

/// " (and 12 more since)" for [now_and_then]'s count, or nothing.
pub fn more(skipped: u64) -> String {
    if skipped == 0 { String::new() } else { format!(" (and {skipped} more since)") }
}

/// Starts keeping the log, for an agent that serves (not a help session):
/// a new run's log, with the lines from before it.
pub fn start() {
    start_in(dir());
}

fn start_in(dir: PathBuf) {
    // Read before the log's lock is taken: reading it the first time can
    // log a line.
    let detailed = crate::diagnostics::on();
    if let Err(e) = make_dir(&dir) {
        eprintln!("no log kept: couldn't make {}: {e}", dir.display());
        return;
    }
    {
        let mut store = STORE.lock().unwrap_or_else(|e| e.into_inner());
        if store.is_some() {
            return;
        }
        let now = SystemTime::now();
        let offset = utc_offset(now);
        let mut run = Log::open(&dir, "agent", now, offset, detailed);
        for (at, text) in std::mem::take(&mut *EARLY_LINES.lock().unwrap_or_else(|e| e.into_inner())) {
            run.note(&text, at, offset);
        }
        prune(&dir, &[&run.id]);
        *store = Some(Store {
            dir,
            run,
            session: None,
            quiet_since: None,
            offset,
            offset_at: Instant::now(),
        });
    }
    let _ = std::thread::Builder::new().name("log".into()).spawn(|| {
        loop {
            std::thread::sleep(Duration::from_secs(1));
            tick();
        }
    });
    // A panic is written down before the process goes (the log's lock is
    // only tried: the panic may be the log's own, with it held).
    let before = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if let Ok(mut store) = STORE.try_lock()
            && let Some(s) = store.as_mut()
        {
            s.note(&format!("panicked: {info}"), SystemTime::now());
            // Written here and now (put's lock may be the one held).
            for w in s.close() {
                w.put();
            }
        }
        before(info);
        // Looked after (a service): ended, to be started again. A thread
        // gone leaves a program that looks alive and does nothing (never
        // back at its server, or a black picture), and whatever looks
        // after it only starts again one that has ended.
        if looked_after() {
            std::process::exit(PANICKED);
        }
    }));
}

/// What the process ends with after a panic: a failure, so systemd
/// (Restart=on-failure) and the Windows service start it again.
const PANICKED: i32 = 101;

/// Whether something starts this program again when it ends with a
/// failure: systemd (which names every start of a unit) or the Windows
/// service. Run by hand outside systemd's care, it's left for whoever is
/// watching (a terminal in a desktop session systemd started has the name
/// too: there it ends as well, which says more than a program that stays
/// and does nothing).
fn looked_after() -> bool {
    // Never in this program's own tests, where a failed one must be told.
    if cfg!(test) {
        return false;
    }
    #[cfg(windows)]
    {
        crate::win::paths::service_mode()
    }
    #[cfg(not(windows))]
    {
        std::env::var_os("INVOCATION_ID").is_some()
    }
}

/// A session starts (a viewer's offer, or the server saying one is
/// coming), unless one is open.
pub fn session_starts() {
    let detailed = crate::diagnostics::on();
    let mut store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(s) = store.as_mut() {
        s.open_session(detailed);
    }
}

/// Viewers joining or watching now; with none for [GRACE], the session ends.
pub fn viewers(count: usize) {
    VIEWERS.store(count, Ordering::Relaxed);
}

/// Who the session is with, for the list.
pub fn viewer_named(name: &str) {
    let mut store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(log) = store.as_mut().and_then(|s| s.session.as_mut())
        && !log.viewers.iter().any(|v| v == name)
        && log.viewers.len() < 8
    {
        log.viewers.push(name.to_owned());
        log.meta_dirty = true;
    }
}

/// Ends the process, with the logs ended and written down first.
pub fn exit(code: i32) -> ! {
    let writes = STORE.lock().unwrap_or_else(|e| e.into_inner()).as_mut().map(Store::close).unwrap_or_default();
    put(writes);
    std::process::exit(code)
}

/// The logs kept, newest first: id, kind ("session", "agent", or "output"
/// for the installed Windows agent's own output), start and end (seconds
/// since 1970; no end while it's being written), who, bytes, lines and how
/// many were dropped.
pub fn list() -> Vec<Value> {
    let store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    let Some(s) = store.as_ref() else { return Vec::new() };
    let live: Vec<&Log> = std::iter::once(&s.run).chain(s.session.as_ref()).collect();
    let mut all: Vec<Value> = live.iter().map(|l| l.meta()).collect();
    for (id, _) in files(&s.dir) {
        if live.iter().any(|l| l.id == id) {
            continue;
        }
        let file = s.dir.join(format!("{id}.log"));
        let when = modified(&file);
        let mut meta = std::fs::read(s.dir.join(format!("{id}.json")))
            .ok()
            .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
            .filter(|m| m["id"] == id.as_str())
            .unwrap_or_else(|| json!({ "id": id, "kind": kind_of(&id), "started": when, "viewers": [], "bytes": size(&file) }));
        // Not this process's: ended, if only when it was last written (the
        // agent stopped, updated or crashed while it was open).
        if meta["ended"].is_null() {
            meta["ended"] = json!(when);
        }
        all.push(meta);
    }
    // Newest first, and the session being written before the run's log it
    // interrupts.
    all.sort_by_key(|m| std::cmp::Reverse(m["started"].as_u64().unwrap_or(0)));
    all.sort_by_key(|m| !(m["ended"].is_null() && m["kind"] == "session"));
    drop(store);
    if let Some((text, when)) = crate::service::output() {
        all.push(json!({ "id": "output", "kind": "output", "started": when, "ended": when, "viewers": [], "bytes": text.len() }));
    }
    all
}

/// One log, by its id from [list]; None when there's no such log.
pub fn read(id: &str) -> Option<String> {
    if id == "output" {
        return crate::service::output().map(|(text, _)| cap(&text).into_owned());
    }
    if !valid_id(id) {
        return None;
    }
    let store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    let s = store.as_ref()?;
    if let Some(log) = std::iter::once(&s.run).chain(s.session.as_ref()).find(|l| l.id == id) {
        return Some(log.render());
    }
    let bytes = std::fs::read(s.dir.join(format!("{id}.log"))).ok()?;
    Some(cap(&String::from_utf8_lossy(&bytes)).into_owned())
}

/// The log an older server asks for (it asks for "the log", not one of
/// them): the session being written, or else the newest one, or else
/// this run's.
pub fn newest() -> String {
    let id = list()
        .into_iter()
        .find(|m| m["kind"] == "session")
        .and_then(|m| m["id"].as_str().map(str::to_owned));
    let store = STORE.lock().unwrap_or_else(|e| e.into_inner());
    let Some(run) = store.as_ref().map(|s| s.run.id.clone()) else {
        return "No log is kept for this agent (it isn't running as a service).\n".to_owned();
    };
    drop(store);
    read(id.as_deref().unwrap_or(&run)).unwrap_or_default()
}

/// [text] cut to [MOST] bytes, its start and end kept (a log written by an
/// older agent, or the Windows output file).
pub fn cap(text: &str) -> std::borrow::Cow<'_, str> {
    if text.len() <= MOST {
        return text.into();
    }
    let head = floor(text, HEAD);
    let head = &text[..text[..head].rfind('\n').map_or(head, |i| i + 1)];
    let room = MOST - head.len() - MARKER_ROOM;
    let start = ceil(text, text.len() - room);
    let tail = &text[text[start..].find('\n').map_or(start, |i| start + i + 1)..];
    let dropped = text[head.len()..text.len() - tail.len()].lines().count();
    format!("{head}{}{tail}", marker(dropped as u64)).into()
}

fn marker(dropped: u64) -> String {
    format!("... {dropped} line{} dropped here, to keep this log under {} KB ...\n", if dropped == 1 { "" } else { "s" }, MOST >> 10)
}

fn floor(text: &str, i: usize) -> usize {
    (0..=i.min(text.len())).rev().find(|i| text.is_char_boundary(*i)).unwrap_or(0)
}

fn ceil(text: &str, i: usize) -> usize {
    (i..=text.len()).find(|i| text.is_char_boundary(*i)).unwrap_or(text.len())
}

struct Store {
    dir: PathBuf,
    /// This run's log: what happens outside sessions.
    run: Log,
    session: Option<Log>,
    /// Since when the open session has had no viewers.
    quiet_since: Option<Instant>,
    /// Seconds local time is ahead of UTC, checked each minute.
    offset: i64,
    offset_at: Instant,
}

impl Store {
    fn note(&mut self, text: &str, at: SystemTime) {
        if self.offset_at.elapsed() > Duration::from_secs(60) {
            self.offset = utc_offset(at);
            self.offset_at = Instant::now();
        }
        let offset = self.offset;
        self.session.as_mut().unwrap_or(&mut self.run).note(text, at, offset);
    }

    fn open_session(&mut self, detailed: bool) {
        self.quiet_since = Some(Instant::now());
        if self.session.is_some() {
            return;
        }
        let log = Log::open(&self.dir, "session", SystemTime::now(), self.offset, detailed);
        self.run.note(&format!("(a session starts: its log is {})", log.id), SystemTime::now(), self.offset);
        prune(&self.dir, &[&self.run.id, &log.id]);
        self.session = Some(log);
    }

    /// The session's log ends; what's left to write down is returned. A
    /// session nobody was let into (an offer turned away, a page left
    /// before signing in) isn't kept as one: its lines go to the run's log,
    /// so tries like that can't push real sessions out of those kept.
    fn end_session(&mut self) -> Vec<Write> {
        let Some(mut log) = self.session.take() else { return Vec::new() };
        self.quiet_since = None;
        let now = SystemTime::now();
        if log.viewers.is_empty() {
            log.settle();
            self.run.note(&format!("(a try nobody was let in on, from {}:)", &log.id), now, self.offset);
            let text = log.render();
            for line in text.lines().skip(1) {
                self.run.push(format!("{line}\n"));
            }
            self.run.repeat = None;
            log.file = None;
            let _ = std::fs::remove_file(&log.path);
            let _ = std::fs::remove_file(log.path.with_extension("json"));
            return Vec::new();
        }
        log.note("(the session ends)", now, self.offset);
        log.ended = Some(seconds(now));
        log.meta_dirty = true;
        self.run.note(&format!("(the session ends: {}, {} lines)", log.id, log.lines), now, self.offset);
        log.flush(true)
    }

    /// Every log ended and what's left to write down (the process is going).
    fn close(&mut self) -> Vec<Write> {
        let now = seconds(SystemTime::now());
        let mut writes = Vec::new();
        for log in std::iter::once(&mut self.run).chain(self.session.as_mut()) {
            log.ended = Some(now);
            log.meta_dirty = true;
            writes.extend(log.flush(true));
        }
        writes
    }
}

fn tick() {
    let detailed = crate::diagnostics::on();
    let mut writes = Vec::new();
    {
        let mut store = STORE.lock().unwrap_or_else(|e| e.into_inner());
        let Some(s) = store.as_mut() else { return };
        if s.session.is_some() {
            if VIEWERS.load(Ordering::Relaxed) > 0 {
                s.quiet_since = None;
            } else if s.quiet_since.get_or_insert_with(Instant::now).elapsed() >= GRACE {
                writes.extend(s.end_session());
            }
        }
        for log in std::iter::once(&mut s.run).chain(s.session.as_mut()) {
            if detailed && !log.detailed {
                log.detailed = true;
                log.meta_dirty = true;
            }
            writes.extend(log.flush(false));
        }
    }
    put(writes);
}

/// A line said again, counted until a different one comes.
struct Repeat {
    text: String,
    more: u64,
    /// When it was last said.
    last: String,
    /// When the count was last written down.
    since: Instant,
}

struct Log {
    id: String,
    kind: &'static str,
    path: PathBuf,
    started: u64,
    ended: Option<u64>,
    viewers: Vec<String>,
    /// The start, kept whatever comes after.
    head: String,
    head_full: bool,
    /// The newest lines, the oldest dropped past [MOST].
    tail: VecDeque<String>,
    tail_len: usize,
    dropped: u64,
    lines: u64,
    /// Appended to until the first line is dropped; after that the file is
    /// written whole now and then ([dirty]).
    file: Option<File>,
    dirty: bool,
    written: Instant,
    meta_dirty: bool,
    meta_written: Instant,
    repeat: Option<Repeat>,
    /// The day (since 1970, local) of the last line, for a line with the
    /// date when it changes.
    day: i64,
    detailed: bool,
}

impl Log {
    fn open(dir: &Path, kind: &'static str, now: SystemTime, offset: i64, detailed: bool) -> Self {
        let (day, time) = local(now, offset);
        let (y, m, d) = civil(day);
        let base = format!("{y:04}-{m:02}-{d:02}-{}-{kind}", time.replace(':', "").split('.').next().unwrap_or(""));
        let mut id = base.clone();
        let mut n = 2;
        while dir.join(format!("{id}.log")).exists() {
            id = format!("{base}-{n}");
            n += 1;
        }
        let path = dir.join(format!("{id}.log"));
        let file = File::create(&path).inspect_err(|e| eprintln!("couldn't start the log {}: {e}", path.display())).ok();
        let mut log = Log {
            id,
            kind,
            path,
            started: seconds(now),
            ended: None,
            viewers: Vec::new(),
            head: String::new(),
            head_full: false,
            tail: VecDeque::new(),
            tail_len: 0,
            dropped: 0,
            lines: 0,
            dirty: file.is_none(),
            file,
            written: Instant::now(),
            meta_dirty: true,
            meta_written: Instant::now(),
            repeat: None,
            day,
            detailed,
        };
        let zone = format!("UTC{}{:02}:{:02}", if offset < 0 { '-' } else { '+' }, offset.abs() / 3600, offset.abs() % 3600 / 60);
        log.push(format!(
            "Periscope Agent {}, {} log, started {y:04}-{m:02}-{d:02} {} ({zone}); detailed logging {}\n",
            env!("CARGO_PKG_VERSION"),
            if kind == "session" { "session" } else { "agent" },
            &time[..8],
            if log.detailed { "on" } else { "off" },
        ));
        log
    }

    fn note(&mut self, text: &str, at: SystemTime, offset: i64) {
        let (day, time) = local(at, offset);
        if let Some(r) = self.repeat.as_mut()
            && r.text == text
        {
            r.more += 1;
            r.last = time;
            return;
        }
        self.settle();
        if day != self.day {
            self.day = day;
            let (y, m, d) = civil(day);
            self.push(format!("--- {y:04}-{m:02}-{d:02} ---\n"));
        }
        let mut line = String::with_capacity(text.len() + 14);
        for part in text.lines() {
            line.push_str(&time);
            line.push(' ');
            line.push_str(part);
            line.push('\n');
        }
        if line.is_empty() {
            line = format!("{time}\n");
        }
        self.push(line);
        self.repeat = Some(Repeat {
            text: text.to_owned(),
            more: 0,
            last: String::new(),
            since: Instant::now(),
        });
    }

    /// The count of a repeated line written down.
    fn settle(&mut self) {
        let Some(r) = self.repeat.as_mut() else { return };
        r.since = Instant::now();
        if r.more == 0 {
            return;
        }
        let line = format!("{} (the line before, {} more time{})\n", r.last, r.more, if r.more == 1 { "" } else { "s" });
        r.more = 0;
        self.push(line);
    }

    fn push(&mut self, line: String) {
        self.lines += 1;
        self.meta_dirty = true;
        if !self.head_full {
            if self.head.len() + line.len() <= HEAD {
                self.head.push_str(&line);
                self.append(&line);
                return;
            }
            self.head_full = true;
        }
        let room = MOST - self.head.len() - MARKER_ROOM;
        self.tail_len += line.len();
        self.tail.push_back(line);
        while self.tail_len > room
            && let Some(gone) = self.tail.pop_front()
        {
            self.tail_len -= gone.len();
            self.dropped += 1;
        }
        if self.dropped == 0 {
            let line = self.tail.back().cloned().unwrap_or_default();
            self.append(&line);
        } else {
            self.file = None;
            self.dirty = true;
        }
    }

    fn append(&mut self, line: &str) {
        if let Some(f) = self.file.as_mut()
            && f.write_all(line.as_bytes()).is_err()
        {
            self.file = None;
        }
        if self.file.is_none() {
            self.dirty = true;
        }
    }

    fn render(&self) -> String {
        let mut text = String::with_capacity(self.head.len() + self.tail_len + MARKER_ROOM);
        text.push_str(&self.head);
        if self.dropped > 0 {
            text.push_str(&marker(self.dropped));
        }
        for line in &self.tail {
            text.push_str(line);
        }
        if let Some(r) = &self.repeat
            && r.more > 0
        {
            text.push_str(&format!("{} (the line before, {} more time{})\n", r.last, r.more, if r.more == 1 { "" } else { "s" }));
        }
        text
    }

    fn meta(&self) -> Value {
        json!({
            "id": self.id,
            "kind": self.kind,
            "started": self.started,
            "ended": self.ended,
            "viewers": self.viewers,
            "bytes": self.head.len() + self.tail_len,
            "lines": self.lines,
            "dropped": self.dropped,
            "detailed": self.detailed,
            "version": env!("CARGO_PKG_VERSION"),
        })
    }

    /// What's waiting to be written down: at once with [now], otherwise a
    /// filled log every 10 s and its details every 2 s. Written by [put],
    /// after the log's lock is let go (a filled log is 256 KB).
    fn flush(&mut self, now: bool) -> Vec<Write> {
        let mut writes = Vec::new();
        if self.repeat.as_ref().is_some_and(|r| r.more > 0 && (now || r.since.elapsed() > Duration::from_secs(60))) {
            self.settle();
        }
        if self.dirty && (now || self.written.elapsed() >= Duration::from_secs(10)) {
            writes.push(Write::new(self.path.clone(), self.render(), true));
            self.dirty = false;
            self.written = Instant::now();
        }
        if self.meta_dirty && (now || self.meta_written.elapsed() >= Duration::from_secs(2)) {
            writes.push(Write::new(self.path.with_extension("json"), self.meta().to_string(), false));
            self.meta_dirty = false;
            self.meta_written = Instant::now();
        }
        writes
    }
}

/// A file to write, taken while the log's lock is held and written after
/// it's let go; numbered, so an older copy never lands over a newer one.
struct Write {
    path: PathBuf,
    text: String,
    /// Through a file beside it, renamed over (a whole log, never seen half
    /// written).
    whole: bool,
    seq: u64,
}

impl Write {
    fn new(path: PathBuf, text: String, whole: bool) -> Self {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        Write { path, text, whole, seq: SEQ.fetch_add(1, Ordering::Relaxed) }
    }

    fn put(self) {
        if self.whole {
            let tmp = self.path.with_extension("log.tmp");
            if std::fs::write(&tmp, &self.text).and_then(|()| std::fs::rename(&tmp, &self.path)).is_err() {
                let _ = std::fs::remove_file(&tmp);
            }
        } else {
            let _ = std::fs::write(&self.path, &self.text);
        }
    }
}

/// Writes [writes] down, each file's newest copy only.
fn put(writes: Vec<Write>) {
    static WRITTEN: Mutex<Vec<(PathBuf, u64)>> = Mutex::new(Vec::new());
    if writes.is_empty() {
        return;
    }
    let mut written = WRITTEN.lock().unwrap_or_else(|e| e.into_inner());
    for w in writes {
        match written.iter_mut().find(|(p, _)| *p == w.path) {
            Some((_, seq)) if *seq > w.seq => continue,
            Some((_, seq)) => *seq = w.seq,
            None => {
                if written.len() > 64 {
                    written.remove(0);
                }
                written.push((w.path.clone(), w.seq));
            }
        }
        w.put();
    }
}

/// Where the logs are: beside the Windows agent's output file, in the
/// system service's data on Linux, or the person's state folder.
pub fn dir() -> PathBuf {
    if let Some(dir) = std::env::var_os("PERISCOPE_AGENT_DIR") {
        return PathBuf::from(dir).join("logs");
    }
    #[cfg(windows)]
    {
        let file = crate::win::paths::log_file();
        file.parent().map(|p| p.join("logs")).unwrap_or_else(|| PathBuf::from("logs"))
    }
    #[cfg(not(windows))]
    {
        #[cfg(target_os = "linux")]
        if crate::hostd::system_mode() {
            return Path::new(crate::hostd::DATA).join("logs");
        }
        let base = std::env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| crate::os::home().join(".local/state"));
        base.join("periscope-agent").join("logs")
    }
}

/// The folder, readable by this user only (logs name people and addresses).
fn make_dir(dir: &Path) -> std::io::Result<()> {
    let mut builder = std::fs::DirBuilder::new();
    builder.recursive(true);
    #[cfg(unix)]
    std::os::unix::fs::DirBuilderExt::mode(&mut builder, 0o700);
    builder.create(dir)
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
}

fn kind_of(id: &str) -> &'static str {
    if id.contains("-session") { "session" } else { "agent" }
}

/// The logs in [dir]: their ids and when each was last written.
fn files(dir: &Path) -> Vec<(String, u64)> {
    let Ok(entries) = std::fs::read_dir(dir) else { return Vec::new() };
    entries
        .filter_map(Result::ok)
        .filter_map(|e| {
            let name = e.file_name().into_string().ok()?;
            let id = name.strip_suffix(".log")?.to_owned();
            valid_id(&id).then(|| (id, modified(&e.path())))
        })
        .collect()
}

fn modified(path: &Path) -> u64 {
    std::fs::metadata(path).and_then(|m| m.modified()).map(seconds).unwrap_or(0)
}

fn size(path: &Path) -> u64 {
    std::fs::metadata(path).map(|m| m.len()).unwrap_or(0)
}

/// The newest [KEPT_SESSIONS] sessions and [KEPT_RUNS] runs kept, and no
/// more than [KEPT_BYTES] of them; the [live] ones always.
fn prune(dir: &Path, live: &[&str]) {
    let mut logs = files(dir);
    logs.sort_by_key(|(id, when)| (std::cmp::Reverse(*when), std::cmp::Reverse(id.clone())));
    let (mut sessions, mut runs, mut bytes) = (0, 0, 0u64);
    for (id, _) in logs {
        if live.contains(&id.as_str()) {
            bytes += MOST as u64;
            continue;
        }
        let file = dir.join(format!("{id}.log"));
        let count = if kind_of(&id) == "session" { &mut sessions } else { &mut runs };
        *count += 1;
        bytes += size(&file);
        let most = if kind_of(&id) == "session" { KEPT_SESSIONS } else { KEPT_RUNS };
        if *count > most || bytes > KEPT_BYTES {
            let _ = std::fs::remove_file(&file);
            let _ = std::fs::remove_file(dir.join(format!("{id}.json")));
            let _ = std::fs::remove_file(dir.join(format!("{id}.log.tmp")));
        }
    }
}

fn seconds(t: SystemTime) -> u64 {
    t.duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// The local day (since 1970) and time ("07:26:04.123") of [t].
fn local(t: SystemTime, offset: i64) -> (i64, String) {
    let since = t.duration_since(UNIX_EPOCH).unwrap_or_default();
    let secs = since.as_secs() as i64 + offset;
    let (day, of_day) = (secs.div_euclid(86_400), secs.rem_euclid(86_400));
    (day, format!("{:02}:{:02}:{:02}.{:03}", of_day / 3600, of_day % 3600 / 60, of_day % 60, since.subsec_millis()))
}

/// The date of a day since 1970 (Howard Hinnant's civil_from_days).
fn civil(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(m <= 2), m, d)
}

/// Seconds local time is ahead of UTC at [t].
#[cfg(target_os = "linux")]
pub(crate) fn utc_offset(t: SystemTime) -> i64 {
    let at = seconds(t) as libc::time_t;
    // SAFETY: localtime_r only writes the tm given.
    unsafe {
        let mut tm: libc::tm = std::mem::zeroed();
        if libc::localtime_r(&at, &mut tm).is_null() { 0 } else { tm.tm_gmtoff as i64 }
    }
}

#[cfg(windows)]
pub(crate) fn utc_offset(_t: SystemTime) -> i64 {
    use windows::Win32::System::SystemInformation::{GetLocalTime, GetSystemTime};
    // SAFETY: both only return the time.
    let (here, utc) = unsafe { (GetLocalTime(), GetSystemTime()) };
    let secs = |s: windows::Win32::Foundation::SYSTEMTIME| {
        days(i64::from(s.wYear), u32::from(s.wMonth), u32::from(s.wDay)) * 86_400
            + i64::from(s.wHour) * 3600
            + i64::from(s.wMinute) * 60
            + i64::from(s.wSecond)
    };
    // To the minute: the two are read a moment apart.
    ((secs(here) - secs(utc)) as f64 / 60.0).round() as i64 * 60
}

#[cfg(not(any(target_os = "linux", windows)))]
pub(crate) fn utc_offset(_t: SystemTime) -> i64 {
    0
}

/// Days since 1970 of a date (Howard Hinnant's days_from_civil).
#[cfg_attr(not(any(windows, test)), allow(dead_code))]
fn days(y: i64, m: u32, d: u32) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let mp = i64::from((m + 9) % 12);
    let doy = (153 * mp + 2) / 5 + i64::from(d) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

#[cfg(test)]
mod tests {

    #[test]
    fn an_offers_lines_say_whose_offer_they_are() {
        assert_eq!(offer_line("checking the network"), None);
        let inside = for_offer("Sam Rivera", "Sam Rivera, offer 12", || offer_line("checking the network"));
        assert_eq!(inside.as_deref(), Some("Sam Rivera, offer 12: checking the network"));
        // Another thread answering another offer at once says its own.
        let other = std::thread::spawn(|| for_offer("Ann", "Ann, offer 13", || offer_line("x"))).join().unwrap();
        assert_eq!(other.as_deref(), Some("Ann, offer 13: x"));
        // And after, or after a panic in one, nothing.
        assert_eq!(offer_line("after"), None);
        let _ = std::panic::catch_unwind(|| for_offer("Sam", "Sam, offer 14", || panic!("broke")));
        assert_eq!(offer_line("after a panic"), None);
    }
    use super::*;

    fn temp(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("periscope-agent-logs-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn at(secs: u64) -> SystemTime {
        UNIX_EPOCH + Duration::from_secs(secs)
    }

    #[test]
    fn dates_and_times_are_local() {
        assert_eq!(civil(0), (1970, 1, 1));
        assert_eq!(civil(days(2026, 10, 4)), (2026, 10, 4));
        assert_eq!(civil(days(2024, 2, 29)), (2024, 2, 29));
        assert_eq!(days(2000, 3, 1) - days(2000, 2, 28), 2);
        // 2026-10-04 11:26:04 UTC is 07:26:04 at UTC-4.
        let t = at(days(2026, 10, 4) as u64 * 86_400 + 11 * 3600 + 26 * 60 + 4);
        let (day, time) = local(t, -4 * 3600);
        assert_eq!(civil(day), (2026, 10, 4));
        assert_eq!(time, "07:26:04.000");
        // Just after midnight UTC is the day before here.
        let (day, time) = local(at(days(2026, 10, 5) as u64 * 86_400 + 60), -4 * 3600);
        assert_eq!((civil(day), time.as_str()), ((2026, 10, 4), "20:01:00.000"));
    }

    #[test]
    fn a_full_log_keeps_its_start_and_its_newest_lines() {
        let dir = temp("full");
        let mut log = Log::open(&dir, "session", at(1_036_800), 0, false);
        log.note("how it began", at(1_036_801), 0);
        for i in 0..20_000 {
            log.note(&format!("line {i} {}", "x".repeat(40)), at(1_036_802), 0);
        }
        log.note("how it ended", at(1_036_803), 0);
        let text = log.render();
        assert!(text.len() <= MOST, "{} bytes", text.len());
        assert!(text.starts_with("Periscope Agent "));
        assert!(text.contains("how it began") && text.ends_with("how it ended\n"));
        assert!(text.contains(" lines dropped here, to keep this log under 256 KB ..."));
        assert!(log.dropped > 0 && log.lines > 20_000);
        // Written whole when it's flushed, the same as read.
        put(log.flush(true));
        assert_eq!(std::fs::read_to_string(&log.path).unwrap(), text);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_short_log_is_written_as_it_goes() {
        let dir = temp("short");
        let mut log = Log::open(&dir, "agent", at(1_036_800), 0, false);
        log.note("one", at(1_036_801), 0);
        log.note("two\nand a second line", at(1_036_802), 0);
        let text = std::fs::read_to_string(&log.path).unwrap();
        assert!(text.ends_with("00:00:01.000 one\n00:00:02.000 two\n00:00:02.000 and a second line\n"), "{text}");
        assert_eq!(text, log.render());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_line_said_again_is_counted() {
        let dir = temp("repeat");
        let mut log = Log::open(&dir, "session", at(1_036_800), 0, false);
        for _ in 0..341 {
            log.note("input isn't reaching the desktop", at(1_036_801), 0);
        }
        log.note("viewer left", at(1_036_802), 0);
        log.note("viewer left", at(1_036_803), 0);
        let text = log.render();
        assert_eq!(text.matches("input isn't reaching").count(), 1);
        assert!(text.contains("00:00:01.000 (the line before, 340 more times)\n00:00:02.000 viewer left\n"), "{text}");
        // Still counting at the end: said when read.
        assert!(text.ends_with("00:00:03.000 (the line before, 1 more time)\n"), "{text}");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_failure_that_goes_on_is_logged_now_and_then() {
        let every = Duration::from_millis(200);
        assert_eq!(now_and_then("test", every), Some(0));
        assert_eq!(now_and_then("test", every), None);
        assert_eq!(now_and_then("test", every), None);
        assert_eq!(now_and_then("other test", every), Some(0));
        std::thread::sleep(every);
        assert_eq!(now_and_then("test", every), Some(2));
        assert_eq!(more(2), " (and 2 more since)");
        assert_eq!(more(0), "");
    }

    #[test]
    fn a_new_day_is_said() {
        let dir = temp("day");
        let mut log = Log::open(&dir, "agent", at(86_400 - 1), 0, false);
        log.note("late", at(86_400 - 1), 0);
        log.note("early", at(86_400 + 1), 0);
        assert!(log.render().contains("23:59:59.000 late\n--- 1970-01-02 ---\n00:00:01.000 early\n"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn an_old_log_is_cut_to_its_start_and_end() {
        let text: String = (0..30_000).map(|i| format!("line {i}\n")).collect();
        let cut = cap(&text);
        assert!(cut.len() <= MOST);
        assert!(cut.starts_with("line 0\n") && cut.ends_with("line 29999\n"));
        let dropped: usize = cut.split("... ").nth(1).unwrap().split(' ').next().unwrap().parse().unwrap();
        assert_eq!(cut.lines().count() - 1 + dropped, 30_000);
        assert_eq!(cap("short\n"), "short\n");
    }

    #[test]
    fn only_the_newest_logs_are_kept() {
        let dir = temp("prune");
        for i in 0..30 {
            std::fs::write(dir.join(format!("2026-10-{:02}-120000-session.log", i % 28 + 1)), "x").unwrap();
            std::fs::write(dir.join(format!("2026-09-{:02}-120000-agent.log", i % 28 + 1)), "x").unwrap();
        }
        std::fs::write(dir.join("2026-10-01-120000-session.json"), "{}").unwrap();
        prune(&dir, &["2026-09-01-120000-agent"]);
        let left = files(&dir);
        assert_eq!(left.iter().filter(|(id, _)| kind_of(id) == "session").count(), KEPT_SESSIONS);
        // The live one is kept beyond the count.
        assert_eq!(left.iter().filter(|(id, _)| kind_of(id) == "agent").count(), KEPT_RUNS + 1);
        assert!(left.iter().any(|(id, _)| id == "2026-09-01-120000-agent"));
        // Ids that aren't ours aren't read.
        assert!(!valid_id("../identity") && !valid_id("") && valid_id("2026-10-04-072604-session-2"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn sessions_open_and_end_and_are_listed_and_read() {
        // One test for the process-wide store (tests run in parallel).
        let dir = temp("store");
        // Other tests' lines from before any log don't count toward the few
        // kept (they run beside this one, and may have filled it).
        EARLY_LINES.lock().unwrap_or_else(|e| e.into_inner()).clear();
        line("before the log");
        start_in(dir.clone());
        line("in the run's log");
        session_starts();
        viewer_named("Sam (Chrome on Linux)");
        line("in the session's log");
        let listed = list();
        assert_eq!(listed[0]["kind"], "session");
        assert_eq!(listed[0]["viewers"][0], "Sam (Chrome on Linux)");
        let session = listed[0]["id"].as_str().unwrap().to_owned();
        let run = listed.iter().find(|m| m["kind"] == "agent").unwrap()["id"].as_str().unwrap().to_owned();
        let text = read(&session).unwrap();
        assert!(text.contains("in the session's log") && !text.contains("in the run's log"));
        let text = read(&run).unwrap();
        assert!(text.contains("before the log") && text.contains("in the run's log") && text.contains("a session starts"));
        assert!(newest().contains("in the session's log"));
        // Ended: written down, with its end.
        let writes = STORE.lock().unwrap().as_mut().unwrap().end_session();
        put(writes);
        line("back in the run's log");
        assert!(read(&session).unwrap().ends_with("(the session ends)\n"));
        let meta: Value = serde_json::from_slice(&std::fs::read(dir.join(format!("{session}.json"))).unwrap()).unwrap();
        assert!(meta["ended"].as_u64().is_some());
        assert!(read(&run).unwrap().contains("back in the run's log"));
        // A try nobody was let in on: not kept as a session, its lines in
        // the run's log.
        session_starts();
        line("viewer offered 1 host");
        let tried = list()[0]["id"].as_str().unwrap().to_owned();
        let writes = STORE.lock().unwrap().as_mut().unwrap().end_session();
        put(writes);
        assert!(!dir.join(format!("{tried}.log")).exists());
        assert!(read(&run).unwrap().contains("a try nobody was let in on") && read(&run).unwrap().contains("viewer offered 1 host"));
        assert!(list().iter().all(|m| m["id"] != tried.as_str()));
        assert_eq!(read("../../identity"), None);
        assert_eq!(read("2020-01-01-000000-session"), None);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
