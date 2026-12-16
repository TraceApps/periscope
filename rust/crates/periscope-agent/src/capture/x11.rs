//! The screen and input of an X11 display, for the system service: the sign-in
//! screens on X (LightDM's, SDDM's default, GDM on Xorg), their lock screens, and
//! any X11 desktop session. Root connects to the display with the authority
//! file the display manager keeps (see hostd.rs).
//!
//! Frames are grabbed with the shared-memory extension (MIT-SHM) into BGRx, one
//! monitor at a time, only when the display says something changed (XDamage)
//! and at least twice a second otherwise. The pointer's image comes from XFixes,
//! beside the frames as on the other backends. Input is XTEST.

use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use periscope_stream::wire::{CursorShape, InputEvent};
use x11rb::connection::Connection;
use x11rb::protocol::Event;
use x11rb::protocol::composite::ConnectionExt as _;
use x11rb::protocol::damage::{self, ConnectionExt as _};
use x11rb::protocol::randr::{self, ConnectionExt as _};
use x11rb::protocol::shm::ConnectionExt as _;
use x11rb::protocol::xfixes::{self, ConnectionExt as _};
use x11rb::protocol::xproto::{self, ConnectionExt as _, ImageFormat};
use x11rb::protocol::xtest::ConnectionExt as _;
use x11rb::rust_connection::{DefaultStream, RustConnection};

use super::{Capture, CursorSlot, Frame, InputTally, Latest, Monitor, View, locate};

/// A connection to display [display] (":0") authorized by [auth], the
/// authority file for it.
pub fn connect(display: &str, auth: Option<&Path>) -> Result<(RustConnection, usize)> {
    let rest = display.strip_prefix(':').context("not a local display")?;
    let (number, screen) = rest.split_once('.').unwrap_or((rest, "0"));
    let socket = format!("/tmp/.X11-unix/X{number}");
    let unix = std::os::unix::net::UnixStream::connect(&socket).with_context(|| format!("no X server at {socket}"))?;
    let (stream, _) = DefaultStream::from_unix_stream(unix).context("can't use the X socket")?;
    let (name, data) = auth.and_then(|p| std::fs::read(p).ok()).and_then(|f| cookie(&f, number)).unwrap_or_default();
    let screen: usize = screen.parse().unwrap_or(0);
    let conn = RustConnection::connect_to_stream_with_auth_info(stream, screen, name, data)
        .map_err(|e| anyhow::anyhow!("the X server at {display} wouldn't let this in: {e}"))?;
    Ok((conn, screen))
}

/// The MIT-MAGIC-COOKIE-1 for display [number] in an Xauthority file's bytes:
/// entries of family, address, display number, name and data, each length
/// prefixed (big-endian). A local (256) or any (65535) entry for that number,
/// or with none given.
pub fn cookie(file: &[u8], number: &str) -> Option<(Vec<u8>, Vec<u8>)> {
    let mut i = 0;
    let u16_at = |i: usize| file.get(i..i + 2).map(|b| usize::from(u16::from_be_bytes([b[0], b[1]])));
    let field = |i: &mut usize| -> Option<&[u8]> {
        let n = u16_at(*i)?;
        let v = file.get(*i + 2..*i + 2 + n)?;
        *i += 2 + n;
        Some(v)
    };
    while i + 2 <= file.len() {
        let family = u16_at(i)?;
        i += 2;
        let _address = field(&mut i)?;
        let num = field(&mut i)?;
        let name = field(&mut i)?;
        let data = field(&mut i)?;
        if (family == 256 || family == 65535) && (num.is_empty() || num == number.as_bytes()) && name == b"MIT-MAGIC-COOKIE-1" {
            return Some((name.to_vec(), data.to_vec()));
        }
    }
    None
}

/// A shared-memory segment the X server writes frames into.
struct Shm {
    ptr: *mut u8,
    len: usize,
    seg: u32,
}

// SAFETY: the mapping is only used from the capture thread.
unsafe impl Send for Shm {}

impl Shm {
    fn new(conn: &RustConnection, len: usize) -> Result<Self> {
        // SAFETY: a memfd, sized, mapped, and handed (a duplicate) to the server.
        unsafe {
            let name = std::ffi::CString::new("periscope-x11")?;
            let fd = libc::memfd_create(name.as_ptr(), libc::MFD_CLOEXEC);
            if fd < 0 {
                bail!("no shared memory: {}", std::io::Error::last_os_error());
            }
            let owned = OwnedFd::from_raw_fd(fd);
            if libc::ftruncate(owned.as_raw_fd(), len as i64) != 0 {
                bail!("can't size shared memory");
            }
            let ptr = libc::mmap(std::ptr::null_mut(), len, libc::PROT_READ | libc::PROT_WRITE, libc::MAP_SHARED, owned.as_raw_fd(), 0);
            if ptr == libc::MAP_FAILED {
                bail!("can't map shared memory");
            }
            let seg = conn.generate_id()?;
            conn.shm_attach_fd(seg, owned, false)?.check().context("the X server didn't take the shared memory")?;
            Ok(Self { ptr: ptr.cast(), len, seg })
        }
    }

