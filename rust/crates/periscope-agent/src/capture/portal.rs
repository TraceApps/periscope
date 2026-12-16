//! Screen capture on Linux: the desktop's ScreenCast portal (KDE, GNOME and
//! the rest) asks once which screen to share, then PipeWire delivers each
//! frame as the screen changes. The answer is kept (a restore token), so
//! the question isn't asked again.
//!
//! With input, it's the Remote Desktop portal instead, which shares the
//! screen and takes pointer and keyboard events for it, asked about once
//! the same way.
//!
//! Frames come as GPU buffers (DMA-BUFs) where the driver allows, and are
//! copied out of shared memory where not.

use std::os::fd::OwnedFd;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use ashpd::desktop::screencast::{
    CursorMode, OpenPipeWireRemoteOptions, Screencast, SelectSourcesOptions, SourceType,
    StartCastOptions,
};
use ashpd::desktop::remote_desktop::{
    Axis, DeviceType, KeyState, RemoteDesktop, SelectDevicesOptions, StartOptions,
};
use ashpd::desktop::{CreateSessionOptions, PersistMode};

use periscope_stream::wire::InputEvent;
use pipewire as pw;
use pw::spa;

use super::*;

/// The portal session behind a capture, which lives as long as it does.
///
/// Letting the screen go really lets it go: the streams stop and the
/// desktop hears the session is over, rather than keeping it open for a
/// program that's done with it, which left KDE unable to start another.
struct PortalSession {
    /// Stops the PipeWire streams.
    quit: Option<pw::channel::Sender<()>>,
    /// Ends the input task, which closes the desktop's session.
    stop: Option<tokio::sync::oneshot::Sender<()>>,
    task: Option<tokio::task::JoinHandle<()>>,
    // Kept alive: the portal session ends when these go. None for the
    // remote session, which runs on the agent's one portal runtime.
    _runtime: Option<tokio::runtime::Runtime>,
    _session: Box<dyn std::any::Any + Send>,
}

impl Drop for PortalSession {
    fn drop(&mut self) {
        if let Some(quit) = self.quit.take() {
            let _ = quit.send(());
        }
        if let Some(stop) = self.stop.take() {
            let _ = stop.send(());
        }
        if let Some(task) = self.task.take() {
            let _ = portal_runtime()
                .block_on(async { tokio::time::timeout(Duration::from_secs(2), task).await });
        }
    }
}

/// A capture's GPU side, on the PipeWire thread: the video processor, the
/// surfaces frames are converted into, and the compositor's buffers as
/// imported (it reuses a few, so each is imported once).
struct GpuCapture {
    gpu: &'static crate::gpu::Gpu,
    vpp: crate::gpu::Vpp,
    pool: Option<crate::gpu::Pool>,
    imports: std::collections::HashMap<(i64, u32, u32), crate::va::VASurfaceID>,
}

impl GpuCapture {
    fn new(gpu: &'static crate::gpu::Gpu) -> Result<Self> {
        Ok(Self {
            gpu,
            vpp: crate::gpu::Vpp::new(gpu)?,
            pool: None,
            imports: Default::default(),
        })
    }

    /// Converts the compositor's buffer to an NV12 surface of our own, and
    /// waits for the GPU, so the buffer can go back at once.
    fn frame(
        &mut self,
        fd: i64,
        size: (u32, u32),
        stride: u32,
        offset: u32,
        modifier: u64,
    ) -> Result<crate::gpu::GpuFrame> {
        let key = (fd, offset, stride);
        let src = match self.imports.get(&key) {
            Some(s) => *s,
            None => {
                let s = self
                    .gpu
                    .import_bgrx(fd as i32, size.0, size.1, stride, offset, modifier)?;
                self.imports.insert(key, s);
                s
            }
        };
        if self.pool.as_ref().is_none_or(|p| (p.width, p.height) != size) {
            self.pool = Some(crate::gpu::Pool::new(self.gpu, size.0, size.1)?);
        }
        let dst = self.pool.as_ref().unwrap().get()?;
        self.vpp.blit(
            src,
            size,
            dst.surface(),
            crate::gpu::Rect {
                x: 0,
                y: 0,
                w: size.0,
                h: size.1,
            },
        )?;
        self.gpu.sync(dst.surface())?;
        Ok(dst)
    }

    /// The compositor's buffers changed: forget the imports.
    fn forget(&mut self) {
        for (_, s) in self.imports.drain() {
            self.gpu.release(s);
        }
    }
}

impl Drop for GpuCapture {
    fn drop(&mut self) {
        self.forget();
    }
}

