//! A viewer being let in. Until it is, it gets nothing (no picture, sound,
//! pointer or clipboard) and nothing it sends reaches the desktop, and
//! whoever is connected already stays connected: a device can't take the
//! computer over, or knock someone off it, by connecting.
//!
//! How it gets in is [crate::access]'s: paired, allowed at the computer, a
//! password or a one-time code; or, for a connection the Periscope Server
//! this computer joined hands over, the server's word (see [Vouched]).

use std::sync::mpsc::Receiver;
use std::time::{Duration, Instant};

use periscope_stream::identity::pairing_code;
use periscope_stream::pairing::{self, Exchange};
use periscope_stream::peer::Peer;
use periscope_stream::wire::{self, Hello, InputEvent};
use str0m::media::MediaKind;
use str0m::{Event, IceConnectionState};

use crate::access::Access;
use crate::approve::Approvals;
use crate::serve::Viewer;

/// A device let in may come back this soon after its session ends and be
/// let straight in again: a phone that moved from Wi-Fi to mobile data
/// reconnects, and isn't asked about (or made to sign in) all over again.
/// Known by its certificate, which nobody else can present.
const BACK_WITHIN: Duration = Duration::from_secs(120);

/// A device let in lately: when it was last watching, the way it came in
/// ([grant_of]), what it was let do, and whether someone at the computer
/// allowed it.
#[derive(Clone)]
struct Back {
    at: Instant,
    grant: String,
    rights: u8,
    asked: bool,
}

/// Which of a device's connections a viewer is: one browser's tabs share a
/// certificate (and so a fingerprint), so each tab names itself ("i=" in its
/// input channel's name, kept for the tab's life), as the app names each of
/// its sessions. Being back again is the same device and the same tab; the
/// same browser's other tab is another viewer.
pub fn key_of(fingerprint: &str, instance: &str) -> String {
    format!("{fingerprint}\u{1e}{instance}")
}

/// What a viewer's input channel's name says ("input?o=1&i=k3f9&take=1"):
/// the monitor it had (connecting again), which tab or session it is, and
/// whether its person said to take over from whoever is watching.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Label {
    pub monitor: Option<Option<u16>>,
    pub instance: String,
    pub take: bool,
    /// Its person said Join already (In Use on the server's page): in,
    /// watching, without being asked again (Together).
    pub join: bool,
}

pub fn parse_label(label: &str) -> Label {
    let mut out = Label::default();
    let Some((_, query)) = label.split_once('?') else { return out };
    // "?o=" comes last, after its own "?", so agents from before tab names
    // (which read everything after "?o=" as the monitor) still find it.
    for pair in query.split(['&', '?']) {
        match pair.split_once('=') {
            Some(("o", n)) => {
                if let Ok(n) = n.parse::<i32>() {
                    out.monitor = Some(u16::try_from(n).ok());
                }
            }
            Some(("i", id)) if id.len() <= 64 && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') => {
                out.instance = id.to_owned();
            }
            Some(("take", "1")) => out.take = true,
            Some(("join", "1")) => out.join = true,
            _ => {}
        }
    }
    out
}

/// How long a viewer another one took over from is kept from taking the
/// computer back by itself: longer than any viewer tries to reconnect.
const REPLACED_FOR: Duration = Duration::from_secs(600);

/// Viewers another took over from lately, by [key_of].
fn replaced() -> &'static std::sync::Mutex<std::collections::HashMap<String, Instant>> {
    static REPLACED: std::sync::OnceLock<std::sync::Mutex<std::collections::HashMap<String, Instant>>> =
        std::sync::OnceLock::new();
    REPLACED.get_or_init(Default::default)
}

/// [key] gave way to another viewer: it isn't let back in by itself while
/// someone else watches, only when its person says so (Connect Here).
pub fn mark_replaced(key: &str) {
    let mut map = replaced().lock().unwrap();
    map.retain(|_, at| at.elapsed() < REPLACED_FOR);
    map.insert(key.to_owned(), Instant::now());
}

fn was_replaced(key: &str) -> bool {
    replaced().lock().unwrap().get(key).is_some_and(|at| at.elapsed() < REPLACED_FOR)
}

fn clear_replaced(key: &str) {
    replaced().lock().unwrap().remove(key);
}

/// Who is on now, for a viewer about to be let in beside them.
pub struct Watching<'a> {
    pub key: &'a str,
    pub fingerprint: &'a str,
    pub who: &'a str,
    /// As many people are on the computer as may be (Together): a newcomer
    /// waits for one to leave.
    pub full: bool,
}

/// A share link's guest, by the name the server lets it in as.
pub fn is_guest(who: &str) -> bool {
    who.starts_with("Guest (link ")
}

/// How long a viewer held while another watches may wait (its person
/// deciding, or waiting for them to leave), before it's let go with word
/// that nobody answered.
const HELD_FOR: Duration = Duration::from_secs(600);

/// Who's watching, as a joining viewer keeps it.
#[derive(Clone)]
struct Busy {
    key: String,
    fingerprint: String,
    who: String,
    full: bool,
}

/// Devices let in lately, by [key_of] (device and tab).
fn recent() -> &'static std::sync::Mutex<std::collections::HashMap<String, Back>> {
    static RECENT: std::sync::OnceLock<std::sync::Mutex<std::collections::HashMap<String, Back>>> =
        std::sync::OnceLock::new();
    RECENT.get_or_init(Default::default)
}

/// The way a viewer came in: through the server (who, by which share or
/// link, with what rights, asked or not), or straight to this computer.
/// Coming back is only for the same way: the same browser opening another
/// link (one that asks first, or gives more) goes through that link's door.
pub fn grant_of(vouched: Option<&Vouched>) -> String {
    match vouched {
        Some(v) => format!("server\u{1f}{}\u{1f}{}\u{1f}{}", v.by, v.rights, v.ask),
        None => "direct".to_owned(),
    }
}

/// [key] ([key_of]) is watching now (the stream says so while it is), come
/// in by [grant] with [rights], allowed at the computer or not ([asked]).
pub fn seen_now(key: &str, grant: &str, rights: u8, asked: bool) {
    let mut map = recent().lock().unwrap();
    map.retain(|_, b| b.at.elapsed() < BACK_WITHIN);
    map.insert(key.to_owned(), Back { at: Instant::now(), grant: grant.to_owned(), rights, asked });
}

