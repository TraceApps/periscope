//! End to end against a real RDP server running in this process.
//!
//! Proves three things no unit test can: that the client completes a full
//! connection sequence, that decoded pixels come out RGBA (a solid red desktop
//! must read back as red, not blue), and that pointer and keyboard input reach
//! the server as the events that were sent.

use std::net::{SocketAddr, TcpListener};
use std::num::{NonZeroU16, NonZeroUsize};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use bytes::Bytes;
use ironrdp::server::{
    BitmapUpdate, CredentialDecision, CredentialValidationError, CredentialValidator, Credentials,
    DesktopSize, DisplayUpdate, KeyboardEvent, MouseEvent, PixelFormat, RdpServer,
    RdpServerDisplay, RdpServerDisplayUpdates, RdpServerInputHandler, ServerResult, TlsIdentityCtx,
};
use ironrdp::server::{
    CliprdrServerFactory, RGBAPointer, ServerEvent, ServerEventSender, SoundServerFactory,
};
use ironrdp_cliprdr::backend::{ClipboardMessage, CliprdrBackend, CliprdrBackendFactory};
use ironrdp_cliprdr::pdu::{
    ClipboardFormat, ClipboardFormatId, ClipboardFormatName, ClipboardGeneralCapabilityFlags,
    FileContentsFlags, FileContentsRequest, FileContentsResponse, FileDescriptor,
    FormatDataRequest, FormatDataResponse, LockDataId, OwnedFormatDataResponse,
};
use ironrdp_rdpsnd::client::RdpsndClientHandler;
use ironrdp_rdpsnd::pdu::{AudioFormat, PitchPdu, VolumePdu, WaveFormat};
use ironrdp_rdpsnd::server::{
    NegotiatedFormat, RdpsndError, RdpsndServerHandler, RdpsndServerMessage,
};
use periscope_core::{AuthMode, ConnectionConfig, FrameSink};
use periscope_rdp::{
    CERTIFICATE_REJECTED, RdpInput, RdpUpdate, ServerCertificate, run_session_with_audio,
};

const WIDTH: u16 = 640;
const HEIGHT: u16 = 480;
const USER: &str = "loopback";
const PASSWORD: &str = "loopback-password";

#[derive(Debug, Clone, PartialEq, Eq)]
enum Seen {
    Move(u16, u16),
    RelMove(i32, i32),
    Button { pressed: bool },
    Key { code: u8, pressed: bool },
}

#[derive(Clone, Default)]
struct Recorder(Arc<Mutex<Vec<Seen>>>, Arc<tokio::sync::Notify>);

impl RdpServerInputHandler for Recorder {
    fn keyboard(&mut self, event: KeyboardEvent) {
        let seen = match event {
            KeyboardEvent::Pressed { code, .. } => Seen::Key {
                code,
                pressed: true,
            },
            KeyboardEvent::Released { code, .. } => Seen::Key {
                code,
                pressed: false,
            },
            _ => return,
        };
        self.0.lock().unwrap().push(seen);
    }

    fn mouse(&mut self, event: MouseEvent) {
        let seen = match event {
            MouseEvent::Move { x, y } => Seen::Move(x, y),
            MouseEvent::RelMove { x, y } => Seen::RelMove(x, y),
            MouseEvent::Button { pressed, .. } => Seen::Button { pressed },
            _ => return,
        };
        self.0.lock().unwrap().push(seen);
        self.1.notify_one();
    }
}

/// A desktop that starts red and, when asked for a new layout, resizes and
/// repaints itself green, as a server supporting dynamic resize does.
struct RedDesktop {
    size: (u16, u16),
    layouts: Arc<Mutex<Vec<String>>>,
    resize_tx: tokio::sync::mpsc::UnboundedSender<(u16, u16)>,
    // Shared because the server asks for a new update stream after every
    // reactivation, and each must still hear about later resizes.
    resize_rx: Arc<tokio::sync::Mutex<tokio::sync::mpsc::UnboundedReceiver<(u16, u16)>>>,
    /// Set for a desktop that draws nothing until input arrives, as krdp
    /// can when its screens are asleep.
    wait_for_input: Option<Arc<tokio::sync::Notify>>,
}

impl RedDesktop {
    fn new(layouts: Arc<Mutex<Vec<String>>>) -> Self {
        let (resize_tx, resize_rx) = tokio::sync::mpsc::unbounded_channel();
        Self {
            size: (WIDTH, HEIGHT),
            layouts,
            resize_tx,
            resize_rx: Arc::new(tokio::sync::Mutex::new(resize_rx)),
            wait_for_input: None,
        }
    }
}

struct OneFrame {
    step: u8,
    wait_for_input: Option<Arc<tokio::sync::Notify>>,
    /// The desktop size this stream paints: red at the original size, green
    /// after a resize, so the test can tell which one it is looking at.
    size: (u16, u16),
    resizes: Arc<tokio::sync::Mutex<tokio::sync::mpsc::UnboundedReceiver<(u16, u16)>>>,
}

fn solid(width: u16, height: u16, bgra: [u8; 4]) -> DisplayUpdate {
    let data: Vec<u8> = bgra
        .iter()
        .copied()
        .cycle()
        .take(usize::from(width) * usize::from(height) * 4)
        .collect();
    DisplayUpdate::Bitmap(BitmapUpdate {
        x: 0,
        y: 0,
        width: NonZeroU16::new(width).unwrap(),
        height: NonZeroU16::new(height).unwrap(),
        format: PixelFormat::BgrA32,
        data: Bytes::from(data),
        stride: NonZeroUsize::new(usize::from(width) * 4).unwrap(),
    })
}

