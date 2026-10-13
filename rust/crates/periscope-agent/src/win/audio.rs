//! The computer's sound, on Windows: whatever the default output plays,
//! taken by WASAPI's loopback (so nothing is asked), turned into 48 kHz
//! stereo and encoded to Opus 10 ms at a time, as Linux's audio.rs does.
//! When the default output changes (headphones plugged in), it follows.

use std::sync::mpsc::{Receiver, SyncSender, sync_channel};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use windows::Win32::Media::Audio::{
    AUDCLNT_BUFFERFLAGS_SILENT, AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK, IAudioCaptureClient,
    IAudioClient, IMMDeviceEnumerator, MMDeviceEnumerator, WAVEFORMATEX, WAVEFORMATEXTENSIBLE, eConsole, eRender,
};
use windows::Win32::System::Com::{CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree};

/// Opus at WebRTC's rate, in stereo.
pub const RATE: u32 = 48_000;
const CHANNELS: usize = 2;

/// Samples a packet, per channel: 10 ms.
pub const PACKET: usize = RATE as usize / 100;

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
    let (tx, rx) = sync_channel(100);
    let mut encoder = opus2::Encoder::new(RATE, opus2::Channels::Stereo, opus2::Application::LowDelay)
        .context("no Opus encoder")?;
    encoder.set_bitrate(opus2::Bitrate::Bits(BITRATE))?;
    std::thread::Builder::new().name("sound".into()).spawn(move || {
        // SAFETY: COM for this thread, for as long as it runs.
        let _ = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
        crate::boost::sound_thread();
        let mut out = Out { tx, encoder, pending: Vec::new(), samples: 0, buf: vec![0; 4000] };
        let mut said = false;
        loop {
            // Ends when the output goes (or changes): taken again from the
            // default, after a moment.
            if let Err(e) = run(&mut out) {
                if !said {
                    logln!("sound: {e:#}");
                    said = true;
                }
            } else {
                said = false;
            }
            std::thread::sleep(Duration::from_secs(1));
        }
    })?;
    Ok(rx)
}

struct Out {
    tx: SyncSender<Packet>,
    encoder: opus2::Encoder,
    /// 48 kHz stereo samples not yet encoded, interleaved.
    pending: Vec<f32>,
    samples: u64,
    buf: Vec<u8>,
}

impl Out {
    fn push(&mut self, captured: Instant) {
        // Nobody listening: counted, not encoded (as Linux's audio.rs).
        if !crate::serve::listening() {
            self.samples += (self.pending.len() / CHANNELS) as u64;
            self.pending.clear();
            return;
        }
        while self.pending.len() >= PACKET * CHANNELS {
            self.samples = crate::serve::sound_clock(self.samples);
            let frame: Vec<f32> = self.pending.drain(..PACKET * CHANNELS).collect();
            let Ok(n) = self.encoder.encode_float(&frame, &mut self.buf) else { continue };
            if self.tx.try_send(Packet { data: self.buf[..n].to_vec(), captured, samples: self.samples }).is_ok() {
                crate::serve::ring();
            }
            self.samples += PACKET as u64;
        }
    }
}

/// How the output's samples are laid out.
#[derive(Clone, Copy)]
enum Sample {
    F32,
    I16,
    I32,
}