/// A pointer image from PipeWire's cursor metadata, as straight RGBA.
fn cursor_from_meta(cursor: &spa::buffer::meta::MetaCursor) -> Option<Option<periscope_stream::wire::CursorShape>> {
    if !cursor.is_valid() {
        return None;
    }
    // A cursor without a bitmap is a move only: the image stands.
    let bitmap = cursor.bitmap()?;
    let size = bitmap.size();
    if size.width == 0 || size.height == 0 {
        return Some(None);
    }
    let pixels = bitmap.bitmap_data()?;
    let stride = bitmap.stride().unsigned_abs() as usize;
    let (w, h) = (size.width as usize, size.height as usize);
    use spa::param::video::VideoFormat as F;
    // Where R, G, B and A sit in each pixel of this format.
    let order: [usize; 4] = match bitmap.format() {
        F::RGBA => [0, 1, 2, 3],
        F::BGRA => [2, 1, 0, 3],
        F::ARGB => [1, 2, 3, 0],
        F::ABGR => [3, 2, 1, 0],
        _ => return None,
    };
    let mut rgba = Vec::with_capacity(w * h * 4);
    for y in 0..h {
        let row = pixels.get(y * stride..y * stride + w * 4)?;
        for px in row.chunks_exact(4) {
            rgba.extend_from_slice(&[px[order[0]], px[order[1]], px[order[2]], px[order[3]]]);
        }
    }
    let hot = cursor.hotspot();
    Some(Some(periscope_stream::wire::CursorShape {
        width: w as u16,
        height: h as u16,
        hot_x: hot.x.clamp(0, w as i32 - 1) as u16,
        hot_y: hot.y.clamp(0, h as i32 - 1) as u16,
        rgba,
    }))
}

fn token_path(name: &str) -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(std::env::var("HOME").unwrap_or_default()).join(".config"));
    base.join("periscope-agent").join(name)
}

fn save_token(name: &str, token: &str) -> Result<()> {
    let path = token_path(name);
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    std::fs::write(path, token)?;
    Ok(())
}

/// Starts capturing each of [streams] (node, position, size) on one
/// PipeWire connection.
fn spawn_pipewire(
    fd: OwnedFd,
    streams: Vec<(u32, (i32, i32), (u32, u32))>,
    alive: Arc<AtomicBool>,
) -> Result<(Arc<Vec<Monitor>>, Arc<CursorSlot>, pw::channel::Sender<()>)> {
    let monitors: Vec<Monitor> = streams
        .into_iter()
        .map(|(node, (x, y), (width, height))| Monitor {
            node,
            x,
            y,
            width,
            height,
            latest: Arc::default(),
        })
        .collect();
    let cursor = Arc::new(CursorSlot::default());
    let sinks: Vec<(u32, Arc<Latest>)> =
        monitors.iter().map(|m| (m.node, m.latest.clone())).collect();
    let cursor_sink = cursor.clone();
    let (quit, quit_rx) = pw::channel::channel::<()>();
    std::thread::Builder::new()
        .name("pipewire".into())
        .spawn(move || {
            // Ended other than by being let go (the connection to PipeWire
            // failed, a stream did): the capture is over, so it's taken
            // again or the viewer is told, never left a still picture.
            let ended = run_pipewire(Some(fd), sinks, cursor_sink, quit_rx, alive.clone());
            if alive.swap(false, Ordering::Relaxed) {
                let why = match ended {
                    Err(e) => format!("the screen's stream stopped ({e:#})"),
                    Ok(()) => "the screen's stream stopped".to_owned(),
                };
                crate::capture::ended(why, false);
            } else if let Err(e) = ended {
                logln!("capture stopped: {e:#}");
            }
        })?;
    Ok((Arc::new(monitors), cursor, quit))
}

/// A stream's place and size, as the portal reports them.
fn placement(stream: &ashpd::desktop::screencast::Stream) -> (u32, (i32, i32), (u32, u32)) {
    let (w, h) = stream.size().unwrap_or((1920, 1080));
    (
        stream.pipe_wire_node_id(),
        stream.position().unwrap_or((0, 0)),
        (w.max(1) as u32, h.max(1) as u32),
    )
}

/// The screen with control of it: frames, plus a sender for the viewer's
/// pointer and keyboard.
/// The one runtime for the desktop's portals, for as long as the agent
/// runs. The portal library keeps a single connection to the desktop,
/// which lives on the runtime it was first made on: a runtime per capture,
/// dropped when the screen was let go, took that connection with it, and
/// every request after went unanswered.
fn portal_runtime() -> &'static tokio::runtime::Runtime {
    static RUNTIME: std::sync::OnceLock<tokio::runtime::Runtime> = std::sync::OnceLock::new();
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_name("portal")
            .enable_all()
            .build()
            .expect("a runtime for the desktop's portals")
    })
}

