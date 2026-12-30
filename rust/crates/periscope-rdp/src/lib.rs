//! RDP backend, built on IronRDP.
//!
//! Four things were learned the hard way against a real server and are load
//! bearing:
//!
//! 1. **EGFX must be advertised *and* backed by a processor.** KDE's krdp
//!    refuses any client that does not ("Client does not support graphics
//!    pipeline which is required"), and IronRDP's own docs warn that setting
//!    the flag without registering a `GraphicsPipelineClient` leaves the
//!    desktop blank because graphics are routed to an unhandled channel.
//! 2. **TLS is mandatory.** With `enable_tls: false` the server answers
//!    "requires Enhanced RDP Security" and drops the connection at
//!    negotiation.
//! 3. **Authentication mode has to be selectable per host.** krdp 6.7.5
//!    compares a cleartext password out of the FreeRDP settings, which NLA
//!    never supplies, while most Windows hosts expect NLA. Guessing wrong
//!    looks like an instant unexplained disconnect.
//! 4. **krdp sends H.264 when the client offers it**, encoded on the PC's
//!    graphics card through VAAPI, and RemoteFX Progressive otherwise. Both
//!    are decoded here: Progressive by IronRDP, H.264 by OpenH264 or the
//!    phone's hardware (see h264.rs).

use std::net::{TcpStream, ToSocketAddrs};
use std::sync::Arc;
use std::time::Duration;

use ironrdp::connector::{self, ConnectionResult, Credentials};
use ironrdp::pdu::gcc::{ConnectionType, KeyboardType};
use ironrdp::pdu::rdp::capability_sets::{MajorPlatformType, MinorPlatformType};
use ironrdp::session::image::DecodedImage;
use ironrdp::session::{ActiveStageBuilder, ActiveStageOutput};
use periscope_core::{AuthMode, ConnectionConfig, FrameSink};

mod clipboard;
#[cfg(any(target_os = "android", target_os = "linux", target_os = "macos"))]
mod drive_nix;
pub mod failure;
pub use periscope_core::tls::{CERTIFICATE_REJECTED, ServerCertificate, certificate_matches};
use periscope_core::tls::{PinnedLater, describe_certificate};

pub mod files;
mod gateway;
pub mod h264;
#[cfg(target_os = "android")]
mod h264_android;
#[cfg(target_os = "android")]
pub mod h264_surface;
#[cfg(any(target_os = "linux", windows))]
pub mod video_hw;
mod mic;
mod monitors;
mod platform;
mod relay;
mod stats;
#[cfg(target_os = "linux")]
mod vfs;
use platform::PlatformTap;
pub use platform::{ServerOs, ServerPlatform};
pub use stats::LinkStats;
use stats::{LinkCounters, Meter};

/// What the server said it runs, once connected; see platform.rs.
type PlatformSeen = Arc<Mutex<Option<ServerOs>>>;
pub use clipboard::FileClipEvent;
use clipboard::{ClipAction, ClipShared, SessionClipboard};
pub use mic::{FeedMic, MicFeed, MicState};
pub use monitors::MonitorRect;
use monitors::{EgfxHandler, MonitorTracker};
use std::sync::Mutex;

/// Decode straight into the byte order the texture layer wants.
///
/// irondash_texture is RGBA on every platform. This was `BgrA32` once, which
/// rendered every RDP frame with red and blue swapped.
pub const DECODE_FORMAT: ironrdp_graphics::image_processing::PixelFormat =
    ironrdp_graphics::image_processing::PixelFormat::RgbA32;

/// What the session reports back while it runs.
#[derive(Debug, Clone)]
pub enum RdpUpdate {
    Connecting,
    Authenticating,
    Connected {
        width: u16,
        height: u16,
    },
    FirstFrame,
    Disconnected(Option<String>),
    Error(String),
    /// The remote clipboard now holds this text.
    Clipboard(String),
    Cursor(periscope_core::CursorUpdate),
    /// The desktop is now this size.
    Resized {
        width: u16,
        height: u16,
    },
    /// The monitors the desktop is made of, when the server says.
    Monitors(Vec<MonitorRect>),
    /// Files on the clipboard, and how transfers are going.
    Files(FileClipEvent),
    /// What the server says it runs, from its capabilities and (with NLA)
    /// the NTLM challenge.
    Platform(ServerOs),
    /// How the session is doing, once a second.
    Stats(LinkStats),
    /// The microphone channel is taking audio (the remote asked for it and
    /// a program there is listening), or stopped.
    Microphone(bool),
    /// This machine's microphone couldn't be opened when the remote asked
    /// for it (none, or in use, or not allowed).
    MicrophoneFailed,
}

/// Input traveling from the UI to the server.
///
/// Keys are PS/2 set 1 scancodes, which is what RDP carries, with extended
/// keys encoded as `0xE0xx` (the form `ironrdp_input::Scancode::from_u16`
/// expects). Text that has no physical key, such as a phone's soft keyboard,
/// goes as `Unicode` instead.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RdpInput {
    PointerMove {
        x: u16,
        y: u16,
    },
    /// The mouse moved by this much, captured for a game: sent as it is
    /// where the server takes relative movement (newer Windows), else as
    /// the place it moves the pointer to: [at], as the client reckons it
    /// (where it draws the pointer), or moved by as much within the desktop.
    PointerMoveBy {
        dx: i32,
        dy: i32,
        at: Option<(u16, u16)>,
    },
    /// 0 left, 1 middle, 2 right.
    Button {
        button: u8,
        down: bool,
    },
    /// Positive is away from the user. 120 units is one wheel notch.
    Wheel {
        vertical: bool,
        units: i16,
    },
    Key {
        scancode: u16,
        down: bool,
    },
    /// Releases [scancode] once more, unless it is held down right now.
    ///
    /// For a key typed from text: KDE's krdp passes keys through
    /// xdg-desktop-portal, which handles each call on its own thread, so a
    /// release can reach KWin ahead of its press and leave the key held, and
    /// the desktop then repeats it. A second release a moment later lets it
    /// go; for a key already up it does nothing. It skips the client's key
    /// state on purpose, since that believes the key was released already.
    ReleaseAgain {
        scancode: u16,
    },
    Unicode {
        codepoint: u32,
        down: bool,
    },
    /// The local clipboard now holds this text; offer it to the server.
    Clipboard(String),
    /// Ask the server for a desktop this size, in pixels, at this scale in
    /// percent. Servers that cannot resize ignore it.
    Resize {
        width: u32,
        height: u32,
        scale: Option<u32>,
    },
    /// Save the files the remote copied into this folder.
    SaveFiles(String),
    /// Stop saving them.
    CancelFiles,
    /// Put these local files on the remote's clipboard.
    OfferFiles(Vec<String>),
    /// Stop sending the microphone (true), or send it again, without
    /// reconnecting.
    MicMuted(bool),
}

/// Turns queued input into IronRDP operations.
///
/// Consecutive pointer moves are collapsed to the last one. A mouse reports
/// far faster than a remote desktop can use, and forwarding every sample only
/// queues latency.
pub fn to_operations(inputs: &[RdpInput]) -> Vec<ironrdp::input::Operation> {
    use ironrdp::input::{MouseButton, MousePosition, Operation, Scancode, WheelRotations};

    let mut ops = Vec::with_capacity(inputs.len());
    for (i, input) in inputs.iter().enumerate() {
        match input {
            &RdpInput::PointerMove { x, y } => {
                let superseded = inputs[i + 1..]
                    .iter()
                    .take_while(|n| matches!(n, RdpInput::PointerMove { .. }))
                    .next()
                    .is_some();
                if !superseded {
                    ops.push(Operation::MouseMove(MousePosition { x, y }));
                }
            }
            &RdpInput::Button { button, down } => {
                let b = match button {
                    1 => MouseButton::Middle,
                    2 => MouseButton::Right,
                    // Back and forward.
                    3 => MouseButton::X1,
                    4 => MouseButton::X2,
                    _ => MouseButton::Left,
                };
                ops.push(if down {
                    Operation::MouseButtonPressed(b)
                } else {
                    Operation::MouseButtonReleased(b)
                });
            }
            &RdpInput::Wheel { vertical, units } => {
                ops.push(Operation::WheelRotations(WheelRotations {
                    is_vertical: vertical,
                    rotation_units: units,
                }));
            }
            &RdpInput::Key { scancode, down } => {
                let sc = Scancode::from_u16(scancode);
                ops.push(if down {
                    Operation::KeyPressed(sc)
                } else {
                    Operation::KeyReleased(sc)
                });
            }
            &RdpInput::Unicode { codepoint, down } => {
                if let Some(ch) = char::from_u32(codepoint) {
                    ops.push(if down {
                        Operation::UnicodeKeyPressed(ch)
                    } else {
                        Operation::UnicodeKeyReleased(ch)
                    });
                }
            }
            // Not fast-path input, or not only; the session loop handles
            // these itself.
            RdpInput::PointerMoveBy { .. }
            | RdpInput::Clipboard(_)
            | RdpInput::Resize { .. }
            | RdpInput::ReleaseAgain { .. }
            | RdpInput::SaveFiles(_)
            | RdpInput::CancelFiles
            | RdpInput::OfferFiles(_)
            | RdpInput::MicMuted(_) => {}
        }
    }
    ops
}

