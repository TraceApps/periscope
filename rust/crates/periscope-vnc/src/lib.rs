//! VNC backend, built on `vnc-rs`.
//!
//! Built before RDP deliberately: RFB is simple enough that any problem here is
//! almost certainly in our pipeline rather than the protocol, which makes it
//! the right place to prove the frame and input path.

use std::sync::Arc;
use std::time::{Duration, Instant};

use periscope_core::{ConnectionConfig, FrameSink, Quality};

mod tls;
mod tls_anon;
pub use tls::Trust;
use tokio::net::TcpStream;
use vnc::{ClientKeyEvent, ClientMouseEvent, PixelFormat, VncConnector, VncEvent, X11Event};

/// What the session reports back while it runs.
#[derive(Debug, Clone)]
pub enum VncUpdate {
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
    Clipboard(String),
    Cursor(periscope_core::CursorUpdate),
    Bell,
    Disconnected(Option<String>),
    Error(String),
    /// The protocol version the server announced ("RFB 003.889" is a Mac),
    /// once signed in.
    ServerVersion(String),
    /// How the session is doing, once a second.
    Stats(periscope_core::LinkStats),
    /// The monitors the desktop is made of, left to right, as (x, y, width,
    /// height); empty for a single screen. From the
    /// server's screen layout (ExtendedDesktopSize), which TigerVNC and
    /// other virtual desktops give per monitor.
    Monitors(Vec<(u16, u16, u16, u16)>),
    /// How it signed in: whether what's said is encrypted, and whether the
    /// server's identity was checked (a certificate) or not (anonymous TLS).
    Security { encrypted: bool, verified: bool },
    /// The desktop's name, as the server calls it.
    DesktopName(String),
}

/// Input traveling the other way, from the UI to the server.
#[derive(Debug, Clone)]
pub enum VncInput {
    /// Bits 0 to 2 left, middle, right; 3 to 6 the wheel; 7 back and 8
    /// forward.
    PointerMove {
        x: u16,
        y: u16,
        buttons: u16,
    },
    /// `keycode` is the key's XT scancode in QEMU's form (0xE0 0x4D as
    /// 0xCD), or 0 when unknown; servers with QEMU key events get it too.
    Key {
        keysym: u32,
        down: bool,
        keycode: u32,
    },
    /// The local clipboard now holds this text. Plain RFB cut text is
    /// Latin-1, so where the server has no extended clipboard, characters
    /// outside it go as "?".
    Clipboard(String),
    /// Ask the server to make the desktop this size (ExtendedDesktopSize's
    /// SetDesktopSize). Servers of real screens refuse, and are then left
    /// alone for the rest of the session.
    Resize { width: u16, height: u16 },
}

/// Turns an RFB cursor pseudo-rectangle into a cursor update. In that
/// rectangle x and y are the hotspot, not a position, and an empty one means
/// the server wants no pointer shown.
fn cursor_from_rfb(rect: vnc::Rect, rgba: Vec<u8>) -> periscope_core::CursorUpdate {
    let expected = usize::from(rect.width) * usize::from(rect.height) * 4;
    if rect.width == 0 || rect.height == 0 || rgba.len() != expected {
        return periscope_core::CursorUpdate::Hidden;
    }
    periscope_core::CursorUpdate::Shape(periscope_core::CursorShape {
        width: rect.width,
        height: rect.height,
        hot_x: rect.x.min(rect.width - 1),
        hot_y: rect.y.min(rect.height - 1),
        rgba,
    })
}

/// Runs one VNC session to completion.
///
/// Drives the protocol, writes pixels into `sink`, and reports lifecycle
/// changes through `on_update`. Returns when the session ends.
const CONNECT_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(10);
const HANDSHAKE_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(20);

