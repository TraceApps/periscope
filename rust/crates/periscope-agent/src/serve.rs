//! The screen, streamed to a browser: the agent serves a small page, the
//! browser offers a WebRTC connection through it, and frames go straight
//! from the encoder to the browser's own decoder. One viewer at a time; a
//! new one takes over. The viewer's mouse, touch and keys come back on a
//! data channel and go to the desktop. For judging the feel on a phone,
//! and the start of the web client.

use std::net::UdpSocket;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use str0m::change::SdpOffer;
use str0m::format::Codec;
use str0m::media::{Frequency, MediaKind, MediaTime, Mid};
use str0m::{Event, IceConnectionState, Input};

use crate::joining::{Joining, Step, Vouched};
use crate::{about, access, approve, audio, clipboard, server, settings, tray};
use crate::capture::{self, Frame, View};
use crate::adapt::{self, Adapt};
use crate::gamepad;
use crate::encode::{Encoder, MAX_OUTPUT, VideoCodec};
use crate::clipboard::Clip;
use crate::files::{self, Files};
use periscope_stream::wire::{self as input, InputEvent};
use periscope_stream::identity::{Identity, sdp_fingerprint};
use periscope_stream::peer::{Peer, Waker};
use crate::boost::{self, Boost};

const PAGE: &str = include_str!("viewer.html");

/// This machine's address on the network, as others would reach it.
fn lan_ip() -> Result<String> {
    let probe = UdpSocket::bind("0.0.0.0:0")?;
    // No packet is sent: connecting a UDP socket only picks the route.
    probe.connect("10.255.255.255:9")?;
    Ok(probe.local_addr()?.ip().to_string())
}

/// How the agent runs: its own service (with its page on the network, the
/// tray, and its Periscope Server if it joined one), or a help session.
pub enum Mode {
    Service { port: u16 },
    /// Someone being helped: connected to the helper's server only, with a
    /// throwaway identity, nothing on the network, and gone when closed.
    Help {
        enrollment: server::Enrollment,
        identity: Identity,
        helper: String,
    },
}

pub fn run(mode: Mode, bitrate: i64) -> Result<()> {
    // The log, kept for an agent that serves (a help session keeps none).
    if matches!(mode, Mode::Service { .. }) {
        crate::logs::start();
    }
    // AGENT_PATTERN=120 streams a test picture at that many frames a second
    // instead of the screen.
    let pattern: Option<u32> = std::env::var("AGENT_PATTERN").ok().and_then(|f| f.parse().ok());
    let ip = lan_ip()?;
    // This computer's own certificate, kept, so paired devices know it; a
    // help session's is its own, and forgotten.
    let identity = match &mode {
        Mode::Service { .. } => access::identity()?,
        Mode::Help { identity, .. } => identity.clone(),
    };
    logln!("this computer is {}", identity.fingerprint());
    // Installed: its app menu entry is there (an update doesn't run the
    // installer), before it says what it can do: the entry is what lets it
    // make virtual displays.
    if matches!(mode, Mode::Service { .. })
        && crate::service::installed()
        && let Err(e) = crate::service::launcher()
    {
        logln!("no app menu entry: {e:#}");
    }
    let about = about::about();
    let port = match &mode {
        Mode::Service { port } => *port,
        Mode::Help { .. } => 0,
    };
    // Chat with whoever's connected (see crate::chat), on the chat card
    // at the computer (crate::card) where a window can be made.
    let chat: crate::chat::Chat = Arc::default();
    crate::card::init(chat.clone(), crate::access::chat_sound);
    // Notes kept from before (a restart, an update): shown once nobody's
    // viewing, which is now.
    crate::notes::startup();
    let settings = Arc::new(settings::Settings::new(port, about.clone(), identity.fingerprint(), chat.clone()));
    // Never a forward's target: its settings page trusts this computer's own.
    crate::forward::set_own_port(port);
    // Remote Printing: the printer as the settings say, and its printouts
    // listened for (see crate::print).
    crate::print::start();
    let status = settings.status.clone();
    let (tx, rx) = channel();
    let door = Door {
        ip: ip.clone(),
        identity: identity.clone(),
        viewers: Mutex::new(tx),
    };
    let door = Arc::new(door);
    if let Mode::Service { port } = mode {
        let http_door = door.clone();
        let http_settings = settings.clone();
        std::thread::Builder::new()
            .name("http".into())
            .spawn(move || {
                if let Err(e) = http(port, &http_door, &http_settings) {
                    logln!("web server stopped: {e:#}");
                }
            })?;
        println!("Open http://{ip}:{port} in a browser on the same network");
    }
    // Without sound (no PipeWire session, say) the picture still goes.
    let sound = audio::start()
        .inspect_err(|e| logln!("no sound: {e:#}"))
        .ok();
    let clipboard = clipboard::start()
        .inspect_err(|e| logln!("no clipboard: {e:#}"))
        .ok();
    // Asking whoever is at the computer, to pair a device or let one in.
    let approvals = approve::Approvals::start()
        .inspect_err(|e| logln!("can't ask at the computer: {e:#}"))
        .ok();
    match mode {
        Mode::Service { .. } => {
            tray::start(status.clone(), settings.url(), approvals.clone());
            // Joined to a Periscope Server: connected to it, for as long as this runs.
            if let Some(enrollment) = server::load() {
                // Its recordings, sent as each session ends (and any left
                // from before, first made whole).
                crate::recording::start_uploads(enrollment.clone());
                server::start(enrollment, about.clone(), status.clone(), door.clone(), false);
            }
            logln!("settings: {}", settings.url());
        }
        Mode::Help { enrollment, helper, .. } => {
            // The person being helped is at the computer: never locked.
            crate::lock_leave::HELP.store(true, std::sync::atomic::Ordering::Relaxed);
            if approvals.is_none() {
                anyhow::bail!("this desktop can't show a question, so nobody could be let in");
            }
            crate::help_link::end_on_close(enrollment.clone());
            server::start(enrollment, about.clone(), status.clone(), door.clone(), true);
            println!(
                "Ready. {helper} can connect now: your computer asks you first, and they see \
                 nothing until you allow it.\nClose this window, or press Ctrl+C, to stop.\n\
                 Messages from {helper} show here: to answer, type and press Enter.\n{}",
                crate::session_report::NOTICE
            );
            // A reply typed in this window.
            let typed = chat.clone();
            let waiting_for = helper.clone();
            std::thread::Builder::new().name("chat".into()).spawn(move || {
                for line in std::io::stdin().lines().map_while(Result::ok) {
                    // Every file on its way stopped (said when one starts).
                    if line.trim() == "/stop" {
                        let going = crate::files::on_its_way().len();
                        crate::files::stop_all();
                        println!("{}", if going == 0 { "No file is on its way." } else { "Stopped." });
                        continue;
                    }
                    let waiting = {
                        let mut chat = typed.lock().unwrap();
                        chat.from_here(&line).is_some() && !chat.connected
                    };
                    // Kept until they're here, and said so.
                    if waiting {
                        println!("Waiting for {waiting_for}. It goes when they connect.");
                    }
                }
            })?;
        }
    }
    logln!(
        "this is {} on {}",
        about.name.as_deref().unwrap_or("?"),
        about.gpu.as_deref().unwrap_or("no graphics card found")
    );
    if about.gamepads {
        logln!("game controllers: ready");
    } else {
        logln!("game controllers: off, {}", gamepad::NEEDS);
    }
    match about.pen_why.as_deref() {
        None => logln!("pen: ready (a viewer's pen goes as a pen)"),
        Some("uinput") => logln!("pen: the viewer's pen is the mouse here, {}", crate::pen::NEEDS),
        Some(why) => logln!("pen: the viewer's pen is the mouse here ({why})"),
    }
    let page = (port != 0).then(|| settings.chat_url());
    let terminal = port == 0;
    stream(
        pattern,
        rx,
        bitrate,
        sound,
        clipboard,
        identity.fingerprint(),
        approvals,
        about,
        status,
        Talk { chat, page, terminal },
    )
}

/// A new message from the viewer, shown at the computer: on the chat card,
/// with a notification as well only where the card may not be seen (none
/// here, or a desktop that may put it behind other windows). The
/// notification counts a burst ("3 new messages"), so none is lost by the
/// next replacing it; its reply box and Open go to the same conversation.
fn chat_arrived(talk: &Talk, approvals: Option<&approve::Approvals>) {
    if crate::card::arrived() == crate::card::Shown::Surely {
        return;
    }
    let Some(a) = approvals else { return };
    let Some((title, body)) = talk.chat.lock().unwrap().note() else { return };
    let replies = talk.chat.clone();
    a.chat(
        title,
        body,
        Box::new(move |reply| {
            replies.lock().unwrap().from_here(&reply);
        }),
        talk.page.clone(),
    );
}

/// Chat (see crate::chat) as the stream loop has it: the conversation, the
/// page it's on at the computer (a service's chat page, where there's no
/// card), and whether it's shown in a terminal (a help session's).
struct Talk {
    chat: crate::chat::Chat,
    page: Option<String>,
    terminal: bool,
}

/// The most a viewer's offer may be: one is a few thousand bytes.
const OFFER_MOST: u64 = 256 * 1024;

/// A posted offer: text, and no more than [OFFER_MOST].
fn offer_body(from: impl std::io::Read) -> Option<String> {
    use std::io::Read as _;
    let mut body = Vec::new();
    std::io::Read::take(from, OFFER_MOST + 1).read_to_end(&mut body).ok()?;
    if body.len() as u64 > OFFER_MOST {
        return None;
    }
    String::from_utf8(body).ok()
}

fn http(port: u16, door: &Door, settings: &settings::Settings) -> Result<()> {
    let server = tiny_http::Server::http(("0.0.0.0", port))
        .map_err(|e| anyhow::anyhow!("can't listen on port {port}: {e}"))?;
    // Each request on a thread of its own. Anything on the network can send
    // one, and a body that's declared huge or fed a byte at a time holds
    // whoever reads it (the web server itself reads to the end of what was
    // declared before it lets a connection go): that is then one thread's
    // wait, as it already is one of the web server's own, and the settings
    // page and other viewers are answered meanwhile.
    std::thread::scope(|threads| {
        for req in server.incoming_requests() {
            let started = std::thread::Builder::new().name("web".into()).spawn_scoped(threads, move || answer(req, door, settings));
            if let Err(e) = started {
                logln!("web server: couldn't start a thread for a request: {e}");
            }
        }
    });
    Ok(())
}

/// One request to the agent's own web server, answered.
fn answer(mut req: tiny_http::Request, door: &Door, settings: &settings::Settings) {
    // The settings page, for this computer only.
    if let Some(response) = settings.handle(&mut req) {
        let _ = req.respond(response);
        return;
    }
    let response = match (req.method(), req.url()) {
        (tiny_http::Method::Get, "/") => {
            tiny_http::Response::from_string(PAGE).with_header("Content-Type: text/html; charset=utf-8".parse::<tiny_http::Header>().unwrap())
        }
        (tiny_http::Method::Post, "/offer") => {
            // A body that says it's too big isn't read at all; one that
            // isn't text or breaks off is that request's trouble.
            let too_big = req.body_length().is_some_and(|n| n as u64 > OFFER_MOST);
            match (!too_big).then(|| offer_body(req.as_reader())).flatten() {
                None => tiny_http::Response::from_string("That isn't a connection offer.").with_status_code(if too_big { 413 } else { 400 }),
                Some(sdp) => match door.open(&sdp, None, None, None, &[]) {
                    Ok(answer) => tiny_http::Response::from_string(answer),
                    Err(e) => {
                        logln!("viewer refused: {e:#}");
                        tiny_http::Response::from_string(format!("{e:#}")).with_status_code(400)
                    }
                },
            }
        }
        _ => tiny_http::Response::from_string("Not found").with_status_code(404),
    };
    let _ = req.respond(response);
}

/// A viewer let go with a word of why, its connection kept a few seconds
/// so the word gets there: sent again if it's lost on the way (the channel
/// sees to that while the connection is looked after), and said as soon as
/// its channel opens if it hadn't yet. Then dropped; the viewer closes its
/// end when it has heard.
struct Farewell {
    peer: Peer,
    channel: Option<str0m::channel::ChannelId>,
    /// Not yet handed to the channel.
    word: Option<String>,
    until: Instant,
}

const FAREWELL_FOR: Duration = Duration::from_secs(3);

impl Farewell {
    fn new(peer: Peer, channel: Option<str0m::channel::ChannelId>, word: String) -> Self {
        let mut it = Self { peer, channel, word: Some(word), until: Instant::now() + FAREWELL_FOR };
        it.say();
        it
    }

    fn say(&mut self) {
        if let (Some(id), Some(word)) = (self.channel, self.word.as_ref())
            && let Some(mut ch) = self.peer.rtc.channel(id)
            && matches!(ch.write(false, word.as_bytes()), Ok(true))
        {
            self.word = None;
        }
    }

    /// Looks after the connection for a moment; false once it's over.
    fn step(&mut self) -> bool {
        if Instant::now() >= self.until {
            return false;
        }
        let Ok(events) = self.peer.run_until(Instant::now()) else { return false };
        for e in events {
            match e {
                Event::ChannelOpen(id, label) if label.starts_with("input") => self.channel = Some(id),
                // It heard, and closed its end.
                Event::ChannelClose(id) if Some(id) == self.channel && self.word.is_none() => return false,
                _ => {}
            }
        }
        self.say();
        true
    }
}

/// The same tab trying again (once its channel says which tab it is) has
/// given up on its earlier try: that one goes, and is given back.
fn earlier_try(joining: &mut Vec<Joining>) -> Option<Joining> {
    let newest = joining.iter().rposition(|j| j.instance.is_some())?;
    let key = joining[newest].key();
    let i = joining[..newest].iter().position(|j| j.instance.is_some() && j.key() == key)?;
    Some(joining.remove(i))
}

/// A new viewer: its end of the link, its certificate's fingerprint, and
/// the server's word for it, when the server sent it.
struct Arrival {
    peer: Peer,
    fingerprint: String,
    vouched: Option<Vouched>,
    /// This connection, for its code (identity::session_of).
    session: String,
}

/// Where viewers come in, from this computer's own page or through the
/// Periscope Server: an offer answered, and the viewer handed to the
/// stream to be let in (or not).
pub struct Door {
    ip: String,
    identity: Identity,
    viewers: Mutex<Sender<Arrival>>,
}

impl Door {
    /// A door for tests, at [ip], and where its viewers go.
    #[cfg(test)]
    pub(crate) fn for_tests(ip: &str) -> (Self, std::sync::mpsc::Receiver<impl Sized>) {
        let (tx, rx) = std::sync::mpsc::channel::<Arrival>();
        (Self { ip: ip.to_owned(), identity: Identity::generate().unwrap(), viewers: Mutex::new(tx) }, rx)
    }

    /// Answers a viewer's [offer]; through the server's relay at [relay]
    /// (its address and the session's token) when there is one, and
    /// reachable straight across the internet too, with this computer's
    /// public address as public address services [stun] say it.
    pub fn open(
        &self,
        offer: &str,
        vouched: Option<Vouched>,
        relay: Option<(std::net::SocketAddr, &str)>,
        tunnel: Option<String>,
        stun: &[String],
    ) -> Result<String> {
        crate::logs::session_starts();
        let fingerprint = sdp_fingerprint(offer).context("the offer doesn't name one certificate")?;
        let offer_sdp = offer;
        // What the viewer says it can be reached at: the first thing to look at
        // when a connection never forms.
        // Who, when it's known: offers through the server are answered side
        // by side, so their lines can come between each other's.
        let who = vouched.as_ref().map(|v| format!("{}: ", v.by)).unwrap_or_default();
        logln!("{who}viewer offered {}", offered_addresses(offer_sdp));
        let offer = SdpOffer::from_sdp_string(offer).context("not an SDP offer")?;
        // Known by the certificate the encryption will hold it to, never
        // only by what its offer's text seems to say.
        if periscope_stream::identity::offer_held_to(&offer).as_deref() != Some(fingerprint.as_str()) {
            anyhow::bail!("the offer names one certificate and connects with another");
        }
        // The viewer's reports, for fitting the picture to the network.
        let mut peer = Peer::reporting(&self.ip, Some(&self.identity), Some(Duration::from_millis(250)))?;
        if let Some((addr, token)) = relay {
            peer.relay_through(addr, token)?;
            // And over a WebSocket to the server, for a network that lets
            // no UDP out (the relay's UDP is the way while it gets through).
            if let Some(url) = tunnel
                && let Err(e) = peer.tunnel_to_relay(url)
            {
                logln!("relay over a WebSocket not started: {e:#}");
            }
        }
        if !stun.is_empty() {
            match peer.learn_public_address(stun) {
                Some(public) => logln!("{who}public address {public}"),
                None => logln!("{who}no public address learned"),
            }
        }
        let answer = peer.rtc.sdp_api().accept_offer(offer)?.to_sdp_string();
        // Where this computer said it can be reached, and the relay it said
        // hello to: what the viewer's checks have to get through to.
        logln!(
            "{who}answered with {}{}",
            answered_addresses(&answer),
            relay.map(|(addr, _)| format!("; relay at {addr}")).unwrap_or_default()
        );
        let session = periscope_stream::identity::session_of(offer_sdp, &answer);
        // Still this session, however long gathering addresses took.
        crate::logs::session_starts();
        self.viewers
            .lock()
            .unwrap()
            .send(Arrival {
                peer,
                fingerprint,
                vouched,
                session,
            })
            .context("the agent is stopping")?;
        Ok(answer)
    }
}

impl Viewer {
    /// The device and its tab or session (joining::key_of).
    pub(crate) fn key(&self) -> String {
        crate::joining::key_of(&self.fingerprint, &self.instance)
    }

    pub(crate) fn new(peer: Peer) -> Self {
        Self {
            peer,
            rights: crate::joining::rights::ALL,
            fingerprint: String::new(),
            instance: String::new(),
            grant: String::new(),
            asked: false,
            left: false,
            disconnected: false,
            mid: None,
            channel: None,
            told: None,
            cursor_sent: 0,
            place_sent: None,
            virtual_say: None,
            sign_in_told: false,
            moves_channel: None,
            move_seq: 0,
            changed_at: None,
            sharpen_left: 0,
            sharpened_for: None,
            changes: std::collections::VecDeque::new(),
            boost: 1.0,
            boost_since: None,
            sent_rate: 60,
            virtual_job: None,
            chat_acks: Vec::new(),
            game: false,
            blocked: false,
            block_say: None,
            privacy_ask: None,
            privacy_say: None,
            lock_on_leave: None,
            serial: {
                static SERIAL: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
                SERIAL.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
            },
            monitors_sent: false,
            follow_sent: None,
            about_sent: false,
            last_keyframe: None,
            keyframe_owed: false,
            connected: false,
            keyframe: true,
            max_rate: 60,
            paused: false,
            sound: None,
            sound_on: true,
            started: false,
            adapt: Adapt::new(Instant::now()),
            display: None,
            aim: 60,
            files_channel: None,
            files: None,
            files_held: None,
            forward_channel: None,
            forwards: None,
            forward_held: None,
            leftover: Vec::new(),
            told_quality: None,
            show: None,
            virtual_asked: None,
            pads: gamepad::Pads::default(),
            pen: crate::pen::Pen::default(),
            sent_size: None,
            other_format: false,
            codec_pref: "auto".to_owned(),
            codec: VideoCodec::H264,
            person: 0,
            name: String::new(),
            out: std::collections::VecDeque::new(),
            pointer: None,
            pointer_moved: false,
            pointer_said: None,
            active_at: None,
            people_told: 0,
            behind: false,
            credit: 0.0,
            credit_at: None,
            gone: None,
            color: None,
        }
    }

    /// Its person's name alone ("Sam", not "Sam (Chrome on Windows)").
    pub(crate) fn short(&self) -> String {
        crate::chat::split_name(&self.name).0
    }

    /// A line to say on its input channel, in order, after what's waiting.
    fn tell(&mut self, line: String) {
        if self.out.len() < 512 {
            self.out.push_back(line);
        }
    }

    /// What's waiting to be said, as far as its channel takes it now.
    fn flush(&mut self) {
        let Some(id) = self.channel else { return };
        let Some(mut ch) = self.peer.rtc.channel(id) else { return };
        while let Some(line) = self.out.front() {
            if !matches!(ch.write(false, line.as_bytes()), Ok(true)) {
                break;
            }
            self.out.pop_front();
        }
    }
}

