//! Together: several people on one computer at once (up to
//! wire::PEOPLE_MOST), one of them in control and the others watching,
//! pointing and drawing. The stream loop (serve.rs) holds the connections;
//! this holds who's in control, who asked for it, and what's said to whom
//! as that changes (wire "G"), by the rules every viewer shows too
//! (design/together-cases.json; the web console's together.js, the app's
//! together_logic.dart):
//!
//! - The first person on, who may control the computer, is in control.
//!   Anyone after comes in watching; the computer's owner or an admin who
//!   says Take Over comes in with control (nobody's let go).
//! - Ask for Control asks whoever's in control (or gives it at once when
//!   nobody is); they answer Give Control or Not Now, or the ask goes after
//!   [ASK_FOR]. The owner or an admin takes it without asking.
//! - Whoever's in control gives it to anyone who may control, or lets it
//!   go; leaving lets it go too (nobody's in control until someone asks or
//!   takes it). A connection that drops and comes back within [KEPT_FOR]
//!   gets it back, if nobody took it meanwhile.
//! - Whoever's in control, the owner and admins remove people (never an
//!   owner or admin, unless they're one).

use std::time::{Duration, Instant};

use periscope_stream::wire::{Goings, Together};

use crate::joining::rights;

/// How long an ask for control waits for an answer.
pub const ASK_FOR: Duration = Duration::from_secs(30);

/// How long control is kept for whoever had it while their connection is
/// gone, for a network that drops for a moment.
pub const KEPT_FOR: Duration = Duration::from_secs(15);

/// How long someone's shown as active (the green dot) after their last
/// move, click or key.
pub const ACTIVE_FOR: Duration = Duration::from_millis(1500);

/// A person on the computer, as the rules see them.
#[derive(Debug, Clone)]
pub struct Seat {
    pub id: u32,
    /// Their name alone ("Sam", not "Sam (Chrome on Windows)").
    pub name: String,
    pub rights: u8,
}

impl Seat {
    fn may_control(&self) -> bool {
        self.rights & rights::CONTROL != 0
    }

    fn manages(&self) -> bool {
        rights::manages(self.rights)
    }
}

/// Who's to hear something.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum To {
    All,
    One(u32),
    AllBut(u32),
}

/// Something to say ("G"), to whom.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Out {
    pub to: To,
    pub g: Goings,
}

fn goings(e: &str, id: Option<u32>, who: &str, by: Option<&str>) -> Goings {
    Goings { e: e.to_owned(), id, who: who.to_owned(), by: by.map(str::to_owned), what: None }
}

/// Who's in control, and who asked.
#[derive(Debug, Default)]
pub struct Room {
    pub control: Option<u32>,
    /// Asks for control waiting for an answer: who, and since when.
    pub asks: Vec<(u32, Instant)>,
    /// Control kept for a connection that dropped (its key), until when.
    kept: Option<(String, Instant)>,
    /// Said to the server for Activity (crate::server sends them).
    pub for_server: Vec<Goings>,
    /// A help session (Get Help on a computer): Hand Over is offered.
    pub help: bool,
    /// Sent away just now (removed, or handed over), and said so: their
    /// leaving isn't said again as "left".
    told: Option<u32>,
}

fn find(seats: &[Seat], id: u32) -> Option<&Seat> {
    seats.iter().find(|s| s.id == id)
}

impl Room {
    fn say(&mut self, out: &mut Vec<Out>, to: To, g: Goings) {
        // Activity has every change of control, and asks.
        if !matches!(g.e.as_str(), "declined" | "unanswered" | "local") {
            self.for_server.push(g.clone());
        }
        out.push(Out { to, g });
    }