pub async fn run_session<F>(
    config: &ConnectionConfig,
    sink: Arc<dyn FrameSink>,
    mut on_update: F,
    mut input: tokio::sync::mpsc::UnboundedReceiver<VncInput>,
    trust: Trust,
) where
    F: FnMut(VncUpdate) + Send,
{
    on_update(VncUpdate::Connecting);
    let trust = tls::SharedTrust::new(trust);
    let password = config.credentials.password.clone();
    let signed_in = match sign_in(config, password.clone(), &trust, &mut on_update).await {
        // TigerVNC keeps only the first 8 characters of a VNC password, and
        // its RSA-AES sign-in compares the whole one with those, so a longer
        // password refused there gets one more try as its first 8. The
        // classic VNC sign-in shortens it the same way on its own.
        Err(e)
            if e.contains(vnc::RA2_REFUSED)
                && password.chars().count() > 8
                && config.credentials.username.trim().is_empty() =>
        {
            let short: String = password.chars().take(8).collect();
            sign_in(config, short, &trust, &mut on_update).await
        }
        other => other,
    };
    let (client, fd, version) = match signed_in {
        Ok(signed_in) => signed_in,
        Err(message) => {
            on_update(VncUpdate::Error(message));
            return;
        }
    };
    let received = version.1.clone();

    if let Some(v) = version.get() {
        on_update(VncUpdate::ServerVersion(v));
    }
    let name = client.desktop_name().trim();
    if !name.is_empty() {
        on_update(VncUpdate::DesktopName(name.to_owned()));
    }
    let security = client.security();
    on_update(VncUpdate::Security {
        encrypted: security.encrypted(),
        verified: security.verified(),
    });

    let mut session = Session {
        client,
        sink,
        size: None,
        dirty: false,
        last_commit: Instant::now(),
        announced_first_frame: false,
        frames: 0,
        jpeg: false,
        since: Instant::now(),
        bytes_then: 0,
        error: None,
        clipboard: None,
        local_text: None,
        qemu_keys: false,
        extended_mouse: false,
        monitors: Vec::new(),
        continuous: false,
    };
    let resizer = Resizer::default();
    let mut stats = tokio::time::interval(STATS_EVERY);
    stats.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);

    // Everything below waits for something to happen: the server, the user,
    // or the next moment a picture can be shown. Nothing spins. vnc-rs asks
    // for the first full picture itself, so an update is already on its way.
    let reason = loop {
        let present_at = session.dirty.then(|| session.last_commit + PRESENT_EVERY);
        tokio::select! {
            // Input first, so typing stays responsive while frames stream in.
            biased;
            input_event = input.recv() => match input_event {
                Some(VncInput::Resize { width, height }) => {
                    resizer.request(&session.client, width, height);
                }
                Some(VncInput::Clipboard(text)) => {
                    if let Err(e) = session.offer_clipboard(text).await {
                        break Some(format!("input failed: {e}"));
                    }
                }
                Some(event) => {
                    let event = session.to_x11(event);
                    if let Err(e) = session.client.input(event).await {
                        break Some(format!("input failed: {e}"));
                    }
                }
                // The app closed the session.
                None => {
                    let _ = session.client.close().await;
                    return;
                }
            },
            event = session.client.recv_event() => match event {
                Ok(event) => {
                    if let Err(reason) = session.handle(event, &mut on_update).await {
                        break Some(reason);
                    }
                }
                // The engine stopped: the server hung up, or a rectangle
                // couldn't be read, which it reported just before.
                Err(_) => break session.error.take(),
            },
            _ = sleep_until_or_never(present_at) => session.present(&mut on_update),
            _ = stats.tick() => on_update(session.stats(&received, fd)),
        }
    };
    let _ = session.client.close().await;
    on_update(VncUpdate::Disconnected(reason));
}