/// Set while the desktop may be asking someone at the computer to share it
/// (its portal's dialog): the stream gives that a minute (see taking.rs).
static ASKING: AtomicBool = AtomicBool::new(false);

pub(crate) fn asking() -> bool {
    ASKING.load(Ordering::Relaxed)
}

/// ASKING for as long as it's held, however the asking ends.
struct Asking;

impl Asking {
    fn now() -> Self {
        ASKING.store(true, Ordering::Relaxed);
        Asking
    }
}

impl Drop for Asking {
    fn drop(&mut self) {
        ASKING.store(false, Ordering::Relaxed);
    }
}

/// Whether there's a session bus to reach the desktop's portals on: its
/// address, or the socket where it would be. Without one, every portal
/// call fails, so there's nothing to wait for.
fn session_bus() -> bool {
    if std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some_and(|a| !a.is_empty()) {
        return true;
    }
    let runtime = std::env::var_os("XDG_RUNTIME_DIR").map(std::path::PathBuf::from).unwrap_or_else(|| {
        // SAFETY: plain query.
        std::path::PathBuf::from(format!("/run/user/{}", unsafe { libc::getuid() }))
    });
    runtime.join("bus").exists()
}

pub fn start_remote() -> Result<Capture> {
    anyhow::ensure!(session_bus(), "there's no desktop session to ask for the screen (no session bus: the agent isn't running in someone's desktop session)");
    let runtime = portal_runtime();
    // A minute, for someone at the computer to answer if the desktop asks.
    let asked = runtime.block_on(async { tokio::time::timeout(Duration::from_secs(60), async {
        let desktop = RemoteDesktop::new().await.context("no Remote Desktop portal")?;
        let screencast = Screencast::new().await.context("no ScreenCast portal")?;
        let session = desktop.create_session(CreateSessionOptions::default()).await?;
        // A new name: the choice now is monitor by monitor, so an older
        // saved answer (one screen, or all as one) is asked again once.
        let token = std::fs::read_to_string(token_path("remote-desktop-monitors")).ok();
        desktop
            .select_devices(
                &session,
                SelectDevicesOptions::default()
                    .set_devices(DeviceType::Keyboard | DeviceType::Pointer)
                    .set_persist_mode(PersistMode::ExplicitlyRevoked)
                    .set_restore_token(token.as_deref()),
            )
            .await?;
        screencast
            .select_sources(
                &session,
                SelectSourcesOptions::default()
                    // The pointer comes beside the picture, not in it: the
                    // viewer draws it where it points, with no wait for a frame.
                    .set_cursor_mode(CursorMode::Metadata)
                    .set_sources(Some(SourceType::Monitor.into()))
                    // Each monitor its own stream, so a viewer can pick one.
                    .set_multiple(true),
            )
            .await?;
        let asking = Asking::now();
        let selected = desktop
            .start(&session, None, StartOptions::default())
            .await?
            .response()
            .context("remote control wasn't allowed")?;
        drop(asking);
        if let Some(token) = selected.restore_token() {
            save_token("remote-desktop-monitors", token)?;
        }
        let mut streams: Vec<_> = selected.streams().iter().map(placement).collect();
        if streams.is_empty() {
            anyhow::bail!("no screen was chosen");
        }
        // Left to right, then top to bottom: Monitor 1 is the leftmost.
        streams.sort_by_key(|(_, (x, y), _)| (*x, *y));
        let fd = screencast
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((desktop, session, fd, streams))
    }).await });
    let (desktop, session, fd, streams) = asked.map_err(|_| {
        anyhow::anyhow!("the desktop didn't answer (is it asking at the computer?)")
    })??;

    for (i, (node, (x, y), (w, h))) in streams.iter().enumerate() {
        logln!("monitor {}: {w}x{h} at {x},{y} (node {node})", i + 1);
    }
    let alive = Arc::new(AtomicBool::new(true));
    let (monitors, cursor, quit) = spawn_pipewire(fd, streams, alive.clone())?;
    let view = Arc::new(Mutex::new(View::All));
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    let (stop, mut stopped) = tokio::sync::oneshot::channel::<()>();
    let (task_monitors, task_view) = (monitors.clone(), view.clone());
    let virtual_display = Arc::new(Mutex::new(None));
    let task_virtual = virtual_display.clone();
    let alive_task = alive.clone();
    // Portal calls go one after another, in order, on the runtime; the
    // session lives as long as this task, which also hears when the desktop
    // ends it.
    let task = runtime.spawn(async move {
        use futures_util::StreamExt;
        let mut heard = InputTally::default();
        let mut closed = match session.receive_closed().await {
            Ok(stream) => Some(Box::pin(stream)),
            Err(_) => None,
        };
        let mut held = None;
        loop {
            let ev = if let Some(ev) = held.take() { ev } else { tokio::select! {
                ev = rx.recv() => match ev {
                    Some(ev) => ev,
                    None => break,
                },
                _ = &mut stopped => break,
                _ = async {
                    match closed.as_mut() {
                        Some(c) => { c.next().await; }
                        None => std::future::pending::<()>().await,
                    }
                } => {
                    logln!("the desktop ended the remote session");
                    // The person at the computer pressed Stop (or krdp took
                    // KDE's one remote session): the viewer is told, and the
                    // screen isn't taken straight back, which the remembered
                    // permission would let happen without asking.
                    if alive_task.load(Ordering::Relaxed) {
                        crate::capture::ended("sharing was stopped at the computer, or another remote session took it over".to_owned(), true);
                    }
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            } };
            let ev = crate::capture::fold_moves(ev, &mut rx, &mut held);
            let result = match ev {
                InputEvent::Move { x, y } => {
                    let view = *task_view.lock().unwrap();
                    heard.moves += 1;
                    if point_virtual(&task_virtual, task_monitors.len(), view, x, y) {
                        heard.to_virtual = true;
                        heard.report(&task_monitors);
                        continue;
                    }
                    let Some((node, px, py)) = locate(&task_monitors, view, x, y) else {
                        continue;
                    };
                    (heard.last, heard.to_virtual) = (Some((node, px, py)), false);
                    heard.report(&task_monitors);
                    desktop
                        .notify_pointer_motion_absolute(&session, node, px, py, Default::default())
                        .await
                }
                InputEvent::MoveBy { dx, dy } => {
                    heard.nudges += 1;
                    desktop.notify_pointer_motion(&session, dx, dy, Default::default()).await
                }
                InputEvent::Button { code, down } => {
                    heard.clicks += u32::from(down);
                    desktop
                        .notify_pointer_button(&session, code, key_state(down), Default::default())
                        .await
                }
                InputEvent::Wheel { dx, dy } => {
                    let mut r = Ok(());
                    if dy != 0 {
                        r = desktop
                            .notify_pointer_axis_discrete(&session, Axis::Vertical, dy, Default::default())
                            .await;
                    }
                    if dx != 0 && r.is_ok() {
                        r = desktop
                            .notify_pointer_axis_discrete(&session, Axis::Horizontal, dx, Default::default())
                            .await;
                    }
                    r
                }
                InputEvent::Key { code, down } => {
                    heard.keys += u32::from(down);
                    desktop
                        .notify_keyboard_keycode(&session, code, key_state(down), Default::default())
                        .await
                }
                InputEvent::Keysym { sym, down } => {
                    desktop
                        .notify_keyboard_keysym(&session, sym, key_state(down), Default::default())
                        .await
                }
                // A person's own agent can't block the keyboard and mouse
                // (block::possible says so; said all the same if asked).
                InputEvent::BlockInput(on) => {
                    if on {
                        crate::block::said(periscope_stream::wire::InputBlock::Refused(crate::block::NOT_HERE.to_owned()));
                    }
                    continue;
                }
                // The streaming loop's to handle, not the desktop's.
                InputEvent::Privacy(_)
                | InputEvent::ShowMonitor(_)
                | InputEvent::ViewerStats(_)
                | InputEvent::MaxRate(_)
                | InputEvent::MaxBitrate(_)
                | InputEvent::Paused(_)
                | InputEvent::Sound(_)
                | InputEvent::DisplaySize { .. }
                | InputEvent::VirtualDisplay(_)
                | InputEvent::Leaving(_)
                | InputEvent::LockOnLeave(_)
                | InputEvent::Chat { .. }
                | InputEvent::ChatAck(_)
                | InputEvent::ChatSeen(_)
                | InputEvent::ChatTyping(_)
                | InputEvent::Note { .. }
                | InputEvent::GameMode(_)
                | InputEvent::CodecPref(_)
                | InputEvent::Recording(_)
                // A phone's buttons: nothing on a computer.
                | InputEvent::Nav(_)
                | InputEvent::Point { .. }
                | InputEvent::PointGone
                | InputEvent::Together(_)
                // Drawn on the layer (see serve.rs), never input.
                | InputEvent::Draw(_)
                | InputEvent::Gamepad { .. }
                | InputEvent::GamepadGone(_)
                | InputEvent::Pen { .. }
                | InputEvent::Pair(_)
                | InputEvent::Once(_)
                | InputEvent::Password { .. }
                | InputEvent::OneTime(_)
                | InputEvent::PairKey(_)
                | InputEvent::PairProof(_) => continue,
            };
            heard.report(&task_monitors);
            if let Err(e) = result {
                logln!("input refused: {e}");
                if e.to_string().contains("Invalid session") {
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            }
        }
        // Done with it: the desktop is told, unless it ended it itself.
        if alive_task.swap(false, Ordering::Relaxed) {
            let _ = session.close().await;
        }
    });

    // The portal says where the pointer is (its streams' metadata), not
    // which window is in use: Wayland keeps that to the compositor.
    crate::follow::set_able(true, false);
    Ok(Capture {
        monitors,
        cursor,
        view,
        input: Some(tx),
        virtual_display,
        alive,
        _session: Box::new(PortalSession {
            quit: Some(quit),
            stop: Some(stop),
            task: Some(task),
            _runtime: None,
            _session: Box::new(()),
        }),
    })
}

fn key_state(down: bool) -> KeyState {
    if down { KeyState::Pressed } else { KeyState::Released }
}

pub fn start() -> Result<Capture> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    let (session, fd, stream) = runtime.block_on(async {
        let proxy = Screencast::new().await.context("no ScreenCast portal")?;
        let session = proxy.create_session(CreateSessionOptions::default()).await?;
        let token = std::fs::read_to_string(token_path("screencast-token")).ok();
        proxy
            .select_sources(
                &session,
                SelectSourcesOptions::default()
                    .set_cursor_mode(CursorMode::Embedded)
                    .set_sources(Some(SourceType::Monitor.into()))
                    .set_multiple(false)
                    .set_persist_mode(PersistMode::ExplicitlyRevoked)
                    .set_restore_token(token.as_deref()),
            )
            .await?;
        let streams = proxy
            .start(&session, None, StartCastOptions::default())
            .await?
            .response()
            .context("screen sharing wasn't allowed")?;
        if let Some(token) = streams.restore_token() {
            save_token("screencast-token", token)?;
        }
        let stream = streams
            .streams()
            .first()
            .context("no screen was chosen")?
            .clone();
        let fd = proxy
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((session, fd, placement(&stream)))
    })?;

    let alive = Arc::new(AtomicBool::new(true));
    let (monitors, cursor, quit) = spawn_pipewire(fd, vec![stream], alive.clone())?;
    // The portal says where the pointer is (its streams' metadata), not
    // which window is in use: Wayland keeps that to the compositor.
    crate::follow::set_able(true, false);
    Ok(Capture {
        monitors,
        cursor,
        view: Arc::new(Mutex::new(View::All)),
        input: None,
        virtual_display: Arc::default(),
        alive,
        _session: Box::new(PortalSession {
            quit: Some(quit),
            stop: None,
            task: None,
            _runtime: Some(runtime),
            _session: Box::new(session),
        }),
    })
}

struct StreamState {
    node: u32,
    format: spa::param::video::VideoInfoRaw,
    sink: Arc<Latest>,
    cursor: Arc<CursorSlot>,
    gpu: Option<GpuCapture>,
    /// The capture's: false once this stream has failed.
    alive: Arc<AtomicBool>,
    /// The graphics card's buffers that couldn't be read, one after another.
    gpu_misses: u32,
}

/// The graphics card's buffers that can't be read in a row before the
/// capture asks for shared memory instead (taken again without them).
const GPU_GIVE_UP: u32 = 30;

/// Set once the graphics card's buffers couldn't be read: every capture
/// after asks for shared memory only (AGENT_NO_DMABUF, found out).
static NO_DMABUF: AtomicBool = AtomicBool::new(false);

/// A stream's GPU buffer that couldn't be read: past [GPU_GIVE_UP] in a row,
/// the capture ends, to be taken again in shared memory, rather than show
/// nothing for good.
fn gpu_missed(state: &mut StreamState, why: &str) {
    state.gpu_misses += 1;
    if state.gpu_misses <= 3 {
        logln!("GPU frame failed: {why}");
    }
    if state.gpu_misses < GPU_GIVE_UP {
        return;
    }
    NO_DMABUF.store(true, Ordering::Relaxed);
    if state.alive.swap(false, Ordering::Relaxed) {
        crate::capture::ended(format!("the graphics card's picture couldn't be read ({why}); taking it again in memory"), false);
    }
}

/// The Meta param that asks for cursor metadata big enough for a
/// [CURSOR_MAX]-square pointer.
fn cursor_meta_param() -> Option<Vec<u8>> {
    use spa::pod::{Object, Property, PropertyFlags, Value};
    let size = std::mem::size_of::<spa::sys::spa_meta_cursor>()
        + std::mem::size_of::<spa::sys::spa_meta_bitmap>()
        + (CURSOR_MAX * CURSOR_MAX * 4) as usize;
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_ParamMeta,
        id: spa::sys::SPA_PARAM_Meta,
        properties: vec![
            Property {
                key: spa::sys::SPA_PARAM_META_type,
                flags: PropertyFlags::empty(),
                value: Value::Id(spa::utils::Id(spa::sys::SPA_META_Cursor)),
            },
            Property {
                key: spa::sys::SPA_PARAM_META_size,
                flags: PropertyFlags::empty(),
                value: Value::Int(size as i32),
            },
        ],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// Buffers of GPU memory (DMA-BUFs), for a format with a modifier.
fn dmabuf_buffers_param() -> Option<Vec<u8>> {
    use spa::pod::{Object, Property, PropertyFlags, Value};
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_ParamBuffers,
        id: spa::sys::SPA_PARAM_Buffers,
        properties: vec![Property {
            key: spa::sys::SPA_PARAM_BUFFERS_dataType,
            flags: PropertyFlags::empty(),
            value: Value::Int(1 << spa::sys::SPA_DATA_DmaBuf),
        }],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// The format asking for GPU buffers in the plain (linear) layout, which
/// VAAPI can take straight in: BGRx with a modifier.
fn dmabuf_format_param() -> Option<Vec<u8>> {
    use spa::pod::{ChoiceValue, Object, Property, PropertyFlags, Value};
    use spa::utils::{Choice, ChoiceEnum, ChoiceFlags, Fraction, Id, Rectangle};
    let object = Object {
        type_: spa::sys::SPA_TYPE_OBJECT_Format,
        id: spa::sys::SPA_PARAM_EnumFormat,
        properties: vec![
            Property {
                key: spa::sys::SPA_FORMAT_mediaType,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_MEDIA_TYPE_video)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_mediaSubtype,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_MEDIA_SUBTYPE_raw)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_format,
                flags: PropertyFlags::empty(),
                value: Value::Id(Id(spa::sys::SPA_VIDEO_FORMAT_BGRx)),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_modifier,
                flags: PropertyFlags::MANDATORY,
                value: Value::Long(0),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_size,
                flags: PropertyFlags::empty(),
                value: Value::Choice(ChoiceValue::Rectangle(Choice(
                    ChoiceFlags::empty(),
                    ChoiceEnum::Range {
                        default: Rectangle { width: 1920, height: 1080 },
                        min: Rectangle { width: 1, height: 1 },
                        max: Rectangle { width: 8192, height: 8192 },
                    },
                ))),
            },
            Property {
                key: spa::sys::SPA_FORMAT_VIDEO_framerate,
                flags: PropertyFlags::empty(),
                value: Value::Choice(ChoiceValue::Fraction(Choice(
                    ChoiceFlags::empty(),
                    // As many as the monitor makes: the desktop's own
                    // limit is its refresh rate.
                    ChoiceEnum::Range {
                        default: Fraction { num: 360, denom: 1 },
                        min: Fraction { num: 0, denom: 1 },
                        max: Fraction { num: 360, denom: 1 },
                    },
                ))),
            },
        ],
    };
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &Value::Object(object))
        .ok()
        .map(|(c, _)| c.into_inner())
}

