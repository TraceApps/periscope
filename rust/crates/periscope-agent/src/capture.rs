//! Screen capture on Linux: the desktop's ScreenCast portal (KDE, GNOME and
//! the rest) asks once which screen to share, then PipeWire delivers each
//! frame as the screen changes. The answer is kept (a restore token), so
//! the question isn't asked again.
//!
//! Frames are copied out of shared memory for now; taking them as DMA-BUFs
//! straight into the encoder, with no copy, comes later.

use std::os::fd::OwnedFd;
use std::path::PathBuf;
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use ashpd::desktop::screencast::{
    CursorMode, OpenPipeWireRemoteOptions, Screencast, SelectSourcesOptions, SourceType,
    StartCastOptions,
};
use ashpd::desktop::{CreateSessionOptions, PersistMode};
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
/// the latest and never works through a backlog.
#[derive(Default)]
pub struct Latest {
    slot: Mutex<Option<Frame>>,
    ready: Condvar,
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
}

/// A running capture; frames arrive in [latest] until it's dropped.
pub struct Capture {
    pub latest: Arc<Latest>,
    pub width: u32,
    pub height: u32,
    // Kept alive: the portal session ends when these go.
    _runtime: tokio::runtime::Runtime,
    _session: Box<dyn std::any::Any>,
}

fn token_path() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(std::env::var("HOME").unwrap_or_default()).join(".config"));
    base.join("periscope-agent").join("screencast-token")
}

pub fn start() -> Result<Capture> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?;
    let (session, fd, node, width, height) = runtime.block_on(async {
        let proxy = Screencast::new().await.context("no ScreenCast portal")?;
        let session = proxy.create_session(CreateSessionOptions::default()).await?;
        let token = std::fs::read_to_string(token_path()).ok();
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
            let path = token_path();
            if let Some(dir) = path.parent() {
                std::fs::create_dir_all(dir)?;
            }
            std::fs::write(path, token)?;
        }
        let stream = streams
            .streams()
            .first()
            .context("no screen was chosen")?
            .clone();
        let (w, h) = stream.size().unwrap_or((0, 0));
        let fd = proxy
            .open_pipe_wire_remote(&session, OpenPipeWireRemoteOptions::default())
            .await?;
        anyhow::Ok((session, fd, stream.pipe_wire_node_id(), w as u32, h as u32))
    })?;

    let latest = Arc::new(Latest::default());
    let sink = latest.clone();
    std::thread::Builder::new()
        .name("pipewire".into())
        .spawn(move || {
            if let Err(e) = run_pipewire(fd, node, sink) {
                eprintln!("capture stopped: {e:#}");
            }
        })?;

    Ok(Capture {
        latest,
        width,
        height,
        _runtime: runtime,
        _session: Box::new(session),
    })
}

struct StreamState {
    format: spa::param::video::VideoInfoRaw,
    sink: Arc<Latest>,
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
        .param_changed(|_, state, id, param| {
            let Some(param) = param else { return };
            if id != spa::param::ParamType::Format.as_raw() {
                return;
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