    /// Who may do what, for the rules here and every viewer's.
    pub fn may(&self, seats: &[Seat], actor: u32, t: Together) -> bool {
        let Some(me) = find(seats, actor) else { return false };
        let in_control = self.control == Some(actor);
        match t {
            Together::Ask => me.may_control() && !in_control,
            Together::Take => me.may_control() && !in_control && (me.manages() || self.control.is_none()),
            Together::Release => in_control,
            Together::Give(to) => {
                (in_control || me.manages()) && self.control != Some(to) && find(seats, to).is_some_and(Seat::may_control)
            }
            Together::NotNow(asker) => in_control && self.asks.iter().any(|(a, _)| *a == asker),
            Together::Remove(who) => {
                who != actor && (in_control || me.manages()) && find(seats, who).is_some_and(|t| !t.manages() || me.manages())
            }
            // A help session: whoever's in control, to another helper who
            // may control (Get Help on a computer).
            Together::HandOver(to) => {
                self.help && in_control && to != actor && find(seats, to).is_some_and(Seat::may_control)
            }
        }
    }

    /// [id] came in ([key], its device and tab), [seats] with it. With
    /// control: the first person on who may control, one whose control was
    /// kept through a drop, or its owner or an admin coming in with it.
    pub fn joined(&mut self, seats: &[Seat], id: u32, key: &str, with_control: bool, now: Instant) -> Vec<Out> {
        let mut out = Vec::new();
        let Some(me) = find(seats, id).cloned() else { return out };
        let kept = self.kept.take().filter(|(k, until)| k == key && now < *until);
        if self.control.is_none() && me.may_control() && (with_control || kept.is_some() || seats.len() == 1) {
            self.control = Some(id);
            if with_control && seats.len() > 1 {
                self.say(&mut out, To::All, goings("taken", Some(id), &me.name, None));
            }
        } else if with_control && me.may_control() && me.manages() {
            self.control = Some(id);
            self.asks.clear();
            self.say(&mut out, To::All, goings("taken", Some(id), &me.name, None));
        }
        if seats.len() > 1 && kept.is_none() {
            self.say(&mut out, To::AllBut(id), goings("joined", Some(id), &me.name, None));
        }
        out
    }

    /// [id] ([name], [key]) left, [seats] without them; [dropped]: its
    /// connection went without its person saying so.
    pub fn left(&mut self, seats: &[Seat], id: u32, name: &str, key: &str, dropped: bool, now: Instant) -> Vec<Out> {
        let mut out = Vec::new();
        self.asks.retain(|(a, _)| *a != id);
        let had = self.control == Some(id);
        if had {
            self.control = None;
            if dropped {
                self.kept = Some((key.to_owned(), now + KEPT_FOR));
            }
        }
        // Nobody left to tell: Activity's own session end says it. Sent
        // away (removed, handed over): that was said already.
        let told = self.told.take() == Some(id);
        if !seats.is_empty() && !told {
            self.say(&mut out, To::All, goings(if had { "nobody" } else { "left" }, Some(id), name, None));
        }
        out
    }