pub(crate) struct Viewer {
    pub(crate) peer: Peer,
    /// What it may do (see joining::rights).
    pub(crate) rights: u8,
    /// Its certificate's fingerprint: who it is, for letting it back in
    /// (joining::seen_now).
    pub(crate) fingerprint: String,
    /// Which tab or app session of the device it is (joining::parse_label):
    /// another tab of the same browser is another viewer.
    pub(crate) instance: String,
    /// The way it came in (joining::grant_of), and whether someone at the
    /// computer allowed it: it's only let back in the same way.
    pub(crate) grant: String,
    pub(crate) asked: bool,
    /// Said it's leaving (or was ended): no longer noted as watching, so
    /// the moment before it's gone doesn't let it back in.
    pub(crate) left: bool,
    /// It left with Disconnect ("L 1"), not by its page closing: Lock on
    /// Disconnect locks at once (see crate::lock_leave).
    pub(crate) disconnected: bool,
    pub(crate) mid: Option<Mid>,
    /// The input channel, which also carries the screen's size back.
    pub(crate) channel: Option<str0m::channel::ChannelId>,
    /// The size last told to the viewer.
    pub(crate) told: Option<(u32, u32)>,
    /// The pointer image last sent, by its count.
    pub(crate) cursor_sent: u64,
    /// The pointer's place last sent, by its count, and what was shown.
    pub(crate) place_sent: Option<(u64, capture::View)>,
    /// Whether it's been told the monitors.
    pub(crate) monitors_sent: bool,
    /// The screens the pointer and the window in use were last said to be
    /// on ("F"), for following them.
    pub(crate) follow_sent: Option<(Option<u16>, Option<u16>)>,
    /// Whether it's been told what this computer is.
    pub(crate) about_sent: bool,
    /// The last keyframe sent: requests coming quicker are folded into one.
    pub(crate) last_keyframe: Option<Instant>,
    /// Asked for too soon after the last: sent once the wait is over, never
    /// dropped (a viewer skipping ahead waits for it).
    pub(crate) keyframe_owed: bool,
    pub(crate) connected: bool,
    pub(crate) keyframe: bool,
    /// The most frames a second it wants (see [InputEvent::MaxRate]); 60
    /// until it says, which a browser never does.
    pub(crate) max_rate: u32,
    /// Its app is in the background: nothing is sent.
    pub(crate) paused: bool,
    /// Where its sound goes, when it wants sound.
    pub(crate) sound: Option<Mid>,
    /// A keyframe has been sent: before one, the encoder's output (frames
    /// encoded for a viewer that just left, say) is held back.
    pub(crate) started: bool,
    /// Muted at the viewer's end: no sound sent. A browser never says, and
    /// gets sound.
    pub(crate) sound_on: bool,
    /// What the network to it carries.
    pub(crate) adapt: Adapt,
    /// Its screen's size (see [InputEvent::DisplaySize]), once it says.
    pub(crate) display: Option<(u32, u32)>,
    /// The frame rate it'd get on a network with room for it.
    pub(crate) aim: u32,
    /// The channel files go either way on, and the work on them, from its
    /// first request.
    pub(crate) files_channel: Option<str0m::channel::ChannelId>,
    pub(crate) files: Option<Files>,
    pub(crate) files_held: Option<files::Out>,
    /// Port forwards' channel, and their work, from its first message
    /// (see crate::forward).
    pub(crate) forward_channel: Option<str0m::channel::ChannelId>,
    pub(crate) forwards: Option<crate::forward::Forwards>,
    pub(crate) forward_held: Option<(bool, Vec<u8>)>,
    /// Events that came with the one that let it in, still to handle.
    pub(crate) leftover: Vec<Event>,
    /// How the connection is doing, as last told, and when.
    pub(crate) told_quality: Option<(input::Quality, Instant)>,
    /// The monitor it asked for before it was let in.
    pub(crate) show: Option<Option<u16>>,
    /// The virtual display it asked for before it was let in, made once it is.
    pub(crate) virtual_asked: Option<Option<(u32, u32, f64)>>,
    /// Its game controllers, plugged in here while it's watching.
    pub(crate) pads: gamepad::Pads,
    /// Its pen, as a pen here (see crate::pen).
    pub(crate) pen: crate::pen::Pen,
    /// The size of the picture last sent, and whether it went on the second
    /// of the viewer's H.264 formats.
    pub(crate) sent_size: Option<(u32, u32)>,
    pub(crate) other_format: bool,
    /// Which video codec it prefers ("auto", "h264" or "h265"), and the one
    /// it's being sent (H.265 only where this computer encodes it and the
    /// viewer offered it).
    pub(crate) codec_pref: String,
    pub(crate) codec: VideoCodec,
    /// What to tell it of its virtual display: "v" and the screen it is,
    /// or "v" alone, none.
    pub(crate) virtual_say: Option<String>,
    /// Told the sign-in or lock screen is up where this agent can't show it.
    pub(crate) sign_in_told: bool,
    /// The unordered channel pointer moves come on, and the newest move's
    /// number (see wire::fresh_input).
    pub(crate) moves_channel: Option<str0m::channel::ChannelId>,
    pub(crate) move_seq: u64,
    /// When the picture last changed, and how many more times the still
    /// picture is sent to sharpen it (see [SHARPEN_FRAMES]).
    pub(crate) changed_at: Option<Instant>,
    pub(crate) sharpen_left: u8,
    /// The change sharpening was last started for by a large frame (see
    /// [BIG_FRAME]), so it's started once for it.
    pub(crate) sharpened_for: Option<Instant>,
    /// When the picture changed, over the last second: the content's own
    /// frame rate (a video's 24 on a 60 Hz screen), for [Viewer::boost].
    pub(crate) changes: std::collections::VecDeque<Instant>,
    /// How much more bitrate the encoder is given than is meant to be sent,
    /// when fewer frames come than it's set for: at a constant bitrate it
    /// budgets each frame for the screen's rate, so a 24 fps video would use
    /// 40% of what's allowed. Given more, each frame gets what the network
    /// has room for. 1.0 for a busy screen, a still one, and Game Mode.
    pub(crate) boost: f64,
    /// A higher boost waiting to have held long enough, and since when.
    pub(crate) boost_since: Option<(f64, Instant)>,
    /// The frame rate the picture went at, last time round.
    pub(crate) sent_rate: u32,
    /// Its chat messages to acknowledge, by id.
    pub(crate) chat_acks: Vec<String>,
    /// Game Mode (see InputEvent::GameMode).
    pub(crate) game: bool,
    /// The keyboard and mouse at the computer blocked for it, or asked to be
    /// (see crate::block), and what's to be said of that next ("B ...").
    pub(crate) blocked: bool,
    /// This connection, of all of them while the agent runs: a block is
    /// the connection's that asked, and ends with it.
    pub(crate) serial: u64,
    pub(crate) block_say: Option<String>,
    /// Privacy Mode asked on or off ("K"), for the stream loop (see
    /// crate::privacy), and what's to be said of it next ("K ...").
    pub(crate) privacy_ask: Option<bool>,
    pub(crate) privacy_say: Option<String>,
    /// Lock on Disconnect as this session chose it ("X"), or None: the
    /// computer's default (see crate::lock_leave).
    pub(crate) lock_on_leave: Option<bool>,
    /// Its virtual display being made or reshaped (see [virtual_job]).
    pub(crate) virtual_job: Option<Receiver<Result<(crate::virtual_display::VirtualDisplay, bool)>>>,
    /// Together (see crate::together): who it is among the people on the
    /// computer, its name as the computer knows it ("Sam (Chrome on
    /// Windows)"), and what's waiting to be said to it, in order.
    pub(crate) person: u32,
    pub(crate) name: String,
    pub(crate) out: std::collections::VecDeque<String>,
    /// Where it points on the picture (fractions), whether that's new, and
    /// when it was last said to the others.
    pub(crate) pointer: Option<(f64, f64)>,
    pub(crate) pointer_moved: bool,
    pub(crate) pointer_said: Option<Instant>,
    /// Its last move, click or key (the green dot).
    pub(crate) active_at: Option<Instant>,
    /// The people list it was last told, by its count.
    pub(crate) people_told: u64,
    /// Watching on a slower link than the picture is made for: pictures
    /// are skipped for it until a keyframe it has room for, and what it has
    /// room for (bytes, at what the network to it carries).
    pub(crate) behind: bool,
    pub(crate) credit: f64,
    pub(crate) credit_at: Option<Instant>,
    /// Gone this turn, and how ("left", "dropped", "silent", "removed").
    pub(crate) gone: Option<&'static str>,
    /// Their color: the one they last drew in (else theirs by name).
    pub(crate) color: Option<String>,
}

/// Frames for what the viewer is looking at: one monitor's as they come,
/// or every monitor's, placed as they sit on the desktop. Each monitor's
/// newest picture is kept, so what's shown can be sent again whole (for a
/// new viewer, or another monitor chosen) while the screen is still, when
/// the desktop sends nothing new.
#[derive(Default)]
struct Source {
    /// Each monitor's newest frame.
    lasts: Vec<Option<Arc<Frame>>>,
    /// Which had a new one this time (kept, so asking makes no list).
    fresh: Vec<bool>,
    /// Whether the last picture [Source::next] gave was new (not the same
    /// one again, for a keyframe on a still screen).
    was_fresh: bool,
}

impl Source {
    /// A new picture of [view], waiting up to [wait] for one; or with
    /// [again], the current picture even if it isn't new.
    fn next(
        &mut self,
        cap: &capture::Capture,
        view: View,
        wait: Duration,
        again: bool,
    ) -> Option<Arc<Frame>> {
        // The monitors, then a virtual display, which All leaves out.
        let virtual_display = cap.virtual_monitor();
        let count = cap.monitors.len();
        let total = count + usize::from(virtual_display.is_some());
        self.lasts.resize_with(total, || None);
        self.fresh.clear();
        self.fresh.resize(total, false);
        self.poll(&cap.monitors, virtual_display.as_ref());
        let shown = |fresh: &[bool]| match view {
            View::One(i) => fresh.get(i).copied().unwrap_or(false),
            View::All => fresh[..count.min(fresh.len())].iter().any(|f| *f),
        };
        if !shown(&self.fresh) && !again {
            let first = match view {
                View::One(i) => i.min(total.saturating_sub(1)),
                View::All => 0,
            };
            let screen = cap.monitors.get(first).or(virtual_display.as_ref().filter(|_| first == count))?;
            if let Some(f) = screen.latest.take(wait) {
                self.lasts[first] = Some(Arc::new(f));
                self.fresh[first] = true;
            }
            self.poll(&cap.monitors, virtual_display.as_ref());
        }
        if !shown(&self.fresh) && !again {
            return None;
        }
        self.was_fresh = shown(&self.fresh);
        match view {
            View::One(i) => self.lasts.get(i)?.clone(),
            View::All if count == 1 => self.lasts[0].clone(),
            View::All => self.compose(&cap.monitors).map(Arc::new),
        }
    }

    /// Takes any new frames without waiting, and notes which had one.
    fn poll(&mut self, monitors: &[capture::Monitor], virtual_display: Option<&capture::Monitor>) {
        for (i, m) in monitors.iter().chain(virtual_display).enumerate() {
            if let Some(f) = m.latest.take(Duration::ZERO) {
                self.lasts[i] = Some(Arc::new(f));
                self.fresh[i] = true;
            }
        }
    }

    /// Every monitor's last frame in one picture: on the GPU, each surface
    /// placed where its monitor sits; otherwise its pixels copied there.
    fn compose(&mut self, monitors: &[capture::Monitor]) -> Option<Frame> {
        let (left, top, right, bottom) = capture::bounds(monitors)?;
        let frames: Vec<&Arc<Frame>> = self.lasts.iter().flatten().collect();
        if !frames.is_empty() && frames.iter().all(|f| f.gpu.is_some()) {
            let mut placed = Vec::new();
            let mut captured: Option<Instant> = None;
            for (m, f) in monitors.iter().zip(&self.lasts) {
                let Some(f) = f else { continue };
                for p in f.gpu.as_deref().unwrap_or_default() {
                    placed.push(crate::gpu::Placed {
                        frame: p.frame.clone(),
                        size: p.size,
                        at: ((m.x - left) as u32 + p.at.0, (m.y - top) as u32 + p.at.1),
                    });
                }
                captured = Some(captured.map_or(f.captured, |c| c.max(f.captured)));
            }
            return Some(Frame {
                data: Vec::new(),
                width: (right - left) as u32,
                height: (bottom - top) as u32,
                stride: 0,
                captured: captured?,
                gpu: Some(placed),
                #[cfg(windows)]
                win_gpu: None,
            });
        }
        let (w, h) = ((right - left) as usize, (bottom - top) as usize);
        let mut data = vec![0u8; w * h * 4];
        let mut captured = None;
        // One left on the graphics card (just switched to every monitor on a
        // still screen): read back once, kept in its place, and its texture
        // let go.
        #[cfg(windows)]
        for last in self.lasts.iter_mut() {
            if let Some(f) = last
                && let Some(t) = &f.win_gpu
            {
                *last = t.to_frame(f.width, f.height, f.captured).ok().map(Arc::new);
            }
        }
        for (m, f) in monitors.iter().zip(&self.lasts) {
            let Some(f) = f else { continue };
            let f: &Frame = f;
            let (ox, oy) = ((m.x - left) as usize, (m.y - top) as usize);
            let cols = (f.width as usize).min(w.saturating_sub(ox));
            for y in 0..(f.height as usize).min(h.saturating_sub(oy)) {
                let src = y * f.stride as usize;
                let dst = ((oy + y) * w + ox) * 4;
                if let Some(row) = f.data.get(src..src + cols * 4) {
                    data[dst..dst + cols * 4].copy_from_slice(row);
                }
            }
            captured = Some(captured.map_or(f.captured, |c: Instant| c.max(f.captured)));
        }
        Some(Frame {
            data,
            width: w as u32,
            height: h as u32,
            stride: (w * 4) as i32,
            captured: captured?,
            gpu: None,
            #[cfg(windows)]
            win_gpu: None,
        })
    }
}

/// A virtual display for [asked] (the screen's width, height, scale and
/// rate), made beside the stream: [old] as it is when it's asked for again
/// (after a reconnect), turned or at another rate when that will do (its
/// windows stay), or else made anew, the old one gone first (KWin names
/// them alike). Its result: the display, and whether it's new.
fn virtual_job(
    old: Option<crate::virtual_display::VirtualDisplay>,
    asked: (u32, u32, f64, u32),
    cursor: Arc<capture::CursorSlot>,
    owner: String,
) -> Receiver<Result<(crate::virtual_display::VirtualDisplay, bool)>> {
    let (tx, rx) = channel();
    std::thread::spawn(move || {
        let (width, height, scale, rate) = asked;
        let result = match old {
            Some(d) if d.asked == (width, height, rate) => Ok((d, false)),
            Some(mut d) => {
                if d.reshape(width, height, scale, rate) {
                    Ok((d, false))
                } else {
                    drop(d);
                    crate::virtual_display::VirtualDisplay::new(width, height, scale, rate, cursor).map(|d| (d, true))
                }
            }
            None => crate::virtual_display::VirtualDisplay::new(width, height, scale, rate, cursor).map(|d| (d, true)),
        };
        let _ = tx.send(result.map(|(mut d, new)| {
            d.owner = owner;
            (d, new)
        }));
    });
    rx
}

/// The monitors as the viewer is told them: in the every-monitor picture.
/// Whether the screen is a desktop this agent can't reach (Windows' sign-in
/// and lock screens and admin prompts, for an agent that isn't the service).
fn sign_in_out_of_reach() -> bool {
    #[cfg(windows)]
    {
        crate::win::desktop::OUT_OF_REACH.load(std::sync::atomic::Ordering::Relaxed)
    }
    #[cfg(not(windows))]
    {
        false
    }
}

/// Someone is listening: a viewer watching, with sound on and not paused.
/// The sound is encoded only then (audio.rs): Opus for nobody costs a core's
/// slice all day.
static LISTENING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

pub fn listening() -> bool {
    LISTENING.load(std::sync::atomic::Ordering::Relaxed)
}

/// How far the sound's clock may fall behind real time before it's moved
/// up to it (48 kHz samples: a quarter of a second).
const SOUND_SLACK: u64 = 12_000;

/// The sound's RTP clock ([samples] counted so far) kept with real time: a
/// Windows computer captures nothing while nothing plays, and Linux's
/// capture starts its count again when it restarts, so the count stands
/// still or goes back. Fallen behind, it's moved up to real time (a whole
/// packet's worth), as an RTP clock goes on through a silence: a viewer or a
/// recording then knows the sound after it came later.
pub fn sound_clock(samples: u64) -> u64 {
    static START: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();
    let real = START.get_or_init(Instant::now).elapsed().as_micros() as u64 * 48 / 1000;
    sound_clock_at(samples, real)
}

fn sound_clock_at(samples: u64, real: u64) -> u64 {
    if real > samples + SOUND_SLACK { real / 480 * 480 } else { samples }
}

/// How long the picture stays the same before it's sharpened, and how many
/// times the still picture is sent for it.
const SHARPEN_AFTER: Duration = Duration::from_millis(120);
const SHARPEN_FRAMES: u8 = 6;
/// A frame this big (bytes) is a large change (a window switched, a page
/// loaded): the frame that comes out softest at a steady bitrate, so it's
/// sharpened as motion is. A blinking cursor or a keystroke is a few KB.
const BIG_FRAME: usize = 32 * 1024;

fn monitor_rects(monitors: &[capture::Monitor]) -> Vec<input::MonitorRect> {
    let Some((left, top, _, _)) = capture::bounds(monitors) else {
        return Vec::new();
    };
    monitors
        .iter()
        .map(|m| input::MonitorRect {
            x: (m.x - left) as u32,
            y: (m.y - top) as u32,
            width: m.width,
            height: m.height,
        })
        .collect()
}

/// Frames a second to send: as many as the viewer takes, and no more than
/// the monitors shown make (a monitor at 60 Hz makes 60, one at 144 makes
/// 144). The gap kept between frames is a little under a frame's time at
/// that rate, so every frame of a monitor at it goes straight through while
/// several monitors together can't add up to more.
fn target_rate(viewer: u32, cap: &capture::Capture, view: View) -> u32 {
    let shown = match view {
        View::One(i) if i < cap.monitors.len() => cap.monitors[i].latest.rate(),
        View::One(_) => cap.virtual_monitor().map_or(0, |m| m.latest.rate()),
        View::All => cap.monitors.iter().map(|m| m.latest.rate()).max().unwrap_or(0),
    };
    // Unknown (the desktop hasn't said): the viewer's word goes.
    let source = if shown == 0 { viewer } else { shown };
    viewer.min(source).clamp(1, MAX_RATE)
}

/// File data queued on its channel at most: enough to keep a fast network
/// busy between turns of the loop.
const FILES_BUFFER: usize = 2 << 20;

/// The most frames a second ever sent.
const MAX_RATE: u32 = 240;

/// A frame for the encoder thread, whether it's to be a keyframe, the
/// frame rate it's part of, the bitrate, and the most pixels to send.
struct EncodeJob {
    frame: Arc<Frame>,
    /// When it was handed over, for the log's timings.
    submitted: Instant,
    keyframe: bool,
    rate: u32,
    bitrate: i64,
    max_out: (u32, u32),
    game: bool,
    codec: VideoCodec,
}

/// How the picture's sent: its frame rate, bitrate and largest size, and
/// whether for Game Mode (the encoder's buffer is one frame then).
#[derive(Clone, Copy, PartialEq, Debug)]
struct Quality {
    rate: u32,
    /// What the encoder is set to, and what's meant to go out (less, when
    /// it's boosted for content slower than [rate]).
    bitrate: i64,
    sends: i64,
    max_out: (u32, u32),
    game: bool,
    codec: VideoCodec,
}

/// The bitrate for [rate] frames a second on a network with room for it,
/// [base] being the bitrate at 60: the same bits a frame, up to a limit
/// (twice the frames, twice the bitrate).
fn wanted(base: i64, rate: u32) -> i64 {
    (base * i64::from(rate) / 60).clamp(base / 2, MAX_BITRATE)
}

/// The biggest picture ever sent, for a viewer with a screen that big.
const LARGEST: u32 = 4096;

/// How to send to [v] at up to [rate] frames a second, [base] being the
/// bitrate at 60 on a network with room for it: as many pixels as its
/// screen shows, and as much as the network between carries.
fn quality(v: &Viewer, rate: u32, base: i64) -> Quality {
    // Game Mode keeps the frames and gives up pixels first; otherwise the
    // other way round, for text that stays readable.
    let (max_rate, max_side): (fn(i64) -> u32, fn(i64) -> Option<u32>) = if v.game {
        (Adapt::max_rate_for_games, Adapt::max_side_for_games)
    } else {
        (Adapt::max_rate, Adapt::max_side)
    };
    let rate = rate.min(max_rate(v.adapt.bitrate(wanted(base, rate)))).max(1);
    let sends = v.adapt.bitrate(wanted(base, rate));
    // What the encoder is set to: more, when fewer frames come than it's set
    // for, so what's sent is still about [sends] (see Viewer::boost).
    let bitrate = ((sends as f64 * v.boost) as i64).min(MAX_BITRATE).max(sends);
    // Its screen's longer side, either way up (a phone turned sideways).
    let mut max_out = match v.display {
        Some((w, h)) => {
            let side = w.max(h).clamp(1280, LARGEST);
            (side, side)
        }
        None => MAX_OUTPUT,
    };
    if let Some(side) = max_side(sends) {
        max_out = (max_out.0.min(side), max_out.1.min(side));
    }
    Quality { rate, bitrate, sends, max_out, game: v.game, codec: v.codec }
}

/// The content's frame rate, from when the picture changed lately: the last
/// second's count, or the last quarter second's four times over when motion
/// has just picked up (so a boost comes off at once, before the extra
/// bitrate goes out with every frame).
fn content_rate(changes: &mut std::collections::VecDeque<Instant>, now: Instant) -> f64 {
    while changes.front().is_some_and(|t| now.duration_since(*t) > Duration::from_secs(1)) {
        changes.pop_front();
    }
    let quarter = changes.iter().filter(|t| now.duration_since(**t) <= Duration::from_millis(250)).count() * 4;
    changes.len().max(quarter) as f64
}

/// The boost [rate] frames a second of encoder settings needs for [fps] of
/// content: in quarter steps, at most 2.5; none for a busy screen or a still
/// one (fewer than 5 changes a second: the still picture is sharpened).
fn boost_for(rate: u32, fps: f64) -> f64 {
    if fps < 5.0 || fps >= f64::from(rate) * 0.8 {
        return 1.0;
    }
    ((f64::from(rate) / fps).min(2.5) * 4.0).floor() / 4.0
}

/// The encoder in use takes a new bitrate in place (Encoder::set_bitrate).
static DYNAMIC_BITRATE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// How long a higher boost has to hold before it's taken: a new one means
/// a new encoder where it can't change in place, and a keyframe.
const BOOST_AFTER: Duration = Duration::from_secs(2);

/// [Viewer::boost], from the content's frame rate: down at once (more
/// frames are coming), up once it's held for [BOOST_AFTER]. Never in Game
/// Mode, where the frame rate is the point.
fn update_boost(v: &mut Viewer) {
    let now = Instant::now();
    let fps = content_rate(&mut v.changes, now);
    // Only where the encoder takes a new bitrate in place: elsewhere each
    // change would be a keyframe, and the boost comes off just as motion
    // picks up, the worst moment for one.
    let want = if v.game || !DYNAMIC_BITRATE.load(std::sync::atomic::Ordering::Relaxed) { 1.0 } else { boost_for(v.sent_rate, fps) };
    if want < v.boost {
        v.boost = want;
        v.boost_since = None;
    } else if want > v.boost {
        match v.boost_since {
            Some((w, since)) if w == want => {
                if now.duration_since(since) >= BOOST_AFTER {
                    v.boost = want;
                    v.boost_since = None;
                }
            }
            _ => v.boost_since = Some((want, now)),
        }
    } else {
        v.boost_since = None;
    }
}

/// A frame, encoded.
struct Encoded {
    data: Vec<u8>,
    captured: Instant,
    /// When it was handed to the encoder thread, and when that was done.
    submitted: Instant,
    finished: Instant,
    width: u32,
    height: u32,
    keyframe: bool,
    took: Duration,
    codec: VideoCodec,
}

/// The frame waiting for the encoder: one at most, the newest.
#[derive(Default)]
struct Encoding {
    slot: Mutex<Option<EncodeJob>>,
    ready: Condvar,
}

