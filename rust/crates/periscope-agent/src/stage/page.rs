//! Privacy Mode's page (see crate::privacy): every monitor at the computer
//! covered, opaque, in the canvas color, with a card in the middle in the
//! chat card's look (Periscope's tokens and font, drawn by egui on the
//! CPU, see card/raster.rs) saying who's working on the computer, what
//! happens next and how to end it now. Left out of the capture with the
//! rest of the layer (Windows 10 2004 and later), so the viewer sees the
//! desktop; Draw's strokes and pill are drawn above it.

use std::collections::HashMap;
use std::sync::Mutex;

use egui::epaint::{CornerRadius, Stroke, StrokeKind};
use egui::text::LayoutJob;
use egui::{Align, Color32, FontFamily, FontId, Rect, TextFormat, pos2, vec2};

use super::raster::{Pixels, Px};
use super::{Scene, Screen};
use crate::card::raster::{Canvas, Shadow};
use crate::card::ui::tokens::{ACCENT, ACCENT_MUTED, BORDER, BORDER_STRONG, SURFACE, SURFACE_HIGH, TEXT, TEXT_2};

/// The page's own color: the design's canvas.
pub const CANVAS: [u8; 3] = [0x16, 0x18, 0x1C];

/// The card's width and padding (points), and room for its shadow.
const WIDTH: f32 = 520.0;
const PAD: f32 = 36.0;
const ROOM: f32 = 48.0;

/// The words on it, as the agent's other words: US English, sentence case.
pub fn title(name: &str) -> String {
    format!("{} is working on this computer", shown_name(name))
}

/// The name as the page shows it, "Someone" for none (the viewer's confirm
/// is told it, About::privacy_name).
pub fn shown_name(name: &str) -> &str {
    if name.trim().is_empty() { "Someone" } else { name.trim() }
}

/// What happens while it's on and once they're done: it locks when they
/// leave (see crate::privacy), which is what turning it off from the
/// viewer doesn't do, so the page says leaving, not "done".
pub const BODY: &str = "The screen is hidden while they work.\nThe computer locks when they leave.";
pub const END_NOW: &str = "To end it now, press";
pub const KEYS: [&str; 3] = ["Ctrl", "Alt", "Del"];

/// The detective, Privacy Mode's icon on every side (Phosphor, MIT; the one
/// glyph, U+E83E, cut from assets/fonts/Phosphor.ttf).
const GLYPH: &[u8] = include_bytes!("privacy-glyph.ttf");
const GLYPH_CHAR: &str = "\u{e83e}";

struct Card {
    ctx: egui::Context,
    canvas: Canvas,
    shadow: Shadow,
    key: Option<(String, u32)>,
}

impl Card {
    fn new() -> Self {
        let ctx = egui::Context::default();
        crate::card::ui::setup(&ctx);
        ctx.add_font(egui::epaint::text::FontInsert::new(
            "privacy-glyph",
            egui::FontData::from_static(GLYPH),
            // First in the words' family: it has only the one glyph, which
            // no other font here has.
            vec![egui::epaint::text::InsertFontFamily { family: FontFamily::Proportional, priority: egui::epaint::text::FontPriority::Highest }],
        ));
        Self { ctx, canvas: Canvas::default(), shadow: Shadow::default(), key: None }
    }

