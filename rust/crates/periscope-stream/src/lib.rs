//! Periscope's own protocol, between the app and the agent on a machine:
//! the machine's screen as H.264 (or H.265) over WebRTC, and the app's pointer and
//! keys back on a data channel ([wire]).
//!
//! This crate holds what both ends share ([peer], [wire]) and the app's
//! side of a session ([run_session]). The agent is its own binary.
//!
//! The app reaches the agent directly, on the same network, posting its
//! WebRTC offer to the agent's web port for the answer; or from anywhere,
//! through a Periscope Server, when the app carries the offer there and
//! brings the answer back ([Me::via_server]).

#[cfg(feature = "sound")]
mod audio;
/// Without sound (the server): no player, said so once.
#[cfg(not(feature = "sound"))]
mod audio {
    pub struct Player;
    impl Player {
        pub fn new() -> anyhow::Result<Self> {
            anyhow::bail!("built without sound")
        }
        pub fn packet(&mut self, _opus: &[u8]) {}
        pub fn broken(&self) -> bool {
            false
        }
    }
    pub fn chime() {}
}
/// A soft chime for a chat message, through this device's sound output;
/// returns when it's played (call it off the caller's thread).
pub fn chat_chime() {
    audio::chime();
}
pub mod adapt;
pub mod files;
pub mod forward;
pub mod host;
pub mod host_files;
pub mod identity;
mod pacing;
pub mod pairing;
pub mod peer;
pub mod record;
pub mod stun;
pub mod tunnel;
pub mod wire;

use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, SyncSender, TrySendError, channel, sync_channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use periscope_core::{ConnectionConfig, FrameSink};
use periscope_rdp::h264::AnyFramingDecoder;
use periscope_vnc::VncInput;
use str0m::change::SdpAnswer;
use str0m::channel::ChannelId;
use str0m::media::{Direction, KeyframeRequestKind, MediaKind, Mid};
use str0m::{Event, IceConnectionState};
use tokio::sync::mpsc::UnboundedReceiver;
use tokio::sync::mpsc::error::TryRecvError;

/// What a session reports, as it goes.
#[derive(Debug, Clone, PartialEq)]
pub enum StreamUpdate {
    Connecting,
    Connected { width: u16, height: u16 },
    FirstFrame,
    Resized { width: u16, height: u16 },
    /// What the pointer looks like: an ordinary arrow until the agent says.
    Cursor(periscope_core::CursorUpdate),
    /// Where the computer's pointer is, as fractions of the picture (None:
    /// on a monitor not shown), for drawing it while the mouse is captured.
    Pointer(Option<(f32, f32)>),
    /// The virtual display is made, and which screen it is (after the
    /// monitors); or it's gone, or couldn't be made (None).
    VirtualDisplay(Option<u16>),
    /// Which screen the computer's pointer is on, and which the window in
    /// use is on (None: not known), as they change: for following them.
    Follow { cursor: Option<u16>, focus: Option<u16> },
    /// A chat message from whoever's at the computer.
    Chat(wire::ChatMessage),
    /// A chat message sent from here got there (its id).
    ChatAck(String),
    /// Whoever's at the computer was shown the chat message [id] from here,
    /// and every one before it (an agent with About.chat_live only).
    ChatSeen(String),
    /// Whoever's at the computer is typing, or stopped (chat_live only).
    ChatTyping(bool),
    /// Once a second: frames shown, bitrate, the picture's size, how it's
    /// being decoded ("H.265, hardware", as the browser viewer words it) and
    /// how long a picture took to decode, in milliseconds.
    Stats {
        fps: f32,
        kbps: u32,
        width: u16,
        height: u16,
        decoder: String,
        decode_ms: f32,
        /// Pictures that arrived and were skipped in the last second because
        /// the decoder was behind (the phone can't keep up).
        dropped: u32,
        /// Gaps in what arrived (lost packets) in the last second.
        gaps: u32,
    },
    /// The machine's monitors, where they sit in the every-monitor picture.
    Monitors(Vec<wire::MonitorRect>),
    /// Something was copied on the computer.
    Clipboard(String),
    /// What the computer is: its system, desktop, graphics card.
    About(wire::About),
    /// How the connection is doing, and what the picture gives up for it.
    Quality(wire::Quality),
    /// It dropped (another network, say) and is connecting again in
    /// place, the last picture held; pictures coming again say it's back.
    Reconnecting,
    /// Files copied on the computer.
    FilesCopied(Vec<files::Copied>),
    /// A controller here was touched for the first time (its description):
    /// the app says whether it plays on the computer.
    ControllerSeen(String),
    /// A picture copied on the computer (PNG).
    ClipboardImage(Vec<u8>),
    /// A printout from the computer (Remote Printing): its file's name, its
    /// pages when counted, the PDF.
    Printed { name: String, pages: Option<u32>, pdf: Vec<u8> },
    /// Being let in: "ask" with the ways the agent offers, "wait" while
    /// someone at the computer decides, "wrong" after a wrong password or
    /// code, "ok" once in. [code] is the pairing code this device shows,
    /// which the computer's matches.
    Auth {
        state: String,
        methods: Vec<String>,
        code: String,
    },
    /// This device's offer, for the app to take to the Periscope Server
    /// (see [Me::via_server]); the session waits for [Control::Answer].
    Offer(String),
    /// The computer isn't the one this device knew at this address: its
    /// fingerprint, and the one remembered. The session waits for
    /// [Control::Trust].
    Certificate { fingerprint: String, previous: String },
    /// The computer, known now by this fingerprint, let this device in:
    /// worth remembering, so another answering there later is noticed.
    Trusted(String),
    Disconnected(Option<String>),
    Error(String),
    /// The sign-in screen, lock screen or an admin prompt is up on the
    /// computer (or gone), and its agent can't show it: it runs for one
    /// person, and only the service reaches those.
    SignInScreen(bool),
    /// The keyboard and mouse at the computer, blocked or not (see
    /// wire::InputBlock).
    InputBlock(wire::InputBlock),
    /// Privacy Mode at the computer (see wire::Privacy).
    Privacy(wire::Privacy),
    /// Someone helped from a browser started Periscope Help: their computer
    /// is this server device, to control there.
    Handoff(i64),
    /// Pictures are shown straight from the graphics card (the sink's card
    /// texture), or through memory again.
    PicturesOnCard(bool),
    /// Another viewer's drawing (wire::AgentMessage::Draw): its JSON, with
    /// "from" and "name", for the app's draw layer.
    Draw(String),
    /// Who's on the computer (Together, wire::AgentMessage::People).
    People(wire::People),
    /// Where another person points (wire::AgentMessage::PersonPointer).
    PersonPointer { id: u32, at: Option<(f32, f32)> },
    /// Something among the people on it (wire::AgentMessage::Goings).
    Goings(wire::Goings),
}

/// What the app asks of a session, beyond input.
#[derive(Debug, Clone, PartialEq)]
pub enum Control {
    /// The mouse moved this far while captured, as the mouse reported it:
    /// the pointer moves by it, as a real mouse's does, for games.
    MoveBy(f32, f32),
    /// A phone or tablet's own button (Back, Home, Recents), for one being
    /// helped (wire::InputEvent::Nav).
    Nav(wire::Nav),
    /// Pointing at a place on a phone being helped, only watching
    /// (wire::InputEvent::Point).
    Point { x: f64, y: f64 },
    /// A game controller's whole state (see wire::InputEvent::Gamepad), for
    /// the computer to play as a controller plugged into it.
    Gamepad { pad: u8, buttons: u32, sticks: [i16; 4], triggers: [u8; 2] },
    /// A controller unplugged here.
    GamepadGone(u8),
    /// A controller here was touched for the first time this session
    /// (described: its name and layout): the app is told, to say so.
    ControllerSeen(String),
    /// A line for the computer's log (the viewer's "t" lines): what this
    /// device found, as "controller seen: ...".
    Note(String),
    /// Show this monitor alone (from 0), or every monitor when None.
    ShowMonitor(Option<u16>),
    /// A virtual display for this screen (its pixels and scale), shown
    /// alone after the monitors; or None, done with it.
    VirtualDisplay(Option<(u32, u32, f64)>),
    /// Disconnecting on purpose, just before the session's closed: the
    /// agent needn't keep anything for it to come back to.
    Leave,
    /// Game Mode on or off (see wire::InputEvent::GameMode).
    GameMode(bool),
    /// The keyboard and mouse at the computer blocked, or not (see
    /// wire::InputEvent::BlockInput).
    BlockInput(bool),
    /// Privacy Mode on or off (see wire::InputEvent::Privacy).
    Privacy(bool),
    /// Lock on Disconnect for this session ("X 1", "X 0").
    LockOnLeave(bool),
    /// A chat message to whoever's at the computer: its id (the app's,
    /// unique) and text. Sent again after a reconnect until it's
    /// acknowledged ([StreamUpdate::ChatAck]).
    Chat { id: String, text: String },
    /// The computer's chat message [id], and every one before it, was shown
    /// to the person here. Said only to an agent with About.chat_live.
    ChatSeen(String),
    /// The person here is typing, or stopped (chat_live only).
    ChatTyping(bool),
    /// Leave a Note (wire::InputEvent::Note): kept and shown at the
    /// computer once nobody's viewing.
    LeaveNote { id: String, text: String },
    /// Drawing on the computer's screen (wire::InputEvent::Draw): a batch
    /// of a stroke, an undo, a clear or Keep, as its JSON object.
    Draw(String),
    /// The refresh rate of the screen the session is on: the most frames a
    /// second worth having.
    DisplayRate(u32),
    /// The size of the screen the session is on, in its pixels, times how
    /// far it's zoomed in: more pixels than that aren't worth sending.
    DisplaySize(u32, u32),
    /// The session can't be seen (the app is in the background), or can
    /// again: the agent stops sending meanwhile.
    Paused(bool),
    /// Sound on or off (muted), without reconnecting.
    Sound(bool),
    /// Ways in (see [StreamUpdate::Auth]): pair this device, be let in
    /// this once, a password (and whether to pair with it), a one-time code.
    Pair,
    /// The pairing code shown at the computer, as typed.
    PairCode(String),
    Once,
    Password { password: String, remember: bool },
    OneTime(String),
    /// Whether to go ahead with a computer that isn't the one remembered.
    Trust(bool),
    /// The answer to [StreamUpdate::Offer], from the server; or why there's
    /// none.
    Answer(Result<String, String>),
    /// Record what's received into this (see [record]), or stop: the
    /// computer is told either way, so whoever is at it knows.
    Record(Option<record::RecordTap>),
    /// The video codec preference changed (see [set_video_codec]): the
    /// computer is told, and changes what it sends where it can.
    Codec,
    /// Take over from whoever is watching, as the person said to (see
    /// wire::Hello::Busy): "T 1".
    Take,
    /// Join whoever is watching, watching (Together; see
    /// wire::Hello::Busy's joinable): "J 1".
    Join,
    /// Asks of the people on the computer (wire::Together): "A ...".
    Together(wire::Together),
    /// The pointer left the picture ("u -"): its named pointer goes.
    PointGone,
    /// A frame's pen samples (wire::InputEvent::Pen), its "i" lines in
    /// order, sent as one message on the input channel.
    Pen(String),
}

/// This device, as the agent knows it: its identity (kept by the app, so
/// pairing lasts) and its name, shown at the computer when it asks.
pub struct Me {
    pub identity: Option<identity::Identity>,
    pub name: String,
    /// Connecting through a Periscope Server: the app carries the offer
    /// there (it's signed in, and speaks HTTPS as the device trusts it),
    /// and the server's relay stands in when there's no direct way. The
    /// config's host is then the server's.
    pub via_server: bool,
    /// The server's public address services (its PERISCOPE_STUN; empty when
    /// that's off or it relays every connection), asked instead of the
    /// defaults in a session through it; None when the server named none
    /// (one from before it did), and the defaults are asked (see
    /// [stun::viewer_servers]). Nothing is asked in a session straight to
    /// an agent.
    pub stun: Option<Vec<String>>,
    /// Where the app's file requests come from and their answers go (see
    /// [files]); none, and the session offers no files.
    pub files: Option<Arc<files::FilesLink>>,
    /// The app's port forwards (see [forward]); none, and the session
    /// offers none.
    pub forwards: Option<Arc<forward::ForwardLink>>,
    /// Rung by whatever hands the session input (a tap, a key, a
    /// controller), so it goes out at once rather than on the loop's next turn.
    pub bell: Arc<peer::Bell>,
    /// This session, to the agent ("i=" in the input channel's name): the
    /// same session back after a drop is let straight in, and another one
    /// of this device is another viewer. The app keeps it for as long as the
    /// session's screen is open.
    pub instance: String,
    /// The person said to take over from whoever is watching (Connect
    /// Here, Connect Anyway): only the first connection says so, so a
    /// connection made again by itself never takes the computer back.
    pub take: bool,
}

/// The name of the input channel: the monitor chosen before (connecting
/// again), this session ([Me::instance]) and whether to take over.
/// The monitor goes last, after its own "?": agents from before tab names
/// read everything after "?o=" as the monitor.
pub fn input_label(monitor: Option<Option<u16>>, instance: &str, take: bool) -> String {
    let mut params = Vec::new();
    if !instance.is_empty() {
        params.push(format!("i={instance}"));
    }
    if take {
        params.push("take=1".to_owned());
    }
    let mut label = if params.is_empty() { "input".to_owned() } else { format!("input?{}", params.join("&")) };
    if let Some(Some(n)) = monitor {
        label.push_str(&format!("?o={n}"));
    }
    label
}

