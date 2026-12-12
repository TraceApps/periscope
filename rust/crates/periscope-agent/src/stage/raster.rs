//! The layer's pixels: one buffer per monitor, premultiplied BGRA (the
//! order X11's 32-bit visuals, Wayland's ARGB8888 and Windows' DIBs all
//! take as they are), and the few shapes drawn into it, each with smooth
//! edges: round-capped lines (strokes, arrows, boxes) and discs (a laser's
//! head). A stroke is drawn through a mask of its own, so a see-through one
//! (a highlighter) is evenly see-through where it crosses itself.

/// A rectangle in pixels: left, top, right, bottom (right and bottom not in it).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Px {
    pub l: i32,
    pub t: i32,
    pub r: i32,
    pub b: i32,
}

impl Px {
    pub fn empty(&self) -> bool {
        self.r <= self.l || self.b <= self.t
    }

    pub fn union(self, o: Px) -> Px {
        if self.empty() {
            return o;
        }
        if o.empty() {
            return self;
        }
        Px { l: self.l.min(o.l), t: self.t.min(o.t), r: self.r.max(o.r), b: self.b.max(o.b) }
    }

    pub fn meet(self, o: Px) -> Px {
        Px { l: self.l.max(o.l), t: self.t.max(o.t), r: self.r.min(o.r), b: self.b.min(o.b) }
    }

    /// Around points (x, y), [pad] beyond them.
    pub fn around(points: impl IntoIterator<Item = (f32, f32)>, pad: f32) -> Px {
        let (mut l, mut t, mut r, mut b) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
        for (x, y) in points {
            l = l.min(x);
            t = t.min(y);
            r = r.max(x);
            b = b.max(y);
        }
        if l > r {
            return Px { l: 0, t: 0, r: 0, b: 0 };
        }
        Px { l: (l - pad).floor() as i32, t: (t - pad).floor() as i32, r: (r + pad).ceil() as i32 + 1, b: (b + pad).ceil() as i32 + 1 }
    }
}

pub const NOTHING: Px = Px { l: 0, t: 0, r: 0, b: 0 };

/// A monitor's layer: [width] x [height] premultiplied BGRA pixels.
#[derive(Default)]
pub struct Pixels {
    pub width: usize,
    pub height: usize,
    pub data: Vec<u8>,
    mask: Vec<f32>,
}

impl Pixels {
    pub fn new(width: usize, height: usize) -> Self {
        Self { width, height, data: vec![0; width * height * 4], mask: Vec::new() }
    }

    pub fn all(&self) -> Px {
        Px { l: 0, t: 0, r: self.width as i32, b: self.height as i32 }
    }

    /// [rect] made clear again.
    pub fn clear(&mut self, rect: Px) {
        let r = rect.meet(self.all());
        if r.empty() {
            return;
        }
        for y in r.t..r.b {
            let at = (y as usize * self.width + r.l as usize) * 4;
            self.data[at..at + (r.r - r.l) as usize * 4].fill(0);
        }
    }

