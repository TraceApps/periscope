//! Draw at the computer: what viewers draw ("D", see wire::InputEvent::Draw),
//! kept as strokes on the desktop (in the capture's own coordinates, so a
//! viewer switching monitors mid-stroke draws where it pointed), faded by
//! the same rules as every viewer's (design/draw-cases.json; the web
//! console's draw.js, the app's draw_logic.dart), and drawn on the layer
//! (see mod.rs) with a "{name} is drawing" pill at the top that fades.

use std::collections::HashMap;
use std::sync::Mutex;

use serde_json::Value;

use super::raster::{NOTHING, Pixels, Px, rgb};
use super::{Scene, Screen};

/// Points and widths come as fractions of the shown picture, times this.
pub const SCALE: f64 = 10_000.0;
pub const LASER_TRAIL_MS: u64 = 700;
pub const FADE_AFTER_MS: u64 = 4000;
pub const FADE_MS: u64 = 600;
pub const HIGHLIGHTER_ALPHA: f32 = 0.35;
pub const ARROW_HEAD: f32 = 5.0;
pub const ARROW_ANGLE: f32 = 0.5;
/// The pill stays this long after the last of someone's drawing, then fades.
const PILL_STAYS_MS: u64 = 1500;
const PILL_FADE_MS: u64 = 400;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tool {
    Laser,
    Pen,
    Highlighter,
    Arrow,
    Box,
}

impl Tool {
    fn from_name(n: &str) -> Option<Self> {
        Some(match n {
            "laser" => Tool::Laser,
            "pen" => Tool::Pen,
            "highlighter" => Tool::Highlighter,
            "arrow" => Tool::Arrow,
            "box" => Tool::Box,
            _ => return None,
        })
    }

    fn width(self) -> f64 {
        match self {
            Tool::Laser => 60.0,
            Tool::Highlighter => 180.0,
            _ => 40.0,
        }
    }

    fn shape(self) -> bool {
        matches!(self, Tool::Arrow | Tool::Box)
    }
}

/// A stroke: its points on the desktop and when each came (ms).
#[derive(Debug, Clone)]
pub struct Stroke {
    pub from: String,
    pub id: i64,
    pub tool: Tool,
    pub color: [u8; 3],
    pub hex: String,
    /// On the desktop, in its units.
    pub width: f32,
    pub points: Vec<(f32, f32, u64)>,
    pub end: Option<u64>,
}

/// Everyone's strokes, in the order they began.
#[derive(Default)]
pub struct Board {
    pub strokes: Vec<Stroke>,
    keep: HashMap<String, bool>,
    /// Who's drawing: their name, and when their last batch came.
    drawers: HashMap<String, (String, u64)>,
}

fn truthy(v: &Value) -> bool {
    v.as_bool().unwrap_or(false) || v.as_f64().is_some_and(|n| n != 0.0)
}

impl Board {
    fn keeps(&self, from: &str) -> bool {
        self.keep.get(from).copied().unwrap_or(false)
    }

    /// A "D" message from [from] (named [name]) at [now] (ms): its points
    /// put on the desktop by [place] (fractions of the shown picture, 0 to
    /// 1, to desktop units), its width by [unit] (desktop units for each
    /// 1/10000 of the picture's height).
    pub fn apply(&mut self, msg: &Value, from: &str, name: &str, now: u64, place: &dyn Fn(f64, f64) -> (f32, f32), unit: f32) {
        if !msg.is_object() {
            return;
        }
        if truthy(&msg["clear"]) {
            self.strokes.retain(|s| s.from != from);
            return;
        }
        if !msg["undo"].is_null() {
            let id = msg["undo"].as_i64();
            self.strokes.retain(|s| !(s.from == from && Some(s.id) == id));
            return;
        }
        let k = &msg["keep"];
        if k.is_boolean() || k.as_f64().is_some_and(|n| n == 0.0 || n == 1.0) {
            let on = truthy(k);
            self.keep.insert(from.to_owned(), on);
            // Off: what was kept has its 4 s from now.
            if !on {
                for s in self.strokes.iter_mut().filter(|s| s.from == from && s.end.is_some()) {
                    s.end = Some(now);
                }
            }
            return;
        }
        let (Some(id), Some(tool)) = (msg["s"].as_i64(), msg["t"].as_str().and_then(Tool::from_name)) else { return };
        let i = match self.strokes.iter().position(|s| s.from == from && s.id == id) {
            Some(i) => i,
            None => {
                let hex = msg["c"].as_str().filter(|c| c.len() == 7 && c.starts_with('#') && c[1..].chars().all(|h| h.is_ascii_hexdigit())).map_or_else(|| "#e2b451".to_owned(), str::to_ascii_lowercase);
                let w = msg["w"].as_f64().filter(|w| w.is_finite()).map_or(tool.width(), |w| w.round().clamp(1.0, 1000.0));
                self.strokes.push(Stroke { from: from.to_owned(), id, tool, color: rgb(&hex), hex, width: w as f32 * unit, points: Vec::new(), end: None });
                self.strokes.len() - 1
            }
        };
        self.drawers.insert(from.to_owned(), (name.to_owned(), now));
        let s = &mut self.strokes[i];
        if s.end.is_some() {
            return;
        }
        let mut pts = Vec::new();
        if let Some(p) = msg["p"].as_array() {
            for xy in p.chunks_exact(2) {
                if let (Some(x), Some(y)) = (xy[0].as_f64(), xy[1].as_f64())
                    && x.is_finite()
                    && y.is_finite()
                {
                    let (x, y) = place(x.clamp(0.0, SCALE) / SCALE, y.clamp(0.0, SCALE) / SCALE);
                    pts.push((x, y, now));
                }
            }
        }
        if s.tool.shape() {
            if let (Some(a), Some(b)) = (pts.first(), pts.last()) {
                s.points = vec![*a, *b];
            }
        } else {
            s.points.extend(pts);
        }
        if truthy(&msg["e"]) {
            s.end = Some(now);
        }
    }