    /// [actor] asks [t] at [now]: what's said, and who's to go and how
    /// ("removed", or "handed": handed over, and leaving).
    pub fn asked(&mut self, seats: &[Seat], actor: u32, t: Together, now: Instant) -> (Vec<Out>, Option<(u32, &'static str)>) {
        let mut out = Vec::new();
        if !self.may(seats, actor, t) {
            logln!("together: {t:?} by person {actor} isn't theirs to ask");
            return (out, None);
        }
        let name = |id: u32| find(seats, id).map(|s| s.name.clone()).unwrap_or_default();
        let me = name(actor);
        // Whoever has control now changes hands: the kept one too.
        let taking = |room: &mut Room, out: &mut Vec<Out>, to: u32, e: &str, by: Option<&str>| {
            room.kept = None;
            room.control = Some(to);
            room.asks.retain(|(a, _)| *a != to);
            room.say(out, To::All, goings(e, Some(to), &name(to), by));
        };
        match t {
            Together::Ask => match self.control {
                None => taking(self, &mut out, actor, "taken", None),
                Some(c) => {
                    if !self.asks.iter().any(|(a, _)| *a == actor) {
                        self.asks.push((actor, now));
                    }
                    self.say(&mut out, To::One(c), goings("asks", Some(actor), &me, None));
                }
            },
            Together::Take => taking(self, &mut out, actor, "taken", None),
            Together::Give(to) => taking(self, &mut out, to, "given", Some(&me)),
            Together::Release => {
                self.control = None;
                self.kept = None;
                self.say(&mut out, To::All, goings("released", Some(actor), &me, None));
            }
            Together::NotNow(asker) => {
                self.asks.retain(|(a, _)| *a != asker);
                self.say(&mut out, To::One(asker), goings("declined", Some(actor), &me, None));
            }
            Together::Remove(who) => {
                self.say(&mut out, To::AllBut(who), goings("removed", Some(who), &name(who), Some(&me)));
                self.told = Some(who);
                return (out, Some((who, "removed")));
            }
            Together::HandOver(to) => {
                taking(self, &mut out, to, "handed", Some(&me));
                self.told = Some(actor);
                return (out, Some((actor, "handed")));
            }
        }
        (out, None)
    }

    /// Asks that waited too long go, said to who asked.
    pub fn tick(&mut self, now: Instant) -> Vec<Out> {
        let mut out = Vec::new();
        let late: Vec<u32> = self.asks.iter().filter(|(_, at)| now.duration_since(*at) >= ASK_FOR).map(|(a, _)| *a).collect();
        for a in late {
            self.asks.retain(|(x, _)| *x != a);
            self.say(&mut out, To::One(a), goings("unanswered", Some(a), "", None));
        }
        out
    }

    /// Someone at the computer used its mouse or keyboard ([what]): said
    /// to everyone, as [who] the computer knows them.
    pub fn local(&mut self, who: &str, what: &str) -> Vec<Out> {
        let mut out = Vec::new();
        let mut g = goings("local", None, who, None);
        g.what = Some(what.to_owned());
        self.say(&mut out, To::All, g);
        out
    }

    /// Whether the ask list or control changed by itself since [was].
    pub fn asks_ids(&self) -> Vec<u32> {
        self.asks.iter().map(|(a, _)| *a).collect()
    }
}

/// What's waiting for the server (Activity), from the stream loop.
static FOR_SERVER: std::sync::Mutex<Vec<Goings>> = std::sync::Mutex::new(Vec::new());

/// [g] for the server's Activity (the last 40 kept while it's away).
pub fn tell_server(g: Goings) {
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 40 {
        q.remove(0);
    }
    q.push(g);
}

/// What's waiting for the server, taken.
pub fn for_server() -> Vec<Goings> {
    std::mem::take(&mut *FOR_SERVER.lock().unwrap())
}

/// A person's own color, the same wherever they are (the web console's
/// draw.js colorFor, the app's draw_logic.dart): by their name.
pub fn color_for(name: &str) -> &'static str {
    const PALETTE: [&str; 6] = ["#e2b451", "#5fb4ff", "#f06a7e", "#3dd9a4", "#c58bff", "#ff9a52"];
    let mut h: u32 = 0x811c_9dc5;
    for b in name.trim().to_lowercase().bytes() {
        h ^= u32::from(b);
        h = h.wrapping_mul(0x0100_0193);
    }
    PALETTE[(h % PALETTE.len() as u32) as usize]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seat(id: u32, name: &str, r: u8) -> Seat {
        Seat { id, name: name.into(), rights: r }
    }

    const OWNER: u8 = rights::ALL | rights::MANAGE;
    const SHARE: u8 = rights::ALL;
    const GUEST: u8 = 0;

    fn said(out: &[Out]) -> Vec<(To, String, String)> {
        out.iter().map(|o| (o.to, o.g.e.clone(), o.g.who.clone())).collect()
    }

    #[test]
    fn the_first_on_controls_and_the_rest_watch() {
        let now = Instant::now();
        let mut r = Room::default();
        let mut seats = vec![seat(1, "Sam", SHARE)];
        assert!(r.joined(&seats, 1, "k1", false, now).is_empty());
        assert_eq!(r.control, Some(1));
        seats.push(seat(2, "Jodie", SHARE));
        assert_eq!(said(&r.joined(&seats, 2, "k2", false, now)), [(To::AllBut(2), "joined".into(), "Jodie".into())]);
        assert_eq!(r.control, Some(1));
        // A guest first on watches: they may not control.
        let mut g = Room::default();
        g.joined(&[seat(5, "Guest", GUEST)], 5, "k5", false, now);
        assert_eq!(g.control, None);
    }

