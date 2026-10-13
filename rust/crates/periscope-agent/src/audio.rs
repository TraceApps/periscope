//! The computer's sound: whatever it's playing, taken from its default
//! output through PipeWire (as a recorder of that output's monitor, so
//! nothing is asked), and encoded to Opus 10 ms at a time for the viewer.

use std::sync::mpsc::{Receiver, SyncSender, sync_channel};
use std::time::Instant;

use anyhow::{Context, Result};
use pipewire as pw;
use pw::spa;

/// Opus at WebRTC's rate, in stereo.
pub const RATE: u32 = 48_000;
const CHANNELS: usize = 2;

/// Samples a packet, per channel: 10 ms, short enough to stay with the
/// picture.
pub const PACKET: usize = RATE as usize / 100;

/// Plenty for music in stereo.
const BITRATE: i32 = 128_000;

/// One Opus packet, when its sound was taken, and where it starts in the
/// run of samples (the RTP clock).
pub struct Packet {
    pub data: Vec<u8>,
    pub captured: Instant,
    pub samples: u64,
}

/// Starts taking the sound; packets arrive on the receiver for as long as
/// the agent runs.
pub fn start() -> Result<Receiver<Packet>> {
    // A second or so: when nobody takes them, newer ones are dropped.
    let (tx, rx) = sync_channel(100);
    let make = || -> Result<opus2::Encoder> {
        let mut encoder = opus2::Encoder::new(RATE, opus2::Channels::Stereo, opus2::Application::LowDelay)
            .context("no Opus encoder")?;
        encoder.set_bitrate(opus2::Bitrate::Bits(BITRATE))?;
        Ok(encoder)
    };
    let first = make()?;
    std::thread::Builder::new()
        .name("sound".into())
        .spawn(move || {
            if !crate::hostd::system_mode() {
                if let Err(e) = run(tx, first) {
                    logln!("no sound: {e:#}");
                }
                return;
            }
            // The service starts before anyone signs in, and the person at the
            // console changes: sound is tried again, for whoever is there now.
            let mut encoder = Some(first);
            let mut said = String::new();
            loop {
                let enc = match encoder.take().map(Ok).unwrap_or_else(make) {
                    Ok(e) => e,
                    Err(_) => return,
                };
                if let Err(e) = run(tx.clone(), enc) {
                    let e = format!("{e:#}");
                    if e != said {
                        logln!("no sound: {e}");
                        said = e;
                    }
                }
                std::thread::sleep(std::time::Duration::from_secs(5));
            }
        })?;
    Ok(rx)
}

struct State {
    tx: SyncSender<Packet>,
    encoder: opus2::Encoder,
    /// Samples taken and not yet encoded, interleaved.
    pending: Vec<f32>,
    /// Samples encoded so far, per channel.
    samples: u64,
    out: Vec<u8>,
}

fn run(tx: SyncSender<Packet>, encoder: opus2::Encoder) -> Result<()> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None)?;
    let context = pw::context::ContextRc::new(&mainloop, None)?;
    // The system service is root, with no sound server of its own: it connects to
    // the signed-in person's, by the path of its socket (PipeWire's native
    // protocol doesn't ask whose process is connecting).
    let remote = crate::hostd::system_mode()
        .then(crate::hostd::console_uid)
        .flatten()
        .map(|uid| format!("/run/user/{uid}/pipewire-0"));
    let core = match remote {
        Some(path) => {
            logln!("sound: through {path}");
            context.connect_rc(Some(pw::properties::properties! { *pw::keys::REMOTE_NAME => path.as_str() }))?
        }
        None => context.connect_rc(None)?,
    };
    let stream = pw::stream::StreamBox::new(
        &core,
        "periscope-agent-sound",
        pw::properties::properties! {
            *pw::keys::MEDIA_TYPE => "Audio",
            *pw::keys::MEDIA_CATEGORY => "Capture",
            *pw::keys::MEDIA_ROLE => "Music",
            // What the default output plays, not a microphone.
            *pw::keys::STREAM_CAPTURE_SINK => "true",
            // Small buffers: sound as it's played, a few ms at a time.
            *pw::keys::NODE_LATENCY => "240/48000",
        },
    )?;
    let state = State {
        tx,
        encoder,
        pending: Vec::with_capacity(PACKET * CHANNELS * 4),
        samples: 0,
        out: vec![0; 4000],
    };
    let _listener = stream
        .add_local_listener_with_user_data(state)
        .process(|stream, state| {
            let Some(mut buffer) = stream.dequeue_buffer() else { return };
            let datas = buffer.datas_mut();
            let Some(data) = datas.first_mut() else { return };
            let chunk = data.chunk();
            let (offset, size) = (chunk.offset() as usize, chunk.size() as usize);
            let Some(bytes) = data.data() else { return };
            let Some(bytes) = bytes.get(offset..offset + size) else { return };
            state.pending.extend(
                bytes
                    .chunks_exact(4)
                    .map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]])),
            );
            let captured = Instant::now();
            // Nobody listening: counted, not encoded (the samples' clock
            // keeps going, so the viewer's sound lines up when it starts).
            if !crate::serve::listening() {
                state.samples += (state.pending.len() / CHANNELS) as u64;
                state.pending.clear();
                return;
            }
            while state.pending.len() >= PACKET * CHANNELS {
                state.samples = crate::serve::sound_clock(state.samples);
                let frame: Vec<f32> = state.pending.drain(..PACKET * CHANNELS).collect();
                let Ok(n) = state.encoder.encode_float(&frame, &mut state.out) else {
                    continue;
                };
                if state
                    .tx
                    .try_send(Packet { data: state.out[..n].to_vec(), captured, samples: state.samples })
                    .is_ok()
                {
                    crate::serve::ring();
                }
                state.samples += PACKET as u64;
            }
        })
        .register()?;

    let mut info = spa::param::audio::AudioInfoRaw::new();
    info.set_format(spa::param::audio::AudioFormat::F32LE);
    info.set_rate(RATE);
    info.set_channels(CHANNELS as u32);
    let mut position = [0; spa::param::audio::MAX_CHANNELS];
    position[0] = spa::sys::SPA_AUDIO_CHANNEL_FL;
    position[1] = spa::sys::SPA_AUDIO_CHANNEL_FR;
    info.set_position(position);
    let format = spa::pod::Object {
        type_: spa::utils::SpaTypes::ObjectParamFormat.as_raw(),
        id: spa::param::ParamType::EnumFormat.as_raw(),
        properties: info.into(),
    };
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
        None,
        pw::stream::StreamFlags::AUTOCONNECT
            | pw::stream::StreamFlags::MAP_BUFFERS
            | pw::stream::StreamFlags::RT_PROCESS,
        &mut params,
    )?;
    mainloop.run();
    Ok(())
}