    /// The card for [name] at [scale] pixels a point, in [Card::canvas]
    /// with its shadow around it.
    fn render(&mut self, name: &str, scale: f32) {
        let key = (name.to_owned(), scale.to_bits());
        if self.key.as_ref() == Some(&key) {
            return;
        }
        let inner = WIDTH - 2.0 * PAD;
        let job = |text: &str, size: f32, family: FontFamily, color: Color32, gap: f32| {
            let mut j = LayoutJob::single_section(text.to_owned(), TextFormat { font_id: FontId::new(size, family), color, line_height: Some(size * gap), ..Default::default() });
            j.halign = Align::Center;
            j.wrap.max_width = inner;
            j
        };
        let title = title(name);
        // Twice: the fonts load in the first.
        for _ in 0..2 {
            let (t, b, e, k) = self.ctx.fonts_mut(|f| {
                (
                    f.layout_job(job(&title, 22.0, FontFamily::Name("bold".into()), TEXT, 1.3)),
                    f.layout_job(job(BODY, 15.0, FontFamily::Proportional, TEXT_2, 1.45)),
                    f.layout_no_wrap(END_NOW.to_owned(), FontId::new(14.0, FontFamily::Proportional), TEXT_2),
                    KEYS.map(|k| f.layout_no_wrap(k.to_owned(), FontId::new(13.0, FontFamily::Name("semibold".into())), TEXT)),
                )
            });
            let icon = 64.0;
            let key_h = 26.0;
            let key_w: Vec<f32> = k.iter().map(|g| (g.size().x + 18.0).max(34.0)).collect();
            let foot_w = e.size().x + 10.0 + key_w.iter().sum::<f32>() + 6.0 * 2.0;
            let height = PAD + icon + 20.0 + t.size().y + 10.0 + b.size().y + 24.0 + 1.0 + 20.0 + key_h + PAD - 4.0;
            let window = vec2(WIDTH + 2.0 * ROOM, height + 2.0 * ROOM);
            let card = Rect::from_min_size(pos2(ROOM, ROOM - 10.0), vec2(WIDTH, height));
            let mut input = egui::RawInput { screen_rect: Some(Rect::from_min_size(egui::Pos2::ZERO, window)), ..Default::default() };
            input.viewports.entry(egui::ViewportId::ROOT).or_default().native_pixels_per_point = Some(scale);
            let (t, b, e, k) = (t.clone(), b.clone(), e.clone(), k.clone());
            let mut output = self.ctx.run_ui(input, |ui| {
                let p = ui.painter();
                p.rect(card, CornerRadius::same(16), SURFACE, Stroke::new(1.0, BORDER_STRONG), StrokeKind::Inside);
                let mid = card.center().x;
                let mut y = card.top() + PAD;
                p.circle_filled(pos2(mid, y + icon / 2.0), icon / 2.0, ACCENT_MUTED);
                p.text(pos2(mid, y + icon / 2.0), egui::Align2::CENTER_CENTER, GLYPH_CHAR, FontId::new(36.0, FontFamily::Proportional), ACCENT);
                y += icon + 20.0;
                p.galley(pos2(mid, y), t.clone(), TEXT);
                y += t.size().y + 10.0;
                p.galley(pos2(mid, y), b.clone(), TEXT_2);
                y += b.size().y + 24.0;
                p.hline(card.left() + PAD..=card.right() - PAD, y, Stroke::new(1.0, BORDER));
                y += 1.0 + 20.0;
                let mut x = mid - foot_w / 2.0;
                p.galley(pos2(x, y + (key_h - e.size().y) / 2.0), e.clone(), TEXT_2);
                x += e.size().x + 10.0;
                for (g, w) in k.iter().zip(&key_w) {
                    let r = Rect::from_min_size(pos2(x, y), vec2(*w, key_h));
                    p.rect(r, CornerRadius::same(6), SURFACE_HIGH, Stroke::new(1.0, BORDER_STRONG), StrokeKind::Inside);
                    p.galley(pos2(r.center().x - g.size().x / 2.0, r.center().y - g.size().y / 2.0), g.clone(), TEXT);
                    x += w + 6.0;
                }
            });
            let (w, h) = ((window.x * scale).round() as usize, (window.y * scale).round() as usize);
            self.canvas.begin(w, h);
            self.canvas.set_textures(&mut output.textures_delta);
            let prims = self.ctx.tessellate(std::mem::take(&mut output.shapes), output.pixels_per_point);
            self.canvas.paint(&prims, output.pixels_per_point);
            self.canvas.free_textures(&mut output.textures_delta);
            self.shadow.draw(&mut self.canvas, (card.min.x * scale, card.min.y * scale, card.width() * scale, card.height() * scale), 16.0 * scale, 14.0 * scale, 40.0 * scale, 0.45);
        }
        self.key = Some(key);
    }
}