    /// Lines through [points] (a polyline; one point is a dot), [width]
    /// wide with round ends and joins, in [color] (RGB) at [alpha], within
    /// [clip]; each segment's own alpha from [seg_alpha] (a laser's trail)
    /// times [alpha]. Plus [extra] segments (an arrow's head) at [alpha].
    pub fn lines(&mut self, clip: Px, points: &[(f32, f32)], extra: &[[f32; 4]], width: f32, color: [u8; 3], alpha: f32, seg_alpha: Option<&[f32]>) {
        if points.is_empty() || alpha <= 0.0 {
            return;
        }
        let half = (width / 2.0).max(0.5);
        let box_ = Px::around(points.iter().copied().chain(extra.iter().flat_map(|s| [(s[0], s[1]), (s[2], s[3])])), half + 1.0).meet(clip).meet(self.all());
        if box_.empty() {
            return;
        }
        let (bw, bh) = ((box_.r - box_.l) as usize, (box_.b - box_.t) as usize);
        self.mask.clear();
        self.mask.resize(bw * bh, 0.0);
        let segment = |mask: &mut Vec<f32>, (x0, y0): (f32, f32), (x1, y1): (f32, f32), a: f32| {
            if a <= 0.0 {
                return;
            }
            let s = Px::around([(x0, y0), (x1, y1)], half + 1.0).meet(box_);
            if s.empty() {
                return;
            }
            let (dx, dy) = (x1 - x0, y1 - y0);
            let len2 = dx * dx + dy * dy;
            for y in s.t..s.b {
                let py = y as f32 + 0.5;
                let row = (y - box_.t) as usize * bw;
                for x in s.l..s.r {
                    let px = x as f32 + 0.5;
                    let t = if len2 > 0.0 { (((px - x0) * dx + (py - y0) * dy) / len2).clamp(0.0, 1.0) } else { 0.0 };
                    let (cx, cy) = (x0 + t * dx - px, y0 + t * dy - py);
                    let d = (cx * cx + cy * cy).sqrt();
                    let cover = (half + 0.5 - d).clamp(0.0, 1.0) * a;
                    let m = &mut mask[row + (x - box_.l) as usize];
                    if cover > *m {
                        *m = cover;
                    }
                }
            }
        };
        let mut mask = std::mem::take(&mut self.mask);
        if points.len() == 1 {
            segment(&mut mask, points[0], points[0], 1.0);
        }
        for (i, w) in points.windows(2).enumerate() {
            let a = seg_alpha.map_or(1.0, |s| s.get(i + 1).copied().unwrap_or(1.0));
            segment(&mut mask, w[0], w[1], a);
        }
        for s in extra {
            segment(&mut mask, (s[0], s[1]), (s[2], s[3]), 1.0);
        }
        self.fill_mask(box_, &mask, color, alpha);
        self.mask = mask;
    }

    /// A disc at [x], [y] of [radius].
    pub fn disc(&mut self, clip: Px, (x, y): (f32, f32), radius: f32, color: [u8; 3], alpha: f32) {
        if alpha <= 0.0 || radius <= 0.0 {
            return;
        }
        let box_ = Px::around([(x, y)], radius + 1.0).meet(clip).meet(self.all());
        if box_.empty() {
            return;
        }
        let (bw, bh) = ((box_.r - box_.l) as usize, (box_.b - box_.t) as usize);
        let mut mask = vec![0f32; bw * bh];
        for py in box_.t..box_.b {
            for px in box_.l..box_.r {
                let (cx, cy) = (px as f32 + 0.5 - x, py as f32 + 0.5 - y);
                mask[(py - box_.t) as usize * bw + (px - box_.l) as usize] = (radius + 0.5 - (cx * cx + cy * cy).sqrt()).clamp(0.0, 1.0);
            }
        }
        self.fill_mask(box_, &mask, color, alpha);
    }

    /// [color] through [mask] (covering [at]) over what's there.
    fn fill_mask(&mut self, at: Px, mask: &[f32], color: [u8; 3], alpha: f32) {
        let bw = (at.r - at.l) as usize;
        for y in at.t..at.b {
            let row = (y - at.t) as usize * bw;
            for x in at.l..at.r {
                let a = mask[row + (x - at.l) as usize] * alpha;
                if a <= 0.0 {
                    continue;
                }
                let i = (y as usize * self.width + x as usize) * 4;
                let keep = 1.0 - a;
                let d = &mut self.data[i..i + 4];
                // BGRA.
                d[0] = (f32::from(color[2]) * a + f32::from(d[0]) * keep).round().min(255.0) as u8;
                d[1] = (f32::from(color[1]) * a + f32::from(d[1]) * keep).round().min(255.0) as u8;
                d[2] = (f32::from(color[0]) * a + f32::from(d[2]) * keep).round().min(255.0) as u8;
                d[3] = (255.0 * a + f32::from(d[3]) * keep).round().min(255.0) as u8;
            }
        }
    }