/// The pointer the test server shows: 32x32, hotspot (5, 7), solid opaque
/// blue sent as B, G, R, A. The client must report it as RGBA blue.
const CURSOR_SIZE: u16 = 32;
const CURSOR_HOT: (u16, u16) = (5, 7);

#[async_trait::async_trait]
impl RdpServerDisplayUpdates for OneFrame {
    async fn next_update(&mut self) -> ServerResult<Option<DisplayUpdate>> {
        // Cancel safe, as ironrdp-server needs (it polls this in a select!
        // beside its timers and channels): the step moves on only once its
        // update is made, so a wait cut short starts again at the same step.
        match self.step + 1 {
            1 => {
                if let Some(input) = &self.wait_for_input {
                    input.notified().await;
                }
                self.step = 1;
                let (w, h) = self.size;
                // BgrA32 lays bytes out as B, G, R, A: red is [0, 0, 255, 255].
                let color = if self.size == (WIDTH, HEIGHT) {
                    [0, 0, 255, 255]
                } else {
                    [0, 255, 0, 255]
                };
                Ok(Some(solid(w, h, color)))
            }
            2 => {
                self.step = 2;
                let blue = [255u8, 0, 0, 255];
                Ok(Some(DisplayUpdate::RGBAPointer(RGBAPointer {
                    cache_index: 0,
                    width: CURSOR_SIZE,
                    height: CURSOR_SIZE,
                    hot_x: CURSOR_HOT.0,
                    hot_y: CURSOR_HOT.1,
                    data: blue
                        .iter()
                        .copied()
                        .cycle()
                        .take(usize::from(CURSOR_SIZE) * usize::from(CURSOR_SIZE) * 4)
                        .collect(),
                })))
            }
            _ => {
                // Wait for a resize; the stream must not end, which the
                // server would read as the display going away. The server
                // then reactivates and asks for a new stream, which paints.
                let next = self.resizes.lock().await.recv().await;
                match next {
                    Some((w, h)) => Ok(Some(DisplayUpdate::Resize(DesktopSize {
                        width: w,
                        height: h,
                    }))),
                    None => {
                        std::future::pending::<()>().await;
                        unreachable!()
                    }
                }
            }
        }
    }
}

#[async_trait::async_trait]
impl RdpServerDisplay for RedDesktop {
    async fn size(&mut self) -> DesktopSize {
        DesktopSize {
            width: self.size.0,
            height: self.size.1,
        }
    }

    async fn updates(&mut self, _ctx: ironrdp_server::DisplayContext) -> ServerResult<Box<dyn RdpServerDisplayUpdates>> {
        Ok(Box::new(OneFrame {
            step: 0,
            wait_for_input: self.wait_for_input.clone(),
            size: self.size,
            resizes: self.resize_rx.clone(),
        }))
    }

    fn request_layout(&mut self, layout: ironrdp_displaycontrol::pdu::DisplayControlMonitorLayout) {
        self.layouts.lock().unwrap().push(format!("{layout:?}"));
        if let Some(primary) = layout.monitors().first() {
            let text = format!("{primary:?}");
            // The entry's fields are private; its Debug output is not.
            let field = |name: &str| -> Option<u16> {
                let at = text.find(&format!("{name}: "))? + name.len() + 2;
                text[at..]
                    .split(|c: char| !c.is_ascii_digit())
                    .next()?
                    .parse()
                    .ok()
            };
            if let (Some(w), Some(h)) = (field("width"), field("height")) {
                self.size = (w, h);
                let _ = self.resize_tx.send((w, h));
            }
        }
    }
}

/// Keeps the most recent committed framebuffer.
#[derive(Default)]
struct Capture {
    size: Mutex<(u16, u16)>,
    pixels: Mutex<Vec<u8>>,
    commits: Mutex<u32>,
}

impl FrameSink for Capture {
    fn resize(&self, width: u16, height: u16) {
        *self.size.lock().unwrap() = (width, height);
        *self.pixels.lock().unwrap() = vec![0; usize::from(width) * usize::from(height) * 4];
    }

    fn blit(&self, x: u16, y: u16, width: u16, height: u16, data: &[u8]) {
        let (fw, _) = *self.size.lock().unwrap();
        let mut pixels = self.pixels.lock().unwrap();
        let row = usize::from(width) * 4;
        for r in 0..usize::from(height) {
            let dst = ((usize::from(y) + r) * usize::from(fw) + usize::from(x)) * 4;
            if let Some(target) = pixels.get_mut(dst..dst + row) {
                target.copy_from_slice(&data[r * row..(r + 1) * row]);
            }
        }
    }

    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}

    fn commit(&self) {
        *self.commits.lock().unwrap() += 1;
    }
}

impl Capture {
    fn center_pixel(&self) -> [u8; 4] {
        let (w, h) = *self.size.lock().unwrap();
        let i = ((usize::from(h) / 2) * usize::from(w) + usize::from(w) / 2) * 4;
        let p = self.pixels.lock().unwrap();
        [p[i], p[i + 1], p[i + 2], p[i + 3]]
    }
}