/// Connects and signs in, up to a session ready to run.
async fn sign_in<F: FnMut(VncUpdate)>(
    config: &ConnectionConfig,
    password: String,
    trust: &tls::SharedTrust,
    on_update: &mut F,
) -> Result<(vnc::VncClient, Option<i32>, VersionSeen), String> {
    let addr = format!("{}:{}", config.host, config.port);
    // Bounded like RDP's, so a host that has gone away fails in seconds
    // rather than after the operating system's two-minute TCP timeout.
    let tcp = match tokio::time::timeout(CONNECT_TIMEOUT, TcpStream::connect(&addr)).await {
        // So a machine that goes to sleep mid-session ends it, rather than
        // leaving it frozen and looking connected.
        Ok(Ok(t)) => {
            periscope_core::keep_alive(&t);
            t
        }
        Ok(Err(e)) => return Err(format!("could not connect to {addr}: {e}")),
        Err(_) => return Err(format!("could not connect to {addr}: timed out")),
    };

    on_update(VncUpdate::Authenticating);
    // Kept for the round trip; the stream itself goes to vnc-rs.
    #[cfg(unix)]
    let fd = {
        use std::os::fd::AsRawFd;
        Some(tcp.as_raw_fd())
    };
    #[cfg(not(unix))]
    let fd: Option<i32> = None;
    let (tcp, version) = VersionTap::new(tcp);

    let mut connector = VncConnector::new(tcp)
        .set_auth_method(async move { Ok(password) })
        // Encrypted when the server offers it (VeNCrypt, or the older TLS
        // type, or RealVNC's RSA-AES); a certificate or server key is
        // pinned the way RDP's are.
        .set_tls(tls::upgrader(
            config.host.clone(),
            config.certificate_pin.clone(),
            trust.clone(),
        ))
        .set_key_check(tls::key_check(config.certificate_pin.clone(), trust.clone()))
        // Ordered by preference. Tight and ZRLE are the ones worth having on a
        // slow link; Raw is mandatory per RFC 6143 and is the fallback.
        .add_encoding(vnc::VncEncoding::Tight)
        .add_encoding(vnc::VncEncoding::Zrle)
        // For servers with neither of those.
        .add_encoding(vnc::VncEncoding::Hextile)
        .add_encoding(vnc::VncEncoding::Zlib)
        .add_encoding(vnc::VncEncoding::Trle)
        .add_encoding(vnc::VncEncoding::CopyRect)
        .add_encoding(vnc::VncEncoding::Raw)
        // Pointer shapes sent separately, so the pointer is drawn locally and
        // moves without waiting for the server to redraw it; with real
        // transparency where the server has it (TigerVNC).
        .add_encoding(vnc::VncEncoding::CursorWithAlphaPseudo)
        .add_encoding(vnc::VncEncoding::CursorPseudo)
        // The desktop changing size (a resolution change, a monitor plugged
        // in) resizes the session instead of ending it.
        .add_encoding(vnc::VncEncoding::ExtendedDesktopSizePseudo)
        .add_encoding(vnc::VncEncoding::DesktopSizePseudo)
        .add_encoding(vnc::VncEncoding::LastRectPseudo)
        .add_encoding(vnc::VncEncoding::DesktopNamePseudo)
        // A clipboard that carries any language, not only Latin-1.
        .add_encoding(vnc::VncEncoding::ExtendedClipboardPseudo)
        // Keys by where they are, not only what they type, so a virtual
        // machine's layout decides; QEMU (libvirt, Proxmox) and TigerVNC.
        .add_encoding(vnc::VncEncoding::QemuExtendedKeyEventPseudo)
        // Back and forward mouse buttons (TigerVNC).
        .add_encoding(vnc::VncEncoding::ExtendedMouseButtonsPseudo)
        // Changes pushed as they happen, without a round trip to ask for
        // each (TigerVNC, TurboVNC); fences keep that from flooding a slow
        // link.
        .add_encoding(vnc::VncEncoding::ContinuousUpdatesPseudo)
        .add_encoding(vnc::VncEncoding::FencePseudo);
    for level in tight_levels(config.quality) {
        connector = connector.add_encoding(level);
    }
    // A Mac signs in with an account; a plain VNC password needs none.
    let username = config.credentials.username.trim();
    if !username.is_empty() {
        connector = connector.set_username(username.to_owned());
    }
    let connector = connector
        .allow_shared(true)
        // RGBA because irondash_texture expects RGBA on every platform (Linux,
        // Android, Windows, macOS). Asking the server for it means no per
        // rectangle channel swizzle. This was BGRA once, which swapped red and
        // blue on every frame; tests/color_order.rs checks it against a real
        // server.
        .set_pixel_format(PixelFormat::rgba())
        .build();

    let connector = match connector {
        Ok(c) => c,
        Err(e) => return Err(format!("could not build connection: {e}")),
    };
    // Bounded too: a server that accepts the connection and then says nothing
    // would otherwise hold the session at "signing in" forever.
    let started = match tokio::time::timeout(HANDSHAKE_TIMEOUT, connector.try_start()).await {
        Ok(Ok(started)) => started,
        Ok(Err(e)) => {
            // Authentication failures surface here, and they are the most
            // common thing a user will hit.
            let message = e.to_string();
            return Err(
                if message.contains(periscope_core::tls::CERTIFICATE_REJECTED) {
                    // Exactly this, which the app recognizes.
                    periscope_core::tls::CERTIFICATE_REJECTED.to_owned()
                } else {
                    format!("could not start session: {message}")
                },
            );
        }
        Err(_) => return Err("handshake failed: timed out".to_owned()),
    };
    let client = started
        .finish()
        .map_err(|e| format!("handshake failed: {e}"))?;
    Ok((client, fd, version))
}

