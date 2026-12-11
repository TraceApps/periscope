//! egui's triangles drawn on the CPU, into premultiplied RGBA pixels: the
//! chat card needs no GPU, no OpenGL and no graphics driver, so it opens
//! the same in a virtual machine, over RDP and on any desktop.
//!
//! Blending is in gamma space with premultiplied alpha, as egui's own
//! renderers do; egui feathers every edge itself (a one-pixel fade), so
//! sampling each pixel's center once is enough for smooth edges.

use std::collections::HashMap;

use egui::TexturesDelta;
use egui::epaint::{ClippedPrimitive, ImageData, Primitive, TextureId, Vertex};

/// A texture, premultiplied RGBA.
struct Texture {
    width: usize,
    height: usize,
    pixels: Vec<[u8; 4]>,
    linear: bool,
}

/// Where the card is drawn: its pixels, and egui's textures.
#[derive(Default)]
pub struct Canvas {
    pub width: usize,
    pub height: usize,
    /// Premultiplied RGBA, row by row.
    pub pixels: Vec<[u8; 4]>,
    textures: HashMap<TextureId, Texture>,
}

impl Canvas {
    /// Ready for a frame of [width] x [height] pixels, cleared to nothing
    /// (transparent).
    pub fn begin(&mut self, width: usize, height: usize) {
        self.width = width;
        self.height = height;
        self.pixels.clear();
        self.pixels.resize(width * height, [0; 4]);
    }

    /// egui's new and changed textures taken in (before painting).
    pub fn set_textures(&mut self, delta: &mut TexturesDelta) {
        for (id, deltas) in delta.set.drain() {
            for d in deltas {
                let ImageData::Color(image) = &d.image;
                let [w, h] = image.resolution();
                let linear = d.options.magnification == egui::TextureFilter::Linear;
                let src: Vec<[u8; 4]> = image.pixels().iter().map(|c| c.to_array()).collect();
                match d.pos {
                    None => {
                        self.textures.insert(id, Texture { width: w, height: h, pixels: src, linear });
                    }
                    Some([x, y]) => {
                        let Some(t) = self.textures.get_mut(&id) else { continue };
                        for row in 0..h {
                            let ty = y + row;
                            if ty >= t.height {
                                break;
                            }
                            let n = w.min(t.width.saturating_sub(x));
                            let at = ty * t.width + x;
                            t.pixels[at..at + n].copy_from_slice(&src[row * w..row * w + n]);
                        }
                    }
                }
            }
        }
    }

    /// Textures egui is done with, let go (after painting).
    pub fn free_textures(&mut self, delta: &mut TexturesDelta) {
        for id in delta.free.drain() {
            self.textures.remove(&id);
        }
    }

    /// egui's shapes, as tessellated, drawn at [scale] pixels per point.
    pub fn paint(&mut self, primitives: &[ClippedPrimitive], scale: f32) {
        for p in primitives {
            let Primitive::Mesh(mesh) = &p.primitive else { continue };
            let clip = (
                (p.clip_rect.min.x * scale).round().max(0.0) as i32,
                (p.clip_rect.min.y * scale).round().max(0.0) as i32,
                ((p.clip_rect.max.x * scale).round() as i32).min(self.width as i32),
                ((p.clip_rect.max.y * scale).round() as i32).min(self.height as i32),
            );
            if clip.0 >= clip.2 || clip.1 >= clip.3 {
                continue;
            }
            let Some(texture) = self.textures.remove(&mesh.texture_id) else { continue };
            for tri in mesh.indices.chunks_exact(3) {
                let v = [mesh.vertices[tri[0] as usize], mesh.vertices[tri[1] as usize], mesh.vertices[tri[2] as usize]];
                self.triangle(&v, scale, clip, &texture);
            }
            self.textures.insert(mesh.texture_id, texture);
        }
    }

