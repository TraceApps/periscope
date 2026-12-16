//! The card's window: winit's event loop on a thread of its own, started
//! the first time the card is wanted, for the rest of the agent's life
//! (winit makes one per process).

use std::sync::mpsc;
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};
use raw_window_handle::{HasDisplayHandle as _, HasWindowHandle as _, RawDisplayHandle, RawWindowHandle};
use winit::application::ApplicationHandler;
use winit::dpi::{LogicalSize, PhysicalPosition, PhysicalSize};
use winit::event::{StartCause, WindowEvent};
use winit::event_loop::{ActiveEventLoop, ControlFlow, EventLoop, EventLoopProxy};
use winit::window::{Window, WindowAttributes, WindowId, WindowLevel};

use super::raster::Canvas;
use super::ui;
use super::Source;

/// What wakes the card's thread.
#[derive(Debug, Clone, Copy)]
pub enum Wake {
    /// The chat changed.
    Changed,
    /// A new message from the viewer: the card opens (without the
    /// keyboard); minimized, its pill shows the new line and the count.
    Arrived,
    /// The person here asked for it (the tray's Chat): opened with the
    /// keyboard in its reply box.
    Open,
    /// The notes changed, or whether someone's viewing did (crate::notes):
    /// the card shows them when it isn't holding a conversation, or goes
    /// when there are none to show.
    Notes,
}

/// How long the card stays after the viewer leaves, saying so.
const GONE_FOR: Duration = Duration::from_secs(5);
/// Its distance from the screen's edges, where it can choose.
const MARGIN: f64 = 16.0;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Mode {
    Card,
    Pill,
    /// The notes left for whoever's here (ui::note_card).
    Note,
}

enum Presenter {
    #[cfg(target_os = "linux")]
    X11(super::present::x11::Present),
    #[cfg(target_os = "linux")]
    Wayland(super::present::wayland::Present),
    #[cfg(windows)]
    Win(super::present::win::Present),
}

/// Dropped in this order: the presenter (on winit's Wayland surface)
/// before the window.
struct Open {
    presenter: Presenter,
    state: egui_winit::State,
    window: Window,
    /// The card's bottom right corner on the screen, in pixels (X11 and
    /// Windows, where the agent places it).
    anchor: Option<PhysicalPosition<i32>>,
    focused: bool,
    shown: bool,
    /// Copy and paste (Linux: arboard; egui's own on Windows).
    #[cfg(target_os = "linux")]
    clipboard: Option<arboard::Clipboard>,
    #[cfg(target_os = "linux")]
    ctrl: bool,
}

pub struct App {
    chat: Source,
    ctx: egui::Context,
    canvas: Canvas,
    open: Option<Open>,
    mode: Mode,
    draft: String,
    /// The viewer left: the card goes then.
    closing_at: Option<Instant>,
    repaint_at: Option<Instant>,
    wants: f32,
    /// Which note shows, newest first.
    note_page: usize,
    sound: fn() -> bool,
    started: Instant,
    /// The clear room around the card for its shadow (left, top, right,
    /// bottom, in points): none where the window can't be partly clear
    /// (X11 without a compositor), and on Windows, where the shadow is a
    /// window of its own (see present.rs).
    room: [f32; 4],
    shadow: super::raster::Shadow,
}