/// [key] left on purpose (Disconnect, the tab closed), was ended (the
/// server's End Session) or another took over from it: not let back in
/// without its door.
pub fn forget(key: &str) {
    recent().lock().unwrap().remove(key);
}

/// The server ended the session (End Session): nobody comes straight back.
pub fn forget_all() {
    recent().lock().unwrap().clear();
    accepted().lock().unwrap().clear();
}

/// A way straight in changed (the password, a paired device removed): the
/// devices that came in that way go through the door again.
pub fn forget_direct() {
    recent().lock().unwrap().retain(|_, b| b.grant != "direct");
}

/// Let straight back in: the same device, back within moments by the same
/// way, and allowed at the computer last time if it would be asked now.
/// What it was let do, then (a viewer let in to watch only stays so).
fn back_again(key: &str, grant: &str, would_ask: bool) -> Option<Back> {
    recent()
        .lock()
        .unwrap()
        .get(key)
        .filter(|b| b.at.elapsed() < BACK_WITHIN && b.grant == grant && (b.asked || !would_ask))
        .cloned()
}

/// What someone at the computer said to a connection.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Answer {
    No,
    /// Let in, with everything it may do.
    Yes,
    /// Let in to watch: no pointer, keyboard, files or clipboard.
    ViewOnly,
    /// Let in, and again for ten minutes without asking.
    TenMinutes,
}

/// How long "Allow for 10 Minutes" lasts.
const ACCEPTED_FOR: Duration = Duration::from_secs(600);

/// Who was told "10 minutes" lately (as the computer shows them), until when.
fn accepted() -> &'static std::sync::Mutex<std::collections::HashMap<String, Instant>> {
    static ACCEPTED: std::sync::OnceLock<std::sync::Mutex<std::collections::HashMap<String, Instant>>> =
        std::sync::OnceLock::new();
    ACCEPTED.get_or_init(Default::default)
}

/// Who "10 minutes" was said to: this device, come this way. Never only the
/// name it goes by, which others can share or choose.
fn accepted_key(fingerprint: &str, grant: &str) -> String {
    format!("{fingerprint}\u{1e}{grant}")
}

fn accepted_now(key: &str) -> bool {
    let mut map = accepted().lock().unwrap();
    map.retain(|_, until| Instant::now() < *until);
    map.contains_key(key)
}

/// Wrong passwords or codes a viewer may try before it's turned away.
const TRIES: u32 = 5;

/// How long a viewer may take to get in.
const WAIT: Duration = Duration::from_secs(180);

/// How long a joining viewer's connection may stay lost before it's let go.
/// Lost isn't over: the paths this computer tried ran out, but the viewer's
/// own checks (late through a relay, or held until someone allowed the
/// browser onto the local network) bring it back.
const LOST_FOR: Duration = Duration::from_secs(20);

/// What someone at the computer is being asked about.
enum Asked {
    Once(String),
    /// Someone the server sent, and what they may do (rights bits).
    Server(String, u8),
}

/// Pairing under way: the code shown at the computer, until when it
/// works, the device's name, and the key agreed from its last try.
struct Pairing {
    code: String,
    name: String,
    until: Instant,
    key: Option<Vec<u8>>,
}

/// A connection the Periscope Server handed over: someone signed in there
/// who may reach this computer. With [ask] (the server's setting for it,
/// or this computer's own Ask Every Time), someone at the computer still
/// lets them in.
pub struct Vouched {
    /// Who, as the server knows them: "Jay (Chrome on Linux)".
    pub by: String,
    pub ask: bool,
    /// What they may do (see [rights]): the server's word for how this
    /// computer was shared with them. Everything, for its owner and admins.
    pub rights: u8,
    /// The server says they come in watching whoever's there, without
    /// being asked to choose (a helper invited into a help session).
    pub join: bool,
}

/// What a viewer may do, as bits. The server sets them per person a
/// computer is shared with; the agent holds to them, whatever the viewer's
/// own page or app says.
pub mod rights {
    /// The pointer, keyboard and game controllers.
    pub const CONTROL: u8 = 1;
    /// Sending and fetching files.
    pub const FILES: u8 = 2;
    /// The clipboard, both ways.
    pub const CLIPBOARD: u8 = 4;
    pub const ALL: u8 = CONTROL | FILES | CLIPBOARD;
    /// Blocking the keyboard and mouse at the computer (see crate::block):
    /// only for its owner or an admin, from the server, never part of ALL
    /// (a share can't give it).
    pub const BLOCK: u8 = 8;
    /// Privacy Mode (see crate::privacy): for its owner or an admin, as
    /// BLOCK, with an admin switch of its own; never part of ALL.
    pub const PRIVACY: u8 = 16;
    /// Its owner or an admin, but an admin turned Privacy Mode off on the
    /// server: said to them as why it isn't offered.
    pub const PRIVACY_OFF: u8 = 32;
    /// The computer's owner or an admin (Together): takes control without
    /// asking, and removes anyone. Never part of ALL. A server from before
    /// it doesn't say; then BLOCK, PRIVACY or PRIVACY_OFF (only ever theirs)
    /// say it, and someone come in straight (paired, the password) is the
    /// computer's own person.
    pub const MANAGE: u8 = 64;
    /// Port Forwarding (see crate::forward): the computer's owner or an
    /// admin, never on a computer someone is being helped on, as the server
    /// decides. Never part of ALL, nor of [manages]: a server from before
    /// it never says it, so its viewers aren't offered it.
    pub const FORWARD: u8 = 128;

    /// Whether [have] is its owner's or an admin's (see [MANAGE]).
    pub fn manages(have: u8) -> bool {
        have & (MANAGE | BLOCK | PRIVACY | PRIVACY_OFF) != 0
    }

    /// Adding, reshaping or removing a virtual display changes the
    /// computer's own desktop, so it goes with control: never for someone
    /// who may only watch (a share link's guest, a View Only share).
    pub fn may_change_displays(have: u8) -> bool {
        have & CONTROL != 0
    }

    /// What's withheld, as About names it.
    pub fn limits(have: u8) -> Vec<String> {
        [(CONTROL, "control"), (FILES, "files"), (CLIPBOARD, "clipboard")]
            .into_iter()
            .filter(|(bit, _)| have & bit == 0)
            .map(|(_, name)| name.to_owned())
            .collect()
    }
}