    fn triangle(&mut self, v: &[Vertex; 3], scale: f32, clip: (i32, i32, i32, i32), t: &Texture) {
        let p: [(f32, f32); 3] = std::array::from_fn(|i| (v[i].pos.x * scale, v[i].pos.y * scale));
        let area = edge(p[0], p[1], p[2]);
        if area.abs() < 1e-6 {
            return;
        }
        let x0 = (p.iter().map(|q| q.0).fold(f32::MAX, f32::min).floor() as i32).max(clip.0);
        let y0 = (p.iter().map(|q| q.1).fold(f32::MAX, f32::min).floor() as i32).max(clip.1);
        let x1 = (p.iter().map(|q| q.0).fold(f32::MIN, f32::max).ceil() as i32).min(clip.2);
        let y1 = (p.iter().map(|q| q.1).fold(f32::MIN, f32::max).ceil() as i32).min(clip.3);
        if x0 >= x1 || y0 >= y1 {
            return;
        }
        // Counter-clockwise or clockwise alike: weights by signed area.
        let inv = 1.0 / area;
        let colors: [[f32; 4]; 3] = std::array::from_fn(|i| v[i].color.to_array().map(f32::from));
        let same_color = colors[0] == colors[1] && colors[1] == colors[2];
        let same_uv = v[0].uv == v[1].uv && v[1].uv == v[2].uv;
        let flat_tex = same_uv.then(|| sample(t, v[0].uv.x, v[0].uv.y));
        // A pixel exactly on an edge two triangles share is drawn by one
        // of them only (whichever has the edge going one way rather than
        // the other, with both turned the same way round), so a
        // translucent shape has no seams.
        let sign = area.signum();
        let ours: [bool; 3] = std::array::from_fn(|i| {
            let (a, b) = (p[(i + 1) % 3], p[(i + 2) % 3]);
            let (dx, dy) = ((b.0 - a.0) * sign, (b.1 - a.1) * sign);
            dy > 0.0 || (dy == 0.0 && dx < 0.0)
        });
        let width = self.width;
        for y in y0..y1 {
            let py = y as f32 + 0.5;
            for x in x0..x1 {
                let px = x as f32 + 0.5;
                let e = [edge(p[1], p[2], (px, py)) * sign, edge(p[2], p[0], (px, py)) * sign, edge(p[0], p[1], (px, py)) * sign];
                if (0..3).any(|i| e[i] < 0.0 || (e[i] == 0.0 && !ours[i])) {
                    continue;
                }
                let (w0, w1) = (e[0] * inv * sign, e[1] * inv * sign);
                let w2 = 1.0 - w0 - w1;
                let c = if same_color {
                    colors[0]
                } else {
                    std::array::from_fn(|k| colors[0][k] * w0 + colors[1][k] * w1 + colors[2][k] * w2)
                };
                let tex = match flat_tex {
                    Some(s) => s,
                    None => {
                        let u = v[0].uv.x * w0 + v[1].uv.x * w1 + v[2].uv.x * w2;
                        let vv = v[0].uv.y * w0 + v[1].uv.y * w1 + v[2].uv.y * w2;
                        sample(t, u, vv)
                    }
                };
                let src: [f32; 4] = std::array::from_fn(|k| c[k] * tex[k] / 255.0);
                if src[3] <= 0.0 && src[0] <= 0.0 && src[1] <= 0.0 && src[2] <= 0.0 {
                    continue;
                }
                let d = &mut self.pixels[y as usize * width + x as usize];
                let keep = 1.0 - src[3] / 255.0;
                for k in 0..4 {
                    d[k] = (src[k] + f32::from(d[k]) * keep).round().clamp(0.0, 255.0) as u8;
                }
            }
        }
    }
}

/// A drop shadow as CSS draws one (`box-shadow: 0 y blur color`), in black:
/// a rounded rectangle at `rect` (x, y, width, height, in pixels) with
/// `radius`, moved down by `y`, blurred by a Gaussian of half `blur`, at
/// `alpha` (0 to 1). Evan Wallace's closed form: exact across, four samples
/// down. Kept for the next frame of the same size (it's the slow part).
#[derive(Default)]
pub struct Shadow {
    key: Option<[u32; 9]>,
    layer: Vec<u8>,
}

