//! The chat card at the computer: a small window the agent draws itself
//! (egui, on the CPU, see raster.rs), bottom right, above other windows
//! where the desktop allows it, that never takes the keyboard by itself.
//! It opens on the first message from the viewer, holds the whole
//! conversation with a reply box, minimizes to a pill with the latest line
//! and how many are unread (which new messages update, rather than open
//! the card again), and closes a few seconds after the viewer leaves,
//! saying so.
//!
//! A Windows service has no window in the person's session: their tray
//! (which runs there) holds the card, following the service's conversation
//! (see remote.rs). Where no window can be made at all (no desktop
//! session), the notification and the chat page stand in (see serve.rs).

#[cfg(target_os = "linux")]
mod kwin;
mod present;
pub mod raster;
pub mod remote;
mod sound;
pub mod ui;
mod window;

use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;

use winit::event_loop::EventLoopProxy;

use crate::chat::Chat;
use window::Wake;

/// How sure it is that the person here sees a new message.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Shown {
    /// On the card, which this desktop keeps above other windows.
    Surely,
    /// On the card, which may be behind other windows (Wayland desktops
    /// other than KDE Plasma and GNOME place and stack it themselves).
    Maybe,
    /// No card here: the notification is all there is.
    No,
}

enum Avail {
    NotYet,
    Running { proxy: EventLoopProxy<Wake>, keeps_above: bool },
    Gone,
}

/// Where the card's conversation is: the agent's own, or a service's
/// (the card in its tray, see remote.rs).
#[derive(Clone)]
pub enum Source {
    Here(Chat),
    Service(Arc<remote::Remote>),
}

impl Source {
    pub fn view(&self) -> ui::View {
        match self {
            Self::Here(chat) => {
                let c = chat.lock().unwrap();
                ui::View {
                    name: c.viewer_name.clone().unwrap_or_else(|| "Viewer".to_owned()),
                    device: c.device.clone(),
                    connected: c.connected,
                    messages: c.messages.clone(),
                    delivery: c.delivery(),
                    typing: c.typing_now(Instant::now()),
                    unread: c.unread,
                }
            }
            Self::Service(r) => r.view(),
        }
    }

    /// Shown to the person: read.
    pub fn shown(&self) {
        match self {
            Self::Here(chat) => chat.lock().unwrap().shown(),
            Self::Service(r) => r.shown(),
        }
    }

    pub fn send(&self, text: &str) {
        match self {
            Self::Here(chat) => {
                chat.lock().unwrap().from_here(text);
            }
            Self::Service(r) => r.send(text),
        }
    }

    pub fn typing(&self, has_text: bool, now: Instant) {
        match self {
            Self::Here(chat) => chat.lock().unwrap().typing(has_text, now),
            Self::Service(r) => r.typing(has_text, now),
        }
    }

    pub fn typing_until(&self) -> Option<Instant> {
        match self {
            Self::Here(chat) => chat.lock().unwrap().typing_until(),
            Self::Service(r) => r.typing_until(),
        }
    }

    /// The notes to show now (crate::notes): none while someone's viewing.
    pub fn notes(&self) -> Vec<ui::NoteView> {
        match self {
            Self::Here(_) if crate::notes::viewing() => Vec::new(),
            Self::Here(_) => crate::notes::waiting().into_iter().map(ui::NoteView::from).collect(),
            Self::Service(r) => r.notes(),
        }
    }

    /// Got It on the note [id].
    pub fn note_read(&self, id: &str) {
        match self {
            Self::Here(_) => crate::notes::read(id),
            Self::Service(r) => r.note_read(id),
        }
    }

    /// Whether the viewer is connected, and whether the conversation is over.
    pub fn state(&self) -> (bool, bool) {
        match self {
            Self::Here(chat) => {
                let c = chat.lock().unwrap();
                (c.connected, c.viewer_name.is_none() && c.messages.is_empty())
            }
            Self::Service(r) => r.state(),
        }
    }
}

struct Shared {
    chat: Source,
    sound: fn() -> bool,
    avail: Mutex<Avail>,
}

static CARD: OnceLock<Shared> = OnceLock::new();