/// How long a pairing code works.
const PAIRING_FOR: Duration = Duration::from_secs(60);

pub struct Joining {
    pub viewer: Viewer,
    /// The device, by its certificate's fingerprint.
    fingerprint: String,
    /// This computer's, for the pairing code.
    agent: String,
    asked: Option<(Receiver<Answer>, Asked)>,
    /// When that was asked, for the help session's report.
    asked_at: u64,
    pairing: Option<Pairing>,
    tries: u32,
    since: Instant,
    /// Turned away: gone once it has had a moment to hear so.
    leaving: Option<Instant>,
    /// What the device calls itself, once it says.
    name: Option<String>,
    vouched: Option<Vouched>,
    /// This connection, for its code (identity::session_of).
    session: String,
    /// When its connection was lost, while it still is.
    lost: Option<Instant>,
    /// How far its connection got, and when: "Checking at 2 ms".
    states: Vec<String>,
    /// Which tab or session of the device it is, once its channel says
    /// ([parse_label]); with whether its person said to take over.
    pub instance: Option<String>,
    take: bool,
    /// Let in, but someone else is watching: held until its person says to
    /// take over ("T 1") or they leave.
    held: bool,
    /// Who's watching now, as of this step.
    busy: Option<Busy>,
    /// Its person said to join whoever's there, watching ("J 1").
    join: bool,
    /// Back within moments of its session dropping: in again as it was,
    /// beside whoever's there, without being asked to choose.
    back: bool,
    /// Coming in with control (Take Over by its owner or an admin): the
    /// stream gives it control as it's let in.
    pub with_control: bool,
    /// Removed, and back as its person said: watching, whatever it said.
    rejoined: bool,
}

pub enum Step {
    Waiting,
    In,
    Gone,
}

impl Joining {
    pub fn new(peer: Peer, fingerprint: String, agent: String, vouched: Option<Vouched>, session: String) -> Self {
        Self {
            viewer: {
                let mut v = Viewer::new(peer);
                v.fingerprint = fingerprint.clone();
                v.rights = vouched.as_ref().map_or(rights::ALL, |x| x.rights);
                v.grant = grant_of(vouched.as_ref());
                v
            },
            fingerprint,
            agent,
            asked: None,
            asked_at: 0,
            pairing: None,
            tries: 0,
            since: Instant::now(),
            leaving: None,
            name: None,
            vouched,
            session,
            lost: None,
            states: Vec::new(),
            instance: None,
            take: false,
            held: false,
            busy: None,
            join: false,
            back: false,
            with_control: false,
            rejoined: false,
        }
    }

    /// The device and tab ([key_of]).
    pub fn key(&self) -> String {
        key_of(&self.fingerprint, self.instance.as_deref().unwrap_or_default())
    }

    /// Someone else watching now (not this tab back), and not taking over
    /// from them as its person said to.
    fn someone_else(&self) -> Option<Busy> {
        let me = self.key();
        self.busy.clone().filter(|b| b.key != me)
    }

    /// Through its door: in, unless someone else is on, when its person is
    /// asked first whether to join them (Together), or, with as many on as
    /// may be, it waits for one to leave. A viewer from before tab names
    /// (no "i=" in its channel's name) can't be asked: it joins, watching.
    fn admit(&mut self) -> Option<Step> {
        if let Some(b) = self.someone_else() {
            let named = self.instance.as_deref().is_some_and(|i| !i.is_empty());
            let same = b.fingerprint == self.fingerprint;
            // As many as may be are on: it waits for one to leave.
            if b.full {
                if !named {
                    self.turn_away("as many people as may be are on this computer");
                    return None;
                }
                if !self.held {
                    logln!("viewer may come in, but as many people as may be are on: it waits for one to leave");
                }
                self.held = true;
                // In, watching, as soon as there's room.
                self.join = true;
                self.say(&Hello::Busy { same, locked: true, who: b.who, joinable: true, manage: false, one: false });
                return None;
            }
            // Together: nobody is let go for a newcomer. It comes in
            // watching, as its person said (Join, or an old viewer's Take
            // Over); its owner's or an admin's Take Over comes in with
            // control. Back from a drop, sent by the server to join (an
            // invited helper), or a viewer from before tab names (which
            // can't be asked): straight in, watching.
            let manage = rights::manages(self.viewer.rights);
            let invited = self.vouched.as_ref().is_some_and(|v| v.join);
            if !(self.back || invited || !named || self.join || self.take) {
                if !self.held {
                    logln!("viewer may come in, but {} is on: asking its person to join", b.who);
                }
                self.held = true;
                self.say(&Hello::Busy { same, locked: false, who: b.who, joinable: true, manage, one: false });
                return None;
            }
            self.with_control = self.take && manage && !self.rejoined && self.viewer.rights & rights::CONTROL != 0;
            logln!("viewer comes in beside {}{}", b.who, if self.with_control { ", with control" } else { ", watching" });
        }
        self.held = false;
        self.say(&Hello::Ok);
        Some(Step::In)
    }

    /// How far it got, for the log when it doesn't get in: what reached this
    /// computer from it (and how much of that through the relay), what went
    /// out, the connection's states, and whether the encrypted link came up.
    pub fn trail(&self) -> String {
        let p = &self.viewer.peer;
        format!(
            "{} packets from it reached this computer ({} through the relay), {} went out to it; {}; encrypted connection {}; {} s in",
            p.received,
            p.received_relayed,
            p.sent,
            if self.states.is_empty() { "no connectivity checks".to_owned() } else { self.states.join(", ") },
            if self.viewer.connected { "up" } else { "never up" },
            self.since.elapsed().as_secs(),
        )
    }

    fn say(&mut self, hello: &Hello) {
        self.send(false, wire::hello_message(hello).as_bytes());
    }

    fn send(&mut self, binary: bool, data: &[u8]) {
        if let Some(id) = self.viewer.channel
            && let Some(mut ch) = self.viewer.peer.rtc.channel(id)
        {
            let _ = ch.write(binary, data);
        }
    }