impl Shadow {
    /// Drawn under what's on [canvas] (where it's clear, it shows).
    pub fn draw(&mut self, canvas: &mut Canvas, rect: (f32, f32, f32, f32), radius: f32, y: f32, blur: f32, alpha: f32) {
        let key = [canvas.width as u32, canvas.height as u32, rect.0.to_bits(), rect.1.to_bits(), rect.2.to_bits(), rect.3.to_bits(), radius.to_bits(), y.to_bits(), (blur * 1000.0 + alpha).to_bits()];
        if self.key != Some(key) {
            self.key = Some(key);
            self.layer = layer(canvas.width, canvas.height, rect, radius, y, blur, alpha);
        }
        for (d, &a) in canvas.pixels.iter_mut().zip(&self.layer) {
            if a > 0 && d[3] < 255 {
                // Black under premultiplied color: only the alpha grows.
                let keep = 255 - u16::from(d[3]);
                d[3] += (u16::from(a) * keep / 255) as u8;
            }
        }
    }
}

/// The shadow's alpha, pixel by pixel.
fn layer(width: usize, height: usize, rect: (f32, f32, f32, f32), radius: f32, y: f32, blur: f32, alpha: f32) -> Vec<u8> {
    let sigma = (blur / 2.0).max(0.5);
    let half = (rect.2 / 2.0, rect.3 / 2.0);
    let center = (rect.0 + half.0, rect.1 + y + half.1);
    let radius = radius.min(half.0).min(half.1);
    let mut out = vec![0u8; width * height];
    for py in 0..height {
        for px in 0..width {
            let p = (px as f32 + 0.5 - center.0, py as f32 + 0.5 - center.1);
            out[py * width + px] = (rounded_box(p, half, sigma, radius) * alpha * 255.0).round().clamp(0.0, 255.0) as u8;
        }
    }
    out
}

fn erf(x: f32) -> f32 {
    let s = x.signum();
    let a = x.abs();
    let t = 1.0 + (0.278393 + (0.230389 + 0.078108 * a * a) * a) * a;
    let t = t * t;
    s - s / (t * t)
}

/// The shadow of a rounded box (its half size, centered on 0) at [p].
fn rounded_box(p: (f32, f32), half: (f32, f32), sigma: f32, radius: f32) -> f32 {
    let (low, high) = (p.1 - half.1, p.1 + half.1);
    let start = (-3.0 * sigma).clamp(low, high);
    let end = (3.0 * sigma).clamp(low, high);
    let step = (end - start) / 4.0;
    let mut y = start + step * 0.5;
    let mut value = 0.0;
    for _ in 0..4 {
        let g = (-(y * y) / (2.0 * sigma * sigma)).exp() / ((2.0 * std::f32::consts::PI).sqrt() * sigma);
        value += across(p.0, p.1 - y, half, sigma, radius) * g * step;
        y += step;
    }
    value
}

/// The blurred box's coverage across, at row [y] of it.
fn across(x: f32, y: f32, half: (f32, f32), sigma: f32, radius: f32) -> f32 {
    let delta = (half.1 - radius - y.abs()).min(0.0);
    let curved = half.0 - radius + (radius * radius - delta * delta).max(0.0).sqrt();
    let k = std::f32::consts::FRAC_1_SQRT_2 / sigma;
    0.5 * (erf((x + curved) * k) - erf((x - curved) * k))
}

