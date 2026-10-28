//! H.264 end to end against a real RDP server in this process: a stream
//! that starts on a frame the client can't decode must not end the session.
//!
//! krdp does exactly this when a monitor is reconnected to quickly: the
//! first frames refer to a key frame this client never got. IronRDP ends the
//! session on a decode error, and on a picture smaller than the area it
//! covers, so the stand-in for an undecodable frame has to be the right
//! size before anything has ever decoded.

use std::net::{SocketAddr, TcpListener};
use std::num::{NonZeroU16, NonZeroUsize};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use bytes::Bytes;
use ironrdp::server::{
    BitmapUpdate, DesktopSize, DisplayUpdate, KeyboardEvent, MouseEvent, PixelFormat, RdpServer,
    RdpServerDisplay, RdpServerDisplayUpdates, RdpServerInputHandler, ServerResult, TlsIdentityCtx,
};
use ironrdp_egfx::encode::{EncodeFrame, H264Encoder, OpenH264Encoder};
use ironrdp_egfx::pdu::{
    Avc420Region, CapabilitiesAdvertisePdu, CapabilitiesV8Flags, CapabilitiesV81Flags,
    CapabilitySet,
};
use ironrdp_egfx::server::{GraphicsPipelineHandler, GraphicsPipelineServer};
use ironrdp_server::{
    EgfxServerMessage, GfxDvcBridge, GfxServerFactory, GfxServerHandle, ServerEvent,
    ServerEventSender,
};
use periscope_core::{AuthMode, ConnectionConfig, FrameSink};
use periscope_rdp::{RdpInput, run_session_with_audio};
use tokio::sync::mpsc::UnboundedSender;

const W: u16 = 320;
const H: u16 = 240;

/// Frames sent before the stream starts over from a key frame.
const BROKEN_FRAMES: u32 = 45;

struct Quiet;

impl RdpServerInputHandler for Quiet {
    fn keyboard(&mut self, _: KeyboardEvent) {}
    fn mouse(&mut self, _: MouseEvent) {}
}

/// One plain bitmap for the legacy path; EGFX draws over it.
struct Once(bool);

#[async_trait::async_trait]
impl RdpServerDisplayUpdates for Once {
    async fn next_update(&mut self) -> ServerResult<Option<DisplayUpdate>> {
        if self.0 {
            std::future::pending::<()>().await;
        }
        self.0 = true;
        Ok(Some(DisplayUpdate::Bitmap(BitmapUpdate {
            x: 0,
            y: 0,
            width: NonZeroU16::new(W).unwrap(),
            height: NonZeroU16::new(H).unwrap(),
            format: PixelFormat::BgrA32,
            data: Bytes::from(vec![0u8; usize::from(W) * usize::from(H) * 4]),
            stride: NonZeroUsize::new(usize::from(W) * 4).unwrap(),
        })))
    }
}

struct Display;

#[async_trait::async_trait]
impl RdpServerDisplay for Display {
    async fn size(&mut self) -> DesktopSize {
        DesktopSize {
            width: W,
            height: H,
        }
    }

    async fn updates(&mut self, _ctx: ironrdp_server::DisplayContext) -> ServerResult<Box<dyn RdpServerDisplayUpdates>> {
        Ok(Box::new(Once(false)))
    }
}

struct Handler;

impl GraphicsPipelineHandler for Handler {
    fn capabilities_advertise(&mut self, _: &CapabilitiesAdvertisePdu) {}

    fn on_ready(&mut self, _: &CapabilitySet) {}

    fn preferred_capabilities(&self) -> Vec<CapabilitySet> {
        vec![
            CapabilitySet::V8_1 {
                flags: CapabilitiesV81Flags::AVC420_ENABLED | CapabilitiesV81Flags::SMALL_CACHE,
            },
            CapabilitySet::V8 {
                flags: CapabilitiesV8Flags::SMALL_CACHE,
            },
        ]
    }
}