    fn bytes(&self, len: usize) -> &[u8] {
        // SAFETY: within the mapping; the server finished writing before the reply.
        unsafe { std::slice::from_raw_parts(self.ptr, len.min(self.len)) }
    }
}

impl Drop for Shm {
    fn drop(&mut self) {
        // SAFETY: the mapping made in new.
        unsafe { libc::munmap(self.ptr.cast(), self.len) };
    }
}

/// What to capture and the connection to do it with.
struct Screen {
    conn: RustConnection,
    root: u32,
    /// What to grab from: the root, or the composite overlay when a
    /// compositing manager draws the screen (the root is then stale).
    source: u32,
    monitors: Vec<(i32, i32, u32, u32)>,
}

fn monitors_of(conn: &RustConnection, root: u32, fallback: (u32, u32)) -> Vec<(i32, i32, u32, u32)> {
    let list = conn
        .randr_get_monitors(root, true)
        .ok()
        .and_then(|c| c.reply().ok())
        .map(|r| {
            r.monitors
                .iter()
                .filter(|m| m.width > 0 && m.height > 0)
                .map(|m| (i32::from(m.x), i32::from(m.y), u32::from(m.width), u32::from(m.height)))
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    if list.is_empty() { vec![(0, 0, fallback.0, fallback.1)] } else { list }
}

fn open(display: &str, auth: Option<&Path>) -> Result<Screen> {
    let (conn, num) = connect(display, auth)?;
    let setup = conn.setup();
    let root_screen = setup.roots.get(num).context("no such screen")?.clone();
    let root = root_screen.root;
    if root_screen.root_depth != 24 && root_screen.root_depth != 32 {
        bail!("the display is {} bits deep; 24 or 32 are taken", root_screen.root_depth);
    }
    let pixmap = setup.pixmap_formats.iter().find(|f| f.depth == root_screen.root_depth).context("no pixmap format")?;
    if pixmap.bits_per_pixel != 32 {
        bail!("{} bits a pixel; only 32 are taken", pixmap.bits_per_pixel);
    }
    // The extensions this needs, said plainly when missing.
    conn.shm_query_version()?.reply().context("the X server has no shared-memory extension")?;
    conn.damage_query_version(1, 1)?.reply().context("the X server has no DAMAGE extension")?;
    conn.xfixes_query_version(4, 0)?.reply().context("the X server has no XFIXES extension")?;
    conn.randr_query_version(1, 5)?.reply().context("the X server has no RandR 1.5")?;
    // A compositing manager draws into the composite overlay: grab that.
    let mut source = root;
    let cm = xproto::intern_atom(&conn, false, format!("_NET_WM_CM_S{num}").as_bytes())?.reply()?.atom;
    let owner = conn.get_selection_owner(cm)?.reply()?.owner;
    if owner != x11rb::NONE && conn.composite_query_version(0, 4).ok().and_then(|c| c.reply().ok()).is_some() {
        if let Ok(r) = conn.composite_get_overlay_window(root).map(|c| c.reply()).and_then(|r| Ok(r)) {
            if let Ok(r) = r {
                source = r.overlay_win;
            }
        }
    }
    let monitors = monitors_of(&conn, root, (u32::from(root_screen.width_in_pixels), u32::from(root_screen.height_in_pixels)));
    Ok(Screen { conn, root, source, monitors })
}

/// An ARGB cursor image from XFixes (premultiplied, as 32-bit words) as
/// straight RGBA.
fn shape_of(img: &xfixes::GetCursorImageReply) -> Option<CursorShape> {
    let (w, h) = (usize::from(img.width), usize::from(img.height));
    if w == 0 || h == 0 || img.cursor_image.len() < w * h {
        return None;
    }
    let mut rgba = Vec::with_capacity(w * h * 4);
    for px in &img.cursor_image[..w * h] {
        let (a, r, g, b) = ((px >> 24) as u8, (px >> 16) as u8, (px >> 8) as u8, *px as u8);
        let un = |c: u8| if a == 0 { 0 } else { ((u32::from(c) * 255 + u32::from(a) / 2) / u32::from(a)).min(255) as u8 };
        rgba.extend_from_slice(&[un(r), un(g), un(b), a]);
    }
    Some(CursorShape { width: img.width, height: img.height, hot_x: img.xhot, hot_y: img.yhot, rgba })
}

/// The screen, watched, and a thread taking the viewer's input. Ends (the
/// capture's [alive] goes false) when the display goes away or changes size, so
/// the streaming loop takes it again, wherever logind says the session is by
/// then.
pub fn start_remote(display: &str, auth: Option<&Path>) -> Result<Capture> {
    // An X11 session now (after a greeter on DRM, say): blocking works here.
    crate::block::ON_DRM.store(false, Ordering::Relaxed);
    let screen = open(display, auth)?;
    // Telling the person's own mouse and keyboard from this agent's
    // (Together: the person at the computer wins).
    crate::physical::start_x11(display.to_owned(), auth.map(Path::to_path_buf));
    let alive = Arc::new(AtomicBool::new(true));
    let cursor = Arc::new(CursorSlot::default());
    let mut monitors = Vec::new();
    for (i, (x, y, w, h)) in screen.monitors.iter().enumerate() {
        logln!("monitor {}: {w}x{h} at {x},{y} (X11 {display})", i + 1);
        monitors.push(Monitor { node: i as u32, x: *x, y: *y, width: *w, height: *h, latest: Arc::new(Latest::default()) });
    }
    let monitors = Arc::new(monitors);
    let view = Arc::new(Mutex::new(View::All));
    {
        let (monitors, cursor, alive) = (monitors.clone(), cursor.clone(), alive.clone());
        std::thread::Builder::new().name("x11 capture".into()).spawn(move || {
            if let Err(e) = grab(screen, &monitors, &cursor, &alive) {
                logln!("x11 capture ended: {e:#}");
            }
            alive.store(false, Ordering::Relaxed);
        })?;
    }
    // Input has its own connection: it blocks on the viewer, not the display.
    let (input_conn, _) = connect(display, auth)?;
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    {
        let (monitors, view, alive) = (monitors.clone(), view.clone(), alive.clone());
        let root = open_root(&input_conn)?;
        let (display, auth) = (display.to_owned(), auth.map(Path::to_path_buf));
        std::thread::Builder::new().name("x11 input".into()).spawn(move || {
            let mut keys = Keyboard::new(&input_conn);
            let mut heard = InputTally::default();
            let mut held = None;
            // The keyboard and mouse here blocked (see crate::block), for as
            // long as it's kept: dropped, they work again.
            let mut blocked: Option<Blocker> = None;
            while let Some(ev) = held.take().or_else(|| rx.blocking_recv()) {
                let ev = crate::capture::fold_moves(ev, &mut rx, &mut held);
                if !alive.load(Ordering::Relaxed) {
                    break;
                }
                if let InputEvent::BlockInput(on) = ev {
                    use periscope_stream::wire::InputBlock;
                    // Taken back at the computer since: gone already.
                    blocked.take_if(|b| b.ended());
                    match (on, blocked.is_some()) {
                        (true, false) => blocked = Some(Blocker::start(display.clone(), auth.clone())),
                        (false, true) => {
                            drop(blocked.take());
                            crate::block::said(InputBlock::Off);
                        }
                        (true, true) => crate::block::said(InputBlock::On),
                        (false, false) => crate::block::said(InputBlock::Off),
                    }
                    continue;
                }
                if let Err(e) = drive(&input_conn, root, &mut keys, &monitors, &view, &mut heard, ev) {
                    logln!("x11 input: {e:#}");
                }
                heard.report(&monitors);
            }
            keys.release_all(&input_conn);
            // The capture's ending (the screen changed) takes the block with
            // it: said, so nothing still says they're blocked.
            if blocked.take().is_some_and(|b| !b.ended()) {
                crate::block::ended();
            }
        })?;
    }
    // The pointer's place and the window in use (the window manager's
    // _NET_ACTIVE_WINDOW): both followed.
    crate::follow::set_able(true, true);
    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display: Arc::default(),
        alive: alive.clone(),
        _session: Box::new(Stopper(alive)),
    })
}