    /// Everything [from] drew goes (they left).
    pub fn clear_from(&mut self, from: &str) {
        self.strokes.retain(|s| s.from != from);
        self.drawers.remove(from);
        self.keep.remove(from);
    }

    /// How see-through a stroke is now, from 1 to 0 (gone); a laser's is its head's.
    pub fn alpha(&self, s: &Stroke, now: u64) -> f32 {
        if s.tool == Tool::Laser {
            return match s.end {
                None => 1.0,
                Some(end) => (1.0 - now.saturating_sub(end) as f32 / LASER_TRAIL_MS as f32).max(0.0),
            };
        }
        let Some(end) = s.end else { return 1.0 };
        if self.keeps(&s.from) {
            return 1.0;
        }
        let t = now.saturating_sub(end);
        if t < FADE_AFTER_MS {
            return 1.0;
        }
        (1.0 - (t - FADE_AFTER_MS) as f32 / FADE_MS as f32).max(0.0)
    }

    /// Strokes gone by [now] dropped, and a laser's faded points (all but its head).
    pub fn prune(&mut self, now: u64) {
        let keep: Vec<bool> = self.strokes.iter().map(|s| self.alpha(s, now) > 0.0).collect();
        let mut k = keep.into_iter();
        self.strokes.retain(|_| k.next().unwrap_or(false));
        for s in self.strokes.iter_mut().filter(|s| s.tool == Tool::Laser) {
            let mut drop = 0;
            while drop + 1 < s.points.len() && point_alpha(s, drop, now) <= 0.0 {
                drop += 1;
            }
            s.points.drain(..drop);
        }
        self.drawers.retain(|_, (_, at)| now.saturating_sub(*at) < PILL_STAYS_MS + PILL_FADE_MS);
    }

    /// When the board next changes by itself (ms), or None.
    pub fn next_change(&self, now: u64) -> Option<u64> {
        let mut at: Option<u64> = None;
        let mut take = |t: u64| at = Some(at.map_or(t, |a| a.min(t)));
        for s in &self.strokes {
            if s.tool == Tool::Laser {
                if s.points.len() > 1 || s.end.is_some() {
                    take(now);
                }
            } else if let Some(end) = s.end
                && !self.keeps(&s.from)
            {
                take(now.max(end + FADE_AFTER_MS));
            }
        }
        for (_, at) in self.drawers.values() {
            take(now.max(at + PILL_STAYS_MS));
        }
        at
    }

    /// Who's drawing now (the latest), their color, and the pill's alpha.
    fn drawer(&self, now: u64) -> Option<(String, String, f32, Option<(f32, f32)>)> {
        let (from, (name, at)) = self.drawers.iter().max_by_key(|(_, (_, at))| *at)?;
        let since = now.saturating_sub(*at);
        let alpha = if since < PILL_STAYS_MS { 1.0 } else { 1.0 - (since - PILL_STAYS_MS) as f32 / PILL_FADE_MS as f32 };
        let latest = self.strokes.iter().rev().find(|s| s.from == *from);
        let hex = latest.map_or_else(|| "#e2b451".to_owned(), |s| s.hex.clone());
        let at = latest.and_then(|s| s.points.last()).map(|p| (p.0, p.1));
        (alpha > 0.0).then(|| (name.clone(), hex, alpha, at))
    }
}