#[cfg(test)]
mod label_tests {
    use super::*;

    #[test]
    fn an_agent_from_before_tab_names_still_finds_the_monitor() {
        assert_eq!(input_label(None, "", false), "input");
        assert_eq!(input_label(Some(Some(1)), "", false), "input?o=1");
        let label = input_label(Some(Some(2)), "k3f9", true);
        assert_eq!(label, "input?i=k3f9&take=1?o=2");
        // How an agent before tab names read it.
        assert_eq!(label.split_once("?o=").and_then(|(_, n)| n.parse::<i32>().ok()), Some(2));
    }
}

/// File data queued on its channel at most.
const FILES_BUFFER: usize = 2 << 20;

/// Port forwards' data queued on their channel at most.
const FORWARD_BUFFER: usize = 2 << 20;

/// How long the server has to bring the agent's answer back.
const SERVER_ANSWER: Duration = Duration::from_secs(30);

/// Why a session ended when the computer turned this device away.
pub const DENIED: &str = "The computer didn't let this device in";

/// Whether two fingerprints are the same, however they're written.
fn same_fingerprint(a: &str, b: &str) -> bool {
    let norm = |s: &str| {
        s.chars()
            .filter(char::is_ascii_hexdigit)
            .collect::<String>()
            .to_ascii_uppercase()
    };
    norm(a) == norm(b)
}

/// Frame rates asked for, stepping down while the decoder falls behind and
/// back up while it keeps up.
const RATE_STEPS: [u32; 9] = [30, 45, 60, 72, 90, 120, 144, 165, 240];

/// The rate a step below [rate].
fn step_below(rate: u32) -> u32 {
    RATE_STEPS.iter().rev().copied().find(|r| *r < rate).unwrap_or(RATE_STEPS[0])
}

/// The rate a step above [rate], or none when that's the top.
fn step_above(rate: u32) -> Option<u32> {
    RATE_STEPS.iter().copied().find(|r| *r > rate)
}

/// How long to wait for the agent to answer and the link to come up.
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);

/// Runs a session until the agent goes away or [input] is closed (the app
/// ended it). Blocking: give it a thread of its own.
///
/// Input arrives in the VNC session's form, since that's what the app's
/// session screen already produces: a pointer position with a button mask,
/// and keys with their XT scancode.
pub fn run_session(
    config: &ConnectionConfig,
    sink: Arc<dyn FrameSink>,
    mut on_update: impl FnMut(StreamUpdate),
    mut input: UnboundedReceiver<VncInput>,
    mut control: UnboundedReceiver<Control>,
    hardware_decode: bool,
    me: Me,
) {
    on_update(StreamUpdate::Connecting);
    let mut asked = Asked {
        display_rate: 60,
        display_size: None,
        paused: false,
        sound_on: config.play_audio,
        monitor: None,
        virtual_display: None,
        pads: Default::default(),
        chat: Vec::new(),
        game: false,
        recording: None,
        connected_before: false,
    };
    // Since when it's been connecting again in place, after a drop.
    let mut again: Option<Instant> = None;
    let result = loop {
        let mut live = false;
        let mut update = |u: StreamUpdate| {
            // Showing pictures: connected, and the tries at connecting again
            // start over.
            if matches!(u, StreamUpdate::Stats { .. }) {
                live = true;
            }
            on_update(u);
        };
        let result = session(
            config,
            sink.clone(),
            &mut update,
            &mut input,
            &mut control,
            hardware_decode,
            &me,
            &mut asked,
        );
        if live {
            again = None;
        }
        // Moved to another network, or the connection dropped once it was
        // up: connected again at once, in place, the last picture held and
        // what was asked of it (the monitor, sound) carried over, for as
        // long as a new network takes to come up. Not when the app ended
        // it, the computer said no, or it never got going.
        let dropped = match &result {
            Ok(Some(reason)) => {
                reason == NETWORK_CHANGED || (reason == WENT_AWAY && (live || again.is_some()))
            }
            Ok(None) => false,
            Err(e) => {
                let e = format!("{e:#}");
                (live || again.is_some()) && !e.contains("certificate") && !e.contains("refused")
            }
        };
        let within = again.get_or_insert_with(Instant::now).elapsed() < RECONNECT_FOR;
        if !dropped || !within || control.is_closed() {
            break result;
        }
        if let Some(link) = &me.files {
            link.interrupted();
        }
        if let Some(link) = &me.forwards {
            link.interrupted();
        }
        on_update(StreamUpdate::Reconnecting);
        std::thread::sleep(Duration::from_millis(if live { 200 } else { 1000 }));
    };
    if let Some(link) = &me.files {
        link.closed();
    }
    if let Some(link) = &me.forwards {
        link.closed();
    }
    match result {
        Ok(reason) => on_update(StreamUpdate::Disconnected(reason)),
        Err(e) => on_update(StreamUpdate::Error(format!("{e:#}"))),
    }
}

const NETWORK_CHANGED: &str = "the network changed";
const WENT_AWAY: &str = "the agent went away";

/// How long nothing at all may come from the agent (no picture, no report,
/// no answer to a connection check) before the connection is taken to be
/// gone, sooner than ICE would say so. And how long its reports alone may
/// stop, with other traffic still coming: they come every two seconds on a
/// channel that sends a lost one again only after a second or three, so one
/// late is no sign of anything; none for this long is an agent that's stuck.
/// The browser viewer goes by the same two (viewer.html, `silent`).
const SILENT_FOR: Duration = Duration::from_secs(6);
const NO_REPORT_FOR: Duration = Duration::from_secs(15);

/// Whether an agent that reports is gone: [quiet] since anything came from
/// it, [unreported] since its last message on the input channel.
fn went_away(quiet: Duration, unreported: Duration) -> bool {
    quiet > SILENT_FOR || unreported > NO_REPORT_FOR
}

/// How a session's end starts when the computer let this device in but
/// couldn't share its screen (the agent's reason follows after ": ").
pub const NO_SCREEN: &str = "the computer couldn't share its screen";

/// Why a session ends when another device connected in its place.
pub const REPLACED: &str = "another device connected to the computer";

/// Why a session connecting again by itself ends when someone else is on
/// now (who follows), or this device's other session ([BUSY_SAME]).
pub const BUSY: &str = "someone else is connected: ";
pub const BUSY_SAME: &str = "this computer is open in another session here";

/// Why a session ends when it waited beside another (its In Use question,
/// or for them to leave) and nobody answered in time.
pub const UNANSWERED: &str = "nobody answered in time";

/// How long a dropped session tries to connect again in place before it
/// says it's over: a minute and a half, as the browser viewer tries.
const RECONNECT_FOR: Duration = Duration::from_secs(90);

/// What the app asked of a session, carried to the next when it connects
/// again in place.
#[derive(Clone, Debug)]
struct Asked {
    display_rate: u32,
    display_size: Option<(u32, u32)>,
    paused: bool,
    sound_on: bool,
    monitor: Option<Option<u16>>,
    /// A virtual display asked for: the screen's pixels and scale.
    virtual_display: Option<(u32, u32, f64)>,
    /// Each controller's latest state ("g …"), sent again whole after a
    /// pause or a reconnect: the app sends only changes, and one made
    /// while the session couldn't send (a button let go) would be lost,
    /// holding it there.
    pads: std::collections::BTreeMap<u8, String>,
    /// Chat messages sent and not yet acknowledged, in order: sent again on
    /// a connection made again (the agent takes each id once).
    chat: Vec<(String, String)>,
    /// Game Mode, said again on a connection made again.
    game: bool,
    /// A recording, fed on a connection made again too.
    recording: Option<record::RecordTap>,
    /// A connection was made before in this session: one made again never
    /// says to take over ([Me::take]).
    connected_before: bool,
}