    /// Pairing: a fresh code shown at the computer, for the device to type.
    fn start_pairing(&mut self, name: String, approvals: Option<&Approvals>) -> Option<Step> {
        if self.pairing.as_ref().is_some_and(|p| Instant::now() < p.until) {
            self.say(&Hello::Enter);
            return None;
        }
        let Some(approvals) = approvals else {
            self.turn_away("there's no way to show a code at the computer");
            return None;
        };
        let code = pairing::new_code();
        approvals.tell_for(
            format!("Pairing \u{201c}{name}\u{201d}"),
            format!("Type {code} on it to pair it with this computer. The code works for a minute."),
            Duration::from_secs(60),
        );
        logln!("pairing {name}: code shown at the computer");
        // For testing from a script, which can't read the notification;
        // never with diagnostics turned on from the server, whose logs an
        // admin can fetch (the code is for the person at the computer).
        if crate::diagnostics::from_environment() {
            logln!("pairing code: {code}");
        }
        self.pairing = Some(Pairing {
            code,
            name,
            until: Instant::now() + PAIRING_FOR,
            key: None,
        });
        self.say(&Hello::Enter);
        None
    }

    /// Who it is: its paired name, or the one it gave.
    pub fn who(&self) -> String {
        if let Some(v) = &self.vouched {
            return v.by.clone();
        }
        Access::load()
            .device(&self.fingerprint)
            .map(|d| d.name.clone())
            .or_else(|| self.name.clone())
            .unwrap_or_else(|| "A device".to_owned())
    }

    fn turn_away(&mut self, why: &str) {
        logln!("viewer turned away: {why}");
        self.say(&Hello::Denied);
        self.leaving = Some(Instant::now());
    }

    fn code(&self) -> String {
        pairing_code(&self.agent, &self.fingerprint, &self.session)
    }