/// A laser point's alpha: its trail fades in under a second; the head
/// stays while the laser's held.
pub fn point_alpha(s: &Stroke, index: usize, now: u64) -> f32 {
    let head = index + 1 == s.points.len();
    if head && s.end.is_none() {
        return 1.0;
    }
    let since = if head { s.points[index].2.max(s.end.unwrap_or(0)) } else { s.points[index].2 };
    (1.0 - now.saturating_sub(since) as f32 / LASER_TRAIL_MS as f32).clamp(0.0, 1.0)
}

/// An arrow's two head lines from its tip back.
pub fn arrow_head(x0: f32, y0: f32, x1: f32, y1: f32, w: f32) -> [[f32; 4]; 2] {
    let len = ARROW_HEAD * w;
    let a = (y1 - y0).atan2(x1 - x0);
    let side = |d: f32| [x1, y1, x1 - len * (a + d).cos(), y1 - len * (a + d).sin()];
    [side(ARROW_ANGLE), side(-ARROW_ANGLE)]
}

/// The drawing on the layer: the board, and the pill's picture.
#[derive(Default)]
pub struct Drawing {
    pub board: Mutex<Board>,
    pill: Mutex<super::pill::Pill>,
}

impl Drawing {
    /// A stroke's points on [screen], in its pixels.
    fn on(screen: &Screen, s: &Stroke) -> Vec<(f32, f32)> {
        s.points.iter().map(|p| screen.to_px(p.0, p.1)).collect()
    }

    fn stroke_px(screen: &Screen, s: &Stroke) -> f32 {
        (s.width * screen.scale).max(1.5)
    }
}

impl Scene for Drawing {
    fn covers(&self, screen: &Screen, now: u64) -> Px {
        let mut board = self.board.lock().unwrap();
        board.prune(now);
        let mut out = NOTHING;
        for s in &board.strokes {
            let w = Self::stroke_px(screen, s);
            let pad = match s.tool {
                Tool::Laser => w * 1.6 + 2.0,
                Tool::Arrow => w * ARROW_HEAD + w + 2.0,
                _ => w / 2.0 + 2.0,
            };
            out = out.union(Px::around(Self::on(screen, s), pad));
        }
        if let Some((name, _, _, at)) = board.drawer(now)
            && screen.is_pill_screen(at)
        {
            out = out.union(self.pill.lock().unwrap().place(&name, screen));
        }
        out.meet(Px { l: 0, t: 0, r: screen.px_w as i32, b: screen.px_h as i32 })
    }

