//! Protocol-agnostic session types shared by every Periscope backend.
//!
//! The UI never talks to a protocol crate directly. It drives a [`Session`]
//! and consumes [`SessionEvent`]s, so RDP, VNC and anything added later are
//! interchangeable behind one surface.

mod link;
mod liveness;
pub mod ping;
pub mod tls;
pub use link::{LinkStats, tcp_rtt};
pub use liveness::keep_alive;

use std::fmt;

/// Pixel layout of a decoded frame. Backends decode into one of these and the
/// renderer uploads it to a platform texture without a further copy.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PixelFormat {
    Bgra8,
    Rgba8,
}

impl PixelFormat {
    pub const fn bytes_per_pixel(self) -> usize {
        4
    }
}

/// A decoded frame, owned by the backend until handed to the renderer.
pub struct Frame {
    pub width: u16,
    pub height: u16,
    pub format: PixelFormat,
    pub data: Vec<u8>,
}

impl fmt::Debug for Frame {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Frame")
            .field("width", &self.width)
            .field("height", &self.height)
            .field("format", &self.format)
            .field("bytes", &self.data.len())
            .finish()
    }
}

/// Everything the UI needs to render a connection's lifecycle.
///
/// `FirstFrame` exists as its own event deliberately. The Phase 0 spike showed
/// that a client can complete a handshake, report success and still never
/// decode anything, so "connected" is not the signal the UI should wait on.
#[derive(Debug)]
pub enum SessionEvent {
    Connecting,
    Authenticating,
    Connected { width: u16, height: u16 },
    FirstFrame,
    Frame(Frame),
    Resized { width: u16, height: u16 },
    Clipboard(String),
    Disconnected { reason: Option<String> },
    Error(String),
}

/// A pointer image from the server, drawn by the client over the desktop.
///
/// Servers that send these leave the pointer out of the framebuffer, so the
/// client can draw it at the local pointer position with no round trip.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CursorShape {
    pub width: u16,
    pub height: u16,
    /// The pixel within the image that is the actual pointer position.
    pub hot_x: u16,
    pub hot_y: u16,
    /// RGBA, straight (not premultiplied) alpha, row order.
    pub rgba: Vec<u8>,
}

/// What the client should draw as the pointer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CursorUpdate {
    /// The system's ordinary arrow.
    Default,
    /// No pointer at all, as over a video or a game.
    Hidden,
    Shape(CursorShape),
}

/// How a backend should authenticate.
///
/// Not an implementation detail: krdp 6.7.5 rejects NLA-only clients because it
/// compares a cleartext password that NLA never supplies, while most servers
/// expect NLA. The mode therefore has to be per host, not a global default.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AuthMode {
    /// Let the backend pick the strongest the server offers.
    Auto,
    /// TLS transport, credentials in the client info PDU.
    TlsOnly,
    /// CredSSP / NLA.
    Nla,
}

#[derive(Clone)]
pub struct Credentials {
    pub username: String,
    pub password: String,
    pub domain: Option<String>,
}

/// Redacts the password, so a config printed while debugging, or caught up
/// in an error message, never puts it in a log.
impl std::fmt::Debug for Credentials {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Credentials")
            .field("username", &self.username)
            .field("password", &"<redacted>")
            .field("domain", &self.domain)
            .finish()
    }
}

#[derive(Debug, Clone)]
pub struct ConnectionConfig {
    pub host: String,
    pub port: u16,
    pub credentials: Credentials,
    pub auth_mode: AuthMode,
    /// Requested size. Servers may override it; krdp always does.
    pub desktop_size: (u16, u16),
    /// SHA-256 of the server certificate the user has already trusted, as
    /// lowercase hex. Only meaningful for protocols that run over TLS.
    pub certificate_pin: Option<String>,
    /// Play the remote machine's sound here. Only RDP carries audio.
    pub play_audio: bool,
    /// Desktop scaling for the remote session, in percent (100 to 500), so
    /// text is readable on a dense screen. `None` leaves it to the server.
    pub scale_factor: Option<u32>,
    pub quality: Quality,
    /// The remote's keyboard layout as a Windows layout id (0x0407 is
    /// German), so a Windows session starts with it; 0 leaves the server's.
    pub keyboard_layout: u32,
    /// A folder on this device to show the remote as a drive (RDP only).
    pub shared_folder: Option<SharedFolder>,
    /// Send this device's microphone to the remote (RDP only).
    pub microphone: bool,
    /// Let the device's video hardware decode H.264 where it can (RDP;
    /// Android for now). Off keeps it on the CPU.
    pub hardware_decode: bool,
    /// Reach the host through a Remote Desktop Gateway (RDP only).
    pub gateway: Option<Gateway>,
    /// Desktop effects set one by one, over what `quality` chooses (RDP;
    /// Windows honors them, krdp streams its screen as it is).
    pub effects: Effects,
    /// This computer's monitors, for a session spread across all of them
    /// (RDP). Two or more make the remote desktop one screen per monitor;
    /// fewer leaves `desktop_size` as it is.
    pub monitors: Vec<ClientMonitor>,
}

/// One of this computer's monitors, in physical pixels on the desktop.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ClientMonitor {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub primary: bool,
}

