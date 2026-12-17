//! What goes over the data channel between a viewer and the agent: short
//! text messages, one per line.
//!
//! Viewer to agent: `m x y` (pointer to x, y as fractions of the screen),
//! `b n 1|0` (button n down or up: 0 left, 1 middle, 2 right, 3 back, 4
//! forward, as browsers number them), `w dx dy` (wheel steps, down and
//! right positive), `k Code 1|0` (a key by a browser's KeyboardEvent.code),
//! `e n 1|0` (a key by Linux's evdev code, for native clients), `y n 1|0`
//! (a character by its X11 keysym, for what a phone's keyboard types), `o n`
//! (show monitor n, from 0; `o -1` for every monitor at once), `t …` (the
//! viewer's own numbers once a second, for the agent's log), `i x y p tx ty
//! r f` (a pen, see [InputEvent::Pen]).
//!
//! The pointer isn't in the picture: a viewer draws its own where it
//! points, with no wait for a frame, as it does for RDP and VNC. Its image
//! comes from the agent whenever the shape changes, as a binary message:
//! `C`, then width, height, hotspot x and y (u16, little-endian), then the
//! RGBA pixels. A width of 0 means no pointer at all.
//!
//! Agent to viewer: `s w h` (the screen's size, sent as the channel opens
//! and whenever it changes; a decoder's pictures can be taller, rounded up
//! to a whole number of macroblocks), `M x y w h;x y w h…` (the monitors,
//! left to right, where they sit in the every-monitor picture), `F c f`
//! (the screens the pointer and the window in use are on, for following).

/// One thing the viewer did.
#[derive(Debug, Clone, PartialEq)]
pub enum InputEvent {
    /// Pointer moved to x, y, each 0 to 1 across the screen.
    Move { x: f64, y: f64 },
    /// A button, by Linux's evdev code.
    Button { code: i32, down: bool },
    /// Scrolled, in wheel steps; down and right positive.
    Wheel { dx: i32, dy: i32 },
    /// A key, by Linux's evdev code.
    Key { code: i32, down: bool },
    /// A character, by its X11 keysym: the desktop finds the key for it.
    Keysym { sym: i32, down: bool },
    /// The pointer moved by dx, dy, as the viewer's mouse reported it
    /// (unscaled, so a game's sensitivity doesn't change with the window),
    /// for games that take the mouse's movement rather than where it is:
    /// the viewer's pointer is captured.
    MoveBy { dx: f64, dy: f64 },
    /// A game controller's whole state, when it changes (see the agent's
    /// gamepad.rs): its number at the viewer, the web's standard buttons as
    /// bits, the sticks from -32767 to 32767, the triggers from 0 to 255.
    Gamepad { pad: u8, buttons: u32, sticks: [i16; 4], triggers: [u8; 2] },
    /// A controller unplugged at the viewer.
    GamepadGone(u8),
    /// A pen at the viewer, as a pen here (drawing programs take its
    /// pressure and tilt), where About::pen says so: `i x y p tx ty r f`.
    /// Where it is (fractions of the screen, as a move), its pressure from
    /// 0 to [pen::PRESSURE_MOST] (0 unless it touches), its tilt each way in
    /// degrees (-90 to 90, right and toward the person positive), its turn
    /// about its own axis in degrees (0 to 359), and [pen] flags: in range
    /// (touching or hovering), touching, the barrel button, the eraser end.
    /// No flags is the pen gone out of range. A viewer sends each sample in
    /// order on the input channel, a frame's worth in one message.
    Pen { x: f64, y: f64, pressure: u16, tilt_x: i8, tilt_y: i8, twist: u16, flags: u8 },
    /// Show this monitor alone (from 0), or every monitor when None.
    ShowMonitor(Option<u16>),
    /// How it's going at the viewer's end, for the agent's log.
    ViewerStats(String),
    /// The most frames a second the viewer wants: its screen's refresh
    /// rate, or less when it can't decode that many.
    MaxRate(u32),
    /// The most the way to the viewer takes, in kbit/s, where the agent
    /// can't tell by itself (a server passing the picture on to a browser
    /// over HTTPS, which the agent's own reports say nothing about); 0 for
    /// no limit again.
    MaxBitrate(u32),
    /// The viewer can't be seen (its app is in the background): no frames
    /// until it can again.
    Paused(bool),
    /// Whether the viewer wants the computer's sound (muted or not).
    Sound(bool),
    /// The viewer's screen, in its own pixels: more than it can show isn't
    /// worth sending.
    DisplaySize { width: u32, height: u32 },
    /// A virtual display for the viewer's screen, this many of its pixels
    /// at its scale (device pixel ratio), shown alone; or None, it's done
    /// with ("V 0").
    VirtualDisplay(Option<(u32, u32, f64)>),
    /// Game Mode on or off ("f 1"): smooth motion before sharp pictures, the
    /// least delay, and a virtual display as the primary display, where
    /// games open.
    GameMode(bool),
    /// Which video codec the viewer prefers ("C auto", "C h264" or "C h265"):
    /// the agent uses H.265 where it can encode it and the viewer offered it.
    CodecPref(String),
    /// The viewer started or stopped recording what it shows ("R 1", "R 0"):
    /// whoever is at the computer is told.
    Recording(bool),
    /// The viewer blocks, or unblocks, the keyboard and mouse at the
    /// computer ("B 1", "B 0"): only one it's owned by or an admin's, and
    /// only where the computer can (About::block_input). Answered with
    /// [AgentMessage::InputBlock].
    BlockInput(bool),
    /// Privacy Mode on or off ("K 1", "K 0"): every monitor at the computer
    /// shows a page saying someone's working on it (left out of the
    /// picture), and its keyboard, mouse and sound are held. Only one it's
    /// owned by or an admin's, where the computer can (About::privacy).
    /// Answered with [AgentMessage::Privacy].
    Privacy(bool),
    /// Lock on Disconnect for this session ("X 1", "X 0"): the computer locks
    /// when this viewer leaves. Only one it's owned by or an admin's may
    /// change it (About::lock_on_disconnect is said to them); the agent says
    /// what it is now by sending About again.
    LockOnLeave(bool),
    /// The viewer is going, not dropping: what was kept for it to come back
    /// to (its virtual display) can go now. True for Disconnect ("L 1"),
    /// false for its page closing ("L 2"), which may be a reload coming
    /// straight back: Lock on Disconnect locks at once only for the first,
    /// and gives the second a drop's wait (agents before this read any "L"
    /// as the first).
    Leaving(bool),
    /// A chat message from the viewer ("c" and {"id","text"}), answered with
    /// its id ("c" and {"ack"}); one sent again after a reconnect has the
    /// same id.
    Chat { id: String, text: String },
    /// The viewer got a chat message from here (its id: "c" and {"ack"}),
    /// so the computer side can say Sent.
    ChatAck(String),
    /// The viewer showed the chat message [id], and every one before it, to
    /// its person ("c" and {"seen"}).
    ChatSeen(String),
    /// The viewer's person is typing, or stopped ("c" and {"typing"}).
    ChatTyping(bool),
    /// A phone or tablet's own buttons, for one being helped (`n back`,
    /// `n home`, `n recents`, `n notifications`): what its screen has no
    /// key for. A computer ignores it.
    Nav(Nav),
    /// Points at a place on a phone being helped, by a helper only watching
    /// (`u x y`, fractions of the picture): a circle shows there for a
    /// moment. Nothing is pressed. A computer ignores it.
    Point { x: f64, y: f64 },
    /// The viewer's pointer left the picture (`u -`): its named pointer at
    /// the computer and on the others' pictures goes (see Together below).
    PointGone,
    /// Together (several people on one computer, one of them in control):
    /// what this person asks of it (`A ask`, `A take`, `A release`, `A give
    /// 3`, `A no 3`, `A remove 3`; see [Together]). The agent holds to who
    /// may, whatever the page says. Agents from before ignore it.
    Together(Together),
    /// Drawing on the computer's screen, by a viewer in Draw (watching only
    /// too): "D" and a JSON object, as it's drawn, about every 33 ms. A
    /// stroke's points as whole numbers from 0 to 10000 across and down the
    /// shown picture, {"s": id, "t": "laser"|"pen"|"highlighter"|"arrow"|
    /// "box", "c": "#rrggbb", "w": width in 1/10000 of the picture's height,
    /// "p": [x, y, ...] (new points; an arrow or box both its ends), "e": 1
    /// once it's done}; or {"undo": id}, {"clear": 1}, {"keep": true|false}.
    /// Kept as its JSON text: the agent's stage/draw.rs reads it (and the
    /// shared rules are design/draw-cases.json). Agents from before ignore it.
    Draw(String),
    /// Leave a Note ("J" and {"id","text"}): a note for whoever uses the
    /// computer, shown on a card once nobody's viewing, kept by the agent
    /// until it's dismissed (Got It). The way a viewer straight on the
    /// agent leaves one; through the server it comes on the server's
    /// connection instead. Only where About::notes says so; agents from
    /// before ignore it.
    Note { id: String, text: String },
    /// Asks to pair this device, by this name: someone at the computer
    /// allows it once, and it's let in on its own from then on.
    Pair(String),
    /// Asks someone at the computer to let this device in this one time.
    Once(String),
    /// The computer's password, and whether to pair this device with it.
    Password { password: String, remember: bool, name: String },
    /// A one-time code read off the computer.
    OneTime(String),
    /// Pairing by the code typed in: the viewer's SPAKE2 message, and its
    /// proof (see crate::pairing).
    PairKey(Vec<u8>),
    PairProof(Vec<u8>),
}

/// A phone or tablet's own buttons (see [InputEvent::Nav]).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Nav {
    Back,
    Home,
    Recents,
    Notifications,
    QuickSettings,
}

impl Nav {
    pub fn word(self) -> &'static str {
        match self {
            Nav::Back => "back",
            Nav::Home => "home",
            Nav::Recents => "recents",
            Nav::Notifications => "notifications",
            Nav::QuickSettings => "quicksettings",
        }
    }

    pub fn from_word(word: &str) -> Option<Self> {
        Some(match word {
            "back" => Nav::Back,
            "home" => Nav::Home,
            "recents" => Nav::Recents,
            "notifications" => Nav::Notifications,
            "quicksettings" => Nav::QuickSettings,
            _ => return None,
        })
    }
}