/// Builds the connector configuration for a host.
///
/// Split out and public so the settings it encodes can be asserted in tests
/// rather than only discovered by connecting to something.
pub fn build_connector_config(config: &ConnectionConfig) -> connector::Config {
    let layout = monitor_layout(config);
    connector::Config {
        credentials: Credentials::UsernamePassword {
            username: config.credentials.username.clone(),
            password: config.credentials.password.clone(),
        },
        domain: config.credentials.domain.clone(),
        // Always on. A server that wants Enhanced RDP Security rejects the
        // connection outright otherwise.
        enable_tls: true,
        // The per-host decision. `Auto` prefers NLA because that is what most
        // servers expect; `TlsOnly` is what a KDE host needs.
        enable_credssp: !matches!(config.auth_mode, AuthMode::TlsOnly),
        enable_standard_rdp_security: false,
        keyboard_type: KeyboardType::IBM_ENHANCED,
        keyboard_subtype: 0,
        keyboard_layout: config.keyboard_layout,
        keyboard_functional_keys_count: 12,
        connection_type: connection_type(config.quality),
        ime_file_name: String::new(),
        dig_product_id: String::new(),
        desktop_size: layout.0,
        monitor_layout: layout.1,
        bitmap: None,
        client_build: 0,
        client_name: "Periscope".to_owned(),
        client_dir: "C:\\Windows\\System32\\mstscax.dll".to_owned(),
        #[cfg(windows)]
        platform: MajorPlatformType::WINDOWS,
        #[cfg(target_os = "macos")]
        platform: MajorPlatformType::MACINTOSH,
        #[cfg(target_os = "ios")]
        platform: MajorPlatformType::IOS,
        #[cfg(target_os = "android")]
        platform: MajorPlatformType::ANDROID,
        #[cfg(all(
            unix,
            not(target_os = "macos"),
            not(target_os = "ios"),
            not(target_os = "android")
        ))]
        platform: MajorPlatformType::UNIX,
        minor_platform: MinorPlatformType::UNSPECIFIED,
        // Pointer shapes come to the client to draw. Off, the server's
        // pointer updates are dropped and the session has no cursor at all.
        enable_server_pointer: true,
        // Required by krdp, and useless without the processor registered below.
        support_dyn_vc_gfx_protocol: true,
        request_data: None,
        // Drawn by the UI at the local pointer position rather than painted
        // into the frame, where it would lag behind the mouse by a round trip
        // and sit under a second, local cursor.
        pointer_software_rendering: false,
        performance_flags: performance_flags(config.quality, config.effects),
        desktop_scale_factor: config
            .scale_factor
            .filter(|s| (100..=500).contains(s))
            .unwrap_or(0),
        // Sets ClientInfoFlags::AUTOLOGON in the Client Info PDU, telling the
        // server to use the credentials we supplied rather than prompting.
        // krdp reads those credentials out of the FreeRDP settings and sets
        // AutoLogonEnabled itself, so without this flag the password it
        // compares against is not the one we sent.
        autologon: true,
        // Asks the server to send its sound here rather than play it at the
        // remote end. Only set when there is a playback channel to receive it.
        audio_playback_mode: Some(if config.play_audio { connector::AudioPlaybackMode::Client } else { connector::AudioPlaybackMode::Disabled }),
        // Still a field to fill, though audio_playback_mode above decides.
        #[allow(deprecated)]
        enable_audio_playback: config.play_audio,
        // One playback device, over the channel every server has.
        redirect_multiple_audio_devices: false,
        // Tells the server this client can send a microphone; the channel
        // for it (AUDIO_INPUT) is registered only when this is on.
        enable_audio_capture: config.microphone,
        timezone_info: ironrdp_pdu::rdp::client_info::TimezoneInfo::default(),
        // No time zone redirection (the session shows the server's time),
        // as before.
        dynamic_time_zone: None,
        compression_type: None,
        license_cache: None,
        multitransport_flags: None,
        hardware_id: None,
        alternate_shell: String::new(),
        work_dir: String::new(),
        remote_application_mode: false,
        rail_support_level: ironrdp_pdu::rdp::capability_sets::RailSupportLevel::empty(),
        // Left to the server, as before: orientation from the desktop's
        // shape, no physical size, a device scale of 100.
        desktop_physical_size: None,
        desktop_orientation: None,
        device_scale_factor: None,
        monitor_extended_layout: None,
        // Says this client sends relative mouse input, and so RDP 10.12
        // (raised from 5 by IronRDP), as mstsc and FreeRDP 3 do.
        relative_mouse_input: CLIENT_ANNOUNCES_RELATIVE,
        rdp_version: ironrdp_pdu::gcc::RdpVersion::V5_PLUS,
    }
}

/// Dynamic channel traffic a channel produces on its own time, rather than
/// in answer to the server: the microphone's audio. Sent to the session
/// loop, which is the only thing allowed to write to the connection.
type DvcOutbox = std::sync::mpsc::Sender<MicOut>;

/// What the microphone channel hands the session loop: audio for the
/// remote, or word that this machine's microphone couldn't be opened.
enum MicOut {
    Messages(Vec<ironrdp_svc::SvcMessage>),
    Failed,
}

/// This machine's microphone (IronRDP's capture backend), with a failed
/// open said to the session, so the app can say so rather than wait.
struct WatchedCapture {
    inner: ironrdp_rdpsnd_native::capture::RdpeaiCaptureBackend,
    outbox: DvcOutbox,
}

impl ironrdp_rdpeai::client::RdpeaiCaptureHandler for WatchedCapture {
    fn supported_formats(&self) -> &[ironrdp_rdpsnd::pdu::AudioFormat] {
        self.inner.supported_formats()
    }

    fn open(
        &mut self,
        capture_format: &ironrdp_rdpsnd::pdu::AudioFormat,
        encode_format: &ironrdp_rdpsnd::pdu::AudioFormat,
        packet_size: usize,
        sink: ironrdp_rdpeai::client::AudioPacketSink,
    ) -> i32 {
        let result = self.inner.open(capture_format, encode_format, packet_size, sink);
        if result != ironrdp_rdpeai::pdu::OpenReplyPdu::S_OK {
            let _ = self.outbox.send(MicOut::Failed);
        }
        result
    }

    fn set_format(&mut self, encode_format: &ironrdp_rdpsnd::pdu::AudioFormat, packet_size: usize) -> bool {
        self.inner.set_format(encode_format, packet_size)
    }

    fn close(&mut self) {
        self.inner.close();
    }
}

/// Creates the microphone channel each time the server opens it. Windows
/// opens and closes AUDIO_INPUT as programs start and stop listening, so a
/// one-shot channel would go deaf after the first program let go.
struct MicListener {
    outbox: DvcOutbox,
    /// Audio from somewhere else (a browser), instead of this machine's microphone.
    feed: Option<MicFeed>,
}

impl ironrdp_dvc::DvcChannelListener for MicListener {
    fn channel_name(&self) -> &str {
        ironrdp_rdpeai::CHANNEL_NAME
    }

    fn create(
        &mut self,
        _channel_id: ironrdp_dvc::DynamicChannelId,
    ) -> Option<Box<dyn ironrdp_dvc::DvcClientProcessor>> {
        let outbox = self.outbox.clone();
        let backend: Box<dyn ironrdp_rdpeai::client::RdpeaiCaptureHandler> = match &self.feed {
            Some(feed) => Box::new(FeedMic::new(feed.clone())),
            None => Box::new(WatchedCapture {
                inner: ironrdp_rdpsnd_native::capture::RdpeaiCaptureBackend::new(),
                outbox: outbox.clone(),
            }),
        };
        Some(Box::new(ironrdp_rdpeai::client::RdpeaiClient::new(
            backend,
            Box::new(move |_channel_id, messages| {
                outbox
                    .send(MicOut::Messages(messages))
                    .map_err(|_| ironrdp_pdu::pdu_other_err!("the session has ended"))
            }),
        )))
    }

    fn is_available(&self) -> bool {
        true
    }
}

/// A backend for [`SharedFolder`](periscope_core::SharedFolder), where this
/// platform has one. Windows' needs more setup and is not wired yet.
fn drive_backend(path: &str) -> Option<Box<dyn ironrdp_rdpdr::RdpdrBackend>> {
    let base = path.trim_end_matches('/').to_owned();
    if base.is_empty() || !std::path::Path::new(&base).is_dir() {
        return None;
    }
    #[cfg(any(target_os = "android", target_os = "linux", target_os = "macos"))]
    return Some(Box::new(drive_nix::backend::NixRdpdrBackend::new(base)));
    #[cfg(not(any(target_os = "android", target_os = "linux", target_os = "macos")))]
    None
}




/// The desktop to ask for, and its monitors: one remote screen per local
/// monitor when the session spans two or more, with the desktop covering
/// them all; otherwise the size asked for and no layout.
///
/// Monitors are placed relative to the primary one, whose top left the
/// protocol puts at 0,0; the others may sit left of or above it. Their
/// right and bottom edges are inclusive.
pub fn monitor_layout(
    config: &ConnectionConfig,
) -> (
    connector::DesktopSize,
    Option<ironrdp::pdu::gcc::ClientMonitorData>,
) {
    use ironrdp::pdu::gcc::{ClientMonitorData, Monitor, MonitorFlags};
    let single = connector::DesktopSize {
        width: config.desktop_size.0,
        height: config.desktop_size.1,
    };
    // The protocol takes at most 16.
    let monitors = &config.monitors[..config.monitors.len().min(16)];
    if monitors.len() < 2 {
        return (single, None);
    }
    let primary = monitors
        .iter()
        .find(|m| m.primary)
        .unwrap_or(&monitors[0]);
    let (origin_x, origin_y) = (primary.x, primary.y);
    let mut entries: Vec<Monitor> = monitors
        .iter()
        .map(|m| {
            let left = m.x - origin_x;
            let top = m.y - origin_y;
            Monitor {
                left,
                top,
                right: left + m.width as i32 - 1,
                bottom: top + m.height as i32 - 1,
                flags: if std::ptr::eq(m, primary) {
                    MonitorFlags::PRIMARY
                } else {
                    MonitorFlags::empty()
                },
            }
        })
        .collect();
    // The primary first, as Windows' own client sends it.
    entries.sort_by_key(|m| !m.flags.contains(MonitorFlags::PRIMARY));
    let left = entries.iter().map(|m| m.left).min().unwrap_or(0);
    let top = entries.iter().map(|m| m.top).min().unwrap_or(0);
    let right = entries.iter().map(|m| m.right).max().unwrap_or(0);
    let bottom = entries.iter().map(|m| m.bottom).max().unwrap_or(0);
    // Windows' largest desktop.
    let width = (right - left + 1).clamp(200, 32766) as u16;
    let height = (bottom - top + 1).clamp(200, 32766) as u16;
    (
        connector::DesktopSize { width, height },
        Some(ClientMonitorData { monitors: entries }),
    )
}

/// The network this is, as the quality preset says, so the server's own
/// choices (Windows' graphics and effects) fit it. Always LAN once, even for
/// Low Bandwidth.
pub fn connection_type(quality: periscope_core::Quality) -> ConnectionType {
    use periscope_core::Quality;
    match quality {
        Quality::Auto | Quality::Best => ConnectionType::Lan,
        Quality::Balanced => ConnectionType::BroadbandHigh,
        Quality::Bandwidth => ConnectionType::BroadbandLow,
    }
}

/// What the server may leave out to save bandwidth: the quality preset's
/// choices, then each effect set on its own.
pub fn performance_flags(
    quality: periscope_core::Quality,
    effects: periscope_core::Effects,
) -> ironrdp_pdu::rdp::client_info::PerformanceFlags {
    use ironrdp_pdu::rdp::client_info::PerformanceFlags as F;
    let mut flags = preset_flags(quality);
    let mut set = |flag: F, on: Option<bool>| {
        if let Some(on) = on {
            flags.set(flag, on);
        }
    };
    // Most of these say what to turn off, so "on" is the flag cleared.
    set(F::DISABLE_WALLPAPER, effects.wallpaper.map(|on| !on));
    set(
        F::DISABLE_FULLWINDOWDRAG | F::DISABLE_MENUANIMATIONS,
        effects.animations.map(|on| !on),
    );
    set(F::DISABLE_THEMING, effects.visual_styles.map(|on| !on));
    set(F::ENABLE_FONT_SMOOTHING, effects.font_smoothing);
    flags
}

