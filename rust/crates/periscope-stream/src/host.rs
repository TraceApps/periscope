//! A phone or tablet being helped (Get Help): the agent's end of a
//! connection, without the agent. It answers the helper's offer, asks the
//! person here before letting them in, sends the screen as the device's own
//! encoder makes it, and turns the helper's mouse and keys into what a
//! touch screen understands ([Gesture]), for the device to carry out.
//!
//! Everything a computer's agent does on the wire, the same way, so the
//! browser viewer and the app connect to it as to any computer: `h` for
//! being let in, `M`, `s`, `i`, `q`, `C`, chat. What it doesn't do (sound,
//! files, the clipboard, a second monitor) it leaves out, and says so in
//! its About.
//!
//! No platform code here: the device hands [Host] encoded H.264 frames
//! ([Host::frame]) and carries out its [HostEvent]s, so it runs (and is
//! tested) anywhere.

use std::collections::{HashSet, VecDeque};
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use str0m::IceConnectionState;
use str0m::change::SdpOffer;
use str0m::channel::ChannelId;
use str0m::format::Codec;
use str0m::media::{Frequency, MediaKind, MediaTime, Mid};
use str0m::{Event, Input};

use crate::host_files::{self, Scope, Shelf, Transfer};
use crate::identity::{self, Identity};
use crate::peer::{Bell, Peer};
use crate::wire::{self, About, ChatMessage, Hello, InputEvent, MonitorRect, Nav, Quality};

/// What the helper may do: the agent's rights (joining.rs).
pub mod rights {
    pub const CONTROL: u8 = 1;
    /// Files sent to the device, and what's shared there fetched.
    pub const FILES: u8 = 2;
}

/// A helper's offer, as the server passes it on (its `connect` message).
pub struct Request {
    pub offer: String,
    /// Who's connecting: their name and their device.
    pub by: String,
    /// Asked here before they're let in (always, for help).
    pub ask: bool,
    pub rights: u8,
    /// The server's relay and this connection's token there.
    pub relay: Option<(SocketAddr, String)>,
    /// The relay over a WebSocket, for a network that lets no UDP out.
    pub tunnel: Option<String>,
    /// Public address services, for a connection straight across the
    /// internet.
    pub stun: Vec<String>,
}

/// A touch, a swipe or a key, for the device to carry out. Places are
/// fractions (0..1) of the screen as it's sent.
#[derive(Debug, Clone, PartialEq)]
pub enum Gesture {
    Tap { x: f64, y: f64 },
    /// A press held, as for a menu (a right click too).
    LongPress { x: f64, y: f64, ms: u32 },
    /// A finger drawn along [points] over [ms].
    Swipe { points: Vec<(f64, f64)>, ms: u32 },
    /// Wheel notches at a place: down and right positive, as a wheel
    /// turns (the content moves up when it's turned down).
    Scroll { x: f64, y: f64, dx: i32, dy: i32 },
    /// Typed into whatever has the focus.
    Text(String),
    Key(Key),
}

/// The keys a phone has, or that typing needs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Key {
    Backspace,
    Enter,
    Back,
    Home,
    Recents,
    Notifications,
    QuickSettings,
}

/// What the device shows or does, from the session.
#[derive(Debug, Clone, PartialEq)]
pub enum HostEvent {
    /// Someone asks to see the screen: ask the person here ([Host::answer]),
    /// showing [code], which the helper sees too.
    Asking { by: String, code: String },
    /// Who's watching now (the server is told, for In Use), or nobody;
    /// nobody also withdraws an [HostEvent::Asking] (they gave up, or
    /// another device came instead). With whether they only watch (no
    /// control), which a viewer let straight back in may (as before).
    Watching(Option<String>, bool),
    Gesture(Gesture),
    /// A chat message from the helper: [id] made by their viewer (already
    /// acked to it, and each id told once), [at] in seconds since 1970, as
    /// it arrived here.
    Chat { id: String, from: String, text: String, at: u64 },
    /// The helper's viewer got [Host::chat]'s message [id] (show Sent).
    ChatAck { id: String },
    /// The helper was shown the message [id] from here, and every one
    /// before it (show Seen under the last of them).
    ChatSeen(String),
    /// The helper is typing a reply (true, said again every few seconds
    /// while they type) or stopped (false, also when their message comes).
    /// A true that isn't said again within 6 seconds is over.
    ChatTyping(bool),
    /// [Host::chat]'s message [id] went nowhere: nobody was watching.
    /// Keep it to send again when someone is ([HostEvent::Watching]).
    ChatUnsent(String),
    /// A file the helper sent, whole, at [path].
    Received { path: String },
    /// A file the helper started fetching from [path], told as it starts
    /// so the person sees it whether or not it's finished; [id] as in
    /// [HostEvent::Transfers].
    Fetched { id: u32, path: String },
    /// The files on their way now (none: all done), told as they start
    /// and end, and every [TRANSFERS_EVERY] as they go.
    Transfers(Vec<Transfer>),
    /// The person stopped [Transfer::id] [0] before it ended (a stop
    /// that came too late, after the end, isn't told).
    TransferStopped(u32),
    /// The helper points at [x], [y] (fractions of the screen): shown as a
    /// circle there for a moment. Whatever they may do, nothing's pressed.
    Point { x: f64, y: f64 },
    /// The helper draws on the screen (wire::InputEvent::Draw): its JSON,
    /// with "from" and "name" added, for the app's overlay. Watching only
    /// too: nothing is pressed.
    Draw(String),
}

/// The person here's answer to [HostEvent::Asking].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Allow {
    Yes,
    /// Let in to see, never to touch.
    ViewOnly,
    No,
}

/// An encoded picture: H.264 in Annex B, a keyframe with its SPS and PPS
/// before it.
pub struct Frame {
    pub data: Vec<u8>,
    pub key: bool,
    pub width: u32,
    pub height: u32,
}

enum Command {
    Arrival(Box<Arrival>),
    Frame(Frame),
    /// 10 ms of the device's sound in Opus, captured at [at], [samples]
    /// (per channel, at 48 kHz) in.
    #[cfg_attr(not(feature = "sound"), allow(dead_code))]
    Sound { packet: Vec<u8>, at: Instant, samples: u64 },
    Answer(Allow),
    Chat { id: String, from: String, text: String },
    ChatSeen(String),
    ChatTyping(bool),
    Files(Option<Scope>),
    StopTransfer(u32),
    About(About),
    Stop,
}

struct Arrival {
    peer: Peer,
    fingerprint: String,
    by: String,
    ask: bool,
    rights: u8,
    session: String,
}

/// A viewer let in lately, who's let straight back in after a dropped
/// connection, as they were: as long as the phone keeps its screen shared
/// for them (`_shareKept` in lib/features/help/help_session.dart). Later,
/// they ask again, and the person answers again.
pub const BACK_WITHIN: Duration = Duration::from_secs(30);
/// How long someone may wait to be let in.
const JOINING_WITHIN: Duration = Duration::from_secs(180);
/// A viewer heard nothing from this long is gone (as the agent's).
const SILENT: Duration = Duration::from_secs(30);
/// Sound as the agent sends it: 48 kHz stereo Opus in 10 ms packets.
#[cfg(feature = "sound")]
const SOUND_RATE: u32 = 48_000;
#[cfg(feature = "sound")]
const SOUND_FRAME: usize = 480 * 2;
/// Sound captured longer ago than this isn't worth sending (as the agent's).
const SOUND_STALE: Duration = Duration::from_millis(100);

/// The device's sound, encoded as it comes.
#[cfg(feature = "sound")]
struct SoundEncoder {
    encoder: opus2::Encoder,
    pending: Vec<i16>,
    samples: u64,
    out: Vec<u8>,
}

/// A files channel this full waits before more goes on it (as the agent's).
const FILES_BUFFER: usize = 2 * 1024 * 1024;
/// How often the viewer hears how the connection is doing; the app takes
/// 3.5 s without as a lost connection.
const QUALITY_EVERY: Duration = Duration::from_secs(2);
/// Keyframes asked of the device at most this often.
const KEYFRAME_EVERY: Duration = Duration::from_millis(500);
/// How often the person hears how far the files on their way have come.
const TRANSFERS_EVERY: Duration = Duration::from_millis(250);

/// A Get Help session's connections. Dropped, everything stops.
pub struct Host {
    commands: mpsc::Sender<Command>,
    events: Mutex<mpsc::Receiver<HostEvent>>,
    bell: Arc<Bell>,
    keyframe: Arc<AtomicBool>,
    identity: Identity,
    ip: String,
    thread: Mutex<Option<JoinHandle<()>>>,
    #[cfg(feature = "sound")]
    sound: Mutex<Option<SoundEncoder>>,
}

impl Host {
    /// Ready for a helper, known by [identity] (the one it enrolled with),
    /// telling them [about] this device, reached at [ip] on its network;
    /// [files], the folder files go to and come from (see [host_files]).
    pub fn start(identity: Identity, about: About, ip: String, files: Option<PathBuf>) -> Self {
        let (commands, rx) = mpsc::channel();
        let (events_tx, events) = mpsc::channel();
        let bell = Arc::new(Bell::new());
        let keyframe = Arc::new(AtomicBool::new(false));
        let own = identity.fingerprint();
        let (loop_bell, loop_keyframe) = (bell.clone(), keyframe.clone());
        let thread = std::thread::Builder::new()
            .name("periscope-help".into())
            .spawn(move || Session::new(rx, events_tx, loop_bell, loop_keyframe, about, own, files.map(Scope::own)).run())
            .expect("a thread");
        Self {
            commands,
            events: Mutex::new(events),
            bell,
            keyframe,
            identity,
            ip,
            thread: Mutex::new(Some(thread)),
            #[cfg(feature = "sound")]
            sound: Mutex::new(None),
        }
    }

