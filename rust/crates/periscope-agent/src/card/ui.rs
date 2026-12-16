//! The chat card as egui draws it: Periscope's tokens (design/tokens.json)
//! and its font, laid out as the approved design (chat-design.html, the
//! computer's chat card): a header with who and from where, the bubbles,
//! Sending, Sent or Seen under the last message from here, the typing
//! dots, the reply box, and the minimized pill.

use egui::epaint::{CornerRadius, Stroke, StrokeKind};
use egui::text::{LayoutJob, TextFormat};
use egui::{Align2, Color32, FontFamily, FontId, Pos2, Rect, Sense, pos2, vec2};

use crate::chat::{Delivery, Message};

/// Periscope's dark theme (design/tokens.json, checked in the tests).
pub mod tokens {
    use egui::Color32;
    pub const SURFACE: Color32 = Color32::from_rgb(0x1D, 0x20, 0x25);
    pub const SURFACE_HIGH: Color32 = Color32::from_rgb(0x2B, 0x2F, 0x36);
    pub const BORDER: Color32 = Color32::from_rgb(0x30, 0x35, 0x3D);
    pub const BORDER_STRONG: Color32 = Color32::from_rgb(0x43, 0x4A, 0x54);
    pub const BORDER_HOVER: Color32 = Color32::from_rgb(0x56, 0x60, 0x6C);
    pub const TEXT: Color32 = Color32::from_rgb(0xEC, 0xEA, 0xE4);
    pub const TEXT_2: Color32 = Color32::from_rgb(0xA9, 0xAD, 0xB4);
    pub const TEXT_3: Color32 = Color32::from_rgb(0x93, 0x98, 0xA0);
    pub const ACCENT: Color32 = Color32::from_rgb(0xE2, 0xB4, 0x51);
    pub const ACCENT_HOVER: Color32 = Color32::from_rgb(0xEE, 0xC8, 0x76);
    pub const ACCENT_MUTED: Color32 = Color32::from_rgb(0x3A, 0x2F, 0x17);
    pub const ON_ACCENT: Color32 = Color32::from_rgb(0x1C, 0x15, 0x05);
    pub const REACHABLE: Color32 = Color32::from_rgb(0x3D, 0xD9, 0xA4);
    pub const UNREACHABLE: Color32 = Color32::from_rgb(0x73, 0x79, 0x83);
    pub const FIELD: Color32 = Color32::from_rgb(0x12, 0x14, 0x17);
    /// The design's own, not tokens: the text on a bubble from here, and
    /// the avatar's disc.
    pub const MINE_TEXT: Color32 = Color32::from_rgb(0xF3, 0xE6, 0xC7);
    pub const AVATAR: Color32 = Color32::from_rgb(0x4A, 0x3D, 0x20);
}
use tokens::*;

/// The card's width, in points.
pub const WIDTH: f32 = 320.0;
/// Its height grows with the conversation, up to this.
pub const MOST_HEIGHT: f32 = 480.0;
pub const LEAST_HEIGHT: f32 = 230.0;
/// The minimized pill's height.
pub const PILL_HEIGHT: f32 = 46.0;

/// A drop shadow, as the design's CSS has it: down by `y`, blurred by
/// `blur`, black at `alpha`; under a rounded box of `radius`.
#[derive(Clone, Copy, Debug)]
pub struct Shadow {
    pub y: f32,
    pub blur: f32,
    pub alpha: f32,
    pub radius: f32,
}

/// The card's (0 14px 40px rgb(0 0 0 / .45)) and the pill's
/// (0 8px 24px rgb(0 0 0 / .35)).
pub const CARD_SHADOW: Shadow = Shadow { y: 14.0, blur: 40.0, alpha: 0.45, radius: 16.0 };
pub const PILL_SHADOW: Shadow = Shadow { y: 8.0, blur: 24.0, alpha: 0.35, radius: PILL_HEIGHT / 2.0 };

/// The clear room around the card (and the pill, in the same window) that
/// its shadow is drawn in: as far as the card's shadow reaches (its blur,
/// moved down), left, top, right and bottom, in points. Clicks there go
/// through to whatever is underneath.
pub const SHADOW_ROOM: [f32; 4] = [CARD_SHADOW.blur, CARD_SHADOW.blur - CARD_SHADOW.y, CARD_SHADOW.blur, CARD_SHADOW.blur + CARD_SHADOW.y];

const HEADER: f32 = 55.0;
const FOOTER: f32 = 22.0;
const PAD: f32 = 14.0;

/// What the card shows, read from the chat at each frame.
#[derive(Clone, Debug, Default)]
pub struct View {
    /// Who's connected, in full ("Jodie Rivera").
    pub name: String,
    pub device: Option<String>,
    pub connected: bool,
    pub messages: Vec<Message>,
    pub delivery: Option<Delivery>,
    pub typing: bool,
    pub unread: usize,
}

impl View {
    /// Their first name, for "Jodie, 4:41 PM" and "Reply to Jodie".
    pub fn first(&self) -> &str {
        self.name.split_whitespace().next().unwrap_or("Viewer")
    }
}