fn session(
    config: &ConnectionConfig,
    sink: Arc<dyn FrameSink>,
    on_update: &mut impl FnMut(StreamUpdate),
    input: &mut UnboundedReceiver<VncInput>,
    control: &mut UnboundedReceiver<Control>,
    hardware_decode: bool,
    me: &Me,
    carried: &mut Asked,
) -> Result<Option<String>> {
    let agent = (config.host.as_str(), config.port)
        .to_socket_addrs()
        .with_context(|| format!("couldn't find {}", config.host))?
        .next()
        .with_context(|| format!("couldn't find {}", config.host))?;

    // The address this device reaches the agent from.
    let local_ip = route_ip(agent)?.to_string();

    let mut peer = peer::Peer::viewer(&local_ip, me.identity.as_ref(), offer_h265(hardware_decode, &*sink))?;
    // Input the app hands over wakes this connection's loop (see Me::bell).
    me.bell.set(peer.waker().ok());
    if let Some(link) = &me.forwards {
        let bell = me.bell.clone();
        link.set_bell(Arc::new(move || bell.ring()));
    }
    // From anywhere: this device's public address too, so the two can
    // connect straight across the internet where the routers allow it.
    // Asked of the services the server names, as the agent and a browser do.
    let servers = stun::viewer_servers(me.stun.as_deref());
    if me.via_server && !servers.is_empty() {
        match peer.learn_public_address(&servers) {
            Some(public) => tracing::info!("agent session: public address {public}"),
            None => tracing::info!("agent session: no public address learned"),
        }
    }
    let mut api = peer.rtc.sdp_api();
    let video = api.add_media(MediaKind::Video, Direction::RecvOnly, None, None, None);
    // Sound is always offered, so it can be turned on mid-session; while it's
    // off the agent is told, and sends none.
    let sound = Some(api.add_media(MediaKind::Audio, Direction::RecvOnly, None, None, None));
    let mut sound_on = carried.sound_on;
    // The monitor chosen before, when connecting again: in the channel's
    // name, so the agent's first picture is of it.
    // Connected before in this session: this is a connection made again by
    // itself, which never says to take over, and which ends (Connect Here)
    // rather than asks if someone else is on now.
    let again = carried.connected_before;
    api.add_channel(input_label(carried.monitor, &me.instance, me.take && !again));
    carried.connected_before = true;
    let (offer, pending) = api.apply().context("couldn't make an offer")?;

    // The offer goes without this device's own addresses, as a browser's
    // does: the agent then answers wherever the app's packets come from.
    // Across subnets, or through NAT, a router passes those replies but
    // may drop packets the agent starts toward an address of its own
    // choosing, which left the handshake unanswered.
    let offer = offer.to_sdp_string();
    // Controls that come while this waits (on the server, or the person),
    // kept for after.
    let mut deferred: std::collections::VecDeque<Control> = Default::default();
    let answer = if me.via_server {
        on_update(StreamUpdate::Offer(without_candidates(&offer)));
        let asked = Instant::now();
        loop {
            match control.try_recv() {
                Ok(Control::Answer(Ok(answer))) => break answer,
                Ok(Control::Answer(Err(why))) => bail!("{why}"),
                Ok(other) => deferred.push_back(other),
                Err(TryRecvError::Disconnected) => return Ok(None),
                Err(TryRecvError::Empty) if asked.elapsed() > SERVER_ANSWER => {
                    bail!("the server didn't answer")
                }
                Err(TryRecvError::Empty) => std::thread::sleep(Duration::from_millis(20)),
            }
        }
    } else {
        post_offer(agent, &without_candidates(&offer))?
    };
    let mine = identity::sdp_fingerprint(&offer).context("this device's offer has no fingerprint")?;
    let theirs = identity::sdp_fingerprint(&answer).context("the agent's answer doesn't name one certificate")?;
    // Another computer answering where a known one was: nothing more
    // happens until the person says whether to go on.
    if let Some(pin) = config.certificate_pin.as_deref()
        && !same_fingerprint(pin, &theirs)
    {
        on_update(StreamUpdate::Certificate {
            fingerprint: theirs.clone(),
            previous: pin.to_owned(),
        });
        let asked = Instant::now();
        loop {
            match control.try_recv() {
                Ok(Control::Trust(true)) => break,
                Ok(Control::Trust(false)) => bail!("certificate not trusted"),
                Ok(other) => deferred.push_back(other),
                Err(TryRecvError::Disconnected) => return Ok(None),
                Err(TryRecvError::Empty) if asked.elapsed() > Duration::from_secs(120) => {
                    bail!("certificate not trusted")
                }
                Err(TryRecvError::Empty) => std::thread::sleep(Duration::from_millis(50)),
            }
        }
    }
    let known = config.certificate_pin.is_some();
    let code = identity::pairing_code(&theirs, &mine, &identity::session_of(&offer, &answer));
    let auth = |state: &str, methods: &[String]| StreamUpdate::Auth {
        state: state.to_owned(),
        methods: methods.to_vec(),
        code: code.clone(),
    };
    let mut methods: Vec<String> = Vec::new();
    // Pairing by a typed code, under way (see crate::pairing).
    let mut exchange: Option<pairing::Exchange> = None;
    // Through the server: its relay over a WebSocket too, where this
    // device's UDP doesn't get through (a network that lets only web out).
    if let Some((url, addr)) = tunnel::named_in(&answer)
        && let Err(e) = peer.relay_tunnel_for_viewer(addr, url)
    {
        tracing::warn!("relay over a WebSocket not started: {e:#}");
    }
    let answer = SdpAnswer::from_sdp_string(&answer).context("the agent's answer wasn't SDP")?;
    // The computer the encryption will hold to is the one checked above.
    if identity::answer_held_to(&answer).as_deref() != Some(theirs.as_str()) {
        bail!("the agent's answer names one certificate and connects with another");
    }
    peer.rtc.sdp_api().accept_answer(pending, answer)?;

    // Decoding runs on a thread of its own, so this loop keeps the socket
    // drained: a phone that decodes in 15 ms while packets arrive would
    // otherwise overflow its receive buffer and lose them.
    let shared = Arc::new(Shared::default());
    let (mut jobs, mut updates) = spawn_decoder(sink.clone(), shared.clone(), hardware_decode)?;
    // Jobs handed to the decoder, and when it last finished one: a decoder
    // that stops finishing them (a hardware one can hang) is replaced.
    let (mut queued, mut last_done, mut progress) = (0u64, 0u64, Instant::now());
    // The agent's size, for a replacement decoder.
    let mut screen: Option<(u32, u32)> = None;
    let mut channel: Option<ChannelId> = None;
    // The codec the pictures are in, for the Stats line.
    let mut last_video = Video::H264;
    // When the agent was last heard on the input channel; it reports every
    // couple of seconds once it's one that does (`q`), so a long silence
    // there, or a shorter one of everything, says the connection is gone,
    // sooner than ICE does (went_away).
    let mut last_heard = Instant::now();
    let mut beats = false;
    let mut files_channel: Option<ChannelId> = None;
    // Pointer moves on a channel of their own, unordered and never resent,
    // once the agent says it takes one (About::moves); numbered, so it drops
    // one overtaken by a newer.
    let mut moves_channel: Option<ChannelId> = None;
    let mut moves_open = false;
    let mut move_seq = 0u64;
    // The pointer's place as last said ("m x y"), and when, while the last
    // move went on the moves channel (and so may be lost, or come late):
    // said again on input before the next button or key, and once the
    // pointer stops, so it never rests where a lost move left it.
    let mut unsettled: Option<(String, Instant)> = None;
    // A message for the files channel it had no room for yet.
    let mut files_held: Option<(bool, Vec<u8>)> = None;
    // Port forwards' channel, opened once the agent says it carries them,
    // and a message for it with no room yet.
    let mut forward_channel: Option<ChannelId> = None;
    let mut forward_held: Option<(bool, Vec<u8>)> = None;
    let mut connected = false;
    let mut pointer = Pointer::default();
    let started = Instant::now();
    // How far it got, for the message if it stalls.
    let mut reached: Vec<String> = Vec::new();
    // For the once-a-second stats.
    let (mut bytes, mut since) = (0u64, Instant::now());
    // A lost packet breaks every picture after it until the next keyframe;
    // one is asked for at once, but not more than a few times a second; one
    // held back by that is still asked for once the wait is over.
    let mut asked_keyframe: Option<Instant> = None;
    let mut owe_keyframe = false;
    // Gaps, keyframes asked for and pictures skipped in the last second:
    // the numbers told to the agent.
    let (mut gaps, mut asked, mut skipped) = (0u32, 0u32, 0u32);
    // Fell behind: pictures are skipped until a keyframe to start again from.
    // Nothing is decoded before the first keyframe: frames before one
    // depend on a picture this decoder never had, and a hardware decoder
    // given one can fail outright.
    let mut skipping = true;
    // The most frames a second to ask for: the screen's refresh rate (60
    // until the app says), and the most this decoder has kept up with,
    // found by stepping down when it falls behind two seconds running and
    // back up after ten good ones.
    let mut display_rate = carried.display_rate;
    let mut display_size: Option<(u32, u32)> = carried.display_size;
    let mut told_size: Option<(u32, u32)> = None;
    let mut decode_cap: Option<u32> = None;
    let (mut struggling, mut steady) = (0u32, 0u32);
    let mut told_rate: Option<u32> = None;
    let mut paused = carried.paused;
    let mut monitor = carried.monitor;
    // Asked again on a connection made again: the agent keeps the same one
    // for a minute.
    let mut virtual_display = carried.virtual_display;
    let mut told_virtual = false;
    let mut pads = carried.pads.clone();
    let mut told_pads = false;
    let mut chat = carried.chat.clone();
    let mut told_chat = false;
    // Whether the agent takes ack, seen and typing (its About says), and
    // its chat messages to say got here once it's known that it does.
    let mut chat_live = false;
    let mut chat_acks: Vec<String> = Vec::new();
    let mut game = carried.game;
    // Off is how a connection starts: only on needs saying.
    let mut told_game = !game;
    // A recording, said again on a connection made again (the computer
    // starts out not knowing).
    let mut recording = carried.recording.clone();
    let mut told_recording = recording.is_none();
    // Frame Pacing: pictures held until they're due (see [pacing]).
    let mut pacer = pacing::Pacer::new(Instant::now());
    let mut held: std::collections::VecDeque<(Instant, Arc<[u8]>, Video, u64, Instant)> = std::collections::VecDeque::new();
    // The agent's sound, played from its first packet.
    let mut player: Option<audio::Player> = None;
    let mut no_player = false;
    // When an output that failed was last made again: tried every two
    // seconds until one plays.
    let mut player_tried: Option<Instant> = None;
    // Sound packets played in the last second.
    let mut heard = 0u32;
    // Time pictures waited here before decoding, and how many, this second.
    let mut held_for = Duration::ZERO;
    let mut held_count = 0u32;
    let mut last_snapshot = Instant::now();

    loop {
        *carried = Asked {
            display_rate,
            display_size,
            paused,
            sound_on,
            monitor,
            virtual_display,
            pads: pads.clone(),
            chat: chat.clone(),
            game,
            recording: recording.clone(),
            connected_before: true,
        };
        if shared.want_keyframe.swap(false, Ordering::Relaxed) {
            owe_keyframe = true;
        }
        // H.265 wouldn't decode here: the agent is asked to send H.264.
        if shared.h265_failed.swap(false, Ordering::Relaxed) {
            HEVC_FAILED.store(true, Ordering::Relaxed);
            tracing::warn!("agent session: H.265 isn't decoding here, asking for H.264");
            if let Some(id) = channel
                && let Some(mut ch) = peer.rtc.channel(id)
            {
                let _ = ch.write(false, b"C h264");
            }
            owe_keyframe = true;
        }
        // A copy of the picture for a screenshot, or every minute for the
        // host list's "as last seen": it's made from a keyframe.
        // A picture on the card that couldn't be shown: the next one comes
        // through memory, as soon as it can.
        if sink.keyframe_wanted() {
            owe_keyframe = true;
        }
        // Pictures on the card: a copy is made of the next picture when one's
        // wanted, which a still screen sends only when asked.
        if shared.on_card.load(Ordering::Relaxed) && !paused && last_snapshot.elapsed() > Duration::from_millis(500) && sink.snapshot_pending() {
            owe_keyframe = true;
            last_snapshot = Instant::now();
        }
        if shared.direct.load(Ordering::Relaxed)
            && !paused
            && last_video == Video::H264
            && (sink.snapshot_wanted() || last_snapshot.elapsed() > SNAPSHOT_EVERY)
        {
            shared.snapshot_owed.store(true, Ordering::Relaxed);
            owe_keyframe = true;
            last_snapshot = Instant::now();
        }
        let mut media_mid = None;
        // Back as soon as anything arrives or the app rings with input, else
        // when the next held picture is due.
        let mut until = Instant::now() + Duration::from_millis(2);
        if let Some((due, ..)) = held.front() {
            until = until.min((*due).max(Instant::now()));
        }
        for e in peer.step(until)? {
            if let Event::IceConnectionStateChange(state) = &e {
                reached.push(format!("{state:?}"));
            }
            match e {
                Event::Connected => connected = true,
                Event::ChannelOpen(id, label) if label == "files" => files_channel = Some(id),
                Event::ChannelOpen(id, label) if label == "forward" => {
                    forward_channel = Some(id);
                    if let Some(link) = &me.forwards {
                        link.opened();
                    }
                }
                Event::ChannelData(d) if forward_channel.is_some() && Some(d.id) == forward_channel => {
                    if let Some(link) = &me.forwards {
                        link.incoming(d.binary, &d.data);
                    }
                }
                Event::ChannelOpen(id, _) if Some(id) == moves_channel => moves_open = true,
                Event::ChannelData(d) if Some(d.id) == files_channel => {
                    match me.files.as_ref().and_then(|l| l.incoming(d.binary, &d.data)) {
                        Some(files::Pushed::Copied(list)) => on_update(StreamUpdate::FilesCopied(list)),
                        Some(files::Pushed::Image(png)) => on_update(StreamUpdate::ClipboardImage(png)),
                        Some(files::Pushed::Printed { name, pages, pdf }) => on_update(StreamUpdate::Printed { name, pages, pdf }),
                        None => {}
                    }
                }
                Event::ChannelOpen(id, _) => {
                    channel = Some(id);
                    told_rate = None;
                    if let Some(mut ch) = peer.rtc.channel(id) {
                        let _ = ch.write(false, format!("a {}", u8::from(sound_on)).as_bytes());
                        // The codec preferred, as the browser viewer says it.
                        let _ = ch.write(false, format!("C {}", video_pref_word()).as_bytes());
                    }
                    if paused && let Some(mut ch) = peer.rtc.channel(id) {
                        let _ = ch.write(false, b"p 1");
                    }
                    // The monitor chosen before connecting again.
                    if let Some(n) = monitor
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        let _ = ch.write(false, format!("o {}", n.map_or(-1, i32::from)).as_bytes());
                    }
                }
                Event::ChannelData(d) if d.binary => {
                    if let Some(cursor) = wire::parse_cursor(&d.data) {
                        on_update(StreamUpdate::Cursor(cursor));
                    } else if let Some(text) = wire::parse_clipboard(&d.data) {
                        on_update(StreamUpdate::Clipboard(text));
                    } else if d.data.first() == Some(&b'K')
                        && d.data.len() == 1 + pairing::MESSAGE + pairing::PROOF
                        && let Some(exchange) = exchange.take()
                    {
                        // The computer's half of pairing: its proof is
                        // checked here first, and a code that doesn't match
                        // gets no proof back, only zeros.
                        let (theirs_msg, their_proof) = d.data[1..].split_at(pairing::MESSAGE);
                        let key = exchange.finish(theirs_msg);
                        let proof = key
                            .filter(|k| pairing::proof_matches(k, "agent", &theirs, &mine, their_proof))
                            .map(|k| pairing::proof(&k, "viewer", &theirs, &mine))
                            .unwrap_or([0; pairing::PROOF]);
                        if let Some(id) = channel
                            && let Some(mut ch) = peer.rtc.channel(id)
                        {
                            let mut reply = vec![b'k'];
                            reply.extend_from_slice(&proof);
                            let _ = ch.write(true, &reply);
                        }
                    }
                }
                Event::ChannelData(d) if Some(d.id) == channel && {
                    last_heard = Instant::now();
                    false
                } => {}
                Event::ChannelData(d) => {
                    let Ok(text) = std::str::from_utf8(&d.data) else { continue };
                    for msg in text.lines().filter_map(wire::parse_agent) {
                        match msg {
                            wire::AgentMessage::ScreenSize { width, height } => {
                                screen = Some((width, height));
                                queued += 1;
                                let _ = jobs.send(Job::Screen(width, height));
                            }
                            wire::AgentMessage::Monitors(list) => {
                                on_update(StreamUpdate::Monitors(list));
                            }
                            wire::AgentMessage::Pointer(at) => on_update(StreamUpdate::Pointer(at)),
                            wire::AgentMessage::VirtualDisplay(at) => on_update(StreamUpdate::VirtualDisplay(at)),
                            wire::AgentMessage::Follow { cursor, focus } => on_update(StreamUpdate::Follow { cursor, focus }),
                            wire::AgentMessage::SignInScreen(up) => on_update(StreamUpdate::SignInScreen(up)),
                            wire::AgentMessage::InputBlock(state) => on_update(StreamUpdate::InputBlock(state)),
                            wire::AgentMessage::Privacy(state) => on_update(StreamUpdate::Privacy(state)),
                            wire::AgentMessage::Handoff(device) => on_update(StreamUpdate::Handoff(device)),
                            wire::AgentMessage::Chat(m) => {
                                chat_acks.push(m.id.clone());
                                on_update(StreamUpdate::Chat(m));
                            }
                            wire::AgentMessage::ChatAck(id) => {
                                chat.retain(|(sent, _)| *sent != id);
                                on_update(StreamUpdate::ChatAck(id));
                            }
                            wire::AgentMessage::ChatSeen(id) => on_update(StreamUpdate::ChatSeen(id)),
                            wire::AgentMessage::ChatTyping(on) => on_update(StreamUpdate::ChatTyping(on)),
                            wire::AgentMessage::Draw(json) => on_update(StreamUpdate::Draw(json)),
                            wire::AgentMessage::People(p) => on_update(StreamUpdate::People(p)),
                            wire::AgentMessage::PersonPointer { id, at } => on_update(StreamUpdate::PersonPointer { id, at }),
                            wire::AgentMessage::Goings(g) => on_update(StreamUpdate::Goings(g)),
                            wire::AgentMessage::Quality(q) => {
                                beats = true;
                                on_update(StreamUpdate::Quality(q));
                            }
                            // Another device took over: over, and not to be
                            // connected again in place.
                            wire::AgentMessage::Ended(why) => {
                                return Ok(Some(if why == "replaced" {
                                    REPLACED.to_owned()
                                } else if why == "unanswered" {
                                    UNANSWERED.to_owned()
                                } else {
                                    format!("the computer ended the session: {why}")
                                }));
                            }
                            // Let in, but there's no screen to show: over,
                            // and said, rather than a drop tried again and
                            // again (each try may ask at the computer).
                            wire::AgentMessage::NoScreen(detail) => {
                                return Ok(Some(if detail.is_empty() { NO_SCREEN.to_owned() } else { format!("{NO_SCREEN}: {detail}") }));
                            }
                            wire::AgentMessage::About(about) => {
                                chat_live = about.chat_live;
                                if !chat_live {
                                    chat_acks.clear();
                                }
                                // Files go on a channel of their own, so they
                                // never hold up input: opened now, once the
                                // agent says it takes one.
                                if about.moves && moves_channel.is_none() {
                                    moves_channel = Some(peer.rtc.direct_api().create_data_channel(
                                        str0m::channel::ChannelConfig {
                                            label: "moves".to_owned(),
                                            ordered: false,
                                            reliability: str0m::channel::Reliability::MaxRetransmits { retransmits: 0 },
                                            ..Default::default()
                                        },
                                    ));
                                }
                                if about.files && me.files.is_some() && files_channel.is_none() {
                                    files_channel = Some(peer.rtc.direct_api().create_data_channel(
                                        str0m::channel::ChannelConfig {
                                            label: "files".to_owned(),
                                            ..Default::default()
                                        },
                                    ));
                                    // Told of files copied there, to paste or save here.
                                    if let Some(link) = &me.files {
                                        link.watch_copied();
                                    }
                                }
                                // Port forwards: what it carries, and their
                                // channel once it carries any.
                                if let Some(link) = &me.forwards {
                                    link.about(about.forwards.clone());
                                    if matches!(about.forwards.as_deref(), Some("local" | "lan")) && forward_channel.is_none() {
                                        forward_channel = Some(peer.rtc.direct_api().create_data_channel(str0m::channel::ChannelConfig {
                                            label: "forward".to_owned(),
                                            ..Default::default()
                                        }));
                                    }
                                }
                                on_update(StreamUpdate::About(about));
                            }
                            wire::AgentMessage::Hello(wire::Hello::Ok) => {
                                on_update(auth("ok", &methods));
                                if !known {
                                    on_update(StreamUpdate::Trusted(theirs.clone()));
                                }
                            }
                            wire::AgentMessage::Hello(wire::Hello::Ask(m)) => {
                                methods = m;
                                on_update(auth("ask", &methods));
                            }
                            wire::AgentMessage::Hello(wire::Hello::Wait) => {
                                on_update(auth("wait", &methods));
                            }
                            wire::AgentMessage::Hello(wire::Hello::Enter) => {
                                on_update(auth("enter", &methods));
                            }
                            wire::AgentMessage::Hello(wire::Hello::Wrong) => {
                                on_update(auth("wrong", &methods));
                            }
                            wire::AgentMessage::Hello(wire::Hello::Denied) => {
                                return Ok(Some(DENIED.to_owned()));
                            }
                            // Someone else is watching: the person is asked
                            // whether to take over ("busy", with who, and
                            // "same" when it's this device).
                            wire::AgentMessage::Hello(wire::Hello::Busy { same, locked, who, joinable, manage, one }) => {
                                // Connecting again by itself: never asks
                                // mid-session; over, with Connect Here.
                                if again {
                                    return Ok(Some(if same { BUSY_SAME.to_owned() } else { format!("{BUSY}{who}") }));
                                }
                                let mut said = vec![who];
                                if same {
                                    said.push("same".to_owned());
                                }
                                if locked {
                                    said.push("locked".to_owned());
                                }
                                // Together: it may come in watching ("J 1"),
                                // and an owner or admin's Take Over comes in
                                // with control.
                                if joinable {
                                    said.push("joinable".to_owned());
                                }
                                if manage {
                                    said.push("manage".to_owned());
                                }
                                // A phone or browser being helped: one
                                // helper at a time.
                                if one {
                                    said.push("one".to_owned());
                                }
                                on_update(auth("busy", &said));
                            }
                        }
                    }
                }
                Event::MediaData(m) if Some(m.mid) == sound => {
                    bytes += m.data.len() as u64;
                    // Into a recording too, as it came (Opus), whatever's
                    // heard here.
                    if let Some(tap) = &recording {
                        tap.push_sound(&m.data, m.time.rebase(str0m::media::Frequency::FORTY_EIGHT_KHZ).numer(), m.network_time);
                    }
                    if paused || !sound_on {
                        continue;
                    }
                    // An output that failed (a Bluetooth headset gone, the
                    // sound server restarted) is let go, and another made on
                    // whatever the output is now.
                    if player.as_ref().is_some_and(audio::Player::broken) {
                        player = None;
                        player_tried = Some(Instant::now());
                        tracing::info!("sound output failed: opening it again");
                    }
                    // Started with the first sound, once; a device with no
                    // way to play it goes without. After a failure, tried
                    // again every two seconds.
                    let retry_due = player_tried.is_some_and(|t| t.elapsed() >= Duration::from_secs(2));
                    if player.is_none() && (!no_player || retry_due) {
                        let again = player_tried.is_some();
                        if !again || retry_due {
                            match audio::Player::new() {
                                Ok(p) => {
                                    if again {
                                        tracing::info!("sound output open again");
                                    }
                                    player = Some(p);
                                    player_tried = None;
                                    no_player = false;
                                }
                                Err(e) => {
                                    if again {
                                        player_tried = Some(Instant::now());
                                    } else {
                                        tracing::warn!("no sound: {e:#}");
                                        no_player = true;
                                    }
                                }
                            }
                        }
                    }
                    if let Some(p) = player.as_mut() {
                        p.packet(&m.data);
                        heard += 1;
                    }
                }
                Event::MediaData(m) if m.mid == video => {
                    media_mid = Some(m.mid);
                    bytes += m.data.len() as u64;
                    if !m.contiguous {
                        gaps += 1;
                        owe_keyframe = true;
                    }
                    // Anything still coming as the agent hears of a pause.
                    if paused {
                        continue;
                    }
                    let video = if m.params.spec().codec == str0m::format::Codec::H265 { Video::H265 } else { Video::H264 };
                    if video != last_video {
                        last_video = video;
                        tracing::info!("agent session: the picture is {}", video.name());
                    }
                    // Held for its time (Frame Pacing), or not at all; the
                    // least delay always in Game Mode.
                    let captured = m.time.as_micros();
                    let cushion = if game { 0 } else { PACING_MS.load(Ordering::Relaxed) };
                    let due = pacer.due(m.network_time, captured, Duration::from_millis(u64::from(cushion)));
                    held.push_back((due, m.data, video, captured, m.network_time));
                }
                Event::IceConnectionStateChange(IceConnectionState::Disconnected) => {
                    // Never up: the way to the computer was never found, which is
                    // not the computer going away (and is said so, with how much
                    // got through, as a timeout would).
                    if !connected {
                        bail!(
                            "the agent at {agent} didn't answer: no way to reach it was found from {local_ip} ({}; {} sent, {} received)",
                            if reached.is_empty() { "no ICE".to_owned() } else { reached.join(", ") },
                            peer.sent,
                            peer.received,
                        );
                    }
                    return Ok(Some(WENT_AWAY.to_owned()));
                }
                _ => {}
            }
        }
        // Pictures that are due go to the decoder, and to a recording.
        while held.front().is_some_and(|f| f.0 <= Instant::now()) {
            let Some((_, data, video, captured, arrived)) = held.pop_front() else { break };
            if skipping && !is_keyframe(&data, video) {
                skipped += 1;
                continue;
            }
            skipping = false;
            match jobs.try_send(Job::Frame(data.clone(), video)) {
                Ok(()) => {
                    queued += 1;
                    // How long it waited here before decoding, for the agent's
                    // log (the browser says its jitter buffer's the same way).
                    held_for += arrived.elapsed();
                    held_count += 1;
                    if let Some(tap) = &recording {
                        let codec = match video {
                            Video::H264 => record::Codec::H264,
                            Video::H265 => record::Codec::H265,
                        };
                        tap.push(&data, codec, captured, shared.shown(), arrived);
                    }
                }
                // The decoder is behind: skip ahead to a keyframe rather
                // than fall further behind.
                Err(TrySendError::Full(_)) => {
                    skipping = true;
                    skipped += 1;
                    owe_keyframe = true;
                }
                Err(TrySendError::Disconnected(_)) => bail!("the decoder stopped"),
            }
        }
        // Skipping ahead and the keyframe asked for hasn't come (lost, or
        // the agent missed the ask): ask again. A recording starts from one
        // too.
        let recording_waits = recording.as_ref().is_some_and(record::RecordTap::waiting);
        if (skipping || recording_waits) && asked_keyframe.is_none_or(|t| t.elapsed() > Duration::from_secs(1)) {
            owe_keyframe = true;
        }
        // The decoder has work and hasn't finished any for a while: it's
        // stuck. A fresh one takes over from the next keyframe.
        let done = shared.done.load(Ordering::Relaxed);
        if done != last_done || queued == done {
            (last_done, progress) = (done, Instant::now());
        } else if progress.elapsed() > DECODER_STALL {
            shared.generation.fetch_add(1, Ordering::Relaxed);
            (jobs, updates) = spawn_decoder(sink.clone(), shared.clone(), hardware_decode)?;
            (queued, last_done, progress) = (done, done, Instant::now());
            if let Some((w, h)) = screen {
                queued += 1;
                let _ = jobs.send(Job::Screen(w, h));
            }
            skipping = true;
            owe_keyframe = true;
        }
        if owe_keyframe
            && asked_keyframe.is_none_or(|t| t.elapsed() > Duration::from_millis(300))
            && let Some(mid) = media_mid.or(shared.mid())
            && let Some(mut writer) = peer.rtc.writer(mid)
        {
            let _ = writer.request_keyframe(None, KeyframeRequestKind::Pli);
            asked_keyframe = Some(Instant::now());
            owe_keyframe = false;
            asked += 1;
        }
        if let Some(mid) = media_mid {
            shared.set_mid(mid);
        }
        while let Ok(update) = updates.try_recv() {
            on_update(update);
        }

        if since.elapsed() >= Duration::from_secs(1) {
            // This device moved to another network (Wi-Fi to mobile data,
            // say): this connection's address is gone, or no longer the way
            // out. Ended now, for the app to connect again at once, rather
            // than left frozen until the link times out.
            if route_ip(agent).is_ok_and(|ip| ip.to_string() != local_ip) {
                return Ok(Some(NETWORK_CHANGED.to_owned()));
            }
            if beats && went_away(peer.silent_for(), last_heard.elapsed()) {
                return Ok(Some(WENT_AWAY.to_owned()));
            }
            let secs = since.elapsed().as_secs_f32();
            let (frames, decode_time, hardware) = shared.take_stats();
            if let Some((w, h)) = shared.shown() {
                let per_frame = decode_time.as_secs_f32() * 1000.0 / frames.max(1) as f32;
                let hardware = match (hardware, shared.direct.load(Ordering::Relaxed)) {
                    (true, true) => "hardware direct",
                    (true, false) => "hardware",
                    _ => "software",
                };
                let kbps = (bytes as f32 * 8.0 / 1000.0 / secs) as u32;
                if let Some(id) = channel
                    && let Some(mut ch) = peer.rtc.channel(id)
                {
                    let _ = ch.write(
                        false,
                        format!(
                            "t {:.0} of {} fps, {w}x{h}, {hardware} decode {per_frame:.1} ms, held {:.1} ms, {gaps} gaps, {asked} keyframes asked, {skipped} skipped, {heard} sound, {kbps} kbit/s",
                            frames as f32 / secs,
                            told_rate.unwrap_or(0),
                            held_for.as_secs_f32() * 1000.0 / held_count.max(1) as f32,
                        )
                        .as_bytes(),
                    );
                }
                on_update(StreamUpdate::Stats {
                    fps: frames as f32 / secs,
                    kbps,
                    width: w as u16,
                    height: h as u16,
                    // "Direct" (drawn straight to the screen) is for the
                    // agent's log above; to a person it's hardware.
                    decoder: format!("{}, {}", last_video.name(), hardware.trim_end_matches(" direct")),
                    decode_ms: per_frame,
                    dropped: skipped,
                    gaps,
                });
            }
            // Falling behind two seconds running asks for a step fewer
            // frames; ten seconds keeping up, a step more, up to the screen's.
            if skipped > 0 && !paused {
                (struggling, steady) = (struggling + 1, 0);
            } else {
                (struggling, steady) = (0, steady + 1);
            }
            if struggling >= 2 {
                decode_cap = Some(step_below(told_rate.unwrap_or(display_rate)));
                struggling = 0;
            } else if steady >= 10
                && let Some(cap) = decode_cap
            {
                decode_cap = step_above(cap).filter(|r| *r < display_rate);
                steady = 0;
            }
            (gaps, asked, skipped, heard) = (0, 0, 0, 0);
            (held_for, held_count) = (Duration::ZERO, 0);
            (bytes, since) = (0, Instant::now());
        }
        if !connected && started.elapsed() > CONNECT_TIMEOUT {
            // Reached, then nothing more got through: a router on the way
            // lets a connection's first packets by and drops the rest.
            if reached.iter().any(|s| s == "Connected" || s == "Completed") {
                bail!(
                    "the agent at {agent} was reached, but the connection stopped after its first packets (from {local_ip}: {}; {} sent, {} received)",
                    reached.join(", "),
                    peer.sent,
                    peer.received,
                );
            }
            bail!(
                "the agent at {agent} didn't answer (from {local_ip}: {}; {} sent, {} received)",
                if reached.is_empty() { "no ICE".to_owned() } else { reached.join(", ") },
                peer.sent,
                peer.received,
            );
        }

        while let Some(c) = deferred.pop_front().or_else(|| control.try_recv().ok()) {
            let say = match c {
                Control::Pair => format!("P {}", me.name),
                Control::PairCode(code) => {
                    let started = pairing::Exchange::start(&code);
                    if let Some(id) = channel
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        let mut msg = vec![b'K'];
                        msg.extend_from_slice(&started.message);
                        let _ = ch.write(true, &msg);
                    }
                    exchange = Some(started);
                    continue;
                }
                Control::Once => format!("N {}", me.name),
                Control::Password { password, remember } => {
                    if let Some(id) = channel
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        let _ = ch.write(true, &wire::password_message(&password, remember, &me.name));
                    }
                    continue;
                }
                Control::OneTime(code) => {
                    if let Some(id) = channel
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        let _ = ch.write(true, &wire::one_time_message(&code));
                    }
                    continue;
                }
                Control::Trust(_) | Control::Answer(_) => continue,
                Control::ShowMonitor(n) => {
                    monitor = Some(n);
                    format!("o {}", n.map_or(-1, i32::from))
                }
                Control::Leave => "L 1".to_owned(),
                Control::Take => wire::TAKE.to_owned(),
                Control::Join => wire::JOIN.to_owned(),
                Control::Together(t) => wire::together_message(t),
                Control::PointGone => wire::POINT_GONE.to_owned(),
                Control::BlockInput(on) => format!("B {}", u8::from(on)),
                Control::Privacy(on) => format!("K {}", u8::from(on)),
                Control::LockOnLeave(on) => format!("X {}", u8::from(on)),
                Control::GameMode(on) => {
                    game = on;
                    told_game = true;
                    format!("f {}", u8::from(on))
                }
                // Kept until it's acknowledged.
                Control::Chat { id, text } => {
                    let say = wire::chat_from_viewer(&id, &text);
                    chat.push((id, text));
                    say
                }
                // An agent from before chat_live would take neither.
                Control::ChatSeen(id) if chat_live => wire::chat_seen(&id),
                Control::ChatTyping(on) if chat_live => wire::chat_typing(on),
                Control::ChatSeen(_) | Control::ChatTyping(_) => continue,
                Control::VirtualDisplay(asked) => {
                    virtual_display = asked;
                    told_virtual = true;
                    virtual_message(asked)
                }
                Control::DisplayRate(rate) => {
                    display_rate = rate.clamp(1, 1000);
                    continue;
                }
                Control::DisplaySize(w, h) => {
                    display_size = Some((w.clamp(16, 16384), h.clamp(16, 16384)));
                    continue;
                }
                Control::Paused(p) if p != paused => {
                    paused = p;
                    // Out of sight is out of earshot, and the output is let go.
                    if p {
                        player = None;
                        held.clear();
                    }
                    // Back: start again from the keyframe the agent sends,
                    // and the controllers as they are now.
                    if !p {
                        skipping = true;
                        owe_keyframe = true;
                        told_pads = false;
                    }
                    format!("p {}", u8::from(p))
                }
                Control::Paused(_) => continue,
                // Out of sight, the mouse and controllers are someone else's
                // business; a pen still lifts and leaves (never left pressed).
                Control::MoveBy(..) if paused => continue,
                Control::Pen(lines) if paused => match wire::pen_letting_go(&lines) {
                    Some(lines) => lines,
                    None => continue,
                },
                Control::Pen(lines) => lines,
                Control::MoveBy(dx, dy) => format!("d {dx:.1} {dy:.1}"),
                Control::Nav(nav) => wire::nav_message(nav),
                Control::Point { x, y } => wire::point_message(x, y),
                Control::Draw(json) => wire::draw_message(&json),
                Control::LeaveNote { id, text } => wire::note_message(&id, &text),
                // Kept while paused, and sent on coming back.
                Control::Gamepad { pad, buttons, sticks, triggers } => {
                    let say = format!(
                        "g {pad} {buttons} {} {} {} {} {} {}",
                        sticks[0], sticks[1], sticks[2], sticks[3], triggers[0], triggers[1]
                    );
                    pads.insert(pad, say.clone());
                    if paused {
                        continue;
                    }
                    say
                }
                Control::GamepadGone(pad) => {
                    pads.remove(&pad);
                    format!("G {pad}")
                }
                Control::ControllerSeen(what) => {
                    on_update(StreamUpdate::ControllerSeen(what));
                    continue;
                }
                // One line, whatever it holds.
                Control::Note(text) => format!("t {}", text.replace(['\n', '\r'], " ")),
                Control::Sound(on) => {
                    sound_on = on;
                    if !on {
                        player = None;
                    }
                    format!("a {}", u8::from(on))
                }
                // Started: said once there's a channel to say it on, and
                // a keyframe asked for to start from.
                Control::Record(Some(tap)) => {
                    recording = Some(tap);
                    told_recording = false;
                    owe_keyframe = true;
                    continue;
                }
                Control::Record(None) => {
                    let was = recording.take().is_some() && told_recording;
                    told_recording = true;
                    if !was {
                        continue;
                    }
                    "R 0".to_owned()
                }
                Control::Codec => format!("C {}", video_pref_word()),
            };
            if let Some(id) = channel
                && let Some(mut ch) = peer.rtc.channel(id)
            {
                let _ = ch.write(false, say.as_bytes());
            }
        }
        // The app's file requests and data, as fast as the channel takes them.
        if let (Some(link), Some(id)) = (&me.files, files_channel)
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            while ch.buffered_amount() < FILES_BUFFER {
                let Some((binary, data)) = files_held.take().or_else(|| link.next_out()) else { break };
                if !matches!(ch.write(binary, &data), Ok(true)) {
                    files_held = Some((binary, data));
                    break;
                }
            }
        }
        // Port forwards' bytes and words, as fast as the channel takes them.
        if let (Some(link), Some(id)) = (&me.forwards, forward_channel)
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            while ch.buffered_amount() < FORWARD_BUFFER {
                let Some((binary, data)) = forward_held.take().or_else(|| link.next_out()) else { break };
                if !matches!(ch.write(binary, &data), Ok(true)) {
                    forward_held = Some((binary, data));
                    break;
                }
            }
        }
        let want = decode_cap.map_or(display_rate, |cap| cap.min(display_rate));
        if told_rate != Some(want)
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
            && ch.write(false, format!("r {want}").as_bytes()).is_ok()
        {
            told_rate = Some(want);
        }
        // Game Mode, on a connection made again.
        if !told_game
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
            && ch.write(false, format!("f {}", u8::from(game)).as_bytes()).is_ok()
        {
            told_game = true;
        }
        // Recording, on a connection made again or as it starts.
        if !told_recording
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
            && ch.write(false, b"R 1").is_ok()
        {
            told_recording = true;
        }
        // Chat messages not yet acknowledged, on a connection made again.
        if !told_chat
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            told_chat = chat
                .iter()
                .all(|(id, text)| ch.write(false, wire::chat_from_viewer(id, text).as_bytes()).is_ok());
        }
        // The computer's chat messages got here (an agent that takes it).
        if chat_live
            && !chat_acks.is_empty()
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            for id in chat_acks.drain(..) {
                let _ = ch.write(false, wire::chat_ack(&id).as_bytes());
            }
        }
        // The controllers, whole, on a connection made again or coming back
        // from a pause.
        if !told_pads
            && !paused
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            told_pads = pads.values().all(|say| ch.write(false, say.as_bytes()).is_ok());
        }
        if !told_virtual
            && let Some(asked) = virtual_display
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
            && ch.write(false, virtual_message(Some(asked)).as_bytes()).is_ok()
        {
            told_virtual = true;
        }
        if let Some((w, h)) = display_size.filter(|s| told_size != Some(*s))
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
            && ch.write(false, format!("z {w} {h}").as_bytes()).is_ok()
        {
            told_size = display_size;
        }
        // Stopped a moment: where it stopped, in order.
        if let Some((place, at)) = &unsettled
            && at.elapsed() >= Duration::from_millis(120)
            && let Some(id) = channel
            && let Some(mut ch) = peer.rtc.channel(id)
        {
            move_seq += 1;
            let _ = ch.write(false, format!("{place} {move_seq}").as_bytes());
            unsettled = None;
        }
        loop {
            match input.try_recv() {
                // Copied here: to the computer's clipboard, whole.
                Ok(VncInput::Clipboard(text)) => {
                    if text.len() <= wire::CLIPBOARD_MOST
                        && let Some(id) = channel
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        let _ = ch.write(true, &wire::clipboard_message(&text));
                    }
                }
                Ok(ev) => {
                    let (Some(id), Some((w, h))) = (channel, shared.shown()) else { continue };
                    let msgs = pointer.translate(ev, w, h);
                    // A move alone goes on the moves channel; one with a
                    // button change stays on input, in order with it.
                    let lone_move = msgs.len() == 1 && msgs[0].starts_with("m ");
                    let goes_unordered = lone_move && moves_open && moves_channel.is_some();
                    // A button or key after an unordered move: the place first,
                    // in order with it (unless this batch says it anyway).
                    if !goes_unordered
                        && !msgs.first().is_some_and(|m| m.starts_with("m "))
                        && let Some((place, _)) = unsettled.take()
                        && let Some(mut ch) = peer.rtc.channel(id)
                    {
                        move_seq += 1;
                        let _ = ch.write(false, format!("{place} {move_seq}").as_bytes());
                    }
                    if goes_unordered {
                        unsettled = Some((msgs[0].clone(), Instant::now()));
                    } else if msgs.iter().any(|m| m.starts_with("m ")) {
                        unsettled = None;
                    }
                    for msg in msgs {
                        let msg = if msg.starts_with("m ") {
                            move_seq += 1;
                            format!("{msg} {move_seq}")
                        } else {
                            msg
                        };
                        let to = match moves_channel {
                            Some(m) if lone_move && moves_open => m,
                            _ => id,
                        };
                        if let Some(mut ch) = peer.rtc.channel(to) {
                            let _ = ch.write(false, msg.as_bytes());
                        }
                    }
                }
                Err(TryRecvError::Empty) => break,
                // The app ended the session: what's still to send (a
                // goodbye) goes first.
                Err(TryRecvError::Disconnected) => {
                    let _ = peer.run_until(Instant::now() + Duration::from_millis(100));
                    return Ok(None);
                }
            }
        }
    }
}