impl Encoding {
    fn submit(&self, frame: Arc<Frame>, keyframe: bool, q: Quality) {
        let mut slot = self.slot.lock().unwrap();
        // A keyframe asked for stays asked for, even if its frame is replaced.
        let keyframe = keyframe || slot.as_ref().is_some_and(|j| j.keyframe);
        *slot = Some(EncodeJob {
            frame,
            submitted: Instant::now(),
            keyframe,
            rate: q.rate,
            bitrate: q.bitrate,
            max_out: q.max_out,
            game: q.game,
            codec: q.codec,
        });
        self.ready.notify_one();
    }

    fn take(&self) -> EncodeJob {
        let guard = self.slot.lock().unwrap();
        let mut guard = self.ready.wait_while(guard, |j| j.is_none()).unwrap();
        guard.take().unwrap()
    }
}

/// The watching viewer's [Waker]: the encoder, the capture and the sound
/// ring it as soon as they have something, so the loop sends it at once
/// instead of waiting out a timer.
static BELL: Mutex<Option<Waker>> = Mutex::new(None);

/// Something for the watching viewer is ready (see [BELL]).
pub(crate) fn ring() {
    if let Some(w) = BELL.lock().unwrap().as_ref() {
        w.wake();
    }
}

/// Who's on now, in the status the tray, the settings page and the server
/// show: whoever's in control (or the first on), and everyone.
fn set_people(status: &Mutex<settings::Status>, viewers: &[Viewer], control: Option<u32>) {
    let lead = viewers.iter().find(|v| Some(v.person) == control).or(viewers.first()).map(|v| v.name.clone());
    let people: Vec<(String, bool)> = viewers.iter().map(|v| (v.name.clone(), Some(v.person) == control)).collect();
    let mut s = status.lock().unwrap();
    if s.viewer.is_none() && lead.is_some() {
        // Someone new: not recording yet.
        s.recording = false;
    }
    if lead.is_some() {
        s.screen = true;
    }
    // Notes wait while anyone's viewing (crate::notes).
    crate::notes::set_viewing(lead.is_some());
    s.viewer = lead;
    s.people = people;
}

/// How long a viewer has to be gone before whoever's at the computer is told
/// it left: one whose network dropped for a moment and came straight back
/// isn't said to have left and connected again.
const GONE_FOR: Duration = Duration::from_secs(10);

/// Tells whoever's at the computer when someone connects and when they
/// leave, as notifications, unless that's turned off (the computer's page,
/// or the settings page here); the tray icon shows it either way. With
/// several people on (Together), each is said once as they come and go.
#[derive(Default)]
struct ConnectionNotices {
    /// Those said to have connected, and since when each has been gone.
    told: Vec<(String, Option<Instant>)>,
}

impl ConnectionNotices {
    /// [now]: who's connected, and whether the computer locks when each of
    /// them leaves (see crate::lock_leave), said with who connected.
    fn follow(&mut self, now: &[(String, bool)], approvals: Option<&approve::Approvals>) {
        let on = || approvals.is_some() && !crate::access::Access::load().quiet_connections;
        for (name, locks) in now {
            match self.told.iter_mut().find(|(n, _)| n == name) {
                Some((_, gone)) => *gone = None,
                None => {
                    self.told.push((name.clone(), None));
                    if on() && let Some(a) = approvals {
                        let then = if *locks { " It locks when they disconnect." } else { "" };
                        logln!("told the computer: {name} connected{}", if *locks { " (it locks when they disconnect)" } else { "" });
                        a.note("Connected".to_owned(), format!("{name} is connected to this computer.{then}"));
                    }
                }
            }
        }
        let mut left = Vec::new();
        self.told.retain_mut(|(name, gone)| {
            if now.iter().any(|(n, _)| n == name) {
                return true;
            }
            let since = *gone.get_or_insert_with(Instant::now);
            if since.elapsed() < GONE_FOR {
                return true;
            }
            left.push(name.clone());
            false
        });
        for name in left {
            if on() && let Some(a) = approvals {
                logln!("told the computer: {name} disconnected");
                a.note("Disconnected".to_owned(), format!("{name} disconnected."));
            }
        }
    }
}

/// What the platform said of the keyboard and mouse at the computer
/// ([said]), passed on: to the viewer (when there is one), the tray,
/// whoever's at the computer, and the server. [was]: blocked till now, by
/// whom and for which connection. Who has them blocked now, and whether
/// they're to be let go at once (blocked, but the viewer that asked is
/// gone).
fn block_said(
    said: &crate::block::Said,
    was: Option<(String, u64)>,
    viewer: Option<&mut Viewer>,
    status: &Mutex<settings::Status>,
    approvals: Option<&approve::Approvals>,
) -> (Option<(String, u64)>, bool) {
    use crate::block::{Said, Told};
    use input::InputBlock;
    logln!("input at the computer: {said:?}");
    let watching = status.lock().unwrap().viewer.clone();
    let who = watching.or(was.as_ref().map(|w| w.0.clone())).unwrap_or_else(|| "A viewer".to_owned());
    let tell = |title: &str, body: String| {
        if let Some(a) = approvals {
            a.tell(title.to_owned(), body);
        }
    };
    let off = |how: &'static str| {
        if let Some((by, _)) = &was {
            crate::block::tell_server(Told { on: false, by: by.clone(), how });
        }
    };
    // The viewer it's about: the one that asked to block (for On or a
    // refusal), or the one it was blocked for (else).
    let state = match said {
        Said::State(s) => s.clone(),
        Said::Ended => InputBlock::Off,
    };
    let mine = viewer.filter(|v| match state {
        InputBlock::On | InputBlock::Refused(_) => v.blocked,
        _ => was.as_ref().is_some_and(|w| w.1 == v.serial),
    });
    if !matches!(state, InputBlock::On) {
        status.lock().unwrap().blocked = false;
    }
    match (said, mine) {
        (Said::State(InputBlock::On), Some(v)) => {
            v.block_say = Some(input::input_block_message(&InputBlock::On));
            status.lock().unwrap().blocked = true;
            if was.is_none() {
                crate::block::tell_server(Told { on: true, by: who.clone(), how: "viewer" });
                tell(
                    "Keyboard and Mouse Blocked",
                    format!("{who} blocked this computer's keyboard and mouse while they help. Press Ctrl+Alt+Del to take them back."),
                );
            }
            (Some((who, v.serial)), false)
        }
        // Blocked, but nobody wants it now.
        (Said::State(InputBlock::On), None) => (None, true),
        (Said::Ended, mine) => {
            if let Some(v) = mine {
                v.blocked = false;
                v.block_say = Some(input::input_block_message(&InputBlock::Off));
            }
            if was.is_some() {
                off("ended");
                tell("Keyboard and Mouse Work Again", "This computer's keyboard and mouse work again.".to_owned());
            }
            (None, false)
        }
        (Said::State(state), mine) => {
            if let Some(v) = mine {
                v.blocked = false;
                v.block_say = Some(input::input_block_message(state));
            }
            match state {
                InputBlock::Off if was.is_some() => {
                    off("viewer");
                    tell("Keyboard and Mouse Work Again", format!("{who} unblocked this computer's keyboard and mouse."));
                }
                InputBlock::TakenBack if was.is_some() => {
                    off("computer");
                    tell("Keyboard and Mouse Work Again", "You took them back with Ctrl+Alt+Del.".to_owned());
                }
                _ => {}
            }
            (None, false)
        }
    }
}

/// Privacy Mode as the stream loop holds it: whose it is (everyone who
/// turned it on while in control: it stays on until the last of them
/// leaves or turns it off, AnyDesk's rule, and never sends anyone else
/// away), whether the keyboard and mouse are held yet, and whether Windows
/// is showing something the page can't cover.
struct Private {
    p: crate::privacy::Private,
    owners: Vec<Owner>,
    held: bool,
    uncovered: Option<Instant>,
    showing: bool,
}

/// One who turned Privacy Mode on: their key, the connection told last,
/// whether they said Disconnect ("L 1": leaving ends it at once), and since
/// when they've been gone.
struct Owner {
    key: String,
    serial: u64,
    left: bool,
    gone: Option<Instant>,
}

fn privacy_say(state: &input::Privacy) -> String {
    input::privacy_message(state)
}

fn privacy_refused(why: &str) -> String {
    privacy_say(&input::Privacy::Refused { why: why.to_owned(), words: crate::privacy::words(why).to_owned() })
}

/// Ends Privacy Mode: without locking as its viewer turned it off ([how]
/// "viewer": the keyboard and mouse let go now), else locked first on a
/// thread of its own, the keyboard and mouse let go once it's done (see
/// [releasing]).
fn privacy_end(
    p: Private,
    how: &'static str,
    releasing: &mut Option<std::sync::mpsc::Receiver<()>>,
    tx_in: Option<&tokio::sync::mpsc::UnboundedSender<InputEvent>>,
    approvals: Option<&approve::Approvals>,
) {
    let who = p.p.who.clone();
    logln!("privacy mode: ends ({how})");
    crate::privacy::tell_server(crate::privacy::Told { on: false, by: who.clone(), how });
    if how == "viewer" {
        if let Some(tx) = tx_in {
            let _ = tx.send(InputEvent::Privacy(false));
        }
        crate::privacy::finish(p.p, false, how);
        if let Some(a) = approvals {
            a.tell("Privacy Mode Off".into(), format!("{who} turned off Privacy Mode. This screen shows what they do again."));
        }
        return;
    }
    let (tx, rx) = std::sync::mpsc::channel();
    *releasing = Some(rx);
    std::thread::spawn(move || {
        crate::privacy::finish(p.p, true, how);
        let _ = tx.send(());
        ring();
    });
}

/// How long one whose Privacy Mode ended while they were away is told so
/// as they come back ("K e"; "K 0" when it went on for others).
const AWAY_KEPT: Duration = Duration::from_secs(600);

/// Privacy Mode's turn of the stream loop: what each viewer asked (only
/// whoever's in control turns it on), what the input thread said, its
/// owners gone (each let go at once for Disconnect, after a drop's wait
/// otherwise; locked as the last goes), and whether the page still covers
/// the screen.
fn privacy_turn(
    private: &mut Option<Private>,
    releasing: &mut Option<std::sync::mpsc::Receiver<()>>,
    away: &mut Vec<(String, Instant, bool)>,
    viewers: &mut [Viewer],
    control: Option<u32>,
    tx_in: Option<&tokio::sync::mpsc::UnboundedSender<InputEvent>>,
    approvals: Option<&approve::Approvals>,
) {
    use periscope_stream::wire::Privacy as K;
    // Locked and put back: the keyboard and mouse work again.
    if releasing.as_ref().is_some_and(|r| !matches!(r.try_recv(), Err(std::sync::mpsc::TryRecvError::Empty))) {
        *releasing = None;
        if private.is_none()
            && let Some(tx) = tx_in
        {
            let _ = tx.send(InputEvent::Privacy(false));
        }
    }
    // What each viewer asked.
    for v in viewers.iter_mut() {
        let Some(on) = v.privacy_ask.take() else { continue };
        let key = v.key();
        let mine = private.as_ref().is_some_and(|p| p.owners.iter().any(|o| o.key == key));
        if !on {
            if mine && let Some(p) = private.as_mut() {
                p.owners.retain(|o| o.key != key);
                if p.owners.is_empty() {
                    privacy_end(private.take().unwrap(), "viewer", releasing, tx_in, approvals);
                } else {
                    logln!("privacy mode: one who turned it on turned it off; it stays on for the others who did");
                }
            }
            v.privacy_say = Some(privacy_say(&K::Off));
        } else if mine {
            v.privacy_say = Some(privacy_say(if private.as_ref().is_some_and(|p| p.held) { &K::On } else { &K::Off }));
        } else if let Some(why) = crate::privacy::why_not(v.rights)
            .or_else(|| crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed).then_some("other"))
            .or_else(|| (control != Some(v.person)).then_some("control"))
        {
            logln!("privacy mode refused: {}", crate::privacy::words(why));
            v.privacy_say = Some(privacy_refused(why));
        } else if releasing.is_some() || tx_in.is_none() {
            v.privacy_say = Some(privacy_refused("input"));
        } else if let Some(p) = private.as_mut() {
            // On already, for another who turned it on: theirs too now.
            logln!("privacy mode: {} turns it on too", v.short());
            p.owners.push(Owner { key, serial: v.serial, left: false, gone: None });
            if p.held {
                v.privacy_say = Some(privacy_say(&K::On));
            }
        } else {
            let who = v.short();
            logln!("{who} turns on privacy mode");
            let p = crate::privacy::begin(&who);
            if let Some(tx) = tx_in {
                let _ = tx.send(InputEvent::Privacy(true));
            }
            *private = Some(Private { p, owners: vec![Owner { key, serial: v.serial, left: false, gone: None }], held: false, uncovered: None, showing: false });
        }
    }
    // What the input thread said, to each owner here.
    for held in crate::privacy::take() {
        use crate::privacy::Held;
        let Some(p) = private.as_mut() else { continue };
        let owners: Vec<u64> = p.owners.iter().map(|o| o.serial).collect();
        let tell = |viewers: &mut [Viewer], say: &str| {
            for v in viewers.iter_mut().filter(|v| owners.contains(&v.serial)) {
                v.privacy_say = Some(say.to_owned());
            }
        };
        match held {
            Held::On => {
                if !p.held {
                    p.held = true;
                    crate::privacy::tell_server(crate::privacy::Told { on: true, by: p.p.who.clone(), how: "viewer" });
                    tell(viewers, &privacy_say(&K::On));
                }
            }
            Held::Refused(why) if !p.held => {
                logln!("privacy mode: the keyboard and mouse couldn't be held ({why})");
                let p = private.take().unwrap();
                crate::privacy::finish(p.p, false, "refused");
                tell(viewers, &privacy_refused("input"));
            }
            Held::TakenBack => {
                let p = private.take().unwrap();
                for o in &p.owners {
                    if !viewers.iter().any(|v| v.serial == o.serial) {
                        // Away: told as they come back.
                        away.push((o.key.clone(), Instant::now(), true));
                    }
                }
                privacy_end(p, "computer", releasing, None, approvals);
                tell(viewers, &privacy_say(&K::EndedThere));
            }
            // The input thread ended (the capture started again): held on
            // the next one, sent as it's made (put_screen); with none, it
            // can't be held, so it ends, locked.
            Held::Ended => {
                if tx_in.is_none() {
                    let p = private.take().unwrap();
                    privacy_end(p, "ended", releasing, None, approvals);
                    tell(viewers, &privacy_refused("input"));
                } else if let Some(tx) = tx_in {
                    let _ = tx.send(InputEvent::Privacy(true));
                }
            }
            Held::Off | Held::Refused(_) => {}
        }
    }
    // Its owners: here (a new connection of one told it's on), gone on
    // purpose (let go at once), or dropped (let go once they've had Lock
    // on Disconnect's wait to come back). The last one gone ends it,
    // locked.
    if let Some(p) = private.as_mut() {
        let now = Instant::now();
        let held = p.held;
        let mut how = None;
        let mut reconnected = false;
        p.owners.retain_mut(|o| match viewers.iter_mut().find(|v| v.key() == o.key) {
            Some(v) => {
                o.gone = None;
                o.left = v.disconnected;
                if v.serial != o.serial {
                    o.serial = v.serial;
                    v.privacy_say = Some(privacy_say(if held { &K::On } else { &K::Off }));
                    reconnected = true;
                }
                true
            }
            None if o.left => {
                how = Some("left");
                false
            }
            None => {
                let since = *o.gone.get_or_insert(now);
                if now.duration_since(since) >= crate::lock_leave::DROP_WAIT {
                    how = Some("dropped");
                    away.push((o.key.clone(), now, false));
                    false
                } else {
                    true
                }
            }
        });
        if reconnected {
            p.showing = false;
        }
        if p.owners.is_empty() {
            let how = how.unwrap_or("left");
            // Ended while they were away: "K e" as they come back.
            for a in away.iter_mut() {
                a.2 = true;
            }
            privacy_end(private.take().unwrap(), how, releasing, None, approvals);
        }
    }
    // Ended (or theirs no more, on for others) while they were away: said
    // once as they come back.
    away.retain(|(_, at, _)| at.elapsed() < AWAY_KEPT);
    for v in viewers.iter_mut() {
        if let Some(i) = away.iter().position(|(key, _, _)| *key == v.key()) {
            let (_, _, ended) = away.remove(i);
            if !private.as_ref().is_some_and(|p| p.owners.iter().any(|o| o.key == v.key())) {
                v.privacy_say = Some(privacy_say(if ended { &K::EndedAway } else { &K::Off }));
            }
        }
    }
    // The page over the screen, or Windows showing something it can't cover.
    if let Some(p) = private.as_mut()
        && p.held
    {
        if crate::stage::covering() == Some(false) {
            p.uncovered.get_or_insert_with(Instant::now);
        } else {
            p.uncovered = None;
        }
        // Said once it's lasted a moment (a desktop switch's own gap isn't).
        let showing = p.uncovered.is_some_and(|t| t.elapsed() > Duration::from_millis(800));
        if showing != p.showing {
            p.showing = showing;
            for v in viewers.iter_mut().filter(|v| p.owners.iter().any(|o| o.serial == v.serial)) {
                v.privacy_say = Some(privacy_say(&K::Showing(showing)));
            }
        }
    }
}

/// How often the files on their way are looked at again (the tray's
/// Stops, and telling whoever's at the computer when they start).
const FILES_EVERY: Duration = Duration::from_millis(500);
/// How long no file has to be on its way before the next one is told of
/// again: a folder sent a file at a time is told of once.
const FILES_QUIET_FOR: Duration = Duration::from_secs(10);

/// Files on their way: in the status (each with its Stop in the tray's
/// menu), and told to whoever's at the computer as they start (with a Stop
/// on Linux, and how to stop them in a help session's window).
#[derive(Default)]
struct FileNotices {
    told: bool,
    quiet_since: Option<Instant>,
    looked: Option<Instant>,
}

impl FileNotices {
    fn follow(&mut self, status: &Mutex<settings::Status>, approvals: Option<&approve::Approvals>, terminal: bool) {
        let now = Instant::now();
        if self.looked.is_some_and(|at| now.duration_since(at) < FILES_EVERY) {
            return;
        }
        self.looked = Some(now);
        let going = crate::files::on_its_way();
        let labels: Vec<(u32, String)> = going.iter().map(|g| (g.key, g.stop_label())).collect();
        // Ones that started and ended between two looks count too (most
        // documents on a home network): the person is told of every file.
        let mut told_of = crate::files::started();
        told_of.retain(|s| !going.iter().any(|g| g.key == s.key));
        told_of.extend(going.iter().cloned());
        let who = {
            let mut s = status.lock().unwrap();
            if s.files != labels {
                s.files = labels;
            }
            s.viewer.clone()
        };
        if told_of.is_empty() {
            if self.told && now.duration_since(*self.quiet_since.get_or_insert(now)) >= FILES_QUIET_FOR {
                self.told = false;
                self.quiet_since = None;
            }
            return;
        }
        self.quiet_since = None;
        if self.told {
            return;
        }
        self.told = true;
        let line = crate::files::telling(who.as_deref().unwrap_or("Someone"), &told_of);
        logln!("told the computer: {line}");
        if let Some(a) = approvals {
            a.files(line.clone(), told_of.len() > 1);
        }
        if terminal {
            println!("{line} To stop {}, type /stop and press Enter.", if told_of.len() > 1 { "them" } else { "it" });
        }
    }
}

/// How often the loop looks round when nothing rings: viewers joining,
/// the clipboard, files going out.
const LOOK_ROUND: Duration = Duration::from_millis(5);

/// Set when an H.265 encoder that probed fine wouldn't open for a real
/// picture: no viewer is sent H.265 after that.
static HEVC_BROKEN: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The codec to send [codec_pref]'s viewer: H.265 when it doesn't prefer
/// H.264, this computer encodes it, and the viewer's offer has it; else H.264.
fn pick_codec(pref: &str, offered: &[Codec]) -> VideoCodec {
    let wants = pref != "h264";
    if wants
        && offered.contains(&Codec::H265)
        && !HEVC_BROKEN.load(std::sync::atomic::Ordering::Relaxed)
        && crate::encode::hevc_available()
    {
        VideoCodec::H265
    } else {
        VideoCodec::H264
    }
}

/// The highest bitrate a high frame rate raises it to.
const MAX_BITRATE: i64 = 50_000_000;