/// What the person did this frame.
#[derive(Default, Debug)]
pub struct Out {
    pub send: Option<String>,
    pub minimize: bool,
    pub restore: bool,
    /// The reply box changed: whether it has text now.
    pub typed: Option<bool>,
    /// Dragging the card (by its header, or the pill).
    pub drag: bool,
    pub link: Option<String>,
    /// The height the card wants for what it shows, in points.
    pub wants: f32,
    /// Something moves (the typing dots): draw again soon.
    pub animating: bool,
    /// Got It on the note with this id.
    pub got_it: Option<String>,
    /// Another note shown (its place, newest first).
    pub page: Option<usize>,
}

const SEMIBOLD: &str = "semibold";
const BOLD: &str = "bold";

/// Periscope's font (Atkinson Hyperlegible Next), with egui's own behind it
/// for what it lacks (emoji, other scripts).
pub fn setup(ctx: &egui::Context) {
    let mut fonts = egui::FontDefinitions::default();
    let ours = [
        ("atkinson", &include_bytes!("../../../../../assets/fonts/AtkinsonHyperlegibleNext-Regular.ttf")[..]),
        ("atkinson-semibold", &include_bytes!("../../../../../assets/fonts/AtkinsonHyperlegibleNext-SemiBold.ttf")[..]),
        ("atkinson-bold", &include_bytes!("../../../../../assets/fonts/AtkinsonHyperlegibleNext-Bold.ttf")[..]),
    ];
    for (name, data) in ours {
        fonts.font_data.insert(name.to_owned(), std::sync::Arc::new(egui::FontData::from_static(data)));
    }
    let fallback = fonts.families.get(&FontFamily::Proportional).cloned().unwrap_or_default();
    let family = |first: &str| std::iter::once(first.to_owned()).chain(fallback.iter().cloned()).collect::<Vec<_>>();
    fonts.families.insert(FontFamily::Proportional, family("atkinson"));
    fonts.families.insert(FontFamily::Name(SEMIBOLD.into()), family("atkinson-semibold"));
    fonts.families.insert(FontFamily::Name(BOLD.into()), family("atkinson-bold"));
    ctx.set_fonts(fonts);
    ctx.set_visuals(egui::Visuals::dark());
    ctx.global_style_mut(|s| {
        s.visuals.selection.bg_fill = ACCENT_MUTED;
        s.visuals.selection.stroke = Stroke::new(1.0, ACCENT);
        s.visuals.text_cursor.stroke = Stroke::new(1.5, ACCENT);
        s.visuals.extreme_bg_color = FIELD;
        s.visuals.panel_fill = Color32::TRANSPARENT;
        s.visuals.window_fill = SURFACE;
        s.visuals.override_text_color = None;
        s.spacing.item_spacing = vec2(0.0, 0.0);
        s.spacing.scroll.bar_width = 6.0;
        s.spacing.scroll.floating = true;
        s.interaction.selectable_labels = false;
    });
}

fn regular(size: f32) -> FontId {
    FontId::new(size, FontFamily::Proportional)
}
fn semibold(size: f32) -> FontId {
    FontId::new(size, FontFamily::Name(SEMIBOLD.into()))
}
fn bold(size: f32) -> FontId {
    FontId::new(size, FontFamily::Name(BOLD.into()))
}

fn format(font: FontId, line: f32, color: Color32) -> TextFormat {
    TextFormat { font_id: font, line_height: Some(line), color, ..Default::default() }
}

/// One line of text, cut with an ellipsis to [width] when it's longer.
fn one_line(ctx: &egui::Context, text: &str, font: FontId, line: f32, color: Color32, width: f32) -> std::sync::Arc<egui::Galley> {
    let mut job = LayoutJob::single_section(text.replace('\n', " "), format(font, line, color));
    job.wrap.max_width = width;
    job.wrap.max_rows = 1;
    job.wrap.break_anywhere = true;
    job.wrap.overflow_character = Some('…');
    ctx.fonts_mut(|f| f.layout_job(job))
}

/// The time of [at] (seconds since 1970) on this computer's clock: "4:41 PM".
pub fn clock(at: u64) -> String {
    clock_at(at, crate::logs::utc_offset(std::time::UNIX_EPOCH + std::time::Duration::from_secs(at)))
}

fn clock_at(at: u64, offset: i64) -> String {
    let local = (at as i64 + offset).rem_euclid(86_400);
    let (h, m) = (local / 3600, local / 60 % 60);
    let (h12, half) = match h {
        0 => (12, "AM"),
        1..=11 => (h, "AM"),
        12 => (12, "PM"),
        _ => (h - 12, "PM"),
    };
    format!("{h12}:{m:02} {half}")
}

/// Unread as a badge says it: up to 9, then 9+.
pub fn badge(n: usize) -> String {
    if n > 9 { "9+".to_owned() } else { n.to_string() }
}