/// Twice the signed area of a, b, c.
fn edge(a: (f32, f32), b: (f32, f32), c: (f32, f32)) -> f32 {
    (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
}

/// The texture at u, v (0..1), as floats 0..255.
fn sample(t: &Texture, u: f32, v: f32) -> [f32; 4] {
    if t.width == 0 || t.height == 0 {
        return [255.0; 4];
    }
    let fx = u * t.width as f32 - 0.5;
    let fy = v * t.height as f32 - 0.5;
    let at = |x: i32, y: i32| -> [f32; 4] {
        let x = x.clamp(0, t.width as i32 - 1) as usize;
        let y = y.clamp(0, t.height as i32 - 1) as usize;
        t.pixels[y * t.width + x].map(f32::from)
    };
    if !t.linear {
        return at(fx.round() as i32, fy.round() as i32);
    }
    let (x0, y0) = (fx.floor(), fy.floor());
    let (ax, ay) = (fx - x0, fy - y0);
    let (x0, y0) = (x0 as i32, y0 as i32);
    let (a, b, c, d) = (at(x0, y0), at(x0 + 1, y0), at(x0, y0 + 1), at(x0 + 1, y0 + 1));
    std::array::from_fn(|k| {
        let top = a[k] + (b[k] - a[k]) * ax;
        let bottom = c[k] + (d[k] - c[k]) * ax;
        top + (bottom - top) * ay
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use egui::epaint::{Color32, Mesh, Pos2, Rect};
    use egui::TexturesDelta;

    fn white_texture(canvas: &mut Canvas) {
        let mut delta = TexturesDelta::default();
        let image = egui::ColorImage::new([1, 1], vec![Color32::WHITE]);
        delta.set.insert(TextureId::default(), [egui::epaint::ImageDelta::full(image, egui::TextureOptions::NEAREST)].into_iter().collect());
        canvas.set_textures(&mut delta);
    }

    #[test]
    fn a_rectangle_of_two_triangles_fills_without_a_seam() {
        let mut canvas = Canvas::default();
        canvas.begin(8, 8);
        white_texture(&mut canvas);
        let mut mesh = Mesh::default();
        // Half-transparent: a pixel drawn twice would show darker.
        mesh.add_colored_rect(Rect::from_min_max(Pos2::new(1.0, 1.0), Pos2::new(7.0, 7.0)), Color32::from_black_alpha(128));
        let prim = ClippedPrimitive { clip_rect: Rect::EVERYTHING, primitive: Primitive::Mesh(mesh) };
        canvas.paint(&[prim], 1.0);
        let inside: Vec<_> = (1..7).flat_map(|y| (1..7).map(move |x| (x, y))).map(|(x, y)| canvas.pixels[y * 8 + x]).collect();
        assert!(inside.iter().all(|p| *p == [0, 0, 0, 128]), "{inside:?}");
        assert_eq!(canvas.pixels[0], [0, 0, 0, 0]);
        assert_eq!(canvas.pixels[7 * 8 + 7], [0, 0, 0, 0]);
    }

    #[test]
    fn the_clip_rect_holds_and_scale_applies() {
        let mut canvas = Canvas::default();
        canvas.begin(10, 10);
        white_texture(&mut canvas);
        let mut mesh = Mesh::default();
        mesh.add_colored_rect(Rect::from_min_max(Pos2::new(0.0, 0.0), Pos2::new(5.0, 5.0)), Color32::RED);
        let clip = Rect::from_min_max(Pos2::new(0.0, 0.0), Pos2::new(2.0, 5.0));
        canvas.paint(&[ClippedPrimitive { clip_rect: clip, primitive: Primitive::Mesh(mesh) }], 2.0);
        assert_eq!(canvas.pixels[3], [255, 0, 0, 255]);
        assert_eq!(canvas.pixels[4], [0, 0, 0, 0]);
        assert_eq!(canvas.pixels[9 * 10 + 3], [255, 0, 0, 255]);
    }

    /// The shadow is CSS's: a Gaussian of half the blur, so half strength on
    /// a straight edge, nearly full deep inside, and about 2% two sigmas out.
    #[test]
    fn a_shadow_is_css_s() {
        let mut c = Canvas::default();
        c.begin(200, 200);
        Shadow::default().draw(&mut c, (50.0, 50.0, 100.0, 100.0), 0.0, 0.0, 40.0, 1.0);
        let a = |x: usize, y: usize| c.pixels[y * 200 + x][3];
        // 2.5 sigmas from every side: 0.9876 of it each way.
        assert!((246..=252).contains(&a(100, 100)), "{}", a(100, 100));
        assert!((120..=135).contains(&a(50, 100)), "{}", a(50, 100));
        assert!((3..=9).contains(&a(10, 100)), "{}", a(10, 100));
        assert_eq!(a(0, 0), 0);
        // Moved down: stronger below than above.
        let mut d = Canvas::default();
        d.begin(200, 200);
        Shadow::default().draw(&mut d, (50.0, 50.0, 100.0, 100.0), 16.0, 14.0, 40.0, 0.45);
        assert!(d.pixels[160 * 200 + 100][3] > d.pixels[40 * 200 + 100][3]);
        // Under color already there, only the clear part takes it.
        let mut e = Canvas::default();
        e.begin(4, 4);
        e.pixels[0] = [255, 0, 0, 255];
        Shadow::default().draw(&mut e, (0.0, 0.0, 4.0, 4.0), 0.0, 0.0, 1.0, 1.0);
        assert_eq!(e.pixels[0], [255, 0, 0, 255]);
    }
}