/// How often a picture is shown at most, and so the most the screen changes
/// per second: a 60 Hz display's refresh.
const PRESENT_EVERY: Duration = Duration::from_millis(16);
const STATS_EVERY: Duration = Duration::from_secs(1);

async fn sleep_until_or_never(at: Option<Instant>) {
    match at {
        Some(at) => tokio::time::sleep_until(at.into()).await,
        None => std::future::pending().await,
    }
}

/// A layout's screens as monitors, left to right as RDP's are; none for one
/// screen,
/// which needs no picking.
fn monitors_of(layout: &vnc::DesktopLayout) -> Vec<(u16, u16, u16, u16)> {
    if layout.screens.len() < 2 {
        return Vec::new();
    }
    let mut monitors: Vec<_> = layout
        .screens
        .iter()
        .map(|s| (s.x, s.y, s.width, s.height))
        .collect();
    monitors.sort_by_key(|&(x, y, _, _)| (x, y));
    monitors
}

/// A fence's Request bit, and the synchronization kinds (BlockBefore,
/// BlockAfter, SyncNext) this client honors by answering in order.
const FENCE_REQUEST: u32 = 1 << 31;
const FENCE_KINDS: u32 = 0b111;

/// The most clipboard text taken from or offered to a server.
const CLIPBOARD_TEXT_MAX: u32 = 10 * 1024 * 1024;

/// Whether plain RFB cut text, which is Latin-1, carries [text] whole. Text
/// it can't (any other script, an emoji) is never sent in that form beside
/// the extended one: the computer's clipboard would hold it with "?" for
/// what was lost, and its echo could come back here that way.
fn plain_form_carries(text: &str) -> bool {
    text.chars().all(|c| (c as u32) < 0x100)
}

fn provide_text(text: &str) -> vnc::ExtendedClipboard {
    vnc::ExtendedClipboard::Provide(vec![(
        vnc::ext_clipboard::TEXT,
        vnc::ext_clipboard::text_to_wire(text),
    )])
}

/// Remote resizes, one at a time: the library confirms each with the server
/// before the next, so a newer size waits and older ones are dropped.
#[derive(Default, Clone)]
struct Resizer(Arc<std::sync::Mutex<ResizeState>>);

#[derive(Default)]
struct ResizeState {
    wanted: Option<(u16, u16)>,
    running: bool,
    /// The server said no (a real screen) or can't: stop asking.
    refused: bool,
}

impl Resizer {
    fn request(&self, client: &vnc::VncClient, width: u16, height: u16) {
        {
            let mut state = self.0.lock().unwrap();
            if state.refused {
                return;
            }
            state.wanted = Some((width, height));
            if state.running {
                return;
            }
            state.running = true;
        }
        let this = self.clone();
        let client = client.clone();
        tokio::spawn(async move {
            loop {
                let next = {
                    let mut state = this.0.lock().unwrap();
                    match state.wanted.take() {
                        Some(size) => size,
                        None => {
                            state.running = false;
                            return;
                        }
                    }
                };
                match client.resize_desktop(next.0, next.1).await {
                    Ok(layout) => tracing::info!(
                        "remote desktop resized to {}x{}",
                        layout.width,
                        layout.height
                    ),
                    Err(e) => {
                        use vnc::ResizeError as E;
                        tracing::info!("remote resize to {next:?}: {e}");
                        if matches!(e, E::Denied(_) | E::UnsupportedLayout | E::Uncertain) {
                            let mut state = this.0.lock().unwrap();
                            state.refused = true;
                            state.wanted = None;
                        }
                    }
                }
            }
        });
    }
}