    #[test]
    fn asking_waits_for_an_answer_and_nobody_in_control_gives_it_at_once() {
        let now = Instant::now();
        let mut r = Room::default();
        let seats = vec![seat(1, "Sam", SHARE), seat(2, "Jodie", SHARE), seat(3, "Guest", GUEST)];
        r.control = Some(1);
        let (out, _) = r.asked(&seats, 2, Together::Ask, now);
        assert_eq!(said(&out), [(To::One(1), "asks".into(), "Jodie".into())]);
        assert_eq!(r.asks_ids(), [2]);
        // A guest can't ask.
        assert!(r.asked(&seats, 3, Together::Ask, now).0.is_empty());
        // Not Now, by whoever's in control only.
        assert!(r.asked(&seats, 2, Together::NotNow(2), now).0.is_empty());
        let (out, _) = r.asked(&seats, 1, Together::NotNow(2), now);
        assert_eq!(said(&out), [(To::One(2), "declined".into(), "Sam".into())]);
        assert!(r.asks.is_empty());
        // Asked again and given.
        r.asked(&seats, 2, Together::Ask, now);
        let (out, _) = r.asked(&seats, 1, Together::Give(2), now);
        assert_eq!(out[0].g.by.as_deref(), Some("Sam"));
        assert_eq!(said(&out), [(To::All, "given".into(), "Jodie".into())]);
        assert_eq!(r.control, Some(2));
        assert!(r.asks.is_empty());
        // Let go: nobody; then asking takes it at once.
        let (out, _) = r.asked(&seats, 2, Together::Release, now);
        assert_eq!(said(&out), [(To::All, "released".into(), "Jodie".into())]);
        assert_eq!(r.control, None);
        let (out, _) = r.asked(&seats, 1, Together::Ask, now);
        assert_eq!(said(&out), [(To::All, "taken".into(), "Sam".into())]);
        assert_eq!(r.control, Some(1));
    }

    #[test]
    fn an_unanswered_ask_goes_after_its_time() {
        let now = Instant::now();
        let mut r = Room { control: Some(1), ..Room::default() };
        let seats = vec![seat(1, "Sam", SHARE), seat(2, "Jodie", SHARE)];
        r.asked(&seats, 2, Together::Ask, now);
        assert!(r.tick(now + Duration::from_secs(29)).is_empty());
        assert_eq!(said(&r.tick(now + ASK_FOR)), [(To::One(2), "unanswered".into(), String::new())]);
        assert!(r.asks.is_empty());
    }

    #[test]
    fn the_owner_takes_without_asking_and_only_they_or_the_controller_remove() {
        let now = Instant::now();
        let mut r = Room { control: Some(1), ..Room::default() };
        let seats = vec![seat(1, "Sam", SHARE), seat(2, "Jay", OWNER), seat(3, "Guest", GUEST)];
        // A share's person can't take while someone's in control.
        assert!(!r.may(&seats, 3, Together::Take));
        let (out, _) = r.asked(&seats, 2, Together::Take, now);
        assert_eq!(said(&out), [(To::All, "taken".into(), "Jay".into())]);
        assert_eq!(r.control, Some(2));
        // Sam, watching now, removes nobody; the owner removes the guest.
        assert!(r.asked(&seats, 1, Together::Remove(3), now).1.is_none());
        let (out, gone) = r.asked(&seats, 2, Together::Remove(3), now);
        assert_eq!(gone, Some((3, "removed")));
        assert_eq!(said(&out), [(To::AllBut(3), "removed".into(), "Guest".into())]);
        // Their going isn't said again as "left"; the next one's is.
        assert!(r.left(&seats[..2], 3, "Guest", "k3", false, now).is_empty());
        assert_eq!(said(&r.left(&seats[..1], 2, "Jodie", "k2", false, now)).len(), 1);
        // Nobody removes themselves, and whoever's in control never the owner.
        assert!(!r.may(&seats, 2, Together::Remove(2)));
        r.control = Some(1);
        assert!(r.may(&seats, 1, Together::Remove(3)));
        assert!(!r.may(&seats, 1, Together::Remove(2)));
        // Control is never given to a guest.
        assert!(!r.may(&seats, 1, Together::Give(3)));
    }