    /// Keeps the link going for [wait] and deals with what it says.
    /// [watching]: whoever is watching now, if anyone.
    pub fn step(&mut self, wait: Duration, approvals: Option<&Approvals>, watching: Option<Watching>) -> Step {
        if self.leaving.is_some_and(|t| t.elapsed() > Duration::from_secs(2)) {
            return Step::Gone;
        }
        self.busy = watching.map(|w| Busy { key: w.key.to_owned(), fingerprint: w.fingerprint.to_owned(), who: w.who.to_owned(), full: w.full });
        // Held while another watched, for long: let go with word that it
        // went unanswered (or they never left), not that it was refused.
        if self.held && self.leaving.is_none() && self.since.elapsed() > HELD_FOR {
            logln!("viewer held while another watched: nobody answered");
            self.send(false, wire::ended_message("unanswered").as_bytes());
            self.leaving = Some(Instant::now());
        }
        // Held while someone else watched (or every place was taken), and
        // they've gone: in.
        if self.held && self.leaving.is_none() && self.someone_else().is_none_or(|b| !b.full && self.join) {
            logln!("viewer held while another watched: in now that they've gone");
            if let Some(step) = self.admit() {
                return step;
            }
        }
        if self.leaving.is_none() && !self.held && self.since.elapsed() > WAIT {
            logln!("viewer took too long to get in ({})", self.trail());
            self.turn_away("took too long");
        }
        if self.lost.is_some_and(|t| t.elapsed() > LOST_FOR) {
            // Nothing came from it at all: something between (a firewall, the
            // router, or the viewer's browser keeping a public page off the
            // local network) never let its checks through.
            logln!("viewer left while joining: no way through was found ({})", self.trail());
            return Step::Gone;
        }
        let events = match self.viewer.peer.run_until(Instant::now() + wait) {
            Ok(e) => e,
            Err(e) => {
                logln!("viewer dropped while joining: {e:#} ({})", self.trail());
                return Step::Gone;
            }
        };
        // Events after the one that lets it in are the stream's to handle
        // (the files channel opening beside the input one, say).
        let mut events = events.into_iter();
        while let Some(e) = events.next() {
            if let Some(step) = self.event(e, approvals) {
                if matches!(step, Step::In) {
                    self.viewer.leftover.extend(events);
                }
                return step;
            }
        }
        // Someone at the computer answered.
        if let Some((rx, _)) = &self.asked {
            match rx.try_recv() {
                Ok(answer @ (Answer::Yes | Answer::ViewOnly | Answer::TenMinutes)) => {
                    let (_, Asked::Once(name) | Asked::Server(name, _)) = self.asked.take().unwrap();
                    self.viewer.asked = true;
                    crate::session_report::asked(&crate::chat::split_name(&name).0, match answer {
                        Answer::ViewOnly => "view_only",
                        Answer::TenMinutes => "ten_minutes",
                        _ => "allowed",
                    }, self.asked_at);
                    match answer {
                        Answer::ViewOnly => {
                            logln!("viewer let in to watch only: {name}");
                            self.viewer.rights = 0;
                        }
                        Answer::TenMinutes => {
                            logln!("viewer let in, and for ten minutes: {name}");
                            accepted()
                                .lock()
                                .unwrap()
                                .insert(accepted_key(&self.fingerprint, &self.viewer.grant), Instant::now() + ACCEPTED_FOR);
                        }
                        _ => logln!("viewer let in this once: {name}"),
                    }
                    if let Some(step) = self.admit() {
                        return step;
                    }
                    return Step::Waiting;
                }
                Ok(Answer::No) | Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                    if let Some((_, Asked::Once(name) | Asked::Server(name, _))) = self.asked.take() {
                        crate::session_report::asked(&crate::chat::split_name(&name).0, "denied", self.asked_at);
                    }
                    self.turn_away("not allowed at the computer");
                }
                Err(std::sync::mpsc::TryRecvError::Empty) => {}
            }
        }
        Step::Waiting
    }

    /// One of the viewer's events while it waits: Some when that settles
    /// whether it's in.
    fn event(&mut self, e: Event, approvals: Option<&Approvals>) -> Option<Step> {
        match e {
            Event::MediaAdded(m) if m.kind == MediaKind::Video => self.viewer.mid = Some(m.mid),
            Event::MediaAdded(m) if m.kind == MediaKind::Audio => self.viewer.sound = Some(m.mid),
            Event::Connected => {
                logln!("viewer: the encrypted connection is up");
                self.viewer.connected = true;
            }
            // Files wait until it's let in.
            Event::ChannelOpen(id, label) if label == "files" => self.viewer.files_channel = Some(id),
            Event::ChannelData(d) if Some(d.id) == self.viewer.files_channel => {}
            // Moves wait too, and are never taken for the input channel.
            Event::ChannelOpen(id, label) if label == "moves" => self.viewer.moves_channel = Some(id),
            Event::ChannelData(d) if Some(d.id) == self.viewer.moves_channel => {}
            Event::ChannelOpen(id, label) => {
                self.viewer.channel = Some(id);
                // The monitor it had, connecting again ("input?o=1"): the
                // first picture is of it, which the let-in below can come
                // before any message. Which tab it is, and whether to take
                // over.
                let said = parse_label(&label);
                if said.monitor.is_some() {
                    self.viewer.show = said.monitor;
                }
                self.take = said.take;
                self.join |= said.join;
                self.instance = Some(said.instance.clone());
                self.viewer.instance = said.instance;
                let key = self.key();
                // Another took over from it, and is still watching: it's
                // told so again (it may not have heard the first time),
                // rather than let back in, or asked about at the computer,
                // by connecting again by itself. Its person's Connect Here
                // (or Join) says to come in.
                if self.take || self.join {
                    // Removed, and back as its person said (Reconnect):
                    // watching, never with control by itself.
                    self.rejoined |= was_replaced(&key) && self.someone_else().is_some();
                    clear_replaced(&key);
                } else if was_replaced(&key) && self.someone_else().is_some() {
                    // Removed by whoever's in control, its owner or an admin
                    // (Together): told again, not let back by itself.
                    logln!("viewer removed connected again by itself: told so");
                    self.send(false, wire::ended_message("removed").as_bytes());
                    self.leaving = Some(Instant::now());
                    return None;
                }
                let mut access = Access::load();
                // Back within moments of its session dropping (another
                // network, say), the same way it came: in again, as it was.
                let would_ask = access.ask_every_time || self.vouched.as_ref().is_some_and(|v| v.ask);
                if let Some(back) = back_again(&key, &self.viewer.grant, would_ask) {
                    logln!("viewer back: {}", self.who());
                    self.viewer.rights &= back.rights;
                    self.viewer.asked = back.asked;
                    self.back = true;
                    return self.admit();
                }
                // Told "10 minutes" a moment ago: in again without asking.
                if self.vouched.is_some() && accepted_now(&accepted_key(&self.fingerprint, &self.viewer.grant)) {
                    logln!("viewer let in: {} (accepted for ten minutes)", self.who());
                    self.viewer.asked = true;
                    return self.admit();
                }
                if let Some(v) = &self.vouched {
                    if v.ask || access.ask_every_time {
                        let by = v.by.clone();
                        let may = v.rights;
                        self.ask_at_computer(Asked::Server(by, may), approvals);
                        return None;
                    }
                    logln!("viewer let in: {} (through the server)", v.by);
                    return self.admit();
                }
                if access.device(&self.fingerprint).is_some() && !access.ask_every_time {
                    access.seen(&self.fingerprint);
                    let _ = access.save();
                    logln!("viewer let in: paired");
                    return self.admit();
                }
                let methods = access.methods().iter().map(|m| (*m).to_owned()).collect();
                self.say(&Hello::Ask(methods));
            }
            Event::ChannelData(d) if d.binary => {
                if let Some(ev) = wire::parse_auth(&d.data)
                    && let Some(step) = self.answer(ev, approvals)
                {
                    return Some(step);
                }
            }
            Event::ChannelData(d) => {
                let Ok(text) = std::str::from_utf8(&d.data) else { return None };
                // Its person said to join whoever's there, watching.
                if text.lines().any(|l| l == wire::JOIN) {
                    self.join = true;
                    if self.held && self.leaving.is_none() {
                        logln!("viewer's person said to join");
                        if let Some(step) = self.admit() {
                            return Some(step);
                        }
                    }
                }
                // Its person said to take over from whoever is watching.
                if text.lines().any(|l| l == wire::TAKE) {
                    self.take = true;
                    if self.held && self.leaving.is_none() {
                        logln!("viewer's person said to take over");
                        if let Some(step) = self.admit() {
                            return Some(step);
                        }
                    }
                }
                for ev in text.lines().filter_map(wire::parse) {
                    if let Some(step) = self.heard(ev, approvals) {
                        return Some(step);
                    }
                }
            }
            // How far the connection got, one line each: found a path, up,
            // lost (and back).
            Event::IceConnectionStateChange(state) => {
                let at = self.since.elapsed().as_millis();
                self.states.push(format!("{state:?} at {at} ms"));
                if state == IceConnectionState::Disconnected {
                    // Every path this computer tried has run out; the viewer's
                    // own checks may still come, so it's given a while.
                    logln!(
                        "viewer connection: lost while joining, waiting {} s for it ({})",
                        LOST_FOR.as_secs(),
                        self.trail()
                    );
                    self.lost.get_or_insert_with(Instant::now);
                } else {
                    logln!("viewer connection: {state:?} ({at} ms in)");
                    self.lost = None;
                }
            }
            _ => {}
        }
        None
    }

    /// A line from the viewer before it's in: how it wants its session,
    /// kept for when it is, or a way in, tried.
    fn heard(&mut self, ev: InputEvent, approvals: Option<&Approvals>) -> Option<Step> {
        match ev {
            InputEvent::MaxRate(r) => self.viewer.max_rate = r,
            // What the way to it takes (a server passing the picture on to a
            // browser may know before it's let in): kept for when it is.
            InputEvent::MaxBitrate(kbit) => {
                self.viewer.adapt.set_cap((kbit > 0).then(|| i64::from(kbit) * 1000), i64::MAX);
            }
            InputEvent::Sound(on) => self.viewer.sound_on = on,
            InputEvent::Paused(p) => self.viewer.paused = p,
            InputEvent::DisplaySize { width, height } => self.viewer.display = Some((width, height)),
            // The monitor it had, connecting again: the first picture is of it.
            InputEvent::ShowMonitor(n) => self.viewer.show = Some(n),
            // Its codec and Game Mode, as it has them saved: the first
            // picture is made that way.
            InputEvent::CodecPref(pref) => self.viewer.codec_pref = pref,
            InputEvent::GameMode(on) => self.viewer.game = on,
            // Its virtual display, made once it's in.
            InputEvent::VirtualDisplay(asked) => self.viewer.virtual_asked = Some(asked),
            ev => return self.answer(ev, approvals),
        }
        None
    }

    /// A way in, tried: Some when that settles it. Anything else it sends
    /// (a key, the pointer) waits until it's in, which is to say it's
    /// dropped.
    fn answer(&mut self, ev: InputEvent, approvals: Option<&Approvals>) -> Option<Step> {
        if self.leaving.is_some() {
            return None;
        }
        if let InputEvent::Pair(name) | InputEvent::Once(name) | InputEvent::Password { name, .. } = &ev
            && !name.is_empty()
        {
            self.name = Some(name.clone());
        }
        match ev {
            InputEvent::Pair(name) => self.start_pairing(name, approvals),
            InputEvent::Once(name) => self.ask_at_computer(Asked::Once(name), approvals),
            InputEvent::PairKey(message) => {
                let Some(code) = self
                    .pairing
                    .as_ref()
                    .filter(|p| Instant::now() < p.until)
                    .map(|p| p.code.clone())
                else {
                    self.pairing = None;
                    return self.wrong();
                };
                let exchange = Exchange::start(&code);
                let mine = exchange.message.clone();
                let Some(key) = exchange.finish(&message) else {
                    return self.wrong();
                };
                let mut reply = vec![b'K'];
                reply.extend_from_slice(&mine);
                reply.extend_from_slice(&pairing::proof(&key, "agent", &self.agent, &self.fingerprint));
                if let Some(p) = self.pairing.as_mut() {
                    p.key = Some(key);
                }
                self.send(true, &reply);
                None
            }
            InputEvent::PairProof(proof) => {
                let key = self.pairing.as_mut().and_then(|p| p.key.take());
                let good = key.is_some_and(|key| {
                    pairing::proof_matches(&key, "viewer", &self.agent, &self.fingerprint, &proof)
                });
                if !good {
                    return self.wrong();
                }
                let name = self.pairing.take().map(|p| p.name).unwrap_or_default();
                let mut access = Access::load();
                access.pair(&self.fingerprint, &name);
                let _ = access.save();
                logln!("viewer paired: {name}");
                if let Some(a) = approvals {
                    a.tell(format!("Paired \u{201c}{name}\u{201d}"), format!("{name} connects to this computer on its own now."));
                }
                self.admit()
            }
            InputEvent::Password {
                password,
                remember,
                name,
            } => {
                let mut access = Access::load();
                if !access.password_matches(&password) {
                    return self.wrong();
                }
                if remember {
                    access.pair(&self.fingerprint, &name);
                    let _ = access.save();
                    logln!("viewer paired with the password: {name}");
                }
                // Ask Every Time: someone at the computer allows every
                // connection, the password's too.
                if access.ask_every_time {
                    logln!("the password is right: asking at the computer");
                    return self.ask_at_computer(Asked::Once(name), approvals);
                }
                if !remember {
                    logln!("viewer let in with the password");
                }
                self.admit()
            }
            InputEvent::OneTime(code) => {
                let mut access = Access::load();
                if !access.use_one_time(&code) {
                    return self.wrong();
                }
                let _ = access.save();
                if access.ask_every_time {
                    logln!("the one-time code is right: asking at the computer");
                    let name = self.name.clone().unwrap_or_else(|| "Someone".to_owned());
                    return self.ask_at_computer(Asked::Once(name), approvals);
                }
                logln!("viewer let in with the one-time code");
                self.admit()
            }
            _ => None,
        }
    }

    fn wrong(&mut self) -> Option<Step> {
        self.tries += 1;
        if self.tries >= TRIES {
            self.turn_away("too many wrong tries");
        } else {
            self.say(&Hello::Wrong);
        }
        None
    }

    /// Waiting for someone at the computer to answer whether it may come in.
    pub fn waiting_at_computer(&self) -> bool {
        self.asked.is_some()
    }

    fn ask_at_computer(&mut self, asked: Asked, approvals: Option<&Approvals>) -> Option<Step> {
        if self.asked.is_some() {
            return None;
        }
        let Some(approvals) = approvals else {
            self.turn_away("there's no way to ask at the computer");
            return None;
        };
        let code = self.code();
        let (title, body) = match &asked {
            Asked::Once(name) => (
                format!("Allow \u{201c}{name}\u{201d} to Connect?"),
                format!("{name} wants to control this computer, this once. Allow it only if it shows this code."),
            ),
            Asked::Server(name, may) => server_question(name, *may),
        };
        // Nothing but watching: View Only would be all they'd get anyway.
        let watch = matches!(asked, Asked::Server(_, may) if may & rights::ALL == 0);
        self.asked = Some((approvals.ask(title, body, Some(code), watch), asked));
        self.asked_at = crate::access::now();
        self.say(&Hello::Wait);
        None
    }
}