/// One signed-in session's state between events.
struct Session {
    client: vnc::VncClient,
    sink: Arc<dyn FrameSink>,
    size: Option<(u16, u16)>,
    /// Pixels have changed since the screen was last shown.
    dirty: bool,
    last_commit: Instant,
    announced_first_frame: bool,
    frames: u32,
    jpeg: bool,
    since: Instant,
    bytes_then: u64,
    /// What went wrong, when the engine reports it before stopping.
    error: Option<String>,
    /// What the server's extended clipboard can do, once it has said.
    clipboard: Option<u32>,
    /// This device's clipboard text, for when the server asks for it.
    local_text: Option<String>,
    /// The server takes keys with their scancodes (QEMU key events).
    qemu_keys: bool,
    /// The server takes buttons 8 and up (extended mouse buttons).
    extended_mouse: bool,
    /// The monitors last reported.
    monitors: Vec<(u16, u16, u16, u16)>,
    /// The server pushes updates as they happen, so none are asked for.
    continuous: bool,
}

impl Session {
    /// Input as the server can take it: with scancodes and extra buttons
    /// where it has those extensions.
    fn to_x11(&self, event: VncInput) -> X11Event {
        match event {
            VncInput::PointerMove { x, y, buttons } if self.extended_mouse => {
                X11Event::ExtendedPointerEvent {
                    position_x: x,
                    position_y: y,
                    mask: (buttons & 0x7F) as u8,
                    extended: (buttons >> 7) as u8,
                }
            }
            // Without the extension, bit 7 is button 8 (back) as it is;
            // forward has nowhere to go.
            VncInput::PointerMove { x, y, buttons } => X11Event::PointerEvent(ClientMouseEvent {
                position_x: x,
                position_y: y,
                // `bottons` is the crate's spelling, not ours.
                bottons: (buttons & 0xFF) as u8,
            }),
            VncInput::Key {
                keysym,
                down,
                keycode,
            } if self.qemu_keys && keycode != 0 => X11Event::QemuKeyEvent {
                keysym,
                keycode,
                down,
            },
            VncInput::Key { keysym, down, .. } => X11Event::KeyEvent(ClientKeyEvent {
                keycode: keysym,
                down,
            }),
            VncInput::Clipboard(_) | VncInput::Resize { .. } => {
                unreachable!("handled by the session loop")
            }
        }
    }

    async fn handle<F: FnMut(VncUpdate)>(
        &mut self,
        event: VncEvent,
        on_update: &mut F,
    ) -> Result<(), String> {
        match event {
            VncEvent::SetResolution(screen) => self.resize(screen.width, screen.height, on_update),
            VncEvent::DesktopUpdate(update) => {
                if let Some(layout) = update.layout {
                    if self.size != Some((layout.width, layout.height)) {
                        self.resize(layout.width, layout.height, on_update);
                    }
                    let monitors = monitors_of(&layout);
                    if monitors != self.monitors {
                        self.monitors = monitors.clone();
                        on_update(VncUpdate::Monitors(monitors));
                    }
                }
            }
            VncEvent::RawImage(rect, data) => {
                self.sink.blit(rect.x, rect.y, rect.width, rect.height, &data);
                self.dirty = true;
            }
            VncEvent::JpegImage(rect, data) => match decode_jpeg(&data, rect.width, rect.height) {
                Some(rgba) => {
                    self.sink.blit(rect.x, rect.y, rect.width, rect.height, &rgba);
                    self.dirty = true;
                    self.jpeg = true;
                }
                None => tracing::warn!("undecodable JPEG rectangle {rect:?}"),
            },
            VncEvent::Copy(dst, src) => {
                self.sink
                    .copy_rect(src.x, src.y, dst.x, dst.y, src.width, src.height);
                self.dirty = true;
            }
            VncEvent::UpdateEnd => {
                // One request outstanding at a time: the next is asked for
                // once this one has fully arrived, so the server is never
                // asked faster than it can answer. With continuous updates
                // the server sends them unasked.
                if !self.continuous {
                    self.client
                        .input(X11Event::Refresh)
                        .await
                        .map_err(|e| format!("could not request an update: {e}"))?;
                }
                if self.dirty && self.last_commit.elapsed() >= PRESENT_EVERY {
                    self.present(on_update);
                }
            }
            VncEvent::SetCursor(rect, data) => {
                on_update(VncUpdate::Cursor(cursor_from_rfb(rect, data)))
            }
            VncEvent::Text(text) => on_update(VncUpdate::Clipboard(text)),
            VncEvent::ExtendedClipboard(message) => {
                self.extended_clipboard(message, on_update)
                    .await
                    .map_err(|e| format!("clipboard failed: {e}"))?;
            }
            VncEvent::Bell => on_update(VncUpdate::Bell),
            VncEvent::DesktopName(name) => on_update(VncUpdate::DesktopName(name)),
            // First the server saying it has continuous updates, so they
            // go on; after that, the server having stopped them.
            VncEvent::EndOfContinuousUpdates => {
                let enable = !self.continuous;
                self.continuous = enable;
                let message = if enable {
                    X11Event::ContinuousUpdates(true)
                } else {
                    X11Event::Refresh
                };
                self.client
                    .input(message)
                    .await
                    .map_err(|e| format!("could not change updates: {e}"))?;
            }
            VncEvent::Fence { flags, payload } if flags & FENCE_REQUEST != 0 => {
                // Answered in order, after everything before it, which is
                // all three kinds of synchronization it can ask for.
                self.client
                    .input(X11Event::Fence {
                        flags: flags & FENCE_KINDS,
                        payload,
                    })
                    .await
                    .map_err(|e| format!("could not answer a fence: {e}"))?;
            }
            VncEvent::Supports(vnc::VncEncoding::QemuExtendedKeyEventPseudo) => {
                self.qemu_keys = true;
            }
            VncEvent::Supports(vnc::VncEncoding::ExtendedMouseButtonsPseudo) => {
                self.extended_mouse = true;
            }
            VncEvent::Error(message) => self.error = Some(format!("session error: {message}")),
            other => tracing::debug!("unhandled vnc event: {other:?}"),
        }
        Ok(())
    }