/// The line a viewer sends for [nav].
pub fn nav_message(nav: Nav) -> String {
    format!("n {}", nav.word())
}

/// A pen's flags and range (see [InputEvent::Pen]).
pub mod pen {
    /// Touching or hovering over the screen.
    pub const IN_RANGE: u8 = 1;
    /// The tip (or the eraser) touching.
    pub const CONTACT: u8 = 2;
    /// The barrel (side) button held.
    pub const BARREL: u8 = 4;
    /// The eraser end, not the tip.
    pub const ERASER: u8 = 8;
    /// The most pressure: Windows' own range (0 to 1024).
    pub const PRESSURE_MOST: u16 = 1024;
}

/// The line a viewer sends for a pen sample (see [InputEvent::Pen]); the
/// viewers' pen.js and pen.dart make the same.
pub fn pen_message(x: f64, y: f64, pressure: u16, tilt_x: i8, tilt_y: i8, twist: u16, flags: u8) -> String {
    format!("i {:.5} {:.5} {pressure} {tilt_x} {tilt_y} {twist} {flags}", x.clamp(0.0, 1.0), y.clamp(0.0, 1.0))
}

/// Of a pen's lines ([pen_message], one a line), those that let go: none
/// touching (a lift, or the pen leaving). What goes while the viewer can't
/// be seen, so a stroke never stays pressed; None when there are none.
pub fn pen_letting_go(lines: &str) -> Option<String> {
    let kept: Vec<&str> = lines
        .lines()
        .filter(|l| l.split_whitespace().last().and_then(|f| f.parse::<u8>().ok()).is_some_and(|f| f & pen::CONTACT == 0))
        .collect();
    (!kept.is_empty()).then(|| kept.join("\n"))
}

/// The line a viewer sends to point at [x], [y] (fractions of the picture).
pub fn point_message(x: f64, y: f64) -> String {
    format!("u {:.4} {:.4}", x.clamp(0.0, 1.0), y.clamp(0.0, 1.0))
}

/// How the agent answers a viewer, before anything else flows: let in, the
/// ways it may ask to be, waiting for someone at the computer, a wrong
/// password or code (it may try again), or turned away.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Hello {
    Ok,
    Ask(Vec<String>),
    Wait,
    /// Pairing: the computer shows a code; type it on the device.
    Enter,
    Wrong,
    Denied,
    /// Let in, but someone else is watching: taking over ends their
    /// session, so the viewer asks its person first and says "T 1" to go
    /// on. [same] when it's this device (another tab of one browser).
    /// [locked]: it may not take over from them (it may do less there than
    /// they may: a share link's guest, a View Only share), so it waits for
    /// them to leave and is let in then.
    /// [joinable]: the agent takes several people at once (Together),
    /// and this one may come in watching ([JOIN]); [manage]: it's the
    /// computer's owner or an admin, whose Take Over comes in with control
    /// (nobody's let go). Viewers from before read neither, and say "T 1".
    /// [one]: a phone or browser being helped, which takes one helper at a
    /// time (host.rs): connecting here ends the other's session.
    Busy { same: bool, locked: bool, who: String, joinable: bool, manage: bool, one: bool },
}

/// The line a viewer held by [Hello::Busy] sends to take over, as its
/// person said to. Read by the agent before it's let in, never as input.
pub const TAKE: &str = "T 1";

/// The line a viewer held by [Hello::Busy] sends to join whoever's there,
/// watching (Together), when the agent said it may ([Hello::Busy]'s
/// [joinable]). Read by the agent before it's let in, never as input.
pub const JOIN: &str = "J 1";

/// What a person on a computer with others asks of it (`A ...`): control
/// for themselves (asked of whoever's in control, or theirs at once when
/// nobody is), taken without asking (its owner or an admin), let go, given
/// to person [id], an ask turned down ("Not Now"), or someone removed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Together {
    Ask,
    Take,
    Release,
    Give(u32),
    NotNow(u32),
    Remove(u32),
    /// A help session: control to person [id], and the one handing it over
    /// leaves (Get Help on a computer).
    HandOver(u32),
}

pub fn together_message(t: Together) -> String {
    match t {
        Together::Ask => "A ask".to_owned(),
        Together::Take => "A take".to_owned(),
        Together::Release => "A release".to_owned(),
        Together::Give(id) => format!("A give {id}"),
        Together::NotNow(id) => format!("A no {id}"),
        Together::Remove(id) => format!("A remove {id}"),
        Together::HandOver(id) => format!("A hand {id}"),
    }
}

/// The line a viewer sends as its pointer leaves the picture.
pub const POINT_GONE: &str = "u -";

pub fn hello_message(h: &Hello) -> String {
    match h {
        Hello::Ok => "h ok".to_owned(),
        Hello::Ask(methods) => format!("h ask {}", methods.join(",")),
        Hello::Wait => "h wait".to_owned(),
        Hello::Enter => "h enter".to_owned(),
        Hello::Wrong => "h wrong".to_owned(),
        Hello::Denied => "h denied".to_owned(),
        Hello::Busy { same, locked, who, joinable, manage, one } => format!(
            "h busy {} {}",
            u8::from(*same) | (u8::from(*locked) << 1) | (u8::from(*joinable) << 2) | (u8::from(*manage) << 3) | (u8::from(*one) << 4),
            name_from(who)
        ),
    }
}

/// The longest device name passed along.
const NAME_MOST: usize = 60;

fn name_from(s: &str) -> String {
    s.trim().chars().filter(|c| !c.is_control()).take(NAME_MOST).collect()
}

/// A password (binary, so it goes as it is), with whether to pair.
pub fn password_message(password: &str, remember: bool, name: &str) -> Vec<u8> {
    let mut out = vec![b'W', u8::from(remember)];
    out.extend_from_slice(name_from(name).as_bytes());
    out.push(0);
    out.extend_from_slice(password.as_bytes());
    out
}

pub fn one_time_message(code: &str) -> Vec<u8> {
    let mut out = vec![b'O'];
    out.extend_from_slice(code.as_bytes());
    out
}

/// A binary message from a viewer asking to be let in.
pub fn parse_auth(data: &[u8]) -> Option<InputEvent> {
    match data.split_first()? {
        (&b'W', rest) => {
            let (&remember, rest) = rest.split_first()?;
            let at = rest.iter().position(|b| *b == 0)?;
            Some(InputEvent::Password {
                name: name_from(&String::from_utf8_lossy(&rest[..at])),
                password: String::from_utf8(rest[at + 1..].to_vec()).ok()?,
                remember: remember == 1,
            })
        }
        (&b'O', rest) => Some(InputEvent::OneTime(String::from_utf8_lossy(rest).into_owned())),
        (&b'K', rest) => Some(InputEvent::PairKey(rest.to_vec())),
        (&b'k', rest) => Some(InputEvent::PairProof(rest.to_vec())),
        _ => None,
    }
}