fn free_port() -> u16 {
    TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port()
}

fn write_identity(dir: &std::path::Path) -> (TlsIdentityCtx, String) {
    // IronRDP's server builds its TLS from the process's default crypto
    // provider; with the whole workspace built, rustls has two (aws-lc-rs
    // and ring) and won't guess, so the test names one.
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    let cert = rcgen::generate_simple_self_signed(vec!["localhost".to_owned()]).unwrap();
    let cert_path = dir.join("cert.pem");
    let key_path = dir.join("key.pem");
    std::fs::write(&cert_path, cert.cert.pem()).unwrap();
    std::fs::write(&key_path, cert.signing_key.serialize_pem()).unwrap();
    let digest = aws_lc_rs::digest::digest(&aws_lc_rs::digest::SHA256, cert.cert.der());
    let sha256 = digest.as_ref().iter().map(|b| format!("{b:02x}")).collect();
    (
        TlsIdentityCtx::init_from_paths(&cert_path, &key_path).unwrap(),
        sha256,
    )
}

fn wait_for(deadline: Duration, mut done: impl FnMut() -> bool) -> bool {
    let start = Instant::now();
    while start.elapsed() < deadline {
        if done() {
            return true;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    done()
}

/// Counts every credential check, so a test can prove none happened.
struct CountingValidator(Arc<AtomicUsize>);

#[async_trait::async_trait]
impl CredentialValidator for CountingValidator {
    async fn validate(
        &self,
        credentials: &Credentials,
    ) -> Result<CredentialDecision, CredentialValidationError> {
        self.0.fetch_add(1, Ordering::SeqCst);
        Ok(
            if credentials.username == USER && credentials.password == PASSWORD {
                CredentialDecision::Accept
            } else {
                CredentialDecision::Reject
            },
        )
    }
}

/// The server end of the clipboard: pastes whatever the client offers, and
/// hands over [`SERVER_TEXT`] when the client asks.
#[derive(Clone, Default)]
struct ServerClipboard {
    sender: Arc<Mutex<Option<tokio::sync::mpsc::UnboundedSender<ServerEvent>>>>,
    received: Arc<Mutex<Vec<String>>>,
    /// Files the client pasted here.
    received_files: Arc<Mutex<Vec<PastedFile>>>,
    pasting: Arc<Mutex<Vec<FileDescriptor>>>,
}

/// A file's name and contents.
type PastedFile = (String, Vec<u8>);

/// What the server "copies" when a test copies files there: a small file,
/// and one big enough to take several requests.
fn server_files() -> Vec<(&'static str, Vec<u8>)> {
    vec![
        ("notes.txt", b"from the server".to_vec()),
        (
            "big.bin",
            (0..2_500_000u32).map(|i| (i % 251) as u8).collect(),
        ),
    ]
}

const SERVER_TEXT: &str = "copied on the server ✓";

impl ServerClipboard {
    fn send(&self, message: ClipboardMessage) {
        if let Some(tx) = self.sender.lock().unwrap().as_ref() {
            let _ = tx.send(ServerEvent::Clipboard(message));
        }
    }

    /// Ends the session from the server's side, as someone disconnecting it
    /// there would.
    fn quit(&self) {
        if let Some(tx) = self.sender.lock().unwrap().as_ref() {
            let _ = tx.send(ServerEvent::Quit("ended on the server".to_owned()));
        }
    }

    /// Acts as if someone copied files on the server.
    fn copy_files(&self) {
        self.send(ClipboardMessage::SendInitiateFileCopy(
            server_files()
                .into_iter()
                .map(|(name, data)| FileDescriptor::new(name).with_file_size(data.len() as u64))
                .collect(),
        ));
    }

    /// Acts as if someone copied text on the server.
    fn copy(&self) {
        self.send(ClipboardMessage::SendInitiateCopy(vec![
            ClipboardFormat::new(ClipboardFormatId::CF_UNICODETEXT),
        ]));
    }
}

impl CliprdrBackendFactory for ServerClipboard {
    fn build_cliprdr_backend(&self) -> Box<dyn CliprdrBackend> {
        Box::new(ServerClipboardBackend(self.clone()))
    }
}

impl ServerEventSender for ServerClipboard {
    fn set_sender(&mut self, sender: tokio::sync::mpsc::UnboundedSender<ServerEvent>) {
        *self.sender.lock().unwrap() = Some(sender);
    }
}

impl CliprdrServerFactory for ServerClipboard {}

struct ServerClipboardBackend(ServerClipboard);

impl std::fmt::Debug for ServerClipboardBackend {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("ServerClipboardBackend")
    }
}

impl ironrdp_core::AsAny for ServerClipboardBackend {
    fn as_any(&self) -> &dyn std::any::Any {
        self
    }
    fn as_any_mut(&mut self) -> &mut dyn std::any::Any {
        self
    }
}

impl CliprdrBackend for ServerClipboardBackend {
    fn temporary_directory(&self) -> &str {
        ""
    }
    fn client_capabilities(&self) -> ClipboardGeneralCapabilityFlags {
        ClipboardGeneralCapabilityFlags::USE_LONG_FORMAT_NAMES
            | ClipboardGeneralCapabilityFlags::STREAM_FILECLIP_ENABLED
            | ClipboardGeneralCapabilityFlags::FILECLIP_NO_FILE_PATHS
            | ClipboardGeneralCapabilityFlags::CAN_LOCK_CLIPDATA
    }
    fn on_ready(&mut self) {}
    fn on_request_format_list(&mut self) {}
    fn on_process_negotiated_capabilities(&mut self, _: ClipboardGeneralCapabilityFlags) {}
    fn on_remote_copy(&mut self, formats: &[ClipboardFormat]) {
        if formats
            .iter()
            .any(|f| f.id() == ClipboardFormatId::CF_UNICODETEXT)
        {
            self.0.send(ClipboardMessage::SendInitiatePaste(
                ClipboardFormatId::CF_UNICODETEXT,
            ));
        }
        // Pastes files at once, as Explorer would on Ctrl+V.
        if let Some(f) = formats.iter().find(|f| {
            f.name()
                .is_some_and(|n| n.value() == ClipboardFormatName::FILE_LIST.value())
        }) {
            self.0.send(ClipboardMessage::SendInitiatePaste(f.id()));
        }
    }
    fn on_remote_file_list(&mut self, files: &[FileDescriptor], clip_data_id: Option<u32>) {
        *self.0.pasting.lock().unwrap() = files.to_vec();
        // Small files: one range each is enough.
        for (i, f) in files.iter().enumerate() {
            self.0.send(ClipboardMessage::SendFileContentsRequest(
                FileContentsRequest {
                    stream_id: 100 + i as u32,
                    index: i as i32,
                    flags: FileContentsFlags::RANGE,
                    position: 0,
                    requested_size: f.file_size.unwrap_or(0) as u32,
                    data_id: clip_data_id,
                },
            ));
        }
    }
    fn on_format_data_request(&mut self, _: FormatDataRequest) {
        self.0.send(ClipboardMessage::SendFormatData(
            OwnedFormatDataResponse::new_unicode_string(SERVER_TEXT),
        ));
    }
    fn on_format_data_response(&mut self, response: FormatDataResponse<'_>) {
        if let Ok(text) = response.to_unicode_string() {
            self.0.received.lock().unwrap().push(text);
        }
    }
    fn on_file_contents_request(&mut self, request: FileContentsRequest) {
        let files = server_files();
        let response = match files.get(request.index as usize) {
            None => FileContentsResponse::new_error(request.stream_id),
            Some((_, data)) if request.flags.contains(FileContentsFlags::SIZE) => {
                FileContentsResponse::new_size_response(request.stream_id, data.len() as u64)
            }
            Some((_, data)) => {
                let start = request.position as usize;
                let end = (start + request.requested_size as usize).min(data.len());
                FileContentsResponse::new_data_response(
                    request.stream_id,
                    data[start..end].to_vec(),
                )
            }
        };
        self.0
            .send(ClipboardMessage::SendFileContentsResponse(response));
    }
    fn on_file_contents_response(&mut self, response: FileContentsResponse<'_>) {
        let index = response.stream_id().wrapping_sub(100) as usize;
        let name = self
            .0
            .pasting
            .lock()
            .unwrap()
            .get(index)
            .map(|f| f.name.clone())
            .unwrap_or_default();
        self.0
            .received_files
            .lock()
            .unwrap()
            .push((name, response.data().to_vec()));
    }
    fn on_lock(&mut self, _: LockDataId) {}
    fn on_unlock(&mut self, _: LockDataId) {}
}

/// 44.1 kHz stereo 16-bit PCM, the format every RDP client and server share.
const PCM: AudioFormat = AudioFormat {
    format: WaveFormat::PCM,
    n_channels: 2,
    n_samples_per_sec: 44100,
    n_avg_bytes_per_sec: 176_400,
    n_block_align: 4,
    bits_per_sample: 16,
    data: None,
};

/// A server sound source: a steady tone in 20 ms blocks.
#[derive(Clone, Default)]
struct ToneFactory {
    sender: Arc<Mutex<Option<tokio::sync::mpsc::UnboundedSender<ServerEvent>>>>,
}

impl ServerEventSender for ToneFactory {
    fn set_sender(&mut self, sender: tokio::sync::mpsc::UnboundedSender<ServerEvent>) {
        *self.sender.lock().unwrap() = Some(sender);
    }
}

impl SoundServerFactory for ToneFactory {
    fn build_backend(&self) -> Box<dyn RdpsndServerHandler> {
        Box::new(Tone {
            sender: self.sender.clone(),
        })
    }
}

struct Tone {
    sender: Arc<Mutex<Option<tokio::sync::mpsc::UnboundedSender<ServerEvent>>>>,
}

impl std::fmt::Debug for Tone {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Tone")
    }
}

