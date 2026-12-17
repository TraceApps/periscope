//! Port Forwarding over an agent session: a TCP port on the viewer's device
//! (that device only: 127.0.0.1, and ::1 where it has IPv6) that reaches a service on the computer, or near it, as
//! if it were here. Each connection made to the port here is one the agent
//! makes there, and the bytes go both ways on the session's "forward" data
//! channel, so it works wherever the session does, direct or through the
//! server's relay.
//!
//! The protocol, on one ordered, reliable channel:
//! * text, JSON, from the viewer: `{"op":"add","f":1,"host":"localhost",
//!   "port":8080,"local":8080}` (a forward starts: the agent checks the
//!   target against what the computer allows and answers `{"f":1,"ok":true}`
//!   or `{"f":1,"error":"<word>"}`), `{"op":"remove","f":1}`, and
//!   `{"op":"open","f":1,"c":7}` (a connection to it, answered `{"c":7,
//!   "ok":true}` once the agent has connected, or `{"c":7,"error":...}`);
//! * either way: `{"op":"ack","c":7,"n":262144}` (that much was handed on:
//!   room for as much more), `{"op":"eof","c":7}` (nothing more this way;
//!   after the last data) and `{"op":"close","c":7}` (gone: both ways end);
//! * from the agent: `{"op":"stopped","f":1,"error":"off"}`, a forward it
//!   no longer carries (turned off at the computer meanwhile);
//! * binary: a connection's bytes, its number (4 bytes, big-endian) first.
//!
//! Flow: neither side sends a connection more than [WINDOW] bytes the other
//! hasn't acknowledged, and acknowledges only what it has written to its
//! socket, so a slow reader at one end holds up its own connection and no
//! other, and no end fills its memory. A side that sends more than that is
//! cut off.

use std::collections::{HashMap, VecDeque};
use std::io::{ErrorKind, Read, Write};
use std::net::{Ipv4Addr, Ipv6Addr, Shutdown, SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, SyncSender, TryRecvError, TrySendError, channel, sync_channel};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use serde_json::{Value, json};

/// The most of a connection's bytes in one message.
pub const CHUNK: usize = 32 * 1024;

/// What one side may send a connection ahead of the other's acknowledging.
pub const WINDOW: usize = 1 << 20;

/// Acknowledged once this much is written (or nothing more is waiting).
const ACK_EVERY: usize = WINDOW / 4;

/// How long the agent may take to answer an add or connect a connection.
const ANSWER_WITHIN: Duration = Duration::from_secs(15);

/// Messages queued for the channel at most (each up to [CHUNK]).
const QUEUE: usize = 64;

/// Answers waiting at most: past that, a side asking faster than the
/// channel carries the answers away is ignored ([Pipes::backlog] says how
/// many wait). Acknowledgements, ends and closes always go (each is owed
/// to a connection, and there are only so many of those).
pub const URGENT_MOST: usize = 4096;

/// Bytes come from the other side and not yet written, over every
/// connection at once: past that, the connection that went over is ended.
/// Each one's own window ([WINDOW]) bounds it alone; this bounds a side
/// with more connections than an agent carries (256) keeping to theirs.
const OWED_MOST: u64 = 256 * (WINDOW + CHUNK) as u64;

/// How long a connection whose socket here has said all it will (it shut
/// its sending end) may wait, from then or the other side's last bytes,
/// for more or its end before it's ended anyway: a half-closed connection
/// never stays forever, and a slow answer to a request sent whole still
/// has minutes.
#[cfg(not(test))]
const HALF_CLOSED_IDLE: Duration = Duration::from_secs(300);
#[cfg(test)]
const HALF_CLOSED_IDLE: Duration = Duration::from_millis(400);

/// What's carried, counted for a forward: its connections now, and the
/// bytes each way.
#[derive(Default)]
pub struct Counters {
    pub connections: AtomicU32,
    /// Read from this side's sockets and sent on (from the viewer: to the
    /// computer).
    pub sent: AtomicU64,
    /// Come from the other side (to the viewer: from the computer).
    pub received: AtomicU64,
}

/// A connection carried over the channel: its socket, and what may still
/// be sent on it before the other side acknowledges more.
struct Conn {
    stream: TcpStream,
    /// Its reading end, until [Pipes::read] starts reading it.
    reader: Mutex<Option<TcpStream>>,
    credit: Mutex<usize>,
    room: Condvar,
    /// Bytes for the socket, to its writer.
    to_socket: Mutex<Option<Sender<Option<Vec<u8>>>>>,
    /// Received and not yet acknowledged: more than [WINDOW] is a side not
    /// keeping to it.
    owed: AtomicU64,
    gone: AtomicBool,
    /// Each direction done: removed once both are.
    read_done: AtomicBool,
    write_done: AtomicBool,
    counters: Arc<Counters>,
}

impl Conn {
    fn is(&self, other: &Arc<Conn>) -> bool {
        std::ptr::eq(self, Arc::as_ptr(other))
    }
}

/// One side's connections on the channel: the viewer's (with its
/// listeners, [ForwardLink]) or the agent's.
pub struct Pipes {
    out: SyncSender<(bool, Vec<u8>)>,
    out_rx: Mutex<Receiver<(bool, Vec<u8>)>>,
    /// Acknowledgements, answers and closes: ahead of the data, never
    /// waiting for room.
    urgent: Mutex<VecDeque<Vec<u8>>>,
    conns: Mutex<HashMap<u32, Arc<Conn>>>,
    /// Rung when there's something to send.
    wake: Box<dyn Fn() + Send + Sync>,
    closed: AtomicBool,
}

impl Pipes {
    pub fn new(wake: impl Fn() + Send + Sync + 'static) -> Arc<Self> {
        let (out, out_rx) = sync_channel(QUEUE);
        Arc::new(Self {
            out,
            out_rx: Mutex::new(out_rx),
            urgent: Mutex::default(),
            conns: Mutex::default(),
            wake: Box::new(wake),
            closed: AtomicBool::new(false),
        })
    }