    /// The extended clipboard's side of the conversation: say what we can
    /// do, fetch text the server says it has, and hand ours over when asked.
    async fn extended_clipboard<F: FnMut(VncUpdate)>(
        &mut self,
        message: vnc::ExtendedClipboard,
        on_update: &mut F,
    ) -> Result<(), vnc::VncError> {
        use vnc::ExtendedClipboard as Clip;
        use vnc::ext_clipboard::{NOTIFY, PEEK, PROVIDE, REQUEST, TEXT, text_from_wire};
        let reply = match message {
            Clip::Caps { flags, .. } => {
                self.clipboard = Some(flags);
                Some(Clip::Caps {
                    flags: TEXT | REQUEST | PEEK | NOTIFY | PROVIDE,
                    sizes: vec![CLIPBOARD_TEXT_MAX],
                })
            }
            Clip::Notify(formats) if formats & TEXT != 0 => Some(Clip::Request(TEXT)),
            Clip::Notify(_) => None,
            Clip::Provide(items) => {
                if let Some((_, data)) = items.iter().find(|(format, _)| *format == TEXT) {
                    on_update(VncUpdate::Clipboard(text_from_wire(data)));
                }
                None
            }
            Clip::Request(formats) if formats & TEXT != 0 => {
                self.local_text.as_deref().map(provide_text)
            }
            Clip::Request(_) => None,
            Clip::Peek => Some(Clip::Notify(if self.local_text.is_some() {
                TEXT
            } else {
                0
            })),
        };
        if let Some(reply) = reply {
            self.client.input(X11Event::ExtendedClipboard(reply)).await?;
        }
        Ok(())
    }

    /// Offers this device's clipboard: announced, for the server to fetch,
    /// where the extended clipboard allows; as Latin-1 cut text otherwise.
    async fn offer_clipboard(&mut self, text: String) -> Result<(), vnc::VncError> {
        use vnc::ext_clipboard::{NOTIFY, PROVIDE, TEXT};
        let message = match self.clipboard {
            Some(flags) if flags & NOTIFY != 0 => {
                X11Event::ExtendedClipboard(vnc::ExtendedClipboard::Notify(TEXT))
            }
            Some(flags) if flags & PROVIDE != 0 => {
                // A server that takes the text outright but can't be told
                // of it first is libvncserver's (x11vnc, KRFB). Older ones
                // read the extended text and then drop it (x11vnc never set
                // the handler for it), so the plain cut text goes first:
                // where the extended one is taken it replaces that, and
                // where it isn't, the plain one is what's pasted. Only for
                // text the plain form can carry (see `plain_form_carries`).
                if plain_form_carries(&text) {
                    self.client.input(X11Event::CopyText(text.clone())).await?;
                }
                X11Event::ExtendedClipboard(provide_text(&text))
            }
            _ => X11Event::CopyText(text.clone()),
        };
        self.local_text = Some(text);
        self.client.input(message).await
    }