/// The codec a picture is in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Video {
    H264,
    H265,
}

impl Video {
    fn name(self) -> &'static str {
        match self {
            Video::H264 => "H.264",
            Video::H265 => "H.265",
        }
    }
}

/// What the person chose for the video codec: 0 H.264 only, 1 Automatic
/// (H.265 where this phone and the computer both do it), 2 H.265.
static VIDEO_PREF: AtomicU8 = AtomicU8::new(0);

/// Frame Pacing's cushion, in milliseconds (see [pacing]); 0 shows each
/// picture as it comes.
static PACING_MS: AtomicU32 = AtomicU32::new(0);

/// Sets Frame Pacing for every session, at once: how long a picture may
/// wait to even out a bumpy network (0 for Lowest Latency).
pub fn set_frame_pacing(ms: u32) {
    PACING_MS.store(ms.min(1000), Ordering::Relaxed);
}

/// The codec preference as the computer is told it ("C h264"): H.264 once
/// H.265 has failed here.
fn video_pref_word() -> &'static str {
    if HEVC_FAILED.load(Ordering::Relaxed) {
        return "h264";
    }
    match VIDEO_PREF.load(Ordering::Relaxed) {
        1 => "auto",
        2 => "h265",
        _ => "h264",
    }
}

/// Set when H.265 was sent and wouldn't decode: no more is asked for until
/// the app is started again.
static HEVC_FAILED: AtomicBool = AtomicBool::new(false);