    /// [rect] filled with [color] (RGB), opaque.
    pub fn fill(&mut self, rect: Px, color: [u8; 3]) {
        let r = rect.meet(self.all());
        if r.empty() {
            return;
        }
        let px = [color[2], color[1], color[0], 255];
        for y in r.t..r.b {
            let at = (y as usize * self.width + r.l as usize) * 4;
            for d in self.data[at..at + (r.r - r.l) as usize * 4].chunks_exact_mut(4) {
                d.copy_from_slice(&px);
            }
        }
    }

    /// A picture of its own (premultiplied RGBA, [w] x [h]) over what's
    /// there with its top left at [x], [y], at [alpha], within [clip].
    pub fn picture(&mut self, clip: Px, x: i32, y: i32, w: usize, h: usize, rgba: &[[u8; 4]], alpha: f32) {
        let at = Px { l: x, t: y, r: x + w as i32, b: y + h as i32 }.meet(clip).meet(self.all());
        if at.empty() || alpha <= 0.0 {
            return;
        }
        for py in at.t..at.b {
            for px in at.l..at.r {
                let s = rgba[(py - y) as usize * w + (px - x) as usize];
                let sa = f32::from(s[3]) / 255.0 * alpha;
                if sa <= 0.0 {
                    continue;
                }
                let keep = 1.0 - sa;
                let i = (py as usize * self.width + px as usize) * 4;
                let d = &mut self.data[i..i + 4];
                for (k, from) in [(0, 2), (1, 1), (2, 0)] {
                    d[k] = (f32::from(s[from]) * alpha + f32::from(d[k]) * keep).round().min(255.0) as u8;
                }
                d[3] = (255.0 * sa + f32::from(d[3]) * keep).round().min(255.0) as u8;
            }
        }
    }

    /// Whether anything at all is shown.
    #[cfg(test)]
    pub fn alpha_at(&self, x: usize, y: usize) -> u8 {
        self.data[(y * self.width + x) * 4 + 3]
    }
}

/// "#rrggbb" as RGB (the design's first person color when it isn't one).
pub fn rgb(hex: &str) -> [u8; 3] {
    let h = hex.trim_start_matches('#');
    let p = |i: usize| u8::from_str_radix(h.get(i..i + 2).unwrap_or("00"), 16).ok();
    match (h.len(), p(0), p(2), p(4)) {
        (6, Some(r), Some(g), Some(b)) => [r, g, b],
        _ => [0xE2, 0xB4, 0x51],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A line is solid along its middle, smooth at its edge, and nothing
    /// beyond; a see-through one crossing itself isn't darker there.
    #[test]
    fn a_line_has_smooth_edges_and_a_single_alpha() {
        let mut p = Pixels::new(100, 100);
        let all = p.all();
        p.lines(all, &[(10.0, 50.0), (90.0, 50.0)], &[], 7.0, [255, 0, 0], 1.0, None);
        assert_eq!(p.alpha_at(50, 50), 255);
        assert_eq!(p.data[(50 * 100 + 50) * 4 + 2], 255, "red, in BGRA");
        assert_eq!(p.alpha_at(50, 40), 0);
        let edge = p.alpha_at(50, 53);
        assert!(edge > 0 && edge < 255, "a smooth edge ({edge})");
        let mut h = Pixels::new(100, 100);
        h.lines(all, &[(10.0, 50.0), (90.0, 50.0), (50.0, 10.0), (50.0, 90.0)], &[], 10.0, [0, 0, 255], 0.35, None);
        let a = h.alpha_at(50, 50);
        assert_eq!(a, h.alpha_at(20, 50), "where it crosses itself, as see-through as anywhere");
        assert!((85..=95).contains(&a));
        h.clear(h.all());
        assert_eq!(h.alpha_at(50, 50), 0);
    }

    #[test]
    fn colors_are_read_from_hex() {
        assert_eq!(rgb("#5fb4ff"), [0x5f, 0xb4, 0xff]);
        assert_eq!(rgb("nope"), [0xE2, 0xB4, 0x51]);
    }
}