    /// Answers a helper's offer (the server's `connect`): the answer to send
    /// back. The connection then forms on its own.
    pub fn open(&self, request: Request) -> Result<String> {
        let fingerprint = identity::sdp_fingerprint(&request.offer).context("the offer doesn't name one certificate")?;
        let offer = SdpOffer::from_sdp_string(&request.offer).context("not an SDP offer")?;
        // Known by the certificate the encryption holds it to, never only by
        // what its offer's text seems to say.
        if identity::offer_held_to(&offer).as_deref() != Some(fingerprint.as_str()) {
            anyhow::bail!("the offer names one certificate and connects with another");
        }
        let mut peer = Peer::reporting(&self.ip, Some(&self.identity), Some(Duration::from_millis(250)))?;
        if let Some((addr, token)) = &request.relay {
            peer.relay_through(*addr, token)?;
            if let Some(url) = request.tunnel.clone()
                && let Err(e) = peer.tunnel_to_relay(url)
            {
                tracing::info!("help: relay over a WebSocket not started: {e:#}");
            }
        }
        if !request.stun.is_empty() {
            peer.learn_public_address(&request.stun);
        }
        let answer = peer.rtc.sdp_api().accept_offer(offer)?.to_sdp_string();
        let session = identity::session_of(&request.offer, &answer);
        self.commands
            .send(Command::Arrival(Box::new(Arrival {
                peer,
                fingerprint,
                by: request.by,
                ask: request.ask,
                rights: request.rights,
                session,
            })))
            .context("the help session has ended")?;
        self.bell.ring();
        Ok(answer)
    }

    /// A picture from the device's encoder.
    pub fn frame(&self, frame: Frame) {
        if self.commands.send(Command::Frame(frame)).is_ok() {
            self.bell.ring();
        }
    }

    /// The device's sound: 16-bit stereo at 48 kHz, interleaved, as it's
    /// captured (any amount), sent in 10 ms Opus packets.
    #[cfg(feature = "sound")]
    pub fn sound(&self, pcm: &[i16]) {
        let mut guard = self.sound.lock().unwrap();
        if guard.is_none() {
            let made = opus2::Encoder::new(SOUND_RATE, opus2::Channels::Stereo, opus2::Application::LowDelay).and_then(|mut e| {
                e.set_bitrate(opus2::Bitrate::Bits(128_000))?;
                Ok(e)
            });
            match made {
                Ok(encoder) => *guard = Some(SoundEncoder { encoder, pending: Vec::new(), samples: 0, out: vec![0; 4000] }),
                Err(e) => {
                    tracing::warn!("help: no sound encoder: {e}");
                    return;
                }
            }
        }
        let Some(s) = guard.as_mut() else { return };
        s.pending.extend_from_slice(pcm);
        let now = Instant::now();
        while s.pending.len() >= SOUND_FRAME {
            let frame: Vec<i16> = s.pending.drain(..SOUND_FRAME).collect();
            let samples = s.samples;
            s.samples += (SOUND_FRAME / 2) as u64;
            let Ok(n) = s.encoder.encode(&frame, &mut s.out) else { continue };
            let packet = s.out[..n].to_vec();
            if self.commands.send(Command::Sound { packet, at: now, samples }).is_ok() {
                self.bell.ring();
            }
        }
    }

    /// Whether the encoder should make its next frame a keyframe (asked
    /// once: taken).
    pub fn take_keyframe_wish(&self) -> bool {
        self.keyframe.swap(false, Ordering::AcqRel)
    }

    pub fn answer(&self, allow: Allow) {
        self.send(Command::Answer(allow));
    }

    /// A chat message from the person here, [id] made by the caller and
    /// unique in the session: [HostEvent::ChatAck] with it when the
    /// helper's viewer has it, [HostEvent::ChatUnsent] when nobody is
    /// watching (nothing is kept here).
    pub fn chat(&self, id: String, from: String, text: String) {
        self.send(Command::Chat { id, from, text });
    }

    /// The person here was shown the helper's message [id] (and every one
    /// before it): the helper sees Seen. Say it once per newest message.
    pub fn chat_seen(&self, id: String) {
        self.send(Command::ChatSeen(id));
    }

    /// The person here is typing a reply (true, at most every 3 seconds
    /// while they type) or stopped (false, once: on clearing the box or
    /// sending).
    pub fn chat_typing(&self, on: bool) {
        self.send(Command::ChatTyping(on));
    }

    /// What the helper may reach of the device's files, changed (the phone's
    /// storage shared, or not): from their next request on.
    pub fn set_files(&self, scope: Option<Scope>) {
        self.send(Command::Files(scope));
    }

    /// The person here stops a file on its way ([HostEvent::Transfers]):
    /// the helper is told.
    pub fn stop_transfer(&self, id: u32) {
        self.send(Command::StopTransfer(id));
    }

    /// What the helper is told of this device, changed (control turned on
    /// or off): told again.
    pub fn set_about(&self, about: About) {
        self.send(Command::About(about));
    }

    /// The next thing to show or do, waiting up to [wait].
    pub fn next_event(&self, wait: Duration) -> Option<HostEvent> {
        self.events.lock().unwrap().recv_timeout(wait).ok()
    }

    pub fn stop(&self) {
        self.send(Command::Stop);
        if let Some(t) = self.thread.lock().unwrap().take() {
            let _ = t.join();
        }
    }

    fn send(&self, c: Command) {
        if self.commands.send(c).is_ok() {
            self.bell.ring();
        }
    }
}

impl Drop for Host {
    fn drop(&mut self) {
        self.stop();
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
    /// Connected, its input channel not open yet.
    Joining,
    /// The person here is being asked.
    Asking,
    In,
}

struct Viewer {
    peer: Peer,
    fingerprint: String,
    by: String,
    /// Which tab or app session of the helper's device it is ("i=" in the
    /// input channel's name), and whether its person said to take over
    /// from whoever is watching ("take=1", or "T 1" when asked).
    instance: String,
    take: bool,
    /// Told someone else is watching (Hello::Busy), waiting for its person.
    busy_told: bool,
    ask: bool,
    rights: u8,
    session: String,
    since: Instant,
    stage: Stage,
    mid: Option<Mid>,
    channel: Option<ChannelId>,
    connected: bool,
    /// Told it's watching, with the monitors and About.
    introduced: bool,
    told_size: Option<(u32, u32)>,
    sent_size: Option<(u32, u32)>,
    other_format: bool,
    /// Waiting for a keyframe before anything else is sent it.
    needs_key: bool,
    quality_at: Instant,
    window: (Instant, u32, u64),
    rtt: Option<u32>,
    loss: u32,
    touches: Touches,
    chats: HashSet<String>,
    /// Its files channel, and what's being sent on it.
    files: Option<ChannelId>,
    shelf: Option<Shelf>,
    /// What the channel had no room for, sent first, in order, next time.
    held: VecDeque<host_files::Out>,
    /// Its sound track; whether it wants sound ("a"), and whether its
    /// window's out of sight ("p").
    sound: Option<Mid>,
    hears: bool,
    paused: bool,
}

struct Session {
    commands: mpsc::Receiver<Command>,
    events: mpsc::Sender<HostEvent>,
    bell: Arc<Bell>,
    keyframe: Arc<AtomicBool>,
    keyframe_at: Option<Instant>,
    about: About,
    own: String,
    files: Option<Scope>,
    viewer: Option<Viewer>,
    /// A newcomer while someone watches, kept beside them until it's known
    /// whether it's the same helper back on a new connection (in at once,
    /// in their place, without a word to the old one) or someone else (or
    /// the same helper's other tab), who takes over only once its person
    /// says to and the person here lets it in. Until then the one watching
    /// goes on as they were.
    next: Option<Viewer>,
    /// Taken over from lately, by (fingerprint, by, instance), and when: not
    /// let back in by connecting again by itself while another watches.
    replaced: Vec<((String, String, String), Instant)>,
    /// Let in lately: (fingerprint, by, rights, when).
    lately: VecDeque<(String, String, u8, Instant)>,
    /// What helpers made in the phone's files where the rest is read
    /// only, theirs still when they connect again.
    made: host_files::Remembered,
    /// The files on their way the person was last told of, and when.
    told_transfers: (Vec<Transfer>, Instant),
    start: Instant,
    stopping: bool,
}

impl Session {
    fn new(
        commands: mpsc::Receiver<Command>,
        events: mpsc::Sender<HostEvent>,
        bell: Arc<Bell>,
        keyframe: Arc<AtomicBool>,
        about: About,
        own: String,
        files: Option<Scope>,
    ) -> Self {
        Self {
            files,
            commands,
            events,
            bell,
            keyframe,
            keyframe_at: None,
            about,
            own,
            viewer: None,
            next: None,
            replaced: Vec::new(),
            lately: VecDeque::new(),
            made: host_files::Remembered::default(),
            told_transfers: (Vec::new(), Instant::now()),
            start: Instant::now(),
            stopping: false,
        }
    }

    fn run(mut self) {
        while !self.stopping {
            if self.viewer.is_some() {
                self.step();
                self.step_next();
                while let Ok(c) = self.commands.try_recv() {
                    self.command(c);
                }
            } else {
                self.bell.set(None);
                match self.commands.recv_timeout(Duration::from_millis(500)) {
                    Ok(c) => self.command(c),
                    Err(mpsc::RecvTimeoutError::Timeout) => {}
                    Err(mpsc::RecvTimeoutError::Disconnected) => break,
                }
            }
        }
        if let Some(mut v) = self.viewer.take() {
            send(&mut v, &wire::ended_message("ended"));
            let _ = v.peer.run_until(Instant::now() + Duration::from_millis(50));
        }
    }

