//! The surface Dart calls.
//!
//! Kept deliberately narrow. Everything crossing the bridge is either a small
//! value or a stream of events; decoded frames never cross as byte arrays,
//! because copying a multi-megabyte buffer per frame is the difference between
//! a remote desktop and a slideshow. Frames go to a platform texture instead.

use periscope_core::{AuthMode, ConnectionConfig, Credentials, Gateway, SharedFolder};

/// Mirrors `periscope_core::AuthMode` across the bridge.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BridgeAuthMode {
    Auto,
    TlsOnly,
    Nla,
}

impl From<BridgeAuthMode> for AuthMode {
    fn from(m: BridgeAuthMode) -> Self {
        match m {
            BridgeAuthMode::Auto => AuthMode::Auto,
            BridgeAuthMode::TlsOnly => AuthMode::TlsOnly,
            BridgeAuthMode::Nla => AuthMode::Nla,
        }
    }
}

/// Which backend to open a session with.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BridgeProtocol {
    Vnc,
    Rdp,
    /// Periscope's own agent.
    Agent,
}

/// What Dart sends to open a session.
#[derive(Clone)]
pub struct SessionRequest {
    pub protocol: BridgeProtocol,
    pub host: String,
    pub port: u16,
    pub username: String,
    pub password: String,
    pub auth_mode: BridgeAuthMode,
    pub width: u16,
    pub height: u16,
    /// SHA-256 of the certificate the user trusted before, if any.
    pub certificate_pin: Option<String>,
    /// Play the remote machine's sound on this device.
    pub play_audio: bool,
    /// Remote desktop scaling in percent, 100 to 500.
    pub scale_factor: Option<u32>,
    pub quality: BridgeQuality,
    /// Windows keyboard layout id of the remote, or 0 for the server's own.
    pub keyboard_layout: u32,
    /// A folder on this device to share with the remote as a drive.
    pub shared_folder_path: Option<String>,
    /// What the remote calls that drive.
    pub shared_folder_name: Option<String>,
    /// Send this device's microphone to the remote.
    pub microphone: bool,
    /// Let the device's video hardware decode H.264 where it can.
    pub hardware_decode: bool,
    /// A Remote Desktop Gateway to go through: host, with a port if not 443.
    pub gateway_endpoint: Option<String>,
    pub gateway_username: Option<String>,
    pub gateway_password: Option<String>,
    /// Desktop effects one by one over what `quality` chooses; `None`
    /// follows it (RDP).
    pub wallpaper: Option<bool>,
    pub animations: Option<bool>,
    pub visual_styles: Option<bool>,
    pub font_smoothing: Option<bool>,
    /// This computer's monitors, in physical pixels, for a session spread
    /// across all of them (RDP); empty for one window.
    pub monitors: Vec<BridgeClientMonitor>,
}

/// One of this computer's monitors, in physical pixels on the desktop.
#[derive(Debug, Clone, Copy)]
pub struct BridgeClientMonitor {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub primary: bool,
}

/// Redacts the password, as `periscope_core::Credentials` does.
impl std::fmt::Debug for SessionRequest {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SessionRequest")
            .field("protocol", &self.protocol)
            .field("host", &self.host)
            .field("port", &self.port)
            .field("username", &self.username)
            .field("password", &"<redacted>")
            .field("auth_mode", &self.auth_mode)
            .field("width", &self.width)
            .field("height", &self.height)
            .field("certificate_pin", &self.certificate_pin)
            .field("play_audio", &self.play_audio)
            .field("scale_factor", &self.scale_factor)
            .field("quality", &self.quality)
            .field("keyboard_layout", &self.keyboard_layout)
            .field("shared_folder_path", &self.shared_folder_path)
            .field("shared_folder_name", &self.shared_folder_name)
            .field("microphone", &self.microphone)
            .field("hardware_decode", &self.hardware_decode)
            .field("gateway_endpoint", &self.gateway_endpoint)
            .field("gateway_username", &self.gateway_username)
            .field("gateway_password", &"<redacted>")
            .finish()
    }
}

/// Mirrors `periscope_core::Quality` for the bridge.
#[derive(Debug, Clone, Copy)]
pub enum BridgeQuality {
    Auto,
    Best,
    Balanced,
    Bandwidth,
}