/// Starts the card's thread: its proxy (to wake it), and whether the
/// desktop keeps the card above other windows; Err when no window can be
/// made here (no display, no X or Wayland libraries).
pub fn start(chat: Source, sound: fn() -> bool) -> Result<(EventLoopProxy<Wake>, bool)> {
    let (tx, rx) = mpsc::channel();
    std::thread::Builder::new().name("chat-card".into()).spawn(move || {
        let made = (|| -> Result<EventLoop<Wake>> {
            let mut builder = EventLoop::<Wake>::with_user_event();
            #[cfg(target_os = "linux")]
            {
                winit::platform::x11::EventLoopBuilderExtX11::with_any_thread(&mut builder, true);
                if through_xwayland() {
                    winit::platform::x11::EventLoopBuilderExtX11::with_x11(&mut builder);
                }
            }
            #[cfg(windows)]
            {
                use winit::platform::windows::EventLoopBuilderExtWindows as _;
                // The agent stays DPI unaware (its input and capture count
                // pixels that way); only this thread's windows are aware,
                // so the card is sharp at any scale.
                builder.with_any_thread(true).with_dpi_aware(false);
                // SAFETY: changes this thread's awareness only.
                unsafe {
                    use windows::Win32::UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetThreadDpiAwarenessContext};
                    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
                }
            }
            builder.build().context("no window can be made here")
        })();
        let event_loop = match made {
            Ok(e) => e,
            Err(e) => {
                let _ = tx.send(Err(e));
                return;
            }
        };
        let keeps_above = keeps_above(&event_loop);
        let _ = tx.send(Ok((event_loop.create_proxy(), keeps_above)));
        let mut app = App {
            chat,
            ctx: egui::Context::default(),
            canvas: Canvas::default(),
            open: None,
            mode: Mode::Card,
            draft: String::new(),
            closing_at: None,
            repaint_at: None,
            wants: ui::LEAST_HEIGHT,
            note_page: 0,
            sound,
            started: Instant::now(),
            room: [0.0; 4],
            shadow: super::raster::Shadow::default(),
        };
        ui::setup(&app.ctx);
        // A panic in the window system's code ends the card, not the agent:
        // the notifications stand in from then on.
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| event_loop.run_app(&mut app))) {
            Ok(Ok(())) => logln!("the chat card's window system went away"),
            Ok(Err(e)) => logln!("the chat card stopped: {e}"),
            Err(_) => logln!("the chat card stopped after a fault in the window system; chat messages show as notifications"),
        }
        super::stopped();
    })?;
    rx.recv_timeout(Duration::from_secs(10)).context("the chat card didn't start")?
}

/// Whether the card opens through Xwayland on a Wayland desktop: on every
/// one but KDE Plasma (whose script places it, see kwin.rs), when Xwayland
/// is there. Wayland lets no app place its own window or keep it above
/// others, and GNOME (the most used) has no other way in; an X11 window
/// asks for both (its position, _NET_WM_STATE_ABOVE), and Mutter does as
/// it asks.
#[cfg(target_os = "linux")]
fn through_xwayland() -> bool {
    choose_xwayland(std::env::var_os("WAYLAND_DISPLAY").is_some(), std::env::var_os("DISPLAY").is_some(), super::kwin::wanted())
}

#[cfg(target_os = "linux")]
fn choose_xwayland(wayland: bool, display: bool, kde: bool) -> bool {
    wayland && display && !kde
}

/// Whether the desktop sees to the card's keeping above other windows, as
/// it asks, through Xwayland: GNOME's Mutter does (proven); others aren't
/// known to.
#[cfg(target_os = "linux")]
fn xwayland_keeps_above(desktop: &str) -> bool {
    desktop.split(':').any(|d| d.eq_ignore_ascii_case("GNOME"))
}

/// Whether the desktop keeps the card above other windows: Windows and X11
/// do; on Wayland, KDE Plasma (through its script, see kwin.rs) and GNOME
/// (the card through Xwayland, see through_xwayland).
fn keeps_above(event_loop: &EventLoop<Wake>) -> bool {
    #[cfg(target_os = "linux")]
    {
        match event_loop.display_handle().map(|d| d.as_raw()) {
            Ok(RawDisplayHandle::Wayland(_)) => {
                if !super::kwin::wanted() {
                    return false;
                }
                match super::kwin::load() {
                    Ok(()) => true,
                    Err(e) => {
                        logln!("the chat card can't be kept above other windows: {e:#}");
                        false
                    }
                }
            }
            // Xwayland, on a Wayland desktop.
            _ if std::env::var_os("WAYLAND_DISPLAY").is_some() => xwayland_keeps_above(&std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default()),
            _ => true,
        }
    }
    #[cfg(windows)]
    {
        let _ = event_loop;
        true
    }
}