    /// The next message for the other side.
    pub fn next_out(&self) -> Option<(bool, Vec<u8>)> {
        if let Some(m) = self.urgent.lock().unwrap().pop_front() {
            return Some((false, m));
        }
        self.out_rx.lock().unwrap().try_recv().ok()
    }

    /// [message] ahead of the data. Never more than [URGENT_MOST] answers
    /// wait: past that the other side isn't reading them, and more go
    /// nowhere (an acknowledgement, end, close or stop always goes).
    pub fn say(&self, message: Value) {
        {
            let mut urgent = self.urgent.lock().unwrap();
            let answer = message.get("op").is_none();
            if answer && urgent.len() >= URGENT_MOST {
                tracing::debug!("forward: {} messages waiting already; {message} let go", urgent.len());
                return;
            }
            urgent.push_back(message.to_string().into_bytes());
        }
        (self.wake)();
    }

    /// How many acknowledgements, answers and closes wait to be sent.
    pub fn backlog(&self) -> usize {
        self.urgent.lock().unwrap().len()
    }

    /// Whether connection [id] is carried now.
    pub fn has(&self, id: u32) -> bool {
        self.conns.lock().unwrap().contains_key(&id)
    }

    /// [message] after the data queued so far (a connection's end).
    fn say_in_turn(&self, message: Value) -> bool {
        self.queue(false, message.to_string().into_bytes())
    }

    /// Queued, waiting for room; false once the session's over.
    fn queue(&self, binary: bool, data: Vec<u8>) -> bool {
        let mut msg = (binary, data);
        loop {
            if self.closed.load(Ordering::Relaxed) {
                return false;
            }
            match self.out.try_send(msg) {
                Ok(()) => {
                    (self.wake)();
                    return true;
                }
                Err(TrySendError::Full(m)) => {
                    msg = m;
                    std::thread::sleep(Duration::from_millis(1));
                }
                Err(TrySendError::Disconnected(_)) => return false,
            }
        }
    }

    /// Carries [stream] as connection [id] from now on: what it reads goes
    /// to the other side, what comes goes into it.
    pub fn start(self: &Arc<Self>, id: u32, stream: TcpStream, counters: Arc<Counters>) {
        if self.adopt(id, stream, counters) {
            self.read(id);
        }
    }

    /// Takes [stream] in as connection [id], ready for what comes for it,
    /// sending nothing yet ([read] starts that): a side that answers "ok"
    /// between the two never has the other's bytes come for a connection
    /// it doesn't know. Never in place of one carried as [id] already
    /// (false, and [stream] is let go): that one stays as it is.
    pub fn adopt(self: &Arc<Self>, id: u32, stream: TcpStream, counters: Arc<Counters>) -> bool {
        if self.has(id) {
            return false;
        }
        let _ = stream.set_nodelay(true);
        let (Ok(reading), Ok(writing)) = (stream.try_clone(), stream.try_clone()) else {
            self.say(json!({ "op": "close", "c": id }));
            return false;
        };
        let (to_socket, from_side) = channel::<Option<Vec<u8>>>();
        let conn = Arc::new(Conn {
            stream,
            reader: Mutex::new(Some(reading)),
            credit: Mutex::new(WINDOW),
            room: Condvar::new(),
            to_socket: Mutex::new(Some(to_socket)),
            owed: AtomicU64::new(0),
            gone: AtomicBool::new(false),
            read_done: AtomicBool::new(false),
            write_done: AtomicBool::new(false),
            counters: counters.clone(),
        });
        {
            let mut conns = self.conns.lock().unwrap();
            // Taken meanwhile (two at once): the first keeps it.
            if conns.contains_key(&id) {
                return false;
            }
            conns.insert(id, conn.clone());
        }
        counters.connections.fetch_add(1, Ordering::Relaxed);
        let me = self.clone();
        let _ = std::thread::Builder::new().name("forward write".into()).spawn(move || me.write_side(id, &conn, writing, &from_side));
        true
    }

    /// Connection [id]'s socket is read from now on, and sent on.
    pub fn read(self: &Arc<Self>, id: u32) {
        let Some(conn) = self.conns.lock().unwrap().get(&id).cloned() else { return };
        let Some(reading) = conn.reader.lock().unwrap().take() else { return };
        let me = self.clone();
        let _ = std::thread::Builder::new().name("forward read".into()).spawn(move || me.read_side(id, &conn, reading));
    }

    /// From the socket to the other side, as far as it has room.
    fn read_side(&self, id: u32, conn: &Conn, mut socket: TcpStream) {
        let mut buf = vec![0u8; CHUNK];
        loop {
            let room = {
                let mut credit = conn.credit.lock().unwrap();
                while *credit == 0 && !conn.gone.load(Ordering::Relaxed) {
                    credit = conn.room.wait_timeout(credit, Duration::from_millis(500)).unwrap().0;
                }
                *credit
            };
            if conn.gone.load(Ordering::Relaxed) {
                return;
            }
            let n = match socket.read(&mut buf[4..CHUNK.min(room + 4)]) {
                Ok(0) => {
                    // Nothing more this way: said after the last of it.
                    if !conn.gone.load(Ordering::Relaxed) {
                        self.say_in_turn(json!({ "op": "eof", "c": id }));
                    }
                    conn.read_done.store(true, Ordering::Relaxed);
                    self.done_if_both(id, conn);
                    return;
                }
                Ok(n) => n,
                Err(e) if e.kind() == ErrorKind::Interrupted => continue,
                Err(_) => {
                    self.end_this(id, conn, true);
                    return;
                }
            };
            *conn.credit.lock().unwrap() -= n;
            let mut msg = Vec::with_capacity(n + 4);
            msg.extend_from_slice(&id.to_be_bytes());
            msg.extend_from_slice(&buf[4..4 + n]);
            if conn.gone.load(Ordering::Relaxed) || !self.queue(true, msg) {
                return;
            }
            conn.counters.sent.fetch_add(n as u64, Ordering::Relaxed);
        }
    }