    fn emit(&self, e: HostEvent) {
        let _ = self.events.send(e);
    }

    fn wish_keyframe(&mut self) {
        let now = Instant::now();
        if self.keyframe_at.is_none_or(|at| now.duration_since(at) >= KEYFRAME_EVERY) {
            self.keyframe_at = Some(now);
            self.keyframe.store(true, Ordering::Release);
        }
    }

    fn command(&mut self, c: Command) {
        match c {
            Command::Arrival(a) => self.arrive(*a),
            Command::Frame(f) => self.frame(f),
            Command::Sound { packet, at, samples } => self.sound(packet, at, samples),
            Command::Answer(allow) => self.answered(allow),
            Command::Chat { id, from, text } => {
                if let Some(v) = self.viewer.as_mut().filter(|v| v.stage == Stage::In) {
                    // Seconds, as viewers read it (milliseconds showed a
                    // time thousands of years on).
                    send(v, &wire::chat_message(&ChatMessage { id, from, text, at: now_secs() }));
                } else {
                    self.emit(HostEvent::ChatUnsent(id));
                }
            }
            Command::ChatSeen(id) => {
                if let Some(v) = self.viewer.as_mut().filter(|v| v.stage == Stage::In) {
                    send(v, &wire::chat_seen(&id));
                }
            }
            Command::ChatTyping(on) => {
                if let Some(v) = self.viewer.as_mut().filter(|v| v.stage == Stage::In) {
                    send(v, &wire::chat_typing(on));
                }
            }
            Command::About(about) => {
                self.about = about;
                if let Some(v) = self.viewer.as_mut().filter(|v| v.introduced) {
                    let line = wire::about_message(&about_for(&self.about, v.rights));
                    send(v, &line);
                }
            }
            Command::Files(scope) => {
                self.files = scope;
                if let Some(v) = self.viewer.as_mut().filter(|v| v.files.is_some() && v.rights & rights::FILES != 0) {
                    // What was under way was under the old scope.
                    v.held.clear();
                    v.shelf = shelf_for(self.files.as_ref(), &self.made);
                }
                self.tell_transfers(true);
            }
            Command::StopTransfer(id) => {
                if let Some(v) = self.viewer.as_mut()
                    && let Some(out) = v.shelf.as_mut().and_then(|s| s.stop(id))
                {
                    send_file(v, out);
                    self.emit(HostEvent::TransferStopped(id));
                }
                self.tell_transfers(true);
            }
            Command::Stop => self.stopping = true,
        }
    }

    fn arrive(&mut self, a: Arrival) {
        let v = Self::viewer_of(a);
        // Someone watching: the newcomer waits beside them (see [next]).
        if self.viewer.as_ref().is_some_and(|old| old.stage == Stage::In) {
            if let Some(mut before) = self.next.replace(v) {
                tracing::info!("help: a newer connection in place of one still waiting");
                send(&mut before, &wire::ended_message("replaced"));
                // The person was being asked about that one: the question
                // goes, rather than an answer to it going nowhere.
                if before.stage == Stage::Asking
                    && let Some(w) = self.viewer.as_ref()
                {
                    self.emit(HostEvent::Watching(Some(w.by.clone()), w.rights & rights::CONTROL == 0));
                }
            }
            return;
        }
        // One helper at a time: a new connection replaces one still
        // joining or being asked about. Another device is told; the same
        // one trying again has given up on its earlier try.
        if let Some(mut old) = self.viewer.take() {
            if old.fingerprint != v.fingerprint || old.by != v.by {
                send(&mut old, &wire::ended_message("replaced"));
                let _ = old.peer.run_until(Instant::now() + Duration::from_millis(50));
            }
            if matches!(old.stage, Stage::In | Stage::Asking) {
                self.emit(HostEvent::Watching(None, false));
            }
        }
        self.take_in(v);
    }

    /// [v] is the one connected now.
    fn take_in(&mut self, mut v: Viewer) {
        match v.peer.waker() {
            Ok(w) => self.bell.set(Some(w)),
            Err(e) => tracing::warn!("help: no waker: {e:#}"),
        }
        let door = v.channel.is_some() && v.stage == Stage::Joining;
        self.viewer = Some(v);
        // Its channel opened while it waited beside another: through its
        // door now.
        if door {
            self.door();
        }
    }

    fn viewer_of(a: Arrival) -> Viewer {
        let now = Instant::now();
        Viewer {
            peer: a.peer,
            fingerprint: a.fingerprint,
            by: a.by,
            instance: String::new(),
            take: false,
            busy_told: false,
            ask: a.ask,
            rights: a.rights,
            session: a.session,
            since: now,
            stage: Stage::Joining,
            mid: None,
            channel: None,
            connected: false,
            introduced: false,
            told_size: None,
            sent_size: None,
            other_format: false,
            needs_key: true,
            quality_at: now,
            window: (now, 0, 0),
            rtt: None,
            loss: 0,
            touches: Touches::default(),
            chats: HashSet::new(),
            files: None,
            shelf: None,
            held: VecDeque::new(),
            sound: None,
            hears: true,
            paused: false,
        }
    }

    /// The newcomer beside the one watching: its connection looked after,
    /// and once its channel says who it is, decided on ([Newcomer]).
    fn step_next(&mut self) {
        let Some(n) = self.next.as_mut() else { return };
        let events = match n.peer.step(Instant::now() + Duration::from_millis(2)) {
            Ok(e) => e,
            Err(e) => {
                tracing::info!("help: a newcomer's connection failed: {e:#}");
                return self.next_gone();
            }
        };
        if n.connected && n.peer.silent_for() > SILENT {
            return self.next_gone();
        }
        // Waited too long beside the one watching: told so (nobody
        // answered), not dropped without a word.
        if n.since.elapsed() > JOINING_WITHIN {
            tracing::info!("help: a newcomer waited too long");
            send(n, &wire::ended_message("unanswered"));
            let _ = n.peer.run_until(Instant::now() + Duration::from_millis(200));
            return self.next_gone();
        }
        let mut decide = false;
        for e in events {
            let Some(n) = self.next.as_mut() else { return };
            match e {
                Event::MediaAdded(m) if m.kind == MediaKind::Video => n.mid = Some(m.mid),
                Event::MediaAdded(m) if m.kind == MediaKind::Audio => n.sound = Some(m.mid),
                Event::Connected => n.connected = true,
                Event::ChannelOpen(id, label) if label == "files" => n.files = Some(id),
                Event::ChannelOpen(_, label) if label == "moves" => {}
                Event::ChannelOpen(id, label) => {
                    n.channel = Some(id);
                    let (instance, take) = label_says(&label);
                    n.instance = instance;
                    n.take = take;
                    decide = true;
                }
                Event::ChannelData(d) if Some(d.id) == n.channel && !d.binary => {
                    let text = String::from_utf8_lossy(&d.data);
                    if text.lines().any(|l| l == wire::TAKE) {
                        n.take = true;
                        decide = true;
                    }
                    if text.lines().filter_map(wire::parse).any(|ev| matches!(ev, InputEvent::Leaving(_))) {
                        return self.next_gone();
                    }
                }
                Event::IceConnectionStateChange(IceConnectionState::Disconnected) => return self.next_gone(),
                Event::ChannelClose(id) if Some(id) == n.channel => return self.next_gone(),
                _ => {}
            }
        }
        if decide {
            self.decide_next();
        }
    }

    /// The newcomer went (or gave up) while it waited: the one watching
    /// goes on; a question about it, put to the person here, goes too.
    fn next_gone(&mut self) {
        if let Some(n) = self.next.take()
            && n.stage == Stage::Asking
            && let Some(v) = self.viewer.as_ref()
        {
            self.emit(HostEvent::Watching(Some(v.by.clone()), v.rights & rights::CONTROL == 0));
        }
    }

    fn decide_next(&mut self) {
        let (Some(n), Some(old)) = (self.next.as_mut(), self.viewer.as_ref()) else { return };
        self.replaced.retain(|(_, at)| at.elapsed() < REPLACED_FOR);
        let key = (n.fingerprint.clone(), n.by.clone(), n.instance.clone());
        let was_replaced = self.replaced.iter().any(|(k, _)| *k == key);
        let locked = !may_take_over(n.rights, old.rights);
        match newcomer(&old.fingerprint, &old.by, &old.instance, &n.fingerprint, &n.by, &n.instance, n.take, was_replaced, locked) {
            Newcomer::Back => {
                tracing::info!("help: the helper back on a new connection");
                let n = self.next.take().unwrap();
                self.give_way(false);
                self.take_in(n);
            }
            Newcomer::Ask { same, locked } => {
                if !n.busy_told {
                    n.busy_told = true;
                    let who = old.by.clone();
                    send(n, &wire::hello_message(&Hello::Busy { same, locked, who, joinable: false, manage: false, one: true }));
                }
            }
            Newcomer::Refused => {
                tracing::info!("help: an older viewer that may not take over: turned away");
                send(n, &wire::hello_message(&Hello::Denied));
                let _ = n.peer.run_until(Instant::now() + Duration::from_millis(200));
                self.next = None;
            }
            Newcomer::Replaced { same } => {
                tracing::info!("help: one taken over from connected again by itself: told so");
                send(n, &wire::ended_message(if same { "replaced tab" } else { "replaced" }));
                let _ = n.peer.run_until(Instant::now() + Duration::from_millis(200));
                self.next = None;
            }
            Newcomer::Door => {
                self.replaced.retain(|(k, _)| *k != key);
                if n.stage != Stage::Joining {
                    return;
                }
                // Let in lately, as the same person: no question.
                let now = Instant::now();
                self.lately.retain(|(.., at)| now.duration_since(*at) < BACK_WITHIN);
                if !n.ask || self.lately.iter().any(|(f, by, ..)| *f == n.fingerprint && *by == n.by) {
                    let n = self.next.take().unwrap();
                    self.give_way(true);
                    self.take_in(n);
                    return;
                }
                n.stage = Stage::Asking;
                send(n, &wire::hello_message(&Hello::Wait));
                let code = identity::pairing_code(&self.own, &n.fingerprint, &n.session);
                let by = n.by.clone();
                self.emit(HostEvent::Asking { by, code });
            }
        }
    }