impl From<BridgeQuality> for periscope_core::Quality {
    fn from(q: BridgeQuality) -> Self {
        match q {
            BridgeQuality::Auto => Self::Auto,
            BridgeQuality::Best => Self::Best,
            BridgeQuality::Balanced => Self::Balanced,
            BridgeQuality::Bandwidth => Self::Bandwidth,
        }
    }
}

impl SessionRequest {
    pub(crate) fn to_config(&self) -> ConnectionConfig {
        ConnectionConfig {
            host: self.host.clone(),
            port: self.port,
            credentials: Credentials {
                username: self.username.clone(),
                password: self.password.clone(),
                domain: None,
            },
            auth_mode: self.auth_mode.into(),
            desktop_size: (self.width, self.height),
            certificate_pin: self.certificate_pin.clone(),
            play_audio: self.play_audio,
            scale_factor: self.scale_factor,
            quality: self.quality.into(),
            keyboard_layout: self.keyboard_layout,
            shared_folder: match (&self.shared_folder_path, &self.shared_folder_name) {
                (Some(path), name) if !path.is_empty() => Some(SharedFolder {
                    name: name
                        .clone()
                        .filter(|n| !n.is_empty())
                        .unwrap_or_else(|| "Periscope".to_owned()),
                    path: path.clone(),
                }),
                _ => None,
            },
            microphone: self.microphone,
            hardware_decode: self.hardware_decode,
            effects: periscope_core::Effects {
                wallpaper: self.wallpaper,
                animations: self.animations,
                visual_styles: self.visual_styles,
                font_smoothing: self.font_smoothing,
            },
            monitors: self
                .monitors
                .iter()
                .map(|m| periscope_core::ClientMonitor {
                    x: m.x,
                    y: m.y,
                    width: m.width,
                    height: m.height,
                    primary: m.primary,
                })
                .collect(),
            gateway: match &self.gateway_endpoint {
                Some(endpoint) if !endpoint.trim().is_empty() => Some(Gateway {
                    endpoint: endpoint.trim().to_owned(),
                    // A gateway usually takes the same account as the host.
                    username: self
                        .gateway_username
                        .clone()
                        .filter(|u| !u.is_empty())
                        .unwrap_or_else(|| self.username.clone()),
                    password: self
                        .gateway_password
                        .clone()
                        .filter(|p| !p.is_empty())
                        .unwrap_or_else(|| self.password.clone()),
                }),
                _ => None,
            },
        }
    }
}