    /// From the other side into the socket, acknowledged as it's written.
    fn write_side(&self, id: u32, conn: &Conn, mut socket: TcpStream, from_side: &Receiver<Option<Vec<u8>>>) {
        let mut unacked = 0usize;
        let mut heard = Instant::now();
        // Whether this end was seen to have said all it will: the wait is
        // counted from then, never from before.
        let mut half_closed = false;
        loop {
            let next = match from_side.try_recv() {
                Ok(next) => next,
                Err(TryRecvError::Empty) => {
                    // Nothing waiting: what's written is acknowledged now.
                    if unacked > 0 {
                        self.ack(id, conn, &mut unacked);
                    }
                    match from_side.recv_timeout(HALF_CLOSED_IDLE / 4) {
                        Ok(next) => next,
                        Err(RecvTimeoutError::Timeout) => {
                            // This end said all it will, and the other's
                            // gone quiet without ending: ended.
                            if !half_closed && conn.read_done.load(Ordering::Relaxed) {
                                half_closed = true;
                                heard = Instant::now();
                            }
                            if half_closed && heard.elapsed() >= HALF_CLOSED_IDLE {
                                tracing::debug!("forward: connection {id} half closed and quiet; ended");
                                self.end_this(id, conn, true);
                                return;
                            }
                            continue;
                        }
                        Err(RecvTimeoutError::Disconnected) => return,
                    }
                }
                Err(TryRecvError::Disconnected) => return,
            };
            heard = Instant::now();
            match next {
                Some(data) => {
                    if socket.write_all(&data).is_err() {
                        self.end_this(id, conn, true);
                        return;
                    }
                    unacked += data.len();
                    if unacked >= ACK_EVERY {
                        self.ack(id, conn, &mut unacked);
                    }
                }
                // The other side has nothing more: so this socket's sending
                // end is shut.
                None => {
                    if unacked > 0 {
                        self.ack(id, conn, &mut unacked);
                    }
                    let _ = socket.shutdown(Shutdown::Write);
                    conn.write_done.store(true, Ordering::Relaxed);
                    self.done_if_both(id, conn);
                    return;
                }
            }
        }
    }

    fn ack(&self, id: u32, conn: &Conn, unacked: &mut usize) {
        conn.owed.fetch_sub(*unacked as u64, Ordering::Relaxed);
        self.say(json!({ "op": "ack", "c": id, "n": *unacked }));
        *unacked = 0;
    }

    fn done_if_both(&self, id: u32, conn: &Conn) {
        if conn.read_done.load(Ordering::Relaxed) && conn.write_done.load(Ordering::Relaxed) {
            self.forget(id, Some(conn));
        }
    }

    /// Connection [id] is gone from the table, counted out once; with
    /// [only], only while [id] is still that one (a connection's own
    /// threads, ending late, never take a later one with the number).
    fn forget(&self, id: u32, only: Option<&Conn>) -> Option<Arc<Conn>> {
        let conn = {
            let mut conns = self.conns.lock().unwrap();
            if only.is_some_and(|c| !conns.get(&id).is_some_and(|now| c.is(now))) {
                return None;
            }
            conns.remove(&id)?
        };
        conn.counters.connections.fetch_sub(1, Ordering::Relaxed);
        Some(conn)
    }

    /// Ends connection [id] at once, both ways, telling the other side
    /// when [tell].
    pub fn end(&self, id: u32, tell: bool) {
        if let Some(conn) = self.forget(id, None) {
            self.ended(id, &conn, tell);
        }
    }

    /// Ends [conn], if it's still connection [id].
    fn end_this(&self, id: u32, conn: &Conn, tell: bool) {
        if let Some(conn) = self.forget(id, Some(conn)) {
            self.ended(id, &conn, tell);
        }
    }

    fn ended(&self, id: u32, conn: &Conn, tell: bool) {
        conn.gone.store(true, Ordering::Relaxed);
        conn.room.notify_all();
        conn.to_socket.lock().unwrap().take();
        let _ = conn.stream.shutdown(Shutdown::Both);
        if tell && !self.closed.load(Ordering::Relaxed) {
            self.say(json!({ "op": "close", "c": id }));
        }
    }

    /// Every connection ends (the session dropped, or ended).
    pub fn end_all(&self) {
        let ids: Vec<u32> = self.conns.lock().unwrap().keys().copied().collect();
        for id in ids {
            self.end(id, false);
        }
        // What was queued for the old connection goes nowhere now.
        self.urgent.lock().unwrap().clear();
        while self.out_rx.lock().unwrap().try_recv().is_ok() {}
    }

    /// The session's over: nothing more is carried.
    pub fn close(&self) {
        self.closed.store(true, Ordering::Relaxed);
        self.end_all();
    }

