//! Screen capture on Linux: the desktop's ScreenCast portal (KDE, GNOME and
//! the rest) asks once which screen to share, then PipeWire delivers each
//! frame as the screen changes. The answer is kept (a restore token), so
//! the question isn't asked again.
//!
//! With input, it's the Remote Desktop portal instead, which shares the
//! screen and takes pointer and keyboard events for it, asked about once
//! the same way.
//!
//! Frames are copied out of shared memory for now; taking them as DMA-BUFs
//! straight into the encoder, with no copy, comes later.

use std::os::fd::OwnedFd;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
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

/// One captured frame: BGRx, [stride] bytes a row.
pub struct Frame {
    pub data: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub stride: i32,
    /// When PipeWire handed it over.
    pub captured: Instant,
}

/// The newest frame, replaced as new ones come: the encoder always takes
/// the latest and never works through a backlog. Also the pointer's image,
/// which comes as metadata beside the frames rather than drawn into them.
#[derive(Default)]
pub struct Latest {
    slot: Mutex<Option<Frame>>,
    ready: Condvar,
    /// The pointer's image and a count that goes up when it changes.
    cursor: Mutex<(u64, Option<periscope_stream::wire::CursorShape>)>,
}

impl Latest {
    /// Waits up to [timeout] for a frame newer than the last one taken.
    pub fn take(&self, timeout: Duration) -> Option<Frame> {
        let guard = self.slot.lock().unwrap();
        let (mut guard, _) = self
            .ready
            .wait_timeout_while(guard, timeout, |f| f.is_none())
            .unwrap();
        guard.take()
    }

    fn put(&self, frame: Frame) {
        *self.slot.lock().unwrap() = Some(frame);
        self.ready.notify_one();
    }

    /// The pointer's image if it changed since [seen], with its new count.
    pub fn cursor_since(&self, seen: u64) -> Option<(u64, Option<periscope_stream::wire::CursorShape>)> {
        let c = self.cursor.lock().unwrap();
        (c.0 != seen).then(|| (c.0, c.1.clone()))
    }

    fn set_cursor(&self, shape: Option<periscope_stream::wire::CursorShape>) {
        let mut c = self.cursor.lock().unwrap();
        c.0 += 1;
        c.1 = shape;
        // The pointer can change on a still screen; wake the encoder loop.
        self.ready.notify_one();
    }
}

/// The largest pointer image asked for, each way.
const CURSOR_MAX: u32 = 256;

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

/// A running capture; frames arrive in [latest] until it's dropped.
pub struct Capture {
    pub latest: Arc<Latest>,
    /// Where a viewer's input goes, when the capture was started with it.
    pub input: Option<tokio::sync::mpsc::UnboundedSender<InputEvent>>,
    /// False once the desktop has ended the session. KDE keeps one remote
    /// session at a time, so another (krdp, say) taking over ends this one.
    alive: Arc<AtomicBool>,
    // Kept alive: the portal session ends when these go.
    _runtime: tokio::runtime::Runtime,
    _session: Box<dyn std::any::Any>,
}

impl Capture {
    pub fn alive(&self) -> bool {
        self.alive.load(Ordering::Relaxed)
    }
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

fn spawn_pipewire(fd: OwnedFd, node: u32) -> Result<Arc<Latest>> {
    let latest = Arc::new(Latest::default());
    let sink = latest.clone();
    std::thread::Builder::new()
        .name("pipewire".into())
        .spawn(move || {
            if let Err(e) = run_pipewire(fd, node, sink) {
                eprintln!("capture stopped: {e:#}");
            }
        })?;
    Ok(latest)
}

/// The screen with control of it: frames, plus a sender for the viewer's
/// pointer and keyboard.
pub fn start_remote() -> Result<Capture> {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()?;
    let (desktop, session, fd, node, size) = runtime.block_on(async {
        let desktop = RemoteDesktop::new().await.context("no Remote Desktop portal")?;
        let screencast = Screencast::new().await.context("no ScreenCast portal")?;
        let session = desktop.create_session(CreateSessionOptions::default()).await?;
        let token = std::fs::read_to_string(token_path("remote-desktop-token")).ok();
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
                    .set_multiple(false),
            )
            .await?;
        let selected = desktop
            .start(&session, None, StartOptions::default())
            .await?
            .response()
            .context("remote control wasn't allowed")?;
        if let Some(token) = selected.restore_token() {
            save_token("remote-desktop-token", token)?;
        }
        let stream = selected
            .streams()
            .first()
            .context("no screen was chosen")?
            .clone();
        let fd = screencast
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((desktop, session, fd, stream.pipe_wire_node_id(), stream.size()))
    })?;