pub fn parse(msg: &str) -> Option<InputEvent> {
    let mut parts = msg.split_ascii_whitespace();
    let kind = parts.next()?;
    let a = parts.next()?;
    if kind == "t" {
        return Some(InputEvent::ViewerStats(msg.get(2..)?.to_owned()));
    }
    if kind == "P" {
        return Some(InputEvent::Pair(name_from(msg.get(2..)?)));
    }
    if kind == "N" {
        return Some(InputEvent::Once(name_from(msg.get(2..)?)));
    }
    if kind == "o" {
        let n: i32 = a.parse().ok()?;
        return Some(InputEvent::ShowMonitor(u16::try_from(n).ok()));
    }
    if kind == "r" {
        return Some(InputEvent::MaxRate(a.parse().ok().filter(|r| (1..=1000).contains(r))?));
    }
    if kind == "Q" {
        return Some(InputEvent::MaxBitrate(a.parse::<u32>().ok().filter(|k| *k <= 1_000_000)?));
    }
    if kind == "p" {
        return Some(InputEvent::Paused(a == "1"));
    }
    if kind == "a" {
        return Some(InputEvent::Sound(a == "1"));
    }
    if kind == "L" {
        return Some(InputEvent::Leaving(a == "1"));
    }
    if kind == "f" {
        return Some(InputEvent::GameMode(a == "1"));
    }
    if kind == "C" {
        return Some(InputEvent::CodecPref(a.to_ascii_lowercase()));
    }
    if kind == "R" {
        return Some(InputEvent::Recording(a == "1"));
    }
    if kind == "B" {
        return Some(InputEvent::BlockInput(a == "1"));
    }
    if kind == "K" {
        return Some(InputEvent::Privacy(a == "1"));
    }
    if kind == "X" {
        return Some(InputEvent::LockOnLeave(a == "1"));
    }
    if kind == "n" {
        return Some(InputEvent::Nav(Nav::from_word(a)?));
    }
    if kind == "u" && a == "-" {
        return Some(InputEvent::PointGone);
    }
    if kind == "A" {
        let mut id = || parts.next().and_then(|n| n.parse::<u32>().ok());
        return Some(InputEvent::Together(match a {
            "ask" => Together::Ask,
            "take" => Together::Take,
            "release" => Together::Release,
            "give" => Together::Give(id()?),
            "no" => Together::NotNow(id()?),
            "remove" => Together::Remove(id()?),
            "hand" => Together::HandOver(id()?),
            _ => return None,
        }));
    }
    if kind == "u" {
        let x: f64 = a.parse().ok()?;
        let y: f64 = parts.next()?.parse().ok()?;
        if !x.is_finite() || !y.is_finite() {
            return None;
        }
        return Some(InputEvent::Point { x: x.clamp(0.0, 1.0), y: y.clamp(0.0, 1.0) });
    }
    if kind == "D" {
        return draw_json(msg).map(InputEvent::Draw);
    }
    if kind == "J" {
        let v: serde_json::Value = serde_json::from_str(msg.get(2..)?).ok()?;
        let id = v["id"].as_str().filter(|i| !i.is_empty() && i.len() <= 64)?;
        return Some(InputEvent::Note { id: id.to_owned(), text: v["text"].as_str()?.to_owned() });
    }
    if kind == "c" {
        let v: serde_json::Value = serde_json::from_str(msg.get(2..)?).ok()?;
        if let Some(id) = v["ack"].as_str() {
            return Some(InputEvent::ChatAck(id.to_owned()));
        }
        if let Some(id) = v["seen"].as_str() {
            return Some(InputEvent::ChatSeen(id.to_owned()));
        }
        if let Some(on) = v["typing"].as_bool() {
            return Some(InputEvent::ChatTyping(on));
        }
        return Some(InputEvent::Chat { id: v["id"].as_str()?.to_owned(), text: v["text"].as_str()?.to_owned() });
    }
    if kind == "V" {
        if a == "0" {
            return Some(InputEvent::VirtualDisplay(None));
        }
        let width = a.parse().ok().filter(|v| (320..=16384).contains(v))?;
        let height = parts.next()?.parse().ok().filter(|v| (240..=16384).contains(v))?;
        let scale = parts.next()?.parse::<f64>().ok().filter(|s| s.is_finite())?.clamp(1.0, 4.0);
        return Some(InputEvent::VirtualDisplay(Some((width, height, scale))));
    }
    if kind == "i" {
        let x: f64 = a.parse().ok().filter(|v: &f64| v.is_finite())?;
        let mut n = parts.map(str::parse::<f64>);
        let mut next = || n.next()?.ok().filter(|v| v.is_finite());
        let y = next()?;
        let pressure = next()?.clamp(0.0, f64::from(pen::PRESSURE_MOST)) as u16;
        let tilt_x = next()?.clamp(-90.0, 90.0) as i8;
        let tilt_y = next()?.clamp(-90.0, 90.0) as i8;
        let twist = next()?.rem_euclid(360.0) as u16 % 360;
        let mut flags = (next()?.clamp(0.0, 15.0) as u8) & 15;
        // Touching is in range; out of range is nothing held.
        if flags & pen::CONTACT != 0 {
            flags |= pen::IN_RANGE;
        }
        if flags & pen::IN_RANGE == 0 {
            flags = 0;
        }
        return Some(InputEvent::Pen {
            x: x.clamp(0.0, 1.0),
            y: y.clamp(0.0, 1.0),
            pressure: if flags & pen::CONTACT != 0 { pressure } else { 0 },
            tilt_x,
            tilt_y,
            twist,
            flags,
        });
    }
    if kind == "G" {
        return Some(InputEvent::GamepadGone(a.parse().ok().filter(|n| *n < 16)?));
    }
    if kind == "g" {
        let mut n = parts.map(str::parse::<i64>);
        let mut next = || n.next()?.ok();
        let pad: u8 = a.parse().ok().filter(|n| *n < 16)?;
        let buttons = u32::try_from(next()?).ok()?;
        let mut stick = || i16::try_from(next()?.clamp(-32767, 32767)).ok();
        let sticks = [stick()?, stick()?, stick()?, stick()?];
        let mut trigger = || u8::try_from(next()?.clamp(0, 255)).ok();
        let triggers = [trigger()?, trigger()?];
        return Some(InputEvent::Gamepad { pad, buttons, sticks, triggers });
    }
    let b = parts.next()?;
    Some(match kind {
        "m" => InputEvent::Move {
            x: a.parse::<f64>().ok()?.clamp(0.0, 1.0),
            y: b.parse::<f64>().ok()?.clamp(0.0, 1.0),
        },
        "b" => InputEvent::Button {
            code: match a {
                "0" => BTN_LEFT,
                "1" => BTN_MIDDLE,
                "2" => BTN_RIGHT,
                "3" => BTN_SIDE,
                "4" => BTN_EXTRA,
                _ => return None,
            },
            down: b == "1",
        },
        "w" => InputEvent::Wheel {
            dx: a.parse().ok()?,
            dy: b.parse().ok()?,
        },
        "k" => InputEvent::Key {
            code: evdev_key(a)?,
            down: b == "1",
        },
        "e" => InputEvent::Key {
            code: a.parse().ok().filter(|c| (1..0x300).contains(c))?,
            down: b == "1",
        },
        "d" => InputEvent::MoveBy {
            dx: a.parse::<f64>().ok().filter(|v| v.is_finite())?.clamp(-10_000.0, 10_000.0),
            dy: b.parse::<f64>().ok().filter(|v| v.is_finite())?.clamp(-10_000.0, 10_000.0),
        },
        "z" => InputEvent::DisplaySize {
            width: a.parse().ok().filter(|v| (16..=16384).contains(v))?,
            height: b.parse().ok().filter(|v| (16..=16384).contains(v))?,
        },
        "y" => InputEvent::Keysym {
            sym: a.parse().ok().filter(|s| *s > 0)?,
            down: b == "1",
        },
        _ => return None,
    })
}

pub use periscope_core::{CursorShape, CursorUpdate};

/// The most clipboard text sent either way, which fits a data channel
/// message.
pub const CLIPBOARD_MOST: usize = 200_000;

/// Clipboard text, either way: a binary message so newlines stay in it.
pub fn clipboard_message(text: &str) -> Vec<u8> {
    let mut out = Vec::with_capacity(text.len() + 1);
    out.push(b'X');
    out.extend_from_slice(text.as_bytes());
    out
}

pub fn parse_clipboard(data: &[u8]) -> Option<String> {
    let (&b'X', text) = data.split_first()? else { return None };
    Some(String::from_utf8_lossy(text).into_owned())
}

/// The pointer's image, as the agent sends it; None for no pointer.
pub fn cursor_message(shape: Option<&CursorShape>) -> Vec<u8> {
    let mut out = vec![b'C'];
    let (w, h, hx, hy, px): (u16, u16, u16, u16, &[u8]) = match shape {
        Some(s) => (s.width, s.height, s.hot_x, s.hot_y, &s.rgba),
        None => (0, 0, 0, 0, &[]),
    };
    for v in [w, h, hx, hy] {
        out.extend_from_slice(&v.to_le_bytes());
    }
    out.extend_from_slice(px);
    out
}

pub fn parse_cursor(data: &[u8]) -> Option<CursorUpdate> {
    let (&tag, rest) = data.split_first()?;
    if tag != b'C' || rest.len() < 8 {
        return None;
    }
    let n = |i: usize| u16::from_le_bytes([rest[i], rest[i + 1]]);
    let (w, h) = (n(0), n(2));
    if w == 0 || h == 0 {
        return Some(CursorUpdate::Hidden);
    }
    let rgba = rest[8..].to_vec();
    (rgba.len() == usize::from(w) * usize::from(h) * 4).then(|| {
        CursorUpdate::Shape(CursorShape {
            width: w,
            height: h,
            hot_x: n(4).min(w - 1),
            hot_y: n(6).min(h - 1),
            rgba,
        })
    })
}

/// A monitor's place in the every-monitor picture, and its size.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MonitorRect {
    pub x: u32,
    pub y: u32,
    pub width: u32,
    pub height: u32,
}

/// Something the agent tells its viewer.
#[derive(Debug, Clone, PartialEq)]
pub enum AgentMessage {
    ScreenSize { width: u32, height: u32 },
    Monitors(Vec<MonitorRect>),
    Hello(Hello),
    About(About),
    Quality(Quality),
    /// The agent ended this viewer's session, and why: "replaced", another
    /// device connected in its place.
    Ended(String),
    /// The computer let this viewer in but couldn't share its screen (no
    /// monitor, a screen share refused at the computer), and why.
    NoScreen(String),
    /// Where the computer's pointer is, as fractions across and down the
    /// picture; None when it's on a monitor not shown.
    Pointer(Option<(f32, f32)>),
    /// The viewer's virtual display is made, and is this screen (after the
    /// monitors); or it's gone ("v" alone).
    VirtualDisplay(Option<u16>),
    /// Which screen the computer's pointer is on, and which the window in
    /// use is on ("F c f"; see [follow_message]).
    Follow { cursor: Option<u16>, focus: Option<u16> },
    /// A chat message from whoever's at the computer.
    Chat(ChatMessage),
    /// A chat message from the viewer got there (its id).
    ChatAck(String),
    /// Whoever's at the computer was shown the viewer's chat message [id],
    /// and every one before it ("c" and {"seen"}).
    ChatSeen(String),
    /// Whoever's at the computer is typing, or stopped ("c" and {"typing"}).
    ChatTyping(bool),
    /// The sign-in screen, the lock screen or an admin prompt is up (or
    /// gone again), and this agent can't show it: it runs for one person,
    /// and only the service reaches those ("k 1", "k 0").
    SignInScreen(bool),
    /// The keyboard and mouse at the computer: blocked, or not ("B").
    InputBlock(InputBlock),
    /// Privacy Mode at the computer ("K").
    Privacy(Privacy),
    /// Someone being helped from a browser started Periscope Help, so the
    /// helper can control their computer: it's this server device ("H 12").
    Handoff(i64),
    /// Another viewer's drawing ("D" and its JSON, as [InputEvent::Draw],
    /// with "from": who drew it, a key of the agent's, and "name"), for
    /// every viewer of the session to draw too.
    Draw(String),
    /// Who's on this computer (Together, "W" and [People] as JSON): sent as
    /// it changes. Agents from before say nothing: one viewer, in control.
    People(People),
    /// Where another person points on the picture ("U id x y" as fractions
    /// of it), or that their pointer left it ("U id").
    PersonPointer { id: u32, at: Option<(f32, f32)> },
    /// Something that happened among the people on it ("G" and [Goings] as
    /// JSON): joined, left, asked for, given or took control, and so on.
    Goings(Goings),
}

/// Most people on one computer at once (Together).
pub const PEOPLE_MOST: usize = 6;

/// One person on a computer, as [People] lists them.
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct Person {
    /// Theirs for as long as the agent runs.
    pub id: u32,
    /// Their name ("Sam Rivera"), without their device.
    pub name: String,
    /// Their device, as its name says it ("Chrome on Windows").
    pub device: Option<String>,
    /// Their color ("#5fb4ff"): the one they draw in.
    pub color: String,
    /// They may control the computer, if given control (not a share link's
    /// guest, nor a View Only share).
    pub control: bool,
    /// A share link's guest.
    pub guest: bool,
    /// The computer's owner or an admin (only they remove one another).
    pub manage: bool,
    /// Moving the mouse or typing right now (the green dot).
    pub active: bool,
}