/// Sets the video codec to ask for: "h264", "auto" for H.265 where
/// possible (Android's hardware decoder, drawing to the screen), or "h265".
/// Live sessions are told with [Control::Codec].
pub fn set_video_codec(pref: &str) {
    let v = match pref {
        "auto" => 1,
        "h265" => 2,
        _ => 0,
    };
    VIDEO_PREF.store(v, Ordering::Relaxed);
}

/// Whether the offer should include H.265: asked for, not failed before,
/// and a hardware decoder that draws to the screen is there to take it.
/// Not offered at all with H.264 chosen (the computer would start in H.265
/// before hearing "C h264"), so a change to H.265 during a session takes
/// effect from the next; a change to H.264 does at once.
#[allow(unused_variables)]
fn offer_h265(hardware_decode: bool, sink: &dyn FrameSink) -> bool {
    #[cfg(target_os = "android")]
    {
        VIDEO_PREF.load(Ordering::Relaxed) != 0
            && !HEVC_FAILED.load(Ordering::Relaxed)
            && hardware_decode
            && sink.video_surface().is_some()
            && periscope_rdp::h264_surface::hevc_available()
    }
    // The computer's graphics card, where it decodes H.265 (tried once).
    #[cfg(any(target_os = "linux", windows))]
    {
        VIDEO_PREF.load(Ordering::Relaxed) != 0
            && !HEVC_FAILED.load(Ordering::Relaxed)
            && hardware_decode
            && periscope_rdp::video_hw::hevc_available()
    }
    #[cfg(not(any(target_os = "android", target_os = "linux", windows)))]
    {
        false
    }
}

/// Work for the decoding thread.
enum Job {
    Frame(Arc<[u8]>, Video),
    /// The agent's screen size: pictures are cropped to it.
    Screen(u32, u32),
}