impl RdpsndServerHandler for Tone {
    fn get_formats(&self) -> &[AudioFormat] {
        std::slice::from_ref(&PCM)
    }

    fn choose_format<'a>(
        &mut self,
        common: &'a [NegotiatedFormat],
    ) -> Option<&'a NegotiatedFormat> {
        common.first()
    }

    fn start(&mut self, _: &NegotiatedFormat) -> Result<(), Box<dyn RdpsndError>> {
        let sender = self.sender.clone();
        tokio::task::spawn_local(async move {
            let mut ts = 0u32;
            // 20 ms of stereo 16-bit at 44.1 kHz: 882 frames, every sample
            // 0x1234 so the client side can recognize it.
            let block: Vec<u8> = std::iter::repeat_n([0x34u8, 0x12], 882 * 2)
                .flatten()
                .collect();
            for _ in 0..25 {
                if let Some(tx) = sender.lock().unwrap().as_ref() {
                    let _ = tx.send(ServerEvent::Rdpsnd(RdpsndServerMessage::Wave(
                        block.clone(),
                        ts,
                    )));
                }
                ts = ts.wrapping_add(20);
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
        });
        Ok(())
    }

    fn stop(&mut self) {}
}

/// A client sound sink that records instead of playing.
#[derive(Clone, Debug, Default)]
struct AudioCapture {
    bytes: Arc<Mutex<Vec<u8>>>,
    format: Arc<Mutex<Option<AudioFormat>>>,
}