impl App {
    fn view(&self) -> ui::View {
        self.chat.view()
    }

    /// The card's (or pill's) own size, in points.
    fn card_size(&self, view: &ui::View) -> egui::Vec2 {
        match self.mode {
            Mode::Card | Mode::Note => egui::vec2(ui::WIDTH, self.wants),
            Mode::Pill => egui::vec2(ui::pill_width(&self.ctx, view), ui::PILL_HEIGHT),
        }
    }

    /// The window's: the card and the room for its shadow.
    fn logical_size(&self, view: &ui::View) -> LogicalSize<f64> {
        let card = self.card_size(view);
        let [l, t, r, b] = self.room;
        LogicalSize::new(f64::from(card.x + l + r), f64::from(card.y + t + b))
    }

    /// Where the window goes for the card's bottom right corner to be at
    /// [anchor] (the shadow's room beyond it), in pixels.
    #[cfg(target_os = "linux")]
    fn position_for(&self, anchor: PhysicalPosition<i32>, size: PhysicalSize<u32>, scale: f64) -> PhysicalPosition<i32> {
        let (r, b) = ((f64::from(self.room[2]) * scale).round() as i32, (f64::from(self.room[3]) * scale).round() as i32);
        PhysicalPosition::new(anchor.x - size.width as i32 + r, anchor.y - size.height as i32 + b)
    }

    /// The card's window, made if there's none: shown without the keyboard
    /// unless [focus].
    fn ensure(&mut self, event_loop: &ActiveEventLoop, focus: bool) {
        if self.open.is_some() {
            return;
        }
        match self.make(event_loop, focus) {
            Ok(open) => self.open = Some(open),
            Err(e) => {
                logln!("the chat card couldn't open: {e:#}");
                super::failed();
            }
        }
    }

    /// The card laid out off screen, so its window opens at the height
    /// it needs (egui's textures kept for the first real frame).
    fn measure(&mut self, view: &ui::View) {
        for _ in 0..2 {
            let input = egui::RawInput {
                screen_rect: Some(egui::Rect::from_min_size(egui::Pos2::ZERO, egui::vec2(ui::WIDTH, ui::MOST_HEIGHT))),
                ..Default::default()
            };
            let mut wants = self.wants;
            let draft = &mut self.draft;
            let (note, notes, page) = (self.mode == Mode::Note, self.chat.notes(), self.note_page);
            let now = crate::access::now();
            let mut output = self.ctx.run_ui(input, |ui| wants = if note { ui::note_card(ui, &notes, page, now).wants } else { ui::card(ui, view, draft, 0.0).wants });
            self.canvas.set_textures(&mut output.textures_delta);
            self.canvas.free_textures(&mut output.textures_delta);
            self.wants = wants;
        }
    }