/// Starts the encoder thread, which lives as long as the agent.
fn spawn_encoder() -> Result<(Arc<Encoding>, Receiver<Encoded>)> {
    let encoding = Arc::new(Encoding::default());
    let jobs = encoding.clone();
    let (out, encoded) = channel();
    std::thread::Builder::new()
        .name("encoder".into())
        .spawn(move || {
            boost::picture_thread();
            DYNAMIC_BITRATE.store(false, std::sync::atomic::Ordering::Relaxed);
            // The encoder, the size it's for, how it's set, and the device of
            // the frames left on the graphics card it takes (0: from memory).
            let mut encoder: Option<(Encoder, u32, u32, Quality, usize)> = None;
            let mut pts = 0i64;
            // Since when only memory frames have come while the encoder took
            // them on the card (see below).
            #[cfg(windows)]
            let mut memory_since: Option<Instant> = None;
            loop {
                let job = jobs.take();
                #[cfg_attr(not(windows), allow(unused_mut))]
                let mut frame = job.frame.clone();
                let mut keyframe = job.keyframe;
                // A new rate or bitrate needs an encoder of its own, but a
                // small change (the viewer settling) isn't worth a keyframe.
                let q = Quality {
                    rate: job.rate,
                    bitrate: job.bitrate,
                    max_out: job.max_out,
                    game: job.game,
                    codec: job.codec,
                    sends: 0,
                };
                let buffered = if q.game { 1 } else { 2 };
                #[cfg_attr(not(windows), allow(unused_variables))]
                let unscaled = crate::encode::fit(frame.width, frame.height, q.max_out) == (frame.width, frame.height);
                // Windows: a frame left on the graphics card goes to NVIDIA's
                // encoder as it is, at the screen's own size and while the
                // GPU path is well; otherwise it's read back, and the capture
                // goes back to frames in memory.
                #[cfg(windows)]
                let mut texture = frame.win_gpu.clone();
                #[cfg(windows)]
                if let Some(t) = texture.clone()
                    && (!unscaled || !crate::win::capture::gpu_path_on())
                {
                    crate::win::capture::GPU_FRAMES.store(false, std::sync::atomic::Ordering::Relaxed);
                    texture = None;
                    match t.to_frame(frame.width, frame.height, frame.captured) {
                        Ok(read) => frame = Arc::new(read),
                        Err(e) => {
                            logln!("couldn't read a frame back from the graphics card: {e:#}");
                            continue;
                        }
                    }
                }
                // A frame in memory while the encoder takes them on the card
                // (a stray one): let go, rather than starting the encoder
                // over twice; the card's come next. Not when memory is all
                // there will be (every monitor at once, a turned monitor):
                // after a moment of only those, the encoder goes to memory.
                #[cfg(windows)]
                if texture.is_none()
                    && frame.gpu.is_none()
                    && crate::win::capture::GPU_FRAMES.load(std::sync::atomic::Ordering::Relaxed)
                    && crate::win::capture::GPU_SINGLE.load(std::sync::atomic::Ordering::Relaxed)
                    && encoder.as_ref().is_some_and(|(_, _, _, _, k)| *k != 0)
                {
                    if memory_since.get_or_insert_with(Instant::now).elapsed() < Duration::from_millis(300) {
                        continue;
                    }
                    crate::win::capture::GPU_FRAMES.store(false, std::sync::atomic::Ordering::Relaxed);
                }
                #[cfg(windows)]
                if texture.is_some() || frame.gpu.is_some() {
                    memory_since = None;
                }
                #[cfg(windows)]
                let mut key = texture.as_ref().map_or(0, |t| t.device_key());
                #[cfg(not(windows))]
                let key = 0usize;
                // Only the bitrate: changed in place where the encoder can.
                if let Some((enc, w, h, was, k)) = encoder.as_mut()
                    && (*w, *h) == (frame.width, frame.height)
                    && *k == key
                    && q.bitrate != was.bitrate
                    && (Quality { bitrate: was.bitrate, ..q }) == *was
                    && enc.set_bitrate(q.bitrate, q.rate, buffered)
                {
                    *was = q;
                }
                let mut failed = false;
                while encoder.as_ref().is_none_or(|(_, w, h, was, k)| {
                    (*w, *h) != (frame.width, frame.height)
                        || *k != key
                        || q.rate.abs_diff(was.rate) * 5 > was.rate
                        || q.bitrate.abs_diff(was.bitrate) * 8 > was.bitrate.unsigned_abs()
                        || q.max_out != was.max_out
                        || q.game != was.game
                        || q.codec != was.codec
                }) {
                    let f = &*frame;
                    logln!(
                        "encoding {}x{} at {} fps, {} kbit/s{}{}{}",
                        f.width,
                        f.height,
                        q.rate,
                        q.bitrate / 1000,
                        if q.max_out == MAX_OUTPUT {
                            String::new()
                        } else {
                            format!(", within {}x{}", q.max_out.0, q.max_out.1)
                        },
                        if q.game { ", for games" } else { "" },
                        if key != 0 { ", on the graphics card" } else { "" }
                    );
                    keyframe = true;
                    #[cfg(windows)]
                    if let Some(t) = texture.clone() {
                        let profile = if q.codec == VideoCodec::H265 { "main" } else { "high" };
                        match Encoder::for_textures(&t.device, f.width, f.height, q.rate as i32, q.bitrate, profile, buffered, q.codec) {
                            Ok(e) => {
                                logln!("encoder: {} (frames on the graphics card)", e.name());
                                crate::encode::note_used(e.name());
                                DYNAMIC_BITRATE.store(e.changes_bitrate_in_place(), std::sync::atomic::Ordering::Relaxed);
                                encoder = Some((e, f.width, f.height, q, key));
                            }
                            // Gone wrong: memory frames for the rest of the
                            // run, starting with this one.
                            Err(e) => {
                                logln!("no encoder for frames on the graphics card ({e:#}): frames go through memory from now");
                                crate::win::capture::GPU_BROKEN.store(true, std::sync::atomic::Ordering::Relaxed);
                                crate::win::capture::GPU_FRAMES.store(false, std::sync::atomic::Ordering::Relaxed);
                                texture = None;
                                key = 0;
                                match t.to_frame(f.width, f.height, f.captured) {
                                    Ok(read) => frame = Arc::new(read),
                                    Err(_) => {
                                        failed = true;
                                        break;
                                    }
                                }
                            }
                        }
                        continue;
                    }
                    match Encoder::fitting_codec(f.width, f.height, q.rate as i32, q.bitrate, q.max_out, buffered, q.codec) {
                        Ok(e) => {
                            logln!("encoder: {}", e.name());
                            crate::encode::note_used(e.name());
                            DYNAMIC_BITRATE.store(e.changes_bitrate_in_place(), std::sync::atomic::Ordering::Relaxed);
                            // NVIDIA's at the screen's own size: the next
                            // frames can stay on the graphics card.
                            #[cfg(windows)]
                            crate::win::capture::GPU_FRAMES.store(
                                e.name().contains("nvenc") && unscaled && crate::win::capture::gpu_path_on(),
                                std::sync::atomic::Ordering::Relaxed,
                            );
                            encoder = Some((e, f.width, f.height, q, 0));
                        }
                        Err(e) => {
                            logln!("no {} encoder for {}x{}: {e:#}", q.codec.label(), f.width, f.height);
                            // H.265 that won't open is given up for this run:
                            // viewers go on H.264.
                            if q.codec == VideoCodec::H265 {
                                HEVC_BROKEN.store(true, std::sync::atomic::Ordering::Relaxed);
                            }
                            failed = true;
                            break;
                        }
                    }
                }
                if failed {
                    continue;
                }
                // NVIDIA's from memory at the screen's own size: the next
                // frames can stay on the graphics card (said each frame, so
                // a stray one read back doesn't leave it off for good).
                #[cfg(windows)]
                if let Some((enc, _, _, _, 0)) = encoder.as_ref() {
                    crate::win::capture::GPU_FRAMES.store(
                        enc.name().contains("nvenc") && unscaled && crate::win::capture::gpu_path_on(),
                        std::sync::atomic::Ordering::Relaxed,
                    );
                }
                let f = &*frame;
                let (enc, _, _, _, _) = encoder.as_mut().unwrap();
                let start = Instant::now();
                #[cfg(windows)]
                let on_card = texture.as_ref().filter(|_| enc.takes_textures());
                #[cfg(not(windows))]
                let on_card: Option<&()> = None;
                let result = match (&f.gpu, on_card) {
                    #[cfg(windows)]
                    (_, Some(t)) => enc.encode_texture(&t.device, &t.texture.0, pts, keyframe),
                    #[cfg(not(windows))]
                    (_, Some(_)) => unreachable!(),
                    (Some(placed), None) => enc.encode_placed(placed, (f.width, f.height), pts, keyframe),
                    (None, None) => enc.encode_bgra_strided(&f.data, f.stride, pts, keyframe),
                };
                // Gone wrong on the graphics card: memory frames from now.
                #[cfg(windows)]
                if on_card.is_some()
                    && let Err(e) = &result
                {
                    logln!("encoding on the graphics card failed ({e:#}): frames go through memory from now");
                    crate::win::capture::GPU_BROKEN.store(true, std::sync::atomic::Ordering::Relaxed);
                    crate::win::capture::GPU_FRAMES.store(false, std::sync::atomic::Ordering::Relaxed);
                }
                pts += 1;
                let out_frame = match result {
                    Ok(o) => Encoded {
                        // Without the filler a constant bitrate pads with
                        // (see without_filler): it shows nothing.
                        data: periscope_stream::record::without_filler(o.packets.concat(), enc.codec() == VideoCodec::H265),
                        captured: f.captured,
                        submitted: job.submitted,
                        finished: Instant::now(),
                        width: enc.output_size().0,
                        height: enc.output_size().1,
                        keyframe,
                        took: start.elapsed(),
                        codec: enc.codec(),
                    },
                    Err(e) => {
                        if let Some(skipped) = crate::logs::now_and_then("encode failed", Duration::from_secs(10)) {
                            logln!("encode failed: {e:#}{}", crate::logs::more(skipped));
                        }
                        continue;
                    }
                };
                if out.send(out_frame).is_err() {
                    return;
                }
                ring();
            }
        })?;
    Ok((encoding, encoded))
}

/// What the agent did in the last second, for its log.
struct Tally {
    since: Instant,
    frames: u32,
    /// The frame rate aimed at.
    rate: u32,
    /// Pointer and key events from the viewer, handed to the desktop.
    input: u32,
    /// Sound packets sent.
    sound: u32,
    /// Pointer images sent (a new shape, or an animated one's next frame).
    shapes: u32,
    keyframes: u32,
    bytes: usize,
    encode: Duration,
    /// Each frame sent's time from capture to the encoder, in it (waiting
    /// included), and from there onto the network.
    stages: Vec<[Duration; 3]>,
    /// The largest frame sent (a keyframe, mostly), in bytes.
    largest: usize,
    /// Times round the loop.
    turns: u32,
}

/// The middle and the 99th percentile of [d], in milliseconds.
fn spread(mut d: Vec<Duration>) -> (f64, f64) {
    if d.is_empty() {
        return (0.0, 0.0);
    }
    d.sort_unstable();
    let ms = |x: Duration| x.as_secs_f64() * 1e3;
    (ms(d[d.len() / 2]), ms(d[(d.len() * 99 / 100).min(d.len() - 1)]))
}

impl Default for Tally {
    fn default() -> Self {
        Self {
            since: Instant::now(),
            frames: 0,
            rate: 0,
            input: 0,
            sound: 0,
            shapes: 0,
            keyframes: 0,
            bytes: 0,
            encode: Duration::ZERO,
            stages: Vec::new(),
            largest: 0,
            turns: 0,
        }
    }
}

/// Taking the screen (or the test picture), with its input: the desktop
/// asks once the first time, and remembers the answer.
fn take_screen(pattern: Option<u32>) -> Result<capture::Capture> {
    match pattern {
        Some(fps) => capture::pattern(fps),
        None => capture::start_remote(),
    }
}

/// A screen just taken (see crate::taking), in place of the one before: a
/// virtual display made for the viewer stays, and the viewer watching gets
/// the monitors as they are now and a whole picture.
fn put_screen(
    c: capture::Capture,
    slot: &mut Option<capture::Capture>,
    input: &mut Option<tokio::sync::mpsc::UnboundedSender<InputEvent>>,
    source: &mut Source,
    view: &mut View,
    viewers: &mut [Viewer],
) {
    // Why the one before ended is about it, not this one.
    let _ = capture::take_ended();
    if let Some(old) = slot.as_ref()
        && let Some(d) = old.virtual_display.lock().unwrap().take()
    {
        *c.virtual_display.lock().unwrap() = Some(d);
    }
    if !matches!(*view, View::One(i) if i < c.screen_count()) {
        *view = View::All;
    }
    *c.view.lock().unwrap() = *view;
    *input = c.input.clone();
    *slot = Some(c);
    *source = Source::default();
    for v in viewers {
        v.monitors_sent = false;
        v.follow_sent = None;
        v.keyframe = true;
    }
}

/// The screen taken again under the one watching: how many times in a row
/// it has ended or couldn't be taken, and why the last time, so a capture
/// that can't go on is said to the viewer rather than shown black or still.
#[derive(Default)]
struct Retakes {
    /// Ends and failed tries since the screen last stayed up a while.
    tries: u32,
    /// When the screen was last taken.
    taken_at: Option<Instant>,
    why: Option<String>,
}

impl Retakes {
    /// Tries before the viewer is told.
    const MOST: u32 = 3;
    /// Up this long, it counts as having worked.
    const STAYED: Duration = Duration::from_secs(30);

    fn taken(&mut self) {
        self.taken_at = Some(Instant::now());
    }

    /// The capture ended, [said] why (and whether taking it again can't
    /// help): Some(why) when the viewer should be told now.
    fn ended(&mut self, said: Option<(String, bool)>) -> Option<String> {
        if self.taken_at.is_some_and(|t| t.elapsed() > Self::STAYED) {
            self.tries = 0;
        }
        let last = said.as_ref().is_some_and(|(_, last)| *last);
        if let Some((why, _)) = said {
            self.why = Some(why);
        }
        self.tries += 1;
        (last || self.tries > Self::MOST).then(|| self.why_now())
    }

    /// Taking it again failed for [why]: Some(why) when the viewer should
    /// be told now.
    fn failed(&mut self, why: String) -> Option<String> {
        self.why = Some(why);
        self.tries += 1;
        (self.tries > Self::MOST).then(|| self.why_now())
    }

    fn why_now(&mut self) -> String {
        self.tries = 0;
        self.why.take().unwrap_or_else(|| "the screen kept stopping".to_owned())
    }
}

/// Those on can't be shown the screen any more: told why ("couldn't share
/// its screen"), as one being let in is, and let go.
fn end_for_screen(viewers: &mut Vec<Viewer>, farewells: &mut Vec<Farewell>, status: &Mutex<settings::Status>, why: &str) {
    if viewers.is_empty() {
        return;
    }
    logln!("the screen can't be shown: {why}");
    for v in viewers.drain(..) {
        farewells.push(Farewell::new(v.peer, v.channel, input::no_screen_message(why)));
    }
    set_people(status, &[], None);
}

/// The viewer let in while the screen is being taken: its connection
/// looked after (what it says kept for when it's in), or let go if it drops.
fn step_waiting(waiting: &mut Option<Joining>) {
    let Some(w) = waiting.as_mut() else { return };
    match w.viewer.peer.run_until(Instant::now()) {
        Ok(events) => w.viewer.leftover.extend(events),
        Err(e) => {
            logln!("viewer dropped while the screen was being taken: {e:#}");
            *waiting = None;
        }
    }
}

/// A viewer waiting for the screen gives way to one let in after it: told
/// so, unless it's the same device trying again.
fn give_way(before: Joining, newer: &str, farewells: &mut Vec<Farewell>) {
    if before.viewer.fingerprint == newer {
        return;
    }
    logln!("the viewer waiting for the screen gives way");
    farewells.push(Farewell::new(before.viewer.peer, before.viewer.channel, input::ended_message("replaced")));
}

/// How long the screen is kept after the last viewer leaves: long enough
/// for a reconnect, short enough that the desktop stops saying it's being
/// shared, and krdp can have its one remote session, soon after.
const LET_GO_AFTER: Duration = Duration::from_secs(60);

/// Viewers getting in at once, at most: past it, the one waiting longest
/// gives way.
const MAX_JOINING: usize = 4;