/// Frames from [sinks]' nodes, through the portal's PipeWire connection
/// ([fd]) or the desktop's own (None: a virtual display's).
pub(crate) fn run_pipewire(
    fd: Option<OwnedFd>,
    sinks: Vec<(u32, Arc<Latest>)>,
    cursor: Arc<CursorSlot>,
    quit: pw::channel::Receiver<()>,
    alive: Arc<AtomicBool>,
) -> Result<()> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None)?;
    // Told to stop (the capture was let go): the loop ends, and the streams
    // with it.
    let _quit = quit.attach(mainloop.loop_(), {
        let mainloop = mainloop.clone();
        move |()| mainloop.quit()
    });
    let context = pw::context::ContextRc::new(&mainloop, None)?;
    let core = match fd {
        Some(fd) => context.connect_fd_rc(fd, None)?,
        None => context.connect_rc(None)?,
    };
    // Kept for as long as the loop runs: dropping them stops the streams.
    let mut kept = Vec::new();
    for (node, sink) in sinks {
        kept.push(connect_stream(&core, node, sink, cursor.clone(), alive.clone())?);
    }
    mainloop.run();
    drop(kept);
    Ok(())
}

type Connected<'c> = (
    pw::stream::StreamBox<'c>,
    pw::stream::StreamListener<StreamState>,
);