/// Who's on the computer, to each of them ("W").
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct People {
    /// The one told: their own id.
    pub you: u32,
    /// Who's in control, if anyone.
    pub control: Option<u32>,
    /// The one told is the computer's owner or an admin (takes control
    /// without asking, removes anyone).
    pub manage: bool,
    /// In the order they came.
    pub people: Vec<Person>,
    /// Who's asked for control, waiting for an answer (oldest first).
    pub asks: Vec<u32>,
    /// The monitor shown (whoever's in control chooses it): its index, or
    /// none for every monitor at once.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shown: Option<u16>,
    /// A help session (Get Help on a computer): whoever's in control may
    /// hand it over to another helper ([Together::HandOver]).
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub help: bool,
}

/// Something among the people on a computer ("G"), told to each as it
/// happens. [e]: "joined", "left", "asks" (to whoever's in control),
/// "given" ([who] has control now, [by] gave it), "taken" ([who] took it),
/// "released" ([who] let it go), "nobody" ([who] had it and left), "declined"
/// (to the one who asked: [by] said Not Now), "unanswered" (to the one who
/// asked), "removed" ([who], by [by]), "local" (someone at the computer used
/// its [what], "mouse" or "keyboard", [who] as the computer knows them).
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct Goings {
    pub e: String,
    pub id: Option<u32>,
    pub who: String,
    pub by: Option<String>,
    pub what: Option<String>,
}

pub fn people_message(p: &People) -> String {
    format!("W {}", serde_json::to_string(p).unwrap_or_default())
}

pub fn person_pointer_message(id: u32, at: Option<(f64, f64)>) -> String {
    match at {
        Some((x, y)) => format!("U {id} {:.4} {:.4}", x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)),
        None => format!("U {id}"),
    }
}

pub fn goings_message(g: &Goings) -> String {
    format!("G {}", serde_json::to_string(g).unwrap_or_default())
}

/// The longest "D" message taken: a 33 ms batch is far less.
pub const DRAW_MOST: usize = 16_384;

/// A "D" line's JSON object, when it is one.
fn draw_json(msg: &str) -> Option<String> {
    let json = msg.get(2..)?.trim();
    if json.len() > DRAW_MOST {
        return None;
    }
    serde_json::from_str::<serde_json::Value>(json).ok().filter(serde_json::Value::is_object).map(|_| json.to_owned())
}

/// A drawing message, either way ([json]: its object).
pub fn draw_message(json: &str) -> String {
    format!("D {json}")
}

/// A drawing message with who drew it ("from", a key; "name", as shown).
pub fn drawn_by(json: &str, from: &str, name: &str) -> String {
    match serde_json::from_str::<serde_json::Value>(json) {
        Ok(serde_json::Value::Object(mut m)) => {
            m.insert("from".into(), from.into());
            m.insert("name".into(), name.into());
            serde_json::Value::Object(m).to_string()
        }
        _ => json.to_owned(),
    }
}


/// The keyboard and mouse at the computer, as the agent says ("B 1",
/// "B 0", "B t", "B x <why>").
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InputBlock {
    /// Blocked: only the viewer's input works there.
    On,
    /// Working again, as the viewer asked (or it left).
    Off,
    /// Someone at the computer took them back (Ctrl+Alt+Del).
    TakenBack,
    /// They couldn't be blocked, and why, as said to a person.
    Refused(String),
}

/// What [state] is said as.
pub fn input_block_message(state: &InputBlock) -> String {
    match state {
        InputBlock::On => "B 1".into(),
        InputBlock::Off => "B 0".into(),
        InputBlock::TakenBack => "B t".into(),
        InputBlock::Refused(why) => format!("B x {why}"),
    }
}

/// Privacy Mode at the computer, as the agent says ("K 1", "K 0", "K t",
/// "K x <why> <words>", "K s 1", "K s 0", "K e").
/// A viewer from before "K e" leaves it unread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Privacy {
    /// On: the computer's monitors show the page, its input and sound held.
    On,
    /// Off, as the viewer asked (the computer's screen shows again).
    Off,
    /// Someone at the computer ended it with Ctrl+Alt+Del; it locked.
    EndedThere,
    /// It ended while this viewer was away (its connection didn't come back
    /// in time, or Ctrl+Alt+Del there meanwhile), locked first: said once
    /// to the same viewer as it connects again.
    EndedAway,
    /// It couldn't be turned on, or stopped working: a word for why (see
    /// About::privacy_why: "windows", "service", "linux", "off", "rights",
    /// "layer", "input", "other"), and the same in English for a viewer
    /// that doesn't know the word.
    Refused { why: String, words: String },
    /// Windows put something up the page can't cover (true), so the
    /// computer's screen shows; or it's covered again (false).
    Showing(bool),
}

/// What [state] is said as.
pub fn privacy_message(state: &Privacy) -> String {
    match state {
        Privacy::On => "K 1".into(),
        Privacy::Off => "K 0".into(),
        Privacy::EndedThere => "K t".into(),
        Privacy::EndedAway => "K e".into(),
        Privacy::Refused { why, words } => format!("K x {why} {words}"),
        Privacy::Showing(up) => format!("K s {}", u8::from(*up)),
    }
}

/// A chat message, as the agent sends it to the viewer ("c" and this).
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct ChatMessage {
    pub id: String,
    /// Who wrote it, by name.
    pub from: String,
    pub text: String,
    /// When (seconds since 1970).
    pub at: u64,
}

/// A chat message for the viewer.
pub fn chat_message(m: &ChatMessage) -> String {
    format!("c {}", serde_json::to_string(m).unwrap_or_default())
}

/// A note for whoever uses the computer, from a viewer straight on the
/// agent ([InputEvent::Note]).
pub fn note_message(id: &str, text: &str) -> String {
    format!("J {}", serde_json::json!({ "id": id, "text": text }))
}

/// A chat message got here (either way: the viewer's to the agent, the
/// agent's to the viewer).
pub fn chat_ack(id: &str) -> String {
    format!("c {}", serde_json::json!({ "ack": id }))
}

/// The chat message [id], and every one before it, was shown to a person
/// (either way). Peers from before chat_live drop it.
pub fn chat_seen(id: &str) -> String {
    format!("c {}", serde_json::json!({ "seen": id }))
}

/// This side's person is typing, or stopped (either way): sent at most
/// every 3 s while typing; a receiver hides it 6 s after the last.
pub fn chat_typing(on: bool) -> String {
    format!("c {}", serde_json::json!({ "typing": on }))
}

/// A chat message from the viewer ([id] made by the viewer, the same when
/// it's sent again).
pub fn chat_from_viewer(id: &str, text: &str) -> String {
    format!("c {}", serde_json::json!({ "id": id, "text": text }))
}

pub fn ended_message(why: &str) -> String {
    format!("e {why}")
}

/// A viewer let in is let go again, because the computer couldn't share
/// its screen ([detail]: why, in the agent's words). Read as an ended
/// session by an app from before this was said.
pub fn no_screen_message(detail: &str) -> String {
    format!("e screen {}", detail.split_whitespace().collect::<Vec<_>>().join(" "))
}

/// How the connection to the viewer is doing, as the agent sees it (its
/// adapt.rs): sent every couple of seconds, and whenever the picture
/// changes to suit the network.
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct Quality {
    /// "good", "fair" or "poor".
    pub level: String,
    /// The round trip in ms, once it's known.
    pub rtt: Option<u32>,
    /// Packets lost lately, per thousand.
    pub loss: u32,
    /// The bitrate now, and with room for the whole picture (kbit/s).
    pub kbps: u32,
    pub full_kbps: u32,
    /// Frames a second now, and with room for them all.
    pub fps: u32,
    pub full_fps: u32,
    /// The longest side the network allows now, when it's what makes the
    /// picture smaller.
    pub side: Option<u32>,
    /// How the two ends reach each other: "lan", "internet" or "relay".
    pub path: String,
}

pub fn quality_message(q: &Quality) -> String {
    format!("q {}", serde_json::to_string(q).unwrap_or_default())
}