    /// The connections carried now.
    pub fn len(&self) -> usize {
        self.conns.lock().unwrap().len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    /// A connection's bytes, from the other side.
    pub fn data(&self, data: &[u8]) {
        if data.len() < 4 {
            return;
        }
        let id = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
        let Some(conn) = self.conns.lock().unwrap().get(&id).cloned() else { return };
        let n = data.len() - 4;
        // More than it was given room for: it isn't keeping to the window.
        if conn.owed.fetch_add(n as u64, Ordering::Relaxed) + n as u64 > (WINDOW + CHUNK) as u64 {
            tracing::debug!("forward: connection {id} sent past its window; ended");
            self.end_this(id, &conn, true);
            return;
        }
        // Every connection's together past what's held at most.
        let owed: u64 = self.conns.lock().unwrap().values().map(|c| c.owed.load(Ordering::Relaxed)).sum();
        if owed > OWED_MOST {
            tracing::debug!("forward: {owed} bytes waiting for sockets altogether; connection {id} ended");
            self.end_this(id, &conn, true);
            return;
        }
        conn.counters.received.fetch_add(n as u64, Ordering::Relaxed);
        let sent = conn.to_socket.lock().unwrap().as_ref().is_some_and(|tx| tx.send(Some(data[4..].to_vec())).is_ok());
        if !sent {
            self.end_this(id, &conn, true);
        }
    }

    /// What the other side says of a connection ("ack", "eof", "close");
    /// false when [message] isn't one of those.
    pub fn control(&self, message: &Value) -> bool {
        let Some(id) = message["c"].as_u64().and_then(|c| u32::try_from(c).ok()) else { return false };
        match message["op"].as_str() {
            Some("ack") => {
                if let Some(conn) = self.conns.lock().unwrap().get(&id) {
                    let n = message["n"].as_u64().unwrap_or(0) as usize;
                    let mut credit = conn.credit.lock().unwrap();
                    *credit = (*credit + n).min(WINDOW);
                    conn.room.notify_all();
                }
                true
            }
            Some("eof") => {
                if let Some(conn) = self.conns.lock().unwrap().get(&id)
                    && let Some(tx) = conn.to_socket.lock().unwrap().as_ref()
                {
                    let _ = tx.send(None);
                }
                true
            }
            Some("close") => {
                self.end(id, false);
                true
            }
            _ => false,
        }
    }
}

/// Why the computer won't carry a forward, as a word each viewer says in
/// its own words.
pub mod why {
    /// Allow Port Forwarding is off at the computer.
    pub const OFF: &str = "off";
    /// Only the computer's owner or an admin, from the server.
    pub const RIGHTS: &str = "rights";
    /// Never in a help session.
    pub const HELP: &str = "help";
    /// Another computer, and Allow Forwarding to Other Computers is off.
    pub const OTHERS: &str = "others";
    /// An address nothing may be forwarded to (every address, a broadcast,
    /// link-local, the agent's own port).
    pub const BLOCKED: &str = "blocked";
    /// The computer couldn't find the name.
    pub const UNKNOWN: &str = "unknown";
    /// Nothing answered there (per connection).
    pub const REFUSED: &str = "refused";
    /// An agent from before Port Forwarding.
    pub const UPDATE: &str = "update";
    /// The session dropped, or ended.
    pub const ENDED: &str = "ended";
    /// The port here is taken.
    pub const IN_USE: &str = "in-use";
    /// As many forwards, connections or requests as the computer carries
    /// for one viewer at once (or adds coming faster than it takes them).
    pub const LIMIT: &str = "limit";
}

/// A forward as the viewer has it.
#[derive(Debug, Clone, PartialEq)]
pub struct ForwardInfo {
    pub id: u32,
    pub local: u16,
    pub host: String,
    pub port: u16,
    pub connections: u32,
    pub sent: u64,
    pub received: u64,
    /// Stopped, and why ([why]); None while it listens.
    pub stopped: Option<String>,
}

struct Forward {
    local: u16,
    host: String,
    port: u16,
    counters: Arc<Counters>,
    /// Set to stop its listeners (then a connection to each wakes its accept).
    stop: Arc<AtomicBool>,
    /// Listening on ::1 too.
    v6: bool,
    stopped: Option<String>,
    /// The connections it has made, to end with it.
    conns: Arc<Mutex<Vec<u32>>>,
}

/// The viewer's end: forwards (each listening on 127.0.0.1 and ::1) and their
/// connections, over the session's "forward" channel. Shared by the session
/// loop, which carries the messages, and whoever asks (the app, through its
/// bridge); [add] waits, so give it a thread that may.
pub struct ForwardLink {
    pipes: Arc<Pipes>,
    forwards: Mutex<HashMap<u32, Forward>>,
    /// Answers waited for: an add's by its forward, an open's by its
    /// connection (both counted from one number, so they never meet).
    answers: Mutex<HashMap<u32, Sender<Value>>>,
    next: AtomicU32,
    /// What the agent said of forwarding in About (None: not said yet, or
    /// an agent from before it, [why::UPDATE]).
    verdict: Mutex<Option<String>>,
    /// The channel is open: requests go now (else they wait a little).
    open: AtomicBool,
    closed: AtomicBool,
    /// The session loop's bell (rung when there's something to send).
    bell: Mutex<Option<Arc<dyn Fn() + Send + Sync>>>,
}

pub fn link() -> Arc<ForwardLink> {
    let bell: Arc<Mutex<Option<Arc<dyn Fn() + Send + Sync>>>> = Arc::default();
    let b = bell.clone();
    let pipes = Pipes::new(move || {
        if let Some(ring) = b.lock().unwrap().as_ref() {
            ring();
        }
    });
    Arc::new(ForwardLink {
        pipes,
        forwards: Mutex::default(),
        answers: Mutex::default(),
        next: AtomicU32::new(1),
        verdict: Mutex::new(None),
        open: AtomicBool::new(false),
        closed: AtomicBool::new(false),
        bell: Mutex::new(None),
    })
}

/// The port's listeners on this device only: 127.0.0.1, and ::1 as well
/// where this device has IPv6 ("localhost" is often ::1 first), both on
/// the same number. Port 0 is any number free on both. Taken on one of the
/// two by someone else: in use.
fn listen(port: u16) -> std::io::Result<(TcpListener, Option<TcpListener>)> {
    for _ in 0..20 {
        let v4 = TcpListener::bind((Ipv4Addr::LOCALHOST, port))?;
        let at = v4.local_addr()?.port();
        match TcpListener::bind((Ipv6Addr::LOCALHOST, at)) {
            Ok(v6) => return Ok((v4, Some(v6))),
            // Someone has ::1 there: any other number, or in use.
            Err(e) if e.kind() == ErrorKind::AddrInUse => {
                if port != 0 {
                    return Err(e);
                }
            }
            // No IPv6 here: 127.0.0.1 alone.
            Err(_) => return Ok((v4, None)),
        }
    }
    Err(std::io::Error::from(ErrorKind::AddrInUse))
}

/// A free port on 127.0.0.1 (and ::1) for a forward to [port]: the same
/// number when it's free here, else the next free one above it (a port
/// below 1024, which only an administrator may take on most systems, from
/// 8000 plus it, so 80 is tried as 8080 first), else any the system gives
/// (as for 0).
pub fn free_port(port: u16) -> u16 {
    let free = |p: u16| listen(p).is_ok();
    let any = || listen(0).ok().and_then(|(l, _)| l.local_addr().ok()).map_or(0, |a| a.port());
    if port == 0 {
        return any();
    }
    if free(port) {
        return port;
    }
    let from = if port < 1024 { 8000u32 + u32::from(port) } else { u32::from(port) + 1 };
    for p in from..(from + 50).min(65536) {
        if let Ok(p) = u16::try_from(p)
            && free(p)
        {
            return p;
        }
    }
    any()
}

impl ForwardLink {
    // The session's side.