    /// The one watching gives way to the newcomer: told so when it's
    /// someone else ([tell]), and kept from taking it back by itself.
    fn give_way(&mut self, tell: bool) {
        let Some(mut old) = self.viewer.take() else { return };
        if old.stage == Stage::In {
            // Back within the moment counts from now, as on a drop.
            left_now(&mut self.lately, &old.fingerprint, &old.by, Instant::now());
        }
        if tell {
            let same = self.next.as_ref().is_some_and(|n| n.fingerprint == old.fingerprint);
            self.replaced.push(((old.fingerprint.clone(), old.by.clone(), old.instance.clone()), Instant::now()));
            send(&mut old, &wire::ended_message(if same { "replaced tab" } else { "replaced" }));
            let _ = old.peer.run_until(Instant::now() + Duration::from_millis(200));
        }
        if matches!(old.stage, Stage::In | Stage::Asking) {
            self.emit(HostEvent::Watching(None, false));
        }
    }

    fn answered(&mut self, allow: Allow) {
        // The question was about a newcomer beside the one watching.
        if self.next.as_ref().is_some_and(|n| n.stage == Stage::Asking) {
            if allow == Allow::No {
                if let Some(n) = self.next.as_mut() {
                    send(n, &wire::hello_message(&Hello::Denied));
                    let _ = n.peer.run_until(Instant::now() + Duration::from_millis(200));
                }
                return self.next_gone();
            }
            if allow == Allow::ViewOnly
                && let Some(n) = self.next.as_mut()
            {
                n.rights = 0;
            }
            self.give_way(true);
            let n = self.next.take().unwrap();
            self.take_in(n);
            return self.let_in();
        }
        let Some(v) = self.viewer.as_mut().filter(|v| v.stage == Stage::Asking) else { return };
        match allow {
            Allow::No => {
                send(v, &wire::hello_message(&Hello::Denied));
                let _ = v.peer.run_until(Instant::now() + Duration::from_millis(200));
                self.viewer = None;
            }
            Allow::Yes | Allow::ViewOnly => {
                if allow == Allow::ViewOnly {
                    v.rights = 0;
                }
                self.let_in();
            }
        }
    }

    fn let_in(&mut self) {
        let Some(v) = self.viewer.as_mut() else { return };
        v.stage = Stage::In;
        send(v, &wire::hello_message(&Hello::Ok));
        let entry = (v.fingerprint.clone(), v.by.clone(), v.rights, Instant::now());
        self.lately.retain(|(f, ..)| *f != entry.0);
        self.lately.push_back(entry);
        self.introduce();
    }

    /// Told it's in: the monitor, this device, no pointer of its own. Once
    /// the media and the channel are both there.
    fn introduce(&mut self) {
        let Some(v) = self.viewer.as_mut() else { return };
        if v.introduced || v.stage != Stage::In || v.channel.is_none() || !v.connected {
            return;
        }
        v.introduced = true;
        if let Some((w, h)) = v.sent_size.or(v.told_size) {
            send(v, &wire::monitors_message(&[MonitorRect { x: 0, y: 0, width: w, height: h }]));
        }
        let about = wire::about_message(&about_for(&self.about, v.rights));
        send(v, &about);
        send_binary(v, &wire::cursor_message(None));
        v.needs_key = true;
        let by = v.by.clone();
        let view_only = v.rights & rights::CONTROL == 0;
        self.emit(HostEvent::Watching(Some(by), view_only));
        self.wish_keyframe();
    }

    fn sound(&mut self, packet: Vec<u8>, at: Instant, samples: u64) {
        let Some(v) = self.viewer.as_mut() else { return };
        if v.stage != Stage::In || !v.connected || !v.hears || v.paused || at.elapsed() > SOUND_STALE {
            return;
        }
        let Some(mid) = v.sound else { return };
        let Some(writer) = v.peer.rtc.writer(mid) else { return };
        let Some(pt) = writer.payload_params().find(|p| p.spec().codec == Codec::Opus).map(|p| p.pt()) else { return };
        if let Err(e) = writer.write(pt, at, MediaTime::new(samples, Frequency::FORTY_EIGHT_KHZ), packet) {
            tracing::debug!("help: sound not sent: {e}");
        }
        let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
    }

    fn frame(&mut self, f: Frame) {
        let Some(v) = self.viewer.as_mut() else { return };
        if v.stage != Stage::In || !v.connected {
            return;
        }
        let Some(mid) = v.mid else { return };
        if v.needs_key && !f.key {
            self.wish_keyframe();
            return;
        }
        let Some(v) = self.viewer.as_mut() else { return };
        v.needs_key = false;
        // The size before the first frame of each: the viewer is told the
        // real size (decoders round it up), and the monitor with it.
        if v.told_size != Some((f.width, f.height)) {
            send(v, &wire::screen_size(f.width, f.height));
            send(v, &wire::monitors_message(&[MonitorRect { x: 0, y: 0, width: f.width, height: f.height }]));
            v.told_size = Some((f.width, f.height));
        }
        let size = (f.width, f.height);
        if v.sent_size.is_some_and(|was| was != size) {
            v.other_format = !v.other_format;
        }
        v.sent_size = Some(size);
        let Some(writer) = v.peer.rtc.writer(mid) else { return };
        // H.264 as offered, in packets of any size (mode 1); with two such
        // formats, each new size (a turn of the phone) on the other, so the
        // browser decodes it fresh (as the agent does).
        let mut formats: Vec<_> = writer
            .payload_params()
            .filter(|p| p.spec().codec == Codec::H264 && p.spec().format.packetization_mode != Some(0))
            .map(|p| (p.spec().format.profile_level_id.map(|id| id >> 16), p.pt()))
            .collect();
        formats.sort_by_key(|(profile, _)| std::cmp::Reverse(*profile));
        let Some(&(_, pt)) = formats.get(usize::from(v.other_format)).or(formats.first()) else {
            tracing::warn!("help: the viewer offered no H.264");
            return;
        };
        let now = Instant::now();
        let rtp = now.duration_since(self.start).as_micros() as u64 * 9 / 100;
        // Without the filler a constant bitrate pads with: it shows nothing.
        let data = crate::record::without_filler(f.data, false);
        let bytes = data.len() as u64;
        if let Err(e) = writer.write(pt, now, MediaTime::from_90khz(rtp), data) {
            tracing::debug!("help: send failed: {e}");
        }
        v.window.1 += 1;
        v.window.2 += bytes;
        let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
    }

    fn step(&mut self) {
        let (events, gone) = {
            let Some(v) = self.viewer.as_mut() else { return };
            let deadline = Instant::now() + Duration::from_millis(20);
            let events = match v.peer.step(deadline) {
                Ok(e) => e,
                Err(e) => {
                    tracing::info!("help: connection failed: {e:#}");
                    return self.drop_viewer();
                }
            };
            let now = Instant::now();
            let gone = (v.connected && v.peer.silent_for() > SILENT)
                || (v.stage != Stage::In && now.duration_since(v.since) > JOINING_WITHIN);
            (events, gone)
        };
        if gone {
            return self.drop_viewer();
        }
        let mut leaving = false;
        for e in events {
            let Some(v) = self.viewer.as_mut() else { return };
            match e {
                Event::MediaAdded(m) if m.kind == MediaKind::Video => v.mid = Some(m.mid),
                Event::MediaAdded(m) if m.kind == MediaKind::Audio => v.sound = Some(m.mid),
                Event::Connected => v.connected = true,
                Event::KeyframeRequest(_) => {
                    if v.stage == Stage::In {
                        self.keyframe_owed();
                    }
                }
                Event::MediaEgressStats(s) if Some(s.mid) == v.mid => {
                    v.rtt = s.rtt.map(|d| d.as_millis() as u32);
                    v.loss = (s.loss.unwrap_or(0.0) * 1000.0) as u32;
                }
                Event::ChannelOpen(id, label) if label == "files" => {
                    v.files = Some(id);
                    // Only for a helper let in with files, once let in.
                    if v.rights & rights::FILES != 0 {
                        v.shelf = shelf_for(self.files.as_ref(), &self.made);
                    }
                }
                Event::ChannelOpen(_, label) if label == "moves" => {}
                Event::ChannelOpen(id, label) => self.channel_open(id, &label),
                Event::ChannelData(d) if Some(d.id) == v.files => {
                    // Checked every time: View Only (or a return with less)
                    // takes files away after the channel opened.
                    let allowed = v.stage == Stage::In && v.rights & rights::FILES != 0;
                    let reply = match v.shelf.as_mut().filter(|_| allowed) {
                        Some(shelf) if d.binary => shelf.binary(&d.data),
                        Some(shelf) => std::str::from_utf8(&d.data).ok().and_then(|t| shelf.text(t)),
                        None => None,
                    };
                    if let Some(out) = reply {
                        send_file(v, out);
                    }
                }
                Event::ChannelData(d) if !d.binary => {
                    if let Ok(text) = std::str::from_utf8(&d.data) {
                        leaving |= self.lines(text);
                    }
                }
                Event::IceConnectionStateChange(IceConnectionState::Disconnected) => leaving = true,
                Event::ChannelClose(id) if Some(id) == v.channel => leaving = true,
                _ => {}
            }
        }
        if leaving || self.viewer.is_none() {
            return self.drop_viewer();
        }
        self.introduce();
        self.files_out();
        self.tick(Instant::now());
    }