fn preset_flags(quality: periscope_core::Quality) -> ironrdp_pdu::rdp::client_info::PerformanceFlags {
    use ironrdp_pdu::rdp::client_info::PerformanceFlags as F;
    use periscope_core::Quality;
    match quality {
        // IronRDP's default: smooth fonts, no window contents while dragging,
        // no menu animations. Sensible when nothing is known.
        Quality::Auto => F::default(),
        Quality::Best => F::ENABLE_FONT_SMOOTHING | F::ENABLE_DESKTOP_COMPOSITION,
        Quality::Balanced => {
            F::DISABLE_WALLPAPER
                | F::DISABLE_FULLWINDOWDRAG
                | F::DISABLE_MENUANIMATIONS
                | F::ENABLE_FONT_SMOOTHING
        }
        Quality::Bandwidth => {
            F::DISABLE_WALLPAPER
                | F::DISABLE_FULLWINDOWDRAG
                | F::DISABLE_MENUANIMATIONS
                | F::DISABLE_THEMING
                | F::DISABLE_CURSOR_SHADOW
                | F::DISABLE_CURSORSETTINGS
        }
    }
}

pub use ironrdp_rdpsnd;

/// Where remote sound goes. Replaceable so tests can capture it.
pub type AudioHandler = Box<dyn ironrdp_rdpsnd::client::RdpsndClientHandler>;

/// RDP sound that can be muted mid-session: the server's sound channel is
/// agreed when it connects, so muting drops what arrives rather than
/// asking for none.
pub fn muteable_audio(muted: Arc<std::sync::atomic::AtomicBool>) -> AudioHandler {
    Box::new(Muteable {
        inner: ironrdp_rdpsnd_native::cpal::RdpsndBackend::new(),
        muted,
    })
}

#[derive(Debug)]
struct Muteable {
    inner: ironrdp_rdpsnd_native::cpal::RdpsndBackend,
    muted: Arc<std::sync::atomic::AtomicBool>,
}

impl ironrdp_rdpsnd::client::RdpsndClientHandler for Muteable {
    fn get_flags(&self) -> ironrdp_rdpsnd::pdu::AudioFormatFlags {
        self.inner.get_flags()
    }

    fn get_formats(&self) -> &[ironrdp_rdpsnd::pdu::AudioFormat] {
        self.inner.get_formats()
    }

    fn wave(
        &mut self,
        format: &ironrdp_rdpsnd::pdu::AudioFormat,
        ts: u32,
        data: std::borrow::Cow<'_, [u8]>,
    ) {
        if !self.muted.load(std::sync::atomic::Ordering::Relaxed) {
            self.inner.wave(format, ts, data);
        }
    }

    fn set_volume(&mut self, volume: ironrdp_rdpsnd::pdu::VolumePdu) {
        self.inner.set_volume(volume);
    }

    fn set_pitch(&mut self, pitch: ironrdp_rdpsnd::pdu::PitchPdu) {
        self.inner.set_pitch(pitch);
    }

    fn close(&mut self) {
        self.inner.close();
    }
}

/// Runs one RDP session to completion on the calling thread, its sound to
/// [audio] (none: not played).
///
/// `trust` is asked about the server certificate whenever it is not the one
/// pinned in `config`, after the TLS handshake and before any credentials are
/// sent. Returning false ends the session with [`CERTIFICATE_REJECTED`].
pub fn run_session_with_audio<F, T>(
    config: &ConnectionConfig,
    sink: Arc<dyn FrameSink>,
    on_update: F,
    trust: T,
    input: std::sync::mpsc::Receiver<RdpInput>,
    audio: Option<AudioHandler>,
) where
    F: FnMut(RdpUpdate),
    T: FnMut(&ServerCertificate) -> bool,
{
    run_session_with_media(config, sink, on_update, trust, input, audio, None);
}

/// [`run_session_with_audio`] with the microphone's audio supplied by the
/// caller as well (when `config.microphone` is on): from a [`MicFeed`], not
/// this machine's own microphone.
pub fn run_session_with_media<F, T>(
    config: &ConnectionConfig,
    sink: Arc<dyn FrameSink>,
    mut on_update: F,
    mut trust: T,
    input: std::sync::mpsc::Receiver<RdpInput>,
    audio: Option<AudioHandler>,
    mic: Option<MicFeed>,
) where
    F: FnMut(RdpUpdate),
    T: FnMut(&ServerCertificate) -> bool,
{
    on_update(RdpUpdate::Connecting);

    let clip = Arc::new(Mutex::new(ClipShared::default()));
    let monitors = Arc::new(Mutex::new(MonitorTracker::default()));
    let counters = Arc::new(LinkCounters::default());
    let (outbox, outgoing) = std::sync::mpsc::channel();

    match connect(
        config,
        &mut on_update,
        &mut trust,
        clip.clone(),
        audio,
        mic,
        monitors.clone(),
        outbox,
        counters.clone(),
    ) {
        Ok((result, framed, platform)) => {
            let width = result.desktop_size.width;
            let height = result.desktop_size.height;
            sink.resize(width, height);
            on_update(RdpUpdate::Connected { width, height });
            if let Some(os) = platform.lock().unwrap().clone() {
                tracing::info!("server platform: {os:?}");
                on_update(RdpUpdate::Platform(os));
            }

            if let Err(e) = pump(
                result,
                framed,
                sink,
                &mut on_update,
                input,
                &clip,
                &monitors,
                outgoing,
                &counters,
                // Through a gateway the socket is a local bridge, whose
                // round trip says nothing about the network.
                config.gateway.is_none(),
            ) {
                on_update(RdpUpdate::Disconnected(Some(e)));
            } else {
                on_update(RdpUpdate::Disconnected(None));
            }
        }
        Err(e) => on_update(RdpUpdate::Error(e)),
    }
}

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(20);
const POLL_INTERVAL: Duration = Duration::from_millis(8);
/// How a session the server ended on purpose is reported, as opposed to a
/// connection that failed: the app reconnects after a failure, never after
/// these.
pub const SERVER_ENDED: &str = "server ended the session";
pub const SERVER_CLOSED: &str = "server closed the connection";

/// Whether [e] means the server closed its end: a clean end of stream, or a
/// broken pipe on the next write. That is the server's decision, not the
/// network failing, which shows up as a timeout or an unreachable host.
fn closed_by_peer(e: &std::io::Error) -> bool {
    matches!(
        e.kind(),
        std::io::ErrorKind::UnexpectedEof | std::io::ErrorKind::BrokenPipe
    )
}

/// A failed write, reported as [SERVER_CLOSED] when the server closed its end.
fn write_failed(e: std::io::Error) -> String {
    if closed_by_peer(&e) {
        SERVER_CLOSED.to_owned()
    } else {
        format!("write failed: {e}")
    }
}

/// When to nudge a connection that has not drawn anything yet, and how often.
const NUDGE_AFTER: Duration = Duration::from_secs(2);
const NUDGE_EVERY: Duration = Duration::from_secs(3);
const NUDGE_LIMIT: u32 = 5;

type UpgradedFramed =
    ironrdp_blocking::Framed<PlatformTap<rustls::StreamOwned<rustls::ClientConnection, TcpStream>>>;

/// A live session's connection, read on its own thread; see relay.rs.
type ActiveFramed = ironrdp_blocking::Framed<PlatformTap<relay::Relay>>;

/// A TCP connection to the host itself, trying each address it resolves to.
fn connect_direct(config: &ConnectionConfig) -> Result<TcpStream, String> {
    let addr = format!("{}:{}", config.host, config.port);
    let candidates: Vec<_> = addr
        .to_socket_addrs()
        .map_err(|e| format!("could not resolve {addr}: {e}"))?
        .collect();
    // Every address in turn, as the OS resolver ordered them. A name with an
    // IPv6 address the network cannot route (common for .local names and
    // dual-stack hosts) must still reach the IPv4 one behind it.
    let mut last_error = None;
    for candidate in &candidates {
        match TcpStream::connect_timeout(candidate, CONNECT_TIMEOUT) {
            Ok(stream) => {
                // So a machine that goes to sleep mid-session ends it, rather
                // than leaving it frozen and looking connected.
                periscope_core::keep_alive(&stream);
                return Ok(stream);
            }
            Err(e) => last_error = Some(e),
        }
    }
    Err(match last_error {
        Some(e) => format!("could not connect to {addr}: {e}"),
        None => format!("{addr} did not resolve to an address"),
    })
}

