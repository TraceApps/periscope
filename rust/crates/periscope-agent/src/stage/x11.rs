//! The layer on X11 (and through Xwayland on GNOME and other Wayland
//! desktops without wlr-layer-shell): an override-redirect window per
//! monitor, raised above the others, with an empty input shape so every
//! click goes to what's under it. With a compositor it's a 32-bit window
//! whose clear pixels show the desktop; without one (no see-through
//! windows), its bounding shape is cut to what's drawn, shown solid.

use anyhow::{Context as _, Result};
use x11rb::connection::Connection as _;
use x11rb::protocol::shape::{ConnectionExt as _, SK, SO};
use x11rb::protocol::xproto::{
    AtomEnum, ClipOrdering, ColormapAlloc, ConfigureWindowAux, ConnectionExt as _, CreateGCAux, CreateWindowAux, EventMask, ImageFormat, ImageOrder,
    PropMode, StackMode, VisualClass, WindowClass,
};
use x11rb::rust_connection::RustConnection;
use x11rb::wrapper::ConnectionExt as _;

use super::raster::{Pixels, Px};
use super::{Backend, Rect, Surface};

/// Without a compositor, how covered a pixel must be to be shown (as
/// solid): the highlighter's .35 is, the laser's soft halo and most of a
/// shadow aren't.
const SOLID: u8 = 0x50;

struct Win {
    id: u32,
    gc: u32,
    w: usize,
    h: usize,
    /// Without a compositor: the 1-bit picture its shape is cut from.
    mask: Option<(u32, u32)>,
}

pub struct Layer {
    conn: RustConnection,
    root: u32,
    root_depth: u8,
    root_visual: u32,
    argb: Option<(u32, u32)>,
    windows: Vec<Win>,
    bytes: Vec<u8>,
}

impl Layer {
    pub fn new() -> Result<Self> {
        let (conn, screen) = x11rb::connect(None).context("no X display")?;
        let s = &conn.setup().roots[screen];
        let (root, root_depth, root_visual) = (s.root, s.root_depth, s.root_visual);
        let composited = {
            let atom = conn.intern_atom(false, format!("_NET_WM_CM_S{screen}").as_bytes())?.reply()?.atom;
            conn.get_selection_owner(atom)?.reply()?.owner != 0
        };
        let visual = composited
            .then(|| {
                s.allowed_depths.iter().filter(|d| d.depth == 32).flat_map(|d| d.visuals.iter()).find(|v| v.class == VisualClass::TRUE_COLOR).map(|v| v.visual_id)
            })
            .flatten();
        let argb = match visual {
            Some(v) => {
                let cmap = conn.generate_id()?;
                conn.create_colormap(ColormapAlloc::NONE, cmap, root, v)?;
                Some((v, cmap))
            }
            None => None,
        };
        conn.shape_query_version()?.reply().context("no Shape extension (clicks couldn't pass through)")?;
        logln!("layer: X11, {}", if argb.is_some() { "see-through (a compositor is running)" } else { "shaped to the strokes (no compositor)" });
        Ok(Self { conn, root, root_depth, root_visual, argb, windows: Vec::new(), bytes: Vec::new() })
    }

    fn close(&mut self) {
        for w in self.windows.drain(..) {
            let _ = self.conn.destroy_window(w.id);
            let _ = self.conn.free_gc(w.gc);
            if let Some((pix, gc)) = w.mask {
                let _ = self.conn.free_pixmap(pix);
                let _ = self.conn.free_gc(gc);
            }
        }
        let _ = self.conn.flush();
    }

    /// Without a compositor: the window's bounding shape from what's drawn.
    fn shape(&mut self, i: usize, px: &Pixels) -> Result<()> {
        let w = &self.windows[i];
        let Some((pix, gc)) = w.mask else { return Ok(()) };
        let setup = self.conn.setup();
        let pad = usize::from(setup.bitmap_format_scanline_pad).max(8);
        let lsb = setup.bitmap_format_bit_order == ImageOrder::LSB_FIRST;
        let stride = (w.w + pad - 1) / pad * pad / 8;
        let mut bits = vec![0u8; stride * w.h];
        for y in 0..w.h {
            for x in 0..w.w {
                if px.data[(y * px.width + x) * 4 + 3] > SOLID {
                    bits[y * stride + x / 8] |= if lsb { 1 << (x % 8) } else { 0x80 >> (x % 8) };
                }
            }
        }
        let rows = (200_000 / stride.max(1)).max(1);
        for y in (0..w.h).step_by(rows) {
            let n = rows.min(w.h - y);
            self.conn.put_image(ImageFormat::XY_PIXMAP, pix, gc, w.w as u16, n as u16, 0, y as i16, 0, 1, &bits[y * stride..(y + n) * stride])?;
        }
        self.conn.shape_mask(SO::SET, SK::BOUNDING, w.id, 0, 0, pix)?;
        Ok(())
    }
}