/// What the agent's computer is (see the agent's about.rs), sent once the
/// viewer is let in. Every field may be missing.
#[derive(Debug, Clone, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct About {
    /// An os-release ID ("arch", "ubuntu"), or "windows", "macos": which
    /// logo.
    pub id: Option<String>,
    /// "Arch Linux", "Ubuntu 24.04.1 LTS", "Windows 11 Pro".
    pub name: Option<String>,
    pub version: Option<String>,
    /// "Linux 7.2.7-arch1-1".
    pub kernel: Option<String>,
    pub arch: Option<String>,
    /// The computer's name on its network.
    pub host: Option<String>,
    /// "KDE Plasma 6.4.5".
    pub desktop: Option<String>,
    /// "Wayland", "X11".
    pub session: Option<String>,
    /// The graphics card: "AMD Radeon RX 5700 XT".
    pub gpu: Option<String>,
    /// How the picture is encoded: "H.264 on the graphics card (VAAPI)".
    pub encoder: Option<String>,
    /// The encoders sessions here last used, one per codec, by FFmpeg's
    /// name ("h264_nvenc", "hevc_vaapi"; Media Foundation in software is
    /// "h264_mf_software"): what the computer's page says it encodes with.
    pub video_encoder: Vec<String>,
    /// Files go either way, on a "files" channel the viewer opens now (an
    /// agent from before says nothing, and would take a second channel for
    /// its input one).
    pub files: bool,
    /// Game controllers held at the viewer can be plugged in here.
    pub gamepads: bool,
    /// The controller driver installed here, by version (Windows: ViGEmBus).
    pub gamepad_driver: Option<String>,
    /// What its agent can do about that driver when asked (its page on the
    /// server): "install" or "update"; nothing when it's up to date.
    pub gamepad_driver_action: Option<String>,
    /// The virtual display driver installed here, by version (Windows: the
    /// Virtual Display Driver; a viewer's display needs it).
    pub display_driver: Option<String>,
    /// What its agent can do about that driver when asked: "install" or
    /// "update"; nothing when it's up to date, or it can't (only the
    /// Windows service can).
    pub display_driver_action: Option<String>,
    /// Whether whoever's at the computer is told when a viewer connects
    /// and leaves (None: an agent from before that setting).
    pub connection_notices: Option<bool>,
    /// A virtual display can be made here for the viewer's screen ("V").
    pub virtual_display: bool,
    /// Chat with whoever's at the computer ("c").
    pub chat: bool,
    /// Chat says Sent, Seen and typing both ways ("c" with {"ack"} from
    /// the viewer, {"seen"} and {"typing"}): a viewer shows them only then.
    pub chat_live: bool,
    /// Pointer moves taken on a "moves" channel of their own, unordered
    /// and never resent, each numbered ("m x y n"): a lost one is replaced
    /// by the next instead of holding up the input behind it.
    pub moves: bool,
    /// Game Mode ("f").
    pub game_mode: bool,
    /// Blocking the keyboard and mouse at the computer ("B"), for this
    /// viewer: the computer can, and they're its owner or an admin.
    pub block_input: bool,
    /// Lock on Disconnect: the computer locks its session when the last
    /// viewer controlling it leaves. On the computer's page (from its agent):
    /// the computer's own default. To a viewer: this session's choice, said
    /// only to one who may change it ("X"), its owner or an admin with
    /// control, where the computer can lock. None: an agent from before
    /// this, or not for this viewer.
    pub lock_on_disconnect: Option<bool>,
    /// Run Command (the computer's page on the server, from its agent):
    /// whether Allow Run Command is on at the computer. None: an agent from
    /// before it, or a help session's, which never runs one.
    pub run_command: Option<bool>,
    /// What this viewer isn't allowed (it's been shared this computer with
    /// less than everything): "control" (pointer, keyboard, controllers),
    /// "files" or "clipboard". Empty: no limits. An agent from before says
    /// nothing, which is the same.
    pub limits: Vec<String>,
    /// It shows where a viewer that may only watch points ("u x y"), as a
    /// phone being helped does (which says so by its id, from before this)
    /// and a browser sharing its screen for help.
    pub points: bool,
    /// Strokes drawn by a viewer in Draw ("D") show at the computer, over
    /// everything: a see-through layer the agent makes (see its stage/), or
    /// a phone's overlay. False where none can be made (a system service on
    /// Wayland, no display); a viewer offers Draw only when it's true.
    pub draws: bool,
    /// The strokes shown at the computer are in the picture too (Linux, a
    /// phone, Windows before 10 2004): a viewer's own strokes are drawn by
    /// it only until the picture has them, and others' come from there. On
    /// Windows 10 2004 and later the layer is left out of the capture, so
    /// each viewer draws every stroke itself, from the wire.
    pub draws_in_picture: bool,
    /// Privacy Mode ("K") can be turned on here by this viewer. An agent
    /// from before says nothing of it (no privacy_why either).
    pub privacy: bool,
    /// Why it can't, as a word each viewer says in its own words: "windows"
    /// (before 10 version 2004), "service" (not installed as the service),
    /// "linux", "other" (another system), "off" (an admin turned it off on
    /// the server), "rights" (only its owner or an admin), "layer" (no page
    /// could be shown here). None when it can, and in a help session (not
    /// offered at all).
    pub privacy_why: Option<String>,
    /// The name Privacy Mode's page at the computer would show for this
    /// viewer ("Jay" in "Jay is working on this computer"), where it's
    /// offered; the viewer's confirm says the same. None from an agent
    /// from before it.
    pub privacy_name: Option<String>,
    /// Together: how many people may be on this computer at once (watching,
    /// one of them in control; "W", "U", "G", "A"). 0 from an agent from
    /// before it, which takes one viewer at a time.
    pub viewers: u8,
    /// Leave a Note ("J", or from the server): Some(true) where a note is
    /// kept and shown on a card at the computer once nobody's viewing;
    /// Some(false) where it can't be shown (no desktop the agent can draw
    /// on: a Linux system service, a browser being helped); None from an
    /// agent from before notes (a viewer says to update it).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub notes: Option<bool>,
    /// Follow Remote Cursor: it says which monitor its pointer is on ("F"),
    /// where its capture knows where the pointer is (X11, the desktop's
    /// portal, Windows; not DRM). None from an agent from before it (a
    /// viewer says to update it).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub follows_cursor: Option<bool>,
    /// Follow Remote Window Focus: it says which monitor the window in use
    /// is on ("F"), where it can tell (Windows, X11 with a window manager;
    /// not Wayland, which keeps windows to itself). None from an agent
    /// from before it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub follows_focus: Option<bool>,
    /// Port Forwarding (a "forward" channel the viewer opens, see
    /// crate::forward), for this viewer: "local" (to this computer only),
    /// "lan" (to other computers near it too), or why not, a word each
    /// viewer says in its own words ("off" at the computer, "rights": only
    /// its owner or an admin, "help": never in a help session). None from
    /// an agent from before it (a viewer says to update it).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub forwards: Option<String>,
    /// A pen at the viewer goes as a pen here ("i"): its pressure, tilt,
    /// eraser and barrel button reach drawing programs. None from an agent
    /// from before it (a viewer's pen is its mouse there, as it always was).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pen: Option<bool>,
    /// Why it can't, where it can't: "uinput" (Linux, the agent can't open
    /// /dev/uinput: not the system service, and no rule gives the user it),
    /// "windows" (before Windows 10 version 1809), "other" (another system).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pen_why: Option<String>,
    /// The session is recorded, and the recording kept on the computer's
    /// Periscope Server (Record Sessions): Some(true); None from an agent
    /// from before it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub recorded: Option<bool>,
    /// Remote Printing (the agent's print.rs), for this viewer: "on" (its
    /// printouts come on the files channel to one that asks), or why not,
    /// a word each viewer says in its own words ("off" at the computer,
    /// "rights": not one who may use files there, "setup": the printer
    /// isn't set up, "cups": Linux without CUPS, "service": a Windows
    /// install for one person, "other": no printer on that system yet).
    /// None from an agent from before it (a viewer says to update it).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub printing: Option<String>,
}

pub fn about_message(about: &About) -> String {
    format!("i {}", serde_json::to_string(about).unwrap_or_default())
}

/// Which screen (as `o n` numbers them: the monitors, then a virtual
/// display) the pointer is on and the window in use is on ("F c f", "-"
/// for not known), said when either changes: a viewer following one shows
/// that screen.
pub fn follow_message(cursor: Option<u16>, focus: Option<u16>) -> String {
    let say = |n: Option<u16>| n.map_or_else(|| "-".to_owned(), |n| n.to_string());
    format!("F {} {}", say(cursor), say(focus))
}

pub fn monitors_message(monitors: &[MonitorRect]) -> String {
    let list: Vec<String> = monitors
        .iter()
        .map(|m| format!("{} {} {} {}", m.x, m.y, m.width, m.height))
        .collect();
    format!("M {}", list.join(";"))
}

pub fn screen_size(width: u32, height: u32) -> String {
    format!("s {width} {height}")
}

/// The sign-in or lock screen is up where this agent can't show it, or not.
pub fn sign_in_screen_message(up: bool) -> String {
    format!("k {}", u8::from(up))
}

/// A pointer move's number ("m x y n"), when it has one: on the unordered
/// moves channel one can come after a newer, which is the one that counts.
pub fn move_number(line: &str) -> Option<u64> {
    let mut parts = line.split_ascii_whitespace();
    if parts.next()? != "m" {
        return None;
    }
    parts.nth(2)?.parse().ok()
}

/// Whether to take [line]: a numbered move only if it's newer than [last]
/// (which it then becomes); from the moves channel ([from_moves]) nothing
/// but moves.
pub fn fresh_input(line: &str, from_moves: bool, last: &mut u64) -> bool {
    match move_number(line) {
        Some(n) if n <= *last => false,
        Some(n) => {
            *last = n;
            true
        }
        None => !from_moves,
    }
}