    /// The session loop's bell, rung when there's something to send.
    pub fn set_bell(&self, ring: Arc<dyn Fn() + Send + Sync>) {
        *self.bell.lock().unwrap() = Some(ring);
    }

    pub fn next_out(&self) -> Option<(bool, Vec<u8>)> {
        self.pipes.next_out()
    }

    /// The agent said, in About, what it'd carry: "local" (this computer
    /// only), "lan" (others near it too) or why not ([why]); None from an
    /// agent from before it.
    pub fn about(&self, verdict: Option<String>) {
        *self.verdict.lock().unwrap() = Some(verdict.unwrap_or_else(|| why::UPDATE.to_owned()));
    }

    /// The channel's open (again): the forwards still listening are told
    /// to the agent (a new connection has never heard of them).
    pub fn opened(self: &Arc<Self>) {
        self.open.store(true, Ordering::Relaxed);
        let again: Vec<(u32, String, u16, u16)> = self
            .forwards
            .lock()
            .unwrap()
            .iter()
            .filter(|(_, f)| f.stopped.is_none())
            .map(|(id, f)| (*id, f.host.clone(), f.port, f.local))
            .collect();
        for (id, host, port, local) in again {
            let (tx, rx) = channel();
            self.answers.lock().unwrap().insert(id, tx);
            self.pipes.say(json!({ "op": "add", "f": id, "host": host, "port": port, "local": local }));
            let me = self.clone();
            std::thread::spawn(move || {
                let answer = rx.recv_timeout(ANSWER_WITHIN).ok();
                me.answers.lock().unwrap().remove(&id);
                if let Some(e) = answer.as_ref().map_or(Some(why::ENDED), |a| a["error"].as_str()) {
                    me.stop_with(id, e, false);
                }
            });
        }
    }

    /// A message from the agent.
    pub fn incoming(&self, binary: bool, data: &[u8]) {
        if binary {
            self.pipes.data(data);
            return;
        }
        let Ok(v) = serde_json::from_slice::<Value>(data) else { return };
        if self.pipes.control(&v) {
            return;
        }
        if v["op"] == "stopped" {
            if let Some(id) = v["f"].as_u64().and_then(|f| u32::try_from(f).ok()) {
                self.stop_with(id, v["error"].as_str().unwrap_or(why::OFF), false);
            }
            return;
        }
        let Some(id) = v["f"].as_u64().or(v["c"].as_u64()).and_then(|i| u32::try_from(i).ok()) else { return };
        if let Some(tx) = self.answers.lock().unwrap().remove(&id) {
            let _ = tx.send(v);
        }
    }

    /// The connection dropped and is being made again: connections end,
    /// listeners stay (told to the agent again once the channel's back).
    pub fn interrupted(&self) {
        self.open.store(false, Ordering::Relaxed);
        self.pipes.end_all();
        self.answers.lock().unwrap().clear();
    }

    /// The session is over: every listener closes.
    pub fn closed(&self) {
        self.closed.store(true, Ordering::Relaxed);
        self.open.store(false, Ordering::Relaxed);
        let ids: Vec<u32> = self.forwards.lock().unwrap().keys().copied().collect();
        for id in ids {
            self.stop_with(id, why::ENDED, false);
        }
        self.pipes.close();
        self.answers.lock().unwrap().clear();
    }

    // The asking side.

    /// Waits a little for the channel (it opens once the agent's About
    /// has come), and for what About said.
    fn ready(&self) -> Result<(), String> {
        for _ in 0..100 {
            if self.closed.load(Ordering::Relaxed) {
                return Err(why::ENDED.into());
            }
            let verdict = self.verdict.lock().unwrap().clone();
            match verdict.as_deref() {
                Some("local" | "lan") if self.open.load(Ordering::Relaxed) => return Ok(()),
                Some("local" | "lan") | None => {}
                Some(why) => return Err(why.to_owned()),
            }
            std::thread::sleep(Duration::from_millis(100));
        }
        Err(self.verdict.lock().unwrap().clone().unwrap_or_else(|| why::ENDED.into()))
    }

    fn ask(&self, id: u32, request: Value) -> Result<Value, String> {
        let (tx, rx) = channel();
        self.answers.lock().unwrap().insert(id, tx);
        self.pipes.say(request);
        let answer = rx.recv_timeout(ANSWER_WITHIN);
        self.answers.lock().unwrap().remove(&id);
        let answer = answer.map_err(|_| if self.closed.load(Ordering::Relaxed) { why::ENDED.to_owned() } else { "the computer didn't answer".to_owned() })?;
        match answer["error"].as_str() {
            Some(e) => Err(e.to_owned()),
            None => Ok(answer),
        }
    }