/// Where the links in [text] are (http and https addresses), as byte
/// ranges, without the punctuation that ends a sentence.
pub fn links(text: &str) -> Vec<std::ops::Range<usize>> {
    let mut out = Vec::new();
    let mut at = 0;
    while at < text.len() {
        let rest = &text[at..];
        let Some(start) = ["https://", "http://"].iter().filter_map(|p| rest.find(p)).min() else { break };
        let from = at + start;
        let len = text[from..].find(char::is_whitespace).unwrap_or(text.len() - from);
        let word = text[from..from + len].trim_end_matches(['.', ',', ';', ':', '!', '?', ')', ']', '"', '\'']);
        let end = from + word.len();
        if word.len() > "https://".len() {
            out.push(from..end);
        }
        at = (from + len).max(end).max(from + 1);
    }
    out
}

/// The minimize glyph: a short line.
fn minimize_icon(painter: &egui::Painter, center: Pos2, color: Color32) {
    let s = 18.0 / 24.0;
    painter.line_segment([center + vec2(-7.0 * s, 0.0), center + vec2(7.0 * s, 0.0)], Stroke::new(2.0, color));
}

/// The send glyph: an arrow to the right (the design's, 18 px of 24).
fn send_icon(painter: &egui::Painter, center: Pos2, color: Color32) {
    let s = 18.0 / 24.0;
    let p = |x: f32, y: f32| center + vec2((x - 12.0) * s, (y - 12.0) * s);
    let stroke = Stroke::new(2.2, color);
    painter.line_segment([p(5.0, 12.0), p(18.0, 12.0)], stroke);
    painter.add(egui::Shape::line(vec![p(13.0, 6.0), p(19.0, 12.0), p(13.0, 18.0)], stroke));
    // Round ends, as the design's stroke-linecap.
    for q in [p(5.0, 12.0), p(13.0, 6.0), p(13.0, 18.0), p(19.0, 12.0)] {
        painter.circle_filled(q, 1.1, color);
    }
}

fn avatar(painter: &egui::Painter, center: Pos2, name: &str) {
    painter.circle_filled(center, 16.0, AVATAR);
    let letter = name.chars().next().map_or("?".to_owned(), |c| c.to_uppercase().collect());
    painter.text(center, Align2::CENTER_CENTER, letter, bold(14.0), ACCENT);
}