#[derive(Default, Clone)]
struct Shared {
    handle: Arc<Mutex<Option<GfxServerHandle>>>,
    sender: Arc<Mutex<Option<UnboundedSender<ServerEvent>>>>,
}

struct Factory(Shared);

impl ServerEventSender for Factory {
    fn set_sender(&mut self, sender: UnboundedSender<ServerEvent>) {
        *self.0.sender.lock().unwrap() = Some(sender);
    }
}

impl GfxServerFactory for Factory {
    fn build_gfx_handler(&self, _ctx: ironrdp_server::GfxContext) -> Box<dyn GraphicsPipelineHandler> {
        Box::new(Handler)
    }

    fn build_server_with_handle(&self, _ctx: ironrdp_server::GfxContext) -> Option<(GfxDvcBridge, GfxServerHandle)> {
        let handle: GfxServerHandle =
            Arc::new(Mutex::new(GraphicsPipelineServer::new(Box::new(Handler))));
        *self.0.handle.lock().unwrap() = Some(handle.clone());
        Some((GfxDvcBridge::new(handle.clone()), handle))
    }
}

/// A moving gray ramp, different every frame.
fn picture(i: u32) -> Vec<u8> {
    let mut rgba = vec![255u8; usize::from(W) * usize::from(H) * 4];
    for (n, px) in rgba.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let v = ((n as u32 % u32::from(W)) + i * 7) as u8;
        px[..3].copy_from_slice(&[v, v, v]);
    }
    rgba
}

/// Streams AVC420 whose first key frame is never sent: [BROKEN_FRAMES]
/// frames that refer to it, then a fresh stream from a key frame.
fn pump(shared: Shared, sent: Arc<AtomicU32>) {
    let mut encoder = OpenH264Encoder::new().unwrap();
    let mut surface = None;
    let mut frame = 0u32;
    loop {
        std::thread::sleep(Duration::from_millis(30));
        let Some(handle) = shared.handle.lock().unwrap().clone() else {
            continue;
        };
        let Some(sender) = shared.sender.lock().unwrap().clone() else {
            continue;
        };
        let mut server = handle.lock().unwrap();
        if !server.is_ready() {
            continue;
        }
        let id = match surface {
            Some(id) => id,
            None => {
                let Some(id) = server.create_surface(W, H) else {
                    continue;
                };
                server.map_surface_to_output(id, 0, 0);
                // The key frame, encoded and thrown away.
                let _ = encoder.encode(EncodeFrame {
                    data: &picture(0),
                    width: u32::from(W),
                    height: u32::from(H),
                });
                surface = Some(id);
                id
            }
        };
        if frame == BROKEN_FRAMES {
            encoder = OpenH264Encoder::new().unwrap();
        }
        frame += 1;
        let Ok(data) = encoder.encode(EncodeFrame {
            data: &picture(frame),
            width: u32::from(W),
            height: u32::from(H),
        }) else {
            continue;
        };
        if server
            .send_avc420_frame(id, &data, &[Avc420Region::full_frame(W, H, 22)], frame)
            .is_some()
        {
            sent.fetch_add(1, Ordering::Relaxed);
        } else {
            // Unsent, but the encoder counted it; start over cleanly.
            encoder = OpenH264Encoder::new().unwrap();
        }
        let messages = server.drain_output();
        let channel = server.channel_id();
        drop(server);
        if let (Some(channel), false) = (channel, messages.is_empty()) {
            let svc = ironrdp_dvc::encode_dvc_messages(
                channel,
                messages,
                ironrdp_svc::ChannelFlags::empty(),
            )
            .unwrap();
            let _ = sender.send(ServerEvent::Egfx(EgfxServerMessage::SendMessages {
                messages: svc,
            }));
        }
    }
}

#[derive(Default)]
struct Commits(Mutex<u32>);

