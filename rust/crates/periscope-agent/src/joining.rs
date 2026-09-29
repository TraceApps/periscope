//! A viewer being let in. Until it is, it gets nothing (no picture, sound,
//! pointer or clipboard) and nothing it sends reaches the desktop, and
//! whoever is connected already stays connected: a device can't take the
//! computer over, or knock someone off it, by connecting.
//!
//! How it gets in is [crate::access]'s: paired, allowed at the computer, a
//! password or a one-time code.

use std::sync::mpsc::Receiver;
use std::time::{Duration, Instant};

use periscope_stream::identity::pairing_code;
use periscope_stream::peer::Peer;
use periscope_stream::wire::{self, Hello, InputEvent};
use str0m::media::MediaKind;
use str0m::{Event, IceConnectionState};

use crate::access::Access;
use crate::approve::Approvals;
use crate::serve::Viewer;

/// Wrong passwords or codes a viewer may try before it's turned away.
const TRIES: u32 = 5;

/// How long a viewer may take to get in.
const WAIT: Duration = Duration::from_secs(180);

/// What someone at the computer is being asked about.
enum Asked {
    Pair(String),
    Once(String),
}

pub struct Joining {
    pub viewer: Viewer,
    /// The device, by its certificate's fingerprint.
    fingerprint: String,
    /// This computer's, for the pairing code.
    agent: String,
    asked: Option<(Receiver<bool>, Asked)>,
    tries: u32,
    since: Instant,
    /// Turned away: gone once it has had a moment to hear so.
    leaving: Option<Instant>,
}

pub enum Step {
    Waiting,
    In,
    Gone,
}

impl Joining {
    pub fn new(peer: Peer, fingerprint: String, agent: String) -> Self {
        Self {
            viewer: Viewer::new(peer),
            fingerprint,
            agent,
            asked: None,
            tries: 0,
            since: Instant::now(),
            leaving: None,
        }
    }

    fn say(&mut self, hello: &Hello) {
        if let Some(id) = self.viewer.channel
            && let Some(mut ch) = self.viewer.peer.rtc.channel(id)
        {
            let _ = ch.write(false, wire::hello_message(hello).as_bytes());
        }
    }

    fn turn_away(&mut self, why: &str) {
        eprintln!("viewer turned away: {why}");
        self.say(&Hello::Denied);
        self.leaving = Some(Instant::now());
    }

    fn code(&self) -> String {
        pairing_code(&self.agent, &self.fingerprint)
    }

    /// Keeps the link going for [wait] and deals with what it says.
    pub fn step(&mut self, wait: Duration, approvals: Option<&Approvals>) -> Step {
        if self.leaving.is_some_and(|t| t.elapsed() > Duration::from_secs(2)) {
            return Step::Gone;
        }
        if self.leaving.is_none() && self.since.elapsed() > WAIT {
            self.turn_away("took too long");
        }
        let events = match self.viewer.peer.run_until(Instant::now() + wait) {
            Ok(e) => e,
            Err(e) => {
                eprintln!("viewer dropped while joining: {e:#}");
                return Step::Gone;
            }
        };
        for e in events {
            match e {
                Event::MediaAdded(m) if m.kind == MediaKind::Video => self.viewer.mid = Some(m.mid),
                Event::MediaAdded(m) if m.kind == MediaKind::Audio => self.viewer.sound = Some(m.mid),
                Event::Connected => self.viewer.connected = true,
                Event::ChannelOpen(id, _) => {
                    self.viewer.channel = Some(id);
                    let mut access = Access::load();
                    if access.device(&self.fingerprint).is_some() && !access.ask_every_time {
                        access.seen(&self.fingerprint);
                        let _ = access.save();
                        eprintln!("viewer let in: paired");
                        self.say(&Hello::Ok);
                        return Step::In;
                    }
                    let methods = access.methods().iter().map(|m| (*m).to_owned()).collect();
                    self.say(&Hello::Ask(methods));
                }
                Event::ChannelData(d) if d.binary => {
                    if let Some(ev) = wire::parse_auth(&d.data)
                        && let Some(step) = self.answer(ev, approvals)
                    {
                        return step;
                    }
                }
                Event::ChannelData(d) => {
                    let Ok(text) = std::str::from_utf8(&d.data) else { continue };
                    for ev in text.lines().filter_map(wire::parse) {
                        match ev {
                            InputEvent::MaxRate(r) => self.viewer.max_rate = r,
                            InputEvent::Sound(on) => self.viewer.sound_on = on,
                            InputEvent::Paused(p) => self.viewer.paused = p,
                            ev => {
                                if let Some(step) = self.answer(ev, approvals) {
                                    return step;
                                }
                            }
                        }
                    }
                }
                Event::IceConnectionStateChange(IceConnectionState::Disconnected) => {
                    eprintln!("viewer left while joining");
                    return Step::Gone;
                }
                _ => {}
            }
        }
        // Someone at the computer answered.
        if let Some((rx, _)) = &self.asked {
            match rx.try_recv() {
                Ok(true) => {
                    let (_, asked) = self.asked.take().unwrap();
                    if let Asked::Pair(name) = asked {
                        let mut access = Access::load();
                        access.pair(&self.fingerprint, &name);
                        let _ = access.save();
                        eprintln!("viewer paired: {name}");
                    } else {
                        eprintln!("viewer let in this once");
                    }
                    self.say(&Hello::Ok);
                    return Step::In;
                }
                Ok(false) | Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                    self.asked = None;
                    self.turn_away("not allowed at the computer");
                }
                Err(std::sync::mpsc::TryRecvError::Empty) => {}
            }
        }
        Step::Waiting
    }

    /// A way in, tried: Some when that settles it. Anything else it sends
    /// (a key, the pointer) waits until it's in, which is to say it's
    /// dropped.
    fn answer(&mut self, ev: InputEvent, approvals: Option<&Approvals>) -> Option<Step> {
        if self.leaving.is_some() {
            return None;
        }
        match ev {
            InputEvent::Pair(name) => self.ask_at_computer(Asked::Pair(name), approvals),
            InputEvent::Once(name) => self.ask_at_computer(Asked::Once(name), approvals),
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
                    eprintln!("viewer paired with the password: {name}");
                } else {
                    eprintln!("viewer let in with the password");
                }
                self.say(&Hello::Ok);
                Some(Step::In)
            }
            InputEvent::OneTime(code) => {
                let mut access = Access::load();
                if !access.use_one_time(&code) {
                    return self.wrong();
                }
                let _ = access.save();
                eprintln!("viewer let in with the one-time code");
                self.say(&Hello::Ok);
                Some(Step::In)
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
            Asked::Pair(name) => (
                format!("Pair \u{201c}{name}\u{201d}?"),
                format!(
                    "{name} wants to control this computer, now and later without asking. \
                     Allow it only if it shows {code}."
                ),
            ),
            Asked::Once(name) => (
                format!("Allow \u{201c}{name}\u{201d} to Connect?"),
                format!(
                    "{name} wants to control this computer, this once. \
                     Allow it only if it shows {code}."
                ),
            ),
        };
        self.asked = Some((approvals.ask(title, body), asked));
        self.say(&Hello::Wait);
        None
    }
}