/// Lifecycle updates streamed back to Dart.
///
/// `FirstFrame` is separate from `Connected` on purpose: a session can finish
/// its handshake, report success and still never decode anything, so the UI
/// must wait on pixels rather than on connection state.
#[derive(Debug, Clone)]
pub enum BridgeEvent {
    Connecting,
    Authenticating,
    Connected {
        width: u16,
        height: u16,
    },
    FirstFrame,
    Resized {
        width: u16,
        height: u16,
    },
    Clipboard {
        text: String,
    },
    Disconnected {
        reason: Option<String>,
    },
    Error {
        message: String,
    },
    /// The pointer should look like this image. `rgba` is straight alpha.
    CursorShape {
        width: u16,
        height: u16,
        hot_x: u16,
        hot_y: u16,
        rgba: Vec<u8>,
    },
    /// The pointer should be the system arrow.
    CursorDefault,
    /// The pointer should not be drawn.
    CursorHidden,
    /// The server rang the bell.
    Bell,
    /// The monitors the remote desktop is made of, left to right.
    Monitors {
        monitors: Vec<BridgeMonitor>,
    },
    /// What an RDP server says it runs: "windows", "unix", "mac" or "other".
    ServerPlatform {
        platform: String,
        /// The Windows build, from the NTLM challenge, when there was one.
        windows_build: Option<u32>,
    },
    /// The protocol version a VNC server announced, for telling a Mac.
    ServerVersion {
        version: String,
    },
    /// How a VNC session signed in: whether it's encrypted, and whether the
    /// server's identity was checked by certificate (anonymous TLS isn't).
    Security {
        encrypted: bool,
        verified: bool,
    },
    /// What a VNC server calls its desktop ("sam's X desktop").
    DesktopName {
        name: String,
    },
    /// How the session is doing, once a second, for the performance
    /// overlay.
    Stats {
        fps: f32,
        kbps: u32,
        rtt_ms: Option<u32>,
        codec: Option<String>,
        /// Agent sessions: how long a picture took to decode, in ms.
        decode_ms: Option<f32>,
        width: u16,
        height: u16,
        /// Agent sessions: pictures skipped in the last second because the
        /// decoder was behind, and gaps (lost packets) in what arrived.
        dropped: Option<u32>,
        gaps: Option<u32>,
    },
    /// Whether the server takes files over the clipboard (Windows does).
    FilesSupported {
        supported: bool,
    },
    /// The files on the remote's clipboard; empty once it holds none.
    RemoteFiles {
        files: Vec<BridgeRemoteFile>,
    },
    /// The remote's copied files, ready to paste on this computer: paths in
    /// a folder that reads them from the remote only as they're read
    /// (Linux). For the local clipboard, in place of saving them.
    RemoteFilesHere {
        paths: Vec<String>,
    },
    /// The server took (or refused) the files just offered, so a paste
    /// there now gets them.
    FilesOffered {
        ok: bool,
    },
    /// How a clipboard file transfer is going.
    FileTransfer {
        progress: BridgeTransfer,
    },
    /// The server's certificate is not the pinned one. The session is paused
    /// before sending credentials until Dart answers with
    /// `answer_rdp_certificate` (or `answer_vnc_certificate`).
    Certificate {
        sha256: String,
        subject: String,
        issuer: String,
        not_after: String,
        /// What was pinned before; `None` on first contact.
        previous: Option<String>,
    },
    /// Periscope's agent, letting this device in: "ask" with the ways it
    /// offers (pair, once, password, code), "wait" while someone at the
    /// computer decides, "wrong" after a wrong password or code, "ok" once
    /// in. `code` is the pairing code to compare with the computer's.
    AgentAuth {
        state: String,
        methods: Vec<String>,
        code: String,
    },
    /// The agent let this device in and is known by this fingerprint: pin
    /// it, so another computer answering there later is noticed.
    AgentTrusted { sha256: String },
    /// Connecting through a Periscope Server: this device's offer, for the
    /// app to post to the server; its answer goes back with
    /// `agent_server_answer`.
    AgentOffer { sdp: String },
    /// How the connection to the agent is doing: `level` "good", "fair" or
    /// "poor"; the round trip and loss (per thousand); the bitrate and frame
    /// rate now and with room for everything; the longest side the network
    /// allows when it's what shrinks the picture; and `path` "lan",
    /// "internet" or "relay".
    AgentQuality {
        level: String,
        rtt_ms: Option<u32>,
        loss: u32,
        kbps: u32,
        full_kbps: u32,
        fps: u32,
        full_fps: u32,
        side: Option<u32>,
        path: String,
    },
    /// An agent session dropped (another network, say) and is connecting
    /// again by itself, the last picture held; it's back with its next
    /// picture.
    AgentReconnecting,
    /// Where the agent's computer has its pointer, as fractions across and
    /// down the picture, while it's on a monitor shown (`shown`).
    AgentPointer { x: f64, y: f64, shown: bool },
    /// The virtual display asked for is made, and is this screen (after the
    /// monitors); or it's gone, or couldn't be made (None).
    AgentVirtualDisplay { screen: Option<u16> },
    /// Which screen (as agent_show_monitor numbers them) the agent's
    /// pointer is on, and which the window in use is on (None: not known),
    /// as they change: Follow Remote Cursor and Follow Remote Window Focus.
    AgentFollow { cursor: Option<u16>, focus: Option<u16> },
    /// The sign-in screen, lock screen or an admin prompt is up on an agent
    /// computer (or gone), which its agent can't show: it runs for one
    /// person, and only the service reaches those.
    AgentSignInScreen { up: bool },
    /// Pictures shown straight from the graphics card (card_texture_id's
    /// texture shows them), or through memory again.
    AgentPicturesOnCard { from_card: bool },
    /// The keyboard and mouse at an agent's computer: "on" (blocked),
    /// "off", "taken" (someone there took them back), or "refused" and why.
    AgentInputBlock { state: String, why: Option<String> },
    /// Privacy Mode at an agent's computer: "on", "off", "taken" (ended at
    /// the computer with Ctrl+Alt+Del, locked), "away" (it ended while this
    /// viewer was away, locked; said once as it comes back), "showing" (Windows shows
    /// something the page can't cover), "covered" (covered again), or
    /// "refused" with a word for why and the agent's English for it.
    AgentPrivacy { state: String, why: Option<String>, words: Option<String> },
    /// Someone helped from a browser started Periscope Help: their computer
    /// is this server device, to control there.
    AgentHandoff { device: i64 },
    /// A chat message from whoever's at the agent's computer: its id, their
    /// name, the text, and when (seconds since 1970).
    AgentChat { id: String, from: String, text: String, at: i64 },
    /// A chat message sent from here got there (its id).
    AgentChatAck { id: String },
    /// Whoever's at the agent's computer was shown the message [id] from
    /// here, and every one before it (an agent with chat_live).
    AgentChatSeen { id: String },
    /// Whoever's at the agent's computer is typing, or stopped.
    AgentChatTyping { typing: bool },
    /// Another viewer's drawing on the agent's computer: the "D" message's
    /// JSON, with "from" and "name" (see lib/features/draw/draw_logic.dart).
    AgentDraw { json: String },
    /// Who's on the agent's computer (Together): the "W" message's JSON
    /// (you, control, manage, people, asks, shown; see
    /// lib/features/session/together_logic.dart).
    AgentPeople { json: String },
    /// Where another person on the agent's computer points ([x], [y] as
    /// fractions of the picture), or that their pointer went ([shown]
    /// false).
    AgentPersonPointer { id: u32, x: f64, y: f64, shown: bool },
    /// Something among the people on the agent's computer (joined, left,
    /// asks, given, taken...): the "G" message's JSON.
    AgentGoings { json: String },
    /// The remote's microphone channel is taking audio (it asked for the
    /// microphone and a program there is listening), or stopped.
    Microphone { open: bool },
    /// This device's microphone couldn't be opened when the remote asked
    /// for it.
    MicrophoneFailed,
    /// A picture copied on the agent's computer, as PNG, for this clipboard.
    AgentClipboardImage { png: Vec<u8> },
    /// A printout from the agent's computer (Remote Printing): its file's
    /// name, its pages when the agent counted them, and the PDF.
    AgentPrinted { name: String, pages: Option<u32>, pdf: Vec<u8> },
    /// Files and folders copied on the agent's computer, to paste or save
    /// here: each one's full path there.
    AgentFilesCopied { files: Vec<AgentCopiedFile> },
    /// A controller on this device was touched for the first time this
    /// session (its name and layout): the app says whether it plays there.
    AgentControllerSeen { description: String },
    /// What the agent's computer is. `os_id` picks the logo (an os-release
    /// ID such as "arch", or "windows", "macos").
    AgentAbout {
        os_id: Option<String>,
        os_name: Option<String>,
        os_version: Option<String>,
        kernel: Option<String>,
        arch: Option<String>,
        host: Option<String>,
        desktop: Option<String>,
        session: Option<String>,
        gpu: Option<String>,
        encoder: Option<String>,
        /// Its files can be browsed and sent over the session.
        files: bool,
        /// Game controllers held here can play on it.
        gamepads: bool,
        /// A virtual display can be made there for this screen.
        virtual_display: bool,
        /// Chat with whoever's at it.
        chat: bool,
        /// Its chat says Sent, Seen and typing (and takes them from here).
        chat_live: bool,
        /// Game Mode there.
        game_mode: bool,
        /// Blocking the keyboard and mouse there, for this viewer.
        block_input: bool,
        /// Lock on Disconnect for this session, said only to a viewer who
        /// may change it (its owner or an admin, with control); None
        /// otherwise, or from an agent from before it.
        lock_on_disconnect: Option<bool>,
        /// What this viewer may not do there ("control": only watch), as
        /// the browser viewer reads it.
        limits: Vec<String>,
        /// It shows where a viewer that may only watch points (a browser
        /// being helped; a phone says so by its id).
        points: bool,
        /// A viewer's drawing shows there (Draw is offered).
        draws: bool,
        /// What's drawn there is in its picture too (else the viewer draws
        /// its own strokes over the picture).
        draws_in_picture: bool,
        /// Privacy Mode can be turned on there by this viewer.
        privacy: bool,
        /// Why not, as a word (see the agent's privacy.rs): "windows",
        /// "service", "linux", "other", "off", "rights", "layer". None when
        /// it can, or it isn't offered at all (a help session, watching
        /// only, an agent from before it).
        privacy_why: Option<String>,
        /// The name the computer's Privacy Mode page shows for this viewer
        /// (for the confirm); None from an older agent.
        privacy_name: Option<String>,
        /// How many people may be on it at once (Together); 0 from an agent
        /// from before it, which has one at a time.
        viewers: u8,
        /// Leave a Note: kept and shown there (true), can't be shown there
        /// (false: no desktop for the card), or None from an agent from
        /// before notes.
        notes: Option<bool>,
        /// It says which monitor its pointer is on (Follow Remote Cursor);
        /// None from an agent from before it.
        follows_cursor: Option<bool>,
        /// It says which monitor the window in use is on (Follow Remote
        /// Window Focus; not on Wayland); None from an agent from before it.
        follows_focus: Option<bool>,
        /// Port Forwarding for this viewer: "local" (to the computer
        /// itself), "lan" (to others near it too), or why not ("off",
        /// "rights", "help"); None from an agent from before it.
        forwards: Option<String>,
        /// A pen here goes as a pen there ("i", see agent_pen): Some(true);
        /// Some(false) where it can't (pen_why says why); None from an
        /// agent from before it.
        pen: Option<bool>,
        /// Why not: "uinput", "windows" or "other".
        pen_why: Option<String>,
        /// The session is recorded and kept on the computer's Periscope
        /// Server (Record Sessions): Some(true); None from an agent from
        /// before it.
        recorded: Option<bool>,
        /// Remote Printing for this viewer: "on", or why not ("off",
        /// "rights", "setup", "cups", "service", "other"); None from an
        /// agent from before it.
        printing: Option<String>,
    },
}

