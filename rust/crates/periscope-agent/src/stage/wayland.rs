//! The layer on Wayland desktops that offer wlr-layer-shell (KDE Plasma,
//! Sway, Hyprland and others): an overlay surface on each output, above
//! every window and panel, that never takes the keyboard and whose input
//! region is empty, so every click goes to what's under it. Each output is
//! matched to the capture's monitor by where it sits on the desktop
//! (xdg-output's logical place, as the portal reports monitors).

use std::os::fd::{AsFd as _, AsRawFd as _, FromRawFd as _};
use std::os::unix::fs::FileExt as _;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use anyhow::{Context as _, Result};
use wayland_client::globals::{GlobalListContents, registry_queue_init};
use wayland_client::protocol::wl_buffer::{self, WlBuffer};
use wayland_client::protocol::wl_compositor::WlCompositor;
use wayland_client::protocol::wl_output::{self, WlOutput};
use wayland_client::protocol::wl_region::WlRegion;
use wayland_client::protocol::wl_registry::WlRegistry;
use wayland_client::protocol::wl_shm::{self, WlShm};
use wayland_client::protocol::wl_shm_pool::WlShmPool;
use wayland_client::protocol::wl_surface::WlSurface;
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle};
use wayland_protocols::xdg::xdg_output::zv1::client::zxdg_output_manager_v1::ZxdgOutputManagerV1;
use wayland_protocols::xdg::xdg_output::zv1::client::zxdg_output_v1::{self, ZxdgOutputV1};
use wayland_protocols_wlr::layer_shell::v1::client::zwlr_layer_shell_v1::{Layer as Level, ZwlrLayerShellV1};
use wayland_protocols_wlr::layer_shell::v1::client::zwlr_layer_surface_v1::{self, Anchor, KeyboardInteractivity, ZwlrLayerSurfaceV1};

use super::raster::{Pixels, Px};
use super::{Backend, Rect, Surface};

#[derive(Default)]
struct Output {
    scale: i32,
    logical: (i32, i32, i32, i32),
    mode: (i32, i32),
}

#[derive(Default)]
struct State {
    outputs: Vec<Output>,
    /// Each layer surface's size once configured (logical), or closed.
    configured: Vec<Option<(u32, u32)>>,
    closed: bool,
}