/// What the decoding thread and the network loop share.
#[derive(Default)]
struct Shared {
    /// The size being shown, which pointer positions are fractions of.
    shown: Mutex<Option<(u32, u32)>>,
    /// Pictures decoded and time spent since last asked, and whether on
    /// the hardware decoder.
    stats: Mutex<(u32, Duration, bool)>,
    /// The decoder couldn't make pictures of several in a row.
    want_keyframe: AtomicBool,
    mid: Mutex<Option<Mid>>,
    /// Jobs the decoder has finished, pictures or not.
    done: AtomicU64,
    /// Which decoder is current: one that was replaced stops.
    generation: AtomicU64,
    /// The decoder draws straight into the screen's surface.
    direct: AtomicBool,
    /// H.265 arrived and can't be decoded here: the agent is to send H.264.
    h265_failed: AtomicBool,
    /// A copy of the picture is wanted in memory (a screenshot, or the host
    /// list's preview) while the decoder draws straight to the screen.
    snapshot_owed: AtomicBool,
    /// Pictures are shown straight from the graphics card (FrameSink::present_gpu).
    on_card: AtomicBool,
}

impl Shared {
    fn shown(&self) -> Option<(u32, u32)> {
        *self.shown.lock().unwrap()
    }

    fn take_stats(&self) -> (u32, Duration, bool) {
        let mut s = self.stats.lock().unwrap();
        let out = *s;
        (s.0, s.1) = (0, Duration::ZERO);
        out
    }

    fn mid(&self) -> Option<Mid> {
        *self.mid.lock().unwrap()
    }

    fn set_mid(&self, mid: Mid) {
        *self.mid.lock().unwrap() = Some(mid);
    }
}

/// How many pictures may wait for the decoder before it's behind.
const DECODE_QUEUE: usize = 4;

/// How often a copy of the picture is kept in memory, for the host list's
/// preview, while the decoder draws straight to the screen.
const SNAPSHOT_EVERY: Duration = Duration::from_secs(60);

/// How long a decoder with work may go without finishing any.
const DECODER_STALL: Duration = Duration::from_secs(2);

/// Starts the decoding thread: pictures go in, and it draws them into
/// [sink] and says what the app needs to hear.
fn spawn_decoder(
    sink: Arc<dyn FrameSink>,
    shared: Arc<Shared>,
    hardware_decode: bool,
) -> Result<(SyncSender<Job>, Receiver<StreamUpdate>)> {
    let (jobs_tx, jobs) = sync_channel::<Job>(DECODE_QUEUE);
    let generation = shared.generation.load(Ordering::Relaxed);
    let (updates, updates_rx) = channel::<StreamUpdate>();
    std::thread::Builder::new()
        .name("periscope-decode".into())
        .spawn(move || {
            // The agent's size, once it says.
            #[allow(unused_mut)]
            let mut screen: Option<(u32, u32)> = None;
            #[cfg(target_os = "android")]
            if hardware_decode && let Some(surface) = sink.video_surface() {
                sink.video_surface_in_use(true);
                shared.direct.store(true, Ordering::Relaxed);
                let gave_up =
                    decode_to_surface(surface, &sink, &jobs, &shared, &updates, generation);
                sink.video_surface_in_use(false);
                let Some(known) = gave_up else { return };
                tracing::warn!("the decoder can't draw to the screen; decoding through memory instead");
                screen = known;
                // Memory's decoder starts from a keyframe.
                shared.want_keyframe.store(true, Ordering::Relaxed);
            }
            shared.direct.store(false, Ordering::Relaxed);
            let mut decoder = match AnyFramingDecoder::for_stream(hardware_decode) {
                Ok(d) => d,
                Err(e) => {
                    let _ = updates.send(StreamUpdate::Error(format!("no H.264 decoder: {e:?}")));
                    return;
                }
            };
            let mut first_frame = true;
            let mut failed_in_a_row = 0u32;
            // H.265 on the computer's graphics card, made at its first unit.
            #[cfg(any(target_os = "linux", windows))]
            let mut hevc: Option<periscope_rdp::video_hw::FfmpegDecoder> = None;
            // Pictures shown straight from the card (see FrameSink::present_gpu),
            // and whether that's been given up on for this session.
            #[cfg(any(target_os = "linux", windows))]
            let (mut on_card, mut card_off, mut card_pts) = (false, false, 0i64);
            // A decoder before this one may have been on the card: memory's
            // buffer is what's shown until this one says otherwise.
            sink.gpu_pictures_stopped();
            shared.on_card.store(false, Ordering::Relaxed);
            let _ = updates.send(StreamUpdate::PicturesOnCard(false));
            // Ends when the network loop drops its sender.
            while let Ok(job) = jobs.recv() {
                if shared.generation.load(Ordering::Relaxed) != generation {
                    return;
                }
                let (data, video) = match job {
                    Job::Screen(w, h) => {
                        screen = Some((w, h));
                        shared.done.fetch_add(1, Ordering::Relaxed);
                        continue;
                    }
                    Job::Frame(data, video) => (data, video),
                };
                let start = Instant::now();
                // Kept on the graphics card and shown from there, where the
                // sink can and the decoder is on the card.
                #[cfg(any(target_os = "linux", windows))]
                {
                    let tried = if card_off || !hardware_decode || !sink.takes_gpu_pictures() {
                        None
                    } else {
                        match video {
                            Video::H264 => decoder.decode_on_card(&data),
                            Video::H265 => {
                                card_pts += 1;
                                hevc.as_mut().map(|d| d.decode_on_card(&data, card_pts))
                            }
                        }
                    };
                    match tried {
                        Some(Ok(picture)) => {
                            if shared.generation.load(Ordering::Relaxed) != generation {
                                return;
                            }
                            shared.done.fetch_add(1, Ordering::Relaxed);
                            {
                                let mut s = shared.stats.lock().unwrap();
                                s.1 += start.elapsed();
                                s.2 = true;
                            }
                            // No picture counts as a miss, as through memory.
                            match card_miss(&mut failed_in_a_row, picture.is_some(), video) {
                                CardMiss::Fine => {}
                                CardMiss::Keyframe => shared.want_keyframe.store(true, Ordering::Relaxed),
                                CardMiss::AskH264 => {
                                    tracing::warn!("H.265 isn't decoding on this graphics card; asking for H.264");
                                    shared.want_keyframe.store(true, Ordering::Relaxed);
                                    shared.h265_failed.store(true, Ordering::Relaxed);
                                    hevc = None;
                                }
                                // H.264 that still makes no picture on the card
                                // after keyframes (a driver that stopped, a
                                // picture the card won't take): through memory
                                // from here, whose own decoder falls back to
                                // software, rather than a still picture for good.
                                CardMiss::LeaveCard => {
                                    tracing::warn!("H.264 isn't decoding on the graphics card; through memory instead");
                                    card_off = true;
                                    shared.want_keyframe.store(true, Ordering::Relaxed);
                                    if on_card {
                                        on_card = false;
                                        shared.on_card.store(false, Ordering::Relaxed);
                                        sink.gpu_pictures_stopped();
                                        let _ = updates.send(StreamUpdate::PicturesOnCard(false));
                                    }
                                    continue;
                                }
                            }
                            let Some(picture) = picture else { continue };
                            shared.stats.lock().unwrap().0 += 1;
                            use periscope_core::GpuPicture as _;
                            let (w, h) = (picture.width(), picture.height());
                            let (sw, sh) = visible(screen, w, h);
                            if shared.shown() != Some((sw, sh)) {
                                sink.resize(sw as u16, sh as u16);
                            }
                            report_size(&shared, &updates, (sw, sh));
                            // A copy in memory now and then (a screenshot, the
                            // computer's picture in the list).
                            if sink.snapshot_wanted()
                                && let Some(rgba) = picture.pixels()
                            {
                                blit_cropped(&*sink, &rgba, w, sw, sh);
                                sink.commit();
                            }
                            sink.present_gpu(Box::new(picture));
                            if !on_card {
                                on_card = true;
                                shared.on_card.store(true, Ordering::Relaxed);
                                tracing::info!("pictures shown straight from the graphics card");
                                let _ = updates.send(StreamUpdate::PicturesOnCard(true));
                            }
                            if first_frame {
                                first_frame = false;
                                let _ = updates.send(StreamUpdate::FirstFrame);
                            }
                            continue;
                        }
                        Some(Err(e)) => {
                            tracing::warn!("pictures can't be kept on the graphics card ({e}); through memory instead");
                            card_off = true;
                            shared.done.fetch_add(1, Ordering::Relaxed);
                            // This unit may be lost to the decoder: memory's
                            // pictures start again from a keyframe.
                            shared.want_keyframe.store(true, Ordering::Relaxed);
                            if on_card {
                                on_card = false;
                                shared.on_card.store(false, Ordering::Relaxed);
                                sink.gpu_pictures_stopped();
                                let _ = updates.send(StreamUpdate::PicturesOnCard(false));
                            }
                            continue;
                        }
                        None => {
                            // The sink couldn't show one (or the decoder left
                            // the card): through memory from here.
                            if on_card {
                                on_card = false;
                                shared.on_card.store(false, Ordering::Relaxed);
                                sink.gpu_pictures_stopped();
                                let _ = updates.send(StreamUpdate::PicturesOnCard(false));
                            }
                        }
                    }
                }
                let (decoded, hardware) = match video {
                    Video::H264 => (decoder.decode_rgba(&data), decoder.on_hardware()),
                    #[cfg(any(target_os = "linux", windows))]
                    Video::H265 if hardware_decode && periscope_rdp::video_hw::hevc_available() => {
                        if hevc.is_none() {
                            match periscope_rdp::video_hw::FfmpegDecoder::new(periscope_rdp::video_hw::Codec::H265) {
                                Ok(d) => hevc = Some(d),
                                Err(e) => tracing::warn!("H.265: {e}"),
                            }
                        }
                        match hevc.as_mut() {
                            Some(d) => (d.decode_rgba(&data), true),
                            None => (None, false),
                        }
                    }
                    // Nothing here decodes H.265: the agent is asked for
                    // H.264 and what's sent in the meantime is dropped.
                    Video::H265 => {
                        shared.h265_failed.store(true, Ordering::Relaxed);
                        shared.done.fetch_add(1, Ordering::Relaxed);
                        continue;
                    }
                };
                if shared.generation.load(Ordering::Relaxed) != generation {
                    // Replaced while stuck in there: its picture is stale.
                    return;
                }
                shared.done.fetch_add(1, Ordering::Relaxed);
                {
                    let mut s = shared.stats.lock().unwrap();
                    s.1 += start.elapsed();
                    s.2 = hardware;
                }
                // Several in a row that wouldn't decode (one alone can be
                // the decoder settling): start again from a keyframe.
                failed_in_a_row = if decoded.is_some() { 0 } else { failed_in_a_row + 1 };
                if failed_in_a_row >= 3 {
                    shared.want_keyframe.store(true, Ordering::Relaxed);
                }
                // H.265 that still won't decode after keyframes: H.264.
                #[cfg(any(target_os = "linux", windows))]
                if video == Video::H265 && failed_in_a_row >= 30 {
                    tracing::warn!("H.265 isn't decoding on this graphics card; asking for H.264");
                    shared.h265_failed.store(true, Ordering::Relaxed);
                    hevc = None;
                    failed_in_a_row = 0;
                }
                let Some((rgba, w, h)) = decoded else { continue };
                shared.stats.lock().unwrap().0 += 1;
                // The agent's size, or the picture's until it says.
                let (sw, sh) = visible(screen, w, h);
                if shared.shown() != Some((sw, sh)) {
                    sink.resize(sw as u16, sh as u16);
                }
                report_size(&shared, &updates, (sw, sh));
                blit_cropped(&*sink, &rgba, w, sw, sh);
                sink.commit();
                if first_frame {
                    first_frame = false;
                    let _ = updates.send(StreamUpdate::FirstFrame);
                }
            }
        })?;
    Ok((jobs_tx, updates_rx))
}

/// What a unit decoded on the graphics card that made no picture (or did)
/// comes to, by how many in a row made none ([failed], counted here).
#[cfg(any(target_os = "linux", windows))]
#[derive(Debug, PartialEq)]
enum CardMiss {
    Fine,
    /// Start again from a keyframe.
    Keyframe,
    /// H.265 that won't decode here: ask for H.264.
    AskH264,
    /// H.264 that won't decode on the card: through memory from here.
    LeaveCard,
}

/// Misses in a row before the card is given up on, keyframes asked for all
/// the while: the same for H.264 and H.265.
#[cfg(any(target_os = "linux", windows))]
const CARD_GIVE_UP: u32 = 30;

#[cfg(any(target_os = "linux", windows))]
fn card_miss(failed: &mut u32, got: bool, video: Video) -> CardMiss {
    *failed = if got { 0 } else { *failed + 1 };
    if *failed >= CARD_GIVE_UP {
        *failed = 0;
        return match video {
            Video::H265 => CardMiss::AskH264,
            Video::H264 => CardMiss::LeaveCard,
        };
    }
    if *failed >= 3 { CardMiss::Keyframe } else { CardMiss::Fine }
}

/// The part of a decoded [w] x [h] picture to show: the agent's [screen]
/// size where the picture is that, rounded up to whole macroblocks as
/// decoders do; otherwise the picture's own (one of another size still
/// coming out as the agent says it has changed).
fn visible(screen: Option<(u32, u32)>, w: u32, h: u32) -> (u32, u32) {
    match screen {
        Some((sw, sh)) if (sw..sw + 16).contains(&w) && (sh..sh + 16).contains(&h) => (sw, sh),
        _ => (w, h),
    }
}