    /// Files being fetched sent on while there's room, and files that came
    /// in told.
    fn files_out(&mut self) {
        let Some(v) = self.viewer.as_mut() else { return };
        let mut received = Vec::new();
        let mut fetched = Vec::new();
        if v.rights & rights::FILES == 0 {
            // Files taken away: nothing more goes out, nothing half-done stays.
            v.shelf = None;
            v.held.clear();
        }
        if let (Some(id), Some(shelf)) = (v.files, v.shelf.as_mut()) {
            while !v.held.is_empty() || shelf.reading() {
                let room = v.peer.rtc.channel(id).is_some_and(|mut ch| ch.buffered_amount() < FILES_BUFFER);
                if !room {
                    break;
                }
                let Some(out) = v.held.pop_front().or_else(|| shelf.next_chunk()) else { break };
                if let Err(out) = write_file(&mut v.peer, id, out) {
                    v.held.push_front(out);
                    break;
                }
            }
            received = shelf.take_received();
            fetched = shelf.take_fetched();
        }
        for path in received {
            self.emit(HostEvent::Received { path: path.display().to_string() });
        }
        for (id, path) in fetched {
            self.emit(HostEvent::Fetched { id, path: path.display().to_string() });
        }
        self.tell_transfers(false);
    }

    /// The person told of the files on their way: at once when one started,
    /// ended or was stopped ([now]), else at most every [TRANSFERS_EVERY].
    fn tell_transfers(&mut self, now: bool) {
        let list = self.viewer.as_ref().and_then(|v| v.shelf.as_ref()).map(Shelf::transfers).unwrap_or_default();
        let (told, at) = &self.told_transfers;
        if list == *told {
            return;
        }
        let same_files = list.len() == told.len() && list.iter().zip(told).all(|(a, b)| a.id == b.id);
        if !now && same_files && at.elapsed() < TRANSFERS_EVERY {
            return;
        }
        self.told_transfers = (list.clone(), Instant::now());
        self.emit(HostEvent::Transfers(list));
    }

    fn keyframe_owed(&mut self) {
        if let Some(v) = self.viewer.as_mut() {
            v.needs_key = false;
        }
        self.wish_keyframe();
    }

    fn channel_open(&mut self, id: ChannelId, label: &str) {
        let Some(v) = self.viewer.as_mut() else { return };
        v.channel = Some(id);
        (v.instance, v.take) = label_says(label);
        self.door();
    }

    /// The way in, once its channel is open: straight back in, asked
    /// about, or in.
    fn door(&mut self) {
        let Some(v) = self.viewer.as_mut() else { return };
        if v.stage != Stage::Joining {
            return;
        }
        // Let in lately, as the same device and by the same person: straight
        // back in after a dropped connection, as they were.
        let now = Instant::now();
        self.lately.retain(|(.., at)| now.duration_since(*at) < BACK_WITHIN);
        if let Some(&(_, _, rights, _)) = self.lately.iter().find(|(f, by, ..)| *f == v.fingerprint && *by == v.by) {
            // What both allow: rights are flags, not an order.
            v.rights &= rights;
            return self.let_in();
        }
        if v.ask {
            v.stage = Stage::Asking;
            send(v, &wire::hello_message(&Hello::Wait));
            let code = identity::pairing_code(&self.own, &v.fingerprint, &v.session);
            let by = v.by.clone();
            self.emit(HostEvent::Asking { by, code });
        } else {
            self.let_in();
        }
    }

    /// The viewer's lines. Whether it's leaving on purpose.
    fn lines(&mut self, text: &str) -> bool {
        let Some(v) = self.viewer.as_mut() else { return false };
        let mut gestures = Vec::new();
        let mut chats = Vec::new();
        let mut live = Vec::new();
        let mut points = Vec::new();
        let mut draws = Vec::new();
        let mut leaving = false;
        let now = Instant::now();
        for ev in text.lines().filter_map(wire::parse) {
            match ev {
                InputEvent::Leaving(_) => leaving = true,
                InputEvent::Sound(on) => v.hears = on,
                InputEvent::Point { x, y } if v.stage == Stage::In => points.push((x, y)),
                InputEvent::Draw(json) if v.stage == Stage::In => draws.push(json),
                InputEvent::Paused(p) => v.paused = p,
                InputEvent::Chat { id, text } if v.stage == Stage::In => {
                    send(v, &wire::chat_ack(&id));
                    if v.chats.insert(id.clone()) {
                        chats.push((id, text));
                    }
                }
                InputEvent::ChatAck(id) if v.stage == Stage::In => live.push(HostEvent::ChatAck { id }),
                InputEvent::ChatSeen(id) if v.stage == Stage::In => live.push(HostEvent::ChatSeen(id)),
                InputEvent::ChatTyping(on) if v.stage == Stage::In => live.push(HostEvent::ChatTyping(on)),
                ev if v.stage == Stage::In && v.rights & rights::CONTROL != 0 => v.touches.input(&ev, now, &mut gestures),
                _ => {}
            }
        }
        v.touches.flush_text(&mut gestures);
        let from = v.by.clone();
        for g in gestures {
            self.emit(HostEvent::Gesture(g));
        }
        for e in live {
            self.emit(e);
        }
        let at = now_secs();
        for (id, text) in chats {
            self.emit(HostEvent::Chat { id, from: from.clone(), text, at });
        }
        for json in draws {
            self.emit(HostEvent::Draw(wire::drawn_by(&json, "helper", &from)));
        }
        // Only the last of a burst: one circle, where they ended up.
        if let Some(&(x, y)) = points.last() {
            self.emit(HostEvent::Point { x, y });
        }
        leaving
    }

    /// Each turn: wheel notches gathered into one scroll, and how the
    /// connection is doing.
    fn tick(&mut self, now: Instant) {
        let Some(v) = self.viewer.as_mut() else { return };
        let mut gestures = Vec::new();
        v.touches.flush_wheel(now, &mut gestures);
        if v.stage == Stage::In && v.introduced && now.duration_since(v.quality_at) >= QUALITY_EVERY {
            v.quality_at = now;
            let (since, frames, bytes) = v.window;
            let secs = now.duration_since(since).as_secs_f64().max(0.001);
            v.window = (now, 0, 0);
            let fps = (f64::from(frames) / secs).round() as u32;
            let kbps = (bytes as f64 * 8.0 / secs / 1000.0).round() as u32;
            let level = if v.loss > 50 {
                "poor"
            } else if v.loss > 10 || v.rtt.is_some_and(|r| r > 150) {
                "fair"
            } else {
                "good"
            };
            let q = Quality {
                level: level.to_owned(),
                rtt: v.rtt,
                loss: v.loss,
                kbps,
                full_kbps: kbps,
                fps,
                full_fps: fps,
                side: None,
                path: v.peer.path().to_owned(),
            };
            send(v, &wire::quality_message(&q));
        }
        for g in gestures {
            self.emit(HostEvent::Gesture(g));
        }
    }

    fn drop_viewer(&mut self) {
        if let Some(v) = self.viewer.take()
            && matches!(v.stage, Stage::In | Stage::Asking)
        {
            // Back within the moment counts from now, when they dropped.
            if v.stage == Stage::In {
                left_now(&mut self.lately, &v.fingerprint, &v.by, Instant::now());
            }
            self.emit(HostEvent::Watching(None, false));
        }
        // Gone with the helper: whatever was on its way.
        self.tell_transfers(true);
        self.bell.set(None);
        // Someone waiting beside them: nobody's in their way now.
        if let Some(n) = self.next.take() {
            self.take_in(n);
        }
    }
}

fn now_secs() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_secs()
}

/// [about] as this viewer may use it: control left out of what a
/// view-only helper is told it can do.
fn about_for(about: &About, rights: u8) -> About {
    let mut a = about.clone();
    // This host says Sent, Seen and typing ([Host::chat_seen] and the rest).
    a.chat_live = a.chat;
    if rights & rights::CONTROL == 0 && !a.limits.iter().any(|l| l == "control") {
        a.limits.push("control".to_owned());
    }
    if rights & rights::FILES == 0 {
        a.files = false;
        if !a.limits.iter().any(|l| l == "files") {
            a.limits.push("files".to_owned());
        }
    }
    a
}

/// An answer or a piece of a file, on the viewer's files channel.
/// How long a helper taken over from is kept from taking it back by itself.
const REPLACED_FOR: Duration = Duration::from_secs(600);

/// What a viewer's input channel's name says: which tab or app session it
/// is ("i="), and whether its person said to take over ("take=1").
fn label_says(label: &str) -> (String, bool) {
    let mut instance = String::new();
    let mut take = false;
    if let Some((_, query)) = label.split_once('?') {
        for pair in query.split(['&', '?']) {
            match pair.split_once('=') {
                Some(("i", id)) if id.len() <= 64 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') => instance = id.to_owned(),
                Some(("take", "1")) => take = true,
                _ => {}
            }
        }
    }
    (instance, take)
}