fn stream(
    pattern: Option<u32>,
    arrivals: Receiver<Arrival>,
    bitrate: i64,
    sound: Option<Receiver<audio::Packet>>,
    clipboard: Option<clipboard::Clipboard>,
    me: String,
    approvals: Option<approve::Approvals>,
    mut about: input::About,
    status: Arc<Mutex<settings::Status>>,
    talk: Talk,
) -> Result<()> {
    use crate::together::{Out, Room, Seat};
    about.chat = true;
    // Sent, Seen and typing, both ways (see crate::chat).
    about.chat_live = true;
    about.game_mode = true;
    // Together: up to this many people at once (see crate::together).
    about.viewers = input::PEOPLE_MOST as u8;
    boost::picture_thread();
    // Finer timers and full speed while someone's here (see crate::boost).
    let mut boosted: Option<Boost> = None;
    // Viewers being let in, beside those on (see crate::joining): more
    // than one at a time, so another device connecting (or a browser
    // trying again) doesn't drop one that's halfway in.
    let mut joining: Vec<Joining> = Vec::new();
    // Viewers let go with a word, kept until it has got there.
    let mut farewells: Vec<Farewell> = Vec::new();
    let mut tally = Tally::default();
    // The screen, taken only while someone's watching (and a minute after).
    let mut slot: Option<capture::Capture> = None;
    let mut idle_since: Option<Instant> = None;
    let mut input: Option<tokio::sync::mpsc::UnboundedSender<InputEvent>> = None;
    // When the screen was last taken again under those on (see below).
    let mut retaken: Option<Instant> = None;
    // The screen being taken, beside the stream (see crate::taking), and
    // the viewer let in that waits for it.
    let mut taking: Option<crate::taking::Taking<capture::Capture>> = None;
    let mut waiting: Option<Joining> = None;
    // The screen taken again under those on, and how it's going: see
    // Retakes.
    let mut retakes = Retakes::default();
    let mut source = Source::default();
    let mut view = View::All;
    let start = Instant::now();
    // Nobody listens once this returns, whichever way it does.
    struct Quiet;
    impl Drop for Quiet {
        fn drop(&mut self) {
            LISTENING.store(false, std::sync::atomic::Ordering::Relaxed);
        }
    }
    let _quiet = Quiet;
    // Everyone on (Together), in the order they came; who's in control,
    // and who asked (see crate::together).
    let mut viewers: Vec<Viewer> = Vec::new();
    // This session recorded for the server, when it says to (see
    // crate::recording): from the first on until all have gone.
    let mut recorded: Option<crate::recording::Recording> = None;
    let mut room = Room::default();
    let mut next_person: u32 = 1;
    // The people list's count: each viewer is told it again when it goes
    // up; and who was active (the green dot) when it was last said.
    let mut people_rev: u64 = 1;
    // The monitor shown as the people list last said it.
    let mut shown_told: Option<u16> = None;
    let mut actives: Vec<(u32, bool)> = Vec::new();
    let mut last_control: Option<u32> = None;
    // The last keyframe made for a watcher that fell behind.
    let mut resynced: Option<Instant> = None;
    // Whose connection the encoder and the capture ring (see [BELL]): the
    // one the loop waits on.
    let mut belled: Option<u64> = None;
    // The person at the computer using their own mouse or keyboard.
    crate::physical::start();
    let mut physical = crate::physical::Watch::default();
    // Encoding runs on a thread of its own, so capturing, encoding and
    // sending overlap rather than take turns.
    let (encoding, encoded) = spawn_encoder()?;
    let mut last_sent: Option<Instant> = None;
    // The frame rate frames last went at, for when the next is due.
    let mut last_rate = MAX_RATE;
    // When those on were last noted as here (joining::seen_now).
    let mut noted = Instant::now();
    let mut notices = ConnectionNotices::default();
    let mut file_notices = FileNotices::default();
    crate::lock_leave::load();
    let mut lock_watch = crate::lock_leave::Watch::resumed();
    // The keyboard and mouse at the computer are blocked (see crate::block):
    // by whom, and for which connection.
    let mut blocking: Option<(String, u64)> = None;
    // Who's drawn on the layer (see crate::stage): what they drew goes
    // when they do, whichever way they leave.
    let mut drawn_by: Vec<String> = Vec::new();
    // Privacy Mode (see crate::privacy): put back first what one left on
    // when the agent last stopped, then whose it is now, if anyone's.
    crate::privacy::recover(false);
    let mut private: Option<Private> = None;
    // One ending, locking first on a thread of its own: the keyboard and
    // mouse are let go once it's done.
    let mut releasing: Option<std::sync::mpsc::Receiver<()>> = None;
    // Those whose Privacy Mode ended (or was theirs no more) while they
    // were away (see privacy_turn).
    let mut privacy_away: Vec<(String, Instant, bool)> = Vec::new();
    let seats = |viewers: &[Viewer]| -> Vec<Seat> { viewers.iter().map(|v| Seat { id: v.person, name: v.short(), rights: v.rights }).collect() };
    loop {
        crate::logs::viewers(joining.len() + viewers.len());
        // What someone drew goes when they do.
        drawn_by.retain(|k| {
            let here = viewers.iter().any(|v| v.key() == *k);
            if !here {
                drew_gone(Some(k.clone()));
            }
            here
        });
        // Someone at the computer being asked to let a viewer in (the tray
        // icon shows it), and told who connects and leaves.
        let asking = joining.iter().any(Joining::waiting_at_computer);
        status.lock().unwrap().asking = asking;
        // Lock on Disconnect: whether leaving locks the computer, for the
        // one it would lock for (whoever's in control first), and locked
        // once they've gone (see crate::lock_leave). Someone in control who
        // chose not to lock stands in: it doesn't lock under them.
        let locks_for = |v: &Viewer| crate::lock_leave::locks_for(v.rights, v.lock_on_leave);
        {
            let in_control = |v: &&Viewer| Some(v.person) == room.control;
            let locker = viewers.iter().filter(|v| locks_for(v)).min_by_key(|v| !in_control(v));
            let present = match locker {
                Some(v) => Some(crate::lock_leave::Present { who: &v.name, locks: true, left: v.disconnected, control: false }),
                None => viewers
                    .iter()
                    .find(in_control)
                    .map(|v| crate::lock_leave::Present { who: &v.name, locks: false, left: v.disconnected, control: true })
                    .or_else(|| viewers.first().map(|v| crate::lock_leave::Present { who: &v.name, locks: false, left: v.disconnected, control: false })),
            };
            if let Some((who, how)) = lock_watch.follow(present, Instant::now()) {
                crate::lock_leave::lock(who, how);
            }
        }
        let on: Vec<(String, bool)> = viewers.iter().map(|v| (v.name.clone(), locks_for(v))).collect();
        notices.follow(&on, approvals.as_ref());
        file_notices.follow(&status, approvals.as_ref(), talk.terminal);
        // Printouts (crate::print): to whoever's in control and asked for
        // them, if they may use files here; kept a while for one otherwise.
        if crate::print::any_waiting() {
            use crate::joining::rights::{CONTROL, FILES};
            let taker = viewers.iter_mut().find(|v| {
                Some(v.person) == room.control && v.rights & FILES != 0 && v.rights & CONTROL != 0 && v.files.as_ref().is_some_and(Files::wants_printing)
            });
            match taker {
                Some(v) => {
                    let by = v.name.clone();
                    if let Some(work) = v.files.as_mut() {
                        for job in crate::print::take(true, Instant::now()) {
                            work.push_print(job, by.clone());
                        }
                    }
                }
                None => {
                    crate::print::take(false, Instant::now());
                }
            }
        }
        for t in crate::print::told() {
            let (title, body) = t.words();
            logln!("told the computer: {body}");
            if let Some(a) = approvals.as_ref() {
                a.tell(title, body);
            }
        }
        // Allow Remote Printing changed: everyone's told afresh.
        if crate::print::CHANGED.swap(false, std::sync::atomic::Ordering::Relaxed) {
            for v in viewers.iter_mut() {
                v.about_sent = false;
            }
        }
        // The keyboard and mouse at the computer, as the platform says:
        // told to the viewer it's about, whoever's here, and the server.
        for said in crate::block::take() {
            use crate::block::Said;
            let mine = match &said {
                Said::State(input::InputBlock::On | input::InputBlock::Refused(_)) => viewers.iter().position(|v| v.blocked),
                _ => blocking.as_ref().and_then(|w| viewers.iter().position(|v| v.serial == w.1)),
            };
            let let_go;
            (blocking, let_go) = block_said(&said, blocking.take(), mine.and_then(|i| viewers.get_mut(i)), &status, approvals.as_ref());
            // Blocked for nobody who still wants it (the viewer that asked
            // went before it was done): let go at once.
            if let_go && let Some(tx) = &input {
                logln!("input was blocked for a viewer that's gone: unblocking");
                let _ = tx.send(InputEvent::BlockInput(false));
            }
        }
        // Blocked for a connection that's gone (dropped, or another in its
        // place): working again.
        if let Some((who, serial)) = blocking.clone()
            && viewers.iter().all(|v| v.serial != serial)
        {
            blocking = None;
            logln!("{who} isn't connected any more: input at the computer unblocked");
            if let Some(tx) = &input {
                let _ = tx.send(InputEvent::BlockInput(false));
            }
            // Not waited for: a capture that ended took its block with it.
            status.lock().unwrap().blocked = false;
            crate::block::tell_server(crate::block::Told { on: false, by: who.clone(), how: "left" });
            if let Some(a) = &approvals {
                a.tell("Keyboard and Mouse Work Again".into(), format!("{who} isn't connected any more, so this computer's keyboard and mouse work again."));
            }
        }
        privacy_turn(&mut private, &mut releasing, &mut privacy_away, &mut viewers, room.control, input.as_ref(), approvals.as_ref());
        // Its page over every monitor there is (see crate::stage).
        if private.is_some()
            && let Some(cap) = slot.as_ref()
        {
            crate::stage::set_monitors(stage_rects(cap));
        }
        LISTENING.store(viewers.iter().any(|v| !v.paused && v.sound_on && v.sound.is_some()), std::sync::atomic::Ordering::Relaxed);
        if noted.elapsed() > Duration::from_secs(1) {
            for v in viewers.iter().filter(|v| !v.left) {
                crate::joining::seen_now(&v.key(), &v.grant, v.rights, v.asked);
            }
            noted = Instant::now();
        }
        if let Ok(arrival) = arrivals.try_recv() {
            // Past the most at once, the one waiting longest goes. (The same
            // tab trying again gives way below, once its channel says which
            // tab it is: one browser's tabs share a certificate.)
            if joining.len() >= MAX_JOINING {
                let oldest = joining.remove(0);
                logln!("viewer joining gives way to a newer one ({})", oldest.trail());
            }
            joining.push(Joining::new(arrival.peer, arrival.fingerprint, me.clone(), arrival.vouched, arrival.session));
            match joining.len() {
                1 => logln!("viewer joining"),
                n => logln!("viewer joining ({n} joining now)"),
            }
        }
        // Each joining viewer has its turn; the first let in is taken.
        let mut admitted: Option<Joining> = None;
        {
            // Only a moment when someone's on, or more than one is joining;
            // the stream goes on.
            let wait = if !viewers.is_empty() || joining.len() > 1 { Duration::ZERO } else { Duration::from_millis(2) };
            // Who's on, for one that would come in beside them: whoever's
            // in control, or the first on.
            let on: Vec<&Viewer> = viewers.iter().filter(|v| !v.left).collect();
            let lead = on.iter().find(|v| Some(v.person) == room.control).or(on.first()).copied();
            let full = viewers.len() >= input::PEOPLE_MOST;
            let mut i = 0;
            while i < joining.len() {
                // Its own tab back on a new connection is nobody else.
                let jkey = joining[i].key();
                let same = on.iter().find(|v| v.key() == jkey).copied();
                let w = same.or(lead);
                let wkey = w.map(Viewer::key);
                let watching = w.zip(wkey.as_deref()).map(|(v, key)| crate::joining::Watching {
                    key,
                    fingerprint: &v.fingerprint,
                    who: &v.name,
                    full: full && same.is_none(),
                });
                match joining[i].step(wait, approvals.as_ref(), watching) {
                    Step::Waiting => i += 1,
                    Step::Gone => {
                        joining.remove(i);
                    }
                    Step::In => {
                        crate::logs::viewer_named(&joining[i].who());
                        admitted = Some(joining.remove(i));
                        break;
                    }
                }
            }
            // The same tab trying again has given up on its earlier try.
            if let Some(before) = earlier_try(&mut joining) {
                logln!("viewer trying again: its earlier try gives way ({})", before.trail());
            }
        }
        farewells.retain_mut(Farewell::step);
        step_waiting(&mut waiting);
        // Everyone let go at once (the screen can't be shown): nobody's
        // in control, and nobody's asked.
        macro_rules! end_all {
            ($why:expr) => {{
                end_for_screen(&mut viewers, &mut farewells, &status, $why);
                room = Room::default();
            }};
        }
        // The screen taken beside the stream: in place now, and the viewer
        // waiting for it let in; or why not, told to that viewer.
        let polled = taking.as_mut().map(crate::taking::Taking::poll);
        // Its time is up: the viewer waiting hears why. The take goes on
        // (one at a time), and the screen it may still bring is kept.
        if let Some(crate::taking::Polled::Late) = polled {
            let why = crate::taking::NOT_IN_TIME;
            logln!("couldn't take the screen: {why}");
            if waiting.is_none()
                && !viewers.is_empty()
                && let Some(why) = retakes.failed(why.to_owned())
            {
                end_all!(&why);
            }
            if let Some(gone) = waiting.take().map(|w| w.viewer) {
                farewells.push(Farewell::new(gone.peer, gone.channel, input::no_screen_message(why)));
            }
        }
        if let Some(crate::taking::Polled::Done(done)) = polled {
            taking = None;
            match done {
                Ok(c) => {
                    retakes.taken();
                    put_screen(c, &mut slot, &mut input, &mut source, &mut view, &mut viewers);
                    // Privacy Mode holds the new input thread's keyboard and mouse too.
                    if private.is_some()
                        && let Some(tx) = &input
                    {
                        let _ = tx.send(InputEvent::Privacy(true));
                    }
                    if let Some(w) = waiting.take() {
                        match &admitted {
                            None => admitted = Some(w),
                            Some(newer) => give_way(w, &newer.viewer.fingerprint, &mut farewells),
                        }
                    }
                }
                Err(e) => {
                    logln!("couldn't take the screen: {e:#}");
                    // Under those on: past a few tries, they're told why
                    // rather than left on a still picture.
                    if waiting.is_none()
                        && !viewers.is_empty()
                        && let Some(why) = retakes.failed(format!("{e:#}"))
                    {
                        end_all!(&why);
                    }
                    // Told why, so its page says so and stops, rather
                    // than a bare drop it would try again for a minute
                    // and a half (each try asking at the computer).
                    // Its connection is kept a few seconds for that: over
                    // a relay one sending may not get there, and its
                    // channel may not be open yet.
                    if let Some(gone) = waiting.take().map(|w| w.viewer) {
                        farewells.push(Farewell::new(gone.peer, gone.channel, input::no_screen_message(&format!("{e:#}"))));
                    }
                }
            }
        }
        if let Some(admitted) = admitted {
            // The screen, taken now if it isn't (or was taken over
            // since, by krdp say), with the permission given before: on a
            // thread of its own, the viewer waiting for it (stepped
            // meanwhile, as is everyone else).
            if slot.as_ref().is_none_or(|c| !c.alive()) {
                match taking.as_mut() {
                    None => {
                        logln!("taking the screen");
                        taking = Some(crate::taking::Taking::start(move || take_screen(pattern)));
                    }
                    // One still being taken (maybe past its time): this
                    // viewer waits for it, with its own time.
                    Some(t) => t.wait_again(),
                }
                if let Some(before) = waiting.replace(admitted) {
                    let newer = waiting.as_ref().map(|w| w.viewer.fingerprint.clone()).unwrap_or_default();
                    give_way(before, &newer, &mut farewells);
                }
                continue;
            }
            let who = admitted.who();
            let key = admitted.key();
            let with_control = admitted.with_control;
            let mut v = admitted.viewer;
            v.name = who.clone();
            let first = viewers.is_empty();
            if let Some(i) = viewers.iter().position(|o| o.key() == key) {
                // Its own tab back on a new connection (another network):
                // in its place, as the same person, said to nobody.
                let old = viewers.remove(i);
                logln!("the same viewer, on a new connection");
                v.person = old.person;
                viewers.insert(i, v);
            } else {
                v.person = next_person;
                next_person += 1;
                let id = v.person;
                viewers.push(v);
                let out = room.joined(&seats(&viewers), id, &key, with_control, Instant::now());
                deliver(&mut viewers, out);
            }
            people_rev += 1;
            set_people(&status, &viewers, room.control);
            let names: Vec<String> = viewers.iter().map(Viewer::short).collect();
            let fingerprints: Vec<String> = viewers.iter().map(|v| v.fingerprint.clone()).collect();
            let control = room.control;
            let v = viewers.iter_mut().find(|v| v.key() == key).expect("just let in");
            crate::joining::seen_now(&v.key(), &v.grant, v.rights, v.asked);
            // The conversation: the one before, if it's the same viewer back
            // or others are on; a new one otherwise.
            {
                let mut chat = talk.chat.lock().unwrap();
                chat.begin(&v.fingerprint, &who, !first);
                chat.present(&names);
            }
            if let Some(cap) = slot.as_ref() {
                // A virtual display kept for a viewer that dropped is
                // theirs, not anyone else's: it goes, unless they're on.
                {
                    let mut kept = cap.virtual_display.lock().unwrap();
                    if kept.as_ref().is_some_and(|d| !fingerprints.contains(&d.owner))
                        && let Some(old) = kept.take()
                    {
                        logln!("a different viewer: the virtual display goes");
                        std::thread::spawn(move || drop(old));
                    }
                }
                // The first on: what it asked to see, or every monitor (never
                // what the viewer before was looking at). Anyone after sees
                // what's shown, which is whoever's in control's to choose.
                v.keyframe = true;
                if first {
                    view = match v.show.take().flatten() {
                        Some(i) if usize::from(i) < cap.screen_count() => View::One(usize::from(i)),
                        _ => View::All,
                    };
                    *cap.view.lock().unwrap() = view;
                }
                // The virtual display it asked for while signing in (a kept
                // one of its own is reshaped to it). Only for someone in
                // control: it changes the desktop's own layout.
                let asked = v.virtual_asked.take();
                if control == Some(v.person)
                    && let Some(Some((width, height, scale))) = asked
                    && crate::joining::rights::may_change_displays(v.rights)
                {
                    let old = cap.virtual_display.lock().unwrap().take();
                    v.virtual_job = Some(virtual_job(old, (width, height, scale, v.max_rate.max(60)), cap.cursor.clone(), v.fingerprint.clone()));
                }
            }
        }
        if recorded.is_some() || crate::recording::on() {
            let names: Vec<String> = viewers.iter().map(|v| v.name.clone()).collect();
            crate::recording::follow(&mut recorded, &names, approvals.as_ref(), &status);
        }
        // Each viewer is told whether this session is recorded as it is
        // (not the setting: one that couldn't start isn't), and told again
        // as that changes (Record Sessions turned on partway, say).
        if about.recorded != Some(recorded.is_some()) {
            about.recorded = Some(recorded.is_some());
            for v in viewers.iter_mut() {
                v.about_sent = false;
            }
        }
        if viewers.is_empty() {
            // Told to end a session while nobody's on (between a drop and
            // its reconnect): nobody comes straight back, and the next
            // viewer isn't ended for it.
            if crate::server::DISCONNECT.swap(false, std::sync::atomic::Ordering::SeqCst) {
                logln!("the server ended this session");
                crate::joining::forget_all();
            }
            let _ = crate::server::take_end_for();
            *BELL.lock().unwrap() = None;
            belled = None;
            boosted = None;
            room = Room::default();
            crate::stage::pointers().set(Vec::new());
            // The chat card says they've gone (and goes a few seconds later).
            talk.chat.lock().unwrap().left();
            // Nobody to hear it, or paste it.
            while sound.as_ref().is_some_and(|s| s.try_recv().is_ok()) {}
            while clipboard.as_ref().is_some_and(|c| c.changes.try_recv().is_ok()) {}
            // Nobody watching: keep only the newest frame. A new viewer
            // starts on every monitor.
            view = View::All;
            let wait = Duration::from_millis(if joining.is_empty() && waiting.is_none() { 50 } else { 1 });
            match slot.as_ref() {
                Some(cap) => {
                    *cap.view.lock().unwrap() = view;
                    // Nobody looking at it: the monitor that was primary is again.
                    if let Some(d) = cap.virtual_display.lock().unwrap().as_mut() {
                        d.set_primary(false);
                    }
                    source.next(cap, view, wait, false);
                    // AGENT_LET_GO=seconds, for testing.
                    let after = std::env::var("AGENT_LET_GO").ok().and_then(|s| s.parse().ok()).map_or(LET_GO_AFTER, Duration::from_secs);
                    if idle_since.get_or_insert_with(Instant::now).elapsed() > after {
                        logln!("letting the screen go: nobody's watching");
                        status.lock().unwrap().screen = false;
                        talk.chat.lock().unwrap().end();
                        input = None;
                        slot = None;
                        source = Source::default();
                    }
                }
                None => std::thread::sleep(wait),
            }
            // Nobody is here, whether or not the screen is held: a viewer that
            // went while it wasn't (capture ended under it) must not leave
            // the computer "in use", which holds an update back forever.
            {
                let mut s = status.lock().unwrap();
                s.viewer = None;
                s.people.clear();
                s.recording = false;
            }
            crate::notes::set_viewing(false);
            continue;
        }
        idle_since = None;
        boosted.get_or_insert_with(Boost::new);
        tally.turns += 1;
        // The screen changed under those on (a game switching the
        // resolution, a monitor plugged in or out, the desktop's session
        // ended): taken again now, so the picture goes on instead of
        // stopping on the last frame with input going nowhere. Once a
        // second at most, and the old capture kept if it can't be.
        // Taken beside the stream (see crate::taking): the old capture is
        // kept until the new one is ready, and those on stepped meanwhile.
        if slot.as_ref().is_some_and(|c| !c.alive()) && taking.is_none() && retaken.is_none_or(|t| t.elapsed() > Duration::from_secs(1)) {
            retaken = Some(Instant::now());
            // Why it ended, when it said: one taking it again can't mend (a
            // picture the graphics card can't read), or one that keeps
            // ending, is told to those on instead of a black picture.
            if let Some(why) = retakes.ended(capture::take_ended()) {
                end_all!(&why);
                continue;
            }
            logln!("taking the screen again");
            taking = Some(crate::taking::Taking::start(move || take_screen(pattern)));
        }
        let Some(cap) = slot.as_ref() else {
            viewers.clear();
            room = Room::default();
            continue;
        };

        // Told by the server to end this session (an admin or the owner,
        // from the Sessions page), or by the person being helped closing
        // the window (help_link): everyone is let go like one who left.
        if crate::server::DISCONNECT.swap(false, std::sync::atomic::Ordering::SeqCst) {
            let here = crate::help_link::STOPPED_HERE.load(std::sync::atomic::Ordering::SeqCst);
            logln!("{}", if here { "stopped at the computer" } else { "the server ended this session" });
            crate::joining::forget_all();
            // Ended on purpose: Lock on Disconnect locks at once.
            crate::lock_leave::ended_by_server();
            // Told, so they don't connect again by themselves and undo it.
            for old in viewers.iter_mut() {
                if let Some(id) = old.channel
                    && let Some(mut ch) = old.peer.rtc.channel(id)
                    && ch.write(false, input::ended_message(if here { "stopped" } else { "ended" }).as_bytes()).is_ok()
                {
                    let _ = old.peer.run_until(Instant::now() + Duration::from_millis(50));
                }
            }
            viewers.clear();
            room = Room::default();
            set_people(&status, &viewers, None);
            continue;
        }
        // One person's session ended from the server (Sessions): them alone.
        for name in crate::server::take_end_for() {
            for v in viewers.iter_mut().filter(|v| v.name == name) {
                logln!("the server ended one person's session");
                crate::joining::forget(&v.key());
                v.tell(input::ended_message("ended"));
                v.flush();
                v.gone = Some("ended");
            }
        }

        // The connection waited on (whoever's in control, or the first on),
        // which the encoder and the capture ring; the others are looked
        // after without waiting, each turn.
        let lead = viewers.iter().position(|v| Some(v.person) == room.control).unwrap_or(0);
        if belled != Some(viewers[lead].serial) {
            belled = Some(viewers[lead].serial);
            *BELL.lock().unwrap() = viewers[lead].peer.waker().map_err(|e| logln!("no waker for the viewer: {e:#}")).ok();
        }
        // Back as soon as anything arrives or rings (a frame captured or
        // encoded, sound), and otherwise when the next frame's due or it's
        // time to look round.
        let now = Instant::now();
        let mut until = now + LOOK_ROUND;
        if viewers[lead].connected
            && let Some(at) = last_sent
        {
            let due = at + Duration::from_secs_f64(0.9 / f64::from(last_rate.max(1)));
            if due > now {
                until = until.min(due);
            }
        }
        // What each person asked of the others (control), said to them
        // ("G"), and passed on to the rest (drawing, chat).
        let mut asks: Vec<(u32, periscope_stream::wire::Together)> = Vec::new();
        let mut said: Vec<Out> = Vec::new();
        let mut echo: Vec<(u32, String)> = Vec::new();
        let holding = crate::physical::holding();
        let shown_before = view;
        for vi in 0..viewers.len() {
            let in_control = Some(viewers[vi].person) == room.control;
            let v = &mut viewers[vi];
            if v.gone.is_some() {
                continue;
            }
            let events = match v.peer.step(if vi == lead { until } else { Instant::now() }) {
                Ok(e) if v.leftover.is_empty() => e,
                Ok(e) => std::mem::take(&mut v.leftover).into_iter().chain(e).collect(),
                Err(e) => {
                    logln!("viewer dropped: {e:#}");
                    v.gone = Some("dropped");
                    continue;
                }
            };
            // Nothing from it for a long while: it went without saying so, and
            // the computer must not stay "in use" (and held back from an update)
            // by one that isn't there.
            if v.connected && viewer_silent(v.peer.silent_for()) {
                logln!("viewer silent for {} s: letting it go", v.peer.silent_for().as_secs());
                v.gone = Some("dropped");
                continue;
            }
            let mut gone = false;
            for e in events {
                // Not the reports that come several times a second (the
                // network's numbers are in the per-second line already).
                if crate::diagnostics::on()
                    && !matches!(
                        e,
                        Event::ChannelData(_)
                            | Event::MediaEgressStats(_)
                            | Event::MediaIngressStats(_)
                            | Event::PeerStats(_)
                            | Event::ChannelBufferedAmountLow(_)
                            | Event::EgressBitrateEstimate(_)
                    )
                {
                    logln!("viewer event {e:?}");
                }
                match e {
                    Event::MediaAdded(m) if m.kind == MediaKind::Video => v.mid = Some(m.mid),
                    Event::MediaAdded(m) if m.kind == MediaKind::Audio => v.sound = Some(m.mid),
                    Event::Connected => {
                        logln!("viewer connected");
                        v.connected = true;
                        v.keyframe = true;
                    }
                    // The viewer's reports: what the network carries.
                    Event::MediaEgressStats(s) if Some(s.mid) == v.mid => {
                        let before = v.adapt.bitrate(wanted(bitrate, v.aim));
                        let report = adapt::Report { bytes: s.bytes, packets: s.packets, nacks: s.nacks, rtt: s.rtt, loss: s.loss };
                        // Through the relay's WebSocket, round trips wobble: more
                        // of it is let pass before the picture gives.
                        v.adapt.set_tunneled(v.peer.tunneled());
                        if v.adapt.report(report, Instant::now(), wanted(bitrate, v.aim)) {
                            let after = v.adapt.bitrate(wanted(bitrate, v.aim));
                            logln!(
                                "network{}: {} kbit/s, was {} (loss {:.0}%, round trip {} ms)",
                                if viewers_len_label(in_control) { "" } else { " to one watching" },
                                after / 1000,
                                before / 1000,
                                s.loss.unwrap_or(0.0) * 100.0,
                                s.rtt.map_or(0, |d| d.as_millis())
                            );
                        }
                    }
                    Event::KeyframeRequest(_) => {
                        // At most two a second, however often it's asked.
                        v.keyframe_owed = true;
                    }
                    Event::ChannelOpen(id, label) if label == "files" => v.files_channel = Some(id),
                    Event::ChannelOpen(id, label) if label == "moves" => v.moves_channel = Some(id),
                    Event::ChannelOpen(id, label) if label == "forward" => v.forward_channel = Some(id),
                    // Port forwards: answered for everyone (with why not, for
                    // one who may not), whether in control or watching.
                    Event::ChannelData(d) if v.forward_channel.is_some() && Some(d.id) == v.forward_channel => {
                        let help = crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed);
                        let (name, rights) = (v.name.clone(), v.rights);
                        let work = v.forwards.get_or_insert_with(|| crate::forward::Forwards::new(name, rights, help));
                        if d.binary {
                            work.binary(&d.data);
                        } else if let Ok(text) = std::str::from_utf8(&d.data) {
                            work.text(text);
                        }
                    }
                    // Not for one shared this computer without files, nor
                    // one watching (files are whoever's in control's): its
                    // messages go unanswered, whatever its page says.
                    Event::ChannelData(d) if Some(d.id) == v.files_channel && (v.rights & crate::joining::rights::FILES == 0 || !in_control) => {}
                    Event::ChannelData(d) if Some(d.id) == v.files_channel => {
                        let work = v.files.get_or_insert_with(|| Files::start(clipboard.as_ref().map(|c| c.setter())));
                        if d.binary {
                            work.binary(&d.data);
                        } else if let Ok(text) = std::str::from_utf8(&d.data) {
                            work.text(text);
                        }
                    }
                    Event::ChannelOpen(id, _) => {
                        v.channel = Some(id);
                        v.told = None;
                        v.cursor_sent = 0;
                        v.place_sent = None;
                        v.monitors_sent = false;
                        v.follow_sent = None;
                    }
                    // Copied at the viewer: onto this computer's clipboard.
                    Event::ChannelData(d) if d.binary => {
                        if let Some(text) = input::parse_clipboard(&d.data) {
                            if v.rights & crate::joining::rights::CLIPBOARD == 0 {
                                logln!("clipboard from the viewer not taken: it isn't allowed the clipboard here");
                            } else if !in_control {
                                logln!("clipboard from the viewer not taken: it's watching");
                            } else if let Some(c) = &clipboard {
                                if crate::diagnostics::on() {
                                    logln!("clipboard from the viewer: {} characters, for this computer's", text.chars().count());
                                }
                                crate::session_report::clipboard(true, "text");
                                // Set before what comes next (a Ctrl+V right behind it).
                                c.set_now(Clip::Text(text));
                            } else {
                                logln!("clipboard from the viewer not taken: this computer's clipboard couldn't be reached at start");
                            }
                        }
                    }
                    Event::ChannelData(d) => {
                        let Ok(text) = std::str::from_utf8(&d.data) else { continue };
                        // Moves come on either channel, numbered: one overtaken
                        // by a newer is dropped (see wire::fresh_input).
                        let from_moves = Some(d.id) == v.moves_channel;
                        let mut last = v.move_seq;
                        let events: Vec<InputEvent> = text.lines().filter(|l| input::fresh_input(l, from_moves, &mut last)).filter_map(input::parse).collect();
                        v.move_seq = last;
                        // AGENT_TRACE_INPUT=1: each event and its channel, for testing.
                        if std::env::var_os("AGENT_TRACE_INPUT").is_some() {
                            for ev in &events {
                                logln!("input from {} ({}): {ev:?}", if from_moves { "moves" } else { "input" }, if in_control { "in control" } else { "watching" });
                            }
                        }
                        for ev in events {
                            if let InputEvent::ViewerStats(stats) = &ev {
                                // Each second: with detailed logging only.
                                if crate::diagnostics::on() {
                                    logln!("viewer says: {stats}");
                                }
                            } else if let InputEvent::MaxRate(rate) = ev {
                                if rate != v.max_rate {
                                    logln!("viewer takes up to {rate} fps");
                                }
                                v.max_rate = rate;
                            } else if let InputEvent::MaxBitrate(kbit) = ev {
                                let cap = (kbit > 0).then(|| i64::from(kbit) * 1000);
                                let full = wanted(bitrate, v.aim);
                                let before = v.adapt.bitrate(full);
                                if v.adapt.set_cap(cap, full) {
                                    logln!("network: {} kbit/s, was {} (the most the viewer's side takes)", v.adapt.bitrate(full) / 1000, before / 1000);
                                }
                            } else if let InputEvent::Sound(on) = ev {
                                v.sound_on = on;
                            } else if let InputEvent::DisplaySize { width, height } = ev {
                                v.display = Some((width, height));
                            } else if let InputEvent::Gamepad { pad, buttons, sticks, triggers } = ev {
                                if v.rights & crate::joining::rights::CONTROL != 0 && in_control {
                                    v.pads.update(pad, gamepad::State { buttons, sticks, triggers });
                                }
                            } else if let InputEvent::GamepadGone(pad) = ev {
                                v.pads.unplug(pad);
                            } else if let InputEvent::Draw(json) = ev {
                                // Drawing: watching only too (a guest, a View
                                // Only share): it's never input. By their name
                                // alone ("Jay", not "Jay (Chrome on Android)").
                                let who = v.short();
                                if draw_in(cap, view, &v.key(), &who, &json) {
                                    crate::session_report::drew(&who);
                                    if !drawn_by.contains(&v.key()) {
                                        drawn_by.push(v.key());
                                    }
                                    // Their color is the one they draw in.
                                    if let Some(c) = serde_json::from_str::<serde_json::Value>(&json).ok().and_then(|m| m["c"].as_str().map(str::to_owned))
                                        && c.len() == 7
                                        && c.starts_with('#')
                                        && v.color.as_deref() != Some(c.as_str())
                                    {
                                        v.color = Some(c);
                                        people_rev += 1;
                                    }
                                    // To everyone else to draw too, where the
                                    // picture doesn't have it (see About.draws_in_picture).
                                    if !crate::stage::in_picture() {
                                        echo.push((v.person, input::draw_message(&input::drawn_by(&json, &format!("p{}", v.person), &who))));
                                    }
                                }
                            } else if let InputEvent::Note { id, text } = ev {
                                // Leave a Note, straight on the agent: kept here,
                                // shown once nobody's viewing. Not a share
                                // link's guest's (as chat).
                                if !crate::joining::is_guest(&v.name) && crate::notes::possible() {
                                    crate::notes::left(&id, &v.short(), &text);
                                }
                            } else if let InputEvent::Chat { id, text } = ev {
                                // Answered by its id, new or sent again.
                                // A share link's guest has no chat: nothing it
                                // sends is taken, so nothing is said to be (its
                                // page showed a dropped message as sent).
                                let guest = crate::joining::is_guest(&v.name);
                                let new = talk.chat.lock().unwrap().from_person(&id, &text, &v.short(), guest);
                                if !guest {
                                    v.chat_acks.push(id.clone());
                                }
                                if let Some(m) = new {
                                    if talk.terminal {
                                        println!("\n{}: {}", m.from, m.text);
                                    }
                                    chat_arrived(&talk, approvals.as_ref());
                                    // One conversation for everyone: the
                                    // others see it, by who wrote it.
                                    let out = input::ChatMessage { id: format!("p{}-{}", v.person, m.id), from: m.from.clone(), text: m.text.clone(), at: m.at };
                                    echo.push((v.person, input::chat_message(&out)));
                                }
                            } else if let InputEvent::ChatAck(id) = ev {
                                // Sent: the viewer has the message from here.
                                if talk.chat.lock().unwrap().acked(&id) && talk.terminal {
                                    println!("Sent");
                                }
                            } else if let InputEvent::ChatSeen(id) = ev {
                                talk.chat.lock().unwrap().seen_by_viewer(&id);
                            } else if let InputEvent::ChatTyping(on) = ev {
                                talk.chat.lock().unwrap().their_typing(on, Instant::now());
                            } else if let InputEvent::CodecPref(pref) = ev {
                                if pref != v.codec_pref {
                                    logln!("the viewer prefers {pref}");
                                }
                                v.codec_pref = pref;
                            } else if let InputEvent::Recording(on) = ev {
                                // Whoever is at the computer is told, either way.
                                let who = v.name.clone();
                                logln!("{who} {} recording", if on { "started" } else { "stopped" });
                                status.lock().unwrap().recording = on;
                                if let Some(a) = &approvals {
                                    a.tell(
                                        if on { "Session Being Recorded".to_owned() } else { "Recording Stopped".to_owned() },
                                        if on { format!("{who} is recording what's on this screen.") } else { format!("{who} stopped recording.") },
                                    );
                                }
                            } else if let InputEvent::BlockInput(on) = ev {
                                use crate::joining::rights::{BLOCK, CONTROL};
                                let refused = if !on {
                                    None
                                } else if v.rights & BLOCK == 0 || v.rights & CONTROL == 0 {
                                    Some(crate::block::NOT_YOURS)
                                } else if !in_control {
                                    Some(crate::block::NOT_IN_CONTROL)
                                } else if !crate::block::possible() {
                                    Some(crate::block::NOT_HERE)
                                } else {
                                    None
                                };
                                match (refused, &input) {
                                    (Some(why), _) => {
                                        v.block_say = Some(input::input_block_message(&input::InputBlock::Refused(why.to_owned())));
                                    }
                                    // Done by the platform's input thread, which says how it went.
                                    (None, Some(tx)) => {
                                        logln!("the viewer asks to {} input at the computer", if on { "block" } else { "unblock" });
                                        v.blocked = on;
                                        let _ = tx.send(InputEvent::BlockInput(on));
                                    }
                                    (None, None) => {
                                        v.block_say = Some(input::input_block_message(&input::InputBlock::Refused(crate::block::NOT_HERE.to_owned())));
                                    }
                                }
                            } else if let InputEvent::Privacy(on) = ev {
                                // The stream loop's (privacy_turn), with whose it is.
                                v.privacy_ask = Some(on);
                                ring();
                            } else if let InputEvent::LockOnLeave(on) = ev {
                                // Only its owner or an admin, with control (it's
                                // only offered to them); said again in About.
                                if crate::lock_leave::may_change(v.rights) {
                                    let who = v.name.clone();
                                    logln!("{who} turned lock on disconnect {} for this session", if on { "on" } else { "off" });
                                    v.lock_on_leave = Some(on);
                                    v.about_sent = false;
                                    if let Some(a) = &approvals {
                                        a.tell(
                                            "Lock on Disconnect".to_owned(),
                                            if on { format!("This computer locks when {who} disconnects.") } else { format!("This computer won't lock when {who} disconnects.") },
                                        );
                                    }
                                } else {
                                    logln!("lock on disconnect asked by a viewer that may not change it");
                                }
                            } else if let InputEvent::GameMode(on) = ev {
                                if on != v.game {
                                    logln!("game mode {}", if on { "on" } else { "off" });
                                }
                                v.game = on;
                            } else if let InputEvent::Leaving(disconnect) = ev {
                                // Gone on purpose: not let back in without its
                                // door, and its virtual display isn't kept for it
                                // to come back to. Locked at once only for a
                                // Disconnect: a page closing may be a reload.
                                crate::joining::forget(&v.key());
                                v.left = true;
                                v.disconnected |= disconnect;
                                let mine = cap.virtual_display.lock().unwrap().as_ref().is_some_and(|d| d.owner == v.fingerprint);
                                if mine && let Some(old) = cap.virtual_display.lock().unwrap().take() {
                                    logln!("the viewer disconnected");
                                    std::thread::spawn(move || drop(old));
                                    if view == View::One(cap.monitors.len()) {
                                        view = View::All;
                                        *cap.view.lock().unwrap() = view;
                                    }
                                }
                            } else if let InputEvent::VirtualDisplay(_) = ev
                                && (!crate::joining::rights::may_change_displays(v.rights) || !in_control)
                            {
                                // Watching (a share link's guest, a View Only
                                // share, or someone else in control): the
                                // desktop's displays aren't theirs to add to or
                                // take away, whatever their page sends.
                                logln!("a virtual display was asked for by a viewer who's watching: ignored");
                            } else if let InputEvent::VirtualDisplay(asked) = ev {
                                // Made, reshaped or taken away beside the stream
                                // (kscreen-doctor and the desktop take a moment):
                                // the result's picked up below.
                                let old = cap.virtual_display.lock().unwrap().take();
                                match asked {
                                    Some((width, height, scale)) => {
                                        v.virtual_job = Some(virtual_job(old, (width, height, scale, v.max_rate.max(60)), cap.cursor.clone(), v.fingerprint.clone()));
                                    }
                                    None => {
                                        if let Some(old) = old {
                                            std::thread::spawn(move || drop(old));
                                        }
                                        let at = cap.monitors.len();
                                        if view == View::One(at) {
                                            view = View::All;
                                            *cap.view.lock().unwrap() = view;
                                        }
                                        v.virtual_say = Some("v".to_owned());
                                    }
                                }
                            } else if let InputEvent::Paused(paused) = ev {
                                logln!("viewer {}", if paused { "paused" } else { "back" });
                                v.paused = paused;
                                // Out of sight (an app sent to the back, a
                                // tab hidden): its pen lifted, so nothing
                                // stays pressed mid-stroke.
                                if paused && !v.pen.idle() {
                                    v.pen.lift(input.as_ref());
                                }
                                // Back: a whole picture to start from.
                                v.keyframe |= !paused;
                            } else if let InputEvent::ShowMonitor(n) = ev {
                                // What's shown is whoever's in control's to
                                // choose (nobody in control: anyone's).
                                if !in_control && room.control.is_some() {
                                    continue;
                                }
                                view = match n {
                                    Some(i) if usize::from(i) < cap.screen_count() => View::One(usize::from(i)),
                                    _ => View::All,
                                };
                                *cap.view.lock().unwrap() = view;
                                logln!(
                                    "showing {}",
                                    match view {
                                        View::All => "every monitor".to_owned(),
                                        View::One(i) if i == cap.monitors.len() => "the virtual display".to_owned(),
                                        View::One(i) => format!("monitor {}", i + 1),
                                    }
                                );
                            } else if let InputEvent::Point { x, y } = ev {
                                // Where they point (watching too): their named
                                // pointer, at the computer and for the others.
                                v.pointer = Some((x, y));
                                v.pointer_moved = true;
                                v.active_at = Some(Instant::now());
                            } else if let InputEvent::PointGone = ev {
                                v.pointer = None;
                                v.pointer_moved = true;
                            } else if let InputEvent::Together(t) = ev {
                                asks.push((v.person, t));
                            } else if v.rights & crate::joining::rights::CONTROL == 0 || !in_control {
                                // View only, or watching: what's typed or
                                // clicked goes nowhere. A viewer from before
                                // Together still moves its pointer: shown as
                                // where it points.
                                if let InputEvent::Move { x, y } = ev {
                                    v.pointer = Some((x, y));
                                    v.pointer_moved = true;
                                }
                            } else if holding && !crate::physical::passes(&ev, v.pen.touching()) {
                                // The person at the computer is using it: theirs
                                // for a moment (what's let go still goes).
                            } else if let Some(tx) = &input {
                                v.active_at = Some(Instant::now());
                                // A pen: as a pen where it can be, else the mouse.
                                if let InputEvent::Pen { x, y, flags, .. } = ev {
                                    // Out of sight, it was lifted: only
                                    // leaving still goes (no stroke started
                                    // from a viewer that can't see it).
                                    if v.paused && flags != 0 {
                                        continue;
                                    }
                                    if flags != 0 {
                                        v.pointer = Some((x, y));
                                        v.pointer_moved = true;
                                    }
                                    tally.input += 1;
                                    v.pen.take(ev, &cap.monitors, cap.virtual_monitor().as_ref(), view, tx);
                                    continue;
                                }
                                if let InputEvent::Move { x, y } = ev {
                                    v.pointer = Some((x, y));
                                    v.pointer_moved = true;
                                }
                                tally.input += 1;
                                if tx.send(ev).is_err()
                                    && let Some(skipped) = crate::logs::now_and_then("input lost", Duration::from_secs(10))
                                {
                                    logln!("input isn't reaching the desktop: its session has ended{}", crate::logs::more(skipped));
                                }
                            }
                        }
                    }
                    Event::IceConnectionStateChange(IceConnectionState::Disconnected) => gone = true,
                    // Closed by the viewer (it hung up): gone now, not after
                    // 30 s of silence while the screen is still being sent.
                    Event::Closed => gone = true,
                    _ => {}
                }
            }
            if gone {
                logln!("viewer left");
                v.gone = Some("dropped");
            }
        }
        // The shown monitor changed: a whole picture of it for everyone.
        if view != shown_before {
            for v in viewers.iter_mut() {
                v.keyframe = true;
            }
            people_rev += 1;
        }
        let now = Instant::now();
        // What people asked of each other: control, and removing someone.
        // A help session: Hand Over is there (lock_leave::HELP).
        room.help = crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed);
        for (actor, t) in asks {
            let (out, removed) = room.asked(&seats(&viewers), actor, t, now);
            if !out.is_empty() {
                people_rev += 1;
            }
            said.extend(out);
            if let Some((who, how)) = removed
                && let Some(v) = viewers.iter_mut().find(|v| v.person == who)
            {
                v.gone = Some(how);
            }
            // Handed over (a help session): the person being helped is told
            // who's helping them now, in the window they're helped through.
            for o in said.iter().filter(|o| o.g.e == "handed") {
                if room.help {
                    println!("{} is helping you now.", o.g.who);
                }
            }
        }
        // Those gone this turn: out, and said to the rest.
        let mut i = 0;
        while i < viewers.len() {
            let Some(how) = viewers[i].gone else {
                i += 1;
                continue;
            };
            let mut v = viewers.remove(i);
            // Its pen lifted, whatever it was doing.
            v.pen.lift(input.as_ref());
            let key = v.key();
            let (person, short) = (v.person, v.short());
            let dropped = how == "dropped" && !v.left;
            if how == "removed" {
                // Not let back in by itself (its person's Connect Here
                // asks again), told why, and kept a moment so it hears.
                logln!("{} removed", v.short());
                crate::joining::forget(&key);
                crate::joining::mark_replaced(&key);
                farewells.push(Farewell::new(v.peer, v.channel, input::ended_message("removed")));
            } else if how == "ended" {
                farewells.push(Farewell::new(v.peer, v.channel, input::ended_message("ended")));
            } else if how == "handed" {
                // Handed over to another helper: over for them, said so.
                logln!("{} handed over and left", v.short());
                crate::joining::forget(&key);
                farewells.push(Farewell::new(v.peer, v.channel, input::ended_message("handed")));
            }
            said.extend(room.left(&seats(&viewers), person, &short, &key, dropped, now));
            people_rev += 1;
            set_people(&status, &viewers, room.control);
            if !viewers.is_empty() {
                let names: Vec<String> = viewers.iter().map(Viewer::short).collect();
                talk.chat.lock().unwrap().present(&names);
            }
        }
        if viewers.is_empty() {
            continue;
        }
        // Whoever's waited on, again: someone may have left this turn, or
        // control changed hands.
        let lead = viewers.iter().position(|v| Some(v.person) == room.control).unwrap_or(0);
        let tick = room.tick(now);
        if !tick.is_empty() {
            people_rev += 1;
        }
        said.extend(tick);
        // The person at the computer started using their mouse or keyboard
        // while someone's in control: said to everyone.
        if let Some(what) = physical.started()
            && room.control.is_some()
        {
            logln!("the person at the computer used its {what}: input from afar waits a moment");
            said.extend(room.local(&crate::os::local_name(), what));
        }
        for g in room.for_server.drain(..) {
            crate::together::tell_server(g);
        }
        deliver(&mut viewers, said);
        for (from, line) in echo {
            for v in viewers.iter_mut().filter(|v| v.person != from) {
                v.tell(line.clone());
            }
        }
        // Control changed hands: what each is offered goes with it (About),
        // and the status says who.
        if room.control != last_control {
            last_control = room.control;
            for v in viewers.iter_mut() {
                v.about_sent = false;
            }
            set_people(&status, &viewers, room.control);
            people_rev += 1;
        }
        // Named pointers: each one moved said to the others ("U"), 30 a
        // second at most, and put on the layer at the computer.
        let mut pointers_moved = false;
        for i in 0..viewers.len() {
            let v = &viewers[i];
            if !v.pointer_moved || v.pointer_said.is_some_and(|t| now.duration_since(t) < Duration::from_millis(33)) {
                continue;
            }
            let line = input::person_pointer_message(v.person, v.pointer);
            let from = v.person;
            viewers[i].pointer_moved = false;
            viewers[i].pointer_said = Some(now);
            pointers_moved = true;
            for o in viewers.iter_mut().filter(|o| o.person != from) {
                o.tell(line.clone());
            }
        }
        if pointers_moved && crate::stage::possible() {
            let stamp = crate::stage::now_ms();
            let list: Vec<crate::stage::pointers::Named> = viewers
                .iter()
                .filter(|_| viewers.len() > 1)
                .filter_map(|v| {
                    let (fx, fy) = v.pointer?;
                    let (x, y) = to_desktop(cap, view, fx, fy)?;
                    let at = v.pointer_said.map_or(stamp, |t| stamp.saturating_sub(t.elapsed().as_millis() as u64));
                    Some(crate::stage::pointers::Named { id: v.person, name: v.short(), hex: person_color(v), x, y, arrow: Some(v.person) != room.control, at })
                })
                .collect();
            crate::stage::set_monitors(stage_rects(cap));
            crate::stage::pointers().set(list);
        }
        // The green dot: who's moving the mouse or typing right now.
        let active: Vec<(u32, bool)> = viewers.iter().map(|v| (v.person, v.active_at.is_some_and(|t| now.duration_since(t) < crate::together::ACTIVE_FOR))).collect();
        if active != actives {
            actives = active;
            people_rev += 1;
        }
        // Who's on, to each (from a computer with only one on, said too:
        // its bar shows the one face).
        let shown = match view {
            View::One(i) => u16::try_from(i).ok(),
            View::All => None,
        };
        // The monitor shown changed (whoever's in control picked or followed
        // one): said again, so a watcher's Monitors menu shows it.
        if shown != shown_told {
            shown_told = shown;
            people_rev += 1;
        }
        for i in 0..viewers.len() {
            if viewers[i].people_told == people_rev {
                continue;
            }
            let line = input::people_message(&people_for(&viewers, &room, &viewers[i], shown));
            viewers[i].people_told = people_rev;
            viewers[i].tell(line);
        }
        // Chat from here: to everyone on (but a share link's guest), as it's
        // written; Seen and typing after the messages they follow.
        {
            let mut chat = talk.chat.lock().unwrap();
            let listeners = viewers.iter().any(|v| !crate::joining::is_guest(&v.name));
            if listeners {
                let mut lines = Vec::new();
                while let Some(m) = chat.to_send.pop_front() {
                    lines.push(input::chat_message(&input::ChatMessage { id: m.id.clone(), from: m.from.clone(), text: m.text.clone(), at: m.at }));
                }
                lines.extend(chat.to_say.drain(..));
                for v in viewers.iter_mut().filter(|v| !crate::joining::is_guest(&v.name)) {
                    for line in &lines {
                        v.tell(line.clone());
                    }
                }
            }
        }

        // Each one: what's to be said to it.
        let sign_in = sign_in_out_of_reach();
        // What this capture can follow (said in About; a capture taken again
        // another way, DRM after X11, says it again), and where the pointer
        // and the window in use are now (see crate::follow).
        let follows = crate::follow::able();
        if (about.follows_cursor, about.follows_focus) != (Some(follows.0), Some(follows.1)) {
            about.follows_cursor = Some(follows.0);
            about.follows_focus = Some(follows.1);
            for v in viewers.iter_mut() {
                v.about_sent = false;
            }
        }
        let follow_now = follow_screens(cap, follows);
        for (vi, v) in viewers.iter_mut().enumerate() {
            let in_control = Some(v.person) == room.control;
            // Its pen, let go once it's no longer in control.
            if !in_control && !v.pen.idle() {
                v.pen.lift(input.as_ref());
            }
            if v.mid.filter(|_| v.connected).is_none() {
                continue;
            }
            // Which monitors there are, once.
            if let Some(id) = v.channel
                && !v.monitors_sent
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(false, input::monitors_message(&monitor_rects(&cap.monitors)).as_bytes()).is_ok()
            {
                v.monitors_sent = true;
            }
            // What this computer is, once (and again as control changes
            // hands). Whether it can make a virtual display is asked afresh:
            // the desktop may have caught up with the app menu entry that
            // allows it since this started.
            if let Some(id) = v.channel
                && !v.about_sent
            {
                about.virtual_display = crate::virtual_display::available();
                // Controllers too: a driver installed since this started counts.
                let pads = gamepad::available();
                if pads != about.gamepads {
                    logln!("game controllers: {}", if pads { "ready" } else { gamepad::NEEDS });
                    about.gamepads = pads;
                }
                let mine = about_for(&about, v, in_control, talk.chat.lock().unwrap().guest() || crate::joining::is_guest(&v.name));
                if let Some(mut ch) = v.peer.rtc.channel(id)
                    && ch.write(false, input::about_message(&mine).as_bytes()).is_ok()
                {
                    v.about_sent = true;
                }
            }
            // A virtual display made or reshaped (see virtual_job): there now,
            // and said; the viewer shows it ("o"), as it was or once it's new.
            let finished = match v.virtual_job.as_ref().map(std::sync::mpsc::Receiver::try_recv) {
                Some(Ok(result)) => Some(result),
                Some(Err(std::sync::mpsc::TryRecvError::Disconnected)) => Some(Err(anyhow::anyhow!("it stopped"))),
                _ => None,
            };
            if let Some(result) = finished {
                v.virtual_job = None;
                let at = cap.monitors.len();
                match result {
                    Ok((display, _)) => {
                        *cap.virtual_display.lock().unwrap() = Some(display);
                        v.virtual_say = Some(format!("v {at}"));
                    }
                    Err(e) => {
                        logln!("no virtual display: {e:#}");
                        if view == View::One(at) {
                            view = View::All;
                        }
                        v.virtual_say = Some("v".to_owned());
                    }
                }
                *cap.view.lock().unwrap() = view;
                v.keyframe = true;
            }
            // In Game Mode, the virtual display is the primary display while
            // it's shown, so games open on it (switched on its own thread).
            // Otherwise it's a display beside the others: the desktop's panels
            // stay where they are (KDE moves them with the primary display).
            if vi == lead
                && let Some(d) = cap.virtual_display.lock().unwrap().as_mut()
            {
                d.set_primary(v.game && view == View::One(cap.monitors.len()));
            }
            // Chat: its messages acknowledged.
            if let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
            {
                for ack in v.chat_acks.drain(..) {
                    let _ = ch.write(false, input::chat_ack(&ack).as_bytes());
                }
            }
            // What's waiting for it, in order: what happened among the
            // people on, who they are, where they point, chat, drawing.
            v.flush();
            // The sign-in or lock screen up where this agent can't show it (it
            // runs for one person), or gone: said, rather than a frozen picture.
            if sign_in != v.sign_in_told
                && let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(false, input::sign_in_screen_message(sign_in).as_bytes()).is_ok()
            {
                v.sign_in_told = sign_in;
                logln!("told the viewer the sign-in or lock screen is {}", if sign_in { "up, out of reach" } else { "gone" });
            }
            // The keyboard and mouse at the computer, blocked or not.
            if let Some(say) = v.block_say.take()
                && let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(false, say.as_bytes()).is_err()
            {
                v.block_say = Some(say);
            }
            // Privacy Mode, on or not.
            if let Some(say) = v.privacy_say.take()
                && let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(false, say.as_bytes()).is_err()
            {
                v.privacy_say = Some(say);
            }
            // Its virtual display, made or gone.
            if let Some(say) = v.virtual_say.take()
                && let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
            {
                let _ = ch.write(false, say.as_bytes());
            }
            // The screens the pointer and the window in use are on, as they
            // change, once it knows it can follow them (About).
            if (follows.0 || follows.1)
                && v.about_sent
                && v.follow_sent != Some(follow_now)
                && let Some(id) = v.channel
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(false, input::follow_message(follow_now.0, follow_now.1).as_bytes()).is_ok()
            {
                v.follow_sent = Some(follow_now);
            }
            // The pointer's image, whenever it changes.
            if let Some(id) = v.channel
                && let Some((count, shape)) = cap.cursor.cursor_since(v.cursor_sent)
                && let Some(mut ch) = v.peer.rtc.channel(id)
                && ch.write(true, &input::cursor_message(shape.as_ref())).is_ok()
            {
                v.cursor_sent = count;
                tally.shapes += 1;
            }
            // And where it is, in what's shown ("p x y" as fractions; "p" alone
            // when it's on a monitor not shown), for a viewer whose mouse is
            // captured, which can't draw it where its own mouse is.
            if let Some(id) = v.channel
                && let Some((count, place)) = cap.cursor.place_since(v.place_sent.filter(|(_, was)| *was == view).map_or(u64::MAX, |(n, _)| n))
                && let Some(mut ch) = v.peer.rtc.channel(id)
            {
                let shown = cap.virtual_monitor();
                let say = match place.and_then(|(node, x, y)| capture::place_in_view(&cap.monitors, shown.as_ref(), view, node, x, y)) {
                    Some((x, y)) => format!("p {x:.4} {y:.4}"),
                    None => "p".to_owned(),
                };
                if ch.write(false, say.as_bytes()).is_ok() {
                    v.place_sent = Some((count, view));
                }
            }
            // Answers and file data, as fast as the channel takes them; one it
            // has no room for yet waits for the next turn.
            if let (Some(work), Some(id)) = (&v.files, v.files_channel)
                && let Some(mut ch) = v.peer.rtc.channel(id)
            {
                while ch.buffered_amount() < FILES_BUFFER {
                    let Some(out) = v.files_held.take().or_else(|| work.next()) else { break };
                    // One the channel can never take (it holds no more than
                    // this): dropped, rather than holding up everything after it.
                    let size = match &out {
                        files::Out::Text(t) => t.len(),
                        files::Out::Binary(b) => b.len(),
                    };
                    if size > periscope_stream::files::MESSAGE_MOST {
                        logln!("files: a message of {size} bytes is too big to send; dropped");
                        continue;
                    }
                    let taken = match &out {
                        files::Out::Text(t) => ch.write(false, t.as_bytes()),
                        files::Out::Binary(b) => ch.write(true, b),
                    };
                    match taken {
                        Ok(true) => {}
                        // No room yet: it waits for the next turn.
                        Ok(false) => {
                            v.files_held = Some(out);
                            break;
                        }
                        // The channel's gone or going: nothing more to send.
                        Err(e) => logln!("files: a message couldn't be sent: {e}"),
                    }
                }
            }
            // Port forwards' bytes and answers, as fast as the channel takes them.
            if let (Some(work), Some(id)) = (&mut v.forwards, v.forward_channel)
                && let Some(mut ch) = v.peer.rtc.channel(id)
            {
                work.tick();
                while ch.buffered_amount() < FILES_BUFFER {
                    let Some((binary, data)) = v.forward_held.take().or_else(|| work.next()) else { break };
                    match ch.write(binary, &data) {
                        Ok(true) => {}
                        Ok(false) => {
                            v.forward_held = Some((binary, data));
                            break;
                        }
                        Err(e) => logln!("port forwarding: a message couldn't be sent: {e}"),
                    }
                }
            }
            if v.keyframe_owed && v.last_keyframe.is_none_or(|t| t.elapsed() > Duration::from_millis(500)) {
                v.keyframe = true;
                v.keyframe_owed = false;
            }
        }

        // One picture for everyone, made as the one waited on (whoever's
        // in control, or the first on) can take it; see shared_quality.
        // No more often than the screen refreshes: every monitor at once
        // would otherwise send one for each monitor's frame, twice the rate
        // with two, more than a phone can decode. Frames waiting meanwhile
        // are replaced by newer ones.
        let aim = target_rate(viewers[lead].max_rate, cap, view);
        for v in viewers.iter_mut() {
            v.aim = aim;
        }
        // The codec: H.265 where everyone on can take it, and a keyframe
        // when it changes.
        let codec = viewers
            .iter_mut()
            .map(|v| {
                let offered: Vec<Codec> = v.mid.and_then(|mid| v.peer.rtc.writer(mid)).map(|w| w.payload_params().map(|p| p.spec().codec).collect()).unwrap_or_default();
                pick_codec(&v.codec_pref, &offered)
            })
            .reduce(|a, b| if a == b { a } else { VideoCodec::H264 })
            .unwrap_or(VideoCodec::H264);
        for v in viewers.iter_mut().filter(|v| v.codec != codec) {
            logln!("sending {} to this viewer", codec.label());
            v.codec = codec;
            v.keyframe = true;
            v.started = false;
        }
        update_boost(&mut viewers[lead]);
        // Frames stay on the graphics card only while one monitor is shown:
        // every monitor at once is put together in memory.
        #[cfg(windows)]
        crate::win::capture::GPU_SINGLE.store(matches!(view, View::One(_)) || cap.monitors.len() == 1, std::sync::atomic::Ordering::Relaxed);
        let q = shared_quality(&viewers, lead, room.control.is_some(), aim, bitrate);
        viewers[lead].sent_rate = q.rate;
        let rate = q.rate;
        tally.rate = rate;
        last_rate = rate;
        // How the connection is doing, to each: whenever the picture changes
        // for it, and every couple of seconds for the round trip.
        let full = wanted(bitrate, aim);
        for v in viewers.iter_mut() {
            let own = quality(v, aim, bitrate);
            let level = v.adapt.level(own.sends.min(q.sends.max(own.sends)), full);
            let side = if v.game { Adapt::max_side_for_games(q.sends) } else { Adapt::max_side(q.sends) };
            let due = v.told_quality.as_ref().is_none_or(|(was, at)| at.elapsed() > Duration::from_secs(2) || (was.level.as_str(), was.fps, was.side) != (level, q.rate, side));
            if due && let Some(id) = v.channel {
                let report = input::Quality {
                    level: level.to_owned(),
                    rtt: v.adapt.rtt().map(|d| d.as_millis() as u32),
                    loss: (v.adapt.loss() * 1000.0).round() as u32,
                    kbps: (q.sends.min(own.sends) / 1000) as u32,
                    full_kbps: (full / 1000) as u32,
                    fps: q.rate,
                    full_fps: aim,
                    side,
                    path: v.peer.path().to_owned(),
                };
                if let Some(mut ch) = v.peer.rtc.channel(id)
                    && ch.write(false, input::quality_message(&report).as_bytes()).is_ok()
                {
                    v.told_quality = Some((report, Instant::now()));
                }
            }
        }
        // One watching that fell behind and has room again: a keyframe to
        // start from, one every few seconds at most (each costs the others
        // a moment's bitrate).
        if resynced.is_none_or(|t| t.elapsed() >= RESYNC_EVERY)
            && let Some(v) = viewers.iter_mut().find(|v| v.behind && v.credit >= 0.0 && !v.paused)
        {
            v.keyframe = true;
            resynced = Some(Instant::now());
        }
        // And the recording, starting or after a gap.
        let key = viewers.iter().any(|v| v.keyframe && !v.paused) || recorded.as_mut().is_some_and(crate::recording::Recording::take_key_wish);
        let awake = viewers.iter().any(|v| !v.paused);
        let gap = Duration::from_secs_f64(0.9 / f64::from(rate));
        let paced = awake && last_sent.is_none_or(|t: Instant| t.elapsed() >= gap);
        let l = &mut viewers[lead];
        let frame = match paced.then(|| source.next(cap, view, Duration::ZERO, key)).flatten() {
            // A new picture (not the same one again, for a keyframe on a
            // still screen): sharpened once it stops, and counted.
            Some(f) if source.was_fresh => {
                let now = Instant::now();
                l.changed_at = Some(now);
                l.changes.push_back(now);
                // Only after motion (scrolling, a window dragged), which is
                // what leaves a picture soft: a lone change (a blinking
                // caret, a clock) went at the full bitrate, and is sharp.
                let moving = l.changes.iter().filter(|t| now.duration_since(**t) <= Duration::from_millis(500)).count() >= 3;
                l.sharpen_left = if moving { SHARPEN_FRAMES } else { 0 };
                Some(f)
            }
            Some(f) => Some(f),
            // Still for a moment: the same picture a few more times. At a
            // constant bitrate each one spends its share on what the last
            // left soft, so text that was blurred while moving turns sharp,
            // rather than staying as it was when the screen stopped.
            None if paced && l.sharpen_left > 0 && l.changed_at.is_some_and(|t| t.elapsed() >= SHARPEN_AFTER) => {
                l.sharpen_left -= 1;
                source.next(cap, view, Duration::ZERO, true)
            }
            None => None,
        };
        if let Some(f) = frame {
            last_sent = Some(Instant::now());
            // To the encoder thread, replacing any frame still waiting there:
            // it always works on the newest.
            encoding.submit(f.clone(), key, q);
            for v in viewers.iter_mut() {
                if key && v.keyframe {
                    v.last_keyframe = Some(Instant::now());
                    v.keyframe_owed = false;
                }
                v.keyframe = false;
            }
        }

        // Whatever the encoder has finished, out to everyone.
        while let Ok(done) = encoded.try_recv() {
            tally.frames += 1;
            tally.encode += done.took;
            tally.bytes += done.data.len();
            tally.keyframes += u32::from(done.keyframe);
            tally.largest = tally.largest.max(done.data.len());
            // The recording takes it as it is, on its own thread.
            if let Some(r) = &recorded {
                r.video(&done.data, done.codec, done.captured, (done.width, done.height));
            }
            let l = &mut viewers[lead];
            // One large change, not motion: sharpened all the same.
            if !done.keyframe && done.data.len() >= BIG_FRAME && l.sharpen_left == 0 && l.changed_at.is_some() && l.sharpened_for != l.changed_at {
                l.sharpened_for = l.changed_at;
                l.sharpen_left = SHARPEN_FRAMES;
            }
            let encoded = (done.submitted.saturating_duration_since(done.captured), done.finished - done.submitted);
            let several = viewers.len() > 1;
            for v in viewers.iter_mut() {
                let Some(mid) = v.mid.filter(|_| v.connected) else { continue };
                if v.paused {
                    continue;
                }
                // A new viewer starts from a whole picture.
                if !v.started && !done.keyframe {
                    continue;
                }
                // Watching on a slower link: pictures it has no room for are
                // skipped for it alone, and it starts again from the next
                // keyframe it has room for (MeshControl's way; whoever's in
                // control is never slowed by it).
                if several && Some(v.person) != room.control && !flow(v, done.data.len(), done.keyframe, wanted(bitrate, aim)) {
                    continue;
                }
                v.started = true;
                // The viewer is told the real size: decoders round it up.
                if let Some(id) = v.channel
                    && v.told != Some((done.width, done.height))
                    && let Some(mut ch) = v.peer.rtc.channel(id)
                    && ch.write(false, input::screen_size(done.width, done.height).as_bytes()).is_ok()
                {
                    v.told = Some((done.width, done.height));
                }
                if done.data.is_empty() {
                    continue;
                }
                // A new size: on the other of two H.264 formats, when there are
                // two (below).
                let size = (done.width, done.height);
                if v.sent_size.is_some_and(|was| was != size) {
                    v.other_format = !v.other_format;
                }
                v.sent_size = Some(size);
                let Some(writer) = v.peer.rtc.writer(mid) else { continue };
                // The payload type for this frame's codec: H.265 as offered (Main
                // profile first), or H.264 in packets of any size (mode 1), High
                // profile first, and with two H.264 formats each new size on the
                // other, so the browser decodes it with a decoder of its own,
                // fresh: some phones' stop when the picture gets smaller (one
                // monitor after all of them), and a fresh one shows it at once.
                let mut formats: Vec<_> = if done.codec == VideoCodec::H265 {
                    writer.payload_params().filter(|p| p.spec().codec == Codec::H265).map(|p| (None, p.pt())).collect()
                } else {
                    writer
                        .payload_params()
                        .filter(|p| p.spec().codec == Codec::H264 && p.spec().format.packetization_mode != Some(0))
                        .map(|p| (p.spec().format.profile_level_id.map(|id| id >> 16), p.pt()))
                        .collect()
                };
                formats.sort_by_key(|(profile, _)| std::cmp::Reverse(*profile));
                let Some(&(_, pt)) = formats.get(usize::from(v.other_format)).or(formats.first()) else {
                    logln!("the browser didn't offer {}", done.codec.label());
                    // Back to H.264 for this viewer.
                    v.codec_pref = "h264".to_owned();
                    continue;
                };
                let rtp = (done.captured - start).as_micros() as u64 * 9 / 100;
                if let Err(e) = writer.write(pt, done.captured, MediaTime::from_90khz(rtp), done.data.clone())
                    && let Some(skipped) = crate::logs::now_and_then("send failed", Duration::from_secs(10))
                {
                    logln!("send failed: {e}{}", crate::logs::more(skipped));
                }
                let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
            }
            tally.stages.push([encoded.0, encoded.1, done.finished.elapsed()]);
        }

        // Copied on this computer: to whoever's in control (the clipboard is
        // theirs). A picture goes with the files, which a viewer from before
        // doesn't take.
        while let Some(clip) = clipboard.as_ref().and_then(|c| c.changes.try_recv().ok()) {
            let Some(v) = viewers.iter_mut().find(|v| Some(v.person) == room.control) else { continue };
            // Nothing of it for one shared this computer without the clipboard.
            if v.rights & crate::joining::rights::CLIPBOARD == 0 {
                continue;
            }
            if crate::diagnostics::on() {
                logln!("clipboard: copied here, to the viewer ({})", match &clip {
                    Clip::Text(t) => format!("{} characters", t.chars().count()),
                    Clip::Image(png) => format!("a picture, {} KB", png.len() / 1024),
                    Clip::Files(f) => format!("{} files", f.len()),
                });
            }
            match clip {
                Clip::Text(text) => {
                    if let Some(id) = v.channel
                        && let Some(mut ch) = v.peer.rtc.channel(id)
                    {
                        crate::session_report::clipboard(false, "text");
                        let _ = ch.write(true, &input::clipboard_message(&text));
                    }
                }
                Clip::Image(png) => {
                    if let Some(work) = v.files.as_mut().filter(|f| f.wants_images()) {
                        work.push_image(png);
                    }
                }
                Clip::Files(paths) => {
                    if let Some(work) = v.files.as_mut().filter(|f| f.wants_copied()) {
                        work.push_copied(paths);
                    }
                }
            }
        }

        // The sound, as it comes, to everyone who wants it; any held up past
        // a moment is dropped rather than played late.
        while let Some(p) = sound.as_ref().and_then(|s| s.try_recv().ok()) {
            if p.captured.elapsed() > Duration::from_millis(100) {
                continue;
            }
            if let Some(r) = &recorded {
                r.sound(&p.data, p.samples, p.captured);
            }
            let at = MediaTime::new(p.samples, Frequency::FORTY_EIGHT_KHZ);
            let mut sent = false;
            for v in viewers.iter_mut().filter(|v| !v.paused && v.sound_on) {
                let Some(writer) = v.sound.and_then(|m| v.peer.rtc.writer(m)) else { continue };
                let Some(pt) = writer.payload_params().find(|p| p.spec().codec == Codec::Opus).map(|p| p.pt()) else {
                    continue;
                };
                sent |= writer.write(pt, p.captured, at, p.data.clone()).is_ok();
                let _ = v.peer.rtc.handle_input(Input::Timeout(Instant::now()));
            }
            if sent {
                tally.sound += 1;
            }
        }

        if tally.since.elapsed() >= Duration::from_secs(1) {
            if crate::diagnostics::on() {
                let secs = tally.since.elapsed().as_secs_f64();
                let captured: Vec<String> = cap
                    .monitors
                    .iter()
                    .map(|m| {
                        let pointer = m.latest.take_cursor_only();
                        let frames = f64::from(m.latest.take_delivered()) / secs;
                        if pointer > 0 { format!("{frames:.0}, {pointer} pointer-only") } else { format!("{frames:.0}") }
                    })
                    .collect();
                let pointer = match *cap.cursor.at.lock().unwrap() {
                    Some((node, x, y)) => format!(", pointer at {x},{y} on node {node}"),
                    None => String::new(),
                };
                let pointer = format!(", {} input, {} sound, {} pointer shapes{pointer}", tally.input, tally.sound, tally.shapes);
                let stage = |i: usize| spread(tally.stages.iter().map(|s| s[i]).collect());
                let ((c50, c99), (e50, e99), (n50, n99)) = (stage(0), stage(1), stage(2));
                let (a50, a99) = spread(tally.stages.iter().map(|s| s[0] + s[1] + s[2]).collect());
                let timings = format!(
                    ", ms (middle/99%): to encoder {c50:.1}/{c99:.1}, encoding {e50:.1}/{e99:.1}, to network {n50:.2}/{n99:.2}, all {a50:.1}/{a99:.1}; largest frame {} KB, {} loop turns",
                    tally.largest / 1024,
                    tally.turns,
                );
                let skipped: Vec<String> = viewers.iter().filter(|v| v.behind).map(Viewer::short).collect();
                logln!(
                    "agent: {:.0} of {} fps sent (captured {} fps), encode {:.1} ms, {} keyframes, {:.0} kbit/s{pointer}{timings}; {} on{}",
                    f64::from(tally.frames) / secs,
                    tally.rate,
                    captured.join(" + "),
                    tally.encode.as_secs_f64() * 1e3 / f64::from(tally.frames.max(1)),
                    tally.keyframes,
                    tally.bytes as f64 * 8.0 / 1e3 / secs,
                    viewers.len(),
                    if skipped.is_empty() { String::new() } else { format!(", behind: {}", skipped.join(", ")) },
                );
            }
            tally = Tally::default();
        }
    }
}