    fn make(&mut self, event_loop: &ActiveEventLoop, focus: bool) -> Result<Open> {
        let view = self.view();
        if matches!(self.mode, Mode::Card | Mode::Note) {
            self.measure(&view);
        }
        let wayland = matches!(event_loop.display_handle()?.as_raw(), RawDisplayHandle::Wayland(_));
        self.room = shadow_room(wayland);
        let size = self.logical_size(&view);
        let title = match self.chat.notes().first() {
            Some(n) if self.mode == Mode::Note => format!("Note from {}", n.from),
            _ => format!("Chat with {}", view.name),
        };
        #[allow(unused_mut)]
        let mut attrs = WindowAttributes::default()
            .with_title(title)
            .with_decorations(false)
            .with_resizable(true)
            .with_inner_size(size)
            .with_window_level(WindowLevel::AlwaysOnTop)
            .with_active(focus);
        #[cfg(target_os = "linux")]
        {
            use winit::platform::x11::{WindowAttributesExtX11 as _, WindowType};
            if wayland {
                attrs = winit::platform::wayland::WindowAttributesExtWayland::with_name(attrs, super::kwin::APP_ID, super::kwin::APP_ID).with_transparent(true);
            } else {
                attrs = winit::platform::x11::WindowAttributesExtX11::with_name(attrs, super::kwin::APP_ID, super::kwin::APP_ID)
                    .with_x11_window_type(vec![WindowType::Utility])
                    .with_transparent(super::present::x11::composited())
                    .with_visible(false);
            }
        }
        #[cfg(windows)]
        {
            use winit::platform::windows::WindowAttributesExtWindows as _;
            let _ = wayland;
            attrs = attrs.with_skip_taskbar(true).with_visible(false);
        }
        let window = event_loop.create_window(attrs)?;
        let scale = window.scale_factor();
        // (Windows sets it in every case.)
        #[allow(unused_assignments)]
        let mut anchor = None;
        let presenter = match window.window_handle()?.as_raw() {
            #[cfg(target_os = "linux")]
            RawWindowHandle::Xlib(h) => {
                let id = h.window as u32;
                anchor = super::present::x11::work_area().map(|(x, y, w, h)| {
                    PhysicalPosition::new(x + w - (MARGIN * scale) as i32, y + h - (MARGIN * scale) as i32)
                });
                if let Some(a) = anchor {
                    window.set_outer_position(self.position_for(a, size.to_physical(scale), scale));
                }
                if !focus {
                    super::present::x11::no_focus_on_map(id);
                }
                Presenter::X11(super::present::x11::Present::new(id)?)
            }
            #[cfg(target_os = "linux")]
            RawWindowHandle::Xcb(h) => {
                let id = h.window.get();
                if !focus {
                    super::present::x11::no_focus_on_map(id);
                }
                Presenter::X11(super::present::x11::Present::new(id)?)
            }
            #[cfg(target_os = "linux")]
            RawWindowHandle::Wayland(h) => {
                let RawDisplayHandle::Wayland(d) = window.display_handle()?.as_raw() else { anyhow::bail!("Wayland without its display") };
                // SAFETY: winit's display and surface, which outlive the
                // presenter (it's dropped before the window, see Open).
                Presenter::Wayland(unsafe { super::present::wayland::Present::new(d.display.as_ptr(), h.surface.as_ptr())? })
            }
            #[cfg(windows)]
            RawWindowHandle::Win32(h) => {
                let hwnd = h.hwnd.get();
                anchor = super::present::win::work_area(hwnd).map(|(x, y, w, h)| {
                    PhysicalPosition::new(x + w - (MARGIN * scale) as i32, y + h - (MARGIN * scale) as i32)
                });
                Presenter::Win(super::present::win::Present::new(hwnd)?)
            }
            other => anyhow::bail!("no way to draw in a {other:?} window"),
        };
        let state = egui_winit::State::new(self.ctx.clone(), egui::ViewportId::ROOT, event_loop, Some(scale as f32), None, None);
        let open = Open {
            presenter,
            state,
            window,
            anchor,
            focused: false,
            shown: false,
            #[cfg(target_os = "linux")]
            clipboard: None,
            #[cfg(target_os = "linux")]
            ctrl: false,
        };
        if self.mode == Mode::Note {
            logln!("note card opened");
        } else {
            logln!("chat card opened{}", if focus { "" } else { " (without the keyboard)" });
        }
        Ok(open)
    }

    fn close(&mut self) {
        if self.open.take().is_some() {
            logln!("chat card closed");
        }
        self.mode = Mode::Card;
        self.draft.clear();
        self.closing_at = None;
        self.repaint_at = None;
    }