impl RdpsndClientHandler for AudioCapture {
    fn get_formats(&self) -> &[AudioFormat] {
        std::slice::from_ref(&PCM)
    }

    fn wave(&mut self, format: &AudioFormat, _ts: u32, data: std::borrow::Cow<'_, [u8]>) {
        *self.format.lock().unwrap() = Some(format.clone());
        self.bytes.lock().unwrap().extend_from_slice(&data);
    }

    fn set_volume(&mut self, _: VolumePdu) {}

    fn set_pitch(&mut self, _: PitchPdu) {}

    fn close(&mut self) {}
}

struct TestServer {
    layouts: Arc<Mutex<Vec<String>>>,
    clipboard: ServerClipboard,
    addr: SocketAddr,
    sha256: String,
    seen: Arc<Mutex<Vec<Seen>>>,
    credential_checks: Arc<AtomicUsize>,
    dir: std::path::PathBuf,
}

impl Drop for TestServer {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn start_server(tag: &str) -> TestServer {
    start_server_with(tag, false)
}

fn start_server_with(tag: &str, wait_for_input: bool) -> TestServer {
    // RUST_LOG=debug shows both ends of the handshake when a test fails.
    let _ = tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .with_test_writer()
        .try_init();
    let dir = std::env::temp_dir().join(format!("periscope-loopback-{}-{tag}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let (identity, sha256) = write_identity(&dir);

    let addr: SocketAddr = ([127, 0, 0, 1], free_port()).into();
    let recorder = Recorder::default();
    let seen = recorder.0.clone();
    let input = recorder.1.clone();
    let credential_checks = Arc::new(AtomicUsize::new(0));
    let validator = CountingValidator(credential_checks.clone());
    let clipboard = ServerClipboard::default();
    let server_clipboard = clipboard.clone();
    let layouts = Arc::new(Mutex::new(Vec::<String>::new()));
    let layouts_for_server = layouts.clone();

    // The server future holds an Rc, so it runs on a thread of its own with a
    // single-threaded runtime rather than on a shared pool.
    std::thread::spawn(move || {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        tokio::task::LocalSet::new().block_on(&runtime, async move {
            let mut server = RdpServer::builder()
                .with_addr(addr)
                .with_tls(identity.make_acceptor().unwrap())
                .with_input_handler(recorder)
                .with_display_handler(RedDesktop {
                    wait_for_input: wait_for_input.then_some(input),
                    ..RedDesktop::new(layouts_for_server)
                })
                .with_credential_validator(Some(Arc::new(validator)))
                .with_cliprdr_factory(Some(Box::new(server_clipboard)))
                .with_sound_factory(Some(Box::new(ToneFactory::default())))
                .build();
            let _ = server.run().await;
        });
    });

    // Give the listener a moment to bind before dialling.
    assert!(
        wait_for(Duration::from_secs(5), || std::net::TcpStream::connect(
            addr
        )
        .is_ok()),
        "server never started listening"
    );

    TestServer {
        layouts,
        clipboard,
        addr,
        sha256,
        seen,
        credential_checks,
        dir,
    }
}

struct Client {
    audio: AudioCapture,
    capture: Arc<Capture>,
    updates: Arc<Mutex<Vec<String>>>,
    prompts: Arc<Mutex<Vec<ServerCertificate>>>,
    tx: std::sync::mpsc::Sender<RdpInput>,
    thread: std::thread::JoinHandle<()>,
}

impl Client {
    fn has(&self, update: &RdpUpdate) -> bool {
        let want = format!("{update:?}");
        self.updates.lock().unwrap().contains(&want)
    }
}

fn connect(server: &TestServer, pin: Option<String>, accept: bool) -> Client {
    let config = ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port: server.addr.port(),
        credentials: periscope_core::Credentials {
            username: USER.to_owned(),
            password: PASSWORD.to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::TlsOnly,
        desktop_size: (WIDTH, HEIGHT),
        certificate_pin: pin,
        play_audio: true,
        scale_factor: None,
        quality: periscope_core::Quality::Auto,
        keyboard_layout: 0,
        shared_folder: None,
        microphone: false,
        hardware_decode: true,
        gateway: None,
        effects: Default::default(),
        monitors: Vec::new(),
    };

    let capture = Arc::new(Capture::default());
    let sink: Arc<dyn FrameSink> = capture.clone();
    let updates = Arc::new(Mutex::new(Vec::<String>::new()));
    let prompts = Arc::new(Mutex::new(Vec::<ServerCertificate>::new()));
    let (tx, rx) = channel::<RdpInput>();
    let audio = AudioCapture::default();
    let heard = audio.clone();

    let log = updates.clone();
    let asked = prompts.clone();
    let thread = std::thread::spawn(move || {
        run_session_with_audio(
            &config,
            sink,
            |u| log.lock().unwrap().push(format!("{u:?}")),
            |cert| {
                asked.lock().unwrap().push(cert.clone());
                accept
            },
            rx,
            Some(Box::new(audio)),
        );
    });

    Client {
        audio: heard,
        capture,
        updates,
        prompts,
        tx,
        thread,
    }
}

fn wait_for_exit(client: &Client) -> bool {
    wait_for(Duration::from_secs(10), || client.thread.is_finished())
}

#[test]
fn renders_red_and_delivers_input() {
    let server = start_server("input");
    let client = connect(&server, None, true);
    let seen = server.seen.clone();
    let tx = client.tx.clone();
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );

    // An unpinned server is asked about once, with the certificate it
    // actually presented.
    let prompts = client.prompts.lock().unwrap().clone();
    assert_eq!(prompts.len(), 1);
    assert_eq!(prompts[0].sha256, server.sha256);
    assert!(
        prompts[0].subject.contains("rcgen"),
        "subject {}",
        prompts[0].subject
    );

    let center = client.capture.center_pixel();
    assert_eq!(&center[..3], &[255, 0, 0], "expected red, got {center:?}");

    tx.send(RdpInput::PointerMove { x: 100, y: 50 }).unwrap();
    tx.send(RdpInput::Button {
        button: 0,
        down: true,
    })
    .unwrap();
    tx.send(RdpInput::Button {
        button: 0,
        down: false,
    })
    .unwrap();
    tx.send(RdpInput::Key {
        scancode: 0x1E,
        down: true,
    })
    .unwrap();
    tx.send(RdpInput::Key {
        scancode: 0x1E,
        down: false,
    })
    .unwrap();

    let expected = [
        Seen::Move(100, 50),
        Seen::Button { pressed: true },
        Seen::Button { pressed: false },
        Seen::Key {
            code: 0x1E,
            pressed: true,
        },
        Seen::Key {
            code: 0x1E,
            pressed: false,
        },
    ];
    let all_seen = || {
        let got = seen.lock().unwrap();
        expected.iter().all(|e| got.contains(e))
    };
    assert!(
        wait_for(Duration::from_secs(5), all_seen),
        "server saw {:?}",
        seen.lock().unwrap()
    );

    // Order matters: a click has to arrive after the move that positions it.
    let got = seen.lock().unwrap().clone();
    let at = |e: &Seen| got.iter().position(|g| g == e).unwrap();
    assert!(at(&expected[0]) < at(&expected[1]));
    assert!(at(&expected[1]) < at(&expected[2]));
    assert!(at(&expected[3]) < at(&expected[4]));

    // Dropping the sender is how the UI closes a session.
    drop(tx);
    drop(client.tx);
    let done = wait_for(Duration::from_secs(5), || client.thread.is_finished());
    assert!(done, "session did not exit after the input channel closed");
}

#[test]
fn a_captured_mouse_reaches_a_server_that_takes_relative_events_as_them() {
    // IronRDP's server offers relative mouse (INPUT_FLAG_MOUSE_RELATIVE), as
    // a server may only for a client announcing RDP 10.12. Each move says
    // where it reckons the pointer is; relative events ignore that, as the
    // server moves its pointer by them, not to it.
    let server = start_server("relative");
    let client = connect(&server, None, true);
    let seen = server.seen.clone();
    assert!(
        wait_for(Duration::from_secs(15), || client.has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );
    client.tx.send(RdpInput::PointerMoveBy { dx: 30, dy: -20, at: Some((10, 10)) }).unwrap();
    assert!(
        wait_for(Duration::from_secs(5), || seen.lock().unwrap().contains(&Seen::RelMove(30, -20))),
        "server saw {:?}",
        seen.lock().unwrap()
    );
    assert!(!seen.lock().unwrap().contains(&Seen::Move(10, 10)), "moved to the reckoned position too");
}

#[test]
fn a_desktop_that_waits_for_input_is_nudged_into_drawing() {
    let server = start_server_with("nudge", true);
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );
    let moves = server
        .seen
        .lock()
        .unwrap()
        .iter()
        .filter(|s| matches!(s, Seen::Move(..)))
        .count();
    assert!(moves >= 1, "the server saw no pointer move");
}

#[test]
fn a_session_the_server_ends_says_so() {
    let server = start_server("quit");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame"
    );
    server.clipboard.quit();
    let updates = client.updates.clone();
    assert!(
        wait_for(Duration::from_secs(10), || updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u.starts_with("Disconnected("))),
        "never disconnected: {:?}",
        updates.lock().unwrap()
    );
    let end = updates
        .lock()
        .unwrap()
        .iter()
        .find(|u| u.starts_with("Disconnected("))
        .cloned()
        .unwrap();
    assert!(
        end.contains(periscope_rdp::SERVER_CLOSED) || end.contains(periscope_rdp::SERVER_ENDED),
        "reported as a failure, which the app would retry: {end}"
    );
}