    #[test]
    fn a_helper_in_control_hands_over_and_leaves_only_in_a_help_session() {
        let now = Instant::now();
        let mut r = Room { control: Some(1), ..Room::default() };
        let seats = vec![seat(1, "Sam", SHARE), seat(2, "Jodie", SHARE), seat(3, "Guest", GUEST)];
        r.help = true;
        // Only whoever's in control, and only to one who may control.
        assert!(!r.may(&seats, 2, Together::HandOver(1)));
        assert!(!r.may(&seats, 1, Together::HandOver(3)));
        assert!(!r.may(&seats, 1, Together::HandOver(1)));
        let (out, gone) = r.asked(&seats, 1, Together::HandOver(2), now);
        assert_eq!(said(&out), [(To::All, "handed".into(), "Jodie".into())]);
        assert_eq!(out[0].g.by.as_deref(), Some("Sam"));
        assert_eq!(gone, Some((1, "handed")));
        assert_eq!(r.control, Some(2));
        // Sam going isn't said again as "left".
        assert!(r.left(&seats[1..], 1, "Sam", "k1", false, now).is_empty());
        r.help = false;
        // Not a help session: there's no handing over (Give Control is).
        assert!(!r.may(&seats, 2, Together::HandOver(1)));
    }

    #[test]
    fn leaving_with_control_leaves_nobody_in_control_but_a_drop_gets_it_back() {
        let now = Instant::now();
        let mut r = Room { control: Some(1), ..Room::default() };
        let rest = vec![seat(2, "Jodie", SHARE)];
        assert_eq!(said(&r.left(&rest, 1, "Sam", "k1", true, now)), [(To::All, "nobody".into(), "Sam".into())]);
        assert_eq!(r.control, None);
        // Back within moments: control again, without a "joined".
        let seats = vec![seat(2, "Jodie", SHARE), seat(4, "Sam", SHARE)];
        assert!(r.joined(&seats, 4, "k1", false, now + Duration::from_secs(5)).is_empty());
        assert_eq!(r.control, Some(4));
        // Left on purpose: nothing kept.
        let mut r = Room { control: Some(1), ..Room::default() };
        r.left(&rest, 1, "Sam", "k1", false, now);
        r.joined(&seats, 4, "k1", false, now);
        assert_eq!(r.control, None);
        // A watcher leaving is only "left".
        let mut r = Room { control: Some(2), ..Room::default() };
        assert_eq!(said(&r.left(&rest, 1, "Sam", "k1", false, now)), [(To::All, "left".into(), "Sam".into())]);
    }

    #[test]
    fn take_over_by_the_owner_comes_in_with_control() {
        let now = Instant::now();
        let mut r = Room { control: Some(1), ..Room::default() };
        let seats = vec![seat(1, "Sam", SHARE), seat(2, "Jay", OWNER)];
        let out = r.joined(&seats, 2, "k2", true, now);
        assert_eq!(r.control, Some(2));
        assert_eq!(said(&out), [(To::All, "taken".into(), "Jay".into()), (To::AllBut(2), "joined".into(), "Jay".into())]);
        // Someone else's Take Over (not the owner) comes in watching.
        let mut r = Room { control: Some(1), ..Room::default() };
        let seats = vec![seat(1, "Sam", SHARE), seat(3, "Ann", SHARE)];
        r.joined(&seats, 3, "k3", true, now);
        assert_eq!(r.control, Some(1));
    }

    #[test]
    fn colors_are_the_ones_drawing_uses() {
        // design/draw-cases.json's.
        assert_eq!(color_for("Jodie"), "#f06a7e");
        assert_eq!(color_for("jodie "), "#f06a7e");
        assert_eq!(color_for("Sam Rivera"), "#5fb4ff");
        assert_eq!(color_for("Guest"), "#3dd9a4");
        assert_eq!(color_for(""), "#5fb4ff");
        assert_eq!(color_for("Zoë"), "#c58bff");
        assert_eq!(color_for("Help Desk 3"), "#e2b451");
    }
}