/// A newcomer while a helper watches, once its channel says who it is.
#[derive(Debug, PartialEq, Eq)]
enum Newcomer {
    /// The same helper, same tab, on a new connection (another network, a
    /// stuck picture): in at once, in place of the old, nobody told.
    Back,
    /// Someone else, or the same helper's other tab: its person is asked
    /// first (Hello::Busy), [same] when it's the same device; [locked]
    /// when it may do less than the one watching, and waits for them.
    Ask { same: bool, locked: bool },
    /// A viewer from before tab names (it can't be asked) that may do less
    /// than the one watching: turned away.
    Refused,
    /// One taken over from lately, connecting again by itself: told again.
    Replaced { same: bool },
    /// Its person said to take over: through its door (the person here
    /// asked, as ever), and the one watching gives way once it's let in.
    Door,
}

/// Whether a newcomer may take over from the helper watching: never one
/// who may do less there (watching only over control, no files over files).
fn may_take_over(new_rights: u8, watcher_rights: u8) -> bool {
    watcher_rights & !new_rights & (rights::CONTROL | rights::FILES) == 0
}

#[allow(clippy::too_many_arguments)]
fn newcomer(old_fp: &str, old_by: &str, old_instance: &str, fp: &str, by: &str, instance: &str, take: bool, was_replaced: bool, locked: bool) -> Newcomer {
    let same = old_fp == fp;
    if same && old_by == by && old_instance == instance {
        return Newcomer::Back;
    }
    // From before tab names: it can't be asked, so it takes over as it
    // always did, where it may.
    if instance.is_empty() {
        return if locked { Newcomer::Refused } else { Newcomer::Door };
    }
    if take && !locked {
        return Newcomer::Door;
    }
    if was_replaced && !take {
        return Newcomer::Replaced { same };
    }
    Newcomer::Ask { same, locked }
}

/// The time a viewer let in lately ([fingerprint], [by]) left, so being let
/// straight back in counts from the drop, not from when they came.
fn left_now(lately: &mut VecDeque<(String, String, u8, Instant)>, fingerprint: &str, by: &str, now: Instant) {
    for e in lately.iter_mut().filter(|e| e.0 == fingerprint && e.1 == by) {
        e.3 = now;
    }
}

fn shelf_for(scope: Option<&Scope>, made: &host_files::Remembered) -> Option<Shelf> {
    Shelf::sharing(scope?, made.clone()).map_err(|e| tracing::warn!("help: no files folder: {e}")).ok()
}

/// An answer, after anything held back, so it never overtakes the file it
/// ends.
fn send_file(v: &mut Viewer, out: host_files::Out) {
    let Some(id) = v.files else { return };
    v.held.push_back(out);
    while let Some(next) = v.held.pop_front() {
        if let Err(next) = write_file(&mut v.peer, id, next) {
            v.held.push_front(next);
            break;
        }
    }
}

/// Written, or handed back when the channel had no room.
fn write_file(peer: &mut Peer, id: ChannelId, out: host_files::Out) -> Result<(), host_files::Out> {
    let Some(mut ch) = peer.rtc.channel(id) else { return Ok(()) };
    // One the channel can never take (it holds no more than this): dropped,
    // rather than holding up everything after it.
    let size = match &out {
        host_files::Out::Text(t) => t.len(),
        host_files::Out::Binary(b) => b.len(),
    };
    if size > crate::files::MESSAGE_MOST {
        tracing::warn!("help: a files message of {size} bytes is too big to send; dropped");
        return Ok(());
    }
    let written = match &out {
        host_files::Out::Text(t) => ch.write(false, t.as_bytes()),
        host_files::Out::Binary(b) => ch.write(true, b),
    };
    let _ = peer.rtc.handle_input(Input::Timeout(Instant::now()));
    match written {
        Ok(true) => Ok(()),
        Ok(false) => Err(out),
        // The channel's gone or going.
        Err(e) => {
            tracing::warn!("help: a files message couldn't be sent: {e}");
            Ok(())
        }
    }
}

fn send(v: &mut Viewer, line: &str) -> bool {
    let Some(id) = v.channel else { return false };
    let Some(mut ch) = v.peer.rtc.channel(id) else { return false };
    let ok = ch.write(false, line.as_bytes()).unwrap_or(false);
    let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
    ok
}

fn send_binary(v: &mut Viewer, data: &[u8]) -> bool {
    let Some(id) = v.channel else { return false };
    let Some(mut ch) = v.peer.rtc.channel(id) else { return false };
    let ok = ch.write(true, data).unwrap_or(false);
    let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
    ok
}

// ---- The helper's mouse and keys, as touches ----

/// A press that moved less than this (a fraction of the screen) is a tap.
const TAP_TRAVEL: f64 = 0.015;
/// Held this long without moving, a press is a long press.
const LONG_PRESS: Duration = Duration::from_millis(500);
/// Wheel notches gathered for this long before they're one scroll.
const WHEEL_GATHER: Duration = Duration::from_millis(90);
/// The most points a swipe is drawn through.
const SWIPE_POINTS: usize = 24;

const BTN_LEFT: i32 = 0x110;
const BTN_RIGHT: i32 = 0x111;
const BTN_SIDE: i32 = 0x113;

/// The helper's pointer and keys, turned into [Gesture]s: a press, its moves
/// and its release become one tap, long press or swipe, as a finger would
/// make them; the wheel a scroll; keys and typed letters text.
#[derive(Default)]
pub struct Touches {
    x: f64,
    y: f64,
    stroke: Option<(Instant, Vec<(f64, f64)>)>,
    wheel: (i32, i32),
    wheel_at: Option<Instant>,
    shift: bool,
    ctrl: bool,
    alt: bool,
    text: String,
}

impl Touches {
    pub fn input(&mut self, ev: &InputEvent, now: Instant, out: &mut Vec<Gesture>) {
        match *ev {
            InputEvent::Move { x, y } => {
                self.x = x;
                self.y = y;
                if let Some((_, points)) = self.stroke.as_mut() {
                    let last = *points.last().unwrap_or(&(x, y));
                    if (last.0 - x).abs() + (last.1 - y).abs() > 0.002 {
                        points.push((x, y));
                    }
                }
            }
            InputEvent::Button { code: BTN_LEFT, down: true } => {
                self.flush_text(out);
                self.stroke = Some((now, vec![(self.x, self.y)]));
            }
            InputEvent::Button { code: BTN_LEFT, down: false } => {
                if let Some((at, mut points)) = self.stroke.take() {
                    let held = now.duration_since(at);
                    let start = points[0];
                    if points.last() != Some(&(self.x, self.y)) {
                        points.push((self.x, self.y));
                    }
                    let travel = points.iter().map(|p| (p.0 - start.0).hypot(p.1 - start.1)).fold(0.0, f64::max);
                    out.push(if travel < TAP_TRAVEL {
                        if held >= LONG_PRESS {
                            Gesture::LongPress { x: start.0, y: start.1, ms: ms(held, 500, 4000) }
                        } else {
                            Gesture::Tap { x: start.0, y: start.1 }
                        }
                    } else {
                        Gesture::Swipe { points: thin(points), ms: ms(held, 60, 4000) }
                    });
                }
            }
            // A right click: what a long press opens on a touch screen.
            InputEvent::Button { code: BTN_RIGHT, down: true } => {
                self.flush_text(out);
                out.push(Gesture::LongPress { x: self.x, y: self.y, ms: 700 });
            }
            // A mouse's back button: the phone's Back.
            InputEvent::Button { code: BTN_SIDE, down: true } => out.push(Gesture::Key(Key::Back)),
            InputEvent::Wheel { dx, dy } => {
                self.wheel.0 += dx;
                self.wheel.1 += dy;
                self.wheel_at.get_or_insert(now);
            }
            InputEvent::Nav(nav) => {
                self.flush_text(out);
                out.push(Gesture::Key(match nav {
                    Nav::Back => Key::Back,
                    Nav::Home => Key::Home,
                    Nav::Recents => Key::Recents,
                    Nav::Notifications => Key::Notifications,
                    Nav::QuickSettings => Key::QuickSettings,
                }));
            }
            InputEvent::Keysym { sym, down: true } => self.keysym(sym, out),
            InputEvent::Key { code, down } => self.key(code, down, out),
            _ => {}
        }
    }

    /// Letters typed since the last call, as one piece of text.
    pub fn flush_text(&mut self, out: &mut Vec<Gesture>) {
        if !self.text.is_empty() {
            out.push(Gesture::Text(std::mem::take(&mut self.text)));
        }
    }

    /// Wheel notches gathered long enough, as one scroll.
    pub fn flush_wheel(&mut self, now: Instant, out: &mut Vec<Gesture>) {
        if self.wheel_at.is_some_and(|at| now.duration_since(at) >= WHEEL_GATHER) {
            self.wheel_at = None;
            let (dx, dy) = std::mem::take(&mut self.wheel);
            if dx != 0 || dy != 0 {
                out.push(Gesture::Scroll { x: self.x, y: self.y, dx, dy });
            }
        }
    }

    fn special(&mut self, key: Key, out: &mut Vec<Gesture>) {
        self.flush_text(out);
        out.push(Gesture::Key(key));
    }

    /// A typed character (the soft keyboard's, Type Clipboard Text's).
    fn keysym(&mut self, sym: i32, out: &mut Vec<Gesture>) {
        match sym {
            0xff08 => self.special(Key::Backspace, out),
            0xff0d | 0xff8d => self.special(Key::Enter, out),
            0xff1b => self.special(Key::Back, out),
            0xff09 => self.text.push('\t'),
            0x20..=0x7e | 0xa0..=0xff => self.text.push(char::from(sym as u8)),
            s if s >= 0x0100_0000 => {
                if let Some(c) = char::from_u32((s - 0x0100_0000) as u32) {
                    self.text.push(c);
                }
            }
            _ => {}
        }
    }