#[test]
fn a_pinned_certificate_connects_without_asking() {
    let server = start_server("pinned");
    // Upper case and colons, as `openssl x509 -fingerprint` prints it.
    let pasted = server
        .sha256
        .as_bytes()
        .chunks(2)
        .map(|p| std::str::from_utf8(p).unwrap().to_ascii_uppercase())
        .collect::<Vec<_>>()
        .join(":");
    let client = connect(&server, Some(pasted), false);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );
    assert!(client.prompts.lock().unwrap().is_empty());
}

#[test]
fn a_rejected_certificate_never_receives_credentials() {
    let server = start_server("rejected");
    // A pin that does not match, as after a certificate change.
    let client = connect(&server, Some("00".repeat(32)), false);
    assert!(wait_for_exit(&client), "session did not end");
    assert!(
        client.has(&RdpUpdate::Error(CERTIFICATE_REJECTED.to_owned())),
        "updates: {:?}",
        client.updates.lock().unwrap()
    );
    assert_eq!(client.prompts.lock().unwrap().len(), 1);
    // Give a misbehaving client time to have sent them anyway.
    std::thread::sleep(Duration::from_millis(300));
    assert_eq!(server.credential_checks.load(Ordering::SeqCst), 0);
}

#[test]
fn clipboard_text_travels_both_ways() {
    let server = start_server("clipboard");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );

    // Local copy, remote paste.
    let local = "copied here, pasted there: naïve 日本";
    client
        .tx
        .send(RdpInput::Clipboard(local.to_owned()))
        .unwrap();
    let received = server.clipboard.received.clone();
    assert!(
        wait_for(Duration::from_secs(5), || received
            .lock()
            .unwrap()
            .iter()
            .any(|t| t == local)),
        "server received {:?}",
        received.lock().unwrap()
    );

    // Remote copy arrives locally without anyone pasting.
    server.clipboard.copy();
    assert!(
        wait_for(Duration::from_secs(5), || client
            .has(&RdpUpdate::Clipboard(SERVER_TEXT.to_owned()))),
        "updates: {:?}",
        client.updates.lock().unwrap()
    );
}