#[expect(
    clippy::too_many_arguments,
    reason = "each is a separate channel into the one session"
)]
fn connect<F, T>(
    config: &ConnectionConfig,
    on_update: &mut F,
    trust: &mut T,
    clip: Arc<Mutex<ClipShared>>,
    audio: Option<AudioHandler>,
    mic: Option<MicFeed>,
    monitors: Arc<Mutex<MonitorTracker>>,
    outbox: DvcOutbox,
    counters: Arc<LinkCounters>,
) -> Result<(ConnectionResult, UpgradedFramed, PlatformSeen), String>
where
    F: FnMut(RdpUpdate),
    T: FnMut(&ServerCertificate) -> bool,
{
    let stream = match &config.gateway {
        // The gateway reaches the host; this device only reaches the gateway.
        Some(gw) => gateway::connect(gw, &config.host, config.port, "Periscope")?,
        None => connect_direct(config)?,
    };
    // Generous during the handshake, where every read is a blocking wait for
    // the server's next step. The short polling timeout is applied only once
    // the session is live; applied here it fails any handshake whose round
    // trip exceeds it, which is every connection over a VPN.
    stream
        .set_read_timeout(Some(HANDSHAKE_TIMEOUT))
        .map_err(|e| format!("could not set read timeout: {e}"))?;
    let _ = stream.set_nodelay(true);

    let client_addr = stream
        .local_addr()
        .map_err(|e| format!("no local address: {e}"))?;
    tracing::info!(
        "connected to {}:{} from {client_addr}",
        config.host,
        config.port
    );

    let mut framed = ironrdp_blocking::Framed::new(stream);

    // H.264 for hosts that prefer it (most Windows machines). If OpenH264
    // fails to start, the session carries on with the other codecs rather
    // than failing.
    let h264: Option<Box<dyn ironrdp_egfx::decode::H264Decoder>> =
        match h264::AnyFramingDecoder::with_hardware(config.hardware_decode, counters.clone()) {
            Ok(decoder) => Some(Box::new(decoder)),
            Err(e) => {
                tracing::warn!("H.264 decoding unavailable: {e}");
                None
            }
        };

    // EGFX: advertise the flag and back it with a processor. Doing only the
    // first gives a blank desktop; doing neither is refused by krdp.
    let mut drdynvc = ironrdp_dvc::DrdynvcClient::new()
        .with_dynamic_channel(ironrdp_egfx::client::GraphicsPipelineClient::new(
            Box::new(EgfxHandler {
                monitors,
                h264: h264.is_some(),
                counters: counters.clone(),
            }),
            h264,
        ))
        // Lets the desktop follow the window: resize requests go over this.
        .with_dynamic_channel(ironrdp_displaycontrol::client::DisplayControlClient::new(
            |_| Ok(Vec::new()),
        ));
    if config.microphone {
        drdynvc = drdynvc.with_listener(MicListener { outbox, feed: mic });
    }

    let mut connector =
        connector::ClientConnector::new(build_connector_config(config), client_addr)
            .with_static_channel(drdynvc)
            .with_static_channel(ironrdp_cliprdr::CliprdrClient::new(Box::new(
                SessionClipboard::new(clip),
            )));
    if let Some(handler) = audio {
        connector.attach_static_channel(ironrdp_rdpsnd::client::Rdpsnd::new(handler));
    }
    if let Some(folder) = &config.shared_folder
        && let Some(backend) = drive_backend(&folder.path)
    {
        connector.attach_static_channel(
            ironrdp_rdpdr::Rdpdr::new(backend, "Periscope".to_owned())
                .with_drives(Some(vec![(1, folder.name.clone())])),
        );
    }

    on_update(RdpUpdate::Authenticating);

    let should_upgrade = ironrdp_blocking::connect_begin(&mut framed, &mut connector)
        .map_err(|e| failure::connector("negotiation failed", &e))?;

    tracing::info!("negotiated; starting TLS");
    let initial = framed.into_inner_no_leftover();
    let (upgraded_stream, server_public_key, certificate) =
        tls_upgrade(initial, config.host.clone()).map_err(|e| failure::tag(failure::TLS, &format!("TLS failed: {e}")))?;
    tracing::info!("TLS up");

    // Identity check. Everything after this point (the TLS-only credentials
    // PDU, or CredSSP) hands the server a password, so an unverified server
    // must be stopped here and not one step later.
    if !certificate_matches(config.certificate_pin.as_deref(), &certificate) && !trust(&certificate)
    {
        return Err(CERTIFICATE_REJECTED.to_owned());
    }

    let upgraded = ironrdp_blocking::mark_as_upgraded(should_upgrade, &mut connector);
    // Reads what the server says it runs on the way past; see platform.rs.
    let (tapped, platform) = PlatformTap::new(upgraded_stream);
    let tapped = tapped.counting(counters.clone());
    let mut upgraded_framed = ironrdp_blocking::Framed::new(tapped);

    let mut network_client = sspi::network_client::reqwest_network_client::ReqwestNetworkClient;
    let result = ironrdp_blocking::connect_finalize(
        upgraded,
        connector,
        &mut upgraded_framed,
        &mut network_client,
        config.host.clone().into(),
        server_public_key,
        None,
    )
    .map_err(|e| failure::connector("could not finalize connection", &e))?
    .into_connected()
    .map_err(|e| failure::connector("could not finalize connection", &e))?;
    tracing::info!(
        "signed in; desktop {}x{}, waiting for the first picture",
        result.desktop_size.width,
        result.desktop_size.height
    );

    // The read timeout now bounds input latency, since input is forwarded
    // between reads. 8ms keeps typing and pointer movement immediate without
    // spinning.
    upgraded_framed
        .get_inner()
        .0
        .get_ref()
        .get_ref()
        .set_read_timeout(Some(POLL_INTERVAL))
        .map_err(|e| format!("could not set read timeout: {e}"))?;

    Ok((result, upgraded_framed, platform))
}