    /// A key of a keyboard (the browser's, the app's key row): a US layout,
    /// as the agent's keys are; Escape is Back, the Windows key Home.
    fn key(&mut self, code: i32, down: bool, out: &mut Vec<Gesture>) {
        match code {
            42 | 54 => return self.shift = down,
            29 | 97 => return self.ctrl = down,
            56 | 100 => return self.alt = down,
            _ => {}
        }
        if !down || self.ctrl || self.alt {
            return;
        }
        match code {
            1 | 158 => self.special(Key::Back, out),
            14 => self.special(Key::Backspace, out),
            28 | 96 => self.special(Key::Enter, out),
            125 | 126 | 172 => self.special(Key::Home, out),
            15 => self.text.push('\t'),
            _ => {
                if let Some(c) = us_char(code, self.shift) {
                    self.text.push(c);
                }
            }
        }
    }
}

fn ms(d: Duration, least: u32, most: u32) -> u32 {
    u32::try_from(d.as_millis()).unwrap_or(most).clamp(least, most)
}

/// At most [SWIPE_POINTS], evenly through, the first and the last kept.
fn thin(points: Vec<(f64, f64)>) -> Vec<(f64, f64)> {
    if points.len() <= SWIPE_POINTS {
        return points;
    }
    let last = points.len() - 1;
    (0..SWIPE_POINTS).map(|i| points[i * last / (SWIPE_POINTS - 1)]).collect()
}