/// The question about someone the server sent, worded from what they may
/// do: a share link's guest and a View Only share only watch, and saying
/// "control" of them is both untrue and alarming. Someone who can't control
/// but was given files or the clipboard is said to have those.
fn server_question(name: &str, may: u8) -> (String, String) {
    let (title, body) = server_question_words(name, may);
    // A help session: the person is told a report of it goes to the server
    // (the app's and the help page's words, helpReportNotice).
    if crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed) {
        return (title, format!("{body} {}", crate::session_report::NOTICE));
    }
    (title, body)
}

fn server_question_words(name: &str, may: u8) -> (String, String) {
    let check = "Allow it only if you expect them, and they see this code.";
    if may & rights::CONTROL != 0 {
        return (format!("Allow {name} to Connect?"), format!("{name} wants to see and control this computer. {check}"));
    }
    let also = match (may & rights::FILES != 0, may & rights::CLIPBOARD != 0) {
        (true, true) => " They can send and fetch files and use the clipboard, but can't control it.",
        (true, false) => " They can send and fetch files, but can't control it.",
        (false, true) => " They can use the clipboard, but can't control it.",
        (false, false) => " They can't control it.",
    };
    (format!("Allow {name} to Watch?"), format!("{name} wants to watch this computer.{also} {check}"))
}

#[cfg(test)]
mod question_tests {
    use super::*;