    fn resize<F: FnMut(VncUpdate)>(&mut self, width: u16, height: u16, on_update: &mut F) {
        // Continuous updates cover the area they were turned on for; a new
        // size needs them turned on again for the new area.
        if self.continuous {
            let client = self.client.clone();
            tokio::spawn(async move {
                let _ = client.input(X11Event::ContinuousUpdates(true)).await;
            });
        }
        self.sink.resize(width, height);
        on_update(if self.size.is_none() {
            VncUpdate::Connected { width, height }
        } else {
            VncUpdate::Resized { width, height }
        });
        self.size = Some((width, height));
        self.dirty = true;
    }

    /// Shows what has been drawn. Once per display interval at most:
    /// showing every rectangle would tear, and use up refreshes on partial
    /// pictures.
    fn present<F: FnMut(VncUpdate)>(&mut self, on_update: &mut F) {
        self.sink.commit();
        self.frames += 1;
        self.last_commit = Instant::now();
        self.dirty = false;
        if !self.announced_first_frame {
            self.announced_first_frame = true;
            on_update(VncUpdate::FirstFrame);
        }
    }

    /// For the performance overlay.
    fn stats(&mut self, received: &std::sync::atomic::AtomicU64, fd: Option<i32>) -> VncUpdate {
        let secs = self.since.elapsed().as_secs_f32().max(0.001);
        let bytes = received.load(std::sync::atomic::Ordering::Relaxed);
        let (w, h) = self.size.unwrap_or((0, 0));
        let stats = periscope_core::LinkStats {
            fps: self.frames as f32 / secs,
            kbps: ((bytes.saturating_sub(self.bytes_then) as f32 * 8.0 / 1000.0) / secs).round()
                as u32,
            rtt_ms: fd
                .and_then(periscope_core::tcp_rtt)
                .map(|d| d.as_millis().min(u128::from(u32::MAX)) as u32),
            codec: self.jpeg.then_some("Tight (JPEG)"),
            width: w,
            height: h,
        };
        self.since = Instant::now();
        self.frames = 0;
        self.bytes_then = bytes;
        VncUpdate::Stats(stats)
    }
}

/// Passes a stream through, keeping the first 12 bytes it reads: the
/// server's protocol version line, which vnc-rs does not hand on.
struct VersionTap<S> {
    inner: S,
    seen: Arc<std::sync::Mutex<Vec<u8>>>,
    /// Everything read, for the performance overlay.
    received: Arc<std::sync::atomic::AtomicU64>,
}

#[derive(Clone)]
struct VersionSeen(
    Arc<std::sync::Mutex<Vec<u8>>>,
    Arc<std::sync::atomic::AtomicU64>,
);

impl VersionSeen {
    fn get(&self) -> Option<String> {
        let bytes = self.0.lock().unwrap();
        (bytes.len() == 12).then(|| String::from_utf8_lossy(&bytes).trim().to_owned())
    }
}

impl<S> VersionTap<S> {
    fn new(inner: S) -> (Self, VersionSeen) {
        let seen = Arc::new(std::sync::Mutex::new(Vec::with_capacity(12)));
        let received = Arc::new(std::sync::atomic::AtomicU64::new(0));
        (
            Self {
                inner,
                seen: seen.clone(),
                received: received.clone(),
            },
            VersionSeen(seen, received),
        )
    }
}

impl<S: tokio::io::AsyncRead + Unpin> tokio::io::AsyncRead for VersionTap<S> {
    fn poll_read(
        mut self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
        buf: &mut tokio::io::ReadBuf<'_>,
    ) -> std::task::Poll<std::io::Result<()>> {
        let before = buf.filled().len();
        let result = std::pin::Pin::new(&mut self.inner).poll_read(cx, buf);
        if result.is_ready() {
            let fresh = (buf.filled().len() - before) as u64;
            self.received
                .fetch_add(fresh, std::sync::atomic::Ordering::Relaxed);
            let mut seen = self.seen.lock().unwrap();
            if seen.len() < 12 {
                let fresh = &buf.filled()[before..];
                let take = (12 - seen.len()).min(fresh.len());
                seen.extend_from_slice(&fresh[..take]);
            }
        }
        result
    }
}