/// Whether the network says "to one watching" in the log.
fn viewers_len_label(in_control: bool) -> bool {
    in_control
}

/// How often at most a keyframe is made for one watching that fell behind.
const RESYNC_EVERY: Duration = Duration::from_secs(3);

/// The least bitrate the picture is made at while nobody's in control and
/// everyone watches: one watcher on a very poor link skips pictures rather
/// than making everyone's softer.
const WATCH_FLOOR: i64 = 1_000_000;

/// How the one picture is made for everyone on. Whoever's in control sets
/// it: their link, their screen, Game Mode or not (they're the one working,
/// and every keystroke's answer is theirs to see); one watching on a
/// slower link skips pictures for itself instead (see [flow]), so it never
/// slows them. With nobody in control, everyone watches: the slowest link
/// sets the bitrate, but never below [WATCH_FLOOR].
fn shared_quality(viewers: &[Viewer], lead: usize, controlled: bool, aim: u32, bitrate: i64) -> Quality {
    let mut q = quality(&viewers[lead], aim, bitrate);
    if !controlled && viewers.len() > 1 {
        let slowest = viewers.iter().filter(|v| !v.paused).map(|v| quality(v, aim, bitrate).sends).min().unwrap_or(q.sends);
        let sends = slowest.max(WATCH_FLOOR).min(q.sends);
        if sends < q.sends {
            q.bitrate = (q.bitrate as f64 * sends as f64 / q.sends as f64) as i64;
            q.sends = sends;
        }
    }
    q
}