/// The page, on the layer while Privacy Mode is on.
#[derive(Default)]
pub struct Page {
    /// Who's working (shown while Some).
    on: Mutex<Option<String>>,
    /// The card, drawn once for each monitor's scale.
    cards: Mutex<HashMap<u32, Card>>,
}

impl Page {
    /// Shown for [name], or gone (None).
    pub fn set(&self, name: Option<String>) {
        *self.on.lock().unwrap() = name;
        super::poke();
    }

    pub fn is_on(&self) -> bool {
        self.on.lock().unwrap().is_some()
    }
}

impl Scene for Page {
    fn covers(&self, screen: &Screen, _now: u64) -> Px {
        if self.is_on() { Px { l: 0, t: 0, r: screen.px_w as i32, b: screen.px_h as i32 } } else { super::raster::NOTHING }
    }

    fn paint(&self, px: &mut Pixels, clip: Px, screen: &Screen, _now: u64) {
        let Some(name) = self.on.lock().unwrap().clone() else { return };
        px.fill(clip, CANVAS);
        let mut cards = self.cards.lock().unwrap();
        let card = cards.entry(screen.ui.to_bits()).or_insert_with(Card::new);
        card.render(&name, screen.ui);
        let (w, h) = (card.canvas.width as i32, card.canvas.height as i32);
        let (x, y) = ((screen.px_w as i32 - w) / 2, (screen.px_h as i32 - h) / 2);
        px.picture(clip, x, y, card.canvas.width, card.canvas.height, &card.canvas.pixels, 1.0);
    }

    fn next_change(&self, _now: u64) -> Option<u64> {
        None
    }

    fn shown(&self, _now: u64) -> bool {
        self.is_on()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The page covers the whole monitor, opaque, in the canvas color at
    /// its edge, with the card (lighter, its words on it) in the middle.
    /// PERISCOPE_PAGE_PNG=path writes what it drew, to look at.
    #[test]
    fn the_page_covers_everything_with_its_card_in_the_middle() {
        let page = Page::default();
        let screen = Screen { x: 0.0, y: 0.0, width: 1600.0, height: 900.0, scale: 1.0, ui: 1.0, px_w: 1600, px_h: 900, first: true };
        assert!(!page.shown(0));
        assert_eq!(page.covers(&screen, 0), super::super::raster::NOTHING);
        *page.on.lock().unwrap() = Some("Jodie".into());
        assert!(page.shown(0));
        let all = page.covers(&screen, 0);
        assert_eq!(all, Px { l: 0, t: 0, r: 1600, b: 900 });
        let mut px = Pixels::new(1600, 900);
        page.paint(&mut px, all, &screen, 0);
        for (x, y) in [(0, 0), (1599, 899), (100, 450), (800, 20)] {
            assert_eq!(px.alpha_at(x, y), 255, "opaque at {x},{y}");
            let i = (y * 1600 + x) * 4;
            assert_eq!([px.data[i + 2], px.data[i + 1], px.data[i]], CANVAS, "the canvas at {x},{y}");
        }
        let i = (450 * 1600 + 800) * 4;
        assert_ne!([px.data[i + 2], px.data[i + 1], px.data[i]], CANVAS, "the card in the middle");
        if let Ok(path) = std::env::var("PERISCOPE_PAGE_PNG") {
            // A PPM (opaque, so RGB is all of it).
            let mut ppm = b"P6\n1600 900\n255\n".to_vec();
            ppm.extend(px.data.chunks_exact(4).flat_map(|p| [p[2], p[1], p[0]]));
            std::fs::write(path, ppm).unwrap();
        }
    }

    #[test]
    fn its_words() {
        assert_eq!(title("Jodie Rivera"), "Jodie Rivera is working on this computer");
        assert_eq!(title(" "), "Someone is working on this computer");
        assert_eq!(shown_name(" Jay "), "Jay");
        assert_eq!(shown_name(""), "Someone", "the viewer's confirm says the same (About::privacy_name)");
        assert!(!BODY.contains('\u{2014}'));
    }
}