/// Tells the app when the picture's size is first known, or changes.
fn report_size(shared: &Shared, updates: &Sender<StreamUpdate>, (w, h): (u32, u32)) {
    let before = shared.shown();
    if before == Some((w, h)) {
        return;
    }
    *shared.shown.lock().unwrap() = Some((w, h));
    let (width, height) = (w as u16, h as u16);
    let _ = updates.send(if before.is_none() {
        StreamUpdate::Connected { width, height }
    } else {
        StreamUpdate::Resized { width, height }
    });
}

/// How many decoders in a row may fail outright before the surface is
/// given up on, and how long one must have worked to reset the count.
#[cfg(target_os = "android")]
const SURFACE_DECODER_TRIES: u32 = 3;
#[cfg(target_os = "android")]
const SURFACE_DECODER_PROVEN: Duration = Duration::from_secs(10);

/// The decoding thread's work when the phone's decoder draws straight into
/// the screen's surface: nothing to copy or convert, only sizes and counts
/// to keep, which the decoder's own thread does as pictures come out. A
/// decoder that fails outright (Android takes decoders back from apps in the
/// background) is replaced; None when the jobs end, or the agent's size so
/// far when the surface is given up on.
#[cfg(target_os = "android")]
fn decode_to_surface(
    surface: periscope_core::VideoSurface,
    sink: &Arc<dyn FrameSink>,
    jobs: &Receiver<Job>,
    shared: &Arc<Shared>,
    updates: &Sender<StreamUpdate>,
    generation: u64,
) -> Option<Option<(u32, u32)>> {
    use periscope_rdp::h264_surface::{Shown, SurfaceDecoder};
    let screen: Arc<Mutex<Option<(u32, u32)>>> = Arc::default();
    let first_frame = Arc::new(AtomicBool::new(true));
    let start = |video: Video| {
        let (shared, updates) = (shared.clone(), updates.clone());
        let (screen, first_frame) = (screen.clone(), first_frame.clone());
        SurfaceDecoder::new(surface.0, video == Video::H265, move |shown: Shown| {
            if shared.generation.load(Ordering::Relaxed) != generation {
                return;
            }
            {
                let mut s = shared.stats.lock().unwrap();
                s.0 += 1;
                s.1 += shown.latency;
                s.2 = true;
            }
            let (w, h) = (shown.width, shown.height);
            let size = visible(*screen.lock().unwrap(), w, h);
            report_size(&shared, &updates, size);
            if first_frame.swap(false, Ordering::Relaxed) {
                let _ = updates.send(StreamUpdate::FirstFrame);
            }
        })
    };
    let mut video = Video::H264;
    let mut decoder = match start(video) {
        Ok(d) => Some(d),
        Err(e) => {
            tracing::warn!("{e}");
            return Some(None);
        }
    };
    let (mut failures, mut since) = (0u32, Instant::now());
    let mut pts = 0u64;
    let snapshots = spawn_snapshots(sink.clone(), screen.clone());
    // The first picture makes the host list's preview.
    shared.snapshot_owed.store(true, Ordering::Relaxed);
    while let Ok(job) = jobs.recv() {
        if shared.generation.load(Ordering::Relaxed) != generation {
            return None;
        }
        let data = match job {
            Job::Screen(w, h) => {
                *screen.lock().unwrap() = Some((w, h));
                shared.done.fetch_add(1, Ordering::Relaxed);
                continue;
            }
            Job::Frame(data, got) => {
                // The agent changed codec (or H.265 began): a decoder for it,
                // from the keyframe it starts with.
                if got != video {
                    video = got;
                    drop(decoder.take());
                    decoder = match start(video) {
                        Ok(d) => Some(d),
                        Err(e) => {
                            tracing::warn!("{e}");
                            if video == Video::H265 {
                                // This phone can't: H.264 it is.
                                shared.h265_failed.store(true, Ordering::Relaxed);
                                None
                            } else {
                                return Some(*screen.lock().unwrap());
                            }
                        }
                    };
                    shared.want_keyframe.store(true, Ordering::Relaxed);
                    since = Instant::now();
                }
                data
            }
        };
        let Some(live) = decoder.as_mut() else {
            // Waiting for the agent to answer with H.264.
            shared.done.fetch_add(1, Ordering::Relaxed);
            continue;
        };
        pts += 1;
        if video == Video::H264
            && is_keyframe(&data, video)
            && shared.snapshot_owed.load(Ordering::Relaxed)
            && let Some(tx) = &snapshots
            && tx.try_send(data.clone()).is_ok()
        {
            shared.snapshot_owed.store(false, Ordering::Relaxed);
        }
        live.queue(&data, pts);
        if shared.generation.load(Ordering::Relaxed) != generation {
            return None;
        }
        shared.done.fetch_add(1, Ordering::Relaxed);
        if live.is_broken() {
            if since.elapsed() > SURFACE_DECODER_PROVEN {
                failures = 0;
            }
            failures += 1;
            // The old one lets go of the surface before the new one takes it.
            drop(decoder.take());
            let known = *screen.lock().unwrap();
            if failures >= SURFACE_DECODER_TRIES {
                // Memory can't decode H.265, so it's H.264 from the agent.
                if video == Video::H265 {
                    shared.h265_failed.store(true, Ordering::Relaxed);
                    failures = 0;
                    continue;
                }
                return Some(known);
            }
            match start(video) {
                Ok(fresh) => {
                    tracing::warn!("the decoder failed; starting another");
                    decoder = Some(fresh);
                    since = Instant::now();
                    shared.want_keyframe.store(true, Ordering::Relaxed);
                }
                Err(e) => {
                    tracing::warn!("{e}");
                    if video == Video::H265 {
                        shared.h265_failed.store(true, Ordering::Relaxed);
                        continue;
                    }
                    return Some(known);
                }
            }
        } else if live.longest_wait() > Duration::from_millis(300) {
            // Pictures going in and none coming out: it needs a keyframe.
            shared.want_keyframe.store(true, Ordering::Relaxed);
        }
    }
    None
}

/// Copies of the picture in the sink's own memory while the decoder draws
/// straight to the screen, where it can't be read back: each keyframe sent
/// here is decoded again, in software, on a thread of its own so the screen
/// never waits for it. Only a keyframe will do, being whole on its own.
#[cfg(target_os = "android")]
fn spawn_snapshots(
    sink: Arc<dyn FrameSink>,
    screen: Arc<Mutex<Option<(u32, u32)>>>,
) -> Option<SyncSender<Arc<[u8]>>> {
    let (tx, rx) = sync_channel::<Arc<[u8]>>(1);
    std::thread::Builder::new()
        .name("periscope-snapshot".into())
        .spawn(move || {
            let Ok(mut decoder) = AnyFramingDecoder::for_stream(false) else { return };
            while let Ok(data) = rx.recv() {
                let Some((rgba, w, h)) = decoder.decode_rgba(&data) else { continue };
                let (sw, sh) = visible(*screen.lock().unwrap(), w, h);
                sink.resize(sw as u16, sh as u16);
                blit_cropped(&*sink, &rgba, w, sw, sh);
                // Counted as a picture, which is what a waiting screenshot
                // looks for; nothing is drawn, the decoder has the screen.
                sink.commit();
            }
        })
        .ok()?;
    Some(tx)
}

/// Whether an access unit (Annex B) holds a keyframe: an IDR slice or the
/// parameter sets that come before one (H.265: a picture to start from, or
/// the parameter sets before one).
/// Whether [data] (Annex B) starts a picture that needs none before it (an
/// H.265 one when [h265]): where a decoder can begin. The server's bridge
/// uses it too.
pub fn starts_fresh(data: &[u8], h265: bool) -> bool {
    is_keyframe(data, if h265 { Video::H265 } else { Video::H264 })
}

fn is_keyframe(data: &[u8], video: Video) -> bool {
    let mut i = 0;
    while i + 3 < data.len() {
        if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            let key = match video {
                Video::H264 => matches!(data[i + 3] & 0x1f, 5 | 7),
                // IRAP pictures (BLA, IDR, CRA) are 16 to 21; 32 to 34 are
                // the video, sequence and picture parameter sets.
                Video::H265 => matches!((data[i + 3] >> 1) & 0x3f, 16..=21 | 32..=34),
            };
            if key {
                return true;
            }
            i += 3;
        } else {
            i += 1;
        }
    }
    false
}

/// Asks the agent for a virtual display ("V w h scale"), or says it's done
/// with it ("V 0").
fn virtual_message(asked: Option<(u32, u32, f64)>) -> String {
    match asked {
        Some((w, h, scale)) => format!("V {w} {h} {scale}"),
        None => "V 0".to_owned(),
    }
}

/// Copies the top-left [w] × [h] of a decoded picture [pic_w] wide.
fn blit_cropped(sink: &dyn FrameSink, rgba: &[u8], pic_w: u32, w: u32, h: u32) {
    if pic_w == w {
        let len = (w * h * 4) as usize;
        if rgba.len() >= len {
            sink.blit(0, 0, w as u16, h as u16, &rgba[..len]);
        }
        return;
    }
    let mut rows = Vec::with_capacity((w * h * 4) as usize);
    for y in 0..h as usize {
        let start = y * pic_w as usize * 4;
        let Some(row) = rgba.get(start..start + w as usize * 4) else { return };
        rows.extend_from_slice(row);
    }
    sink.blit(0, 0, w as u16, h as u16, &rows);
}

/// The last pointer state sent, so a VNC-style event (where the buttons
/// held come as a mask each time) becomes only the changes.
#[derive(Default)]
struct Pointer {
    at: Option<(u16, u16)>,
    buttons: u16,
}

impl Pointer {
    fn translate(&mut self, ev: VncInput, width: u32, height: u32) -> Vec<String> {
        let mut out = Vec::new();
        match ev {
            VncInput::PointerMove { x, y, buttons } => {
                if self.at != Some((x, y)) {
                    self.at = Some((x, y));
                    out.push(format!(
                        "m {:.5} {:.5}",
                        f64::from(x) / f64::from(width.max(1)),
                        f64::from(y) / f64::from(height.max(1))
                    ));
                }
                let changed = buttons ^ self.buttons;
                // Mask bit, and the browser's number for the button.
                for (bit, n) in [(0, 0), (1, 1), (2, 2), (7, 3), (8, 4)] {
                    if changed & (1 << bit) != 0 {
                        let down = buttons & (1 << bit) != 0;
                        out.push(format!("b {n} {}", u8::from(down)));
                    }
                }
                // Wheel bits are a press per step: up, down, left, right.
                let pressed = changed & buttons;
                for (bit, (dx, dy)) in [(3, (0, -1)), (4, (0, 1)), (5, (-1, 0)), (6, (1, 0))] {
                    if pressed & (1 << bit) != 0 {
                        out.push(format!("w {dx} {dy}"));
                    }
                }
                self.buttons = buttons;
            }
            // By where the key is when that's known (shortcuts, modifiers, a
            // hardware keyboard); a phone keyboard's characters come with no
            // key, so by the character, and the desktop finds the key.
            VncInput::Key {
                keysym,
                down,
                keycode,
            } => {
                if let Some(code) = wire::xt_to_evdev(keycode) {
                    out.push(format!("e {code} {}", u8::from(down)));
                } else if keysym != 0 {
                    out.push(format!("y {keysym} {}", u8::from(down)));
                }
            }
            // Not in the protocol yet.
            VncInput::Clipboard(_) | VncInput::Resize { .. } => {}
        }
        out
    }
}