/// Whether a picture of [bytes] goes to [v], watching beside someone in
/// control: what its link carries ([full] at its best) is counted as room,
/// half a second's worth at most; past half a second behind, pictures are
/// skipped for it until a keyframe it has room for.
fn flow(v: &mut Viewer, bytes: usize, keyframe: bool, full: i64) -> bool {
    let now = Instant::now();
    let per_second = v.adapt.bitrate(full) as f64 / 8.0;
    // Starting (just come in, or just stopped being in control): half a
    // second's room.
    let since = v.credit_at.map_or(0.5, |t| now.duration_since(t).as_secs_f64());
    v.credit_at = Some(now);
    v.credit = (v.credit + since * per_second).min(per_second * 0.5);
    if v.behind {
        if !keyframe || v.credit < 0.0 {
            return false;
        }
        logln!("{} caught up: pictures go to them again", v.short());
        v.behind = false;
    } else if v.credit < -per_second * 0.5 {
        logln!("{} is watching on a slower link: pictures skipped for them until they catch up", v.short());
        v.behind = true;
        return false;
    }
    v.credit -= bytes as f64;
    true
}

/// [out] said to whom it's for ("G").
fn deliver(viewers: &mut [Viewer], out: Vec<crate::together::Out>) {
    use crate::together::To;
    for o in out {
        let line = input::goings_message(&o.g);
        for v in viewers.iter_mut() {
            let to = match o.to {
                To::All => true,
                To::One(id) => v.person == id,
                To::AllBut(id) => v.person != id,
            };
            if to {
                v.tell(line.clone());
            }
        }
    }
}

