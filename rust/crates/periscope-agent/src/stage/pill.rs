//! "{name} is drawing": a small pill at the top center of the monitor
//! being drawn on, in the chat card's look (Periscope's tokens and font,
//! drawn by egui on the CPU, see card/raster.rs), with the person's color
//! as a dot and a soft shadow, faded out a moment after they stop.

use egui::epaint::{CornerRadius, Stroke, StrokeKind};
use egui::{Color32, FontFamily, FontId, Rect, pos2, vec2};

use super::Screen;
use super::raster::{Pixels, Px, rgb};
use crate::card::raster::{Canvas, Shadow};
use crate::card::ui::tokens::{BORDER_STRONG, SURFACE, TEXT};

/// Its height, and how far it sits from the top (points).
const HEIGHT: f32 = 34.0;
const TOP: f32 = 16.0;
/// Room around it for its shadow (points): the design's 0 8px 24px.
const ROOM: f32 = 24.0;

#[derive(Default)]
pub struct Pill {
    ctx: Option<egui::Context>,
    key: Option<(String, String, u32)>,
    canvas: Canvas,
    shadow: Shadow,
}

impl Pill {
    /// The words on it, as the agent's other words: US English, sentence case.
    pub fn words(name: &str) -> String {
        format!("{} is drawing", if name.trim().is_empty() { "Someone" } else { name.trim() })
    }

    fn render(&mut self, name: &str, hex: &str, scale: f32) {
        let key = (name.to_owned(), hex.to_owned(), scale.to_bits());
        if self.key.as_ref() == Some(&key) {
            return;
        }
        let ctx = self.ctx.get_or_insert_with(|| {
            let c = egui::Context::default();
            crate::card::ui::setup(&c);
            c
        });
        let text = Self::words(name);
        let font = FontId::new(13.0, FontFamily::Name("semibold".into()));
        let [r, g, b] = rgb(hex);
        // Twice: the fonts load in the first.
        for _ in 0..2 {
            let width = ctx.fonts_mut(|f| f.layout_no_wrap(text.clone(), font.clone(), TEXT).size().x).ceil() + 14.0 + 8.0 + 8.0 + 16.0;
            let window = vec2(width + 2.0 * ROOM, HEIGHT + 2.0 * ROOM);
            let pill = Rect::from_min_size(pos2(ROOM, ROOM - 8.0), vec2(width, HEIGHT));
            let mut input = egui::RawInput { screen_rect: Some(Rect::from_min_size(egui::Pos2::ZERO, window)), ..Default::default() };
            input.viewports.entry(egui::ViewportId::ROOT).or_default().native_pixels_per_point = Some(scale);
            let (text, font) = (text.clone(), font.clone());
            let mut output = ctx.run_ui(input, |ui| {
                let p = ui.painter();
                p.rect(pill, CornerRadius::same(255), SURFACE, Stroke::new(1.0, BORDER_STRONG), StrokeKind::Inside);
                p.circle_filled(pos2(pill.left() + 14.0 + 4.0, pill.center().y), 4.0, Color32::from_rgb(r, g, b));
                let galley = ui.ctx().fonts_mut(|f| f.layout_no_wrap(text.clone(), font.clone(), TEXT));
                p.galley(pos2(pill.left() + 14.0 + 8.0 + 8.0, pill.center().y - galley.size().y / 2.0), galley, TEXT);
            });
            let (w, h) = ((window.x * scale).round() as usize, (window.y * scale).round() as usize);
            self.canvas.begin(w, h);
            self.canvas.set_textures(&mut output.textures_delta);
            let prims = ctx.tessellate(std::mem::take(&mut output.shapes), output.pixels_per_point);
            self.canvas.paint(&prims, output.pixels_per_point);
            self.canvas.free_textures(&mut output.textures_delta);
            self.shadow.draw(&mut self.canvas, (pill.min.x * scale, pill.min.y * scale, pill.width() * scale, pill.height() * scale), HEIGHT / 2.0 * scale, 8.0 * scale, 24.0 * scale, 0.35);
        }
        self.key = Some(key);
    }

    /// Where it goes on [screen] (its pixels): top center.
    pub fn place(&mut self, name: &str, screen: &Screen) -> Px {
        self.render(name, self.key.as_ref().map_or("#e2b451", |k| k.1.as_str()).to_owned().as_str(), screen.ui);
        let (w, h) = (self.canvas.width as i32, self.canvas.height as i32);
        let x = (screen.px_w as i32 - w) / 2;
        let y = ((TOP + 8.0 - ROOM) * screen.ui).round() as i32;
        Px { l: x, t: y, r: x + w, b: y + h }
    }

    pub fn paint(&mut self, px: &mut Pixels, clip: Px, screen: &Screen, name: &str, hex: &str, alpha: f32) {
        self.render(name, hex, screen.ui);
        let at = self.place(name, screen);
        px.picture(clip, at.l, at.t, self.canvas.width, self.canvas.height, &self.canvas.pixels, alpha);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The pill is solid: its middle fully covers what's under it, and
    /// its words show on it.
    #[test]
    fn the_pill_is_solid() {
        let mut p = Pill::default();
        p.render("Jodie", "#3dd9a4", 1.0);
        let (w, h) = (p.canvas.width, p.canvas.height);
        let at = |x: usize, y: usize| p.canvas.pixels[y * w + x];
        let mid = at(w / 2, (ROOM - 8.0 + HEIGHT / 2.0) as usize);
        eprintln!("{w}x{h} middle {mid:?} corner {:?}", at(0, 0));
        assert_eq!(mid[3], 255, "solid ({mid:?})");
        assert!(at(0, 0)[3] < 10);
    }
}