    /// Starts forwarding 127.0.0.1:[local] here to [host]:[port] as the
    /// computer reaches it. Waits for the agent's answer.
    pub fn add(self: &Arc<Self>, host: &str, port: u16, local: u16) -> Result<ForwardInfo, String> {
        let host = host.trim();
        if host.is_empty() || port == 0 {
            return Err(why::BLOCKED.into());
        }
        // Only this device: never every address it has.
        let (listener, listener6) = listen(local).map_err(|_| why::IN_USE.to_owned())?;
        let local = listener.local_addr().map_err(|e| e.to_string())?.port();
        self.ready()?;
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        self.ask(id, json!({ "op": "add", "f": id, "host": host, "port": port, "local": local }))?;
        let counters = Arc::new(Counters::default());
        let stop = Arc::new(AtomicBool::new(false));
        let conns: Arc<Mutex<Vec<u32>>> = Arc::default();
        self.forwards.lock().unwrap().insert(
            id,
            Forward { local, host: host.to_owned(), port, counters: counters.clone(), stop: stop.clone(), v6: listener6.is_some(), stopped: None, conns: conns.clone() },
        );
        for listener in std::iter::once(listener).chain(listener6) {
            let (me, stop, counters, conns) = (self.clone(), stop.clone(), counters.clone(), conns.clone());
            let _ = std::thread::Builder::new().name("forward listen".into()).spawn(move || {
                for stream in listener.incoming() {
                    if stop.load(Ordering::Relaxed) {
                        return;
                    }
                    let Ok(stream) = stream else { continue };
                    let (me, counters, conns) = (me.clone(), counters.clone(), conns.clone());
                    std::thread::spawn(move || me.connect(id, stream, counters, &conns));
                }
            });
        }
        Ok(self.info(id).expect("just added"))
    }

    /// One connection made to forward [f]'s port: the agent makes its own,
    /// then the two are joined.
    fn connect(&self, f: u32, stream: TcpStream, counters: Arc<Counters>, conns: &Mutex<Vec<u32>>) {
        if !self.open.load(Ordering::Relaxed) && self.ready().is_err() {
            return;
        }
        let c = self.next.fetch_add(1, Ordering::Relaxed);
        // Ready for its bytes before the agent can send any.
        if !self.pipes.adopt(c, stream, counters) {
            return;
        }
        conns.lock().unwrap().push(c);
        match self.ask(c, json!({ "op": "open", "f": f, "c": c })) {
            // Stopped meanwhile: not carried.
            Ok(_) if self.forwards.lock().unwrap().get(&f).is_none_or(|x| x.stopped.is_some()) => self.pipes.end(c, true),
            Ok(_) => self.pipes.read(c),
            Err(e) => {
                tracing::debug!("forward {f}: a connection wasn't made there: {e}");
                self.pipes.end(c, false);
            }
        }
        // The ones that are over, forgotten.
        let live: Vec<u32> = self.pipes.conns.lock().unwrap().keys().copied().collect();
        conns.lock().unwrap().retain(|id| live.contains(id));
    }

    /// Stops forward [id]: its listener closes and its connections end,
    /// and the agent is told when [tell].
    fn stop_with(&self, id: u32, why: &str, tell: bool) {
        let (stop, local, v6, conns) = {
            let mut forwards = self.forwards.lock().unwrap();
            let Some(f) = forwards.get_mut(&id) else { return };
            if f.stopped.is_some() {
                return;
            }
            f.stopped = Some(why.to_owned());
            (f.stop.clone(), f.local, f.v6, f.conns.clone())
        };
        stop.store(true, Ordering::Relaxed);
        // The listeners' accepts, woken to see it's stopped.
        let _ = TcpStream::connect_timeout(&SocketAddr::from((Ipv4Addr::LOCALHOST, local)), Duration::from_millis(500));
        if v6 {
            let _ = TcpStream::connect_timeout(&SocketAddr::from((Ipv6Addr::LOCALHOST, local)), Duration::from_millis(500));
        }
        for c in conns.lock().unwrap().drain(..) {
            self.pipes.end(c, tell);
        }
        if tell && self.open.load(Ordering::Relaxed) {
            self.pipes.say(json!({ "op": "remove", "f": id }));
        }
    }

    /// Stops forward [id] and forgets it.
    pub fn remove(&self, id: u32) {
        self.stop_with(id, why::ENDED, true);
        self.forwards.lock().unwrap().remove(&id);
    }

    fn info(&self, id: u32) -> Option<ForwardInfo> {
        let forwards = self.forwards.lock().unwrap();
        let f = forwards.get(&id)?;
        Some(ForwardInfo {
            id,
            local: f.local,
            host: f.host.clone(),
            port: f.port,
            connections: f.counters.connections.load(Ordering::Relaxed),
            sent: f.counters.sent.load(Ordering::Relaxed),
            received: f.counters.received.load(Ordering::Relaxed),
            stopped: f.stopped.clone(),
        })
    }

    /// Every forward, first made first.
    pub fn list(&self) -> Vec<ForwardInfo> {
        let mut ids: Vec<u32> = self.forwards.lock().unwrap().keys().copied().collect();
        ids.sort_unstable();
        ids.into_iter().filter_map(|id| self.info(id)).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};

    /// Two ends joined back to back, as the session would join them: each
    /// one's messages handed to the other on a thread of their own.
    fn joined(a: Arc<Pipes>, b: Arc<Pipes>, handle_b: impl Fn(&Pipes, bool, &[u8]) + Send + 'static) -> Arc<AtomicBool> {
        let stop = Arc::new(AtomicBool::new(false));
        let s = stop.clone();
        std::thread::spawn(move || {
            while !s.load(Ordering::Relaxed) {
                let mut any = false;
                while let Some((bin, m)) = a.next_out() {
                    any = true;
                    handle_b(&b, bin, &m);
                }
                while let Some((bin, m)) = b.next_out() {
                    any = true;
                    if bin {
                        a.data(&m);
                    } else if let Ok(v) = serde_json::from_slice::<Value>(&m) {
                        a.control(&v);
                    }
                }
                if !any {
                    std::thread::sleep(Duration::from_micros(200));
                }
            }
        });
        stop
    }

    fn pair() -> (TcpStream, TcpStream) {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let a = TcpStream::connect(l.local_addr().unwrap()).unwrap();
        let (b, _) = l.accept().unwrap();
        (a, b)
    }