/// On Linux the server's copy also shows as a folder here, read from the
/// server only as it's read: a paste in a file manager copies from it.
#[cfg(target_os = "linux")]
#[test]
fn files_copied_on_the_server_paste_here_on_demand() {
    let server = start_server("files-here");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame"
    );
    let updates = client.updates.clone();
    assert!(
        wait_for(Duration::from_secs(5), || updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u == "Files(Supported(true))")),
        "file transfer was not negotiated"
    );

    server.clipboard.copy_files();
    let found = |u: &String| u.starts_with("Files(LocalCopy(");
    if !wait_for(Duration::from_secs(10), || {
        updates.lock().unwrap().iter().any(found)
    }) {
        // No FUSE here (a container, say): saving still works, which the
        // test above covers.
        eprintln!("skipped: no folder offered: {:?}", updates.lock().unwrap());
        return;
    }
    let event = updates
        .lock()
        .unwrap()
        .iter()
        .find(|u| found(u))
        .cloned()
        .unwrap();
    let paths: Vec<std::path::PathBuf> = event
        .split('"')
        .skip(1)
        .step_by(2)
        .map(std::path::PathBuf::from)
        .collect();
    let expected = server_files();
    assert_eq!(paths.len(), expected.len(), "{event}");
    // Listing it asks the server for nothing; reading it does.
    for (path, (name, data)) in paths.iter().zip(&expected) {
        assert_eq!(path.file_name().unwrap(), *name);
        assert_eq!(std::fs::metadata(path).unwrap().len(), data.len() as u64);
        assert_eq!(
            &std::fs::read(path).unwrap(),
            data,
            "{name} read back damaged"
        );
    }

    // The folder goes with the session.
    let folder = paths[0].parent().unwrap().parent().unwrap().to_owned();
    drop(client);
    assert!(
        wait_for(Duration::from_secs(10), || !folder.exists()),
        "{folder:?} outlived the session"
    );
}

#[test]
fn files_copied_on_the_server_are_saved_here() {
    let server = start_server("files-in");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame"
    );
    let updates = client.updates.clone();
    assert!(
        wait_for(Duration::from_secs(5), || updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u == "Files(Supported(true))")),
        "file transfer was not negotiated: {:?}",
        updates.lock().unwrap()
    );

    server.clipboard.copy_files();
    assert!(
        wait_for(Duration::from_secs(10), || updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u.starts_with(
                "Files(RemoteFiles([RemoteFile { path: \"notes.txt\""
            ))),
        "the file list never arrived: {:?}",
        updates.lock().unwrap()
    );

    let dest = server.dir.join("saved");
    client
        .tx
        .send(RdpInput::SaveFiles(dest.to_string_lossy().into_owned()))
        .unwrap();
    assert!(
        wait_for(Duration::from_secs(20), || updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u.contains("finished: true"))),
        "the download never finished: {:?}",
        updates.lock().unwrap()
    );
    let last = updates
        .lock()
        .unwrap()
        .iter()
        .rev()
        .find(|u| u.contains("finished: true"))
        .cloned()
        .unwrap();
    assert!(last.contains("error: None"), "{last}");
    for (name, data) in server_files() {
        assert_eq!(
            std::fs::read(dest.join(name)).unwrap(),
            data,
            "{name} arrived damaged"
        );
    }
}