/// A person's color: the one they draw in, else theirs by name.
fn person_color(v: &Viewer) -> String {
    v.color.clone().unwrap_or_else(|| crate::together::color_for(&v.short()).to_owned())
}

/// Who's on, as [me] is told it ("W").
fn people_for(viewers: &[Viewer], room: &crate::together::Room, me: &Viewer, shown: Option<u16>) -> input::People {
    use crate::joining::rights;
    let now = Instant::now();
    input::People {
        you: me.person,
        control: room.control,
        manage: rights::manages(me.rights),
        people: viewers
            .iter()
            .map(|v| {
                let (name, device) = crate::chat::split_name(&v.name);
                input::Person {
                    id: v.person,
                    name,
                    device,
                    color: person_color(v),
                    control: v.rights & rights::CONTROL != 0,
                    guest: crate::joining::is_guest(&v.name),
                    manage: rights::manages(v.rights),
                    active: v.active_at.is_some_and(|t| now.duration_since(t) < crate::together::ACTIVE_FOR),
                }
            })
            .collect(),
        asks: room.asks_ids(),
        shown,
        help: crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed),
    }
}

/// What this computer is, as [v] is told it: what it isn't allowed is left
/// out, and what goes with control ([in_control]: blocking the keyboard and
/// mouse, Privacy Mode, a virtual display, game controllers, files) is
/// offered to whoever has it.
fn about_for(about: &input::About, v: &Viewer, in_control: bool, no_chat: bool) -> input::About {
    use crate::joining::rights;
    let mut mine = about.clone();
    mine.limits = rights::limits(v.rights);
    if v.rights & rights::FILES == 0 || !in_control {
        mine.files = false;
    }
    if v.rights & rights::CONTROL == 0 || !in_control {
        mine.gamepads = false;
        mine.virtual_display = false;
    }
    mine.block_input = crate::block::possible() && v.rights & rights::BLOCK != 0 && v.rights & rights::CONTROL != 0 && in_control;
    // Lock on Disconnect, as this session has it, to one who may change it
    // (see crate::lock_leave).
    mine.lock_on_disconnect = crate::lock_leave::may_change(v.rights).then(|| crate::lock_leave::locks_for(v.rights, v.lock_on_leave));
    // A share link's guest has no chat (see crate::chat): not shown it.
    if no_chat {
        mine.chat = false;
    }
    // Draw: where a layer can be shown here (see crate::stage).
    mine.draws = crate::stage::possible();
    // Whether this session is recorded for the server (crate::recording):
    // as the session has it, in [about].
    // Leave a Note: where one can be shown here, to anyone but a guest,
    // never in a help session (its notes would go with it).
    mine.notes = Some(!no_chat && !crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed) && crate::notes::possible());
    mine.draws_in_picture = crate::stage::in_picture();
    // Port Forwarding: to its owner or an admin, as the server vouched,
    // outside a help session, as the settings here allow; why not otherwise.
    mine.forwards = Some(crate::forward::verdict(v.rights, crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed)));
    // Remote Printing: "on" for one who may use files here, or why not
    // (see crate::print).
    mine.printing = Some(crate::print::verdict(v.rights));
    // Privacy Mode: offered to one with control outside a help session, on
    // or with why not (see crate::privacy); to one watching, why not.
    if !crate::lock_leave::HELP.load(std::sync::atomic::Ordering::Relaxed) && v.rights & rights::CONTROL != 0 {
        let why = crate::privacy::why_not(v.rights).or((!in_control).then_some("control"));
        mine.privacy = why.is_none();
        mine.privacy_why = why.map(str::to_owned);
        mine.privacy_name = Some(crate::stage::page::shown_name(&v.short()).to_owned());
    }
    mine
}

/// The screens (as "o n" numbers them: the monitors, then a virtual
/// display) the pointer and the window in use are on, where [follows] says
/// the capture can tell.
fn follow_screens(cap: &capture::Capture, follows: (bool, bool)) -> (Option<u16>, Option<u16>) {
    let virtual_display = cap.virtual_monitor();
    let screens: Vec<&capture::Monitor> = cap.monitors.iter().chain(virtual_display.as_ref()).collect();
    let rects: Vec<crate::follow::Rect> = screens.iter().map(|m| (m.x, m.y, m.width, m.height)).collect();
    // The pointer on the desktop where the backend says (Windows), or
    // else the capture's place.
    let cursor = follows
        .0
        .then(|| match crate::follow::pointer() {
            Some(at) => crate::follow::screen_of(&rects, at),
            None => cap.cursor.place().and_then(|(node, _, _)| screens.iter().position(|m| m.node == node)),
        })
        .flatten();
    let focus = follows.1.then(crate::follow::focus).flatten().and_then(|r| crate::follow::screen_of(&rects, r));
    (cursor.and_then(|i| u16::try_from(i).ok()), focus.and_then(|i| u16::try_from(i).ok()))
}

/// The monitors the layer covers: the capture's, and a virtual display.
fn stage_rects(cap: &capture::Capture) -> Vec<crate::stage::Rect> {
    let virt = cap.virtual_monitor();
    cap.monitors.iter().chain(virt.as_ref()).map(|m| crate::stage::Rect { x: m.x, y: m.y, width: m.width, height: m.height }).collect()
}

/// What's shown in [view], on the desktop: left, top, width, height.
fn shown_rect(cap: &capture::Capture, view: View) -> Option<(i32, i32, i32, i32)> {
    let virt = cap.virtual_monitor();
    match view {
        View::One(i) => cap.monitors.get(i).or(virt.as_ref().filter(|_| i == cap.monitors.len())).map(|m| (m.x, m.y, m.width as i32, m.height as i32)),
        View::All => capture::bounds(&cap.monitors).map(|(l, t, r, b)| (l, t, r - l, b - t)),
    }
}

/// A place in what's shown ([view]; fractions, as viewers say it) on the
/// desktop.
fn to_desktop(cap: &capture::Capture, view: View, fx: f64, fy: f64) -> Option<(f32, f32)> {
    let (x, y, w, h) = shown_rect(cap, view)?;
    Some(((f64::from(x) + fx * f64::from(w)) as f32, (f64::from(y) + fy * f64::from(h)) as f32))
}

/// A viewer's drawing ("D", see crate::stage::draw) onto the layer: its
/// points from fractions of what it's shown ([view]) to the desktop, its
/// widths from the shown picture's height. Whether it was taken.
fn draw_in(cap: &capture::Capture, view: View, from: &str, name: &str, json: &str) -> bool {
    if !crate::stage::possible() {
        return false;
    }
    let Ok(msg) = serde_json::from_str::<serde_json::Value>(json) else { return false };
    let Some((x, y, w, h)) = shown_rect(cap, view) else { return false };
    crate::stage::set_monitors(stage_rects(cap));
    let place = move |fx: f64, fy: f64| ((f64::from(x) + fx * f64::from(w)) as f32, (f64::from(y) + fy * f64::from(h)) as f32);
    crate::stage::drawing().board.lock().unwrap().apply(&msg, from, name, crate::stage::now_ms(), &place, h as f32 / 10_000.0);
    crate::stage::poke();
    true
}

/// What [who] drew goes: they left.
fn drew_gone(who: Option<String>) {
    if let Some(who) = who {
        crate::stage::drawing().board.lock().unwrap().clear_from(&who);
        crate::stage::poke();
    }
}

#[cfg(test)]
mod codec_tests {
    use super::*;

    #[test]
    fn spread_gives_the_middle_and_the_99th_percentile() {
        let ms: Vec<Duration> = (1..=100).map(Duration::from_millis).collect();
        assert_eq!(spread(ms), (51.0, 100.0));
        assert_eq!(spread(Vec::new()), (0.0, 0.0));
        assert_eq!(spread(vec![Duration::from_millis(3)]), (3.0, 3.0));
    }

    #[test]
    fn h264_is_sent_unless_h265_is_wanted_and_offered() {
        // Not offered, or the viewer says H.264: H.264, whatever this card does.
        assert_eq!(pick_codec("auto", &[Codec::H264]), VideoCodec::H264);
        assert_eq!(pick_codec("h264", &[Codec::H264, Codec::H265]), VideoCodec::H264);
    }
}

/// The addresses an offer lists, by kind, in words: "2 host (1 hidden by the
/// browser as a .local name), 1 srflx". A browser hides its network address
/// behind a name this computer can't look up unless it was let see the
/// camera or microphone, so the viewer may offer nothing it can use.
fn offered_addresses(sdp: &str) -> String {
    let (mut host, mut hidden, mut srflx, mut relay, mut other) = (0, 0, 0, 0, 0);
    for line in sdp.lines().map(str::trim).filter(|l| l.starts_with("a=candidate:")) {
        let f: Vec<&str> = line.split_whitespace().collect();
        let kind = f.iter().position(|x| *x == "typ").and_then(|i| f.get(i + 1)).copied().unwrap_or("");
        match kind {
            "host" => {
                host += 1;
                if f.get(4).is_some_and(|a| a.ends_with(".local")) {
                    hidden += 1;
                }
            }
            "srflx" => srflx += 1,
            "relay" => relay += 1,
            _ => other += 1,
        }
    }
    let mut out = format!("{host} host");
    if hidden > 0 {
        out.push_str(&format!(" ({hidden} hidden by the browser as a .local name)"));
    }
    out.push_str(&format!(", {srflx} public, {relay} relayed"));
    if other > 0 {
        out.push_str(&format!(", {other} other"));
    }
    out
}

/// The addresses an answer lists, each once: "192.168.1.20:50000 (host),
/// 203.0.113.7:41000 (public)".
fn answered_addresses(sdp: &str) -> String {
    let mut seen: Vec<String> = Vec::new();
    for line in sdp.lines().map(str::trim).filter(|l| l.starts_with("a=candidate:")) {
        let f: Vec<&str> = line.split_whitespace().collect();
        let (Some(addr), Some(port)) = (f.get(4), f.get(5)) else { continue };
        let kind = match f.iter().position(|x| *x == "typ").and_then(|i| f.get(i + 1)).copied() {
            Some("srflx") => "public",
            Some(k) => k,
            None => "?",
        };
        let one = format!("{addr}:{port} ({kind})");
        if !seen.contains(&one) {
            seen.push(one);
        }
    }
    if seen.is_empty() { "no addresses".to_owned() } else { seen.join(", ") }
}

/// How long a connected viewer may send nothing before it is taken to be gone.
const VIEWER_SILENT_AFTER: Duration = Duration::from_secs(30);

fn viewer_silent(quiet: Duration) -> bool {
    quiet > VIEWER_SILENT_AFTER
}

#[cfg(test)]
mod silence_tests {
    use super::*;

    #[test]
    fn a_farewell_gets_there_even_when_its_first_sending_is_lost() {
        // An agent's end and a viewer's, joined over loopback with a data
        // channel; then the agent's end is let go with a word, the first
        // sendings of which never arrive (as over a relay that dropped
        // them).
        let mut agent = Peer::new("127.0.0.1", None).unwrap();
        let mut viewer = Peer::new("127.0.0.1", None).unwrap();
        let mut api = viewer.rtc.sdp_api();
        api.add_channel("input".to_owned());
        let (offer, pending) = api.apply().unwrap();
        let answer = agent.rtc.sdp_api().accept_offer(offer).unwrap();
        viewer.rtc.sdp_api().accept_answer(pending, answer).unwrap();
        let mut channel = None;
        let deadline = Instant::now() + Duration::from_secs(10);
        while channel.is_none() && Instant::now() < deadline {
            let _ = viewer.run_until(Instant::now() + Duration::from_millis(5));
            for e in agent.run_until(Instant::now() + Duration::from_millis(5)).unwrap() {
                if let Event::ChannelOpen(id, _) = e {
                    channel = Some(id);
                }
            }
        }
        assert!(channel.is_some(), "the two ends never joined");
        let _ = viewer.run_until(Instant::now() + Duration::from_millis(50));
        let mut farewell = Farewell::new(agent, channel, input::no_screen_message("no monitor"));
        // Lost: what comes in the first 300 ms is thrown away unread.
        let lost_until = Instant::now() + Duration::from_millis(300);
        while Instant::now() < lost_until {
            assert!(farewell.step());
            std::thread::sleep(Duration::from_millis(10));
            viewer.lose_what_arrived();
        }
        let mut heard = None;
        let deadline = Instant::now() + FAREWELL_FOR + Duration::from_secs(2);
        while heard.is_none() && Instant::now() < deadline {
            farewell.step();
            for e in viewer.run_until(Instant::now() + Duration::from_millis(10)).unwrap() {
                if let Event::ChannelData(d) = e {
                    heard = Some(String::from_utf8_lossy(&d.data).into_owned());
                }
            }
        }
        assert_eq!(heard.as_deref(), Some("e screen no monitor"));
    }

    #[test]
    fn a_bad_offer_is_only_a_bad_offer() {
        assert_eq!(offer_body(&b"v=0\r\n"[..]).as_deref(), Some("v=0\r\n"));
        // Not text; and one that never ends.
        assert_eq!(offer_body(&b"\xff\xfe"[..]), None);
        assert_eq!(offer_body(std::io::repeat(b'a')), None);
    }

    #[test]
    fn a_viewer_quiet_for_long_is_gone_and_one_heard_lately_is_not() {
        assert!(!viewer_silent(Duration::from_secs(5)));
        assert!(!viewer_silent(Duration::from_secs(30)));
        assert!(viewer_silent(Duration::from_secs(31)));
    }
}

#[cfg(test)]
mod offer_tests {
    use super::*;

    #[test]
    fn an_offers_addresses_are_told_by_kind() {
        let sdp = "v=0\r\na=candidate:1 1 udp 2113937151 9f1c2d.local 55000 typ host generation 0\r\na=candidate:2 1 udp 2113937151 192.168.41.20 55001 typ host\r\na=candidate:3 1 udp 1677729535 172.59.64.98 55002 typ srflx raddr 0.0.0.0 rport 0\r\n";
        assert_eq!(offered_addresses(sdp), "2 host (1 hidden by the browser as a .local name), 1 public, 0 relayed");
        assert_eq!(offered_addresses("v=0\r\n"), "0 host, 0 public, 0 relayed");
    }

    #[test]
    fn an_answers_addresses_are_listed_once() {
        let sdp = "v=0\r\na=candidate:1 1 udp 2130706175 192.168.1.20 50000 typ host\r\na=candidate:2 1 udp 1686109951 203.0.113.7 41000 typ srflx raddr 0.0.0.0 rport 0\r\nm=audio 9\r\na=candidate:1 1 udp 2130706175 192.168.1.20 50000 typ host\r\n";
        assert_eq!(answered_addresses(sdp), "192.168.1.20:50000 (host), 203.0.113.7:41000 (public)");
        assert_eq!(answered_addresses("v=0\r\n"), "no addresses");
    }
}

#[cfg(test)]
mod boost_tests {
    use super::*;

    #[test]
    fn slower_content_gets_the_bits_a_busy_screen_would() {
        // A 24 fps video on a 60 fps encoder: 2.5 times (the most).
        assert_eq!(boost_for(60, 24.0), 2.5);
        // 30 fps: twice.
        assert_eq!(boost_for(60, 30.0), 2.0);
        // 40 fps: one and a half, in quarter steps.
        assert_eq!(boost_for(60, 40.0), 1.5);
        // A busy screen, and a still one: none.
        assert_eq!(boost_for(60, 55.0), 1.0);
        assert_eq!(boost_for(60, 2.0), 1.0);
        // Against the rate it's actually sent at (30 on a slow network).
        assert_eq!(boost_for(30, 20.0), 1.5);
    }

    #[test]
    fn the_content_rate_rises_at_once_and_falls_after_a_second() {
        let start = Instant::now();
        let mut changes = std::collections::VecDeque::new();
        // 24 a second for a second.
        for i in 0..24 {
            changes.push_back(start + Duration::from_millis(i * 1000 / 24));
        }
        let now = start + Duration::from_millis(999);
        assert_eq!(content_rate(&mut changes, now), 24.0);
        // Motion picks up: 15 in a quarter second reads as 60 at once.
        for i in 0..15 {
            changes.push_back(now + Duration::from_millis(i * 16));
        }
        assert_eq!(content_rate(&mut changes, now + Duration::from_millis(240)), 60.0);
        // Gone still: nothing after a second.
        assert_eq!(content_rate(&mut changes, now + Duration::from_secs(3)), 0.0);
    }
}

#[cfg(test)]
mod sound_clock_tests {
    use super::sound_clock_at;

    #[test]
    fn the_sound_clock_goes_on_through_a_silence_but_not_with_jitter() {
        // In step, or a little behind (the sound card's own pace): as it is.
        assert_eq!(sound_clock_at(48_000, 48_000), 48_000);
        assert_eq!(sound_clock_at(48_000, 48_000 + 4_800), 48_000);
        // Three seconds with nothing captured: moved up to real time, a
        // whole packet's worth.
        assert_eq!(sound_clock_at(48_000, 48_000 + 144_123), 192_000);
        // Started over (Linux's capture again): never back.
        assert_eq!(sound_clock_at(0, 1_000_000), 999_840);
    }
}

#[cfg(test)]
mod give_way_tests {
    use super::*;
    use crate::joining::Joining;

    fn peer() -> Peer {
        Peer::new("127.0.0.1", None).unwrap()
    }

    fn viewer(fingerprint: &str, instance: &str) -> Viewer {
        let mut v = Viewer::new(peer());
        v.fingerprint = fingerprint.into();
        v.instance = instance.into();
        v
    }

    #[test]
    fn one_watching_on_a_slower_link_skips_pictures_until_a_keyframe_it_has_room_for() {
        let mut v = viewer("fp-slow", "t");
        // 1 Mbit/s at most: 125 KB a second, half a second's room.
        v.adapt.set_cap(Some(1_000_000), 8_000_000);
        let full = 8_000_000;
        // Pictures about half a second's worth each: half a second's room
        // to start with, half a second behind at most, then it's behind,
        // and nothing but a keyframe with room goes after.
        assert!(flow(&mut v, 60_000, true, full));
        assert!(flow(&mut v, 60_000, false, full));
        assert!(flow(&mut v, 60_000, false, full));
        assert!(!flow(&mut v, 60_000, false, full));
        assert!(v.behind);
        assert!(!flow(&mut v, 60_000, false, full));
        assert!(!flow(&mut v, 60_000, true, full), "no room yet");
        // Time passes: room again, and the next keyframe goes.
        v.credit_at = Some(Instant::now() - Duration::from_secs(2));
        assert!(!flow(&mut v, 10_000, false, full));
        v.credit_at = Some(Instant::now() - Duration::from_secs(2));
        assert!(flow(&mut v, 10_000, true, full));
        assert!(!v.behind);
    }

    #[test]
    fn the_same_tab_trying_again_replaces_its_earlier_try() {
        let mut joining = vec![
            Joining::new(peer(), "fp".into(), "agent".into(), None, "s1".into()),
            Joining::new(peer(), "fp".into(), "agent".into(), None, "s2".into()),
            Joining::new(peer(), "fp".into(), "agent".into(), None, "s3".into()),
        ];
        // Channels not open yet: nobody knows which tab is which.
        assert!(earlier_try(&mut joining).is_none());
        joining[0].instance = Some("tab-1".into());
        joining[1].instance = Some("tab-2".into());
        // Two tabs of one browser: both kept.
        assert!(earlier_try(&mut joining).is_none());
        joining[2].instance = Some("tab-1".into());
        // Tab 1 again: its earlier try goes; tab 2's stays.
        assert!(earlier_try(&mut joining).is_some());
        assert_eq!(joining.len(), 2);
        assert_eq!(joining.iter().filter_map(|j| j.instance.clone()).collect::<Vec<_>>(), ["tab-2", "tab-1"]);
    }
}

#[cfg(test)]
mod retake_tests {
    use super::*;

    #[test]
    fn a_capture_that_cant_go_on_is_said_not_shown_black() {
        // Said it can't be mended: told at once.
        let mut r = Retakes::default();
        assert_eq!(r.ended(Some(("the graphics card can't read it".into(), true))).as_deref(), Some("the graphics card can't read it"));
        // A stream that ends: taken again, three times, then told why.
        let mut r = Retakes::default();
        for _ in 0..Retakes::MOST {
            assert_eq!(r.ended(Some(("the screen's stream failed".into(), false))), None);
            r.taken();
        }
        assert_eq!(r.ended(None).as_deref(), Some("the screen's stream failed"));
        // Taking it again keeps failing: told the last reason.
        let mut r = Retakes::default();
        assert_eq!(r.ended(None), None);
        assert_eq!(r.failed("no Remote Desktop portal".into()), None);
        assert_eq!(r.failed("no Remote Desktop portal".into()), None);
        assert_eq!(r.failed("no Remote Desktop portal".into()).as_deref(), Some("no Remote Desktop portal"));
        // One that stayed up a while starts the count again.
        let mut r = Retakes::default();
        for _ in 0..Retakes::MOST {
            r.ended(None);
        }
        r.taken_at = Some(Instant::now() - Retakes::STAYED - Duration::from_secs(1));
        assert_eq!(r.ended(None), None);
    }
}