/// The card for [chat], with [sound] saying whether a new message plays
/// the soft sound. Nothing opens until a message arrives (or the tray's
/// Chat asks), so an agent with no desktop starts as before.
pub fn init(chat: Chat, sound: fn() -> bool) {
    if CARD.set(Shared { chat: Source::Here(chat), sound, avail: Mutex::new(Avail::NotYet) }).is_ok() {
        crate::chat::on_change(|| {
            wake(Wake::Changed);
        });
    }
}

/// The card for a Windows service's conversation, in the tray of whoever
/// sits at the computer (`periscope-agent tray`): it follows the service
/// on [port], and opens as the agent's own does.
#[cfg_attr(not(windows), allow(dead_code))]
pub fn init_service(port: u16) {
    let remote = remote::start(port);
    let _ = CARD.set(Shared { chat: Source::Service(remote), sound: remote::sound, avail: Mutex::new(Avail::NotYet) });
}

pub(crate) fn wake(w: Wake) -> bool {
    let Some(s) = CARD.get() else { return false };
    match &*s.avail.lock().unwrap() {
        Avail::Running { proxy, .. } => proxy.send_event(w).is_ok(),
        _ => false,
    }
}

/// Whether a note can be shown at this computer (About::notes): the card
/// can be made here, or a Windows service's tray holds it for whoever
/// signs in.
pub fn possible_here() -> bool {
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return true;
    }
    impossible().is_none() && !CARD.get().is_some_and(|s| matches!(*s.avail.lock().unwrap(), Avail::Gone))
}

/// The notes changed, or whether someone's viewing did: the card shows
/// them (started for them if it has to be, when there's one to show), or
/// puts them away. A Windows service's tray hears it from card_state.
pub fn notes_changed() {
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return;
    }
    let Some(s) = CARD.get() else { return };
    if s.chat.notes().is_empty() {
        wake(Wake::Notes);
    } else if running().is_some() {
        wake(Wake::Notes);
    }
}

/// Why no card can be made here, when that's plain without trying.
fn impossible() -> Option<&'static str> {
    if std::env::var_os("PERISCOPE_NO_CHAT_CARD").is_some() {
        return Some("turned off (PERISCOPE_NO_CHAT_CARD)");
    }
    #[cfg(target_os = "linux")]
    if std::env::var_os("DISPLAY").is_none() && std::env::var_os("WAYLAND_DISPLAY").is_none() {
        return Some("no desktop session here (no DISPLAY or WAYLAND_DISPLAY)");
    }
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return Some("the service has no window in a person's session");
    }
    None
}

/// The card's thread, started the first time: whether the desktop keeps it
/// above other windows, or None when there's no card here (said once in
/// the log, with why).
fn running() -> Option<bool> {
    let s = CARD.get()?;
    let mut avail = s.avail.lock().unwrap();
    match &*avail {
        Avail::Running { keeps_above, .. } => Some(*keeps_above),
        Avail::Gone => None,
        Avail::NotYet => {
            if let Some(why) = impossible() {
                logln!("no chat card: {why}; chat messages show as notifications");
                *avail = Avail::Gone;
                return None;
            }
            match window::start(s.chat.clone(), s.sound) {
                Ok((proxy, keeps_above)) => {
                    logln!("chat card ready{}", if keeps_above { "" } else { " (this desktop may put it behind other windows)" });
                    *avail = Avail::Running { proxy, keeps_above };
                    Some(keeps_above)
                }
                Err(e) => {
                    logln!("no chat card: {e:#}; chat messages show as notifications");
                    *avail = Avail::Gone;
                    None
                }
            }
        }
    }
}

/// A new message from the viewer: the card opens without taking the
/// keyboard (or comes back from its pill), with the soft sound.
pub fn arrived() -> Shown {
    // A service: the card is in the tray of whoever sits here, when theirs
    // is following the conversation (see remote.rs).
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return if crate::settings::card_client_here() { Shown::Surely } else { Shown::No };
    }
    match running() {
        Some(keeps_above) if wake(Wake::Arrived) => {
            if keeps_above {
                Shown::Surely
            } else {
                Shown::Maybe
            }
        }
        _ => Shown::No,
    }
}

/// The person here asked for the conversation (the tray's Chat, a
/// notification's Open): the card, with the keyboard in its reply box.
/// False when there's no card here.
pub fn open() -> bool {
    running().is_some() && wake(Wake::Open)
}