/// A file or folder on the remote's clipboard.
#[derive(Debug, Clone)]
pub struct BridgeRemoteFile {
    /// Its path within what was copied, `/`-separated.
    pub path: String,
    pub size: Option<u64>,
    pub directory: bool,
}

/// How a clipboard file transfer is going.
#[derive(Debug, Clone)]
pub struct BridgeTransfer {
    /// Sending to the remote, rather than saving its files.
    pub upload: bool,
    pub done: u64,
    pub total: u64,
    pub files_done: u32,
    pub files_total: u32,
    pub finished: bool,
    pub error: Option<String>,
    /// Where a finished download went, and each saved file within it.
    pub root: Option<String>,
    pub saved: Vec<String>,
}

/// Which protocol backends are compiled in and usable.
///
/// Lets the UI disable a protocol honestly instead of offering it and failing
/// at connect time.
#[derive(Debug, Clone)]
pub struct BackendSupport {
    pub vnc: bool,
    pub rdp: bool,
}

pub fn backend_support() -> BackendSupport {
    BackendSupport {
        vnc: true,
        rdp: true,
    }
}

/// Round-trips a value to prove the bridge is wired end to end.
pub fn bridge_ping(message: String) -> String {
    format!("periscope-rust: {message}")
}

/// Validates a session request without connecting, so a configuration
/// problem is said before a socket opens (each protocol's start calls it).
pub(crate) fn validate_session_request(request: SessionRequest) -> Option<String> {
    let protocol = request.protocol;
    let cfg = request.to_config();
    if cfg.host.trim().is_empty() {
        return Some("Host is empty".to_owned());
    }
    if cfg.port == 0 {
        return Some("Port must be between 1 and 65535".to_owned());
    }
    // VNC signs in with a password alone, bar a Mac's own sign-in.
    if protocol == BridgeProtocol::Rdp && cfg.credentials.username.trim().is_empty() {
        return Some("Username is empty".to_owned());
    }
    None
}