/// The open card, filling [ui]. [draft]: the reply box's text, kept by the
/// caller. [time]: seconds, for the typing dots.
pub fn card(ui: &mut egui::Ui, view: &View, draft: &mut String, time: f64) -> Out {
    let mut out = Out::default();
    let ctx = ui.ctx().clone();
    let full = ui.max_rect();
    let painter = ui.painter().clone();
    painter.rect(full, CornerRadius::same(16), SURFACE, Stroke::new(1.0, BORDER_STRONG), StrokeKind::Inside);
    let inner = full.shrink(1.0);

    // The header: who, from where, and Minimize.
    let header = Rect::from_min_size(inner.min, vec2(inner.width(), HEADER - 1.0));
    let drag = ui.interact(header, ui.scope_id().with("drag"), Sense::click_and_drag());
    if drag.drag_started() {
        out.drag = true;
    }
    avatar(&painter, pos2(inner.left() + 12.0 + 16.0, inner.top() + 10.0 + 16.0), &view.name);
    let text_left = inner.left() + 12.0 + 32.0 + 10.0;
    let text_width = inner.right() - 8.0 - 32.0 - 4.0 - text_left;
    let name = one_line(&ctx, &view.name, semibold(14.0), 18.0, TEXT, text_width);
    let top = inner.top() + 10.0 + (32.0 - 34.0) / 2.0;
    painter.galley(pos2(text_left, top), name, TEXT);
    let (dot, status) = if view.connected {
        (REACHABLE, view.device.as_ref().map_or("Connected".to_owned(), |d| format!("Connected from {d}")))
    } else {
        (UNREACHABLE, "Disconnected".to_owned())
    };
    painter.circle_filled(pos2(text_left + 3.5, top + 18.0 + 8.0), 3.5, dot);
    let status = one_line(&ctx, &status, regular(12.0), 16.0, TEXT_3, text_width - 13.0);
    painter.galley(pos2(text_left + 13.0, top + 18.0), status, TEXT_3);
    let min_rect = Rect::from_min_size(pos2(inner.right() - 8.0 - 32.0, inner.top() + 10.0), vec2(32.0, 32.0));
    let min = ui.interact(min_rect, ui.scope_id().with("minimize"), Sense::click()).on_hover_text("Minimize");
    if min.hovered() {
        painter.rect_filled(min_rect, CornerRadius::same(8), SURFACE_HIGH);
    }
    minimize_icon(&painter, min_rect.center(), if min.hovered() { TEXT } else { TEXT_2 });
    if min.clicked() {
        out.minimize = true;
    }
    painter.hline(inner.x_range(), inner.top() + HEADER - 1.0, Stroke::new(1.0, BORDER));

    // The reply box: as tall as what's in it, up to five lines.
    let field_width = inner.width() - 12.0 - 12.0 - 40.0 - 8.0;
    let row_h = ctx.fonts_mut(|f| f.row_height(&regular(14.0)));
    let rows = {
        let job = LayoutJob::simple(draft.clone(), regular(14.0), TEXT, field_width - 24.0);
        let g = ctx.fonts_mut(|f| f.layout_job(job));
        g.rows.len().clamp(1, 5)
    };
    let field_h = (rows as f32 * row_h + 20.0).max(40.0);
    let compose_h = 10.0 + field_h + 12.0;
    let footer_top = inner.bottom() - FOOTER;
    let compose_top = footer_top - compose_h;
    painter.hline(inner.x_range(), compose_top, Stroke::new(1.0, BORDER));
    let field = Rect::from_min_size(pos2(inner.left() + 12.0, compose_top + 10.0), vec2(field_width, field_h));
    let send_rect = Rect::from_min_size(pos2(field.right() + 8.0, field.bottom() - 40.0), vec2(40.0, 40.0));
    let field_id = ui.scope_id().with("reply");
    let focused = ctx.memory(|m| m.has_focus(field_id));
    // Enter sends; Shift+Enter is a new line.
    let enter = focused && ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::Enter));
    painter.rect(
        field,
        CornerRadius::same(12),
        FIELD,
        Stroke::new(1.0, if !view.connected { BORDER } else if focused { ACCENT } else { BORDER_STRONG }),
        StrokeKind::Inside,
    );
    let before = draft.clone();
    let edit = egui::TextEdit::multiline(draft)
        .id(field_id)
        .frame(egui::Frame::NONE.inner_margin(egui::Margin::symmetric(12, ((field_h - rows as f32 * row_h) / 2.0).floor() as i8)))
        .font(regular(14.0))
        .text_color(TEXT)
        .hint_text(egui::RichText::new(format!("Reply to {}", view.first())).color(TEXT_3).font(regular(14.0)))
        .desired_width(field_width)
        .desired_rows(1)
        .return_key(Some(egui::KeyboardShortcut::new(egui::Modifiers::SHIFT, egui::Key::Enter)))
        .interactive(view.connected);
    // Nobody to reply to once they've gone: the box and button go quiet.
    let mut child = ui.new_child(egui::UiBuilder::new().max_rect(field));
    if !view.connected {
        child.disable();
    }
    let edited = child.add(edit);
    if *draft != before {
        out.typed = Some(!draft.trim().is_empty());
    }
    let send = ui.interact(send_rect, ui.scope_id().with("send"), if view.connected { Sense::click() } else { Sense::hover() });
    let send = if view.connected { send.on_hover_text("Send") } else { send };
    let fill = if !view.connected { ACCENT.gamma_multiply(0.4) } else if send.hovered() { ACCENT_HOVER } else { ACCENT };
    painter.rect_filled(send_rect, CornerRadius::same(12), fill);
    send_icon(&painter, send_rect.center(), ON_ACCENT);
    if view.connected && (enter || send.clicked()) && !draft.trim().is_empty() {
        out.send = Some(std::mem::take(draft));
        out.typed = Some(false);
        edited.request_focus();
    }
    // The footer.
    painter.text(
        pos2(inner.center().x, footer_top + 7.0),
        Align2::CENTER_CENTER,
        "Nothing here is kept once they disconnect.",
        regular(11.0),
        TEXT_3,
    );

    // The conversation, newest at the bottom.
    let area = Rect::from_min_max(pos2(inner.left(), inner.top() + HEADER), pos2(inner.right(), compose_top));
    let mut list = ui.new_child(egui::UiBuilder::new().max_rect(area));
    list.set_clip_rect(area);
    let width = area.width() - 2.0 * PAD;
    // Short conversations sit at the bottom, by the reply box, and the
    // card is as tall as they need; a long one scrolls, newest at the
    // bottom. (The height is last frame's: the card is drawn again when
    // it changes.)
    let height_id = ui.scope_id().with("height");
    let last: f32 = ctx.data(|d| d.get_temp(height_id)).unwrap_or(0.0);
    let room = area.height() - PAD - 8.0;
    let height = if last <= room + 0.5 {
        let rect = Rect::from_min_size(pos2(area.left() + PAD, area.bottom() - 8.0 - last), vec2(width, last.max(1.0)));
        let mut child = list.new_child(egui::UiBuilder::new().max_rect(rect));
        let start = child.cursor().top();
        messages(&mut child, view, width, time, &mut out);
        child.cursor().top() - start
    } else {
        egui::ScrollArea::vertical()
            .auto_shrink([false, false])
            .stick_to_bottom(true)
            .show(&mut list, |ui| {
                ui.add_space(PAD);
                let start = ui.cursor().top();
                let inner = ui.horizontal(|ui| {
                    ui.add_space(PAD);
                    ui.vertical(|ui| {
                        ui.set_width(width);
                        let start = ui.cursor().top();
                        messages(ui, view, width, time, &mut out);
                        ui.cursor().top() - start
                    })
                    .inner
                });
                let _ = start;
                ui.add_space(8.0);
                inner.inner
            })
            .inner
    };
    if (height - last).abs() > 0.5 {
        ctx.data_mut(|d| d.insert_temp(height_id, height));
        ctx.request_repaint();
    }
    let shown = egui::InnerResponse { inner: height, response: ui.response() };
    out.wants = (HEADER + PAD + shown.inner + 8.0 + compose_h + FOOTER + 2.0).clamp(LEAST_HEIGHT, MOST_HEIGHT);
    out
}