/// The character an evdev key types on a US keyboard.
fn us_char(code: i32, shift: bool) -> Option<char> {
    const ROWS: &[(i32, &str, &str)] = &[
        (2, "1234567890-=", "!@#$%^&*()_+"),
        (16, "qwertyuiop[]", "QWERTYUIOP{}"),
        (30, "asdfghjkl;'`", "ASDFGHJKL:\"~"),
        (43, "\\zxcvbnm,./", "|ZXCVBNM<>?"),
    ];
    if code == 57 {
        return Some(' ');
    }
    for &(first, plain, shifted) in ROWS {
        let i = usize::try_from(code - first).ok()?;
        let row = if shift { shifted } else { plain };
        if code >= first && i < row.chars().count() {
            return row.chars().nth(i);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn feed(t: &mut Touches, lines: &[&str], start: Instant, every_ms: u64) -> Vec<Gesture> {
        let mut out = Vec::new();
        for (i, l) in lines.iter().enumerate() {
            let ev = wire::parse(l).expect(l);
            t.input(&ev, start + Duration::from_millis(every_ms * i as u64), &mut out);
        }
        t.flush_text(&mut out);
        out
    }

    #[test]
    fn a_click_is_a_tap_where_it_was_pressed() {
        let mut t = Touches::default();
        let out = feed(&mut t, &["m 0.25 0.5", "b 0 1", "b 0 0"], Instant::now(), 30);
        assert_eq!(out, vec![Gesture::Tap { x: 0.25, y: 0.5 }]);
    }

    #[test]
    fn a_press_held_still_is_a_long_press() {
        let mut t = Touches::default();
        let start = Instant::now();
        let mut out = Vec::new();
        for (l, at) in [("m 0.4 0.4", 0), ("b 0 1", 0), ("b 0 0", 900)] {
            t.input(&wire::parse(l).unwrap(), start + Duration::from_millis(at), &mut out);
        }
        assert_eq!(out, vec![Gesture::LongPress { x: 0.4, y: 0.4, ms: 900 }]);
    }

    #[test]
    fn a_drag_is_a_swipe_through_its_points() {
        let mut t = Touches::default();
        let out = feed(&mut t, &["m 0.5 0.8", "b 0 1", "m 0.5 0.6", "m 0.5 0.4", "b 0 0"], Instant::now(), 50);
        match &out[..] {
            [Gesture::Swipe { points, ms }] => {
                assert_eq!(points.first(), Some(&(0.5, 0.8)));
                assert_eq!(points.last(), Some(&(0.5, 0.4)));
                assert!(*ms >= 60);
            }
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn a_long_drag_is_thinned_to_a_few_points() {
        let mut t = Touches::default();
        let mut lines = vec!["m 0 0".to_owned(), "b 0 1".to_owned()];
        lines.extend((1..200).map(|i| format!("m {} 0.5", f64::from(i) / 200.0)));
        lines.push("b 0 0".to_owned());
        let refs: Vec<&str> = lines.iter().map(String::as_str).collect();
        let out = feed(&mut t, &refs, Instant::now(), 5);
        let Gesture::Swipe { points, .. } = &out[0] else { panic!("{out:?}") };
        assert_eq!(points.len(), SWIPE_POINTS);
        assert_eq!(points[0], (0.0, 0.0));
    }

    #[test]
    fn right_click_is_a_long_press_and_the_back_button_is_back() {
        let mut t = Touches::default();
        let out = feed(&mut t, &["m 0.1 0.2", "b 2 1", "b 2 0", "b 3 1", "b 3 0"], Instant::now(), 10);
        assert_eq!(out, vec![Gesture::LongPress { x: 0.1, y: 0.2, ms: 700 }, Gesture::Key(Key::Back)]);
    }

    #[test]
    fn wheel_notches_gather_into_one_scroll() {
        let mut t = Touches::default();
        let start = Instant::now();
        let mut out = Vec::new();
        for l in ["m 0.5 0.5", "w 0 1", "w 0 1", "w 0 1"] {
            t.input(&wire::parse(l).unwrap(), start, &mut out);
        }
        t.flush_wheel(start + Duration::from_millis(10), &mut out);
        assert!(out.is_empty(), "too soon");
        t.flush_wheel(start + WHEEL_GATHER, &mut out);
        assert_eq!(out, vec![Gesture::Scroll { x: 0.5, y: 0.5, dx: 0, dy: 3 }]);
    }

    #[test]
    fn typed_letters_become_one_text_with_backspace_and_enter_apart() {
        let mut t = Touches::default();
        // The soft keyboard's "Hi", a backspace, "!", Enter.
        let out = feed(&mut t, &["y 72 1", "y 72 0", "y 105 1", "y 65288 1", "y 33 1", "y 65293 1"], Instant::now(), 10);
        assert_eq!(
            out,
            vec![Gesture::Text("Hi".into()), Gesture::Key(Key::Backspace), Gesture::Text("!".into()), Gesture::Key(Key::Enter)]
        );
    }

    #[test]
    fn keyboard_keys_type_with_shift_and_escape_is_back() {
        let mut t = Touches::default();
        // Shift+H, i, Escape, the Windows key.
        let out = feed(
            &mut t,
            &["k ShiftLeft 1", "k KeyH 1", "k KeyH 0", "k ShiftLeft 0", "k KeyI 1", "k Escape 1", "k MetaLeft 1"],
            Instant::now(),
            10,
        );
        assert_eq!(out, vec![Gesture::Text("Hi".into()), Gesture::Key(Key::Back), Gesture::Key(Key::Home)]);
    }

    #[test]
    fn a_phones_buttons_come_as_keys() {
        let mut t = Touches::default();
        let out = feed(&mut t, &["n back", "n home", "n recents", "n notifications", "n quicksettings"], Instant::now(), 10);
        assert_eq!(
            out,
            vec![
                Gesture::Key(Key::Back),
                Gesture::Key(Key::Home),
                Gesture::Key(Key::Recents),
                Gesture::Key(Key::Notifications),
                Gesture::Key(Key::QuickSettings)
            ]
        );
        assert_eq!(wire::nav_message(Nav::Recents), "n recents");
        assert_eq!(wire::parse("n sideways"), None);
    }

    #[test]
    fn a_point_is_a_place_and_never_a_press() {
        assert_eq!(wire::parse("u 0.25 0.75"), Some(InputEvent::Point { x: 0.25, y: 0.75 }));
        assert_eq!(wire::parse("u 2 -1"), Some(InputEvent::Point { x: 1.0, y: 0.0 }));
        assert_eq!(wire::parse("u NaN 0.5"), None);
        assert_eq!(wire::point_message(0.5, 1.5), "u 0.5000 1.0000");
        let mut t = Touches::default();
        assert!(feed(&mut t, &["u 0.5 0.5"], Instant::now(), 10).is_empty());
    }

    #[test]
    fn a_view_only_helper_is_told_it_cant_control_or_send_files() {
        let about = About { id: Some("android".into()), files: true, ..About::default() };
        let watching = about_for(&about, 0);
        assert_eq!(watching.limits, vec!["control".to_owned(), "files".to_owned()]);
        assert!(!watching.files);
        let helping = about_for(&about, rights::CONTROL | rights::FILES);
        assert!(helping.limits.is_empty());
        assert!(helping.files);
    }
}

#[cfg(test)]
mod back_tests {
    use super::*;

    #[test]
    fn the_same_helper_back_on_a_new_connection_is_let_straight_in() {
        // (a), (b): a network blip or a quiet reconnect beside a working
        // connection: the same device, person and tab.
        assert_eq!(newcomer("fp", "Jo", "t1", "fp", "Jo", "t1", false, false, false), Newcomer::Back);
        // An app that names no session: the same, as before.
        assert_eq!(newcomer("fp", "Jo", "", "fp", "Jo", "", false, false, false), Newcomer::Back);
    }

    #[test]
    fn someone_else_waits_beside_the_helper_until_their_person_says() {
        // (c): another device, or the helper's other tab, never drops the
        // one watching by connecting; its person is asked first.
        assert_eq!(newcomer("fp", "Jo", "t1", "fp2", "Al", "x", false, false, false), Newcomer::Ask { same: false, locked: false });
        assert_eq!(newcomer("fp", "Jo", "t1", "fp", "Jo", "t2", false, false, false), Newcomer::Ask { same: true, locked: false });
        assert_eq!(newcomer("fp", "Jo", "t1", "fp2", "Al", "x", true, false, false), Newcomer::Door);
        // Taken over from, and connecting again by itself: told again.
        assert_eq!(newcomer("fp2", "Al", "x", "fp", "Jo", "t1", false, true, false), Newcomer::Replaced { same: false });
        // Its person's Connect Here goes through.
        assert_eq!(newcomer("fp2", "Al", "x", "fp", "Jo", "t1", true, true, false), Newcomer::Door);
        // May do less than the one watching: asked to wait, take or not.
        assert!(!may_take_over(0, rights::CONTROL));
        assert_eq!(newcomer("fp", "Jo", "t1", "fp2", "Al", "x", true, false, true), Newcomer::Ask { same: false, locked: true });
        // From before tab names: as it always did, where it may.
        assert_eq!(newcomer("fp", "Jo", "t1", "fp2", "Al", "", false, false, false), Newcomer::Door);
        assert_eq!(newcomer("fp", "Jo", "t1", "fp2", "Al", "", false, false, true), Newcomer::Refused);
    }

    /// A help session with no phone behind it, and what it says.
    fn session() -> (Session, mpsc::Receiver<HostEvent>) {
        let (_tx, commands) = mpsc::channel();
        let (events, heard) = mpsc::channel();
        let s = Session::new(commands, events, Default::default(), Arc::new(AtomicBool::new(false)), About::default(), "own".into(), None);
        (s, heard)
    }

    fn arrival(fingerprint: &str, by: &str, rights: u8) -> Arrival {
        Arrival { peer: Peer::new("127.0.0.1", None).unwrap(), fingerprint: fingerprint.into(), by: by.into(), ask: true, rights, session: "s".into() }
    }

    /// A helper let in and watching.
    fn watching(s: &mut Session, fingerprint: &str, by: &str, instance: &str) {
        s.arrive(arrival(fingerprint, by, rights::CONTROL | rights::FILES));
        let v = s.viewer.as_mut().unwrap();
        v.instance = instance.into();
        v.stage = Stage::In;
    }

    fn said(heard: &mpsc::Receiver<HostEvent>) -> Vec<HostEvent> {
        heard.try_iter().collect()
    }

    #[test]
    fn chat_says_sent_seen_and_typing_both_ways_and_never_drops_a_line_quietly() {
        let (mut s, heard) = session();
        // Nobody watching: the caller hears it went nowhere, to keep it.
        s.command(Command::Chat { id: "m1".into(), from: "Sam".into(), text: "hi".into() });
        assert_eq!(said(&heard), [HostEvent::ChatUnsent("m1".into())]);
        watching(&mut s, "fp-jo", "Jo", "t1");
        let _ = said(&heard);
        s.command(Command::Chat { id: "m1".into(), from: "Sam".into(), text: "hi".into() });
        s.command(Command::ChatSeen("v1".into()));
        s.command(Command::ChatTyping(true));
        assert!(said(&heard).is_empty(), "sent to the helper");
        let lines = [
            wire::chat_ack("m1"),
            wire::chat_seen("m1"),
            wire::chat_typing(true),
            wire::chat_from_viewer("v2", "on it"),
            wire::chat_from_viewer("v2", "on it"),
        ];
        assert!(!s.lines(&lines.join("\n")));
        let heard = said(&heard);
        assert_eq!(heard[..3], [HostEvent::ChatAck { id: "m1".into() }, HostEvent::ChatSeen("m1".into()), HostEvent::ChatTyping(true)]);
        assert_eq!(heard.len(), 4, "the same message twice is told once");
        assert!(matches!(&heard[3], HostEvent::Chat { id, from, text, at } if id == "v2" && from == "Jo" && text == "on it" && *at > 1_700_000_000));
        // Told it says all that.
        assert!(about_for(&About { chat: true, ..About::default() }, 0).chat_live);
    }

    #[test]
    fn someone_else_waits_beside_the_helper_and_deny_leaves_them_watching() {
        let (mut s, heard) = session();
        watching(&mut s, "fp-jo", "Jo", "t1");
        // Another device: beside the helper, who goes on watching.
        s.arrive(arrival("fp-al", "Al", rights::CONTROL | rights::FILES));
        assert!(s.next.is_some());
        assert_eq!(s.viewer.as_ref().unwrap().by, "Jo");
        s.next.as_mut().unwrap().instance = "x".into();
        s.decide_next();
        assert!(s.next.as_ref().unwrap().busy_told, "its person is asked first");
        assert!(said(&heard).is_empty(), "nobody is asked here yet");
        // Its person says to take over: the person here is asked.
        s.next.as_mut().unwrap().take = true;
        s.decide_next();
        assert!(matches!(said(&heard).as_slice(), [HostEvent::Asking { by, .. }] if by == "Al"));
        // Deny: Al goes; Jo is still watching, and the question comes down.
        s.answered(Allow::No);
        assert!(s.next.is_none());
        assert_eq!(s.viewer.as_ref().unwrap().by, "Jo");
        assert_eq!(said(&heard), [HostEvent::Watching(Some("Jo".into()), false)]);
    }

    #[test]
    fn allowed_the_newcomer_takes_the_helper_s_place() {
        let (mut s, heard) = session();
        watching(&mut s, "fp-jo", "Jo", "t1");
        s.arrive(arrival("fp-al", "Al", rights::CONTROL | rights::FILES));
        let n = s.next.as_mut().unwrap();
        n.instance = "x".into();
        n.take = true;
        s.decide_next();
        let _ = said(&heard);
        s.answered(Allow::Yes);
        assert!(s.next.is_none());
        let v = s.viewer.as_ref().unwrap();
        assert_eq!((v.by.as_str(), v.stage), ("Al", Stage::In));
        // Jo is kept from taking it back by connecting again by itself.
        assert!(s.replaced.iter().any(|((f, by, i), _)| f == "fp-jo" && by == "Jo" && i == "t1"));
    }

    #[test]
    fn the_same_helper_back_takes_its_own_place_at_once() {
        let (mut s, heard) = session();
        watching(&mut s, "fp-jo", "Jo", "t1");
        let came = Instant::now();
        s.lately.push_back(("fp-jo".into(), "Jo".into(), rights::CONTROL, came));
        s.arrive(arrival("fp-jo", "Jo", rights::CONTROL | rights::FILES));
        let n = s.next.as_mut().unwrap();
        n.instance = "t1".into();
        // Its input channel open, as when its channel's name was read.
        n.channel = Some(n.peer.rtc.direct_api().create_data_channel(Default::default()));
        s.decide_next();
        assert!(s.next.is_none());
        assert!(s.replaced.is_empty(), "not told it was replaced");
        // Let back in as it was (rights narrowed to before), not asked.
        let v = s.viewer.as_ref().unwrap();
        assert_eq!(v.rights, rights::CONTROL);
        assert!(!said(&heard).iter().any(|e| matches!(e, HostEvent::Asking { .. })));
    }

    #[test]
    fn one_who_may_do_less_waits_for_the_helper_to_leave() {
        let (mut s, _heard) = session();
        watching(&mut s, "fp-jo", "Jo", "t1");
        s.arrive(arrival("fp-al", "Al", 0));
        let n = s.next.as_mut().unwrap();
        n.instance = "x".into();
        n.take = true;
        s.decide_next();
        // Held, take or not; Jo goes on.
        assert_eq!(s.next.as_ref().unwrap().stage, Stage::Joining);
        assert_eq!(s.viewer.as_ref().unwrap().by, "Jo");
    }

    #[test]
    fn a_newcomer_waiting_too_long_goes_and_a_newer_one_takes_the_question_down() {
        let (mut s, heard) = session();
        watching(&mut s, "fp-jo", "Jo", "t1");
        s.arrive(arrival("fp-al", "Al", rights::CONTROL));
        s.next.as_mut().unwrap().since = Instant::now() - JOINING_WITHIN - Duration::from_secs(1);
        s.step_next();
        assert!(s.next.is_none());
        // One being asked about, replaced by a newer: the question goes.
        s.arrive(arrival("fp-al", "Al", rights::CONTROL));
        s.next.as_mut().unwrap().stage = Stage::Asking;
        let _ = said(&heard);
        s.arrive(arrival("fp-al", "Al", rights::CONTROL));
        assert_eq!(said(&heard), [HostEvent::Watching(Some("Jo".into()), false)]);
    }

    #[test]
    fn the_channel_name_says_the_tab() {
        assert_eq!(label_says("input"), (String::new(), false));
        assert_eq!(label_says("input?o=0&i=k3f9&take=1"), ("k3f9".to_owned(), true));
        assert_eq!(label_says("input?i=a b"), (String::new(), false));
    }

    #[test]
    fn back_within_the_moment_counts_from_the_drop() {
        let came = Instant::now();
        let mut lately = VecDeque::from([("fp".to_owned(), "Jo".to_owned(), rights::CONTROL | rights::FILES, came)]);
        // Watching for a minute, then dropped.
        let dropped = came + Duration::from_secs(60);
        left_now(&mut lately, "fp", "Jo", dropped);
        let back = dropped + Duration::from_secs(20);
        lately.retain(|(.., at)| back.duration_since(*at) < BACK_WITHIN);
        assert_eq!(lately.len(), 1, "still let straight back in");
        // Someone else's entry is theirs alone.
        left_now(&mut lately, "other", "Jo", back);
        assert_eq!(lately[0].3, dropped);
    }
}