    let latest = spawn_pipewire(fd, node)?;
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<InputEvent>();
    let (w, h) = size.map(|(w, h)| (w as f64, h as f64)).unwrap_or((1920.0, 1080.0));
    let alive = Arc::new(AtomicBool::new(true));
    let alive_task = alive.clone();
    // Portal calls go one after another, in order, on the runtime; the
    // session lives as long as this task, which also hears when the desktop
    // ends it.
    runtime.spawn(async move {
        use futures_util::StreamExt;
        let mut closed = match session.receive_closed().await {
            Ok(stream) => Some(Box::pin(stream)),
            Err(_) => None,
        };
        loop {
            let ev = tokio::select! {
                ev = rx.recv() => match ev {
                    Some(ev) => ev,
                    None => break,
                },
                _ = async {
                    match closed.as_mut() {
                        Some(c) => { c.next().await; }
                        None => std::future::pending::<()>().await,
                    }
                } => {
                    eprintln!("the desktop ended the remote session");
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            };
            let result = match ev {
                InputEvent::Move { x, y } => {
                    desktop
                        .notify_pointer_motion_absolute(&session, node, x * w, y * h, Default::default())
                        .await
                }
                InputEvent::Button { code, down } => {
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
                    desktop
                        .notify_keyboard_keycode(&session, code, key_state(down), Default::default())
                        .await
                }
                InputEvent::Keysym { sym, down } => {
                    desktop
                        .notify_keyboard_keysym(&session, sym, key_state(down), Default::default())
                        .await
                }
            };
            if let Err(e) = result {
                eprintln!("input refused: {e}");
                if e.to_string().contains("Invalid session") {
                    alive_task.store(false, Ordering::Relaxed);
                    break;
                }
            }
        }
    });

    Ok(Capture {
        latest,
        input: Some(tx),
        alive,
        _runtime: runtime,
        _session: Box::new(()),
    })
}

fn key_state(down: bool) -> KeyState {
    if down { KeyState::Pressed } else { KeyState::Released }
}

pub fn start() -> Result<Capture> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    let (session, fd, node) = runtime.block_on(async {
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
        anyhow::Ok((session, fd, stream.pipe_wire_node_id()))
    })?;

    let latest = spawn_pipewire(fd, node)?;
    Ok(Capture {
        latest,
        input: None,
        alive: Arc::new(AtomicBool::new(true)),
        _runtime: runtime,
        _session: Box::new(session),
    })
}

struct StreamState {
    format: spa::param::video::VideoInfoRaw,
    sink: Arc<Latest>,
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

fn run_pipewire(fd: OwnedFd, node: u32, sink: Arc<Latest>) -> Result<()> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None)?;
    let context = pw::context::ContextRc::new(&mainloop, None)?;
    let core = context.connect_fd_rc(fd, None)?;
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
        format: Default::default(),
        sink,
    };
    let _listener = stream
        .add_local_listener_with_user_data(state)
        .param_changed(|stream, state, id, param| {
            let Some(param) = param else { return };
            if id != spa::param::ParamType::Format.as_raw() {
                return;
            }
            // Ask for the pointer as metadata on each buffer.
            if let Some(meta) = cursor_meta_param() {
                let mut params = [spa::pod::Pod::from_bytes(&meta).unwrap()];
                let _ = stream.update_params(&mut params);
            }
            if state.format.parse(param).is_ok() {
                let size = state.format.size();
                eprintln!(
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
            if let Some(shape) = buffer
                .find_meta::<spa::buffer::meta::MetaCursor>()
                .and_then(cursor_from_meta)
            {
                state.sink.set_cursor(shape);
            }
            let datas = buffer.datas_mut();
            let Some(data) = datas.first_mut() else { return };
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
            spa::utils::Fraction { num: 60, denom: 1 },
            spa::utils::Fraction { num: 0, denom: 1 },
            spa::utils::Fraction { num: 240, denom: 1 }
        ),
    );
    let bytes: Vec<u8> = spa::pod::serialize::PodSerializer::serialize(
        std::io::Cursor::new(Vec::new()),
        &spa::pod::Value::Object(format),
    )
    .map_err(|e| anyhow::anyhow!("{e:?}"))?
    .0
    .into_inner();
    let mut params = [spa::pod::Pod::from_bytes(&bytes).context("format")?];
    stream.connect(
        spa::utils::Direction::Input,
        Some(node),
        pw::stream::StreamFlags::AUTOCONNECT | pw::stream::StreamFlags::MAP_BUFFERS,
        &mut params,
    )?;
    mainloop.run();
    Ok(())
}