impl<S: tokio::io::AsyncWrite + Unpin> tokio::io::AsyncWrite for VersionTap<S> {
    fn poll_write(
        mut self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
        buf: &[u8],
    ) -> std::task::Poll<std::io::Result<usize>> {
        std::pin::Pin::new(&mut self.inner).poll_write(cx, buf)
    }

    fn poll_flush(
        mut self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
    ) -> std::task::Poll<std::io::Result<()>> {
        std::pin::Pin::new(&mut self.inner).poll_flush(cx)
    }

    fn poll_shutdown(
        mut self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
    ) -> std::task::Poll<std::io::Result<()>> {
        std::pin::Pin::new(&mut self.inner).poll_shutdown(cx)
    }
}

/// The Tight quality and compression levels to ask for, by preset. Without
/// a quality level Tight servers never use JPEG, and a desktop with photos
/// or video on it crawls over anything slower than a LAN. Best stays
/// lossless.
pub fn tight_levels(quality: Quality) -> Vec<vnc::VncEncoding> {
    use vnc::VncEncoding as E;
    match quality {
        Quality::Best => vec![E::compress_level(1)],
        Quality::Auto => vec![E::jpeg_quality(8), E::compress_level(2)],
        Quality::Balanced => vec![E::jpeg_quality(6), E::compress_level(6)],
        Quality::Bandwidth => vec![E::jpeg_quality(3), E::compress_level(9)],
    }
}

/// A Tight JPEG rectangle as RGBA, or None if it isn't a JPEG of the size
/// the rectangle says.
pub fn decode_jpeg(data: &[u8], width: u16, height: u16) -> Option<Vec<u8>> {
    use zune_core::colorspace::ColorSpace;
    use zune_core::options::DecoderOptions;
    let mut decoder = zune_jpeg::JpegDecoder::new_with_options(
        std::io::Cursor::new(data),
        DecoderOptions::default().jpeg_set_out_colorspace(ColorSpace::RGBA),
    );
    let pixels = decoder.decode().ok()?;
    let (w, h) = decoder.dimensions()?;
    (w == usize::from(width) && h == usize::from(height) && pixels.len() == w * h * 4)
        .then_some(pixels)
}

#[cfg(test)]
mod tests {
    #[test]
    fn plain_cut_text_goes_beside_the_extended_form_only_when_it_carries_the_text() {
        // Latin-1 whole: ASCII, accents, the pound and section signs.
        assert!(super::plain_form_carries("pasted-from-here"));
        assert!(super::plain_form_carries("caf\u{e9} \u{a3}5 \u{a7}2\r\nline"));
        assert!(super::plain_form_carries(""));
        // Anything else would reach the computer with "?" in it: not sent that way.
        assert!(!super::plain_form_carries("price: 5 \u{20ac}"));
        assert!(!super::plain_form_carries("\u{2713} done"));
        assert!(!super::plain_form_carries("\u{65e5}\u{672c}\u{8a9e}"));
        assert!(!super::plain_form_carries("ok \u{1f600}"));
    }

    #[tokio::test]
    async fn the_version_tap_keeps_the_first_line() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let (mut server, client) = tokio::io::duplex(64);
        let (mut tap, seen) = super::VersionTap::new(client);
        server.write_all(b"RFB 003.889\nmore").await.unwrap();
        let mut buf = [0u8; 5];
        tap.read_exact(&mut buf).await.unwrap();
        assert_eq!(seen.get(), None, "only part of it read so far");
        let mut rest = [0u8; 11];
        tap.read_exact(&mut rest).await.unwrap();
        assert_eq!(seen.get().as_deref(), Some("RFB 003.889"));
    }

    #[test]
    fn requests_rgba_from_the_server() {
        let f = vnc::PixelFormat::rgba();
        // R,G,B,A in memory on a little-endian 32bpp pixel means red occupies
        // the lowest byte and blue the third.
        assert_eq!(f.red_shift, 0, "red must be the first byte");
        assert_eq!(f.blue_shift, 16, "blue must be the third byte");
        assert_eq!(f.bits_per_pixel, 32);
    }
}