fn messages(ui: &mut egui::Ui, view: &View, width: f32, time: f64, out: &mut Out) {
    let ctx = ui.ctx().clone();
    let mut previous: Option<&Message> = None;
    for (i, m) in view.messages.iter().enumerate() {
        // Who and when, where it changes (or after five minutes).
        let new_group = previous.is_none_or(|p| p.here != m.here || m.at.saturating_sub(p.at) > 300);
        if new_group {
            if previous.is_some() {
                ui.add_space(6.0);
            }
            let who = if m.here { "You".to_owned() } else { m.from.split_whitespace().next().unwrap_or("Viewer").to_owned() };
            let meta = one_line(&ctx, &format!("{who}, {}", clock(m.at)), regular(12.0), 16.0, TEXT_3, width - 8.0);
            let (row, _) = ui.allocate_exact_size(vec2(width, 16.0 + 2.0), Sense::hover());
            let x = if m.here { row.right() - 4.0 - meta.size().x } else { row.left() + 4.0 };
            ui.painter().galley(pos2(x, row.top()), meta, TEXT_3);
        } else {
            ui.add_space(6.0);
        }
        bubble(ui, m, width, i, out);
        previous = Some(m);
    }
    if let Some(d) = view.delivery {
        let color = if d == Delivery::Seen { REACHABLE } else { TEXT_3 };
        let word = one_line(&ctx, &d.word(view.first()), regular(12.0), 16.0, color, width - 8.0);
        ui.add_space(6.0);
        let (row, _) = ui.allocate_exact_size(vec2(width, 16.0), Sense::hover());
        ui.painter().galley(pos2(row.right() - 4.0 - word.size().x, row.top()), word, color);
    }
    if view.typing && view.connected {
        ui.add_space(6.0);
        let (row, _) = ui.allocate_exact_size(vec2(width, 26.0), Sense::hover());
        let rect = Rect::from_min_size(row.min, vec2(14.0 + 6.0 * 3.0 + 4.0 * 2.0 + 14.0, 26.0));
        ui.painter().rect_filled(rect, CornerRadius { nw: 16, ne: 16, sw: 6, se: 16 }, SURFACE_HIGH);
        for k in 0..3 {
            // The design's 1.2 s wave: each dot rises and brightens in turn.
            let phase = ((time / 1.2) - 0.125 * f64::from(k)).rem_euclid(1.0) as f32;
            let lift = if phase < 0.3 { phase / 0.3 } else if phase < 0.6 { 1.0 - (phase - 0.3) / 0.3 } else { 0.0 };
            let alpha = 0.35 + 0.65 * lift;
            let c = pos2(rect.left() + 14.0 + 3.0 + 10.0 * k as f32, rect.center().y - 2.0 * lift);
            ui.painter().circle_filled(c, 3.0, TEXT_3.gamma_multiply(alpha));
        }
        out.animating = true;
    }
    if !view.connected && !view.messages.is_empty() || !view.connected && view.name != "Viewer" {
        ui.add_space(12.0);
        let line = format!("{} disconnected.", view.first());
        let g = one_line(&ctx, &line, regular(13.0), 18.0, TEXT_2, width);
        let (row, _) = ui.allocate_exact_size(vec2(width, 18.0), Sense::hover());
        ui.painter().galley(pos2(row.center().x - g.size().x / 2.0, row.top()), g, TEXT_2);
    }
}

fn bubble(ui: &mut egui::Ui, m: &Message, width: f32, index: usize, out: &mut Out) {
    let max = (width * 0.82).floor();
    let (fill, color) = if m.here { (ACCENT_MUTED, MINE_TEXT) } else { (SURFACE_HIGH, TEXT) };
    let mut job = LayoutJob::default();
    let plain = format(regular(14.0), 20.0, color);
    let link = TextFormat { color: ACCENT, underline: Stroke::new(1.0, ACCENT), ..plain.clone() };
    let found = links(&m.text);
    let mut at = 0;
    for r in &found {
        job.append(&m.text[at..r.start], 0.0, plain.clone());
        job.append(&m.text[r.clone()], 0.0, link.clone());
        at = r.end;
    }
    job.append(&m.text[at..], 0.0, plain);
    job.wrap.max_width = max - 24.0;
    let galley = ui.ctx().fonts_mut(|f| f.layout_job(job));
    let size = galley.size() + vec2(24.0, 16.0);
    let (row, _) = ui.allocate_exact_size(vec2(width, size.y), Sense::hover());
    let rect = if m.here { Rect::from_min_size(pos2(row.right() - size.x, row.top()), size) } else { Rect::from_min_size(row.min, size) };
    let corners = if m.here { CornerRadius { nw: 16, ne: 16, sw: 16, se: 6 } } else { CornerRadius { nw: 16, ne: 16, sw: 6, se: 16 } };
    ui.painter().rect_filled(rect, corners, fill);
    let text_at = rect.min + vec2(12.0, 8.0);
    let resp = ui.interact(rect, ui.scope_id().with(("bubble", index)), Sense::click());
    // A link under the pointer: a hand, and opened on a click.
    let over = resp.hover_pos().and_then(|p| {
        let c = galley.cursor_from_pos(p - text_at).index.0;
        let byte = m.text.char_indices().nth(c).map_or(m.text.len(), |(b, _)| b);
        found.iter().find(|r| r.start <= byte && byte < r.end).cloned()
    });
    ui.painter().galley(text_at, galley, color);
    if over.is_some() {
        ui.ctx().set_cursor_icon(egui::CursorIcon::PointingHand);
    }
    if resp.clicked()
        && let Some(r) = over
    {
        out.link = Some(m.text[r].to_owned());
    }
    // Copy, as everywhere.
    let text = m.text.clone();
    resp.context_menu(|ui| {
        if ui.button("Copy").clicked() {
            ui.ctx().copy_text(text);
            ui.close();
        }
    });
}