impl Backend for Layer {
    fn open(&mut self, monitors: &[Rect]) -> Result<Vec<Surface>> {
        self.close();
        let mut out = Vec::new();
        let class = b"periscope-agent-draw\0periscope-agent-draw\0";
        for m in monitors {
            let id = self.conn.generate_id()?;
            let (depth, visual, aux) = match self.argb {
                Some((v, cmap)) => (32, v, CreateWindowAux::new().background_pixel(0).border_pixel(0).colormap(cmap)),
                None => (self.root_depth, self.root_visual, CreateWindowAux::new().background_pixmap(x11rb::NONE)),
            };
            let aux = aux.override_redirect(1).event_mask(EventMask::NO_EVENT);
            self.conn.create_window(depth, id, self.root, m.x as i16, m.y as i16, m.width as u16, m.height as u16, 0, WindowClass::INPUT_OUTPUT, visual, &aux)?;
            self.conn.change_property8(PropMode::REPLACE, id, AtomEnum::WM_CLASS, AtomEnum::STRING, class)?;
            self.conn.change_property8(PropMode::REPLACE, id, AtomEnum::WM_NAME, AtomEnum::STRING, b"Periscope drawing")?;
            // Clicks go through: no input anywhere.
            self.conn.shape_rectangles(SO::SET, SK::INPUT, ClipOrdering::UNSORTED, id, 0, 0, &[])?.check().context("couldn't let clicks through")?;
            let mask = if self.argb.is_none() {
                self.conn.shape_rectangles(SO::SET, SK::BOUNDING, ClipOrdering::UNSORTED, id, 0, 0, &[])?;
                let pix = self.conn.generate_id()?;
                self.conn.create_pixmap(1, pix, id, m.width as u16, m.height as u16)?;
                let gc = self.conn.generate_id()?;
                self.conn.create_gc(gc, pix, &CreateGCAux::new())?;
                Some((pix, gc))
            } else {
                None
            };
            let gc = self.conn.generate_id()?;
            self.conn.create_gc(gc, id, &CreateGCAux::new())?;
            self.conn.map_window(id)?;
            self.conn.configure_window(id, &ConfigureWindowAux::new().stack_mode(StackMode::ABOVE))?;
            self.windows.push(Win { id, gc, w: m.width as usize, h: m.height as usize, mask });
            out.push(Surface { px_w: m.width as usize, px_h: m.height as usize, scale: 1.0, ui: 1.0 });
        }
        self.conn.flush()?;
        Ok(out)
    }

    fn present(&mut self, i: usize, px: &Pixels, dirty: Px) -> Result<()> {
        let (id, gc, depth) = {
            let w = &self.windows[i];
            (w.id, w.gc, if self.argb.is_some() { 32 } else { self.root_depth })
        };
        // Shaped first: what's drawn outside the shape isn't kept, and
        // what the shape newly shows is cleared to the background.
        self.shape(i, px)?;
        let d = dirty.meet(px.all());
        if !d.empty() {
            let (dw, dh) = ((d.r - d.l) as usize, (d.b - d.t) as usize);
            let rows = (200_000 / (dw * 4)).max(1);
            for y0 in (0..dh).step_by(rows) {
                let n = rows.min(dh - y0);
                self.bytes.clear();
                for y in y0..y0 + n {
                    let at = ((d.t as usize + y) * px.width + d.l as usize) * 4;
                    let row = &px.data[at..at + dw * 4];
                    if self.argb.is_some() {
                        self.bytes.extend_from_slice(row);
                    } else {
                        // Nothing to blend with: each shown pixel in its
                        // full color (the pixels are premultiplied).
                        for p in row.chunks_exact(4) {
                            let a = u16::from(p[3].max(1));
                            let c = |v: u8| (u16::from(v) * 255 / a).min(255) as u8;
                            self.bytes.extend_from_slice(&[c(p[0]), c(p[1]), c(p[2]), 255]);
                        }
                    }
                }
                self.conn.put_image(ImageFormat::Z_PIXMAP, id, gc, dw as u16, n as u16, d.l as i16, (d.t as usize + y0) as i16, 0, depth, &self.bytes)?;
            }
        }
        // Above whatever opened since.
        self.conn.configure_window(id, &ConfigureWindowAux::new().stack_mode(StackMode::ABOVE))?;
        self.conn.flush()?;
        Ok(())
    }

    fn tick(&mut self) -> bool {
        while let Ok(Some(_)) = self.conn.poll_for_event() {}
        false
    }
}

impl Drop for Layer {
    fn drop(&mut self) {
        self.close();
    }
}