    fn resize(&mut self) {
        let view = self.view();
        let size = self.logical_size(&view);
        if let Some(o) = &self.open {
            let scale = o.window.scale_factor();
            let physical: PhysicalSize<u32> = size.to_physical(scale);
            if o.window.inner_size() != physical {
                let _ = o.window.request_inner_size(size);
                #[cfg(target_os = "linux")]
                if let Some(a) = o.anchor {
                    o.window.set_outer_position(self.position_for(a, physical, scale));
                }
                o.window.request_redraw();
            }
        }
    }

    fn redraw(&mut self) {
        let Some(o) = self.open.as_mut() else { return };
        // Shown, not minimized: what's arrived is read (and the viewer told).
        if self.mode == Mode::Card && o.shown {
            self.chat.shown();
        }
        let view = self.chat.view();
        let notes = if mode_is_note(self.mode) { self.chat.notes() } else { Vec::new() };
        let (page, now) = (self.note_page, crate::access::now());
        let input = o.state.take_egui_input(&o.window);
        let time = self.started.elapsed().as_secs_f64();
        let mut out = ui::Out::default();
        let mode = self.mode;
        let draft = &mut self.draft;
        // The card in the window, the room for its shadow around it.
        let card = egui::Rect::from_min_size(egui::pos2(self.room[0], self.room[1]), match mode {
            Mode::Card | Mode::Note => egui::vec2(ui::WIDTH, self.wants),
            Mode::Pill => egui::vec2(ui::pill_width(&self.ctx, &view), ui::PILL_HEIGHT),
        });
        let mut output = self.ctx.run_ui(input, |ui| {
            out = ui
                .scope_builder(egui::UiBuilder::new().max_rect(card), |ui| match mode {
                    Mode::Card => ui::card(ui, &view, draft, time),
                    Mode::Pill => ui::pill(ui, &view),
                    Mode::Note => ui::note_card(ui, &notes, page, now),
                })
                .inner;
        });
        #[cfg(target_os = "linux")]
        for c in &output.platform_output.commands {
            if let egui::OutputCommand::CopyText(text) = c
                && let Some(cb) = clipboard(o)
            {
                let _ = cb.set_text(text.clone());
            }
        }
        o.state.handle_platform_output(&o.window, std::mem::take(&mut output.platform_output));
        let size = o.window.inner_size();
        self.canvas.begin(size.width as usize, size.height as usize);
        self.canvas.set_textures(&mut output.textures_delta);
        let primitives = self.ctx.tessellate(std::mem::take(&mut output.shapes), output.pixels_per_point);
        self.canvas.paint(&primitives, output.pixels_per_point);
        self.canvas.free_textures(&mut output.textures_delta);
        let spec = if mode == Mode::Pill { ui::PILL_SHADOW } else { ui::CARD_SHADOW };
        let scale = output.pixels_per_point;
        if self.room != [0.0; 4] {
            let px = (card.min.x * scale, card.min.y * scale, card.width() * scale, card.height() * scale);
            self.shadow.draw(&mut self.canvas, px, spec.radius * scale, spec.y * scale, spec.blur * scale, spec.alpha);
        }
        // Clicks in the shadow's room go through to what's underneath.
        #[cfg(target_os = "linux")]
        if self.room != [0.0; 4] {
            let set = match &mut o.presenter {
                Presenter::X11(p) => p.set_input(card_pixels(card, scale)),
                Presenter::Wayland(p) => p.set_input((card.min.x.round() as i32, card.min.y.round() as i32, card.width().round() as i32, card.height().round() as i32)),
            };
            if let Err(e) = set {
                logln!("the chat card's shadow can't let clicks through: {e:#}");
            }
        }
        o.window.pre_present_notify();
        let presented = match &mut o.presenter {
            #[cfg(target_os = "linux")]
            Presenter::X11(p) => p.present(&self.canvas),
            #[cfg(target_os = "linux")]
            Presenter::Wayland(p) => p.present(&self.canvas),
            #[cfg(windows)]
            Presenter::Win(p) => {
                let a = o.anchor.unwrap_or_default();
                p.present(&self.canvas, (a.x - size.width as i32, a.y - size.height as i32), spec, scale)
            }
        };
        if let Err(e) = presented {
            logln!("the chat card couldn't be drawn: {e:#}");
        }
        if !o.shown {
            o.shown = true;
            #[cfg(target_os = "linux")]
            let room = room_pixels(self.room, o.window.scale_factor());
            #[cfg(target_os = "linux")]
            if !o.window.is_visible().unwrap_or(true) {
                // Said just before it's shown rather than as it's made: these
                // go on a connection of their own, and winit may not have
                // sent the window to the X server yet then.
                if let Presenter::X11(p) = &o.presenter {
                    super::present::x11::prepare(p.window(), room);
                }
                o.window.set_visible(true);
                // Asked again now it's there (see present::x11::prepare).
                o.window.set_window_level(WindowLevel::AlwaysOnTop);
            }
            #[cfg(windows)]
            if let Ok(RawWindowHandle::Win32(h)) = o.window.window_handle().map(|h| h.as_raw()) {
                super::present::win::show_quietly(h.hwnd.get());
                let Presenter::Win(p) = &o.presenter;
                p.place_shadow();
            }
            // Now it's up: read.
            if self.mode == Mode::Card {
                self.chat.shown();
            }
        }
        let delay = output.viewport_output.get(&egui::ViewportId::ROOT).map_or(Duration::MAX, |v| v.repaint_delay);
        if out.animating {
            self.repaint_at = Some(Instant::now() + Duration::from_millis(50));
        } else if delay < Duration::from_secs(5) {
            self.repaint_at = Some(Instant::now() + delay);
        }
        self.act(out);
    }

