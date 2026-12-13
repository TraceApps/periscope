//! Named pointers at the computer (Together): where each person on it
//! points, an arrow in their color with their name beside it, so the person
//! there knows who's who (RustDesk's and Jump's way). Whoever's in control
//! moves the computer's own pointer: theirs is only their name, beside it.
//! On Windows the layer is left out of the capture, and each viewer draws
//! the others' pointers itself (wire "U"); elsewhere the picture has them.
//! One gone still for [STILL_FOR] fades (the same rule every viewer's
//! together logic has).

use std::collections::HashMap;
use std::sync::Mutex;

use egui::epaint::{CornerRadius, PathShape, PathStroke};
use egui::{Color32, FontFamily, FontId, Rect, Shape, pos2, vec2};

use super::raster::{NOTHING, Pixels, Px, rgb};
use super::{Scene, Screen};
use crate::card::raster::Canvas;

/// How long a pointer that hasn't moved stays, then how long it fades.
pub const STILL_FOR: u64 = 5000;
const FADE: u64 = 400;

/// One person's pointer, on the desktop.
#[derive(Debug, Clone, PartialEq)]
pub struct Named {
    pub id: u32,
    pub name: String,
    pub hex: String,
    pub x: f32,
    pub y: f32,
    /// An arrow of its own (not whoever's in control, whose is the
    /// computer's own pointer).
    pub arrow: bool,
    /// When it last moved (the stage's clock, ms).
    pub at: u64,
}

/// Each pointer's picture: drawn once for its name, color and scale.
struct Drawn {
    key: (String, String, bool, u32),
    canvas: Canvas,
    /// The tip's place in the picture (pixels).
    tip: (i32, i32),
}

#[derive(Default)]
pub struct Pointers {
    list: Mutex<Vec<Named>>,
    drawn: Mutex<HashMap<u32, Drawn>>,
}

/// How far a still pointer has faded at [now]: 1 while it's fresh, 0 once
/// it's gone.
pub fn alpha(at: u64, now: u64) -> f32 {
    let still = now.saturating_sub(at);
    if still <= STILL_FOR {
        1.0
    } else if still >= STILL_FOR + FADE {
        0.0
    } else {
        1.0 - (still - STILL_FOR) as f32 / FADE as f32
    }
}

impl Pointers {
    /// Everyone's pointers now.
    pub fn set(&self, list: Vec<Named>) {
        let mut l = self.list.lock().unwrap();
        if *l != list {
            self.drawn.lock().unwrap().retain(|id, _| list.iter().any(|n| n.id == *id));
            *l = list;
            drop(l);
            super::poke();
        }
    }

    fn draw(&self, n: &Named, scale: f32) -> (usize, usize, Vec<[u8; 4]>, (i32, i32)) {
        let mut drawn = self.drawn.lock().unwrap();
        let key = (n.name.clone(), n.hex.clone(), n.arrow, scale.to_bits());
        if let Some(d) = drawn.get(&n.id).filter(|d| d.key == key) {
            return (d.canvas.width, d.canvas.height, d.canvas.pixels.clone(), d.tip);
        }
        // A context of its own for each picture: one kept between them
        // sends its font atlas only to the first canvas, so every later one
        // (the next person, the next session) came out blank.
        let ctx = egui::Context::default();
        crate::card::ui::setup(&ctx);
        let [r, g, b] = rgb(&n.hex);
        let color = Color32::from_rgb(r, g, b);
        // Dark words on the lighter colors, as the viewers' tags.
        let ink = if u32::from(r) * 299 + u32::from(g) * 587 + u32::from(b) * 114 > 150_000 { Color32::from_rgb(0x14, 0x16, 0x1a) } else { Color32::WHITE };
        let font = FontId::new(12.0, FontFamily::Name("semibold".into()));
        let name = if n.name.trim().is_empty() { "Someone".to_owned() } else { n.name.trim().to_owned() };
        let mut canvas = Canvas::default();
        let tip = (2.0, 2.0);
        for _ in 0..2 {
            let text_w = ctx.fonts_mut(|f| f.layout_no_wrap(name.clone(), font.clone(), ink).size().x).ceil();
            // The arrow, 24 points tall (the design's), then the tag below
            // and right of its tip; whoever's in control: the tag only,
            // clear of the computer's own pointer.
            let tag = Rect::from_min_size(if n.arrow { pos2(tip.0 + 14.0, tip.1 + 18.0) } else { pos2(tip.0 + 16.0, tip.1 + 22.0) }, vec2(text_w + 14.0, 20.0));
            let window = vec2(tag.right() + 4.0, tag.bottom() + 4.0);
            let mut input = egui::RawInput { screen_rect: Some(Rect::from_min_size(egui::Pos2::ZERO, window)), ..Default::default() };
            input.viewports.entry(egui::ViewportId::ROOT).or_default().native_pixels_per_point = Some(scale);
            let (name, font, arrow) = (name.clone(), font.clone(), n.arrow);
            let mut output = ctx.run_ui(input, |ui| {
                let p = ui.painter();
                if arrow {
                    let o = pos2(tip.0, tip.1);
                    // The design's arrow: M4 3 l7 17 2-7 7-2z, from its tip.
                    let pts = [(0.0, 0.0), (7.0, 17.0), (9.0, 10.0), (16.0, 8.0)].map(|(x, y)| pos2(o.x + x * 1.1, o.y + y * 1.1));
                    p.add(Shape::Path(PathShape { points: pts.to_vec(), closed: true, fill: color, stroke: PathStroke::new(1.5, Color32::from_rgb(0x14, 0x16, 0x1a)) }));
                }
                p.rect_filled(tag, CornerRadius::same(10), color);
                let galley = ui.ctx().fonts_mut(|f| f.layout_no_wrap(name.clone(), font.clone(), ink));
                p.galley(pos2(tag.left() + 7.0, tag.center().y - galley.size().y / 2.0), galley, ink);
            });
            let (w, h) = ((window.x * scale).round() as usize, (window.y * scale).round() as usize);
            canvas.begin(w, h);
            canvas.set_textures(&mut output.textures_delta);
            let prims = ctx.tessellate(std::mem::take(&mut output.shapes), output.pixels_per_point);
            canvas.paint(&prims, output.pixels_per_point);
            canvas.free_textures(&mut output.textures_delta);
        }
        let tip_px = ((tip.0 * scale).round() as i32, (tip.1 * scale).round() as i32);
        let out = (canvas.width, canvas.height, canvas.pixels.clone(), tip_px);
        drawn.insert(n.id, Drawn { key, canvas, tip: tip_px });
        out
    }