/// The pill's width for [view], in points.
pub fn pill_width(ctx: &egui::Context, view: &View) -> f32 {
    let text = one_line(ctx, &latest(view), regular(13.0), 18.0, TEXT_2, 180.0);
    let badge = (view.unread > 0).then(|| ctx.fonts_mut(|f| f.layout_no_wrap(badge(view.unread), bold(12.0), ON_ACCENT)).size().x.max(8.0) + 10.0 + 8.0);
    (1.0 + 6.0 + 32.0 + 8.0 + text.size().x + badge.unwrap_or(0.0) + 14.0 + 1.0).ceil()
}

/// The latest line, for the pill.
fn latest(view: &View) -> String {
    if !view.connected {
        return format!("{} disconnected.", view.first());
    }
    match view.messages.last() {
        Some(m) if m.here => format!("You: {}", m.text.lines().next().unwrap_or_default()),
        Some(m) => m.text.lines().next().unwrap_or_default().to_owned(),
        None => format!("Chat with {}", view.first()),
    }
}

/// The card minimized: a pill with the avatar, the latest line and the
/// unread count. A click opens the card again.
pub fn pill(ui: &mut egui::Ui, view: &View) -> Out {
    let mut out = Out::default();
    let ctx = ui.ctx().clone();
    let full = ui.max_rect();
    let resp = ui.interact(full, ui.scope_id().with("pill"), Sense::click_and_drag()).on_hover_cursor(egui::CursorIcon::PointingHand);
    let painter = ui.painter();
    let border = if resp.hovered() { BORDER_HOVER } else { BORDER_STRONG };
    painter.rect(full, CornerRadius::same(255), SURFACE, Stroke::new(1.0, border), StrokeKind::Inside);
    avatar(painter, pos2(full.left() + 1.0 + 6.0 + 16.0, full.center().y), &view.name);
    let text = one_line(&ctx, &latest(view), regular(13.0), 18.0, TEXT_2, 180.0);
    let x = full.left() + 1.0 + 6.0 + 32.0 + 8.0;
    let text_w = text.size().x;
    painter.galley(pos2(x, full.center().y - 9.0), text, TEXT_2);
    if view.unread > 0 {
        let g = ctx.fonts_mut(|f| f.layout_no_wrap(badge(view.unread), bold(12.0), ON_ACCENT));
        let w = g.size().x.max(8.0) + 10.0;
        let r = Rect::from_min_size(pos2(x + text_w + 8.0, full.center().y - 9.0), vec2(w, 18.0));
        painter.rect_filled(r, CornerRadius::same(9), ACCENT);
        painter.galley(pos2(r.center().x - g.size().x / 2.0, r.center().y - g.size().y / 2.0), g, ON_ACCENT);
    }
    if resp.drag_started() {
        out.drag = true;
    } else if resp.clicked() {
        out.restore = true;
    }
    out.wants = PILL_HEIGHT;
    out
}

/// A note on the card (see crate::notes), as shown.
#[derive(Clone, Debug, Default)]
pub struct NoteView {
    pub id: String,
    /// Who left it, in full.
    pub from: String,
    pub text: String,
    /// When, in seconds since 1970.
    pub at: u64,
}

impl From<crate::notes::Note> for NoteView {
    fn from(n: crate::notes::Note) -> Self {
        NoteView { id: n.id, from: n.from, text: n.text, at: n.at }
    }
}

/// How long ago [at] was, as the app and the web console say it ("Just
/// now", "5 min ago", "2 h ago", "Yesterday", "3 days ago", then the
/// date), by this computer's calendar.
pub fn ago(at: u64, now: u64) -> String {
    ago_at(at, now, crate::logs::utc_offset(std::time::UNIX_EPOCH + std::time::Duration::from_secs(now)))
}

