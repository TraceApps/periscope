//! The card's pixels put on screen, with their transparency (the round
//! corners): on X11 with PutImage into the window's own visual, on Wayland
//! as a shared-memory buffer on winit's surface, on Windows as a layered
//! window (which also makes the clear corners click through).
//!
//! The card's shadow: on Linux, drawn in a clear room around the card in
//! its own window, which an input region lets clicks through; on Windows,
//! a second layered window just behind the card (which it owns, so
//! Windows keeps the card above it) that never takes the mouse (Windows passes clicks on a layered window's partly clear pixels
//! to it, not through it, so the room can't be the card's own).

#[cfg(target_os = "linux")]
use anyhow::Context as _;
use anyhow::Result;

use super::raster::Canvas;

#[cfg(target_os = "linux")]
pub mod x11 {
    use super::*;
    use x11rb::connection::Connection as _;
    use x11rb::protocol::xproto::{ConnectionExt as _, CreateGCAux, ImageFormat};
    use x11rb::rust_connection::RustConnection;

    pub struct Present {
        conn: RustConnection,
        window: u32,
        gc: u32,
        depth: u8,
        bytes: Vec<u8>,
        input: Option<(i32, i32, i32, i32)>,
    }

    impl Present {
        pub fn new(window: u32) -> Result<Self> {
            let (conn, _) = x11rb::connect(None).context("no X display")?;
            let depth = conn.get_geometry(window)?.reply()?.depth;
            let gc = conn.generate_id()?;
            conn.create_gc(gc, window, &CreateGCAux::new())?;
            conn.flush()?;
            Ok(Self { conn, window, gc, depth, bytes: Vec::new(), input: None })
        }

        pub fn window(&self) -> u32 {
            self.window
        }

        /// Only [rect] (x, y, width, height in pixels) takes the mouse: the
        /// rest (the shadow's room) lets clicks through to what's
        /// underneath (the Shape extension's input region).
        pub fn set_input(&mut self, rect: (i32, i32, i32, i32)) -> Result<()> {
            use x11rb::protocol::shape::{ConnectionExt as _, SK, SO};
            use x11rb::protocol::xproto::{ClipOrdering, Rectangle};
            if self.input == Some(rect) {
                return Ok(());
            }
            let r = Rectangle { x: rect.0 as i16, y: rect.1 as i16, width: rect.2.max(1) as u16, height: rect.3.max(1) as u16 };
            self.conn.shape_rectangles(SO::SET, SK::INPUT, ClipOrdering::UNSORTED, self.window, 0, 0, &[r])?.check().context("no Shape extension")?;
            self.input = Some(rect);
            Ok(())
        }

        pub fn present(&mut self, canvas: &Canvas) -> Result<()> {
            let (w, h) = (canvas.width, canvas.height);
            // BGRA, premultiplied, as a 32-bit visual takes it; a 24-bit one
            // (no compositor) ignores the alpha, so clear corners are the
            // card's own color there rather than black.
            let opaque = self.depth != 32;
            self.bytes.clear();
            self.bytes.extend(canvas.pixels.iter().flat_map(|p| {
                if opaque && p[3] < 255 {
                    let keep = 255 - u16::from(p[3]);
                    let under: [u8; 3] = [0x1D, 0x20, 0x25];
                    let c = |k: usize| (u16::from(p[k]) + u16::from(under[k]) * keep / 255).min(255) as u8;
                    [c(2), c(1), c(0), 255]
                } else {
                    [p[2], p[1], p[0], p[3]]
                }
            }));
            // In pieces a request can hold.
            let rows = (200_000 / (w * 4).max(1)).max(1);
            for y in (0..h).step_by(rows) {
                let n = rows.min(h - y);
                self.conn.put_image(
                    ImageFormat::Z_PIXMAP,
                    self.window,
                    self.gc,
                    w as u16,
                    n as u16,
                    0,
                    y as i16,
                    0,
                    self.depth,
                    &self.bytes[y * w * 4..(y + n) * w * 4],
                )?;
            }
            self.conn.flush()?;
            Ok(())
        }
    }

    /// Whether a compositor is running (a window can be partly clear).
    pub fn composited() -> bool {
        let Ok((conn, screen)) = x11rb::connect(None) else { return false };
        let Ok(atom) = conn.intern_atom(false, format!("_NET_WM_CM_S{screen}").as_bytes()) else { return false };
        let Some(atom) = atom.reply().ok().map(|a| a.atom) else { return false };
        conn.get_selection_owner(atom).ok().and_then(|c| c.reply().ok()).is_some_and(|o| o.owner != 0)
    }