#[expect(
    clippy::too_many_arguments,
    reason = "each is a separate channel into the one session loop"
)]
fn pump<F>(
    result: ConnectionResult,
    framed: UpgradedFramed,
    sink: Arc<dyn FrameSink>,
    on_update: &mut F,
    input: std::sync::mpsc::Receiver<RdpInput>,
    clip: &Arc<Mutex<ClipShared>>,
    monitors: &Arc<Mutex<MonitorTracker>>,
    outgoing: std::sync::mpsc::Receiver<MicOut>,
    counters: &Arc<LinkCounters>,
    measure_rtt: bool,
) -> Result<(), String>
where
    F: FnMut(RdpUpdate),
{
    let mut input_db = ironrdp::input::Database::new();
    let mut pending: Vec<RdpInput> = Vec::new();
    // A captured mouse's movement: as it is where the server takes it, else
    // the place it moves the pointer to, from where it last was. Only once
    // this client says it speaks RDP 10.12 (see CLIENT_ANNOUNCES_RELATIVE).
    let relative_mouse = CLIENT_ANNOUNCES_RELATIVE
        && result.input_flags.contains(ironrdp::pdu::rdp::capability_sets::InputFlags::MOUSE_RELATIVE);
    tracing::info!(
        "a captured mouse moves {}",
        if relative_mouse { "by relative events (the server takes them)" } else { "the pointer (the server takes no relative events)" }
    );
    let mut pointer_at = (i32::from(result.desktop_size.width) / 2, i32::from(result.desktop_size.height) / 2);
    let mut moving_by = false;

    // `Framed::write_all` is inherent, so no io::Write import is needed here.
    let width = result.desktop_size.width;
    let height = result.desktop_size.height;

    let mut image = DecodedImage::new(DECODE_FORMAT, width, height);

    // From here the connection is read on its own thread, which answers
    // the server's round-trip probes as they arrive; see relay.rs.
    let probes = relay::Probes {
        user_channel: result.user_channel_id,
        message_channel: result.message_channel_id,
    };
    tracing::info!("message channel: {:?}", probes.message_channel);
    // How this server can be asked to send the whole picture again, which
    // for H.264 means starting over from a key frame.
    let redraw_support = (result.refresh_rect_support, result.suppress_output_support);
    let mut last_redraw: Option<std::time::Instant> = None;
    // The microphone: muted here (nothing goes), and whether its channel is
    // taking audio, as last heard.
    let mut mic_muted = false;
    let mut mic_heard: Option<std::time::Instant> = None;
    let mut mic_open = false;
    let mut framed: ActiveFramed = {
        let (tap, leftover) = framed.into_inner();
        let (tap, stream) = tap.replace(());
        let relay = relay::Relay::start(stream, leftover, probes, Some(POLL_INTERVAL))
            .map_err(|e| format!("could not start reading: {e}"))?;
        ironrdp_blocking::Framed::new(tap.replace(relay).0)
    };
    let mut active_stage = ActiveStageBuilder {
        static_channels: result.static_channels,
        user_channel_id: result.user_channel_id,
        io_channel_id: result.io_channel_id,
        message_channel_id: result.message_channel_id,
        share_id: result.share_id,
        compression_type: result.compression_type,
        enable_server_pointer: result.enable_server_pointer,
        pointer_software_rendering: result.pointer_software_rendering,
    }
    .build();

    let activation = result.activation_factory;
    // Latest size asked for. Held until the Display Control channel is ready,
    // and replaced by any newer request, so a burst of window resizes sends
    // one request rather than one per frame.
    let mut pending_resize: Option<(u32, u32, Option<u32>)> = None;

    let mut announced_first_frame = false;
    let started = std::time::Instant::now();
    let mut nudges = 0u32;
    let mut last_clip_timeouts = std::time::Instant::now();
    let mut last_commit = std::time::Instant::now();
    let mut dirty = false;
    // Size the sink was last told about. EGFX can reset the image to a size
    // the connect sequence never mentioned (krdp always dictates its own), so
    // this tracks the image rather than trusting the negotiated value.
    let mut presented_size = (width, height);
    let mut meter = Meter::new();
    let mut last_netchar = std::time::Instant::now() - std::time::Duration::from_secs(5);
    // For Diagnostics: the time spent handing pictures to the screen.
    let (mut drawn, mut draws) = (Duration::ZERO, 0u32);
    // And how much of the time this thread waits on the server rather than
    // working: mostly waiting means the server sets the pace, not the device.
    let (mut waited, mut window) = (Duration::ZERO, std::time::Instant::now());
    // And the time IronRDP takes over the PDUs that change the picture,
    // decoding included.
    let (mut handled, mut handlings) = (Duration::ZERO, 0u32);

    loop {
        let tcp = framed.get_inner().0.get_ref().socket();
        if let Some(stats) = meter.tick(
            counters,
            || {
                if measure_rtt {
                    stats::tcp_rtt(tcp)
                } else {
                    None
                }
            },
            presented_size,
        ) {
            on_update(RdpUpdate::Stats(stats));
        }

        // Presentation is checked on every iteration, not only when a read
        // times out. Under continuous traffic reads never time out, so a
        // timeout-only check would never present anything on a busy desktop.
        if dirty && last_commit.elapsed().as_millis() >= 16 {
            let size = (image.width(), image.height());
            if size != presented_size {
                sink.resize(size.0, size.1);
                presented_size = size;
                on_update(RdpUpdate::Resized {
                    width: size.0,
                    height: size.1,
                });
            }
            let drawing = std::time::Instant::now();
            present(&image, &sink);
            sink.commit();
            meter.presented();
            drawn += drawing.elapsed();
            draws += 1;
            if draws >= 240 {
                let busy = 1.0 - waited.as_secs_f64() / window.elapsed().as_secs_f64().max(0.001);
                tracing::info!(
                    "drawing: {:.1} ms a frame on average; {} updates handled in {:.1} ms each; busy {:.0}% of the time, waiting on the server the rest",
                    drawn.as_secs_f64() * 1000.0 / f64::from(draws),
                    handlings,
                    handled.as_secs_f64() * 1000.0 / f64::from(handlings.max(1)),
                    busy.clamp(0.0, 1.0) * 100.0
                );
                (drawn, draws) = (Duration::ZERO, 0);
                (handled, handlings) = (Duration::ZERO, 0);
                (waited, window) = (Duration::ZERO, std::time::Instant::now());
            }
            last_commit = std::time::Instant::now();
            dirty = false;
            if !announced_first_frame {
                announced_first_frame = true;
                tracing::info!("first picture after {:?}", started.elapsed());
                on_update(RdpUpdate::FirstFrame);
            }
        }

        // No picture yet: nudge the pointer. krdp can sit on a new connection
        // until something arrives from the client (its session loop only
        // looks at the graphics channel when woken), and a desktop whose
        // screens have gone to sleep sends nothing until there is input.
        // Either way the connection hangs at the last step until the user
        // gives up; a small pointer move gets it going.
        if !announced_first_frame
            && nudges < NUDGE_LIMIT
            && started.elapsed() >= NUDGE_AFTER + NUDGE_EVERY * nudges
        {
            nudges += 1;
            // Still nothing after the first nudge: also ask for the whole
            // picture again, which makes krdp restart its screen capture,
            // the part that stalls (when an earlier connection's teardown
            // overlaps this one, say).
            if nudges >= 2 {
                counters.want_key_frame();
            }
            let x = (width / 2).saturating_add((nudges % 2) as u16);
            let y = height / 2;
            // What has come so far says which side stalled: nothing at all,
            // no surface (the server's capture never started), or updates
            // that didn't make a picture.
            tracing::info!(
                "no picture after {:?}; nudging the pointer (so far: {} KB, surface {:?}, codec {:?})",
                started.elapsed(),
                counters.bytes.load(std::sync::atomic::Ordering::Relaxed) / 1024,
                counters.surface(),
                counters.codec()
            );
            let events = input_db.apply([ironrdp::input::Operation::MouseMove(
                ironrdp::input::MousePosition { x, y },
            )]);
            for out in active_stage
                .process_fastpath_input(&mut image, &events)
                .map_err(|e| format!("input error: {e}"))?
            {
                if let ActiveStageOutput::ResponseFrame(frame) = out {
                    framed.write_all(&frame).map_err(write_failed)?;
                }
            }
        }

        // Forward everything queued since the last read. A closed channel
        // means the UI has let go of the session, which is a clean exit.
        pending.clear();
        loop {
            match input.try_recv() {
                Ok(RdpInput::Clipboard(text)) => clip.lock().unwrap().set_local(text),
                Ok(RdpInput::SaveFiles(dir)) => clip.lock().unwrap().start_download(&dir),
                Ok(RdpInput::CancelFiles) => clip.lock().unwrap().cancel_download(),
                Ok(RdpInput::OfferFiles(paths)) => clip.lock().unwrap().offer_files(&paths),
                Ok(RdpInput::MicMuted(muted)) => mic_muted = muted,
                Ok(RdpInput::Resize {
                    width,
                    height,
                    scale,
                }) => {
                    let (w, h) =
                        ironrdp_displaycontrol::pdu::MonitorLayoutEntry::adjust_display_size(
                            width, height,
                        );
                    pending_resize = Some((w, h, scale));
                }
                Ok(event) => pending.push(event),
                Err(std::sync::mpsc::TryRecvError::Empty) => break,
                Err(std::sync::mpsc::TryRecvError::Disconnected) => return Ok(()),
            }
        }
        if !pending.is_empty() {
            let mut events = Vec::new();
            // Moves by an amount (a captured mouse) between the rest, in
            // order: each run of them as one. While they go as relative
            // movement, so do the buttons: a button sent the usual way
            // carries the last place, which would throw the pointer back
            // there on every click.
            let mut start = 0;
            let mut by = (0i32, 0i32);
            let mut by_at = None;
            for (i, item) in pending.iter().enumerate() {
                match *item {
                    RdpInput::PointerMove { x, y } => {
                        pointer_at = (i32::from(x), i32::from(y));
                        moving_by = false;
                    }
                    RdpInput::Button { button, down } if moving_by => {
                        events.extend(input_db.apply(to_operations(&pending[start..i])));
                        start = i + 1;
                        // Kept in the input state too (its own event, which
                        // carries a place, not sent), so a release sent the
                        // usual way later still lets the button go.
                        let _ = input_db.apply(to_operations(std::slice::from_ref(item)));
                        events.push(relative_button(button, down));
                    }
                    RdpInput::PointerMoveBy { dx, dy, at } => {
                        moving_by = relative_mouse;
                        by_at = at.or(by_at);
                        events.extend(input_db.apply(to_operations(&pending[start..i])));
                        start = i + 1;
                        by = (by.0.saturating_add(dx), by.1.saturating_add(dy));
                        if matches!(pending.get(i + 1), Some(RdpInput::PointerMoveBy { .. })) {
                            continue;
                        }
                        let (w, h) = (i32::from(image.width()), i32::from(image.height()));
                        let reckoned = by_at.take().map(|(x, y)| (i32::from(x), i32::from(y)));
                        let moved = reckoned.unwrap_or((pointer_at.0 + by.0, pointer_at.1 + by.1));
                        pointer_at = (moved.0.clamp(0, w.max(1) - 1), moved.1.clamp(0, h.max(1) - 1));
                        if relative_mouse {
                            events.extend(relative_moves(by.0, by.1));
                            // Kept where it's reckoned, though not sent: a
                            // wheel turn can only go as an absolute event,
                            // and carries this place rather than where the
                            // pointer was before the mouse was captured.
                            let _ = input_db.apply([ironrdp::input::Operation::MouseMove(
                                ironrdp::input::MousePosition { x: pointer_at.0 as u16, y: pointer_at.1 as u16 },
                            )]);
                        } else {
                            events.extend(input_db.apply([ironrdp::input::Operation::MouseMove(
                                ironrdp::input::MousePosition { x: pointer_at.0 as u16, y: pointer_at.1 as u16 },
                            )]));
                        }
                        by = (0, 0);
                    }
                    _ => {}
                }
            }
            events.extend(input_db.apply(to_operations(&pending[start..])));
            for input in &pending {
                if let RdpInput::ReleaseAgain { scancode } = *input
                    && let Some(event) = release_again(&input_db, scancode)
                {
                    events.push(event);
                }
            }
            let outputs = active_stage
                .process_fastpath_input(&mut image, &events)
                .map_err(|e| format!("input error: {e}"))?;
            for out in outputs {
                match out {
                    ActiveStageOutput::ResponseFrame(frame) => {
                        framed.write_all(&frame).map_err(write_failed)?
                    }
                    // Client-side pointer rendering can change the image.
                    ActiveStageOutput::GraphicsUpdate(_) => {
                        counters.saw_bitmap();
                        dirty = true;
                    }
                    _ => {}
                }
            }
        }

        // Held until the server has opened the Display Control channel and
        // said what it accepts, however long that takes. A server that never
        // opens it (krdp keeps its own size) is never asked, rather than
        // asked on every pass of this loop.
        if let Some((w, h, scale)) = pending_resize
            && active_stage
                .get_dvc::<ironrdp_displaycontrol::client::DisplayControlClient>()
                .is_some_and(|dvc| dvc.processor().ready())
        {
            pending_resize = None;
            match resize_layout(w, h, scale).map(|layout| active_stage.encode_monitor_layout(&layout)) {
                Ok(Some(Ok(frame))) => framed.write_all(&frame).map_err(write_failed)?,
                Ok(Some(Err(e))) => tracing::warn!("resize request failed: {e}"),
                Err(e) => tracing::warn!("resize request failed: {e}"),
                Ok(None) => {}
            }
        }

        // The H.264 decoder has lost its place: ask for the whole picture
        // again, which restarts the stream from a key frame. Not more than
        // every couple of seconds, since the answer takes a moment.
        if counters.take_key_frame_request()
            && last_redraw.is_none_or(|t| t.elapsed() >= Duration::from_secs(2))
        {
            let (refresh, suppress) = redraw_support;
            let size = (image.width(), image.height());
            match active_stage.request_full_redraw(size.0, size.1, refresh, suppress) {
                Ok(frames) if !frames.is_empty() => {
                    tracing::info!("H.264: asked the server to start over from a key frame");
                    last_redraw = Some(std::time::Instant::now());
                    for frame in frames {
                        framed.write_all(&frame).map_err(write_failed)?;
                    }
                }
                Ok(_) => {}
                Err(e) => tracing::warn!("could not ask for a key frame: {e}"),
            }
        }

        // Microphone audio, captured on its own thread since the last pass.
        while let Ok(out) = outgoing.try_recv() {
            let messages = match out {
                MicOut::Messages(m) => m,
                // This machine's microphone couldn't be opened: said, so the
                // app doesn't wait for it.
                MicOut::Failed => {
                    on_update(RdpUpdate::MicrophoneFailed);
                    continue;
                }
            };
            mic_heard = Some(std::time::Instant::now());
            if !mic_open {
                mic_open = true;
                on_update(RdpUpdate::Microphone(true));
            }
            // Muted: the remote hears nothing until it's on again.
            if mic_muted {
                continue;
            }
            match active_stage.encode_dvc_messages(messages) {
                Ok(frame) => framed.write_all(&frame).map_err(write_failed)?,
                Err(e) => tracing::warn!("microphone data dropped: {e}"),
            }
        }

        if mic_open && mic_heard.is_some_and(|t| t.elapsed() > std::time::Duration::from_millis(1500)) {
            mic_open = false;
            on_update(RdpUpdate::Microphone(false));
        }

        if let Some(layout) = monitors.lock().unwrap().take_changed() {
            on_update(RdpUpdate::Monitors(layout));
        }

        // Clipboard work queued by the channel backend, or by a local copy.
        let (actions, received, formats, file_events) = {
            let mut shared = clip.lock().unwrap();
            (
                shared.actions.drain(..).collect::<Vec<_>>(),
                shared.received.drain(..).collect::<Vec<_>>(),
                shared.local_formats(),
                shared.file_events.drain(..).collect::<Vec<_>>(),
            )
        };
        for text in received {
            on_update(RdpUpdate::Clipboard(text));
        }
        for event in file_events {
            on_update(RdpUpdate::Files(event));
        }
        for action in actions {
            let Some(cliprdr) =
                active_stage.get_svc_processor_mut::<ironrdp_cliprdr::CliprdrClient>()
            else {
                break;
            };
            // Format lists are counted, to know which answer is the files'.
            let list = match &action {
                ClipAction::Advertise => Some(false),
                ClipAction::OfferFiles(_) => Some(true),
                _ => None,
            };
            let messages = match action {
                ClipAction::Advertise => cliprdr.initiate_copy(&formats),
                ClipAction::Fetch(format) => cliprdr.initiate_paste(format),
                ClipAction::Respond(text) => {
                    cliprdr.submit_format_data(ClipShared::response_for(text))
                }
                // File trouble is reported to the user, never fatal to the
                // session.
                ClipAction::OfferFiles(files) => match cliprdr.initiate_file_copy(files) {
                    Ok(m) => Ok(m),
                    Err(e) => {
                        tracing::warn!("offering files failed: {e}");
                        continue;
                    }
                },
                ClipAction::ServeFile(request) => {
                    let response = clip.lock().unwrap().serve_file(&request);
                    cliprdr.submit_file_contents(response)
                }
            }
            .map_err(|e| format!("clipboard error: {e}"))?;
            let frame = active_stage
                .process_svc_processor_messages(messages)
                .map_err(|e| format!("clipboard error: {e}"))?;
            framed.write_all(&frame).map_err(write_failed)?;
            if let Some(files) = list {
                clip.lock().unwrap().list_sent(files);
            }
        }

        // The next piece of a download, if one is waiting for it.
        let file_request = clip.lock().unwrap().next_file_request();
        if let Some(request) = file_request
            && let Some(cliprdr) =
                active_stage.get_svc_processor_mut::<ironrdp_cliprdr::CliprdrClient>()
        {
            match cliprdr.request_file_contents(request) {
                Ok(messages) => {
                    let frame = active_stage
                        .process_svc_processor_messages(messages)
                        .map_err(|e| format!("clipboard error: {e}"))?;
                    framed.write_all(&frame).map_err(write_failed)?;
                }
                Err(e) => {
                    tracing::warn!("file request refused: {e}");
                    clip.lock().unwrap().fail_download(
                        "The remote's clipboard changed before the files were saved.",
                    );
                }
            }
        }

        // Pieces of the remote's files being read here, from the folder
        // they're pasted from.
        let copy_requests = clip.lock().unwrap().next_copy_requests();
        for request in copy_requests {
            let stream_id = request.stream_id;
            let Some(cliprdr) =
                active_stage.get_svc_processor_mut::<ironrdp_cliprdr::CliprdrClient>()
            else {
                // Never sent, so never answered: its read fails now rather
                // than waiting forever.
                clip.lock().unwrap().copy_request_refused(stream_id);
                continue;
            };
            match cliprdr.request_file_contents(request) {
                Ok(messages) => {
                    let frame = active_stage
                        .process_svc_processor_messages(messages)
                        .map_err(|e| format!("clipboard error: {e}"))?;
                    framed.write_all(&frame).map_err(write_failed)?;
                }
                Err(e) => {
                    tracing::warn!("file request refused: {e}");
                    clip.lock().unwrap().copy_request_refused(stream_id);
                }
            }
        }

        // Lets clipboard locks the remote no longer needs go.
        if last_clip_timeouts.elapsed() >= Duration::from_secs(1) {
            last_clip_timeouts = std::time::Instant::now();
            if let Some(cliprdr) =
                active_stage.get_svc_processor_mut::<ironrdp_cliprdr::CliprdrClient>()
                && let Ok(messages) = cliprdr.drive_timeouts()
            {
                let frame = active_stage
                    .process_svc_processor_messages(messages)
                    .map_err(|e| format!("clipboard error: {e}"))?;
                if !frame.is_empty() {
                    framed.write_all(&frame).map_err(write_failed)?;
                }
            }
        }

        let reading = std::time::Instant::now();
        let read = framed.read_pdu();
        waited += reading.elapsed();
        let (action, payload) = match read {
            Ok(v) => v,
            // A read timeout just gives the loop a chance to present.
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => continue,
            Err(e) if e.kind() == std::io::ErrorKind::TimedOut => continue,
            // A clean close is the server's decision (someone ended the
            // session there), not the network failing.
            Err(e) if closed_by_peer(&e) => return Err(SERVER_CLOSED.to_owned()),
            Err(e) => return Err(format!("read failed: {e}")),
        };

        let handling = std::time::Instant::now();
        let outputs = active_stage
            .process(&mut image, action, &payload, framed.last_read_at())
            // The full report: the plain message is only "[payload error] PDU
            // error", which hides the channel, field and location that failed.
            .map_err(|e| format!("session error: {:#}", e.report()))?;

        if outputs
            .iter()
            .any(|o| matches!(o, ActiveStageOutput::GraphicsUpdate(_)))
        {
            handled += handling.elapsed();
            handlings += 1;
        }

        for out in outputs {
            match out {
                ActiveStageOutput::ResponseFrame(frame) => {
                    framed.write_all(&frame).map_err(write_failed)?
                }
                ActiveStageOutput::GraphicsUpdate(_) => {
                    counters.saw_bitmap();
                    dirty = true;
                }
                ActiveStageOutput::Terminate(reason) => {
                    // With its code, for the faces to say why in words.
                    return Err(failure::ended(SERVER_ENDED, &reason.to_string()));
                }
                ActiveStageOutput::DeactivateAll => {
                    // Servers without the graphics pipeline resize by tearing
                    // the session's graphics down and bringing them back at the
                    // new size, on the same connection.
                    image = reactivate(&mut framed, &mut active_stage, &activation)?;
                    dirty = true;
                }
                ActiveStageOutput::PointerDefault => {
                    on_update(RdpUpdate::Cursor(periscope_core::CursorUpdate::Default));
                }
                ActiveStageOutput::PointerHidden => {
                    on_update(RdpUpdate::Cursor(periscope_core::CursorUpdate::Hidden));
                }
                ActiveStageOutput::PointerBitmap(pointer) => {
                    on_update(RdpUpdate::Cursor(cursor_from_pointer(&pointer)));
                }
                ActiveStageOutput::AutoDetect(
                    ironrdp_pdu::rdp::autodetect::AutoDetectRequest::NetworkCharacteristicsResult {
                        base_rtt_ms,
                        average_rtt_ms,
                        ..
                    },
                ) if last_netchar.elapsed() >= std::time::Duration::from_secs(5) => {
                    // The round trip as the server measures it, which is
                    // what krdp paces its frames by. For Diagnostics, every
                    // few seconds.
                    last_netchar = std::time::Instant::now();
                    tracing::info!(
                        "server-measured round trip: average {average_rtt_ms} ms, lowest {base_rtt_ms:?} ms"
                    );
                }
                _ => {}
            }
        }
    }
}