fn ago_at(at: u64, now: u64, offset: i64) -> String {
    let s = now.saturating_sub(at);
    if s < 45 {
        return "Just now".to_owned();
    }
    if s < 3600 {
        return format!("{} min ago", (s / 60).max(1));
    }
    if s < 86_400 {
        return format!("{} h ago", s / 3600);
    }
    let day = |t: u64| (t as i64 + offset).div_euclid(86_400);
    match day(now) - day(at) {
        1 => "Yesterday".to_owned(),
        d if d < 7 => format!("{d} days ago"),
        _ => {
            // Days since 1970 to a month and day (Howard Hinnant's civil_from_days).
            let z = day(at) + 719_468;
            let era = z.div_euclid(146_097);
            let doe = z - era * 146_097;
            let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
            let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
            let mp = (5 * doy + 2) / 153;
            let d = doy - (153 * mp + 2) / 5 + 1;
            let m = if mp < 10 { mp + 3 } else { mp - 9 };
            let y = yoe + era * 400 + i64::from(m <= 2);
            let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(m - 1) as usize];
            let this_year = {
                let z = day(now) + 719_468;
                let era = z.div_euclid(146_097);
                let doe = z - era * 146_097;
                let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
                let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
                let mp = (5 * doy + 2) / 153;
                yoe + era * 400 + i64::from(mp >= 10)
            };
            if y == this_year { format!("{month} {d}") } else { format!("{month} {d}, {y}") }
        }
    }
}

/// The footer of the note card: Got It, and the paging when there's more
/// than one.
const NOTE_FOOTER: f32 = 12.0 + 36.0 + 12.0;
/// The note card's least height.
pub const NOTE_LEAST: f32 = 150.0;

/// The paging arrows: a chevron left or right.
fn chevron(painter: &egui::Painter, center: Pos2, left: bool, color: Color32) {
    let d = if left { -1.0 } else { 1.0 };
    let stroke = Stroke::new(2.0, color);
    let pts = vec![center + vec2(-2.5 * d, -5.0), center + vec2(2.5 * d, 0.0), center + vec2(-2.5 * d, 5.0)];
    painter.add(egui::Shape::line(pts, stroke));
}