pub fn parse_agent(msg: &str) -> Option<AgentMessage> {
    let mut parts = msg.split_ascii_whitespace();
    match parts.next()? {
        "i" => serde_json::from_str(msg.get(2..)?).ok().map(AgentMessage::About),
        "q" => serde_json::from_str(msg.get(2..)?).ok().map(AgentMessage::Quality),
        "e" => match parts.next()? {
            "screen" => Some(AgentMessage::NoScreen(msg.get(8..).unwrap_or_default().trim().to_owned())),
            why => Some(AgentMessage::Ended(why.to_owned())),
        },
        "c" => {
            let v: serde_json::Value = serde_json::from_str(msg.get(2..)?).ok()?;
            if let Some(id) = v["ack"].as_str() {
                Some(AgentMessage::ChatAck(id.to_owned()))
            } else if let Some(id) = v["seen"].as_str() {
                Some(AgentMessage::ChatSeen(id.to_owned()))
            } else if let Some(on) = v["typing"].as_bool() {
                Some(AgentMessage::ChatTyping(on))
            } else {
                serde_json::from_value(v).ok().map(AgentMessage::Chat)
            }
        }
        "k" => Some(AgentMessage::SignInScreen(parts.next()? == "1")),
        "W" => serde_json::from_str(msg.get(2..)?).ok().map(AgentMessage::People),
        "G" => serde_json::from_str(msg.get(2..)?).ok().map(AgentMessage::Goings),
        "U" => {
            let id = parts.next()?.parse().ok()?;
            let at = match (parts.next(), parts.next()) {
                (Some(x), Some(y)) => Some((
                    x.parse::<f32>().ok().filter(|v| v.is_finite())?.clamp(0.0, 1.0),
                    y.parse::<f32>().ok().filter(|v| v.is_finite())?.clamp(0.0, 1.0),
                )),
                _ => None,
            };
            Some(AgentMessage::PersonPointer { id, at })
        }
        "D" => draw_json(msg).map(AgentMessage::Draw),
        "H" => Some(AgentMessage::Handoff(parts.next()?.parse().ok().filter(|d| *d > 0)?)),
        "B" => Some(AgentMessage::InputBlock(match parts.next()? {
            "1" => InputBlock::On,
            "0" => InputBlock::Off,
            "t" => InputBlock::TakenBack,
            "x" => InputBlock::Refused(msg.get(4..).unwrap_or_default().trim().to_owned()),
            _ => return None,
        })),
        "K" => Some(AgentMessage::Privacy(match parts.next()? {
            "1" => Privacy::On,
            "0" => Privacy::Off,
            "t" => Privacy::EndedThere,
            "e" => Privacy::EndedAway,
            "s" => Privacy::Showing(parts.next()? == "1"),
            "x" => {
                let why = parts.next().unwrap_or("other").to_owned();
                let words = msg.get(4..).unwrap_or_default().trim().strip_prefix(why.as_str()).unwrap_or_default().trim().to_owned();
                Privacy::Refused { why, words }
            }
            _ => return None,
        })),
        "F" => {
            let screen = |p: Option<&str>| -> Option<Option<u16>> {
                match p? {
                    "-" => Some(None),
                    n => n.parse().ok().map(Some),
                }
            };
            Some(AgentMessage::Follow { cursor: screen(parts.next())?, focus: screen(parts.next())? })
        }
        "v" => Some(AgentMessage::VirtualDisplay(match parts.next() {
            Some(n) => Some(n.parse().ok()?),
            None => None,
        })),
        "p" => Some(AgentMessage::Pointer(match (parts.next(), parts.next()) {
            (Some(x), Some(y)) => Some((
                x.parse::<f32>().ok().filter(|v| v.is_finite())?,
                y.parse::<f32>().ok().filter(|v| v.is_finite())?,
            )),
            _ => None,
        })),
        "h" => Some(AgentMessage::Hello(match parts.next()? {
            "ok" => Hello::Ok,
            "ask" => Hello::Ask(
                parts
                    .next()
                    .unwrap_or_default()
                    .split(',')
                    .filter(|m| !m.is_empty())
                    .map(str::to_owned)
                    .collect(),
            ),
            "wait" => Hello::Wait,
            "enter" => Hello::Enter,
            "wrong" => Hello::Wrong,
            "busy" => {
                let flags = parts.next().and_then(|n| n.parse::<u8>().ok()).unwrap_or(0);
                Hello::Busy {
                    same: flags & 1 != 0,
                    locked: flags & 2 != 0,
                    who: msg.splitn(4, ' ').nth(3).map(name_from).unwrap_or_default(),
                    joinable: flags & 4 != 0,
                    manage: flags & 8 != 0,
                    one: flags & 16 != 0,
                }
            }
            _ => Hello::Denied,
        })),
        "s" => Some(AgentMessage::ScreenSize {
            width: parts.next()?.parse().ok()?,
            height: parts.next()?.parse().ok()?,
        }),
        "M" => {
            let rest = msg.get(2..)?;
            let mut list = Vec::new();
            for m in rest.split(';') {
                let n: Vec<u32> = m
                    .split_ascii_whitespace()
                    .map(str::parse)
                    .collect::<Result<_, _>>()
                    .ok()?;
                let [x, y, width, height] = n[..] else { return None };
                list.push(MonitorRect { x, y, width, height });
            }
            Some(AgentMessage::Monitors(list))
        }
        _ => None,
    }
}

/// A key's XT scancode in QEMU's form (extended keys as 0x80 | code, the
/// form the app's keyboard produces for VNC) as Linux's evdev code.
pub fn xt_to_evdev(keycode: u32) -> Option<i32> {
    match keycode {
        // Set 1 and evdev agree for every key without the 0xE0 prefix.
        1..=0x58 => Some(keycode as i32),
        0x9C => Some(96),  // Keypad Enter
        0x9D => Some(97),  // Right Ctrl
        0xB5 => Some(98),  // Keypad /
        0xB7 => Some(99),  // Print Screen
        0xB8 => Some(100), // Right Alt
        0xC7 => Some(102), // Home
        0xC8 => Some(103), // Up
        0xC9 => Some(104), // Page Up
        0xCB => Some(105), // Left
        0xCD => Some(106), // Right
        0xCF => Some(107), // End
        0xD0 => Some(108), // Down
        0xD1 => Some(109), // Page Down
        0xD2 => Some(110), // Insert
        0xD3 => Some(111), // Delete
        0xDB => Some(125), // Left Meta
        0xDC => Some(126), // Right Meta
        0xDD => Some(127), // Menu
        _ => None,
    }
}

pub const BTN_LEFT: i32 = 0x110;
pub const BTN_RIGHT: i32 = 0x111;
const BTN_MIDDLE: i32 = 0x112;
const BTN_SIDE: i32 = 0x113;
const BTN_EXTRA: i32 = 0x114;