    fn placed(&self, n: &Named, screen: &Screen) -> Option<Px> {
        let (x, y) = (f64::from(n.x), f64::from(n.y));
        if x < screen.x || y < screen.y || x >= screen.x + screen.width || y >= screen.y + screen.height {
            return None;
        }
        let (w, h, _, tip) = self.draw(n, screen.ui);
        let (px, py) = screen.to_px(n.x, n.y);
        let (l, t) = (px.round() as i32 - tip.0, py.round() as i32 - tip.1);
        Some(Px { l, t, r: l + w as i32, b: t + h as i32 })
    }
}

impl Scene for Pointers {
    fn covers(&self, screen: &Screen, now: u64) -> Px {
        let list = self.list.lock().unwrap().clone();
        list.iter().filter(|n| alpha(n.at, now) > 0.0).filter_map(|n| self.placed(n, screen)).fold(NOTHING, Px::union)
    }

    fn paint(&self, px: &mut Pixels, clip: Px, screen: &Screen, now: u64) {
        let list = self.list.lock().unwrap().clone();
        for n in &list {
            let a = alpha(n.at, now);
            if a <= 0.0 {
                continue;
            }
            let Some(at) = self.placed(n, screen) else { continue };
            let (w, h, pixels, _) = self.draw(n, screen.ui);
            px.picture(clip, at.l, at.t, w, h, &pixels, a);
        }
    }

    fn next_change(&self, now: u64) -> Option<u64> {
        self.list.lock().unwrap().iter().filter(|n| alpha(n.at, now) > 0.0).map(|n| if now < n.at + STILL_FOR { n.at + STILL_FOR } else { now }).min()
    }

    fn shown(&self, now: u64) -> bool {
        self.list.lock().unwrap().iter().any(|n| alpha(n.at, now) > 0.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_still_pointer_fades_after_a_while() {
        assert_eq!(alpha(1000, 1000), 1.0);
        assert_eq!(alpha(1000, 1000 + STILL_FOR), 1.0);
        assert!((alpha(1000, 1000 + STILL_FOR + FADE / 2) - 0.5).abs() < 0.01);
        assert_eq!(alpha(1000, 1000 + STILL_FOR + FADE), 0.0);
    }

    #[test]
    fn a_pointer_is_its_arrow_and_its_name_in_its_color() {
        let p = Pointers::default();
        let n = Named { id: 1, name: "Jodie".into(), hex: "#f06a7e".into(), x: 100.0, y: 100.0, arrow: true, at: 0 };
        let (w, h, pixels, tip) = p.draw(&n, 1.0);
        assert!(w > 40 && h > 30, "{w}x{h}");
        // The arrow's body, just inside its tip, is solid.
        let at = |x: i32, y: i32| pixels[(y as usize) * w + x as usize];
        assert!(at(tip.0 + 3, tip.1 + 6)[3] > 200);
        // Its tag is the person's color.
        let tag = at(tip.0 + 16, tip.1 + 30);
        assert_eq!(tag[3], 255);
        assert!(tag[0] > 200 && tag[1] < 140, "{tag:?}");
    }

    #[test]
    fn every_pointer_is_drawn_not_only_the_first() {
        // The next person, and the same one in the next session (the list
        // emptied between): each picture has its tag, not a blank.
        let p = Pointers::default();
        let solid = |n: &Named| {
            let (w, _, pixels, tip) = p.draw(n, 1.0);
            pixels[((tip.1 + 30) as usize) * w + (tip.0 + 16) as usize][3]
        };
        let jo = Named { id: 1, name: "Jodie".into(), hex: "#f06a7e".into(), x: 100.0, y: 100.0, arrow: true, at: 0 };
        let ann = Named { id: 2, name: "Ann".into(), hex: "#5fb4ff".into(), ..jo.clone() };
        assert_eq!(solid(&jo), 255);
        assert_eq!(solid(&ann), 255);
        p.set(Vec::new());
        p.drawn.lock().unwrap().clear();
        assert_eq!(solid(&jo), 255);
    }
}