    /// The desktop's work area (without its panels), in pixels.
    pub fn work_area() -> Option<(i32, i32, i32, i32)> {
        let (conn, screen) = x11rb::connect(None).ok()?;
        let root = conn.setup().roots.get(screen)?.root;
        let atom = conn.intern_atom(false, b"_NET_WORKAREA").ok()?.reply().ok()?.atom;
        let reply = conn.get_property(false, root, atom, x11rb::protocol::xproto::AtomEnum::CARDINAL, 0, 4).ok()?.reply().ok()?;
        let v: Vec<u32> = reply.value32()?.collect();
        (v.len() == 4).then(|| (v[0] as i32, v[1] as i32, v[2] as i32, v[3] as i32)).or_else(|| {
            let s = &conn.setup().roots[screen];
            Some((0, 0, i32::from(s.width_in_pixels), i32::from(s.height_in_pixels)))
        })
    }

    /// Asks the window manager not to give [window] the keyboard when it
    /// appears (a user time of 0, as EWMH has it).
    pub fn no_focus_on_map(window: u32) {
        let Ok((conn, _)) = x11rb::connect(None) else { return };
        let Some(atom) = conn.intern_atom(false, b"_NET_WM_USER_TIME").ok().and_then(|a| a.reply().ok()).map(|a| a.atom) else { return };
        let _ = conn.change_property32(
            x11rb::protocol::xproto::PropMode::REPLACE,
            window,
            atom,
            x11rb::protocol::xproto::AtomEnum::CARDINAL,
            &[0],
        );
        let _ = conn.flush();
    }

    /// Before [window] is first shown: asks to be kept above other windows
    /// (_NET_WM_STATE_ABOVE as a property, which a window manager reads
    /// when it takes a window on; the request winit sends later goes to a
    /// window it doesn't have yet), and says which part of it is only the
    /// shadow's room ([room]: left, right, top, bottom, in pixels), as GTK
    /// does for its own shadows, so the window manager keeps the card
    /// itself, not the room, within the screen and places it by that.
    pub fn prepare(window: u32, room: [u32; 4]) {
        let Ok((conn, _)) = x11rb::connect(None) else { return };
        if conn.get_geometry(window).ok().and_then(|c| c.reply().ok()).is_none() {
            logln!("the chat card's window wasn't there to be kept above other windows");
            return;
        }
        let atom = |name: &[u8]| conn.intern_atom(false, name).ok().and_then(|a| a.reply().ok()).map(|a| a.atom);
        let (Some(state), Some(above)) = (atom(b"_NET_WM_STATE"), atom(b"_NET_WM_STATE_ABOVE")) else { return };
        let mut states: Vec<u32> = conn
            .get_property(false, window, state, x11rb::protocol::xproto::AtomEnum::ATOM, 0, 32)
            .ok()
            .and_then(|c| c.reply().ok())
            .and_then(|r| r.value32().map(|v| v.collect()))
            .unwrap_or_default();
        if !states.contains(&above) {
            states.push(above);
        }
        let _ = conn.change_property32(x11rb::protocol::xproto::PropMode::REPLACE, window, state, x11rb::protocol::xproto::AtomEnum::ATOM, &states);
        if room != [0; 4]
            && let Some(extents) = atom(b"_GTK_FRAME_EXTENTS")
        {
            let _ = conn.change_property32(x11rb::protocol::xproto::PropMode::REPLACE, window, extents, x11rb::protocol::xproto::AtomEnum::CARDINAL, &room);
        }
        // Through before the window is shown.
        let _ = conn.get_input_focus().ok().and_then(|c| c.reply().ok());
    }

    use x11rb::wrapper::ConnectionExt as _;
}