    fn paint(&self, px: &mut Pixels, clip: Px, screen: &Screen, now: u64) {
        let board = self.board.lock().unwrap();
        for s in &board.strokes {
            let a = board.alpha(s, now);
            let pts = Self::on(screen, s);
            let w = Self::stroke_px(screen, s);
            match s.tool {
                Tool::Pen => px.lines(clip, &pts, &[], w, s.color, a, None),
                Tool::Highlighter => px.lines(clip, &pts, &[], w, s.color, a * HIGHLIGHTER_ALPHA, None),
                Tool::Arrow => {
                    if let (Some(&(x0, y0)), Some(&(x1, y1))) = (pts.first(), pts.last()) {
                        let head = arrow_head(x0, y0, x1, y1, w);
                        let head = if (x1 - x0).hypot(y1 - y0) < 1.0 { vec![] } else { head.to_vec() };
                        px.lines(clip, &[(x0, y0), (x1, y1)], &head, w, s.color, a, None);
                    }
                }
                Tool::Box => {
                    if let (Some(&(x0, y0)), Some(&(x1, y1))) = (pts.first(), pts.last()) {
                        px.lines(clip, &[(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], &[], w, s.color, a, None);
                    }
                }
                Tool::Laser => {
                    let segs: Vec<f32> = (0..pts.len()).map(|i| point_alpha(s, i, now)).collect();
                    px.lines(clip, &pts, &[], w, s.color, 1.0, Some(&segs));
                    if let Some(&head) = pts.last() {
                        let ha = segs.last().copied().unwrap_or(0.0);
                        px.disc(clip, head, w * 1.6, s.color, ha * 0.3);
                        px.disc(clip, head, w * 0.9, s.color, ha);
                    }
                }
            }
        }
        if let Some((name, hex, alpha, at)) = board.drawer(now)
            && screen.is_pill_screen(at)
        {
            drop(board);
            self.pill.lock().unwrap().paint(px, clip, screen, &name, &hex, alpha);
        }
    }

    fn next_change(&self, now: u64) -> Option<u64> {
        self.board.lock().unwrap().next_change(now)
    }

    fn shown(&self, now: u64) -> bool {
        let mut board = self.board.lock().unwrap();
        board.prune(now);
        !board.strokes.is_empty() || board.drawer(now).is_some()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cases() -> Value {
        serde_json::from_str(&std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../design/draw-cases.json")).unwrap()).unwrap()
    }

    fn board(steps: &Value) -> Board {
        let mut b = Board::default();
        for s in steps.as_array().unwrap() {
            let at = s[0].as_u64().unwrap();
            // Fractions back to the cases' whole numbers, a width of 1 a unit.
            b.apply(&s[2], s[1].as_str().unwrap(), "Sam", at, &|x, y| ((x * SCALE) as f32, (y * SCALE) as f32), 1.0);
        }
        b
    }

    /// The same cases as the app's and the web's (design/draw-cases.json).
    #[test]
    fn strokes_fade_as_on_every_side() {
        let c = cases();
        for case in c["board"].as_array().unwrap() {
            let mut b = board(&case[0]);
            let now = case[1].as_u64().unwrap();
            b.prune(now);
            let got: Vec<Value> = b.strokes.iter().map(|s| serde_json::json!([s.from, s.id, (b.alpha(s, now) * 100.0).round() as i64])).collect();
            assert_eq!(Value::Array(got), case[2], "{case}");
        }
        for case in c["laser"].as_array().unwrap() {
            let s = Stroke {
                from: "me".into(),
                id: 1,
                tool: Tool::Laser,
                color: [0; 3],
                hex: String::new(),
                width: 1.0,
                points: case[0].as_array().unwrap().iter().map(|t| (0.0, 0.0, t.as_u64().unwrap())).collect(),
                end: case[1].as_u64(),
            };
            let now = case[2].as_u64().unwrap();
            let got: Vec<i64> = (0..s.points.len()).map(|i| (point_alpha(&s, i, now) * 100.0).round() as i64).collect();
            assert_eq!(serde_json::json!(got), case[3], "{case}");
        }
        for case in c["next"].as_array().unwrap() {
            let b = board(&case[0]);
            let mut want = case[2].as_u64();
            // The pill keeps the agent's own board changing a while longer.
            let pill = b.drawers.values().map(|(_, at)| case[1].as_u64().unwrap().max(at + PILL_STAYS_MS)).min();
            want = match (want, pill) {
                (Some(a), Some(p)) => Some(a.min(p)),
                (a, p) => a.or(p),
            };
            assert_eq!(b.next_change(case[1].as_u64().unwrap()), want, "{case}");
        }
    }

    /// Points land where the viewer pointed, on whichever monitor it showed.
    #[test]
    fn points_are_placed_on_the_desktop() {
        let mut b = Board::default();
        let msg: Value = serde_json::json!({"s": 1, "t": "pen", "c": "#5fb4ff", "w": 40, "p": [5000, 5000, 10000, 0]});
        b.apply(&msg, "v", "Sam", 0, &|x, y| ((1920.0 + x * 1280.0) as f32, (y * 1024.0) as f32), 1024.0 / 10_000.0);
        let s = &b.strokes[0];
        assert_eq!((s.points[0].0, s.points[0].1), (2560.0, 512.0));
        assert_eq!((s.points[1].0, s.points[1].1), (3200.0, 0.0));
        assert!((s.width - 4.096).abs() < 0.001);
        assert_eq!(s.color, [0x5f, 0xb4, 0xff]);
        b.clear_from("v");
        assert!(b.strokes.is_empty());
    }

    /// A pen stroke drawn on a screen shows there, and its pill too; after
    /// it fades, nothing is shown.
    #[test]
    fn a_drawing_paints_and_goes() {
        let d = Drawing::default();
        let msg: Value = serde_json::json!({"s": 1, "t": "pen", "c": "#f06a7e", "w": 40, "p": [1000, 5000, 9000, 5000], "e": 1});
        d.board.lock().unwrap().apply(&msg, "v", "Jodie", 0, &|x, y| ((x * 800.0) as f32, (y * 600.0) as f32), 600.0 / 10_000.0);
        let screen = Screen { x: 0.0, y: 0.0, width: 800.0, height: 600.0, scale: 1.0, ui: 1.0, px_w: 800, px_h: 600, first: true };
        assert!(d.shown(10));
        let cover = d.covers(&screen, 10);
        let mut px = Pixels::new(800, 600);
        d.paint(&mut px, cover, &screen, 10);
        assert_eq!(px.alpha_at(400, 300), 255, "the stroke");
        assert!(px.alpha_at(400, 30) > 200, "the pill, top center");
        assert!(!d.shown(FADE_AFTER_MS + FADE_MS + 1));
    }
}