/// The card's event loop ended (the desktop went): no card from now on.
fn stopped() {
    if let Some(s) = CARD.get() {
        *s.avail.lock().unwrap() = Avail::Gone;
    }
}

/// The card's window couldn't be made: the notifications stand in.
fn failed() {
    stopped();
}

#[cfg(test)]
/// The card laid out and drawn off screen, at [scale] pixels per point:
/// for the tests and for pictures of it. [minimized]: the pill.
pub fn render(view: &ui::View, minimized: bool, draft: &str, scale: f32, time: f64) -> raster::Canvas {
    render_in(view, minimized, draft, scale, time, [0.0; 4])
}

#[cfg(test)]
/// The same in a window with [room] around it for its shadow, drawn there
/// as the card's window draws it.
pub fn render_in(view: &ui::View, minimized: bool, draft: &str, scale: f32, time: f64, room: [f32; 4]) -> raster::Canvas {
    let ctx = egui::Context::default();
    ui::setup(&ctx);
    let mut canvas = raster::Canvas::default();
    let mut draft = draft.to_owned();
    let mut size = egui::vec2(if minimized { ui::pill_width(&ctx, view) } else { ui::WIDTH }, if minimized { ui::PILL_HEIGHT } else { ui::MOST_HEIGHT });
    // A few passes: the fonts load in the first, and the card's height
    // follows what it shows.
    for pass in 0..4 {
        if minimized {
            size.x = ui::pill_width(&ctx, view);
        }
        let window = size + egui::vec2(room[0] + room[2], room[1] + room[3]);
        let card = egui::Rect::from_min_size(egui::pos2(room[0], room[1]), size);
        let mut input = egui::RawInput {
            screen_rect: Some(egui::Rect::from_min_size(egui::Pos2::ZERO, window)),
            time: Some(time),
            ..Default::default()
        };
        input.viewports.entry(egui::ViewportId::ROOT).or_default().native_pixels_per_point = Some(scale);
        let mut wants = size.y;
        let mut output = ctx.run_ui(input, |ui| {
            let out = ui
                .scope_builder(egui::UiBuilder::new().max_rect(card), |ui| if minimized { ui::pill(ui, view) } else { ui::card(ui, view, &mut draft, time) })
                .inner;
            wants = out.wants;
        });
        let (w, h) = ((window.x * scale).round() as usize, (window.y * scale).round() as usize);
        canvas.begin(w, h);
        canvas.set_textures(&mut output.textures_delta);
        let primitives = ctx.tessellate(std::mem::take(&mut output.shapes), output.pixels_per_point);
        canvas.paint(&primitives, output.pixels_per_point);
        canvas.free_textures(&mut output.textures_delta);
        if room != [0.0; 4] {
            let spec = if minimized { ui::PILL_SHADOW } else { ui::CARD_SHADOW };
            let px = (card.min.x * scale, card.min.y * scale, card.width() * scale, card.height() * scale);
            raster::Shadow::default().draw(&mut canvas, px, spec.radius * scale, spec.y * scale, spec.blur * scale, spec.alpha);
        }
        if pass >= 1 && (wants - size.y).abs() < 0.5 {
            break;
        }
        size.y = wants;
    }
    canvas
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::chat::{Delivery, Message};

    pub(crate) fn sample(delivery: Option<Delivery>, typing: bool) -> ui::View {
        let m = |id: &str, here: bool, text: &str, at: u64| Message {
            id: id.into(),
            from: if here { "Sam".into() } else { "Jodie Rivera".into() },
            here,
            text: text.into(),
            at,
            sent: true,
        };
        ui::View {
            name: "Jodie Rivera".into(),
            device: Some("Jodie's Tab S9 Ultra".into()),
            connected: true,
            messages: vec![
                m("a", false, "Hey, I'm on your screen now. Can you save what you're working on? I need to restart for the update.", 1_765_403_000),
                m("b", true, "One sec, saving now", 1_765_403_060),
            ],
            delivery,
            typing,
            unread: 0,
        }
    }

    /// The card drawn: something on it, its corners left clear.
    #[test]
    fn the_card_draws_with_round_corners() {
        let canvas = render(&sample(Some(Delivery::Seen), true), false, "", 1.0, 0.3);
        assert_eq!(canvas.width, 320);
        assert!(canvas.height >= ui::LEAST_HEIGHT as usize && canvas.height <= ui::MOST_HEIGHT as usize);
        assert_eq!(canvas.pixels[0][3], 0, "the corner is clear");
        let middle = canvas.pixels[canvas.height / 2 * canvas.width + 160];
        assert_eq!(middle[3], 255, "the card is solid");
        let pill = render(&ui::View { unread: 2, ..sample(None, false) }, true, "", 1.0, 0.0);
        assert_eq!(pill.height, ui::PILL_HEIGHT as usize);
        assert!(pill.width > 100 && pill.width < 320);
    }

    /// The shadow is drawn in the room around the card, fades out before
    /// the window's edge, and shows at the card's round corners.
    #[test]
    fn the_shadow_fits_its_room() {
        for minimized in [false, true] {
            let c = render_in(&ui::View { unread: 1, ..sample(None, false) }, minimized, "", 1.0, 0.0, ui::SHADOW_ROOM);
            let [l, t, r, b] = ui::SHADOW_ROOM.map(|v| v as usize);
            let a = |x: usize, y: usize| c.pixels[y * c.width + x][3];
            let edge = (0..c.width).flat_map(|x| [a(x, 0), a(x, c.height - 1)]).chain((0..c.height).flat_map(|y| [a(0, y), a(c.width - 1, y)]));
            assert!(edge.max().unwrap() <= 3, "the shadow ends inside the window");
            let (card_w, card_h) = (c.width - l - r, c.height - t - b);
            // Below the card, in the middle: its shadow, darkest near it.
            let below = a(l + card_w / 2, t + card_h + 2);
            assert!(below > 40, "a shadow under the card ({below})");
            assert!(a(l + card_w / 2, t + card_h + 2) > a(l + card_w / 2, t + card_h + b / 2));
            // A round corner, clear on the card, shows the shadow there.
            assert!(a(l + card_w - 1, t + card_h - 1) > 0 && a(l + card_w - 1, t + card_h - 1) < 255);
            // Nothing in the window's corner, far from it.
            assert_eq!(a(0, 0), 0);
        }
    }

    /// Pictures of the card (PERISCOPE_CARD_PNG=dir), to look at.
    #[test]
    #[ignore]
    fn pictures() {
        let dir = std::path::PathBuf::from(std::env::var("PERISCOPE_CARD_PNG").expect("PERISCOPE_CARD_PNG=dir"));
        let save = |name: &str, c: &raster::Canvas| {
            let file = std::fs::File::create(dir.join(name)).unwrap();
            let mut enc = png::Encoder::new(std::io::BufWriter::new(file), c.width as u32, c.height as u32);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            let mut w = enc.write_header().unwrap();
            // Unpremultiplied, as PNG keeps it.
            let data: Vec<u8> = c
                .pixels
                .iter()
                .flat_map(|p| {
                    let a = p[3];
                    if a == 0 { [0, 0, 0, 0] } else { [0, 1, 2].map(|k| (u16::from(p[k]) * 255 / u16::from(a)) as u8).into_iter().chain([a]).collect::<Vec<_>>().try_into().unwrap() }
                })
                .collect();
            w.write_image_data(&data).unwrap();
        };
        for scale in [1.0, 2.0] {
            save(&format!("card-seen-typing@{scale}.png"), &render(&sample(Some(Delivery::Seen), true), false, "", scale, 0.3));
            save(&format!("card-sending@{scale}.png"), &render(&sample(Some(Delivery::Sending), false), false, "Thanks, restarting", scale, 0.0));
            save(&format!("pill@{scale}.png"), &render(&ui::View { unread: 2, ..sample(None, false) }, true, "", scale, 0.0));
            let gone = ui::View { connected: false, ..sample(Some(Delivery::Sent), false) };
            save(&format!("card-gone@{scale}.png"), &render(&gone, false, "", scale, 0.0));
            save(&format!("card-shadow@{scale}.png"), &render_in(&sample(Some(Delivery::Seen), false), false, "", scale, 0.0, ui::SHADOW_ROOM));
            save(&format!("pill-shadow@{scale}.png"), &render_in(&ui::View { unread: 2, ..sample(None, false) }, true, "", scale, 0.0, ui::SHADOW_ROOM));
        }
    }
}