/// The keyboards and mice here kept from everything but this agent (see
/// crate::block): each one grabbed through XInput 2 on a connection of its
/// own, which the X server lets go of as soon as it closes, whatever ends
/// it. A grabbed device floats free of the pointer and keyboard everything
/// else listens to, so what's typed or clicked on it goes only here; this
/// agent's own input (XTEST) is untouched. Ctrl+Alt+Del on a grabbed
/// keyboard ends it: they're the person's again.
struct Blocker {
    stop: Arc<AtomicBool>,
    ended: Arc<AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl Blocker {
    /// Started on [display]; it says how it went (crate::block::said).
    fn start(display: String, auth: Option<std::path::PathBuf>) -> Self {
        use periscope_stream::wire::InputBlock;
        let stop = Arc::new(AtomicBool::new(false));
        let ended = Arc::new(AtomicBool::new(false));
        let (s, e) = (stop.clone(), ended.clone());
        let thread = std::thread::Builder::new()
            .name("x11 block".into())
            .spawn(move || {
                let on = AtomicBool::new(false);
                match block(&display, auth.as_deref(), &s, &on) {
                    Ok(true) => crate::block::said(InputBlock::TakenBack),
                    Ok(false) => {}
                    // Working once, then not (the X server went): working
                    // again, said so.
                    Err(e) if on.load(Ordering::Relaxed) => {
                        logln!("blocking input ended: {e:#}");
                        crate::block::ended();
                    }
                    Err(e) => {
                        logln!("couldn't block input: {e:#}");
                        crate::block::said(InputBlock::Refused(format!("The keyboard and mouse couldn't be blocked: {e}.")));
                    }
                }
                e.store(true, Ordering::Relaxed);
            })
            .ok();
        Self { stop, ended, thread }
    }

    /// Over on its own: taken back at the computer, or it couldn't.
    fn ended(&self) -> bool {
        self.ended.load(Ordering::Relaxed)
    }
}

impl Drop for Blocker {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

/// What a keyboard grab hears, and a pointer's (nothing goes anywhere else
/// either way).
const BLOCK_KEYS: u32 = (1 << 2) | (1 << 3);
const BLOCK_POINTER: u32 = (1 << 4) | (1 << 5) | (1 << 6);

/// Whether [info] is a keyboard or mouse plugged in here (not XTEST's,
/// which is how this agent types): Some(keyboard?) if so.
fn physical(type_: x11rb::protocol::xinput::DeviceType, name: &[u8]) -> Option<bool> {
    use x11rb::protocol::xinput::DeviceType;
    if String::from_utf8_lossy(name).contains("XTEST") {
        return None;
    }
    match type_ {
        DeviceType::SLAVE_KEYBOARD => Some(true),
        DeviceType::SLAVE_POINTER => Some(false),
        _ => None,
    }
}

/// Grabs [device] (a keyboard if [keyboard]): whether it took.
fn grab_device(conn: &RustConnection, root: u32, device: u16, keyboard: bool) -> Result<bool> {
    use x11rb::protocol::xinput::{ConnectionExt as _, GrabOwner};
    let mask = [if keyboard { BLOCK_KEYS } else { BLOCK_POINTER }];
    let reply = conn
        .xinput_xi_grab_device(root, x11rb::CURRENT_TIME, x11rb::NONE, device, xproto::GrabMode::ASYNC, xproto::GrabMode::ASYNC, GrabOwner::NO_OWNER, &mask)?
        .reply()?;
    Ok(reply.status == xproto::GrabStatus::SUCCESS)
}

/// The keyboards and mice on [display] grabbed until [stop] (false) or
/// Ctrl+Alt+Del on one of them (true). Says it's on once it is ([on] too).
fn block(display: &str, auth: Option<&Path>, stop: &AtomicBool, on: &AtomicBool) -> Result<bool> {
    use x11rb::protocol::xinput::{ConnectionExt as _, Device, EventMask, HierarchyMask, XIEventMask};
    let (conn, _) = connect(display, auth)?;
    let root = open_root(&conn)?;
    conn.xinput_xi_query_version(2, 2)?.reply().context("this X server has no XInput 2")?;
    // Keyboards and mice plugged in while it's on are taken as they come.
    conn.xinput_xi_select_events(root, &[EventMask { deviceid: Device::ALL.into(), mask: vec![XIEventMask::HIERARCHY] }])?;
    let devices = conn.xinput_xi_query_device(Device::ALL)?.reply()?;
    let mut keyboards = Vec::new();
    for d in &devices.infos {
        let Some(keyboard) = physical(d.type_, &d.name) else { continue };
        if !d.enabled {
            continue;
        }
        if grab_device(&conn, root, d.deviceid, keyboard)? {
            logln!("blocked {} ({})", String::from_utf8_lossy(&d.name), if keyboard { "keyboard" } else { "pointer" });
            if keyboard {
                keyboards.push(d.deviceid);
            }
        } else {
            logln!("couldn't block {}: another program has it", String::from_utf8_lossy(&d.name));
        }
    }
    if keyboards.is_empty() {
        bail!("no keyboard here could be taken");
    }
    crate::block::said(periscope_stream::wire::InputBlock::On);
    on.store(true, Ordering::Relaxed);
    // Linux key codes held on the grabbed keyboards.
    let mut held: Vec<u32> = Vec::new();
    while !stop.load(Ordering::Relaxed) {
        while let Some(event) = conn.poll_for_event()? {
            match event {
                Event::XinputKeyPress(k) if keyboards.contains(&k.deviceid) => {
                    let code = k.detail.saturating_sub(8);
                    if !held.contains(&code) {
                        held.push(code);
                    }
                    if crate::block::keys::take_back(&held) {
                        logln!("Ctrl+Alt+Del at the computer: its keyboard and mouse work again");
                        return Ok(true);
                    }
                }
                Event::XinputKeyRelease(k) => {
                    let code = k.detail.saturating_sub(8);
                    held.retain(|c| *c != code);
                }
                Event::XinputHierarchy(h) => {
                    for info in &h.infos {
                        let new = info.flags & (HierarchyMask::SLAVE_ADDED | HierarchyMask::DEVICE_ENABLED) != HierarchyMask::from(0u32);
                        if !new || !info.enabled {
                            continue;
                        }
                        // Gone again already (a flapping Bluetooth device):
                        // nothing to take, and the rest stay blocked.
                        let Some(named) = conn.xinput_xi_query_device(info.deviceid).ok().and_then(|c| c.reply().ok()) else { continue };
                        for d in &named.infos {
                            if let Some(keyboard) = physical(d.type_, &d.name)
                                && grab_device(&conn, root, d.deviceid, keyboard).unwrap_or(false)
                            {
                                logln!("blocked {}, plugged in since", String::from_utf8_lossy(&d.name));
                                if keyboard {
                                    keyboards.push(d.deviceid);
                                }
                            }
                        }
                    }
                }
                _ => {}
            }
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    Ok(false)
}

fn open_root(conn: &RustConnection) -> Result<u32> {
    Ok(conn.setup().roots.first().context("no screen")?.root)
}

struct Stopper(Arc<AtomicBool>);

impl Drop for Stopper {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Relaxed);
    }
}

fn grab(screen: Screen, monitors: &[Monitor], cursor: &CursorSlot, alive: &AtomicBool) -> Result<()> {
    let Screen { conn, root, source, monitors: rects } = screen;
    let widest = rects.iter().map(|r| r.2).max().unwrap_or(0) as usize;
    let tallest = rects.iter().map(|r| r.3).max().unwrap_or(0) as usize;
    let shm = Shm::new(&conn, widest * tallest * 4).context("shared memory")?;
    // Told when anything on the screen changes, and when the pointer's image does.
    let dmg = conn.generate_id()?;
    conn.damage_create(dmg, root, damage::ReportLevel::NON_EMPTY)?;
    conn.xfixes_select_cursor_input(root, xfixes::CursorNotifyMask::DISPLAY_CURSOR)?;
    conn.randr_select_input(root, randr::NotifyMask::SCREEN_CHANGE)?;
    conn.flush()?;
    send_cursor(&conn, cursor);
    let tick = Duration::from_micros(16_667);
    let mut next = Instant::now();
    let mut last_put = Instant::now() - Duration::from_secs(1);
    let mut dirty = true;
    // The window in use, as the window manager says it, looked at five
    // times a second (Follow Remote Window Focus).
    let atom = |name: &[u8]| -> Result<xproto::Atom> { Ok(conn.intern_atom(false, name)?.reply()?.atom) };
    let active = FocusAtoms {
        active: atom(b"_NET_ACTIVE_WINDOW")?,
        kind: atom(b"_NET_WM_WINDOW_TYPE")?,
        skipped: [atom(b"_NET_WM_WINDOW_TYPE_DESKTOP")?, atom(b"_NET_WM_WINDOW_TYPE_DOCK")?],
    };
    let mut focus_at = Instant::now() - Duration::from_secs(1);
    while alive.load(Ordering::Relaxed) {
        if focus_at.elapsed() >= Duration::from_millis(200) {
            focus_at = Instant::now();
            crate::follow::set_focus(active_window(&conn, root, &active));
        }
        while let Some(event) = conn.poll_for_event()? {
            match event {
                Event::DamageNotify(_) => dirty = true,
                Event::XfixesCursorNotify(_) => send_cursor(&conn, cursor),
                // The layout changed: ended, and taken again with the new one.
                Event::RandrScreenChangeNotify(_) => bail!("the screen layout changed"),
                _ => {}
            }
        }
        if dirty || last_put.elapsed() > Duration::from_millis(500) {
            if dirty {
                conn.damage_subtract(dmg, x11rb::NONE, x11rb::NONE)?;
                dirty = false;
            }
            for (i, (x, y, w, h)) in rects.iter().enumerate() {
                let (w, h) = (*w as usize, *h as usize);
                conn.shm_get_image(source, *x as i16, *y as i16, w as u16, h as u16, !0, ImageFormat::Z_PIXMAP.into(), shm.seg, 0)?
                    .reply()
                    .context("grabbing the screen")?;
                monitors[i].latest.put(Frame {
                    data: shm.bytes(w * h * 4).to_vec(),
                    width: w as u32,
                    height: h as u32,
                    stride: (w * 4) as i32,
                    captured: Instant::now(),
                    gpu: None,
                });
            }
            last_put = Instant::now();
        }
        // Where the pointer is, as fractions of the monitor it's on.
        if let Ok(p) = conn.query_pointer(root)?.reply() {
            let (px, py) = (i32::from(p.root_x), i32::from(p.root_y));
            if let Some((i, (x, y, w, h))) = rects.iter().enumerate().find(|(_, (x, y, w, h))| px >= *x && px < x + *w as i32 && py >= *y && py < y + *h as i32) {
                cursor.set_place(i as u32, f64::from(px - x) / f64::from(*w), f64::from(py - y) / f64::from(*h));
            }
        }
        next += tick;
        let now = Instant::now();
        if next > now {
            std::thread::sleep(next - now);
        } else {
            next = now;
        }
    }
    Ok(())
}

/// The atoms [active_window] reads: the window in use, a window's types,
/// and the types that aren't a window in use to follow.
struct FocusAtoms {
    active: xproto::Atom,
    kind: xproto::Atom,
    /// _NET_WM_WINDOW_TYPE_DESKTOP and _DOCK.
    skipped: [xproto::Atom; 2],
}

/// Whether a window of these _NET_WM_WINDOW_TYPEs is one to follow: not
/// the desktop (clicking it makes it the active window, and it spans every
/// monitor, so it would always mean Monitor 1) nor a panel or dock, as
/// Windows' Progman and WorkerW aren't followed.
fn followed_type(types: &[xproto::Atom], skipped: &[xproto::Atom; 2]) -> bool {
    !types.iter().any(|t| skipped.contains(t))
}

/// Where the window in use is on the root window (_NET_ACTIVE_WINDOW), its
/// frame's place and size; None with no window manager saying, no window
/// in use, one that's gone or unmapped, or the desktop or a panel.
fn active_window(conn: &RustConnection, root: xproto::Window, atoms: &FocusAtoms) -> Option<crate::follow::Rect> {
    let reply = conn.get_property(false, root, atoms.active, xproto::AtomEnum::WINDOW, 0, 1).ok()?.reply().ok()?;
    let window = reply.value32()?.next().filter(|w| *w != 0)?;
    if let Some(types) = conn.get_property(false, window, atoms.kind, xproto::AtomEnum::ATOM, 0, 16).ok().and_then(|c| c.reply().ok()) {
        let types: Vec<xproto::Atom> = types.value32().map(Iterator::collect).unwrap_or_default();
        if !followed_type(&types, &atoms.skipped) {
            return None;
        }
    }
    let attrs = conn.get_window_attributes(window).ok()?.reply().ok()?;
    if attrs.map_state != xproto::MapState::VIEWABLE {
        return None;
    }
    let geometry = conn.get_geometry(window).ok()?.reply().ok()?;
    let at = conn.translate_coordinates(window, root, 0, 0).ok()?.reply().ok()?;
    Some((i32::from(at.dst_x), i32::from(at.dst_y), u32::from(geometry.width), u32::from(geometry.height)))
}

fn send_cursor(conn: &RustConnection, cursor: &CursorSlot) {
    if let Some(shape) = conn.xfixes_get_cursor_image().ok().and_then(|c| c.reply().ok()).and_then(|r| shape_of(&r)) {
        cursor.set_cursor(Some(shape));
    }
}

/// The keyboard as the server has it, for typing a character by its keysym:
/// the key that makes it, or a spare one set to it for the moment.
struct Keyboard {
    min: u8,
    per: usize,
    map: Vec<u32>,
    /// A key borrowed for a keysym nothing else makes, and what it was.
    borrowed: Option<u8>,
    down: Vec<u8>,
}

impl Keyboard {
    fn new(conn: &RustConnection) -> Self {
        let setup = conn.setup();
        let (min, max) = (setup.min_keycode, setup.max_keycode);
        let reply = conn.get_keyboard_mapping(min, max - min + 1).ok().and_then(|c| c.reply().ok());
        let (per, map) = reply.map_or((0, Vec::new()), |r| (usize::from(r.keysyms_per_keycode), r.keysyms));
        Self { min, per, map, borrowed: None, down: Vec::new() }
    }