/// A key by the browser's KeyboardEvent.code (the key's place on the
/// keyboard, whatever the layout) as Linux's evdev code.
pub fn evdev_key(code: &str) -> Option<i32> {
    if let Some(c) = code.strip_prefix("Key").filter(|c| c.len() == 1) {
        // evdev numbers letters by their place on a QWERTY keyboard.
        const LETTERS: &str = "abcdefghijklmnopqrstuvwxyz";
        const CODES: [i32; 26] = [
            30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22,
            47, 17, 45, 21, 44,
        ];
        let i = LETTERS.find(c.to_ascii_lowercase().chars().next()?)?;
        return Some(CODES[i]);
    }
    if let Some(d) = code.strip_prefix("Digit").and_then(|d| d.parse::<i32>().ok()) {
        return Some(if d == 0 { 11 } else { d + 1 });
    }
    if let Some(n) = code.strip_prefix('F').and_then(|n| n.parse::<i32>().ok()) {
        return match n {
            1..=10 => Some(58 + n),
            11 => Some(87),
            12 => Some(88),
            13..=24 => Some(183 + n - 13),
            _ => None,
        };
    }
    Some(match code {
        "Escape" => 1,
        "Minus" => 12,
        "Equal" => 13,
        "Backspace" => 14,
        "Tab" => 15,
        "BracketLeft" => 26,
        "BracketRight" => 27,
        "Enter" => 28,
        "ControlLeft" => 29,
        "Semicolon" => 39,
        "Quote" => 40,
        "Backquote" => 41,
        "ShiftLeft" => 42,
        "Backslash" => 43,
        "Comma" => 51,
        "Period" => 52,
        "Slash" => 53,
        "ShiftRight" => 54,
        "NumpadMultiply" => 55,
        "AltLeft" => 56,
        "Space" => 57,
        "CapsLock" => 58,
        "NumLock" => 69,
        "ScrollLock" => 70,
        "Numpad7" => 71,
        "Numpad8" => 72,
        "Numpad9" => 73,
        "NumpadSubtract" => 74,
        "Numpad4" => 75,
        "Numpad5" => 76,
        "Numpad6" => 77,
        "NumpadAdd" => 78,
        "Numpad1" => 79,
        "Numpad2" => 80,
        "Numpad3" => 81,
        "Numpad0" => 82,
        "NumpadDecimal" => 83,
        "IntlBackslash" => 86,
        "NumpadEnter" => 96,
        "ControlRight" => 97,
        "NumpadDivide" => 98,
        "PrintScreen" => 99,
        "AltRight" => 100,
        "Home" => 102,
        "ArrowUp" => 103,
        "PageUp" => 104,
        "ArrowLeft" => 105,
        "ArrowRight" => 106,
        "End" => 107,
        "ArrowDown" => 108,
        "PageDown" => 109,
        "Insert" => 110,
        "Delete" => 111,
        "Pause" => 119,
        "MetaLeft" => 125,
        "MetaRight" => 126,
        "ContextMenu" => 127,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_map_to_evdev() {
        assert_eq!(evdev_key("KeyA"), Some(30));
        assert_eq!(evdev_key("KeyZ"), Some(44));
        assert_eq!(evdev_key("KeyQ"), Some(16));
        assert_eq!(evdev_key("Digit1"), Some(2));
        assert_eq!(evdev_key("Digit0"), Some(11));
        assert_eq!(evdev_key("F1"), Some(59));
        assert_eq!(evdev_key("F12"), Some(88));
        assert_eq!(evdev_key("Enter"), Some(28));
        assert_eq!(evdev_key("Nonsense"), None);
    }

    #[test]
    fn a_browser_being_helped_hands_over_to_periscope_help() {
        assert_eq!(parse_agent("H 12"), Some(AgentMessage::Handoff(12)));
        assert_eq!(parse_agent("H"), None);
        assert_eq!(parse_agent("H x"), None);
        assert_eq!(parse_agent("H 0"), None);
        assert_eq!(parse_agent("e replaced"), Some(AgentMessage::Ended("replaced".to_owned())));
        assert_eq!(parse_agent(&no_screen_message("no monitor\nfound")), Some(AgentMessage::NoScreen("no monitor found".to_owned())));
        assert_eq!(parse_agent("e screen"), Some(AgentMessage::NoScreen(String::new())));
    }

    #[test]
    fn messages_parse() {
        assert_eq!(parse("m 0.5 1.5"), Some(InputEvent::Move { x: 0.5, y: 1.0 }));
        assert_eq!(
            parse("b 2 1"),
            Some(InputEvent::Button { code: BTN_RIGHT, down: true })
        );
        assert_eq!(parse("w 0 -3"), Some(InputEvent::Wheel { dx: 0, dy: -3 }));
        assert_eq!(
            parse("k KeyA 0"),
            Some(InputEvent::Key { code: 30, down: false })
        );
        assert_eq!(parse("x"), None);
        assert_eq!(parse("e 103 1"), Some(InputEvent::Key { code: 103, down: true }));
        assert_eq!(parse("e 0 1"), None);
        assert_eq!(parse("r 120"), Some(InputEvent::MaxRate(120)));
        assert_eq!(parse("r 0"), None);
        assert_eq!(parse("Q 3000"), Some(InputEvent::MaxBitrate(3000)));
        assert_eq!(parse("Q 0"), Some(InputEvent::MaxBitrate(0)));
        assert_eq!(parse("Q lots"), None);
        assert_eq!(parse("p 1"), Some(InputEvent::Paused(true)));
        assert_eq!(parse("p 0"), Some(InputEvent::Paused(false)));
        assert_eq!(parse("z 2560 1440"), Some(InputEvent::DisplaySize { width: 2560, height: 1440 }));
        assert_eq!(parse("z 0 1440"), None);
        assert_eq!(parse("d 3.5 -2"), Some(InputEvent::MoveBy { dx: 3.5, dy: -2.0 }));
        assert_eq!(
            parse("g 0 4097 0 -32767 100 0 0 255"),
            Some(InputEvent::Gamepad { pad: 0, buttons: 4097, sticks: [0, -32767, 100, 0], triggers: [0, 255] })
        );
        assert_eq!(parse("g 0 1 0 0"), None);
        assert_eq!(parse("G 1"), Some(InputEvent::GamepadGone(1)));
        assert_eq!(parse("V 2400 1080 2.625"), Some(InputEvent::VirtualDisplay(Some((2400, 1080, 2.625)))));
        assert_eq!(parse("V 0"), Some(InputEvent::VirtualDisplay(None)));
        assert_eq!(parse("L 1"), Some(InputEvent::Leaving(true)));
        assert_eq!(parse("L 2"), Some(InputEvent::Leaving(false)), "a page closing (maybe a reload)");
        assert_eq!(parse("R 1"), Some(InputEvent::Recording(true)));
        assert_eq!(parse("R 0"), Some(InputEvent::Recording(false)));
        assert_eq!(parse("B 1"), Some(InputEvent::BlockInput(true)));
        assert_eq!(parse("B 0"), Some(InputEvent::BlockInput(false)));
        assert_eq!(parse("K 1"), Some(InputEvent::Privacy(true)));
        assert_eq!(parse("K 0"), Some(InputEvent::Privacy(false)));
        assert_eq!(parse("X 1"), Some(InputEvent::LockOnLeave(true)));
        assert_eq!(parse("X 0"), Some(InputEvent::LockOnLeave(false)));
        assert_eq!(parse("f 1"), Some(InputEvent::GameMode(true)));
        assert_eq!(parse("f 0"), Some(InputEvent::GameMode(false)));
        assert_eq!(
            parse(&chat_from_viewer("a1", "hello\nthere")),
            Some(InputEvent::Chat { id: "a1".into(), text: "hello\nthere".into() })
        );
        assert_eq!(parse(&chat_ack("h1")), Some(InputEvent::ChatAck("h1".into())));
        assert_eq!(parse(&chat_seen("h2")), Some(InputEvent::ChatSeen("h2".into())));
        assert_eq!(parse(&chat_typing(true)), Some(InputEvent::ChatTyping(true)));
        // Leave a Note, straight on the agent: kept with its newlines; no id, no note.
        assert_eq!(parse(&note_message("n1", "Printer's updated.\nRestart later.")), Some(InputEvent::Note { id: "n1".into(), text: "Printer's updated.\nRestart later.".into() }));
        assert_eq!(parse("J {\"text\":\"hi\"}"), None);
        assert_eq!(parse("J {\"id\":\"\",\"text\":\"hi\"}"), None);
        // Something else in a "c" is nothing (a peer from later).
        assert_eq!(parse(r#"c {"reaction":"x"}"#), None);
        assert_eq!(parse("V 2400"), None);
        assert_eq!(parse("a 0"), Some(InputEvent::Sound(false)));
    }

    #[test]
    fn pens_parse() {
        let pen = |x, y, pressure, tilt_x, tilt_y, twist, flags| Some(InputEvent::Pen { x, y, pressure, tilt_x, tilt_y, twist, flags });
        assert_eq!(parse(&pen_message(0.25, 0.75, 512, -30, 45, 90, 3)), pen(0.25, 0.75, 512, -30, 45, 90, 3));
        // Hovering: no pressure, whatever was sent; touching is in range.
        assert_eq!(parse("i 0.5 0.5 800 0 0 0 1"), pen(0.5, 0.5, 0, 0, 0, 0, 1));
        assert_eq!(parse("i 0.5 0.5 800 0 0 0 2"), pen(0.5, 0.5, 800, 0, 0, 0, 3));
        // The eraser touching, with the barrel button.
        assert_eq!(parse("i 0.1 0.2 1024 0 0 0 15"), pen(0.1, 0.2, 1024, 0, 0, 0, 15));
        // Out of range: nothing held.
        assert_eq!(parse("i 0.5 0.5 0 0 0 0 0"), pen(0.5, 0.5, 0, 0, 0, 0, 0));
        assert_eq!(parse("i 0.5 0.5 0 0 0 0 12"), pen(0.5, 0.5, 0, 0, 0, 0, 0));
        // Kept in range.
        assert_eq!(parse("i 1.5 -1 5000 -120 120 725 3"), pen(1.0, 0.0, 1024, -90, 90, 5, 3));
        assert_eq!(parse("i 0.5 0.5 10 0 0 -90 3"), pen(0.5, 0.5, 10, 0, 0, 270, 3));
        // Short, or not numbers: nothing.
        assert_eq!(parse("i 0.5 0.5 10 0 0 0"), None);
        assert_eq!(parse("i 0.5 NaN 10 0 0 0 3"), None);
        assert_eq!(parse("i x 0.5 10 0 0 0 3"), None);
    }

    #[test]
    fn out_of_sight_a_pen_only_lets_go() {
        // A stroke, then lifted and gone in one frame: the lift and the
        // leaving go, the drawing doesn't.
        let frame = "i 0.1 0.1 500 0 0 0 3\ni 0.2 0.1 600 0 0 0 3\ni 0.2 0.1 0 0 0 0 1\ni 0.2 0.1 0 0 0 0 0";
        assert_eq!(pen_letting_go(frame).as_deref(), Some("i 0.2 0.1 0 0 0 0 1\ni 0.2 0.1 0 0 0 0 0"));
        // Only drawing (the eraser too): nothing.
        assert_eq!(pen_letting_go("i 0.1 0.1 500 0 0 0 3\ni 0.1 0.1 500 0 0 0 15"), None);
        // Touching without saying it's near is touching.
        assert_eq!(pen_letting_go("i 0.1 0.1 500 0 0 0 2"), None);
        assert_eq!(pen_letting_go(""), None);
        assert_eq!(pen_letting_go("i 0.1 0.1 0 0 0 0 x"), None);
    }

    /// Every line the viewers make (design/pen-cases.json, as the app's
    /// pen_logic.dart and the viewer's <pen-logic> make them) reads back
    /// as the same pen, and says the same again.
    #[test]
    fn pen_cases_parse() {
        let cases: serde_json::Value = serde_json::from_str(include_str!("../../../../design/pen-cases.json")).unwrap();
        let mut lines: Vec<String> = cases["line"].as_array().unwrap().iter().map(|c| c[1].as_str().unwrap().to_owned()).collect();
        for c in cases["batch"].as_array().unwrap() {
            lines.extend(c[2].as_array().unwrap().iter().map(|l| l.as_str().unwrap().to_owned()));
        }
        assert!(lines.len() > 20);
        for line in lines {
            let Some(InputEvent::Pen { x, y, pressure, tilt_x, tilt_y, twist, flags }) = parse(&line) else { panic!("{line}") };
            assert_eq!(pen_message(x, y, pressure, tilt_x, tilt_y, twist, flags), line);
        }
    }

    #[test]
    fn asking_to_be_let_in_parses() {
        assert_eq!(parse("P Pixel 11 Pro Fold"), Some(InputEvent::Pair("Pixel 11 Pro Fold".into())));
        assert_eq!(parse("N Laptop"), Some(InputEvent::Once("Laptop".into())));
        assert_eq!(
            parse_auth(&password_message("pa ss\u{0}word", true, "Phone")),
            Some(InputEvent::Password {
                password: "pa ss\u{0}word".into(),
                remember: true,
                name: "Phone".into()
            })
        );
        assert_eq!(parse_auth(&one_time_message("123 456 789")), Some(InputEvent::OneTime("123 456 789".into())));
        for h in [
            Hello::Ok,
            Hello::Ask(vec!["pair".into(), "once".into()]),
            Hello::Wait,
            Hello::Enter,
            Hello::Wrong,
            Hello::Denied,
            Hello::Busy { same: false, locked: false, who: "Alex (Chrome on Linux)".into(), joinable: false, manage: false, one: false },
            Hello::Busy { same: true, locked: false, who: "Alex".into(), joinable: true, manage: false, one: false },
            Hello::Busy { same: false, locked: true, who: "Alex".into(), joinable: false, manage: true, one: true },
        ] {
            assert_eq!(parse_agent(&hello_message(&h)), Some(AgentMessage::Hello(h)));
        }
    }

    #[test]
    fn the_computer_s_report_parses() {
        let about = About {
            id: Some("arch".into()),
            name: Some("Arch Linux".into()),
            desktop: Some("KDE Plasma 6.4.5".into()),
            ..Default::default()
        };
        assert_eq!(parse_agent(&about_message(&about)), Some(AgentMessage::About(about)));
    }

    #[test]
    fn the_connection_report_parses() {
        let q = Quality {
            level: "fair".into(),
            rtt: Some(84),
            loss: 12,
            kbps: 2600,
            full_kbps: 15000,
            fps: 30,
            full_fps: 60,
            side: None,
            path: "internet".into(),
        };
        assert_eq!(parse_agent(&quality_message(&q)), Some(AgentMessage::Quality(q)));
    }

    #[test]
    fn clipboard_text_keeps_its_lines() {
        let text = "one\ntwo\r\nthree";
        assert_eq!(parse_clipboard(&clipboard_message(text)).as_deref(), Some(text));
        assert_eq!(parse_clipboard(b"C...."), None);
    }

    #[test]
    fn a_move_older_than_the_last_is_dropped() {
        let mut last = 0;
        assert!(fresh_input("m 0.1 0.2 5", true, &mut last));
        assert_eq!(last, 5);
        // Overtaken on the unordered channel: dropped.
        assert!(!fresh_input("m 0.1 0.1 4", true, &mut last));
        // The move before a click, on the input channel, counts too.
        assert!(fresh_input("m 0.3 0.3 6", false, &mut last));
        assert!(!fresh_input("m 0.2 0.2 5", true, &mut last));
        // Only moves come on the moves channel; anything goes on input, and
        // an unnumbered move (an older viewer) always.
        assert!(!fresh_input("b 0 1", true, &mut last));
        assert!(fresh_input("b 0 1", false, &mut last));
        assert!(fresh_input("m 0.5 0.5", false, &mut last));
        assert_eq!(parse("m 0.5 0.25 9"), Some(InputEvent::Move { x: 0.5, y: 0.25 }));
    }

    #[test]
    fn agent_messages_parse() {
        assert_eq!(
            parse_agent(&screen_size(1920, 1080)),
            Some(AgentMessage::ScreenSize { width: 1920, height: 1080 })
        );
        assert_eq!(parse_agent("q"), None);
        assert_eq!(parse_agent("p 0.25 0.5"), Some(AgentMessage::Pointer(Some((0.25, 0.5)))));
        assert_eq!(parse_agent("p"), Some(AgentMessage::Pointer(None)));
        assert_eq!(parse_agent("v 2"), Some(AgentMessage::VirtualDisplay(Some(2))));
        assert_eq!(parse_agent("v"), Some(AgentMessage::VirtualDisplay(None)));
        assert_eq!(parse_agent(&follow_message(Some(1), None)), Some(AgentMessage::Follow { cursor: Some(1), focus: None }));
        assert_eq!(parse_agent("F - 2"), Some(AgentMessage::Follow { cursor: None, focus: Some(2) }));
        assert_eq!(parse_agent("F 1"), None);
        assert_eq!(parse_agent("F x 1"), None);
        assert_eq!(parse_agent(&sign_in_screen_message(true)), Some(AgentMessage::SignInScreen(true)));
        assert_eq!(parse_agent(&sign_in_screen_message(false)), Some(AgentMessage::SignInScreen(false)));
        for state in [InputBlock::On, InputBlock::Off, InputBlock::TakenBack, InputBlock::Refused("This computer can't block input.".into())] {
            assert_eq!(parse_agent(&input_block_message(&state)), Some(AgentMessage::InputBlock(state.clone())));
        }
        for state in [
            Privacy::On,
            Privacy::Off,
            Privacy::EndedThere,
            Privacy::EndedAway,
            Privacy::Showing(true),
            Privacy::Showing(false),
            Privacy::Refused { why: "windows".into(), words: "Privacy Mode needs Windows 10 (version 2004) or later.".into() },
        ] {
            assert_eq!(parse_agent(&privacy_message(&state)), Some(AgentMessage::Privacy(state.clone())));
        }
        assert_eq!(parse_agent("K x"), Some(AgentMessage::Privacy(Privacy::Refused { why: "other".into(), words: String::new() })));
        assert_eq!(parse_agent("K"), None);
        assert_eq!(parse_agent("k"), None);
        let m = ChatMessage { id: "b2".into(), from: "Ann".into(), text: "hi\nyou".into(), at: 5 };
        assert_eq!(parse_agent(&chat_message(&m)), Some(AgentMessage::Chat(m)));
        assert_eq!(parse_agent(&chat_ack("a1")), Some(AgentMessage::ChatAck("a1".into())));
        assert_eq!(parse_agent(&chat_seen("b2")), Some(AgentMessage::ChatSeen("b2".into())));
        assert_eq!(parse_agent(&chat_typing(true)), Some(AgentMessage::ChatTyping(true)));
        assert_eq!(parse_agent(&chat_typing(false)), Some(AgentMessage::ChatTyping(false)));
        assert_eq!(parse_agent("p x 1"), None);
        let monitors = vec![
            MonitorRect { x: 0, y: 0, width: 1920, height: 1080 },
            MonitorRect { x: 1920, y: 0, width: 1920, height: 1080 },
        ];
        assert_eq!(
            parse_agent(&monitors_message(&monitors)),
            Some(AgentMessage::Monitors(monitors))
        );
        assert_eq!(parse("o -1"), Some(InputEvent::ShowMonitor(None)));
        assert_eq!(parse("o 1"), Some(InputEvent::ShowMonitor(Some(1))));
    }

    #[test]
    fn cursors_round_trip() {
        let shape = CursorShape {
            width: 2,
            height: 1,
            hot_x: 1,
            hot_y: 0,
            rgba: vec![1, 2, 3, 4, 5, 6, 7, 8],
        };
        match parse_cursor(&cursor_message(Some(&shape))) {
            Some(CursorUpdate::Shape(s)) => assert_eq!((s.width, s.hot_x, s.rgba), (2, 1, shape.rgba)),
            other => panic!("{other:?}"),
        }
        assert!(matches!(parse_cursor(&cursor_message(None)), Some(CursorUpdate::Hidden)));
        assert!(parse_cursor(b"Cxx").is_none());
    }

    #[test]
    fn xt_scancodes_map_to_evdev() {
        assert_eq!(xt_to_evdev(0x1E), Some(30)); // A
        assert_eq!(xt_to_evdev(0x58), Some(88)); // F12
        assert_eq!(xt_to_evdev(0xC8), Some(103)); // Up
        assert_eq!(xt_to_evdev(0xDB), Some(125)); // Meta
        assert_eq!(xt_to_evdev(0), None);
    }

    /// Draw: a viewer's strokes kept as their JSON either way; anything
    /// that isn't an object, or too long, isn't taken; About says whether
    /// the computer shows them and whether the picture has them.
    #[test]
    fn draw_goes_both_ways() {
        let line = draw_message(r##"{"s":3,"t":"pen","c":"#e2b451","w":40,"p":[1200,3400,1210,3410]}"##);
        assert_eq!(parse(&line), Some(InputEvent::Draw(r##"{"s":3,"t":"pen","c":"#e2b451","w":40,"p":[1200,3400,1210,3410]}"##.to_owned())));
        assert_eq!(parse(r#"D {"clear":1}"#), Some(InputEvent::Draw(r#"{"clear":1}"#.to_owned())));
        assert_eq!(parse("D [1,2]"), None);
        assert_eq!(parse("D nope"), None);
        let long = format!(r#"D {{"p":[{}]}}"#, vec!["1"; DRAW_MOST].join(","));
        assert_eq!(parse(&long), None);
        let echo = r#"{"s":3,"t":"laser","p":[1,2],"from":"v1","name":"Sam"}"#;
        assert_eq!(parse_agent(&draw_message(echo)), Some(AgentMessage::Draw(echo.to_owned())));
        assert_eq!(drawn_by(r#"{"undo":2}"#, "v1", "Sam"), r#"{"from":"v1","name":"Sam","undo":2}"#);
        let about: About = serde_json::from_str(r#"{"draws":true,"draws_in_picture":true}"#).unwrap();
        assert!(about.draws && about.draws_in_picture);
        let old: About = serde_json::from_str("{}").unwrap();
        assert!(!old.draws && !old.draws_in_picture);
        assert!(!old.privacy && old.privacy_why.is_none(), "an agent from before says nothing of Privacy Mode");
    }
}

#[cfg(test)]
mod together_tests {
    use super::*;

    #[test]
    fn asks_of_the_people_on_a_computer_are_read() {
        assert_eq!(parse("A ask"), Some(InputEvent::Together(Together::Ask)));
        assert_eq!(parse("A take"), Some(InputEvent::Together(Together::Take)));
        assert_eq!(parse("A release"), Some(InputEvent::Together(Together::Release)));
        assert_eq!(parse("A give 3"), Some(InputEvent::Together(Together::Give(3))));
        assert_eq!(parse("A no 4"), Some(InputEvent::Together(Together::NotNow(4))));
        assert_eq!(parse("A remove 5"), Some(InputEvent::Together(Together::Remove(5))));
        assert_eq!(parse("A hand 6"), Some(InputEvent::Together(Together::HandOver(6))));
        assert_eq!(parse("A give"), None);
        assert_eq!(parse("A give x"), None);
        assert_eq!(parse("A dance"), None);
        for t in [Together::Ask, Together::Take, Together::Release, Together::Give(2), Together::NotNow(9), Together::Remove(1), Together::HandOver(7)] {
            assert_eq!(parse(&together_message(t)), Some(InputEvent::Together(t)));
        }
        assert_eq!(parse(POINT_GONE), Some(InputEvent::PointGone));
        assert_eq!(parse("u 0.5 0.25"), Some(InputEvent::Point { x: 0.5, y: 0.25 }));
    }

    #[test]
    fn busy_says_whether_it_may_join_and_old_lines_still_read() {
        let b = Hello::Busy { same: false, locked: false, who: "Sam Rivera (Chrome on Windows)".into(), joinable: true, manage: true, one: false };
        let line = hello_message(&b);
        assert_eq!(line, "h busy 12 Sam Rivera (Chrome on Windows)");
        assert_eq!(parse_agent(&line), Some(AgentMessage::Hello(b)));
        // From an agent before Together: neither.
        assert_eq!(
            parse_agent("h busy 2 Jay"),
            Some(AgentMessage::Hello(Hello::Busy { same: false, locked: true, who: "Jay".into(), joinable: false, manage: false, one: false }))
        );
    }

    #[test]
    fn people_pointers_and_goings_go_both_ways() {
        let p = People {
            you: 2,
            control: Some(1),
            manage: false,
            people: vec![
                Person { id: 1, name: "Sam".into(), device: Some("Chrome on Windows".into()), color: "#5fb4ff".into(), control: true, guest: false, manage: false, active: true },
                Person { id: 2, name: "Jodie".into(), device: None, color: "#f06a7e".into(), control: true, guest: false, manage: true, active: false },
            ],
            asks: vec![2],
            shown: Some(1),
            help: true,
        };
        assert_eq!(parse_agent(&people_message(&p)), Some(AgentMessage::People(p)));
        assert_eq!(parse_agent(&person_pointer_message(3, Some((0.25, 1.5)))), Some(AgentMessage::PersonPointer { id: 3, at: Some((0.25, 1.0)) }));
        assert_eq!(parse_agent(&person_pointer_message(3, None)), Some(AgentMessage::PersonPointer { id: 3, at: None }));
        assert_eq!(parse_agent("U x"), None);
        let g = Goings { e: "given".into(), id: Some(2), who: "Jodie".into(), by: Some("Sam".into()), what: None };
        assert_eq!(parse_agent(&goings_message(&g)), Some(AgentMessage::Goings(g)));
        // Missing fields are empty, not a refusal.
        assert_eq!(parse_agent("W {}"), Some(AgentMessage::People(People::default())));
    }
}