impl FrameSink for Commits {
    fn resize(&self, _: u16, _: u16) {}
    fn blit(&self, _: u16, _: u16, _: u16, _: u16, _: &[u8]) {}
    fn copy_rect(&self, _: u16, _: u16, _: u16, _: u16, _: u16, _: u16) {}
    fn commit(&self) {
        *self.0.lock().unwrap() += 1;
    }
}

fn free_port() -> u16 {
    TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port()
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

#[test]
fn a_stream_starting_without_its_key_frame_does_not_end_the_session() {
    let dir = std::env::temp_dir().join(format!("periscope-h264-loopback-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let cert = rcgen::generate_simple_self_signed(vec!["localhost".to_owned()]).unwrap();
    std::fs::write(dir.join("cert.pem"), cert.cert.pem()).unwrap();
    std::fs::write(dir.join("key.pem"), cert.signing_key.serialize_pem()).unwrap();
    // IronRDP's server builds its TLS from the process's default crypto
    // provider; with the whole workspace built, rustls has two (aws-lc-rs
    // and ring) and won't guess, so the test names one.
    let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    let identity =
        TlsIdentityCtx::init_from_paths(&dir.join("cert.pem"), &dir.join("key.pem")).unwrap();

    let addr: SocketAddr = ([127, 0, 0, 1], free_port()).into();
    let shared = Shared::default();
    let sent = Arc::new(AtomicU32::new(0));
    {
        let (shared, sent) = (shared.clone(), sent.clone());
        std::thread::spawn(move || pump(shared, sent));
    }
    std::thread::spawn(move || {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        tokio::task::LocalSet::new().block_on(&runtime, async move {
            let mut server = RdpServer::builder()
                .with_addr(addr)
                .with_tls(identity.make_acceptor().unwrap())
                .with_input_handler(Quiet)
                .with_display_handler(Display)
                .with_gfx_factory(Some(Box::new(Factory(shared))))
                .build();
            let _ = server.run().await;
        });
    });
    assert!(
        wait_for(Duration::from_secs(5), || std::net::TcpStream::connect(
            addr
        )
        .is_ok()),
        "server never started listening"
    );

    let config = ConnectionConfig {
        host: "127.0.0.1".to_owned(),
        port: addr.port(),
        credentials: periscope_core::Credentials {
            username: "loopback".to_owned(),
            password: "loopback".to_owned(),
            domain: None,
        },
        auth_mode: AuthMode::TlsOnly,
        desktop_size: (W, H),
        certificate_pin: None,
        play_audio: false,
        scale_factor: None,
        quality: periscope_core::Quality::Auto,
        keyboard_layout: 0,
        shared_folder: None,
        microphone: false,
        hardware_decode: false,
        gateway: None,
        effects: Default::default(),
        monitors: Vec::new(),
    };
    let sink = Arc::new(Commits::default());
    let updates = Arc::new(Mutex::new(Vec::<String>::new()));
    let (_tx, rx) = channel::<RdpInput>();
    let client = {
        let (sink, log) = (sink.clone() as Arc<dyn FrameSink>, updates.clone());
        std::thread::spawn(move || {
            run_session_with_audio(
                &config,
                sink,
                |u| log.lock().unwrap().push(format!("{u:?}")),
                |_| true,
                rx,
                None,
            );
        })
    };

    // Through the broken stretch and well into the fresh stream.
    assert!(
        wait_for(Duration::from_secs(30), || sent.load(Ordering::Relaxed)
            >= BROKEN_FRAMES + 20
            || client.is_finished()),
        "the server stopped sending; updates: {:?}",
        updates.lock().unwrap()
    );
    let log = updates.lock().unwrap().clone();
    assert!(
        !client.is_finished() && !log.iter().any(|u| u.starts_with("Disconnected")),
        "the session ended: {log:?}"
    );
    assert!(
        log.iter().any(|u| u == "FirstFrame"),
        "nothing was drawn: {log:?}"
    );
    let commits = *sink.0.lock().unwrap();
    assert!(commits > 0, "no picture reached the screen");
}