/// The address this device would reach [to] from, on its network now.
fn route_ip(to: SocketAddr) -> Result<std::net::IpAddr> {
    let route = UdpSocket::bind(if to.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" })?;
    // Nothing is sent: connecting a UDP socket only picks the route.
    route.connect(to)?;
    Ok(route.local_addr()?.ip())
}

/// An SDP with its local ICE candidates taken out: this device's addresses
/// on its own networks go, and its public one, when it learned one (for
/// connecting across the internet, see [peer::Peer::learn_public_address]),
/// stays.
fn without_candidates(sdp: &str) -> String {
    sdp.split_inclusive('\n')
        .filter(|line| {
            let line = line.trim_start();
            let local = line.starts_with("a=candidate:") && line.contains(" typ host");
            !local && !line.starts_with("a=end-of-candidates")
        })
        .collect()
}

/// Posts the offer to the agent's web port and returns its answer.
fn post_offer(agent: SocketAddr, sdp: &str) -> Result<String> {
    let mut tcp = TcpStream::connect_timeout(&agent, CONNECT_TIMEOUT)
        .with_context(|| format!("the agent at {agent} didn't answer"))?;
    tcp.set_read_timeout(Some(CONNECT_TIMEOUT))?;
    write!(
        tcp,
        "POST /offer HTTP/1.1\r\nHost: {agent}\r\nContent-Type: application/sdp\r\n\
         Content-Length: {}\r\nConnection: close\r\n\r\n{sdp}",
        sdp.len()
    )?;
    let mut response = String::new();
    tcp.read_to_string(&mut response)?;
    let (head, body) = response
        .split_once("\r\n\r\n")
        .context("the agent's reply was cut off")?;
    let status = head.split_ascii_whitespace().nth(1).unwrap_or("");
    if status != "200" {
        bail!("the agent refused the connection: {}", body.trim());
    }
    Ok(body.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(any(target_os = "linux", windows))]
    #[test]
    fn h264_on_the_card_gives_up_as_h265_does() {
        // As the decoder thread steps it, unit by unit: a picture resets the
        // count, a few misses ask for a keyframe, thirty in a row leave the
        // card (H.264) or ask for H.264 (H.265), and the count starts again.
        let mut failed = 0;
        assert_eq!(card_miss(&mut failed, false, Video::H264), CardMiss::Fine);
        assert_eq!(card_miss(&mut failed, true, Video::H264), CardMiss::Fine);
        let steps: Vec<CardMiss> = (0..CARD_GIVE_UP).map(|_| card_miss(&mut failed, false, Video::H264)).collect();
        assert_eq!(steps[1], CardMiss::Fine);
        assert_eq!(steps[2], CardMiss::Keyframe);
        assert_eq!(steps[28], CardMiss::Keyframe);
        assert_eq!(steps[29], CardMiss::LeaveCard);
        assert_eq!(failed, 0);
        for _ in 1..CARD_GIVE_UP {
            card_miss(&mut failed, false, Video::H265);
        }
        assert_eq!(card_miss(&mut failed, false, Video::H265), CardMiss::AskH264);
    }

    #[test]
    fn a_late_report_is_not_an_agent_gone() {
        let s = Duration::from_secs_f32;
        // A report lost and sent again (5 s between two), the picture
        // still coming: the session stays.
        assert!(!went_away(s(0.1), s(5.0)));
        assert!(!went_away(s(3.6), s(5.5)));
        // Nothing at all for a while: gone.
        assert!(went_away(s(6.5), s(6.5)));
        // Packets but no report for long: an agent that's stuck.
        assert!(went_away(s(0.1), s(16.0)));
    }

    #[test]
    fn a_picture_shows_as_the_agent_s_screen_only_when_it_is_that() {
        assert_eq!(visible(Some((1920, 1080)), 1920, 1088), (1920, 1080));
        assert_eq!(visible(Some((1920, 1080)), 2560, 720), (2560, 720));
        assert_eq!(visible(None, 1920, 1088), (1920, 1088));
    }

    #[test]
    fn rates_step_down_and_up() {
        assert_eq!(step_below(120), 90);
        assert_eq!(step_below(30), 30);
        assert_eq!(step_above(90), Some(120));
        assert_eq!(step_above(240), None);
    }

    #[test]
    fn a_click_becomes_move_down_up() {
        let mut p = Pointer::default();
        assert_eq!(
            p.translate(VncInput::PointerMove { x: 960, y: 540, buttons: 0 }, 1920, 1080),
            vec!["m 0.50000 0.50000"]
        );
        assert_eq!(
            p.translate(VncInput::PointerMove { x: 960, y: 540, buttons: 1 }, 1920, 1080),
            vec!["b 0 1"]
        );
        assert_eq!(
            p.translate(VncInput::PointerMove { x: 960, y: 540, buttons: 0 }, 1920, 1080),
            vec!["b 0 0"]
        );
    }

    #[test]
    fn a_wheel_step_scrolls_once() {
        let mut p = Pointer::default();
        p.translate(VncInput::PointerMove { x: 0, y: 0, buttons: 0 }, 100, 100);
        assert_eq!(
            p.translate(VncInput::PointerMove { x: 0, y: 0, buttons: 1 << 4 }, 100, 100),
            vec!["w 0 1"]
        );
        // Letting go of a wheel "button" isn't another step.
        assert!(
            p.translate(VncInput::PointerMove { x: 0, y: 0, buttons: 0 }, 100, 100).is_empty()
        );
    }

    #[test]
    fn an_offer_goes_without_its_candidates() {
        let sdp = "v=0\r\na=ice-ufrag:x\r\na=candidate:1 1 udp 1 192.168.41.70 5000 typ host\r\na=end-of-candidates\r\na=mid:0\r\n";
        assert_eq!(without_candidates(sdp), "v=0\r\na=ice-ufrag:x\r\na=mid:0\r\n");
        // A public address stays.
        let sdp = "a=candidate:1 1 udp 1 192.168.41.70 5000 typ host\r\na=candidate:2 1 udp 1 203.0.113.7 40000 typ srflx raddr 192.168.41.70 rport 5000\r\n";
        assert_eq!(without_candidates(sdp), "a=candidate:2 1 udp 1 203.0.113.7 40000 typ srflx raddr 192.168.41.70 rport 5000\r\n");
    }

    #[test]
    fn keyframes_are_found() {
        assert!(is_keyframe(&[0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x65, 9], Video::H264));
        assert!(!is_keyframe(&[0, 0, 0, 1, 0x41, 1, 2], Video::H264));
        // H.265: a VPS (type 32), then an IDR (type 19) / a plain slice (type 1).
        assert!(is_keyframe(&[0, 0, 0, 1, 0x40, 1, 0xc], Video::H265));
        assert!(is_keyframe(&[0, 0, 1, 0x26, 1, 0xaf], Video::H265));
        assert!(!is_keyframe(&[0, 0, 0, 1, 0x02, 1, 0xaf], Video::H265));
        // Each is read as its own codec's: an H.265 plain slice isn't an H.264 keyframe.
        assert!(!is_keyframe(&[0, 0, 0, 1, 0x02, 1, 2], Video::H264));
    }

    #[test]
    fn keys_go_by_evdev_code() {
        let mut p = Pointer::default();
        assert_eq!(
            p.translate(VncInput::Key { keysym: 0xff52, down: true, keycode: 0xC8 }, 1, 1),
            vec!["e 103 1"]
        );
    }

    /// A sink that takes pictures on the card, as the app's does on Linux:
    /// what it's given, and how often a copy was put in memory.
    #[cfg(target_os = "linux")]
    #[derive(Default)]
    struct CardSink {
        pictures: Mutex<Vec<(u32, u32, Vec<u8>)>>,
        commits: AtomicU64,
        snapshot: AtomicBool,
    }

    #[cfg(target_os = "linux")]
    impl FrameSink for CardSink {
        fn resize(&self, _: u16, _: u16) {}
        fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
        fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
        fn commit(&self) {
            self.commits.fetch_add(1, Ordering::Relaxed);
        }
        fn snapshot_wanted(&self) -> bool {
            self.snapshot.swap(false, Ordering::Relaxed)
        }
        fn takes_gpu_pictures(&self) -> bool {
            true
        }
        fn present_gpu(&self, picture: Box<dyn periscope_core::GpuPicture>) {
            assert!(picture.dma_buf().is_some(), "a picture on the card is a DMA-BUF");
            let pixels = picture.pixels().unwrap_or_default();
            self.pictures.lock().unwrap().push((picture.width(), picture.height(), pixels));
        }
    }

    /// An agent's H.264, decoded on the card once the hardware decoder has
    /// passed its trial, goes to a sink that takes such pictures as they are:
    /// the app is told, and a copy reaches memory when one is wanted.
    #[cfg(target_os = "linux")]
    #[test]
    fn pictures_stay_on_the_card_once_the_hardware_decoder_is_trusted() {
        if periscope_rdp::video_hw::FfmpegDecoder::new(periscope_rdp::video_hw::Codec::H264).is_err() {
            assert!(std::env::var("PERISCOPE_EXPECT_HW").is_err(), "expected a hardware decoder");
            eprintln!("skipped: no hardware decoder");
            return;
        }
        let stream = std::fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/../periscope-rdp/tests/fixtures/stream_360p.h264")).unwrap();
        let mut starts: Vec<usize> = (0..stream.len() - 4).filter(|&i| stream[i..i + 4] == [0, 0, 0, 1] && stream[i + 4] & 0x1f == 9).collect();
        starts.push(stream.len());
        let sink = Arc::new(CardSink::default());
        let shared = Arc::new(Shared::default());
        let (jobs, updates) = spawn_decoder(sink.clone(), shared.clone(), true).unwrap();
        jobs.send(Job::Screen(640, 360)).unwrap();
        for (n, unit) in starts.windows(2).map(|w| &stream[w[0]..w[1]]).enumerate() {
            if n == 40 {
                sink.snapshot.store(true, Ordering::Relaxed);
            }
            jobs.send(Job::Frame(Arc::from(unit), Video::H264)).unwrap();
        }
        drop(jobs);
        let mut on_card = false;
        let mut first = false;
        while let Ok(u) = updates.recv_timeout(Duration::from_secs(10)) {
            match u {
                StreamUpdate::PicturesOnCard(on) => on_card = on,
                StreamUpdate::FirstFrame => first = true,
                _ => {}
            }
        }
        let pictures = sink.pictures.lock().unwrap();
        assert!(first && on_card, "told: first picture {first}, on the card {on_card}");
        // The first few go through memory, as the trial against OpenH264 does.
        assert!(pictures.len() >= 50, "only {} pictures on the card", pictures.len());
        assert!(pictures.iter().all(|(w, h, p)| (*w, *h) == (640, 360) && p.len() == 640 * 360 * 4));
        assert!(sink.commits.load(Ordering::Relaxed) >= 1, "no copy reached memory when one was wanted");
    }

    /// A sink for a session that never gets to a picture.
    struct NoPicture;

    impl FrameSink for NoPicture {
        fn resize(&self, _: u16, _: u16) {}
        fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
        fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
        fn commit(&self) {}
    }

    /// A stand-in public address service on this machine: counts what it's
    /// asked, and answers each with 192.0.2.7:40000. Gone with [stop].
    fn stand_in_stun(stop: Arc<std::sync::atomic::AtomicBool>) -> (String, Arc<std::sync::atomic::AtomicUsize>) {
        const COOKIE: [u8; 4] = [0x21, 0x12, 0xa4, 0x42];
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        socket.set_read_timeout(Some(Duration::from_millis(50))).unwrap();
        let at = socket.local_addr().unwrap().to_string();
        let asked = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let count = asked.clone();
        std::thread::spawn(move || {
            let mut buf = [0u8; 576];
            while !stop.load(Ordering::Relaxed) {
                let Ok((n, from)) = socket.recv_from(&mut buf) else { continue };
                if n < 20 || buf[0..2] != [0x00, 0x01] || buf[4..8] != COOKIE {
                    continue;
                }
                count.fetch_add(1, Ordering::Relaxed);
                let mut answer = vec![0x01, 0x01, 0x00, 0x0c];
                answer.extend_from_slice(&buf[4..20]);
                answer.extend_from_slice(&[0x00, 0x20, 0x00, 0x08, 0x00, 0x01]);
                answer.extend_from_slice(&(40000u16 ^ 0x2112).to_be_bytes());
                answer.extend([192u8, 0, 2, 7].iter().zip(COOKIE).map(|(a, c)| a ^ c));
                let _ = socket.send_to(&answer, from);
            }
        });
        (at, asked)
    }

    /// A session through a server (a stand-in: nothing listens at the
    /// address, and the answer to the offer is a refusal), told [stun] as the
    /// server's list: the offer it made.
    fn offer_through_a_server(stun: Option<Vec<String>>) -> String {
        let config = ConnectionConfig {
            host: "127.0.0.1".into(),
            port: 9,
            credentials: periscope_core::Credentials { username: String::new(), password: String::new(), domain: None },
            auth_mode: periscope_core::AuthMode::Auto,
            desktop_size: (1280, 720),
            certificate_pin: None,
            play_audio: false,
            scale_factor: None,
            quality: Default::default(),
            keyboard_layout: 0,
            shared_folder: None,
            microphone: false,
            hardware_decode: false,
            gateway: None,
            effects: Default::default(),
            monitors: Vec::new(),
        };
        let (_input, input) = tokio::sync::mpsc::unbounded_channel();
        let (control, controls) = tokio::sync::mpsc::unbounded_channel();
        let mut offer = String::new();
        run_session(
            &config,
            Arc::new(NoPicture),
            |u| {
                if let StreamUpdate::Offer(sdp) = u {
                    offer = sdp;
                    let _ = control.send(Control::Answer(Err("the test ends here".into())));
                }
            },
            input,
            controls,
            false,
            Me {
                identity: None,
                name: "Periscope test".into(),
                via_server: true,
                stun,
                files: None,
                forwards: None,
                bell: Default::default(),
                instance: String::new(),
                take: false,
            },
        );
        offer
    }

    #[test]
    fn a_viewer_through_a_server_asks_only_the_services_the_server_names() {
        // Off in this device's own environment, nothing is asked at all:
        // not what this test is about.
        if std::env::var("PERISCOPE_STUN").is_ok_and(|v| v.eq_ignore_ascii_case("off")) {
            return;
        }
        let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let (named, named_asked) = stand_in_stun(stop.clone());
        let (other, other_asked) = stand_in_stun(stop.clone());
        // The server has them off (or relays everything): an empty list, and
        // nobody is asked; the offer carries no public address.
        let offer = offer_through_a_server(Some(Vec::new()));
        assert!(offer.contains("m=video"), "no offer was made: {offer:?}");
        assert!(!offer.contains("a=candidate:"), "{offer}");
        assert_eq!((named_asked.load(Ordering::Relaxed), other_asked.load(Ordering::Relaxed)), (0, 0));
        // The server names one: that one is asked, and no other.
        let offer = offer_through_a_server(Some(vec![named.clone()]));
        assert!(offer.contains("m=video"), "no offer was made: {offer:?}");
        assert!(named_asked.load(Ordering::Relaxed) >= 1, "the server's own service wasn't asked");
        assert_eq!(other_asked.load(Ordering::Relaxed), 0, "{other} was asked too");
        // What it answered is the one public address the offer carries.
        let candidates: Vec<&str> = offer.lines().filter(|l| l.starts_with("a=candidate:")).collect();
        assert!(candidates.len() == 1 && candidates[0].contains(" 192.0.2.7 40000 typ srflx"), "{candidates:?}");
        stop.store(true, Ordering::Relaxed);
    }
}