/// Records the default output until it goes or changes.
fn run(out: &mut Out) -> Result<()> {
    // SAFETY: COM calls on this thread; the mix format is freed after it's
    // read, and each buffer is released after it's copied.
    unsafe {
        let devices: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)?;
        let device = devices.GetDefaultAudioEndpoint(eRender, eConsole).context("no sound output")?;
        let id = device.GetId()?.to_string().unwrap_or_default();
        let client: IAudioClient = device.Activate(CLSCTX_ALL, None)?;
        let format = client.GetMixFormat()?;
        let f: WAVEFORMATEX = *format;
        let sample = match (f.wFormatTag, f.wBitsPerSample) {
            (3, 32) => Sample::F32,
            (1, 16) => Sample::I16,
            (1, 32) => Sample::I32,
            (0xFFFE, bits) => {
                let ext = &*(format as *const WAVEFORMATEXTENSIBLE);
                // The subformat GUID's first field is 3 for IEEE float, 1 for PCM.
                let float = ext.SubFormat.data1 == 3;
                match (float, bits) {
                    (true, 32) => Sample::F32,
                    (false, 16) => Sample::I16,
                    (false, 32) => Sample::I32,
                    _ => {
                        CoTaskMemFree(Some(format.cast()));
                        bail!("the output's format ({bits}-bit) isn't one taken")
                    }
                }
            }
            (tag, bits) => {
                CoTaskMemFree(Some(format.cast()));
                bail!("the output's format ({tag}, {bits}-bit) isn't one taken")
            }
        };
        let (channels, rate) = (usize::from(f.nChannels), f.nSamplesPerSec);
        // 20 ms of buffer: sound as it's played.
        let init = client.Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK, 200_000, 0, format, None);
        CoTaskMemFree(Some(format.cast()));
        init.context("the output wouldn't be recorded")?;
        let capture: IAudioCaptureClient = client.GetService()?;
        client.Start()?;
        logln!("sound: {channels} channels at {rate} Hz");
        let mut resample = Resampler::new(rate);
        let mut checked = Instant::now();
        loop {
            std::thread::sleep(Duration::from_millis(5));
            loop {
                let frames_waiting = capture.GetNextPacketSize()?;
                if frames_waiting == 0 {
                    break;
                }
                let mut data = std::ptr::null_mut();
                let (mut frames, mut flags) = (0u32, 0u32);
                capture.GetBuffer(&mut data, &mut frames, &mut flags, None, None)?;
                let captured = Instant::now();
                let n = frames as usize * channels;
                let mut stereo = Vec::with_capacity(frames as usize * 2);
                if flags & AUDCLNT_BUFFERFLAGS_SILENT.0 as u32 != 0 || data.is_null() {
                    stereo.resize(frames as usize * 2, 0.0);
                } else {
                    let value = |i: usize| -> f32 {
                        match sample {
                            Sample::F32 => *(data as *const f32).add(i),
                            Sample::I16 => f32::from(*(data as *const i16).add(i)) / 32768.0,
                            Sample::I32 => *(data as *const i32).add(i) as f32 / 2_147_483_648.0,
                        }
                    };
                    for frame in (0..n).step_by(channels.max(1)) {
                        let left = value(frame);
                        let right = if channels > 1 { value(frame + 1) } else { left };
                        stereo.push(left);
                        stereo.push(right);
                    }
                }
                capture.ReleaseBuffer(frames)?;
                resample.run(&stereo, &mut out.pending);
                out.push(captured);
            }
            // A new default output (headphones plugged in): start again on it.
            if checked.elapsed() > Duration::from_secs(3) {
                checked = Instant::now();
                let now = devices.GetDefaultAudioEndpoint(eRender, eConsole)?.GetId()?.to_string().unwrap_or_default();
                if now != id {
                    let _ = client.Stop();
                    return Ok(());
                }
            }
        }
    }
}

/// Stereo from the output's rate to 48 kHz, by straight lines between
/// samples: plenty for a remote session's sound, and nothing at all when
/// the output is at 48 kHz already (most are).
struct Resampler {
    step: f64,
    at: f64,
    last: [f32; 2],
}

impl Resampler {
    fn new(from: u32) -> Self {
        Self { step: f64::from(from) / f64::from(RATE), at: 0.0, last: [0.0; 2] }
    }

    fn run(&mut self, stereo: &[f32], out: &mut Vec<f32>) {
        if (self.step - 1.0).abs() < 1e-9 {
            out.extend_from_slice(stereo);
            return;
        }
        let frames = stereo.len() / 2;
        let get = |i: isize, c: usize, last: &[f32; 2]| if i < 0 { last[c] } else { stereo[i as usize * 2 + c] };
        while self.at < frames as f64 {
            let i = self.at.floor() as isize - 1;
            let t = (self.at - self.at.floor()) as f32;
            for c in 0..2 {
                let (a, b) = (get(i, c, &self.last), get(i + 1, c, &self.last));
                out.push(a + (b - a) * t);
            }
            self.at += self.step;
        }
        self.at -= frames as f64;
        if frames > 0 {
            self.last = [stereo[(frames - 1) * 2], stereo[(frames - 1) * 2 + 1]];
        }
    }
}