/// Whether this client's Client Core Data says it sends relative mouse input
/// and speaks RDP 10.12 (0x00080011) or later, which a server needs before it
/// may take relative mouse events ([MS-RDPBCGR] 2.2.7.1.6,
/// INPUT_FLAG_MOUSE_RELATIVE). A captured mouse then moves as it is where the
/// server takes it; elsewhere it moves the pointer by as much.
const CLIENT_ANNOUNCES_RELATIVE: bool = true;

/// The one-monitor layout a resize asks for: [w]x[h] at the desktop [scale]
/// (clamped to 100..=500), with the device scale left at 100, as the
/// connection said it at the start (IronRDP's own resize derives 140 or 180
/// from the desktop scale; a server would then hear two different ones).
fn resize_layout(w: u32, h: u32, scale: Option<u32>) -> Result<ironrdp_displaycontrol::pdu::DisplayControlMonitorLayout, String> {
    use ironrdp_displaycontrol::pdu::{DeviceScaleFactor, DisplayControlMonitorLayout, MonitorLayoutEntry, MonitorOrientation};
    let orientation = if w < h { MonitorOrientation::Portrait } else { MonitorOrientation::Landscape };
    let mut entry = MonitorLayoutEntry::new_primary(w, h).map_err(|e| e.to_string())?.with_orientation(orientation);
    if let Some(scale) = scale {
        entry = entry
            .with_desktop_scale_factor(MonitorLayoutEntry::adjust_desktop_scale_factor(scale))
            .map_err(|e| e.to_string())?
            .with_device_scale_factor(DeviceScaleFactor::Scale100Percent);
    }
    DisplayControlMonitorLayout::new(&[entry]).map_err(|e| e.to_string())
}

/// A captured mouse's movement as RDP's relative mouse events, in pieces
/// each within what one carries.
fn relative_moves(mut dx: i32, mut dy: i32) -> Vec<ironrdp_pdu::input::fast_path::FastPathInputEvent> {
    use ironrdp_pdu::input::MouseRelPdu;
    use ironrdp_pdu::input::fast_path::FastPathInputEvent;
    use ironrdp_pdu::input::mouse_rel::PointerRelFlags;
    let mut out = Vec::new();
    while dx != 0 || dy != 0 {
        let x = dx.clamp(i32::from(i16::MIN), i32::from(i16::MAX));
        let y = dy.clamp(i32::from(i16::MIN), i32::from(i16::MAX));
        out.push(FastPathInputEvent::MouseEventRel(MouseRelPdu {
            flags: PointerRelFlags::MOVE,
            x_delta: x as i16,
            y_delta: y as i16,
        }));
        dx -= x;
        dy -= y;
    }
    out
}

/// A button (0 left, 1 middle, 2 right, 3 back, 4 forward) as RDP's
/// relative mouse event, which carries no place.
fn relative_button(button: u8, down: bool) -> ironrdp_pdu::input::fast_path::FastPathInputEvent {
    use ironrdp_pdu::input::MouseRelPdu;
    use ironrdp_pdu::input::fast_path::FastPathInputEvent;
    use ironrdp_pdu::input::mouse_rel::PointerRelFlags;
    let which = match button {
        1 => PointerRelFlags::BUTTON3,
        2 => PointerRelFlags::BUTTON2,
        3 => PointerRelFlags::XBUTTON1,
        4 => PointerRelFlags::XBUTTON2,
        _ => PointerRelFlags::BUTTON1,
    };
    let flags = if down { which | PointerRelFlags::DOWN } else { which };
    FastPathInputEvent::MouseEventRel(MouseRelPdu { flags, x_delta: 0, y_delta: 0 })
}

/// A raw release for [`RdpInput::ReleaseAgain`], or none while the key is
/// genuinely held (a physical key, say), which must not be cut short.
pub fn release_again(
    db: &ironrdp::input::Database,
    scancode: u16,
) -> Option<ironrdp_pdu::input::fast_path::FastPathInputEvent> {
    use ironrdp_pdu::input::fast_path::{FastPathInputEvent, KeyboardFlags};
    let sc = ironrdp::input::Scancode::from_u16(scancode);
    if db.is_key_pressed(sc) {
        return None;
    }
    // Extended keys are 0xE0xx here, as everywhere in Periscope.
    let mut flags = KeyboardFlags::RELEASE;
    if scancode & 0xFF00 == 0xE000 {
        flags |= KeyboardFlags::EXTENDED;
    }
    Some(FastPathInputEvent::KeyboardEvent(
        flags,
        u8::try_from(scancode & 0xFF).unwrap_or_default(),
    ))
}