    fn act(&mut self, out: ui::Out) {
        let now = Instant::now();
        if let Some(text) = out.send {
            self.chat.send(&text);
        } else if let Some(has_text) = out.typed {
            self.chat.typing(has_text, now);
        }
        if let Some(url) = out.link {
            crate::os::open_url(&url);
        }
        if let Some(id) = &out.got_it {
            self.chat.note_read(id);
        }
        if let Some(p) = out.page {
            self.note_page = p;
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        }
        if out.drag
            && let Some(o) = &self.open
        {
            let _ = o.window.drag_window();
        }
        if out.minimize {
            self.mode = Mode::Pill;
            self.resize();
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        } else if out.restore {
            self.mode = Mode::Card;
            self.resize();
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        } else if matches!(self.mode, Mode::Card | Mode::Note) && (out.wants - self.wants).abs() > 0.5 {
            self.wants = out.wants;
            self.resize();
        } else if self.mode == Mode::Pill {
            // Its width follows the latest line.
            self.resize();
        }
    }

    /// The notes changed, or whether someone's viewing did: shown when the
    /// card isn't holding a conversation (it shows them once that goes),
    /// put away when there are none to show.
    fn notes(&mut self, event_loop: &ActiveEventLoop) {
        let notes = self.chat.notes();
        if self.mode == Mode::Note {
            if notes.is_empty() {
                return self.close();
            }
            self.note_page = self.note_page.min(notes.len() - 1);
            self.resize();
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        } else if self.open.is_none() && !notes.is_empty() {
            self.mode = Mode::Note;
            self.note_page = 0;
            self.wants = ui::NOTE_LEAST;
            self.ensure(event_loop, false);
            self.resize();
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        }
    }

    fn changed(&mut self) {
        // The notes aren't the conversation's.
        if self.mode == Mode::Note {
            return;
        }
        let (connected, ended) = self.chat.state();
        if ended {
            return self.close();
        }
        if self.open.is_none() {
            return;
        }
        // The viewer left: said on the card, which goes a few seconds later
        // (unless they're back first).
        if !connected {
            self.closing_at.get_or_insert_with(|| Instant::now() + GONE_FOR);
        } else {
            self.closing_at = None;
        }
        if let Some(o) = &self.open {
            o.window.request_redraw();
        }
    }
}