fn connect_stream<'c>(
    core: &'c pw::core::CoreRc,
    node: u32,
    sink: Arc<Latest>,
    cursor: Arc<CursorSlot>,
    alive: Arc<AtomicBool>,
) -> Result<Connected<'c>> {
    let stream = pw::stream::StreamBox::new(
        &core,
        "periscope-agent",
        pw::properties::properties! {
            *pw::keys::MEDIA_TYPE => "Video",
            *pw::keys::MEDIA_CATEGORY => "Capture",
            *pw::keys::MEDIA_ROLE => "Screen",
        },
    )?;
    let state = StreamState {
        node,
        format: Default::default(),
        sink,
        cursor,
        gpu: None,
        alive,
        gpu_misses: 0,
    };
    let listener = stream
        .add_local_listener_with_user_data(state)
        // A stream the desktop or PipeWire has failed (or disconnected
        // under it) delivers nothing more: the capture is over, so it's
        // taken again (or the viewer told) rather than left a still or black
        // picture.
        .state_changed(|_, state, old, new| {
            let failed = match &new {
                pw::stream::StreamState::Error(why) => Some(format!("the screen's stream failed ({why})")),
                pw::stream::StreamState::Unconnected if !matches!(old, pw::stream::StreamState::Unconnected) => Some("the screen's stream was disconnected".to_owned()),
                _ => None,
            };
            if let Some(why) = failed
                && state.alive.swap(false, Ordering::Relaxed)
            {
                crate::capture::ended(why, false);
            }
        })
        .param_changed(|stream, state, id, param| {
            let Some(param) = param else { return };
            if id != spa::param::ParamType::Format.as_raw() {
                return;
            }
            let parsed = state.format.parse(param).is_ok();
            // New buffers may come with the new format.
            if let Some(g) = state.gpu.as_mut() {
                g.forget();
            }
            let dmabuf = parsed
                && state
                    .format
                    .flags()
                    .contains(spa::param::video::VideoFlags::MODIFIER);
            // Ask for the pointer as metadata on each buffer, and for GPU
            // buffers when the format came with a modifier.
            let meta = cursor_meta_param();
            let buffers = dmabuf.then(dmabuf_buffers_param).flatten();
            let pods: Vec<&spa::pod::Pod> = [meta.as_deref(), buffers.as_deref()]
                .into_iter()
                .flatten()
                .filter_map(spa::pod::Pod::from_bytes)
                .collect();
            let mut params = pods;
            let _ = stream.update_params(&mut params);
            if dmabuf {
                logln!("GPU buffers, modifier {:#x}", state.format.modifier());
            }
            if parsed {
                let max = state.format.max_framerate();
                let rate = if max.denom > 0 { max.num.div_ceil(max.denom) } else { 0 };
                state.sink.rate.store(rate, Ordering::Relaxed);
                let size = state.format.size();
                logln!(
                    "capturing {}x{} {:?} at up to {}/{} fps",
                    size.width,
                    size.height,
                    state.format.format(),
                    state.format.max_framerate().num,
                    state.format.max_framerate().denom
                );
            }
        })
        .process(|stream, state| {
            let Some(mut buffer) = stream.dequeue_buffer() else { return };
            if let Some(meta) = buffer.find_meta::<spa::buffer::meta::MetaCursor>() {
                // Only the monitor the pointer is on reports it.
                if meta.is_valid() {
                    let p = meta.position();
                    *state.cursor.at.lock().unwrap() = Some((state.node, p.x, p.y));
                    // In the stream's pixels, which a scaled monitor has
                    // more of than its size on the desktop.
                    let size = state.format.size();
                    if size.width > 0 && size.height > 0 {
                        state.cursor.set_place(
                            state.node,
                            f64::from(p.x) / f64::from(size.width),
                            f64::from(p.y) / f64::from(size.height),
                        );
                    }
                }
                if let Some(shape) = cursor_from_meta(meta) {
                    state.cursor.set_cursor(shape);
                }
            }
            let datas = buffer.datas_mut();
            let Some(data) = datas.first_mut() else { return };
            // A pointer move with no new picture: KDE sends the cursor on a
            // buffer marked as holding nothing. Taking it as a frame would
            // send the same picture again for every move.
            if data.chunk().flags().contains(spa::buffer::ChunkFlags::CORRUPTED) {
                state.sink.count_cursor_only();
                return;
            }
            if data.type_() == spa::buffer::DataType::DmaBuf {
                let Some(gpu) = crate::gpu::gpu() else {
                    state.sink.count_only();
                    return;
                };
                if state.gpu.is_none() {
                    match GpuCapture::new(gpu) {
                        Ok(g) => state.gpu = Some(g),
                        Err(e) => {
                            gpu_missed(state, &format!("no GPU capture: {e:#}"));
                            return;
                        }
                    }
                }
                let size = state.format.size();
                let (w, h) = (size.width, size.height);
                let chunk = data.chunk();
                let (offset, stride) = (chunk.offset(), chunk.stride().unsigned_abs());
                let fd = data.fd() as i64;
                let modifier = state.format.modifier();
                match state.gpu.as_mut().unwrap().frame(fd, (w, h), stride, offset, modifier) {
                    Ok(frame) => {
                        state.gpu_misses = 0;
                        state.sink.put(Frame {
                        data: Vec::new(),
                        width: w,
                        height: h,
                        stride: 0,
                        captured: Instant::now(),
                        gpu: Some(vec![crate::gpu::Placed {
                            frame: Arc::new(frame),
                            size: (w, h),
                            at: (0, 0),
                        }]),
                        })
                    }
                    Err(e) => {
                        gpu_missed(state, &format!("{e:#}"));
                    }
                }
                return;
            }
            let chunk = data.chunk();
            let (offset, size, stride) = (
                chunk.offset() as usize,
                chunk.size() as usize,
                chunk.stride(),
            );
            let size_info = state.format.size();
            let Some(bytes) = data.data() else { return };
            if size == 0 || offset + size > bytes.len() {
                return;
            }
            state.sink.put(Frame {
                data: bytes[offset..offset + size].to_vec(),
                width: size_info.width,
                height: size_info.height,
                stride,
                captured: Instant::now(),
                gpu: None,
            });
        })
        .register()?;

    let format = spa::pod::object!(
        spa::utils::SpaTypes::ObjectParamFormat,
        spa::param::ParamType::EnumFormat,
        spa::pod::property!(
            spa::param::format::FormatProperties::MediaType,
            Id,
            spa::param::format::MediaType::Video
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::MediaSubtype,
            Id,
            spa::param::format::MediaSubtype::Raw
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoFormat,
            Choice,
            Enum,
            Id,
            spa::param::video::VideoFormat::BGRx,
            spa::param::video::VideoFormat::BGRx,
            spa::param::video::VideoFormat::BGRA
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoSize,
            Choice,
            Range,
            Rectangle,
            spa::utils::Rectangle {
                width: 1920,
                height: 1080
            },
            spa::utils::Rectangle {
                width: 1,
                height: 1
            },
            spa::utils::Rectangle {
                width: 8192,
                height: 8192
            }
        ),
        spa::pod::property!(
            spa::param::format::FormatProperties::VideoFramerate,
            Choice,
            Range,
            Fraction,
            spa::utils::Fraction { num: 360, denom: 1 },
            spa::utils::Fraction { num: 0, denom: 1 },
            spa::utils::Fraction { num: 360, denom: 1 }
        ),
    );
    let bytes: Vec<u8> = spa::pod::serialize::PodSerializer::serialize(
        std::io::Cursor::new(Vec::new()),
        &spa::pod::Value::Object(format),
    )
    .map_err(|e| anyhow::anyhow!("{e:?}"))?
    .0
    .into_inner();
    // GPU buffers first, where this machine's GPU can take them (see
    // crate::gpu), shared memory after. AGENT_NO_DMABUF=1 forces memory.
    let gpu = (std::env::var_os("AGENT_NO_DMABUF").is_none() && !NO_DMABUF.load(Ordering::Relaxed) && crate::gpu::gpu().is_some())
        .then(dmabuf_format_param)
        .flatten();
    let mut params: Vec<&spa::pod::Pod> = gpu
        .as_deref()
        .and_then(spa::pod::Pod::from_bytes)
        .into_iter()
        .collect();
    params.push(spa::pod::Pod::from_bytes(&bytes).context("format")?);
    stream.connect(
        spa::utils::Direction::Input,
        Some(node),
        pw::stream::StreamFlags::AUTOCONNECT | pw::stream::StreamFlags::MAP_BUFFERS,
        &mut params,
    )?;
    Ok((stream, listener))
}