    #[test]
    fn someone_who_may_only_watch_is_not_said_to_control() {
        let (title, body) = server_question("Guest (link 3fK2)", 0);
        assert_eq!(title, "Allow Guest (link 3fK2) to Watch?");
        assert!(body.contains("wants to watch this computer. They can't control it."));
        assert!(!body.contains("see and control"));
        // Files without control: said, and still no "control".
        let (title, body) = server_question("Sam", rights::FILES);
        assert_eq!(title, "Allow Sam to Watch?");
        assert!(body.contains("They can send and fetch files, but can't control it."));
        let (title, body) = server_question("Alex", rights::ALL);
        assert_eq!(title, "Allow Alex to Connect?");
        assert!(body.contains("see and control"));
        // And a virtual display, which changes the desktop, goes with control.
        assert!(!rights::may_change_displays(0));
        assert!(!rights::may_change_displays(rights::FILES | rights::CLIPBOARD));
        assert!(rights::may_change_displays(rights::CONTROL));
    }
}

#[cfg(test)]
mod back_tests {
    use super::*;

    fn link(by: &str, ask: bool, rights: u8) -> String {
        grant_of(Some(&Vouched { by: by.to_owned(), ask, rights, join: false }))
    }

    #[test]
    fn back_the_same_way_is_let_in() {
        let open = link("Guest (link 0d96)", false, rights::ALL);
        seen_now("fp-same", &open, rights::ALL, false);
        assert!(back_again("fp-same", &open, false).is_some());
        assert!(back_again("fp-same", "direct", false).is_none());
    }

    #[test]
    fn another_link_that_asks_first_is_asked() {
        // The bypass: watching through an open link, then opening a link
        // that asks first, in the same browser.
        seen_now("fp-other", &link("Guest (link 0d96)", false, 0), 0, false);
        let ask_first = link("Guest (link a12e)", true, rights::ALL);
        assert!(back_again("fp-other", &ask_first, true).is_none());
    }

    #[test]
    fn more_rights_or_asking_now_means_the_door_again() {
        seen_now("fp-rights", &link("Priya", false, 0), 0, false);
        assert!(back_again("fp-rights", &link("Priya", false, rights::ALL), false).is_none());
        // Ask Every Time turned on since: not allowed at the computer last
        // time, so it's asked now.
        let same = link("Priya", false, 0);
        assert!(back_again("fp-rights", &same, true).is_none());
        assert!(back_again("fp-rights", &same, false).is_some());
    }

    #[test]
    fn allowed_at_the_computer_comes_back_as_it_was() {
        let ask_first = link("Guest (link a12e)", true, rights::ALL);
        // Let in to watch only.
        seen_now("fp-asked", &ask_first, 0, true);
        let back = back_again("fp-asked", &ask_first, true).expect("back without asking again");
        assert_eq!(back.rights, 0);
    }

    #[test]
    fn ten_minutes_is_for_the_device_and_way_it_was_said_to() {
        let link = link("Guest (link a12e)", true, rights::ALL);
        accepted().lock().unwrap().insert(accepted_key("fp-ten", &link), Instant::now() + ACCEPTED_FOR);
        assert!(accepted_now(&accepted_key("fp-ten", &link)));
        // Another browser holding the same link, going by the same name.
        assert!(!accepted_now(&accepted_key("fp-ten-other", &link)));
        assert!(!accepted_now(&accepted_key("fp-ten", &grant_of(None))));
    }

    #[test]
    fn changing_a_way_in_forgets_who_came_that_way() {
        seen_now("fp-direct", "direct", rights::ALL, false);
        let open = link("Alex", false, rights::ALL);
        seen_now("fp-server", &open, rights::ALL, false);
        forget_direct();
        assert!(back_again("fp-direct", "direct", false).is_none());
        assert!(back_again("fp-server", &open, false).is_some());
    }

    #[test]
    fn leaving_on_purpose_is_forgotten() {
        let open = link("Alex", false, rights::ALL);
        seen_now("fp-left", &open, rights::ALL, false);
        forget("fp-left");
        assert!(back_again("fp-left", &open, false).is_none());
    }
}

#[cfg(test)]
mod tab_tests {
    use super::*;

    fn joining(fingerprint: &str, instance: &str) -> Joining {
        let peer = periscope_stream::peer::Peer::new("127.0.0.1", None).unwrap();
        let mut j = Joining::new(peer, fingerprint.into(), "agent".into(), None, "session".into());
        j.instance = Some(instance.into());
        j.viewer.instance = instance.into();
        j
    }

    fn busy(fingerprint: &str, instance: &str, who: &str, full: bool) -> Option<Busy> {
        Some(Busy { key: key_of(fingerprint, instance), fingerprint: fingerprint.into(), who: who.into(), full })
    }

    /// A channel of its own, as the viewer's input channel opening.
    fn open(j: &mut Joining, label: &str) -> Option<Step> {
        let id = j.viewer.peer.rtc.direct_api().create_data_channel(Default::default());
        j.event(Event::ChannelOpen(id, label.to_owned()), None)
    }

    #[test]
    fn the_channel_name_says_the_monitor_the_tab_and_taking_over() {
        assert_eq!(parse_label("input"), Label::default());
        assert_eq!(parse_label("input?o=1").monitor, Some(Some(1)));
        assert_eq!(parse_label("input?o=-1").monitor, Some(None));
        let all = parse_label("input?o=2&i=k3f9-a&take=1");
        assert_eq!(all, Label { monitor: Some(Some(2)), instance: "k3f9-a".into(), take: true, join: false });
        assert!(parse_label("input?i=k3f9-a&join=1?o=2").join);
        // As viewers write it now: "?o=" last, after its own "?", which an
        // agent from before tab names still reads as the monitor.
        let now = "input?i=k3f9-a&take=1?o=2";
        assert_eq!(parse_label(now), all);
        assert_eq!(now.split_once("?o=").and_then(|(_, n)| n.parse::<i32>().ok()), Some(2));
        // A name that isn't one is no name (it can't reach the log or a key).
        assert_eq!(parse_label("input?i=a%20b\u{1e}").instance, "");
        assert_eq!(parse_label(&format!("input?i={}", "a".repeat(65))).instance, "");
    }

    #[test]
    fn another_tab_of_the_same_browser_is_not_back_again() {
        let open = grant_of(Some(&Vouched { by: "Alex".into(), ask: false, rights: rights::ALL, join: false }));
        seen_now(&key_of("fp-tabs", "tab-a"), &open, rights::ALL, false);
        // The same tab on a new connection (another network): straight in.
        assert!(back_again(&key_of("fp-tabs", "tab-a"), &open, false).is_some());
        // The same browser's other tab: through its door.
        assert!(back_again(&key_of("fp-tabs", "tab-b"), &open, false).is_none());
    }