fn mode_is_note(mode: Mode) -> bool {
    mode == Mode::Note
}

/// The room around the card for its shadow, where the window can be partly
/// clear (see App::room).
fn shadow_room(wayland: bool) -> [f32; 4] {
    #[cfg(target_os = "linux")]
    if wayland || super::present::x11::composited() {
        return ui::SHADOW_ROOM;
    }
    let _ = wayland;
    [0.0; 4]
}

/// [card] (in points) in pixels at [scale], as whole pixels inside it.
#[cfg(target_os = "linux")]
fn card_pixels(card: egui::Rect, scale: f32) -> (i32, i32, i32, i32) {
    let (x0, y0) = ((card.min.x * scale).round() as i32, (card.min.y * scale).round() as i32);
    let (x1, y1) = ((card.max.x * scale).round() as i32, (card.max.y * scale).round() as i32);
    (x0, y0, x1 - x0, y1 - y0)
}

/// The desktop's clipboard, opened the first time it's wanted.
#[cfg(target_os = "linux")]
fn clipboard(o: &mut Open) -> Option<&mut arboard::Clipboard> {
    if o.clipboard.is_none() {
        o.clipboard = arboard::Clipboard::new().map_err(|e| logln!("the chat card has no clipboard: {e}")).ok();
    }
    o.clipboard.as_mut()
}

impl ApplicationHandler<Wake> for App {
    fn resumed(&mut self, _: &ActiveEventLoop) {}

    fn new_events(&mut self, event_loop: &ActiveEventLoop, cause: StartCause) {
        let now = Instant::now();
        if let StartCause::ResumeTimeReached { .. } = cause {
            if self.closing_at.is_some_and(|at| now >= at) {
                self.close();
                // The conversation's gone: any notes are next.
                self.notes(event_loop);
            }
            if self.repaint_at.is_some_and(|at| now >= at) {
                self.repaint_at = None;
            }
            if let Some(o) = &self.open {
                o.window.request_redraw();
            }
        }
        let _ = event_loop;
    }

    fn user_event(&mut self, event_loop: &ActiveEventLoop, wake: Wake) {
        match wake {
            Wake::Changed => {
                let was_open = self.open.is_some();
                self.changed();
                // The conversation ended there and then: any notes are next.
                if was_open && self.open.is_none() {
                    self.notes(event_loop);
                }
            }
            Wake::Notes => self.notes(event_loop),
            Wake::Arrived | Wake::Open => {
                let focus = matches!(wake, Wake::Open);
                self.closing_at = None;
                let was_card = self.open.is_some() && self.mode == Mode::Card;
                // Minimized by the person here: a new message stays in the
                // pill (its line and the unread count, always in sight)
                // rather than opening what they put away.
                if focus || self.open.is_none() || self.mode == Mode::Note {
                    if self.mode == Mode::Note {
                        // The window's made again, for the conversation.
                        self.close();
                    }
                    self.mode = Mode::Card;
                }
                self.ensure(event_loop, focus);
                if let Some(o) = &self.open {
                    if focus {
                        o.window.focus_window();
                    }
                    if matches!(wake, Wake::Arrived) && !o.focused && (self.sound)() {
                        super::sound::play();
                    }
                }
                if !was_card {
                    self.resize();
                }
                if let Some(o) = &self.open {
                    o.window.request_redraw();
                }
            }
        }
    }