    /// The keycode and whether it needs Shift for [sym].
    fn find(&self, sym: u32) -> Option<(u8, bool)> {
        if self.per == 0 {
            return None;
        }
        self.map.chunks(self.per).enumerate().find_map(|(i, syms)| {
            syms.iter().position(|s| *s == sym).filter(|col| *col < 2).map(|col| (self.min + i as u8, col == 1))
        })
    }

    fn release_all(&mut self, conn: &RustConnection) {
        for code in std::mem::take(&mut self.down) {
            let _ = conn.xtest_fake_input(3, code, 0, x11rb::NONE, 0, 0, 0);
        }
        let _ = conn.flush();
    }
}

fn drive(
    conn: &RustConnection,
    root: u32,
    keys: &mut Keyboard,
    monitors: &[Monitor],
    view: &Mutex<View>,
    heard: &mut InputTally,
    ev: InputEvent,
) -> Result<()> {
    const KEY_PRESS: u8 = 2;
    const KEY_RELEASE: u8 = 3;
    const BUTTON_PRESS: u8 = 4;
    const BUTTON_RELEASE: u8 = 5;
    const MOTION: u8 = 6;
    let fake = |kind: u8, detail: u8, x: i16, y: i16| conn.xtest_fake_input(kind, detail, 0, root, x, y, 0).map(|_| ());
    match ev {
        InputEvent::Move { x, y } => {
            heard.moves += 1;
            let v = *view.lock().unwrap();
            let Some((node, px, py)) = locate(monitors, v, x, y) else { return Ok(()) };
            let Some(m) = monitors.iter().find(|m| m.node == node) else { return Ok(()) };
            heard.last = Some((node, px, py));
            fake(MOTION, 0, (f64::from(m.x) + px) as i16, (f64::from(m.y) + py) as i16)?;
        }
        InputEvent::MoveBy { dx, dy } => {
            heard.nudges += 1;
            // Relative: detail 1.
            fake(MOTION, 1, dx.round() as i16, dy.round() as i16)?;
        }
        InputEvent::Button { code, down } => {
            heard.clicks += u32::from(down);
            // Linux's BTN_LEFT, RIGHT, MIDDLE, SIDE, EXTRA to X's 1, 3, 2, 8, 9.
            let button = match code {
                0x110 => 1,
                0x111 => 3,
                0x112 => 2,
                0x113 => 8,
                0x114 => 9,
                _ => return Ok(()),
            };
            fake(if down { BUTTON_PRESS } else { BUTTON_RELEASE }, button, 0, 0)?;
        }
        InputEvent::Wheel { dx, dy } => {
            // X's wheel: buttons 4 and 5 (up, down), 6 and 7 (left, right).
            for (n, up, down) in [(dy, 4u8, 5u8), (dx, 6u8, 7u8)] {
                let button = if n < 0 { up } else { down };
                for _ in 0..n.unsigned_abs() {
                    fake(BUTTON_PRESS, button, 0, 0)?;
                    fake(BUTTON_RELEASE, button, 0, 0)?;
                }
            }
        }
        InputEvent::Key { code, down } => {
            heard.keys += u32::from(down);
            // evdev's codes are X's minus 8.
            let Ok(keycode) = u8::try_from(code + 8) else { return Ok(()) };
            fake(if down { KEY_PRESS } else { KEY_RELEASE }, keycode, 0, 0)?;
            if down {
                keys.down.push(keycode);
            } else {
                keys.down.retain(|k| *k != keycode);
            }
        }
        InputEvent::Keysym { sym, down } => {
            if !down {
                return Ok(());
            }
            let sym = u32::try_from(sym).unwrap_or(0);
            // A character: its key, with Shift if that's what makes it; one
            // nothing makes is put on a spare key for the moment.
            let (code, shift) = match keys.find(sym) {
                Some(found) => found,
                None => {
                    let spare = keys.min.max(8).saturating_add(keys.map.len().checked_div(keys.per.max(1)).unwrap_or(0) as u8);
                    let code = keys.borrowed.unwrap_or(spare.min(255));
                    conn.change_keyboard_mapping(1, code, 1, &[sym])?;
                    keys.borrowed = Some(code);
                    (code, false)
                }
            };
            if shift {
                fake(KEY_PRESS, 50, 0, 0)?; // left Shift (evdev 42 + 8)
            }
            fake(KEY_PRESS, code, 0, 0)?;
            fake(KEY_RELEASE, code, 0, 0)?;
            if shift {
                fake(KEY_RELEASE, 50, 0, 0)?;
            }
        }
        _ => {}
    }
    conn.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_desktop_and_panels_arent_a_window_to_follow() {
        let (desktop, dock, normal, dialog) = (101, 102, 103, 104);
        let skipped = [desktop, dock];
        assert!(followed_type(&[], &skipped), "no type said: an ordinary window");
        assert!(followed_type(&[normal], &skipped));
        assert!(followed_type(&[dialog, normal], &skipped));
        assert!(!followed_type(&[desktop], &skipped));
        assert!(!followed_type(&[dock], &skipped));
        assert!(!followed_type(&[normal, dock], &skipped));
    }

    fn entry(family: u16, host: &str, number: &str, data: &[u8]) -> Vec<u8> {
        let mut out = family.to_be_bytes().to_vec();
        for field in [host.as_bytes(), number.as_bytes(), b"MIT-MAGIC-COOKIE-1".as_slice(), data] {
            out.extend_from_slice(&(field.len() as u16).to_be_bytes());
            out.extend_from_slice(field);
        }
        out
    }

    #[test]
    fn the_cookie_for_a_display_is_found_in_an_authority_file() {
        let mut file = entry(256, "box", "1", &[1; 16]);
        file.extend(entry(256, "box", "0", &[7; 16]));
        let (name, data) = cookie(&file, "0").unwrap();
        assert_eq!(name, b"MIT-MAGIC-COOKIE-1");
        assert_eq!(data, vec![7; 16]);
        assert!(cookie(&file, "5").is_none());
        // An entry for any display (an empty number) serves.
        assert_eq!(cookie(&entry(65535, "", "", &[9; 16]), "3").unwrap().1, vec![9; 16]);
    }

    /// Blocking on a real X server (PERISCOPE_TEST_X11=<display>, an Xvfb
    /// of its own, never the desktop's): a key from its own keyboard
    /// reaches a window until it's blocked, then only this agent's (XTEST)
    /// do; Ctrl+Alt+Del on that keyboard takes it back, as does the block
    /// ending, and its keys reach the window again.
    #[test]
    #[ignore = "needs PERISCOPE_TEST_X11, an X server for tests"]
    fn blocking_keeps_the_keyboard_from_everything_but_this_agent() {
        use x11rb::protocol::xinput::{ConnectionExt as _, Device};
        use x11rb::wrapper::ConnectionExt as _;
        let display = std::env::var("PERISCOPE_TEST_X11").expect("PERISCOPE_TEST_X11");
        let (conn, screen) = connect(&display, None).unwrap();
        let root = conn.setup().roots[screen].root;
        // A window with the keyboard's focus, as an app's.
        let win = conn.generate_id().unwrap();
        conn.create_window(
            0,
            win,
            root,
            0,
            0,
            100,
            100,
            0,
            xproto::WindowClass::INPUT_OUTPUT,
            0,
            &xproto::CreateWindowAux::new().event_mask(xproto::EventMask::KEY_PRESS),
        )
        .unwrap();
        conn.map_window(win).unwrap();
        conn.sync().unwrap();
        conn.set_input_focus(xproto::InputFocus::POINTER_ROOT, win, x11rb::CURRENT_TIME).unwrap();
        conn.sync().unwrap();
        // The X server's own keyboard (not XTEST's), and how a key is faked
        // as if from it (XInput 1's device events, which XTEST takes).
        let keyboard = conn
            .xinput_xi_query_device(Device::ALL)
            .unwrap()
            .reply()
            .unwrap()
            .infos
            .into_iter()
            .find(|d| physical(d.type_, &d.name) == Some(true))
            .expect("a keyboard of the X server's own");
        let xi = conn.query_extension(b"XInputExtension").unwrap().reply().unwrap();
        let from_keyboard = |code: u8, down: bool| {
            conn.xtest_fake_input(xi.first_event + if down { 1 } else { 2 }, code, x11rb::CURRENT_TIME, root, 0, 0, keyboard.deviceid as u8).unwrap();
            conn.sync().unwrap();
        };
        const KEY_PRESS: u8 = 2;
        const KEY_RELEASE: u8 = 3;
        let from_agent = |code: u8| {
            conn.xtest_fake_input(KEY_PRESS, code, x11rb::CURRENT_TIME, root, 0, 0, 0).unwrap();
            conn.xtest_fake_input(KEY_RELEASE, code, x11rb::CURRENT_TIME, root, 0, 0, 0).unwrap();
            conn.sync().unwrap();
        };
        // Keys the window got since last asked.
        let got = || {
            std::thread::sleep(Duration::from_millis(150));
            let mut keys = Vec::new();
            while let Some(e) = conn.poll_for_event().unwrap() {
                if let Event::KeyPress(k) = e {
                    keys.push(k.detail);
                }
            }
            keys
        };
        const A: u8 = 38;
        const B: u8 = 56;
        let until = |want: &periscope_stream::wire::InputBlock| {
            let at = Instant::now();
            loop {
                if crate::block::take().contains(&crate::block::Said::State(want.clone())) {
                    return;
                }
                assert!(at.elapsed() < Duration::from_secs(5), "never {want:?}");
                std::thread::sleep(Duration::from_millis(10));
            }
        };
        use periscope_stream::wire::InputBlock;

        from_keyboard(A, true);
        from_keyboard(A, false);
        assert_eq!(got(), vec![A], "the keyboard's key reaches the window");

        // Blocked: its keys go nowhere; this agent's still do.
        crate::block::take();
        let stop = Arc::new(AtomicBool::new(false));
        let blocking = {
            let (display, stop) = (display.clone(), stop.clone());
            std::thread::spawn(move || block(&display, None, &stop, &AtomicBool::new(false)).unwrap())
        };
        until(&InputBlock::On);
        from_keyboard(A, true);
        from_keyboard(A, false);
        from_agent(B);
        assert_eq!(got(), vec![B], "only the agent's key while blocked");

        // Ctrl+Alt+Del on that keyboard: the person's again.
        for code in [37, 64, 119] {
            from_keyboard(code, true);
        }
        assert!(blocking.join().unwrap(), "Ctrl+Alt+Del ends it");
        for code in [119, 64, 37] {
            from_keyboard(code, false);
        }
        got();
        from_keyboard(A, true);
        from_keyboard(A, false);
        assert_eq!(got(), vec![A], "the keyboard works again after Ctrl+Alt+Del");

        // Blocked again, then let go as a viewer leaves (or the agent ends).
        let blocking = {
            let (display, stop) = (display.clone(), stop.clone());
            std::thread::spawn(move || block(&display, None, &stop, &AtomicBool::new(false)).unwrap())
        };
        until(&InputBlock::On);
        from_keyboard(A, true);
        from_keyboard(A, false);
        assert_eq!(got(), Vec::<u8>::new(), "blocked again");
        stop.store(true, Ordering::Relaxed);
        assert!(!blocking.join().unwrap());
        from_keyboard(A, true);
        from_keyboard(A, false);
        assert_eq!(got(), vec![A], "the keyboard works again once it's let go");
    }
}