    #[test]
    fn someone_else_on_is_asked_about_first_and_nobody_is_let_go() {
        let mut b = joining("fp-ask", "tab-b");
        b.busy = busy("fp-ask", "tab-a", "Alex (Chrome on Linux)", false);
        // Through its door, but another tab is on: held, asked to join.
        assert!(b.admit().is_none());
        assert!(b.held);
        // Its person says Join: in, watching.
        b.join = true;
        assert!(matches!(b.admit(), Some(Step::In)));
        assert!(!b.with_control);
        // The same tab back (a network change) is never asked.
        let mut a = joining("fp-ask", "tab-a");
        a.busy = busy("fp-ask", "tab-a", "Alex", false);
        assert!(matches!(a.admit(), Some(Step::In)));
        // Nobody on: in.
        let mut c = joining("fp-other", "x");
        assert!(matches!(c.admit(), Some(Step::In)));
    }

    #[test]
    fn take_over_joins_with_control_only_for_the_owner_or_an_admin() {
        // A viewer from before Together says Take Over: in, watching.
        let mut s = joining("fp-share", "t1");
        s.viewer.rights = rights::ALL;
        s.busy = busy("fp-owner", "t", "Jay", false);
        s.take = true;
        assert!(matches!(s.admit(), Some(Step::In)));
        assert!(!s.with_control);
        // The owner or an admin: in, with control.
        let mut o = joining("fp-admin", "t2");
        o.viewer.rights = rights::ALL | rights::MANAGE;
        o.busy = busy("fp-share", "t1", "Sam", false);
        o.take = true;
        assert!(matches!(o.admit(), Some(Step::In)));
        assert!(o.with_control);
        // Watching only (a share link's guest) never has control.
        let mut g = joining("fp-guest", "t3");
        g.viewer.rights = rights::MANAGE;
        g.busy = busy("fp-share", "t1", "Sam", false);
        g.take = true;
        assert!(matches!(g.admit(), Some(Step::In)));
        assert!(!g.with_control);
    }

    #[test]
    fn with_as_many_on_as_may_be_one_waits_for_room() {
        let mut b = joining("fp-full", "tab-b");
        b.busy = busy("fp-x", "tab-a", "Alex", true);
        assert!(b.admit().is_none());
        assert!(b.held);
        // Room again (one left): in, watching.
        b.busy = busy("fp-x", "tab-a", "Alex", false);
        assert!(matches!(b.admit(), Some(Step::In)));
        // A viewer from before tab names can't be asked to wait: turned away.
        let mut old = joining("fp-old", "");
        old.busy = busy("fp-x", "tab-a", "Alex", true);
        assert!(old.admit().is_none());
        assert!(old.leaving.is_some());
    }

    #[test]
    fn a_held_viewer_comes_in_once_the_other_has_gone() {
        let mut b = joining("fp-held", "tab-b");
        b.busy = busy("fp-held", "tab-a", "Alex", false);
        assert!(b.admit().is_none());
        assert!(matches!(b.step(Duration::ZERO, None, None), Step::In));
    }

    #[test]
    fn a_viewer_from_before_tab_names_isnt_asked() {
        // No "i=": it can't be asked, so it joins, watching.
        let mut old = joining("fp-old", "");
        old.busy = busy("fp-other", "t", "Jay", false);
        assert!(matches!(old.admit(), Some(Step::In)));
    }

    #[test]
    fn one_removed_from_connecting_again_by_itself_is_told_again() {
        let key = key_of("fp-replaced", "tab-a");
        mark_replaced(&key);
        let peer = periscope_stream::peer::Peer::new("127.0.0.1", None).unwrap();
        let mut a = Joining::new(peer, "fp-replaced".into(), "agent".into(), Some(Vouched { by: "Jay".into(), ask: false, rights: rights::ALL, join: false }), "s".into());
        a.busy = busy("fp-new", "x", "Alex", false);
        // By itself (no take=1): told it was removed, and let go.
        assert!(open(&mut a, "input?i=tab-a").is_none());
        assert!(a.leaving.is_some());
        assert!(was_replaced(&key));
        // Its person's Connect Here (take=1): the mark goes, and it's in.
        let peer = periscope_stream::peer::Peer::new("127.0.0.1", None).unwrap();
        let mut b = Joining::new(peer, "fp-replaced".into(), "agent".into(), Some(Vouched { by: "Jay".into(), ask: false, rights: rights::ALL | rights::MANAGE, join: false }), "s".into());
        b.busy = busy("fp-new", "x", "Alex", false);
        assert!(matches!(open(&mut b, "input?i=tab-a&take=1"), Some(Step::In)));
        assert!(!was_replaced(&key));
        // Back watching, even for its owner or an admin: removed by one of
        // them, it doesn't take control back by reconnecting.
        assert!(!b.with_control);
    }
}

#[cfg(test)]
mod rights_tests {
    use super::rights::*;

    #[test]
    fn what_is_withheld_is_named() {
        assert!(limits(ALL).is_empty());
        assert_eq!(limits(0), ["control", "files", "clipboard"]);
        assert_eq!(limits(CONTROL | CLIPBOARD), ["files"]);
    }
}

#[cfg(test)]
mod before_in_tests {
    use super::*;

    fn joining() -> Joining {
        let peer = periscope_stream::peer::Peer::new("127.0.0.1", None).unwrap();
        Joining::new(peer, "fp-before".into(), "agent".into(), None, "session".into())
    }

    #[test]
    fn how_it_wants_its_session_is_kept_while_it_signs_in() {
        let mut j = joining();
        // What the viewer sends as its channel opens, before it's let in.
        for line in ["r 30", "a 0", "C h265", "f 1", "V 1920 1080 1.5", "o 1", "Q 800"] {
            assert!(j.heard(wire::parse(line).unwrap(), None).is_none(), "{line}");
        }
        assert_eq!(j.viewer.max_rate, 30);
        // What the way to it takes, said by a server before it was in.
        assert_eq!(j.viewer.adapt.bitrate(15_000_000), 800_000);
        assert!(!j.viewer.sound_on);
        assert_eq!(j.viewer.codec_pref, "h265");
        assert!(j.viewer.game);
        assert_eq!(j.viewer.virtual_asked, Some(Some((1920, 1080, 1.5))));
        assert_eq!(j.viewer.show, Some(Some(1)));
    }
}