    #[test]
    fn bytes_go_both_ways_and_an_end_reaches_the_other_side() {
        let (a, b) = (Pipes::new(|| {}), Pipes::new(|| {}));
        // a's socket pair: (user here, carried); b's: (carried, service there).
        let (mut user, carried_a) = pair();
        let (carried_b, mut service) = pair();
        let (ca, cb) = (Arc::new(Counters::default()), Arc::new(Counters::default()));
        a.start(7, carried_a, ca.clone());
        b.start(7, carried_b, cb.clone());
        let stop = joined(a.clone(), b.clone(), |b, bin, m| {
            if bin {
                b.data(m)
            } else {
                b.control(&serde_json::from_slice(m).unwrap());
            }
        });
        // 5 MB up, past the window several times over.
        let big: Vec<u8> = (0..5_000_000u32).map(|i| (i * 31 % 251) as u8).collect();
        let sent = big.clone();
        let writer = std::thread::spawn(move || {
            user.write_all(&sent).unwrap();
            user.shutdown(Shutdown::Write).unwrap();
            user
        });
        let mut got = Vec::new();
        service.read_to_end(&mut got).unwrap();
        assert_eq!(got.len(), big.len());
        assert!(got == big, "the bytes arrived as they were sent");
        // And back, then the service closes.
        service.write_all(b"HTTP/1.0 200 OK\r\n\r\nhello").unwrap();
        service.shutdown(Shutdown::Both).unwrap();
        let mut user = writer.join().unwrap();
        let mut back = String::new();
        user.read_to_string(&mut back).unwrap();
        assert_eq!(back, "HTTP/1.0 200 OK\r\n\r\nhello");
        assert_eq!(ca.sent.load(Ordering::Relaxed), 5_000_000);
        assert_eq!(cb.received.load(Ordering::Relaxed), 5_000_000);
        // Both ways done: both ends forget it.
        for _ in 0..100 {
            if a.is_empty() && b.is_empty() {
                break;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        assert!(a.is_empty() && b.is_empty());
        assert_eq!(ca.connections.load(Ordering::Relaxed), 0);
        stop.store(true, Ordering::Relaxed);
    }

    #[test]
    fn a_slow_reader_holds_up_its_own_connection_only() {
        let (a, b) = (Pipes::new(|| {}), Pipes::new(|| {}));
        let (mut user1, c1) = pair();
        let (d1, _slow) = pair();
        let (mut user2, c2) = pair();
        let (d2, mut fast) = pair();
        let counters = Arc::new(Counters::default());
        a.start(1, c1, counters.clone());
        b.start(1, d1, counters.clone());
        a.start(2, c2, counters.clone());
        b.start(2, d2, counters.clone());
        let stop = joined(a.clone(), b.clone(), |b, bin, m| {
            if bin {
                b.data(m)
            } else {
                b.control(&serde_json::from_slice(m).unwrap());
            }
        });
        // Connection 1's far end never reads: once the window and the
        // sockets' own buffers are full, nothing more is taken from it.
        std::thread::spawn(move || {
            let chunk = vec![1u8; 64 * 1024];
            while user1.write_all(&chunk).is_ok() {}
        });
        let mut before = 0;
        for _ in 0..50 {
            std::thread::sleep(Duration::from_millis(200));
            let now = counters.sent.load(Ordering::Relaxed);
            if now == before {
                break;
            }
            before = now;
        }
        std::thread::sleep(Duration::from_millis(300));
        assert_eq!(counters.sent.load(Ordering::Relaxed), before, "connection 1 held back");
        // Connection 2 still flows.
        user2.write_all(&[2u8; 300_000]).unwrap();
        user2.shutdown(Shutdown::Write).unwrap();
        let mut got = Vec::new();
        fast.read_to_end(&mut got).unwrap();
        assert_eq!(got.len(), 300_000);
        // And 1 is still held: only 2's bytes went since.
        assert_eq!(counters.sent.load(Ordering::Relaxed), before + 300_000);
        stop.store(true, Ordering::Relaxed);
    }

    #[test]
    fn a_side_that_sends_past_its_window_is_cut_off() {
        let p = Pipes::new(|| {});
        let (_user, mut carried) = pair();
        // Its socket can take nothing more (nobody reads the other end).
        carried.set_nonblocking(true).unwrap();
        while carried.write(&[0u8; 65536]).is_ok() {}
        carried.set_nonblocking(false).unwrap();
        p.start(3, carried, Arc::default());
        let mut m = 3u32.to_be_bytes().to_vec();
        m.extend(vec![0u8; CHUNK]);
        for _ in 0..(WINDOW / CHUNK + 2) {
            p.data(&m);
        }
        assert!(p.is_empty(), "ended");
        // And the other side was told.
        let told: Vec<String> = std::iter::from_fn(|| p.next_out()).filter(|(b, _)| !b).map(|(_, m)| String::from_utf8(m).unwrap()).collect();
        assert!(told.iter().any(|m| m.contains("\"close\"")), "{told:?}");
    }

    #[test]
    fn a_number_in_use_is_never_taken_over_and_a_late_end_never_takes_its_successor() {
        let p = Pipes::new(|| {});
        let (_u1, c1) = pair();
        let (_u2, c2) = pair();
        assert!(p.adopt(5, c1, Arc::default()));
        let first = p.conns.lock().unwrap()[&5].clone();
        // The same number again: refused, the first carried as it was.
        assert!(!p.adopt(5, c2, Arc::default()));
        assert!(Arc::ptr_eq(&p.conns.lock().unwrap()[&5], &first));
        // It ends; the number is used again; the first one's own threads,
        // ending late, leave the new one be.
        p.end(5, false);
        let (_u3, c3) = pair();
        assert!(p.adopt(5, c3, Arc::default()));
        p.end_this(5, &first, true);
        p.done_if_both(5, &first);
        assert!(p.has(5), "the new 5 is still carried");
    }

    #[test]
    fn a_half_closed_connection_that_goes_quiet_is_ended() {
        let p = Pipes::new(|| {});
        let (user, carried) = pair();
        p.start(9, carried, Arc::default());
        // The user here says all it will; the other side never answers.
        user.shutdown(Shutdown::Write).unwrap();
        let began = std::time::Instant::now();
        while p.has(9) && began.elapsed() < Duration::from_secs(5) {
            std::thread::sleep(Duration::from_millis(20));
        }
        assert!(!p.has(9), "ended");
        assert!(began.elapsed() >= HALF_CLOSED_IDLE - Duration::from_millis(50), "{:?}", began.elapsed());
        let told: Vec<String> = std::iter::from_fn(|| p.next_out()).filter(|(b, _)| !b).map(|(_, m)| String::from_utf8(m).unwrap()).collect();
        assert!(told.iter().any(|m| m.contains("\"eof\"")) && told.iter().any(|m| m.contains("\"close\"")), "{told:?}");
        // One the other side keeps busy is not.
        let (user, carried) = pair();
        p.start(10, carried, Arc::default());
        user.shutdown(Shutdown::Write).unwrap();
        let mut m = 10u32.to_be_bytes().to_vec();
        m.extend(b"x");
        for _ in 0..8 {
            p.data(&m);
            std::thread::sleep(HALF_CLOSED_IDLE / 4);
        }
        assert!(p.has(10), "still carried while bytes come");
        // One quiet a long while before it half-closes: its wait starts
        // at the half-close.
        let (user, carried) = pair();
        p.start(11, carried, Arc::default());
        std::thread::sleep(HALF_CLOSED_IDLE * 2);
        user.shutdown(Shutdown::Write).unwrap();
        std::thread::sleep(HALF_CLOSED_IDLE / 2);
        assert!(p.has(11), "not ended at once");
        std::thread::sleep(HALF_CLOSED_IDLE * 3 / 2);
        assert!(!p.has(11), "ended once quiet as long from then");
    }

    #[test]
    fn answers_waiting_are_bounded() {
        let p = Pipes::new(|| {});
        for c in 0..(URGENT_MOST + 100) {
            p.say(json!({ "c": c, "error": "refused" }));
        }
        assert_eq!(p.backlog(), URGENT_MOST);
        // What's owed to a connection still goes.
        p.say(json!({ "op": "ack", "c": 1, "n": 5 }));
        p.say(json!({ "op": "close", "c": 2 }));
        assert_eq!(p.backlog(), URGENT_MOST + 2);
    }

    #[test]
    fn a_free_port_is_the_same_one_or_the_next() {
        let taken = TcpListener::bind("127.0.0.1:0").unwrap();
        let p = taken.local_addr().unwrap().port();
        let free = free_port(p);
        assert_ne!(free, p);
        assert!(free != 0);
        drop(taken);
        assert_eq!(free_port(p), p);
    }

    #[test]
    fn the_listener_is_on_this_device_only_and_a_refusal_closes_it() {
        let link = link();
        // The agent's answers, from a thread standing in for it.
        link.about(Some("local".into()));
        link.open.store(true, Ordering::Relaxed);
        let l = link.clone();
        let agent = std::thread::spawn(move || {
            for _ in 0..200 {
                if let Some((_, m)) = l.next_out() {
                    let v: Value = serde_json::from_slice(&m).unwrap();
                    if v["op"] == "add" {
                        let answer = if v["host"] == "192.0.2.20" { json!({ "f": v["f"], "error": "others" }) } else { json!({ "f": v["f"], "ok": true }) };
                        l.incoming(false, answer.to_string().as_bytes());
                    }
                }
                std::thread::sleep(Duration::from_millis(5));
            }
        });
        let port = free_port(0);
        let f = link.add("localhost", 8080, port).unwrap();
        assert_eq!((f.local, f.host.as_str(), f.port, f.stopped.clone()), (port, "localhost", 8080, None));
        // Bound on 127.0.0.1, not every address, and on ::1 too where
        // this device has IPv6 ("localhost" is often ::1 first).
        assert!(TcpListener::bind(("127.0.0.1", port)).is_err());
        if TcpListener::bind("[::1]:0").is_ok() {
            assert!(TcpListener::bind(("::1", port)).is_err(), "::1 too");
            assert!(TcpStream::connect(("::1", port)).is_ok());
        }
        // Refused there: the port here is let go at once.
        let other = free_port(0);
        assert_eq!(link.add("192.0.2.20", 80, other), Err("others".to_owned()));
        assert!(TcpListener::bind(("127.0.0.1", other)).is_ok());
        // Stopped: the port is let go, both of them.
        link.remove(f.id);
        std::thread::sleep(Duration::from_millis(100));
        assert!(TcpListener::bind(("127.0.0.1", port)).is_ok());
        if TcpListener::bind("[::1]:0").is_ok() {
            assert!(TcpListener::bind(("::1", port)).is_ok());
        }
        assert!(link.list().is_empty());
        agent.join().unwrap();
    }

    #[test]
    fn an_agent_that_says_no_or_nothing_is_said_so_at_once() {
        let link = link();
        link.about(Some("off".into()));
        assert_eq!(link.add("localhost", 80, 0), Err("off".to_owned()));
        let link = super::link();
        link.about(None);
        assert_eq!(link.add("localhost", 80, 0), Err("update".to_owned()));
    }

    #[test]
    fn the_session_ending_closes_every_listener() {
        let link = link();
        link.about(Some("local".into()));
        link.open.store(true, Ordering::Relaxed);
        let l = link.clone();
        std::thread::spawn(move || {
            for _ in 0..100 {
                if let Some((_, m)) = l.next_out() {
                    let v: Value = serde_json::from_slice(&m).unwrap();
                    l.incoming(false, json!({ "f": v["f"], "ok": true }).to_string().as_bytes());
                }
                std::thread::sleep(Duration::from_millis(5));
            }
        });
        let port = free_port(0);
        link.add("localhost", 22, port).unwrap();
        link.closed();
        std::thread::sleep(Duration::from_millis(100));
        assert!(TcpListener::bind(("127.0.0.1", port)).is_ok());
        assert_eq!(link.list()[0].stopped.as_deref(), Some("ended"));
        assert_eq!(link.add("localhost", 22, 0), Err("ended".to_owned()));
    }
}