/// Runs the Deactivation-Reactivation Sequence and returns a fresh image at
/// the new desktop size.
fn reactivate(
    framed: &mut ActiveFramed,
    active_stage: &mut ironrdp::session::ActiveStage,
    factory: &ironrdp_connector::connection_activation::ConnectionActivationFactory,
) -> Result<DecodedImage, String> {
    use ironrdp_connector::Sequence as _;
    use ironrdp_connector::connection_activation::ConnectionActivationState;

    let mut sequence = factory.create();
    let mut buf = ironrdp_core::WriteBuf::new();
    let deadline = std::time::Instant::now() + HANDSHAKE_TIMEOUT;
    loop {
        buf.clear();
        let written = match sequence.next_pdu_hint() {
            Some(hint) => {
                let pdu = loop {
                    match framed.read_by_hint(hint) {
                        Ok(pdu) => break pdu,
                        // The short session read timeout still applies here.
                        Err(e)
                            if matches!(
                                e.kind(),
                                std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                            ) =>
                        {
                            if std::time::Instant::now() > deadline {
                                return Err("the server did not finish resizing".to_owned());
                            }
                        }
                        // Closed right after deactivating: how FreeRDP servers
                        // (KDE's krdp) end a session on purpose, a Deactivate All
                        // then the disconnect. Not a failed resize to retry.
                        Err(e)
                            if matches!(
                                e.kind(),
                                std::io::ErrorKind::UnexpectedEof
                                    | std::io::ErrorKind::ConnectionReset
                                    | std::io::ErrorKind::ConnectionAborted
                            ) =>
                        {
                            return Err(format!("{SERVER_ENDED}: closed after deactivating"));
                        }
                        Err(e) => return Err(format!("read failed while resizing: {e}")),
                    }
                };
                if ends_session(&pdu) {
                    return Err(format!("{SERVER_ENDED}: after deactivating"));
                }
                let head: String = pdu.iter().take(24).map(|b| format!("{b:02x}")).collect();
                sequence
                    .step(&pdu, None, &mut buf)
                    .map_err(|e| format!("resize failed on frame {head}: {:#}", e.report()))
            }
            None => sequence
                .step_no_input(&mut buf)
                .map_err(|e| format!("resize failed: {:#}", e.report())),
        }?;
        if written.size().is_some() {
            framed.write_all(buf.filled()).map_err(write_failed)?;
        }
        if let ConnectionActivationState::Finalized {
            desktop_size,
            share_id,
            enable_server_pointer,
            pointer_software_rendering,
            static_channel_chunk_size,
            window_support_level,
            ..
        } = sequence.connection_activation_state()
        {
            if !active_stage.reactivate(
                sequence.io_channel_id(),
                sequence.user_channel_id(),
                share_id,
                enable_server_pointer,
                pointer_software_rendering,
                static_channel_chunk_size,
            ) {
                return Err("the server sent an invalid channel chunk size".to_owned());
            }
            active_stage.set_window_support_level(window_support_level);
            return Ok(DecodedImage::new(
                DECODE_FORMAT,
                desktop_size.width,
                desktop_size.height,
            ));
        }
    }
}

/// Whether [frame] is the server ending the session rather than bringing the
/// desktop back: a Disconnect Provider Ultimatum, or the Set Error Info PDU
/// that FreeRDP servers send just before one.
fn ends_session(frame: &[u8]) -> bool {
    use ironrdp_pdu::mcs::McsMessage;
    use ironrdp_pdu::rdp::headers::{ShareControlPdu, ShareDataPdu};
    if let Ok(ironrdp_pdu::x224::X224(McsMessage::DisconnectProviderUltimatum(_))) =
        ironrdp_core::decode::<ironrdp_pdu::x224::X224<McsMessage<'_>>>(frame)
    {
        return true;
    }
    let Ok(ctx) = ironrdp_pdu::mcs::decode_send_data_indication(frame) else {
        return false;
    };
    let Ok(share) = ironrdp_pdu::rdp::headers::decode_share_control(ctx) else {
        return false;
    };
    matches!(
        share.pdu,
        ShareControlPdu::Data(ref d)
            if matches!(d.share_data_pdu, ShareDataPdu::ServerSetErrorInfo(_))
    )
}

/// Converts IronRDP's decoded pointer. The accelerated target is straight
/// RGBA; pixels the server wants inverted come out as a checker pattern, the
/// nearest thing a plain image can show.
pub fn cursor_from_pointer(
    pointer: &ironrdp_graphics::pointer::DecodedPointer,
) -> periscope_core::CursorUpdate {
    let expected = usize::from(pointer.width) * usize::from(pointer.height) * 4;
    if pointer.width == 0 || pointer.height == 0 || pointer.bitmap_data.len() != expected {
        return periscope_core::CursorUpdate::Hidden;
    }
    periscope_core::CursorUpdate::Shape(periscope_core::CursorShape {
        width: pointer.width,
        height: pointer.height,
        hot_x: pointer.hotspot_x.min(pointer.width - 1),
        hot_y: pointer.hotspot_y.min(pointer.height - 1),
        rgba: pointer.bitmap_data.clone(),
    })
}

/// Copies the decoded framebuffer into the sink.
///
/// IronRDP decodes into one contiguous image, so this is a whole-frame blit
/// rather than per-rectangle. Tracking damage rectangles is the obvious
/// optimization once correctness is established.
fn present(image: &DecodedImage, sink: &Arc<dyn FrameSink>) {
    // Always the image's own dimensions: the stride of `data()` is derived
    // from them, so passing any other width would shear every row.
    sink.blit(0, 0, image.width(), image.height(), image.data());
}

type TlsUpgrade = (
    rustls::StreamOwned<rustls::ClientConnection, TcpStream>,
    Vec<u8>,
    ServerCertificate,
);

fn tls_upgrade(stream: TcpStream, server_name: String) -> Result<TlsUpgrade, String> {
    use std::io::Write as _;

    let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
    let mut config = rustls::ClientConfig::builder_with_provider(provider.clone())
        .with_safe_default_protocol_versions()
        .map_err(|e| format!("TLS configuration: {e}"))?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedLater::new(provider)))
        .with_no_client_auth();
    // CredSSP explicitly does not support TLS session resumption, and leaving
    // it on breaks NLA against some servers.
    config.resumption = rustls::client::Resumption::disabled();

    let server_name = rustls::pki_types::ServerName::try_from(server_name)
        .map_err(|e| format!("invalid server name: {e}"))?
        .to_owned();

    let connection = rustls::ClientConnection::new(Arc::new(config), server_name)
        .map_err(|e| format!("could not start TLS: {e}"))?;

    let mut tls = rustls::StreamOwned::new(connection, stream);
    // Drive the handshake so the peer certificate is available.
    tls.flush()
        .map_err(|e| format!("TLS handshake failed: {e}"))?;

    let cert = tls
        .conn
        .peer_certificates()
        .and_then(|c| c.first().cloned())
        .ok_or_else(|| "server presented no certificate".to_owned())?;

    let public_key = extract_public_key(&cert)?;
    let described = describe_certificate(&cert)?;
    Ok((tls, public_key, described))
}

fn extract_public_key(cert: &rustls::pki_types::CertificateDer<'_>) -> Result<Vec<u8>, String> {
    use x509_cert::der::Decode as _;
    let cert = x509_cert::Certificate::from_der(cert.as_ref())
        .map_err(|e| format!("could not parse certificate: {e}"))?;
    Ok(cert
        .tbs_certificate()
        .subject_public_key_info()
        .subject_public_key
        .as_bytes()
        .ok_or_else(|| "certificate public key is not byte aligned".to_owned())?
        .to_vec())
}

#[cfg(test)]
mod tests {

    /// A microphone that can't be opened (here: a format the capture won't
    /// take, the same failure as no device) is said to the session.
    #[test]
    fn a_microphone_that_cant_be_opened_is_said() {
        use ironrdp_rdpeai::client::RdpeaiCaptureHandler as _;
        let (outbox, outgoing) = std::sync::mpsc::channel();
        let mut capture = WatchedCapture { inner: ironrdp_rdpsnd_native::capture::RdpeaiCaptureBackend::new(), outbox };
        let not_pcm = ironrdp_rdpsnd::pdu::AudioFormat {
            format: ironrdp_rdpsnd::pdu::WaveFormat::ADPCM,
            n_channels: 1,
            n_samples_per_sec: 44_100,
            n_avg_bytes_per_sec: 22_050,
            n_block_align: 1024,
            bits_per_sample: 4,
            data: None,
        };
        let result = capture.open(&not_pcm, &not_pcm, 4096, Box::new(|_| {}));
        assert_ne!(result, ironrdp_rdpeai::pdu::OpenReplyPdu::S_OK);
        assert!(matches!(outgoing.try_recv(), Ok(MicOut::Failed)));
    }

    #[test]
    fn a_captured_mouse_goes_as_relative_events_within_what_each_carries() {
        use ironrdp_pdu::input::fast_path::FastPathInputEvent;
        use ironrdp_pdu::input::mouse_rel::PointerRelFlags;
        let moves = relative_moves(40000, -5);
        assert_eq!(moves.len(), 2);
        let deltas: Vec<(i16, i16)> = moves
            .iter()
            .map(|e| match e {
                FastPathInputEvent::MouseEventRel(m) => {
                    assert_eq!(m.flags, PointerRelFlags::MOVE);
                    (m.x_delta, m.y_delta)
                }
                _ => panic!("not relative"),
            })
            .collect();
        assert_eq!(deltas, vec![(32767, -5), (7233, 0)]);
        assert!(relative_moves(0, 0).is_empty());
        // Buttons carry no place: right down, then left up.
        match relative_button(2, true) {
            FastPathInputEvent::MouseEventRel(m) => {
                assert_eq!(m.flags, PointerRelFlags::BUTTON2 | PointerRelFlags::DOWN);
                assert_eq!((m.x_delta, m.y_delta), (0, 0));
            }
            _ => panic!("not relative"),
        }
        match relative_button(0, false) {
            FastPathInputEvent::MouseEventRel(m) => assert_eq!(m.flags, PointerRelFlags::BUTTON1),
            _ => panic!("not relative"),
        }
    }
    /// FreeRDP servers (KDE's krdp) end a session with a Deactivate All,
    /// then Set Error Info and a Disconnect Provider Ultimatum. Both of the
    /// last two must read as the server ending it, so it isn't retried.
    #[test]
    fn a_server_shutdown_is_recognised() {
        use ironrdp_pdu::mcs::{DisconnectProviderUltimatum, DisconnectReason, SendDataIndication};
        use ironrdp_pdu::rdp::client_info::CompressionType;
        use ironrdp_pdu::rdp::headers::{
            CompressionFlags, ShareControlHeader, ShareControlPdu, ShareDataHeader, ShareDataPdu,
            StreamPriority,
        };
        use ironrdp_pdu::rdp::server_error_info::{
            ErrorInfo, ProtocolIndependentCode, ServerSetErrorInfoPdu,
        };
        use ironrdp_pdu::x224::X224;

        let dpu = ironrdp_core::encode_vec(&X224(DisconnectProviderUltimatum::from_reason(
            DisconnectReason::UserRequested,
        )))
        .unwrap();
        assert!(super::ends_session(&dpu));

        let info = ironrdp_core::encode_vec(&ShareControlHeader {
            share_control_pdu: ShareControlPdu::Data(ShareDataHeader {
                share_data_pdu: ShareDataPdu::ServerSetErrorInfo(ServerSetErrorInfoPdu(
                    ErrorInfo::ProtocolIndependentCode(
                        ProtocolIndependentCode::RpcInitiatedDisconnect,
                    ),
                )),
                stream_priority: StreamPriority::Medium,
                compression_flags: CompressionFlags::empty(),
                compression_type: CompressionType::K8,
            }),
            pdu_source: 1002,
            share_id: 0x0001_03ea,
        })
        .unwrap();
        let frame = ironrdp_core::encode_vec(&X224(SendDataIndication {
            initiator_id: 1002,
            channel_id: 1003,
            user_data: info.into(),
        }))
        .unwrap();
        assert!(super::ends_session(&frame));

        // Anything else, such as the Demand Active a resize brings, is not.
        assert!(!super::ends_session(&[
            0x03, 0x00, 0x00, 0x07, 0x02, 0xf0, 0x80
        ]));
    }

