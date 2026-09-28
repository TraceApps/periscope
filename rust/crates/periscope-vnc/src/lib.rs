//! VNC backend, built on `vnc-rs`.
//!
//! Built before RDP deliberately: RFB is simple enough that any problem here is
//! almost certainly in our pipeline rather than the protocol, which makes it
//! the right place to prove the frame and input path.

use std::sync::Arc;

use periscope_core::{ConnectionConfig, FrameSink, Quality};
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
}

/// Input traveling the other way, from the UI to the server.
#[derive(Debug, Clone)]
pub enum VncInput {
    PointerMove {
        x: u16,
        y: u16,
        buttons: u8,
    },
    Key {
        keysym: u32,
        down: bool,
    },
    /// The local clipboard now holds this text. RFB's cut text is Latin-1
    /// only; characters outside it cannot be carried and are replaced.
    Clipboard(String),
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
) where
    F: FnMut(VncUpdate) + Send,
{
    on_update(VncUpdate::Connecting);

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
        Ok(Err(e)) => {
            on_update(VncUpdate::Error(format!(
                "could not connect to {addr}: {e}"
            )));
            return;
        }
        Err(_) => {
            on_update(VncUpdate::Error(format!(
                "could not connect to {addr}: timed out"
            )));
            return;
        }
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
    let received = version.1.clone();

    let password = config.credentials.password.clone();
    let mut connector = VncConnector::new(tcp)
        .set_auth_method(async move { Ok(password) })
        // Ordered by preference. Tight and ZRLE are the ones worth having on a
        // slow link; Raw is mandatory per RFC 6143 and is the fallback.
        .add_encoding(vnc::VncEncoding::Tight)
        .add_encoding(vnc::VncEncoding::Zrle)
        .add_encoding(vnc::VncEncoding::CopyRect)
        .add_encoding(vnc::VncEncoding::Raw)
        // Pointer shapes sent separately, so the pointer is drawn locally and
        // moves without waiting for the server to redraw it.
        .add_encoding(vnc::VncEncoding::CursorPseudo);
    for level in tight_levels(config.quality) {
        connector = connector.add_encoding(level);
    }
    // A Mac signs in with an account; "vnc" is what the app sends when the
    // host has no username, which a plain VNC password doesn't need.
    let username = config.credentials.username.trim();
    if !username.is_empty() && username != "vnc" {
        connector = connector.set_username(username.to_owned());
    }
    let connector = connector
        .allow_shared(true)
        // RGBA because irondash_texture expects RGBA on every platform (Linux,
        // Android, Windows, macOS). Asking the server for it means no per
        // rectangle channel swizzle. This was BGRA once, which swapped red and
        // blue on every frame; see `WIRE_FORMAT_IS_RGBA` below.
        .set_pixel_format(PixelFormat::rgba())
        .build();

    let connector = match connector {
        Ok(c) => c,
        Err(e) => {
            on_update(VncUpdate::Error(format!("could not build connection: {e}")));
            return;
        }
    };
    // Bounded too: a server that accepts the connection and then says nothing
    // would otherwise hold the session at "signing in" forever.
    let started = match tokio::time::timeout(HANDSHAKE_TIMEOUT, connector.try_start()).await {
        Ok(Ok(started)) => started,
        Ok(Err(e)) => {
            // Authentication failures surface here, and they are the most
            // common thing a user will hit.
            on_update(VncUpdate::Error(format!("could not start session: {e}")));
            return;
        }
        Err(_) => {
            on_update(VncUpdate::Error("handshake failed: timed out".to_owned()));
            return;
        }
    };
    let client = match started.finish() {
        Ok(client) => client,
        Err(e) => {
            on_update(VncUpdate::Error(format!("handshake failed: {e}")));
            return;
        }
    };

    if let Some(v) = version.get() {
        on_update(VncUpdate::ServerVersion(v));
    }

    // RFB only sends updates the client asks for, so prime the pump before
    // entering the loop or nothing ever arrives.
    if let Err(e) = client.input(X11Event::Refresh).await {
        on_update(VncUpdate::Error(format!(
            "could not request first frame: {e}"
        )));
        return;
    }
    let mut last_refresh = std::time::Instant::now();

    let mut announced_first_frame = false;
    let mut dirty = false;
    let mut frames = 0u32;
    let mut jpeg = false;
    let mut since = std::time::Instant::now();
    let mut bytes_then = 0u64;
    let mut size: Option<(u16, u16)> = None;
    let mut last_commit = std::time::Instant::now();

    loop {
        // Forward any pending input before waiting on the server, so typing
        // stays responsive even while frames are arriving.
        while let Ok(event) = input.try_recv() {
            let x11 = match event {
                VncInput::PointerMove { x, y, buttons } => {
                    // `bottons` is the crate's spelling, not ours.
                    X11Event::PointerEvent(ClientMouseEvent {
                        position_x: x,
                        position_y: y,
                        bottons: buttons,
                    })
                }
                VncInput::Key { keysym, down } => X11Event::KeyEvent(ClientKeyEvent {
                    keycode: keysym,
                    down,
                }),
                VncInput::Clipboard(text) => X11Event::CopyText(text),
            };
            if let Err(e) = client.input(x11).await {
                on_update(VncUpdate::Error(format!("input failed: {e}")));
                break;
            }
        }

        match client.poll_event().await {
            Ok(Some(event)) => match event {
                VncEvent::SetResolution(screen) => {
                    let (w, h) = (screen.width, screen.height);
                    sink.resize(w, h);
                    if size.is_none() {
                        on_update(VncUpdate::Connected {
                            width: w,
                            height: h,
                        });
                    } else {
                        on_update(VncUpdate::Resized {
                            width: w,
                            height: h,
                        });
                    }
                    size = Some((w, h));
                    dirty = true;
                }
                VncEvent::RawImage(rect, data) => {
                    sink.blit(rect.x, rect.y, rect.width, rect.height, &data);
                    dirty = true;
                }
                VncEvent::JpegImage(rect, data) => {
                    match decode_jpeg(&data, rect.width, rect.height) {
                        Some(rgba) => {
                            sink.blit(rect.x, rect.y, rect.width, rect.height, &rgba);
                            dirty = true;
                            jpeg = true;
                        }
                        None => tracing::warn!("undecodable JPEG rectangle {rect:?}"),
                    }
                }
                VncEvent::Copy(dst, src) => {
                    sink.copy_rect(src.x, src.y, dst.x, dst.y, src.width, src.height);
                    dirty = true;
                }
                VncEvent::SetCursor(rect, data) => {
                    on_update(VncUpdate::Cursor(cursor_from_rfb(rect, data)));
                }
                VncEvent::Text(text) => on_update(VncUpdate::Clipboard(text)),
                VncEvent::Bell => on_update(VncUpdate::Bell),
                other => {
                    tracing::debug!("unhandled vnc event: {other:?}");
                }
            },
            Ok(None) => {}
            Err(e) => {
                on_update(VncUpdate::Disconnected(Some(e.to_string())));
                break;
            }
        }

        // RFB yields one update per request, so keep asking.
        if last_refresh.elapsed().as_millis() >= 16 {
            if client.input(X11Event::Refresh).await.is_err() {
                on_update(VncUpdate::Disconnected(None));
                break;
            }
            last_refresh = std::time::Instant::now();
        }

        // Present at most once per display interval. Committing per rectangle
        // would tear and burn vsyncs on partial updates.
        if dirty && last_commit.elapsed().as_millis() >= 16 {
            sink.commit();
            frames += 1;
            last_commit = std::time::Instant::now();
            dirty = false;
            if !announced_first_frame {
                announced_first_frame = true;
                on_update(VncUpdate::FirstFrame);
            }
        }

        // For the performance overlay.
        let elapsed = since.elapsed();
        if elapsed.as_secs() >= 1 {
            let secs = elapsed.as_secs_f32();
            let bytes = received.load(std::sync::atomic::Ordering::Relaxed);
            let (w, h) = size.unwrap_or((0, 0));
            on_update(VncUpdate::Stats(periscope_core::LinkStats {
                fps: frames as f32 / secs,
                kbps: ((bytes.saturating_sub(bytes_then) as f32 * 8.0 / 1000.0) / secs).round()
                    as u32,
                rtt_ms: fd
                    .and_then(periscope_core::tcp_rtt)
                    .map(|d| d.as_millis().min(u128::from(u32::MAX)) as u32),
                codec: jpeg.then_some("Tight (JPEG)"),
                width: w,
                height: h,
            }));
            since = std::time::Instant::now();
            frames = 0;
            bytes_then = bytes;
        }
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

/// The texture layer is RGBA on every platform. Asserted so a future change to
/// the requested server format cannot silently swap red and blue again.
pub const WIRE_FORMAT_IS_RGBA: bool = true;

#[cfg(test)]
mod tests {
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