impl Dispatch<WlRegistry, GlobalListContents> for State {
    fn event(_: &mut Self, _: &WlRegistry, _: <WlRegistry as Proxy>::Event, _: &GlobalListContents, _: &Connection, _: &QueueHandle<Self>) {}
}
macro_rules! quiet {
    ($($t:ty),*) => {$(
        impl Dispatch<$t, ()> for State {
            fn event(_: &mut Self, _: &$t, _: <$t as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
        }
    )*};
}
quiet!(WlCompositor, WlShm, WlShmPool, WlRegion, WlSurface, ZwlrLayerShellV1, ZxdgOutputManagerV1);

impl Dispatch<WlBuffer, Arc<AtomicBool>> for State {
    fn event(_: &mut Self, _: &WlBuffer, event: wl_buffer::Event, busy: &Arc<AtomicBool>, _: &Connection, _: &QueueHandle<Self>) {
        if let wl_buffer::Event::Release = event {
            busy.store(false, Ordering::Release);
        }
    }
}

impl Dispatch<WlOutput, usize> for State {
    fn event(s: &mut Self, _: &WlOutput, event: wl_output::Event, i: &usize, _: &Connection, _: &QueueHandle<Self>) {
        let Some(o) = s.outputs.get_mut(*i) else { return };
        match event {
            wl_output::Event::Scale { factor } => o.scale = factor,
            wl_output::Event::Geometry { x, y, .. } => {
                o.logical.0 = x;
                o.logical.1 = y;
            }
            wl_output::Event::Mode { width, height, flags, .. } if flags.into_result().is_ok_and(|f| f.contains(wl_output::Mode::Current)) => o.mode = (width, height),
            _ => {}
        }
    }
}

impl Dispatch<ZxdgOutputV1, usize> for State {
    fn event(s: &mut Self, _: &ZxdgOutputV1, event: zxdg_output_v1::Event, i: &usize, _: &Connection, _: &QueueHandle<Self>) {
        let Some(o) = s.outputs.get_mut(*i) else { return };
        match event {
            zxdg_output_v1::Event::LogicalPosition { x, y } => {
                o.logical.0 = x;
                o.logical.1 = y;
            }
            zxdg_output_v1::Event::LogicalSize { width, height } => {
                o.logical.2 = width;
                o.logical.3 = height;
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrLayerSurfaceV1, usize> for State {
    fn event(s: &mut Self, layer: &ZwlrLayerSurfaceV1, event: zwlr_layer_surface_v1::Event, i: &usize, _: &Connection, _: &QueueHandle<Self>) {
        match event {
            zwlr_layer_surface_v1::Event::Configure { serial, width, height } => {
                layer.ack_configure(serial);
                if let Some(c) = s.configured.get_mut(*i) {
                    *c = Some((width, height));
                }
            }
            zwlr_layer_surface_v1::Event::Closed => s.closed = true,
            _ => {}
        }
    }
}

struct Buffer {
    buffer: WlBuffer,
    busy: Arc<AtomicBool>,
    file: std::fs::File,
    /// What changed since this buffer was last written.
    stale: Px,
}

struct On {
    surface: WlSurface,
    layer: ZwlrLayerSurfaceV1,
    size: (usize, usize),
    buffers: Vec<Buffer>,
}

pub struct Layer {
    conn: Connection,
    queue: EventQueue<State>,
    state: State,
    compositor: WlCompositor,
    shm: WlShm,
    shell: ZwlrLayerShellV1,
    outputs: Vec<WlOutput>,
    on: Vec<On>,
}

impl Layer {
    pub fn new() -> Result<Self> {
        let conn = Connection::connect_to_env().context("no Wayland display")?;
        let (globals, mut queue) = registry_queue_init::<State>(&conn).context("no Wayland globals")?;
        let qh = queue.handle();
        let shell: ZwlrLayerShellV1 = globals.bind(&qh, 1..=4, ()).context("this desktop has no wlr-layer-shell")?;
        let compositor: WlCompositor = globals.bind(&qh, 1..=4, ()).context("no compositor")?;
        let shm: WlShm = globals.bind(&qh, 1..=1, ()).context("no shared memory")?;
        let xdg: Option<ZxdgOutputManagerV1> = globals.bind(&qh, 1..=3, ()).ok();
        let mut state = State::default();
        let list: Vec<(u32, u32)> = globals.contents().with_list(|l| l.iter().filter(|g| g.interface == "wl_output").map(|g| (g.name, g.version)).collect());
        let mut outputs = Vec::new();
        for (i, (name, version)) in list.into_iter().enumerate() {
            let o: WlOutput = globals.registry().bind(name, version.min(4), &qh, i);
            if let Some(x) = &xdg {
                x.get_xdg_output(&o, &qh, i);
            }
            state.outputs.push(Output { scale: 1, ..Default::default() });
            outputs.push(o);
        }
        queue.roundtrip(&mut state)?;
        queue.roundtrip(&mut state)?;
        for o in &mut state.outputs {
            if o.logical.2 == 0 {
                // No xdg-output: its mode over its scale.
                let s = o.scale.max(1);
                o.logical.2 = o.mode.0 / s;
                o.logical.3 = o.mode.1 / s;
            }
        }
        logln!(
            "layer: Wayland overlay, outputs {}",
            state.outputs.iter().map(|o| format!("{}x{} at {},{} (scale {})", o.logical.2, o.logical.3, o.logical.0, o.logical.1, o.scale)).collect::<Vec<_>>().join(", ")
        );
        Ok(Self { conn, queue, state, compositor, shm, shell, outputs, on: Vec::new() })
    }

    /// The output showing monitor [m] (the [i]th of [n]).
    fn output_for(&self, m: &Rect, i: usize, n: usize) -> Option<usize> {
        let o = &self.state.outputs;
        o.iter()
            .position(|o| o.logical == (m.x, m.y, m.width as i32, m.height as i32))
            .or_else(|| o.iter().position(|o| (o.logical.0, o.logical.1) == (m.x, m.y)))
            .or_else(|| (o.len() == n).then_some(i))
            .or_else(|| (0..o.len()).min_by_key(|&k| (i64::from(o[k].logical.0 - m.x)).pow(2) + (i64::from(o[k].logical.1 - m.y)).pow(2)))
    }

    fn close(&mut self) {
        for on in self.on.drain(..) {
            for b in on.buffers {
                b.buffer.destroy();
            }
            on.layer.destroy();
            on.surface.destroy();
        }
        let _ = self.conn.flush();
    }

    /// The events waiting, without waiting.
    fn pump(&mut self) {
        let _ = self.conn.flush();
        if let Some(guard) = self.queue.prepare_read() {
            let fd = guard.connection_fd().as_raw_fd();
            let mut p = libc::pollfd { fd, events: libc::POLLIN, revents: 0 };
            // SAFETY: one pollfd, polled without waiting.
            if unsafe { libc::poll(&mut p, 1, 0) } > 0 {
                let _ = guard.read();
            }
        }
        let _ = self.queue.dispatch_pending(&mut self.state);
    }
}

impl Backend for Layer {
    fn open(&mut self, monitors: &[Rect]) -> Result<Vec<Surface>> {
        self.close();
        let qh = self.queue.handle();
        self.state.configured = vec![None; monitors.len()];
        self.state.closed = false;
        let mut scales = Vec::new();
        for (i, m) in monitors.iter().enumerate() {
            let k = self.output_for(m, i, monitors.len()).context("no output for a monitor")?;
            let scale = self.state.outputs[k].scale.max(1);
            let surface = self.compositor.create_surface(&qh, ());
            let layer = self.shell.get_layer_surface(&surface, Some(&self.outputs[k]), Level::Overlay, "periscope-draw".into(), &qh, i);
            layer.set_anchor(Anchor::Top | Anchor::Bottom | Anchor::Left | Anchor::Right);
            layer.set_exclusive_zone(-1);
            layer.set_keyboard_interactivity(KeyboardInteractivity::None);
            layer.set_size(0, 0);
            // Clicks go through: an empty input region.
            let region = self.compositor.create_region(&qh, ());
            surface.set_input_region(Some(&region));
            region.destroy();
            if surface.version() >= 3 {
                surface.set_buffer_scale(scale);
            }
            surface.commit();
            self.on.push(On { surface, layer, size: (0, 0), buffers: Vec::new() });
            scales.push((scale, m));
        }
        for _ in 0..10 {
            if self.state.configured.iter().all(Option::is_some) {
                break;
            }
            self.queue.roundtrip(&mut self.state)?;
        }
        let mut out = Vec::new();
        for (i, (scale, m)) in scales.into_iter().enumerate() {
            let (w, h) = self.state.configured[i].context("the desktop didn't place the overlay")?;
            let (w, h) = (if w == 0 { m.width } else { w }, if h == 0 { m.height } else { h });
            let size = ((w as i32 * scale) as usize, (h as i32 * scale) as usize);
            self.on[i].size = size;
            out.push(Surface { px_w: size.0, px_h: size.1, scale: size.0 as f32 / m.width.max(1) as f32, ui: scale as f32 });
        }
        Ok(out)
    }

    fn present(&mut self, i: usize, px: &Pixels, dirty: Px) -> Result<()> {
        self.pump();
        let qh = self.queue.handle();
        let (w, h) = self.on[i].size;
        for b in &mut self.on[i].buffers {
            b.stale = b.stale.union(dirty);
        }
        let on = &mut self.on[i];
        let free = on.buffers.iter().position(|b| !b.busy.load(Ordering::Acquire));
        let k = match free {
            Some(k) => k,
            None if on.buffers.len() < 3 => {
                let len = w * h * 4;
                // SAFETY: a new anonymous file, ours alone.
                let fd = unsafe { libc::memfd_create(c"periscope-draw".as_ptr(), libc::MFD_CLOEXEC) };
                anyhow::ensure!(fd >= 0, "no shared memory: {}", std::io::Error::last_os_error());
                // SAFETY: the descriptor just made, owned by the file from here.
                let file = unsafe { std::fs::File::from_raw_fd(fd) };
                file.set_len(len as u64)?;
                let pool = self.shm.create_pool(file.as_fd(), len as i32, &qh, ());
                let busy = Arc::new(AtomicBool::new(false));
                let buffer = pool.create_buffer(0, w as i32, h as i32, (w * 4) as i32, wl_shm::Format::Argb8888, &qh, busy.clone());
                pool.destroy();
                on.buffers.push(Buffer { buffer, busy, file, stale: px.all() });
                on.buffers.len() - 1
            }
            // All still with the compositor: this change waits for the next frame.
            None => return Ok(()),
        };
        let b = &mut on.buffers[k];
        let s = b.stale.meet(px.all());
        if !s.empty() && px.width == w {
            let row = (s.r - s.l) as usize * 4;
            for y in s.t..s.b {
                let at = (y as usize * w + s.l as usize) * 4;
                b.file.write_all_at(&px.data[at..at + row], at as u64)?;
            }
        }
        b.stale = super::raster::NOTHING;
        b.busy.store(true, Ordering::Release);
        on.surface.attach(Some(&b.buffer), 0, 0);
        on.surface.damage_buffer(dirty.l, dirty.t, dirty.r - dirty.l, dirty.b - dirty.t);
        on.surface.commit();
        self.conn.flush().context("the Wayland connection is gone")?;
        Ok(())
    }

    fn tick(&mut self) -> bool {
        self.pump();
        self.state.closed
    }
}

impl Drop for Layer {
    fn drop(&mut self) {
        self.close();
    }
}
