//! An RDP server that sends H.264, for trying a client's H.264 decoding by
//! hand, on a phone or a computer:
//!
//! ```text
//! cargo test -p periscope-rdp --test h264_server -- --ignored --nocapture
//! ```
//!
//! Listens on 0.0.0.0:3392 for ten minutes, accepts any credentials, and
//! streams a moving 1280x720 test pattern as AVC420 at 30 frames a second,
//! printing the keys it receives:
//! color bars, a sweeping gradient, a bouncing square and a frame counter,
//! so a frame shown late, out of order or in the wrong colors is plain to
//! see, and without needing a login to a real desktop.

use std::num::{NonZeroU16, NonZeroUsize};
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
use tokio::sync::mpsc::UnboundedSender;

const W: u16 = 1280;
const H: u16 = 720;

/// Prints every key it gets, so a client's keyboard handling (system keys
/// taken from the desktop, say) can be checked from here.
struct KeyLog;

impl RdpServerInputHandler for KeyLog {
    fn keyboard(&mut self, event: KeyboardEvent) {
        eprintln!("key {event:?}");
    }
    fn mouse(&mut self, _: MouseEvent) {}
}

/// One plain bitmap so the legacy path has something; EGFX draws over it.
struct Once(bool);

#[async_trait::async_trait]
impl RdpServerDisplayUpdates for Once {
    async fn next_update(&mut self) -> ServerResult<Option<DisplayUpdate>> {
        if self.0 {
            std::future::pending::<()>().await;
        }
        self.0 = true;
        let data = vec![0u8; usize::from(W) * usize::from(H) * 4];
        Ok(Some(DisplayUpdate::Bitmap(BitmapUpdate {
            x: 0,
            y: 0,
            width: NonZeroU16::new(W).unwrap(),
            height: NonZeroU16::new(H).unwrap(),
            format: PixelFormat::BgrA32,
            data: Bytes::from(data),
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

/// Offers exactly what a client with H.264 wants: 8.1 with AVC420.
struct Handler;

impl GraphicsPipelineHandler for Handler {
    fn capabilities_advertise(&mut self, pdu: &CapabilitiesAdvertisePdu) {
        eprintln!("EGFX client offers {:?}", pdu);
    }

    fn on_ready(&mut self, negotiated: &CapabilitySet) {
        eprintln!("EGFX ready: {negotiated:?}");
    }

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

/// The current connection's graphics pipeline and event channel.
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

/// Frame [i] of the test pattern, RGBA.
fn pattern(i: u32) -> Vec<u8> {
    let (w, h) = (u32::from(W), u32::from(H));
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    const BARS: [[u8; 3]; 8] = [
        [255, 255, 255],
        [255, 255, 0],
        [0, 255, 255],
        [0, 255, 0],
        [255, 0, 255],
        [255, 0, 0],
        [0, 0, 255],
        [0, 0, 0],
    ];
    let (bx, by) = {
        let t = i * 9;
        let x = t % (2 * (w - 120));
        let y = (i * 6) % (2 * (h - 120));
        (
            if x < w - 120 { x } else { 2 * (w - 120) - x },
            if y < h - 120 { y } else { 2 * (h - 120) - y },
        )
    };
    for y in 0..h {
        for x in 0..w {
            let o = ((y * w + x) * 4) as usize;
            let px = if y < h / 3 {
                BARS[(x * 8 / w) as usize]
            } else if (bx..bx + 120).contains(&x) && (by..by + 120).contains(&y) {
                [255, 140, 0]
            } else {
                let g = ((x + i * 4) % w * 255 / w) as u8;
                [g / 3, g, 255 - g]
            };
            // The frame number in binary, as blocks along the bottom.
            let px = if y >= h - 40 && x < 32 * 40 {
                if (i >> (x / 40)) & 1 == 1 {
                    [255, 255, 255]
                } else {
                    [30, 30, 30]
                }
            } else {
                px
            };
            rgba[o..o + 3].copy_from_slice(&px);
            rgba[o + 3] = 255;
        }
    }
    rgba
}

/// Sends a frame every 33 ms to whichever client is connected.
fn pump(shared: Shared) {
    let mut encoder = OpenH264Encoder::new().expect("OpenH264 encoder");
    let mut surface: Option<(usize, u16)> = None;
    let started = Instant::now();
    let mut frame = 0u32;
    let mut next = Instant::now();
    loop {
        // Every 33 ms, however long the last frame took to make.
        next += Duration::from_millis(33);
        let now = Instant::now();
        if next > now {
            std::thread::sleep(next - now);
        } else {
            next = now;
        }
        let Some(handle) = shared.handle.lock().unwrap().clone() else {
            continue;
        };
        let Some(sender) = shared.sender.lock().unwrap().clone() else {
            continue;
        };
        let key = Arc::as_ptr(&handle) as usize;
        let mut server = handle.lock().unwrap();
        if !server.is_ready() {
            continue;
        }
        // A new connection needs its own surface, and a key frame first.
        let id = match surface {
            Some((k, id)) if k == key => id,
            _ => {
                let Some(id) = server.create_surface(W, H) else {
                    continue;
                };
                server.map_surface_to_output(id, 0, 0);
                encoder = OpenH264Encoder::new().expect("OpenH264 encoder");
                surface = Some((key, id));
                eprintln!("surface {id} for a new client");
                id
            }
        };
        let rgba = pattern(frame);
        let data = match encoder.encode(EncodeFrame {
            data: &rgba,
            width: u32::from(W),
            height: u32::from(H),
        }) {
            Ok(d) => d,
            Err(e) => {
                eprintln!("encode failed: {e}");
                continue;
            }
        };
        let ts = started.elapsed().as_millis() as u32;
        if server
            .send_avc420_frame(id, &data, &[Avc420Region::full_frame(W, H, 22)], ts)
            .is_some()
        {
            frame += 1;
            if frame.is_multiple_of(150) {
                eprintln!("sent {frame} frames");
            }
        } else {
            // Not sent (the client is behind on acknowledgements), but the
            // encoder counted it: the next frame would refer to one the
            // client never got. A fresh encoder starts with a key frame.
            encoder = OpenH264Encoder::new().expect("OpenH264 encoder");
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
            .expect("encode DVC");
            let _ = sender.send(ServerEvent::Egfx(EgfxServerMessage::SendMessages {
                messages: svc,
            }));
        }
    }
}

#[test]
#[ignore = "manual: serves H.264 on 0.0.0.0:3392 for ten minutes"]
fn serve_h264() {
    let dir = std::env::temp_dir().join("periscope-h264-server");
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

    let shared = Shared::default();
    let pumped = shared.clone();
    std::thread::spawn(move || pump(pumped));

    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap();
    runtime.block_on(tokio::task::LocalSet::new().run_until(async move {
        let serve = async {
            loop {
                let mut server = RdpServer::builder()
                    .with_addr("0.0.0.0:3392".parse::<std::net::SocketAddr>().unwrap())
                    .with_tls(identity.make_acceptor().unwrap())
                    .with_input_handler(KeyLog)
                    .with_display_handler(Display)
                    .with_gfx_factory(Some(Box::new(Factory(shared.clone()))))
                    .build();
                eprintln!("listening on 0.0.0.0:3392");
                let _ = server.run().await;
            }
        };
        let _ = tokio::time::timeout(Duration::from_secs(600), serve).await;
    }));
}