/// One remote monitor, in desktop pixels.
#[derive(Debug, Clone, Copy)]
pub struct BridgeMonitor {
    pub x: u32,
    pub y: u32,
    pub width: u32,
    pub height: u32,
}

impl From<periscope_core::CursorUpdate> for BridgeEvent {
    fn from(update: periscope_core::CursorUpdate) -> Self {
        match update {
            periscope_core::CursorUpdate::Default => BridgeEvent::CursorDefault,
            periscope_core::CursorUpdate::Hidden => BridgeEvent::CursorHidden,
            periscope_core::CursorUpdate::Shape(c) => BridgeEvent::CursorShape {
                width: c.width,
                height: c.height,
                hot_x: c.hot_x,
                hot_y: c.hot_y,
                rgba: c.rgba,
            },
        }
    }
}

impl From<periscope_core::LinkStats> for BridgeEvent {
    fn from(s: periscope_core::LinkStats) -> Self {
        BridgeEvent::Stats {
            fps: s.fps,
            kbps: s.kbps,
            rtt_ms: s.rtt_ms,
            codec: s.codec.map(str::to_owned),
            decode_ms: None,
            width: s.width,
            height: s.height,
            dropped: None,
            gaps: None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request() -> SessionRequest {
        SessionRequest {
            protocol: BridgeProtocol::Rdp,
            host: "198.51.100.159".to_owned(),
            port: 33892,
            username: "rdpuser".to_owned(),
            password: "secret".to_owned(),
            auth_mode: BridgeAuthMode::TlsOnly,
            width: 1920,
            height: 1080,
            certificate_pin: None,
            play_audio: false,
            scale_factor: None,
            quality: BridgeQuality::Auto,
            keyboard_layout: 0x0407,
            shared_folder_path: None,
            shared_folder_name: None,
            microphone: false,
            hardware_decode: true,
            gateway_endpoint: None,
            gateway_username: None,
            gateway_password: None,
            wallpaper: None,
            animations: None,
            visual_styles: None,
            font_smoothing: None,
            monitors: Vec::new(),
        }
    }

    #[test]
    fn a_complete_request_validates() {
        assert_eq!(validate_session_request(request()), None);
    }

    #[test]
    fn an_empty_host_is_rejected() {
        let mut r = request();
        r.host = "   ".to_owned();
        assert!(validate_session_request(r).is_some());
    }

    #[test]
    fn port_zero_is_rejected() {
        let mut r = request();
        r.port = 0;
        assert!(validate_session_request(r).is_some());
    }

    #[test]
    fn an_empty_username_is_rejected_for_rdp_only() {
        let mut r = request();
        r.protocol = BridgeProtocol::Rdp;
        r.username = String::new();
        assert!(validate_session_request(r.clone()).is_some());
        r.protocol = BridgeProtocol::Vnc;
        assert_eq!(validate_session_request(r), None);
    }

    #[test]
    fn auth_mode_maps_across_the_bridge() {
        assert_eq!(AuthMode::from(BridgeAuthMode::Auto), AuthMode::Auto);
        assert_eq!(AuthMode::from(BridgeAuthMode::TlsOnly), AuthMode::TlsOnly);
        assert_eq!(AuthMode::from(BridgeAuthMode::Nla), AuthMode::Nla);
    }

    #[test]
    fn backends_report_what_is_actually_built() {
        let s = backend_support();
        assert!(s.vnc, "VNC backend is implemented");
        assert!(s.rdp, "RDP backend is implemented");
    }
}

/// Sound on or off for a live session, without reconnecting: Periscope's
/// agent stops sending it; RDP (whose sound is agreed at connect) drops it
/// here. An error for a session with no sound to switch.
#[flutter_rust_bridge::frb(sync)]
pub fn set_session_sound(texture_id: i64, enabled: bool) -> Result<(), String> {
    super::agent::set_sound(texture_id, enabled)
        .or_else(|_| super::rdp::set_muted(texture_id, !enabled))
}

/// Sends this device's microphone to an RDP session's remote, or stops,
/// without reconnecting (the host's Send Microphone set it up). An error
/// for a session with no microphone channel to switch.
#[flutter_rust_bridge::frb(sync)]
pub fn set_session_microphone(texture_id: i64, enabled: bool) -> Result<(), String> {
    super::rdp::set_mic_muted(texture_id, !enabled)
}

/// A file or folder copied on an agent's computer.
#[derive(Debug, Clone)]
pub struct AgentCopiedFile {
    pub path: String,
    pub name: String,
    pub directory: bool,
    pub size: Option<i64>,
}