/// Each desktop effect on or off, or `None` for what the quality preset
/// chooses.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Effects {
    pub wallpaper: Option<bool>,
    /// Menu and window animations, and window contents while dragging.
    pub animations: Option<bool>,
    /// Themes: rounded, shaded windows rather than flat ones.
    pub visual_styles: Option<bool>,
    pub font_smoothing: Option<bool>,
}

/// A local folder the remote sees as a drive, e.g. `\\tsclient\Periscope`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SharedFolder {
    /// What the remote calls the drive.
    pub name: String,
    /// The folder's path on this device.
    pub path: String,
}

/// A Remote Desktop Gateway (MS-TSGU) and the account to sign in to it with.
#[derive(Clone, PartialEq, Eq)]
pub struct Gateway {
    /// Host, with a port if not 443.
    pub endpoint: String,
    pub username: String,
    pub password: String,
}

/// Redacts the password.
impl std::fmt::Debug for Gateway {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Gateway")
            .field("endpoint", &self.endpoint)
            .field("username", &self.username)
            .field("password", &"<redacted>")
            .finish()
    }
}

/// How much picture to trade for bandwidth.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Quality {
    /// Let the server judge from the connection.
    #[default]
    Auto,
    /// Everything on, for a fast network.
    Best,
    /// Wallpaper and animations off.
    Balanced,
    /// Everything cosmetic off.
    Bandwidth,
}

/// A live connection to one host.
pub trait Session: Send {
    fn connect(&mut self, config: &ConnectionConfig) -> anyhow::Result<()>;
    fn poll_event(&mut self) -> Option<SessionEvent>;
    fn disconnect(&mut self) -> anyhow::Result<()>;
}

/// Pluggable video decode, so H.264 can be added per platform later without
/// touching the protocol crates. krdp negotiates RemoteFX Progressive by
/// default, so AVC is an optimization for Windows and AVD hosts, not a
/// prerequisite.
pub trait VideoDecoder: Send {
    fn decode(&mut self, payload: &[u8]) -> anyhow::Result<Option<Frame>>;
    fn codec_name(&self) -> &'static str;
}

/// Where a protocol backend writes decoded pixels.
///
/// Backends deal in rectangles because every remote desktop protocol sends
/// partial updates; sending whole frames would throw away the main reason
/// these protocols are usable over a slow link. The implementation behind this
/// owns the actual framebuffer and decides when to present it, so a backend
/// never needs to know a texture exists.
pub trait FrameSink: Send + Sync {
    /// The remote desktop size changed. Invalidates the framebuffer.
    fn resize(&self, width: u16, height: u16);

    /// Copies a decoded rectangle in. `data` is RGBA, `width * height * 4`
    /// bytes, in row order. RGBA because that is what the texture layer
    /// consumes on every platform, so no backend should need to swizzle.
    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]);

    /// Moves a rectangle within the framebuffer, for protocols that send a
    /// copy instruction rather than pixels (VNC CopyRect, RDP scroll).
    fn copy_rect(&self, src_x: u16, src_y: u16, dst_x: u16, dst_y: u16, width: u16, height: u16);

    /// Everything since the last commit forms one frame. Presenting per
    /// rectangle instead would tear and waste vsyncs.
    fn commit(&self);

    /// A surface a video decoder can draw into itself, where the platform
    /// has one (an Android `ANativeWindow`): the picture then never passes
    /// through the processor. Valid for as long as the sink.
    fn video_surface(&self) -> Option<VideoSurface> {
        None
    }

    /// A decoder is drawing into [`Self::video_surface`] (or has stopped):
    /// while it is, the sink draws nothing there itself.
    fn video_surface_in_use(&self, _in_use: bool) {}

    /// Whether a copy of the picture is wanted in the sink's own buffer
    /// (for a screenshot) while a decoder draws into [`Self::video_surface`],
    /// where the picture can't be read back. Asking clears it.
    fn snapshot_wanted(&self) -> bool {
        false
    }
}

/// A platform surface for a video decoder; see [`FrameSink::video_surface`].
#[derive(Debug, Clone, Copy)]
pub struct VideoSurface(pub std::ptr::NonNull<std::ffi::c_void>);

// SAFETY: a native window may be used from any thread; the sink keeps it
// alive.
unsafe impl Send for VideoSurface {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn debug_output_never_contains_the_password() {
        let credentials = Credentials {
            username: "sam".to_owned(),
            password: "hunter2-very-secret".to_owned(),
            domain: None,
        };
        let config = ConnectionConfig {
            host: "10.0.0.1".to_owned(),
            port: 3389,
            credentials: credentials.clone(),
            auth_mode: AuthMode::Auto,
            desktop_size: (1280, 720),
            certificate_pin: None,
            play_audio: false,
            scale_factor: None,
            quality: Quality::Auto,
            keyboard_layout: 0,
            shared_folder: None,
            microphone: false,
            hardware_decode: true,
            gateway: None,
            effects: Default::default(),
            monitors: Vec::new(),
        };
        for printed in [
            format!("{credentials:?}"),
            format!("{config:?}"),
            format!("{config:#?}"),
        ] {
            assert!(!printed.contains("hunter2"), "{printed}");
            assert!(printed.contains("sam"));
        }
    }
}