    use super::*;
    use periscope_core::Credentials as CoreCredentials;

    #[test]
    fn keyboard_layout_reaches_the_server() {
        let mut c = config(AuthMode::Auto);
        c.keyboard_layout = 0x0407;
        assert_eq!(build_connector_config(&c).keyboard_layout, 0x0407);
    }

    fn config(auth: AuthMode) -> ConnectionConfig {
        ConnectionConfig {
            host: "198.51.100.10".to_owned(),
            port: 13391,
            credentials: CoreCredentials {
                username: "rdpuser".to_owned(),
                password: "secret".to_owned(),
                domain: None,
            },
            auth_mode: auth,
            desktop_size: (1920, 1080),
            certificate_pin: None,
            play_audio: false,
            scale_factor: None,
            quality: periscope_core::Quality::Auto,
            keyboard_layout: 0,
            shared_folder: None,
            microphone: false,
            hardware_decode: true,
            gateway: None,
            effects: Default::default(),
            monitors: Vec::new(),
        }
    }

    #[test]
    fn tls_is_always_enabled() {
        // A server wanting Enhanced RDP Security refuses the connection
        // outright otherwise, which was the first failure the spike hit.
        for mode in [AuthMode::Auto, AuthMode::TlsOnly, AuthMode::Nla] {
            assert!(build_connector_config(&config(mode)).enable_tls);
        }
    }

    #[test]
    fn egfx_is_always_advertised() {
        // krdp refuses clients that do not advertise the graphics pipeline.
        assert!(build_connector_config(&config(AuthMode::Auto)).support_dyn_vc_gfx_protocol);
    }

    #[test]
    fn a_resize_keeps_the_device_scale_the_connection_said() {
        use ironrdp_displaycontrol::pdu::{DeviceScaleFactor, MonitorOrientation};
        // A phone at 3x: the desktop scale goes, the device scale stays 100.
        let layout = resize_layout(1080, 2400, Some(300)).unwrap();
        let m = &layout.monitors()[0];
        assert_eq!(m.desktop_scale_factor(), Some(300));
        assert_eq!(m.device_scale_factor(), Some(DeviceScaleFactor::Scale100Percent));
        assert_eq!(m.orientation(), Some(MonitorOrientation::Portrait));
        // Out of range is clamped rather than refused.
        assert_eq!(resize_layout(1920, 1080, Some(900)).unwrap().monitors()[0].desktop_scale_factor(), Some(500));
        assert_eq!(resize_layout(1920, 1080, None).unwrap().monitors()[0].desktop_scale_factor(), None);
    }

    #[test]
    fn relative_mouse_is_announced() {
        // A server takes relative mouse events only from a client that says
        // so; IronRDP then announces RDP 10.12 rather than 5.
        assert!(build_connector_config(&config(AuthMode::Auto)).relative_mouse_input);
    }

    #[test]
    fn tls_only_disables_credssp() {
        // This is the KDE case: krdp compares a cleartext password that NLA
        // never supplies.
        assert!(!build_connector_config(&config(AuthMode::TlsOnly)).enable_credssp);
    }

    #[test]
    fn auto_and_nla_use_credssp() {
        assert!(build_connector_config(&config(AuthMode::Auto)).enable_credssp);
        assert!(build_connector_config(&config(AuthMode::Nla)).enable_credssp);
    }

    #[test]
    fn consecutive_pointer_moves_collapse_to_the_last() {
        use ironrdp::input::Operation;
        let ops = to_operations(&[
            RdpInput::PointerMove { x: 1, y: 1 },
            RdpInput::PointerMove { x: 2, y: 2 },
            RdpInput::PointerMove { x: 3, y: 3 },
        ]);
        assert_eq!(ops.len(), 1);
        assert!(matches!(ops[0], Operation::MouseMove(p) if p.x == 3 && p.y == 3));
    }

    #[test]
    fn a_click_between_moves_keeps_the_move_before_it() {
        // The pointer must be where the user clicked, so the move preceding a
        // button press cannot be dropped as redundant.
        use ironrdp::input::Operation;
        let ops = to_operations(&[
            RdpInput::PointerMove { x: 10, y: 20 },
            RdpInput::Button {
                button: 0,
                down: true,
            },
            RdpInput::PointerMove { x: 11, y: 21 },
        ]);
        assert_eq!(ops.len(), 3);
        assert!(matches!(ops[0], Operation::MouseMove(p) if p.x == 10));
        assert!(matches!(ops[1], Operation::MouseButtonPressed(_)));
    }

    #[test]
    fn right_button_maps_to_right() {
        use ironrdp::input::{MouseButton, Operation};
        let ops = to_operations(&[RdpInput::Button {
            button: 2,
            down: true,
        }]);
        assert!(matches!(
            ops[0],
            Operation::MouseButtonPressed(MouseButton::Right)
        ));
    }

    #[test]
    fn back_and_forward_map_to_x1_and_x2() {
        use ironrdp::input::{MouseButton, Operation};
        let ops = to_operations(&[
            RdpInput::Button {
                button: 3,
                down: true,
            },
            RdpInput::Button {
                button: 4,
                down: true,
            },
        ]);
        assert!(matches!(ops[0], Operation::MouseButtonPressed(MouseButton::X1)));
        assert!(matches!(ops[1], Operation::MouseButtonPressed(MouseButton::X2)));
    }

    #[test]
    fn an_invalid_codepoint_is_dropped_not_sent() {
        // 0xD800 is a lone surrogate, not a character.
        assert!(
            to_operations(&[RdpInput::Unicode {
                codepoint: 0xD800,
                down: true
            }])
            .is_empty()
        );
    }

    #[test]
    fn decodes_to_rgba_to_match_the_texture() {
        assert_eq!(
            DECODE_FORMAT,
            ironrdp_graphics::image_processing::PixelFormat::RgbA32
        );
    }

    #[test]
    fn the_requested_desktop_size_is_carried_through() {
        let c = build_connector_config(&config(AuthMode::Auto));
        assert_eq!(c.desktop_size.width, 1920);
        assert_eq!(c.desktop_size.height, 1080);
    }


    #[test]
    fn a_second_release_goes_out_unless_the_key_is_held() {
        use ironrdp::input::{Database, Operation, Scancode};
        use ironrdp_pdu::input::fast_path::{FastPathInputEvent, KeyboardFlags};

        let mut db = Database::new();
        // Typed and released: the second release goes out regardless.
        assert_eq!(
            release_again(&db, 0x12),
            Some(FastPathInputEvent::KeyboardEvent(
                KeyboardFlags::RELEASE,
                0x12
            ))
        );
        // An extended key keeps its flag.
        assert_eq!(
            release_again(&db, 0xE01D),
            Some(FastPathInputEvent::KeyboardEvent(
                KeyboardFlags::RELEASE | KeyboardFlags::EXTENDED,
                0x1D
            ))
        );
        // Held down (a physical key): left alone.
        let _ = db.apply([Operation::KeyPressed(Scancode::from_u16(0x12))]);
        assert_eq!(release_again(&db, 0x12), None);
    }

    #[test]
    fn low_bandwidth_turns_the_cosmetics_off_and_best_turns_them_on() {
        use ironrdp_pdu::rdp::client_info::PerformanceFlags as F;
        let none = periscope_core::Effects::default();
        let low = performance_flags(periscope_core::Quality::Bandwidth, none);
        assert!(low.contains(F::DISABLE_WALLPAPER | F::DISABLE_THEMING));
        assert!(!low.contains(F::ENABLE_FONT_SMOOTHING));
        let best = performance_flags(periscope_core::Quality::Best, none);
        assert!(best.contains(F::ENABLE_DESKTOP_COMPOSITION));
        assert!(!best.contains(F::DISABLE_WALLPAPER));
    }

    #[test]
    fn each_effect_overrides_the_preset() {
        use ironrdp_pdu::rdp::client_info::PerformanceFlags as F;
        use periscope_core::{Effects, Quality};
        // Low Bandwidth, but with the wallpaper and smooth fonts.
        let flags = performance_flags(
            Quality::Bandwidth,
            Effects {
                wallpaper: Some(true),
                font_smoothing: Some(true),
                ..Effects::default()
            },
        );
        assert!(!flags.contains(F::DISABLE_WALLPAPER));
        assert!(flags.contains(F::ENABLE_FONT_SMOOTHING));
        assert!(flags.contains(F::DISABLE_THEMING), "the rest as the preset has it");
        // Best, without animations or visual styles.
        let flags = performance_flags(
            Quality::Best,
            Effects {
                animations: Some(false),
                visual_styles: Some(false),
                ..Effects::default()
            },
        );
        assert!(flags.contains(F::DISABLE_FULLWINDOWDRAG | F::DISABLE_MENUANIMATIONS));
        assert!(flags.contains(F::DISABLE_THEMING));
        assert!(!flags.contains(F::DISABLE_WALLPAPER));
    }

    #[test]
    fn two_monitors_make_one_desktop_with_the_primary_at_the_origin() {
        use ironrdp::pdu::gcc::MonitorFlags;
        use periscope_core::ClientMonitor;
        let mut c = config(AuthMode::Auto);
        // A 1080p monitor, and the primary 1440p one to its right.
        c.monitors = vec![
            ClientMonitor {
                x: 0,
                y: 0,
                width: 1920,
                height: 1080,
                primary: false,
            },
            ClientMonitor {
                x: 1920,
                y: 0,
                width: 2560,
                height: 1440,
                primary: true,
            },
        ];
        let (size, layout) = monitor_layout(&c);
        assert_eq!((size.width, size.height), (4480, 1440));
        let monitors = layout.unwrap().monitors;
        assert!(monitors[0].flags.contains(MonitorFlags::PRIMARY));
        assert_eq!(
            (monitors[0].left, monitors[0].top, monitors[0].right, monitors[0].bottom),
            (0, 0, 2559, 1439)
        );
        assert_eq!(
            (monitors[1].left, monitors[1].top, monitors[1].right, monitors[1].bottom),
            (-1920, 0, -1, 1079)
        );
        // One monitor is just the window.
        c.monitors.truncate(1);
        let (size, layout) = monitor_layout(&c);
        assert_eq!((size.width, size.height), (1920, 1080));
        assert!(layout.is_none());
    }

    #[test]
    fn the_connection_type_follows_the_preset() {
        use periscope_core::Quality;
        assert_eq!(connection_type(Quality::Best), ConnectionType::Lan);
        assert_eq!(connection_type(Quality::Bandwidth), ConnectionType::BroadbandLow);
    }
}