#[cfg(target_os = "linux")]
pub mod wayland {
    use super::*;
    use std::os::fd::{AsFd as _, FromRawFd as _};
    use std::os::unix::fs::FileExt as _;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};

    use wayland_backend::client::{Backend, ObjectId};
    use wayland_client::globals::{GlobalListContents, registry_queue_init};
    use wayland_client::protocol::wl_buffer::{self, WlBuffer};
    use wayland_client::protocol::wl_compositor::WlCompositor;
    use wayland_client::protocol::wl_region::WlRegion;
    use wayland_client::protocol::wl_registry::WlRegistry;
    use wayland_client::protocol::wl_shm::{self, WlShm};
    use wayland_client::protocol::wl_shm_pool::WlShmPool;
    use wayland_client::protocol::wl_surface::WlSurface;
    use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle};

    struct Q;

    impl Dispatch<WlRegistry, GlobalListContents> for Q {
        fn event(_: &mut Self, _: &WlRegistry, _: <WlRegistry as Proxy>::Event, _: &GlobalListContents, _: &Connection, _: &QueueHandle<Self>) {}
    }
    impl Dispatch<WlCompositor, ()> for Q {
        fn event(_: &mut Self, _: &WlCompositor, _: <WlCompositor as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
    }
    impl Dispatch<WlRegion, ()> for Q {
        fn event(_: &mut Self, _: &WlRegion, _: <WlRegion as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
    }
    impl Dispatch<WlShm, ()> for Q {
        fn event(_: &mut Self, _: &WlShm, _: wl_shm::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
    }
    impl Dispatch<WlShmPool, ()> for Q {
        fn event(_: &mut Self, _: &WlShmPool, _: <WlShmPool as Proxy>::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {}
    }
    impl Dispatch<WlBuffer, Arc<AtomicBool>> for Q {
        fn event(_: &mut Self, _: &WlBuffer, event: wl_buffer::Event, busy: &Arc<AtomicBool>, _: &Connection, _: &QueueHandle<Self>) {
            if let wl_buffer::Event::Release = event {
                busy.store(false, Ordering::Release);
            }
        }
    }

    struct Buffer {
        buffer: WlBuffer,
        busy: Arc<AtomicBool>,
        file: std::fs::File,
        size: (usize, usize),
    }

    pub struct Present {
        conn: Connection,
        queue: EventQueue<Q>,
        shm: WlShm,
        compositor: Option<WlCompositor>,
        surface: WlSurface,
        buffers: Vec<Buffer>,
        bytes: Vec<u8>,
        input: Option<(i32, i32, i32, i32)>,
    }

    impl Present {
        /// On winit's own connection ([display]) and surface.
        ///
        /// # Safety
        /// Both pointers are winit's, and outlive this.
        pub unsafe fn new(display: *mut std::ffi::c_void, surface: *mut std::ffi::c_void) -> Result<Self> {
            // SAFETY: winit's display, alive as long as its window.
            let backend = unsafe { Backend::from_foreign_display(display.cast()) };
            let conn = Connection::from_backend(backend);
            let (globals, queue) = registry_queue_init::<Q>(&conn).context("no Wayland globals")?;
            let qh = queue.handle();
            let shm: WlShm = globals.bind(&qh, 1..=1, ()).context("no shared memory on this Wayland")?;
            let compositor: Option<WlCompositor> = globals.bind(&qh, 1..=4, ()).ok();
            // SAFETY: winit's surface, alive as long as its window.
            let id = unsafe { ObjectId::from_ptr(WlSurface::interface(), surface.cast()) }.context("not a surface")?;
            let surface = WlSurface::from_id(&conn, id).context("not a surface")?;
            Ok(Self { conn, queue, shm, compositor, surface, buffers: Vec::new(), bytes: Vec::new(), input: None })
        }

        /// Only [rect] (x, y, width, height on the surface, in points)
        /// takes the mouse: the rest (the shadow's room) lets clicks through
        /// to what's underneath. Applied with the next frame.
        pub fn set_input(&mut self, rect: (i32, i32, i32, i32)) -> Result<()> {
            if self.input == Some(rect) {
                return Ok(());
            }
            let compositor = self.compositor.as_ref().context("no compositor to make a region with")?;
            let region = compositor.create_region(&self.queue.handle(), ());
            region.add(rect.0, rect.1, rect.2, rect.3);
            self.surface.set_input_region(Some(&region));
            region.destroy();
            self.input = Some(rect);
            Ok(())
        }

        fn buffer(&mut self, w: usize, h: usize) -> Result<usize> {
            self.buffers.retain(|b| b.size == (w, h) || b.busy.load(Ordering::Acquire));
            if let Some(i) = self.buffers.iter().position(|b| b.size == (w, h) && !b.busy.load(Ordering::Acquire)) {
                return Ok(i);
            }
            let len = w * h * 4;
            // SAFETY: a new anonymous file, ours alone.
            let fd = unsafe { libc::memfd_create(c"periscope-chat-card".as_ptr(), libc::MFD_CLOEXEC) };
            if fd < 0 {
                anyhow::bail!("no shared memory: {}", std::io::Error::last_os_error());
            }
            // SAFETY: the descriptor just made, owned by the file from here.
            let file = unsafe { std::fs::File::from_raw_fd(fd) };
            file.set_len(len as u64)?;
            let qh = self.queue.handle();
            let pool = self.shm.create_pool(file.as_fd(), len as i32, &qh, ());
            let busy = Arc::new(AtomicBool::new(false));
            let buffer = pool.create_buffer(0, w as i32, h as i32, (w * 4) as i32, wl_shm::Format::Argb8888, &qh, busy.clone());
            pool.destroy();
            self.buffers.push(Buffer { buffer, busy, file, size: (w, h) });
            Ok(self.buffers.len() - 1)
        }

        pub fn present(&mut self, canvas: &Canvas) -> Result<()> {
            let _ = self.queue.dispatch_pending(&mut Q);
            let (w, h) = (canvas.width, canvas.height);
            if w == 0 || h == 0 {
                return Ok(());
            }
            let i = self.buffer(w, h)?;
            // ARGB8888 is BGRA in memory, premultiplied.
            self.bytes.clear();
            self.bytes.extend(canvas.pixels.iter().flat_map(|p| [p[2], p[1], p[0], p[3]]));
            let b = &self.buffers[i];
            b.file.write_all_at(&self.bytes, 0)?;
            b.busy.store(true, Ordering::Release);
            self.surface.attach(Some(&b.buffer), 0, 0);
            self.surface.damage_buffer(0, 0, w as i32, h as i32);
            self.surface.commit();
            self.conn.flush().context("the Wayland connection is gone")?;
            Ok(())
        }
    }

    impl Drop for Present {
        fn drop(&mut self) {
            for b in self.buffers.drain(..) {
                b.buffer.destroy();
            }
            let _ = self.conn.flush();
        }
    }
}

#[cfg(windows)]
pub mod win {
    use super::*;
    use windows::Win32::Foundation::{COLORREF, HWND, POINT, SIZE};
    use windows::Win32::Graphics::Gdi::{
        AC_SRC_ALPHA, AC_SRC_OVER, BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BLENDFUNCTION, CreateCompatibleDC, CreateDIBSection, DIB_RGB_COLORS,
        DeleteDC, DeleteObject, GetDC, HBITMAP, HDC, HGDIOBJ, ReleaseDC, SelectObject,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GWL_EXSTYLE, GetWindowLongPtrW, SetWindowLongPtrW, ULW_ALPHA, UpdateLayeredWindow, WS_EX_LAYERED};

    /// A layered window's pixels: a memory DC with a DIB section.
    struct Layer {
        hwnd: HWND,
        dc: HDC,
        bitmap: HBITMAP,
        old: HGDIOBJ,
        bits: *mut u8,
        size: (usize, usize),
    }

    pub struct Present {
        card: Layer,
        /// The shadow's window, and the room it reaches beyond the card
        /// (left and top, in pixels).
        shadow: Option<Layer>,
        room: (i32, i32),
        at: (i32, i32),
        canvas: Canvas,
        drawn: super::super::raster::Shadow,
    }

    // SAFETY: used on the card's thread only; moved there once.
    unsafe impl Send for Present {}

    impl Layer {
        fn new(hwnd: HWND) -> Self {
            // SAFETY: a memory DC, this one's own.
            let dc = unsafe { CreateCompatibleDC(None) };
            Self { hwnd, dc, bitmap: HBITMAP::default(), old: HGDIOBJ::default(), bits: std::ptr::null_mut(), size: (0, 0) }
        }

        /// [canvas] on screen at [at] (its top left, in pixels).
        fn show(&mut self, canvas: &Canvas, at: (i32, i32)) -> Result<()> {
            let (w, h) = (canvas.width, canvas.height);
            if w == 0 || h == 0 {
                return Ok(());
            }
            // SAFETY: a DIB section of exactly w x h x 4 bytes, written
            // within it; the handles are this one's.
            unsafe {
                if self.size != (w, h) {
                    if !self.bitmap.is_invalid() {
                        SelectObject(self.dc, self.old);
                        let _ = DeleteObject(self.bitmap.into());
                    }
                    let info = BITMAPINFO {
                        bmiHeader: BITMAPINFOHEADER {
                            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                            biWidth: w as i32,
                            biHeight: -(h as i32),
                            biPlanes: 1,
                            biBitCount: 32,
                            biCompression: BI_RGB.0,
                            ..Default::default()
                        },
                        ..Default::default()
                    };
                    let mut bits = std::ptr::null_mut();
                    self.bitmap = CreateDIBSection(Some(self.dc), &info, DIB_RGB_COLORS, &mut bits, None, 0)?;
                    self.old = SelectObject(self.dc, self.bitmap.into());
                    self.bits = bits.cast();
                    self.size = (w, h);
                }
                let out = std::slice::from_raw_parts_mut(self.bits, w * h * 4);
                for (o, p) in out.chunks_exact_mut(4).zip(&canvas.pixels) {
                    o.copy_from_slice(&[p[2], p[1], p[0], p[3]]);
                }
                let screen = GetDC(None);
                let blend = BLENDFUNCTION { BlendOp: AC_SRC_OVER as u8, BlendFlags: 0, SourceConstantAlpha: 255, AlphaFormat: AC_SRC_ALPHA as u8 };
                let done = UpdateLayeredWindow(
                    self.hwnd,
                    Some(screen),
                    Some(&POINT { x: at.0, y: at.1 }),
                    Some(&SIZE { cx: w as i32, cy: h as i32 }),
                    Some(self.dc),
                    Some(&POINT { x: 0, y: 0 }),
                    COLORREF(0),
                    Some(&blend),
                    ULW_ALPHA,
                );
                ReleaseDC(None, screen);
                done?;
            }
            Ok(())
        }
    }

    impl Drop for Layer {
        fn drop(&mut self) {
            // SAFETY: this one's own handles.
            unsafe {
                if !self.bitmap.is_invalid() {
                    SelectObject(self.dc, self.old);
                    let _ = DeleteObject(self.bitmap.into());
                }
                let _ = DeleteDC(self.dc);
            }
        }
    }

    /// The shadow's window: layered, never activated, and clear to the
    /// mouse (WS_EX_TRANSPARENT), out of the task bar, kept above others
    /// (the card, which it owns, above it).
    fn shadow_window() -> Result<HWND> {
        use windows::Win32::System::LibraryLoader::GetModuleHandleW;
        use windows::Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, RegisterClassW, WNDCLASSW, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
        };
        use windows::core::PCWSTR;
        let class: Vec<u16> = "PeriscopeChatShadow\0".encode_utf16().collect();
        // SAFETY: a window class with the default procedure, and a window of
        // it on this (the card's) thread, whose loop pumps its messages.
        unsafe {
            let instance = GetModuleHandleW(None)?;
            let wc = WNDCLASSW { lpfnWndProc: Some(shadow_proc), hInstance: instance.into(), lpszClassName: PCWSTR(class.as_ptr()), ..Default::default() };
            RegisterClassW(&wc);
            Ok(CreateWindowExW(
                WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
                PCWSTR(class.as_ptr()),
                PCWSTR(class.as_ptr()),
                WS_POPUP,
                0,
                0,
                0,
                0,
                None,
                None,
                Some(instance.into()),
                None,
            )?)
        }
    }

    unsafe extern "system" fn shadow_proc(
        hwnd: HWND,
        msg: u32,
        wparam: windows::Win32::Foundation::WPARAM,
        lparam: windows::Win32::Foundation::LPARAM,
    ) -> windows::Win32::Foundation::LRESULT {
        // SAFETY: the default handling, for a window that does nothing.
        unsafe { windows::Win32::UI::WindowsAndMessaging::DefWindowProcW(hwnd, msg, wparam, lparam) }
    }

    impl Present {
        pub fn new(hwnd: isize) -> Result<Self> {
            let hwnd = HWND(hwnd as *mut _);
            // SAFETY: the card's own window.
            unsafe {
                let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
                SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex | WS_EX_LAYERED.0 as isize);
            }
            // No shadow is better than no card.
            let shadow = shadow_window().map_err(|e| logln!("the chat card has no shadow: {e:#}")).ok().map(Layer::new);
            // The card is owned by its shadow: Windows keeps an owned
            // window above its owner whatever else comes and goes.
            if let Some(s) = &shadow {
                use windows::Win32::UI::WindowsAndMessaging::GWLP_HWNDPARENT;
                // SAFETY: both windows are this thread's own.
                unsafe {
                    SetWindowLongPtrW(hwnd, GWLP_HWNDPARENT, s.hwnd.0 as isize);
                }
            }
            Ok(Self { card: Layer::new(hwnd), shadow, room: (0, 0), at: (0, 0), canvas: Canvas::default(), drawn: Default::default() })
        }

        /// The card at [at] (its top left, in pixels on the screen), with
        /// its shadow ([spec], at [scale] pixels a point) behind it.
        pub fn present(&mut self, canvas: &Canvas, at: (i32, i32), spec: super::super::ui::Shadow, scale: f32) -> Result<()> {
            self.card.show(canvas, at)?;
            self.at = at;
            let Some(layer) = self.shadow.as_mut() else { return Ok(()) };
            let [l, t, r, b] = super::super::ui::SHADOW_ROOM.map(|v| (v * scale).round() as i32);
            let (w, h) = (canvas.width as i32, canvas.height as i32);
            self.canvas.begin((w + l + r) as usize, (h + t + b) as usize);
            self.drawn.draw(&mut self.canvas, (l as f32, t as f32, w as f32, h as f32), spec.radius * scale, spec.y * scale, spec.blur * scale, spec.alpha);
            self.room = (l, t);
            layer.show(&self.canvas, (at.0 - l, at.1 - t))?;
            self.place_shadow();
            Ok(())
        }

        /// The shadow right behind the card, where the card is now (after it
        /// moved, or was shown).
        pub fn place_shadow(&self) {
            use windows::Win32::UI::WindowsAndMessaging::{
                GetWindowRect, IsWindowVisible, SWP_NOACTIVATE, SWP_NOSIZE, SWP_NOZORDER, SWP_SHOWWINDOW, SetWindowPos,
            };
            let Some(layer) = &self.shadow else { return };
            // SAFETY: both windows are this one's.
            unsafe {
                if !IsWindowVisible(self.card.hwnd).as_bool() {
                    return;
                }
                let mut r = windows::Win32::Foundation::RECT::default();
                let at = if GetWindowRect(self.card.hwnd, &mut r).is_ok() { (r.left, r.top) } else { self.at };
                // Its place in the stack is kept by owning the card.
                let _ = SetWindowPos(layer.hwnd, None, at.0 - self.room.0, at.1 - self.room.1, 0, 0, SWP_NOACTIVATE | SWP_NOSIZE | SWP_NOZORDER | SWP_SHOWWINDOW);
            }
        }
    }

    impl Drop for Present {
        fn drop(&mut self) {
            if let Some(layer) = self.shadow.take() {
                let hwnd = layer.hwnd;
                drop(layer);
                // SAFETY: the shadow's own window, made on this thread.
                unsafe {
                    let _ = windows::Win32::UI::WindowsAndMessaging::DestroyWindow(hwnd);
                }
            }
        }
    }

    /// The work area of the monitor nearest [hwnd] (without the taskbar).
    pub fn work_area(hwnd: isize) -> Option<(i32, i32, i32, i32)> {
        use windows::Win32::Graphics::Gdi::{GetMonitorInfoW, MONITOR_DEFAULTTOPRIMARY, MONITORINFO, MonitorFromWindow};
        // SAFETY: reads the monitor's info into a struct of the right size.
        unsafe {
            let monitor = MonitorFromWindow(HWND(hwnd as *mut _), MONITOR_DEFAULTTOPRIMARY);
            let mut info = MONITORINFO { cbSize: std::mem::size_of::<MONITORINFO>() as u32, ..Default::default() };
            GetMonitorInfoW(monitor, &mut info).as_bool().then(|| {
                let r = info.rcWork;
                (r.left, r.top, r.right - r.left, r.bottom - r.top)
            })
        }
    }

    /// Shows [hwnd] without taking the keyboard, above other windows.
    pub fn show_quietly(hwnd: isize) {
        use windows::Win32::UI::WindowsAndMessaging::{HWND_TOPMOST, SW_SHOWNOACTIVATE, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SetWindowPos, ShowWindow};
        // SAFETY: the card's own window.
        unsafe {
            let hwnd = HWND(hwnd as *mut _);
            let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
            let _ = SetWindowPos(hwnd, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
    }
}