    fn window_event(&mut self, _: &ActiveEventLoop, _: WindowId, event: WindowEvent) {
        let Some(o) = self.open.as_mut() else { return };
        match &event {
            WindowEvent::RedrawRequested => return self.redraw(),
            WindowEvent::CloseRequested if self.mode == Mode::Note => {
                // Closed by the desktop (Alt+F4): put away, still kept; it's
                // back when the notes change or the next viewer leaves.
                return self.close();
            }
            WindowEvent::CloseRequested => {
                // Closed by the desktop (Alt+F4): to its pill, as Minimize.
                self.mode = Mode::Pill;
                return self.resize();
            }
            WindowEvent::Focused(f) => o.focused = *f,
            #[cfg(target_os = "linux")]
            WindowEvent::ModifiersChanged(m) => o.ctrl = m.state().control_key(),
            // Paste, from the desktop's clipboard (egui-winit's own isn't
            // used on Linux).
            #[cfg(target_os = "linux")]
            WindowEvent::KeyboardInput { event, .. }
                if o.ctrl
                    && event.state.is_pressed()
                    && matches!(&event.logical_key, winit::keyboard::Key::Character(c) if c.eq_ignore_ascii_case("v")) =>
            {
                if let Some(text) = clipboard(o).and_then(|cb| cb.get_text().ok()) {
                    o.state.egui_input_mut().events.push(egui::Event::Paste(text));
                    o.window.request_redraw();
                }
                return;
            }
            WindowEvent::Moved(p) => {
                let size = o.window.outer_size();
                let scale = o.window.scale_factor();
                let (r, b) = ((f64::from(self.room[2]) * scale).round() as i32, (f64::from(self.room[3]) * scale).round() as i32);
                if o.anchor.is_some() {
                    o.anchor = Some(PhysicalPosition::new(p.x + size.width as i32 - r, p.y + size.height as i32 - b));
                }
                // The shadow, a window of its own there, goes with it.
                #[cfg(windows)]
                {
                    let Presenter::Win(w) = &o.presenter;
                    w.place_shadow();
                }
            }
            _ => {}
        }
        let response = o.state.on_window_event(&o.window, &event);
        if response.repaint {
            o.window.request_redraw();
        }
    }

    fn about_to_wait(&mut self, event_loop: &ActiveEventLoop) {
        // Windows paints only visible windows, and the card shows itself
        // on its first frame: that one is drawn here.
        #[cfg(windows)]
        if self.open.as_ref().is_some_and(|o| !o.shown) {
            self.redraw();
        }
        // Woken at the next thing due: the card going, egui's next frame,
        // or the typing dots going by themselves.
        let now = Instant::now();
        let typing_until = self.open.as_ref().and_then(|_| self.chat.typing_until()).filter(|t| *t > now);
        let next = [self.closing_at, self.repaint_at, typing_until].into_iter().flatten().filter(|t| *t > now).min();
        event_loop.set_control_flow(match next {
            Some(at) => ControlFlow::WaitUntil(at),
            None => ControlFlow::Wait,
        });
    }
}

/// The shadow's room in pixels at [scale]: left, right, top, bottom (as
/// _GTK_FRAME_EXTENTS has them).
#[cfg(target_os = "linux")]
fn room_pixels(room: [f32; 4], scale: f64) -> [u32; 4] {
    let px = |v: f32| (f64::from(v) * scale).round() as u32;
    [px(room[0]), px(room[2]), px(room[1]), px(room[3])]
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;

    #[test]
    fn wayland_desktops_but_kde_get_the_card_through_xwayland() {
        // GNOME and the rest, with Xwayland there.
        assert!(choose_xwayland(true, true, false));
        // KDE Plasma's script places it on Wayland itself.
        assert!(!choose_xwayland(true, true, true));
        // No Xwayland: Wayland it is.
        assert!(!choose_xwayland(true, false, false));
        // X11 desktops are X11 anyway.
        assert!(!choose_xwayland(false, true, false));
        assert!(xwayland_keeps_above("GNOME"));
        assert!(xwayland_keeps_above("ubuntu:GNOME"));
        assert!(!xwayland_keeps_above("sway"));
        assert!(!xwayland_keeps_above(""));
    }
}