#[test]
fn files_offered_here_are_pasted_on_the_server() {
    let server = start_server("files-out");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame"
    );
    let local = server.dir.join("photo.jpg");
    let data: Vec<u8> = (0..70_000u32).map(|i| (i * 7 % 256) as u8).collect();
    std::fs::write(&local, &data).unwrap();
    client
        .tx
        .send(RdpInput::OfferFiles(vec![
            local.to_string_lossy().into_owned(),
        ]))
        .unwrap();
    // The server says it has the list, which is when a paste there works.
    assert!(
        wait_for(Duration::from_secs(10), || client
            .updates
            .lock()
            .unwrap()
            .iter()
            .any(|u| u == "Files(Offered(true))")),
        "the server never took the list; updates: {:?}",
        client.updates.lock().unwrap()
    );
    let received = server.clipboard.received_files.clone();
    assert!(
        wait_for(Duration::from_secs(10), || !received
            .lock()
            .unwrap()
            .is_empty()),
        "the server never got the file; updates: {:?}",
        client.updates.lock().unwrap()
    );
    let got = received.lock().unwrap()[0].clone();
    assert_eq!(got.0, "photo.jpg");
    assert_eq!(got.1, data);
    assert!(
        wait_for(Duration::from_secs(5), || client
            .updates
            .lock()
            .unwrap()
            .iter()
            .any(
                |u| u.contains("upload: true") && u.contains("finished: true")
            )),
        "no finished upload progress"
    );
}

#[test]
fn the_server_pointer_arrives_as_an_rgba_shape() {
    let server = start_server("cursor");
    let client = connect(&server, None, true);
    let shape = || {
        client
            .updates
            .lock()
            .unwrap()
            .iter()
            .find(|u| u.starts_with("Cursor(Shape"))
            .cloned()
    };
    assert!(
        wait_for(Duration::from_secs(15), || shape().is_some()),
        "updates: {:?}",
        client.updates.lock().unwrap()
    );
    let shape = shape().unwrap();
    assert!(
        shape.contains("width: 32, height: 32, hot_x: 5, hot_y: 7"),
        "{shape}"
    );
    // Every pixel opaque blue, in RGBA order.
    assert!(
        shape.contains("rgba: [0, 0, 255, 255, 0, 0, 255, 255"),
        "{shape}"
    );
}

#[test]
fn remote_sound_reaches_the_audio_handler() {
    let server = start_server("audio");
    let client = connect(&server, None, true);
    let bytes = client.audio.bytes.clone();
    // Half a second of tone is 88,200 bytes; a quarter of it proves the
    // stream is flowing rather than a single stray block.
    assert!(
        wait_for(Duration::from_secs(15), || bytes.lock().unwrap().len()
            >= 22_050),
        "heard {} bytes; updates: {:?}",
        bytes.lock().unwrap().len(),
        client.updates.lock().unwrap()
    );
    let format = client.audio.format.lock().unwrap().clone().unwrap();
    assert_eq!(format.format, WaveFormat::PCM);
    assert_eq!((format.n_channels, format.n_samples_per_sec), (2, 44100));
    let heard = bytes.lock().unwrap();
    assert!(
        heard.as_chunks::<2>().0.iter().all(|s| *s == [0x34, 0x12]),
        "samples were altered"
    );
}

#[test]
fn a_resize_request_reaches_the_server_and_the_desktop_follows() {
    let server = start_server("resize");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame; updates: {:?}",
        client.updates.lock().unwrap()
    );

    // An odd width is not allowed by the protocol; the client must even it.
    client
        .tx
        .send(RdpInput::Resize {
            width: 801,
            height: 600,
            scale: Some(150),
        })
        .unwrap();

    let layouts = server.layouts.clone();
    assert!(
        wait_for(Duration::from_secs(10), || !layouts
            .lock()
            .unwrap()
            .is_empty()),
        "the server never received a layout"
    );
    let layout = layouts.lock().unwrap()[0].clone();
    assert!(layout.contains("width: 800"), "{layout}");
    assert!(layout.contains("height: 600"), "{layout}");

    // The server resized by deactivation-reactivation; the client must come
    // back at the new size and keep drawing.
    assert!(
        wait_for(Duration::from_secs(10), || client.has(
            &RdpUpdate::Resized {
                width: 800,
                height: 600
            }
        )),
        "updates: {:?}",
        client.updates.lock().unwrap()
    );
    assert!(
        wait_for(Duration::from_secs(10), || {
            let (w, _) = *client.capture.size.lock().unwrap();
            w == 800 && client.capture.center_pixel()[..3] == [0, 255, 0]
        }),
        "no green frame at the new size; center {:?}, size {:?}, commits {}",
        client.capture.center_pixel(),
        client.capture.size.lock().unwrap(),
        client.capture.commits.lock().unwrap()
    );
}

#[test]
fn reports_how_the_session_is_doing() {
    let server = start_server("stats");
    let client = connect(&server, None, true);
    assert!(
        wait_for(Duration::from_secs(15), || client
            .has(&RdpUpdate::FirstFrame)),
        "no first frame"
    );
    // Updates are kept as their debug text.
    let stats = || {
        client
            .updates
            .lock()
            .unwrap()
            .iter()
            .find(|u| u.starts_with("Stats("))
            .cloned()
    };
    assert!(
        wait_for(Duration::from_secs(5), || stats().is_some()),
        "no stats arrived"
    );
    let s = stats().unwrap();
    assert!(!s.contains("kbps: 0,"), "{s}");
    assert!(!s.contains("width: 0"), "{s}");
    #[cfg(target_os = "linux")]
    assert!(s.contains("rtt_ms: Some"), "{s}");
}