/// A note at the computer, filling [ui]: "Note from Sam Rivera", how long
/// ago, the note (its links as text), Got It, and "1 of 2" with arrows
/// when several wait. [page]: which one, newest first. [now]: seconds
/// since 1970.
pub fn note_card(ui: &mut egui::Ui, notes: &[NoteView], page: usize, now: u64) -> Out {
    let mut out = Out::default();
    let ctx = ui.ctx().clone();
    let full = ui.max_rect();
    let painter = ui.painter().clone();
    painter.rect(full, CornerRadius::same(16), SURFACE, Stroke::new(1.0, BORDER_STRONG), StrokeKind::Inside);
    let inner = full.shrink(1.0);
    let Some(note) = notes.get(page.min(notes.len().saturating_sub(1))) else {
        out.wants = NOTE_LEAST;
        return out;
    };

    // The header: who left it, and when. Dragged by it, as the chat card.
    let header = Rect::from_min_size(inner.min, vec2(inner.width(), HEADER - 1.0));
    let drag = ui.interact(header, ui.scope_id().with("drag"), Sense::click_and_drag());
    if drag.drag_started() {
        out.drag = true;
    }
    avatar(&painter, pos2(inner.left() + 12.0 + 16.0, inner.top() + 10.0 + 16.0), &note.from);
    let text_left = inner.left() + 12.0 + 32.0 + 10.0;
    let text_width = inner.right() - 14.0 - text_left;
    let top = inner.top() + 10.0 + (32.0 - 34.0) / 2.0;
    let title = one_line(&ctx, &format!("Note from {}", note.from), semibold(14.0), 18.0, TEXT, text_width);
    painter.galley(pos2(text_left, top), title, TEXT);
    let when = one_line(&ctx, &ago(note.at, now), regular(12.0), 16.0, TEXT_3, text_width);
    painter.galley(pos2(text_left, top + 18.0), when, TEXT_3);
    painter.hline(inner.x_range(), inner.top() + HEADER - 1.0, Stroke::new(1.0, BORDER));

    // The footer: the paging, then Got It (primary, last).
    let footer_top = inner.bottom() - NOTE_FOOTER;
    painter.hline(inner.x_range(), footer_top, Stroke::new(1.0, BORDER));
    let got = ctx.fonts_mut(|f| f.layout_no_wrap("Got It".to_owned(), semibold(14.0), ON_ACCENT));
    let button = Rect::from_min_size(pos2(inner.right() - 12.0 - (got.size().x + 32.0), footer_top + 12.0), vec2(got.size().x + 32.0, 36.0));
    let got_it = ui.interact(button, ui.scope_id().with(("got-it", &note.id)), Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
    painter.rect_filled(button, CornerRadius::same(10), if got_it.hovered() { ACCENT_HOVER } else { ACCENT });
    painter.galley(button.center() - got.size() / 2.0, got, ON_ACCENT);
    if got_it.clicked() {
        out.got_it = Some(note.id.clone());
    }
    if notes.len() > 1 {
        let at = page.min(notes.len() - 1);
        let y = footer_top + 12.0 + 18.0;
        let prev = Rect::from_center_size(pos2(inner.left() + 12.0 + 16.0, y), vec2(32.0, 32.0));
        let count = ctx.fonts_mut(|f| f.layout_no_wrap(format!("{} of {}", at + 1, notes.len()), regular(13.0), TEXT_2));
        let next = Rect::from_center_size(pos2(prev.right() + 6.0 + count.size().x + 6.0 + 16.0, y), vec2(32.0, 32.0));
        painter.galley(pos2(prev.right() + 6.0, y - count.size().y / 2.0), count, TEXT_2);
        for (rect, left, to, word) in [(prev, true, at.checked_sub(1), "Newer"), (next, false, (at + 1 < notes.len()).then_some(at + 1), "Older")] {
            let r = ui.interact(rect, ui.scope_id().with(("page", left)), if to.is_some() { Sense::click() } else { Sense::hover() });
            let r = if to.is_some() { r.on_hover_text(word) } else { r };
            if to.is_some() && r.hovered() {
                painter.rect_filled(rect, CornerRadius::same(8), SURFACE_HIGH);
            }
            chevron(&painter, rect.center(), left, if to.is_none() { TEXT_3.gamma_multiply(0.5) } else if r.hovered() { TEXT } else { TEXT_2 });
            if r.clicked() {
                out.page = to;
            }
        }
    }

    // The note, scrolling when it's long.
    let width = inner.width() - 2.0 * PAD;
    let mut job = LayoutJob::single_section(note.text.clone(), format(regular(14.0), 20.0, TEXT));
    job.wrap.max_width = width;
    let galley = ctx.fonts_mut(|f| f.layout_job(job));
    let text_h = galley.size().y;
    let area = Rect::from_min_max(pos2(inner.left(), inner.top() + HEADER), pos2(inner.right(), footer_top));
    let mut body = ui.new_child(egui::UiBuilder::new().max_rect(area));
    body.set_clip_rect(area);
    egui::ScrollArea::vertical().id_salt(("note", &note.id)).auto_shrink([false, false]).show(&mut body, |ui| {
        ui.add_space(PAD);
        ui.horizontal(|ui| {
            ui.add_space(PAD);
            let (rect, _) = ui.allocate_exact_size(vec2(width, text_h), Sense::hover());
            ui.painter().galley(rect.min, galley, TEXT);
        });
        ui.add_space(PAD);
    });
    out.wants = (HEADER + PAD + text_h + PAD + NOTE_FOOTER + 2.0).clamp(NOTE_LEAST, MOST_HEIGHT);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_note_s_age_reads_as_everywhere_else() {
        let now = 1_765_800_000;
        assert_eq!(ago_at(now - 10, now, 0), "Just now");
        assert_eq!(ago_at(now - 50, now, 0), "1 min ago");
        assert_eq!(ago_at(now - 5 * 60, now, 0), "5 min ago");
        assert_eq!(ago_at(now - 2 * 3600, now, 0), "2 h ago");
        // 2025-12-15 12:00 UTC is now: the day before, then days, then the date.
        assert_eq!(ago_at(now - 30 * 3600, now, 0), "Yesterday");
        assert_eq!(ago_at(now - 3 * 86_400, now, 0), "3 days ago");
        assert_eq!(ago_at(now - 20 * 86_400, now, 0), "Nov 25");
        assert_eq!(ago_at(now - 400 * 86_400, now, 0), "Nov 10, 2024");
    }

    #[test]
    fn the_colors_are_periscope_s_tokens() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../design/tokens.json");
        let tokens: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        let dark = &tokens["color"]["dark"];
        let hex = |c: Color32| format!("#{:02X}{:02X}{:02X}", c.r(), c.g(), c.b());
        for (name, ours) in [
            ("surface", SURFACE),
            ("surfaceHigh", SURFACE_HIGH),
            ("border", BORDER),
            ("borderStrong", BORDER_STRONG),
            ("borderHover", BORDER_HOVER),
            ("textPrimary", TEXT),
            ("textSecondary", TEXT_2),
            ("textFaint", TEXT_3),
            ("accent", ACCENT),
            ("accentHover", ACCENT_HOVER),
            ("accentMuted", ACCENT_MUTED),
            ("onAccent", ON_ACCENT),
            ("reachable", REACHABLE),
            ("unreachable", UNREACHABLE),
            ("mono", FIELD),
        ] {
            assert_eq!(dark[name].as_str(), Some(hex(ours).as_str()), "{name}");
        }
    }

    #[test]
    fn times_read_as_a_clock() {
        assert_eq!(clock_at(0, 0), "12:00 AM");
        assert_eq!(clock_at(16 * 3600 + 41 * 60, 0), "4:41 PM");
        assert_eq!(clock_at(12 * 3600 + 5 * 60, 0), "12:05 PM");
        // Five hours behind UTC.
        assert_eq!(clock_at(21 * 3600 + 41 * 60, -5 * 3600), "4:41 PM");
    }

    #[test]
    fn badges_stop_at_nine() {
        assert_eq!(badge(1), "1");
        assert_eq!(badge(9), "9");
        assert_eq!(badge(10), "9+");
    }

    #[test]
    fn links_are_found_without_the_sentence_s_end() {
        let t = "The notes are at https://docs.example.com/restart. And http://x.y/a?b=c, ok";
        let found: Vec<&str> = links(t).into_iter().map(|r| &t[r]).collect();
        assert_eq!(found, vec!["https://docs.example.com/restart", "http://x.y/a?b=c"]);
        assert!(links("no link https:// here").is_empty());
        assert!(links("plain").is_empty());
    }
}
