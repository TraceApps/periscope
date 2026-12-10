//! The agent's sound, played as it arrives.
//!
//! Opus in, 48 kHz stereo out through this device's default output. A few
//! tens of milliseconds are held to ride out the network's unevenness, and
//! no more: sound that has fallen behind is dropped so it stays with the
//! picture.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use anyhow::{Context, Result, bail};
use cpal::traits::{DeviceTrait as _, HostTrait as _, StreamTrait as _};
use ringbuf::HeapRb;
use ringbuf::traits::{Consumer as _, Observer as _, Producer as _, Split as _};

/// Opus's rate, as the agent sends it, in stereo.
const RATE: u32 = 48_000;
const CHANNELS: usize = 2;

/// Sound held before playing starts, and the most ever held: past that the
/// newest is dropped until it catches up. In milliseconds.
const START_MS: usize = 40;
const MOST_MS: usize = 150;

pub struct Player {
    // Plays for as long as it's kept.
    _stream: cpal::Stream,
    /// The output failed (a Bluetooth headset gone, the sound server
    /// restarted): it plays no more, and is to be made again.
    broken: Arc<AtomicBool>,
    producer: ringbuf::HeapProd<f32>,
    decoder: opus2::Decoder,
    decoded: Vec<f32>,
    convert: Convert,
    /// The most samples held, interleaved at the device's rate.
    most: usize,
}

impl Player {
    pub fn new() -> Result<Self> {
        let device = cpal::default_host()
            .default_output_device()
            .context("no sound output")?;
        // 48 kHz stereo where the device takes it, which spares converting.
        let config = device
            .supported_output_configs()?
            .filter(|c| {
                c.channels() as usize == CHANNELS
                    && matches!(c.sample_format(), cpal::SampleFormat::F32 | cpal::SampleFormat::I16)
                    && (c.min_sample_rate()..=c.max_sample_rate()).contains(&RATE)
            })
            .max_by_key(|c| c.sample_format() == cpal::SampleFormat::F32)
            .map(|c| c.with_sample_rate(RATE))
            .map_or_else(|| device.default_output_config(), Ok)?;
        let (rate, channels) = (config.sample_rate(), config.channels() as usize);
        let per_ms = rate as usize * channels / 1000;
        let (producer, mut consumer) = HeapRb::<f32>::new(per_ms * MOST_MS * 2).split();
        let start = per_ms * START_MS;
        // Silent until enough is held to start, and again after running dry.
        let playing = Arc::new(AtomicBool::new(false));
        let mut fill = move |out: &mut dyn FnMut(usize, f32), len: usize| {
            if !playing.load(Ordering::Relaxed) && consumer.occupied_len() >= start {
                playing.store(true, Ordering::Relaxed);
            }
            let mut i = 0;
            if playing.load(Ordering::Relaxed) {
                while i < len {
                    let Some(s) = consumer.try_pop() else {
                        playing.store(false, Ordering::Relaxed);
                        break;
                    };
                    out(i, s);
                    i += 1;
                }
            }
            for j in i..len {
                out(j, 0.0);
            }
        };
        let stream_config = config.config();
        // Said once: a failed output can report its error thousands of
        // times a second until it's let go.
        let broken = Arc::new(AtomicBool::new(false));
        let failed = broken.clone();
        let error = move |e| {
            if !failed.swap(true, Ordering::Relaxed) {
                tracing::warn!("sound output: {e}");
            }
        };
        let stream = match config.sample_format() {
            cpal::SampleFormat::F32 => device.build_output_stream(
                &stream_config,
                move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                    let len = data.len();
                    fill(&mut |i, s| data[i] = s, len);
                },
                error,
                None,
            )?,
            cpal::SampleFormat::I16 => device.build_output_stream(
                &stream_config,
                move |data: &mut [i16], _: &cpal::OutputCallbackInfo| {
                    let len = data.len();
                    fill(&mut |i, s| data[i] = (s.clamp(-1.0, 1.0) * 32767.0) as i16, len);
                },
                error,
                None,
            )?,
            other => bail!("sound output takes {other:?}, which isn't handled"),
        };
        stream.play()?;
        Ok(Self {
            _stream: stream,
            broken,
            producer,
            decoder: opus2::Decoder::new(RATE, opus2::Channels::Stereo)?,
            // Opus's longest packet, 120 ms.
            decoded: vec![0.0; RATE as usize * 120 / 1000 * CHANNELS],
            convert: Convert::new(rate, channels),
            most: per_ms * MOST_MS,
        })
    }

    /// Whether the output failed and plays no more: let it go and make
    /// another, which opens whatever the output is now.
    pub fn broken(&self) -> bool {
        self.broken.load(Ordering::Relaxed)
    }

    /// Plays one Opus packet.
    pub fn packet(&mut self, opus: &[u8]) {
        let Ok(n) = self.decoder.decode_float(opus, &mut self.decoded, false) else {
            return;
        };
        let producer = &mut self.producer;
        let most = self.most;
        self.convert.run(&self.decoded[..n * CHANNELS], |s| {
            // Behind: drop rather than play late.
            if producer.occupied_len() < most {
                let _ = producer.try_push(s);
            }
        });
    }
}

/// 48 kHz stereo to what the device plays: its rate (linearly), and its
/// number of channels (the first two carry left and right; a single one
/// gets both).
struct Convert {
    step: f64,
    channels: usize,
    /// Where the next output sample falls in the input, carried between
    /// packets, and the last input frame before it.
    at: f64,
    last: [f32; 2],
}

impl Convert {
    fn new(rate: u32, channels: usize) -> Self {
        Self {
            step: f64::from(RATE) / f64::from(rate),
            channels,
            at: 0.0,
            last: [0.0; 2],
        }
    }

    fn run(&mut self, input: &[f32], mut out: impl FnMut(f32)) {
        let frames = input.len() / CHANNELS;
        let frame = |i: isize, last: [f32; 2]| -> [f32; 2] {
            if i < 0 {
                last
            } else {
                let i = i as usize * CHANNELS;
                [input[i], input[i + 1]]
            }
        };
        let mut emit = |lr: [f32; 2]| match self.channels {
            1 => out((lr[0] + lr[1]) / 2.0),
            n => {
                out(lr[0]);
                out(lr[1]);
                for _ in 2..n {
                    out(0.0);
                }
            }
        };
        if self.step == 1.0 {
            for i in 0..frames as isize {
                emit(frame(i, self.last));
            }
        } else {
            // Positions are counted from the frame before this packet's first.
            while self.at < frames as f64 {
                let i = self.at.floor() as isize - 1;
                let t = (self.at - self.at.floor()) as f32;
                let (a, b) = (frame(i, self.last), frame(i + 1, self.last));
                emit([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
                self.at += self.step;
            }
            self.at -= frames as f64;
        }
        if frames > 0 {
            self.last = frame(frames as isize - 1, self.last);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stereo_at_48k_passes_straight_through() {
        let mut c = Convert::new(48_000, 2);
        let mut out = Vec::new();
        c.run(&[0.1, 0.2, 0.3, 0.4], |s| out.push(s));
        assert_eq!(out, vec![0.1, 0.2, 0.3, 0.4]);
    }

    #[test]
    fn halving_the_rate_halves_the_samples_across_packets() {
        let mut c = Convert::new(24_000, 1);
        let mut out = Vec::new();
        for _ in 0..10 {
            c.run(&[0.5; 2 * 480], |s| out.push(s));
        }
        assert!((2395..=2405).contains(&out.len()), "{}", out.len());
    }

    #[test]
    fn extra_channels_are_silent() {
        let mut c = Convert::new(48_000, 4);
        let mut out = Vec::new();
        c.run(&[0.1, 0.2], |s| out.push(s));
        assert_eq!(out, vec![0.1, 0.2, 0.0, 0.0]);
    }
}

/// The chat chime's sample at [t] seconds: two soft notes (E5 then A5),
/// each fading in and out, quiet; silent after [CHIME_SECONDS].
pub(crate) fn chime_sample(t: f32) -> f32 {
    let note = |start: f32, len: f32, hz: f32| {
        let at = t - start;
        if !(0.0..len).contains(&at) {
            return 0.0;
        }
        let fade = (at / 0.012).min(1.0) * (1.0 - at / len).powi(2);
        (at * hz * std::f32::consts::TAU).sin() * fade
    };
    0.14 * (note(0.0, 0.18, 659.25) + note(0.11, 0.30, 880.0))
}

pub(crate) const CHIME_SECONDS: f32 = 0.42;

/// Plays the chat chime through the default output, and returns when it's
/// done (call it off the caller's thread). Quietly nothing without one.
pub fn chime() {
    let play = || -> Result<()> {
        let device = cpal::default_host().default_output_device().context("no sound output")?;
        let config = device.default_output_config()?;
        let (rate, channels) = (config.sample_rate() as f32, config.channels() as usize);
        let stream_config: cpal::StreamConfig = config.clone().into();
        let mut n = 0usize;
        let mut next = move || {
            let s = chime_sample(n as f32 / rate);
            n += 1;
            s
        };
        let error = |e| tracing::debug!("chime: {e}");
        let stream = match config.sample_format() {
            cpal::SampleFormat::F32 => device.build_output_stream(
                &stream_config,
                move |data: &mut [f32], _: &cpal::OutputCallbackInfo| {
                    for frame in data.chunks_mut(channels) {
                        let s = next();
                        frame.fill(s);
                    }
                },
                error,
                None,
            )?,
            cpal::SampleFormat::I16 => device.build_output_stream(
                &stream_config,
                move |data: &mut [i16], _: &cpal::OutputCallbackInfo| {
                    for frame in data.chunks_mut(channels) {
                        let s = (next() * 32767.0) as i16;
                        frame.fill(s);
                    }
                },
                error,
                None,
            )?,
            other => bail!("sound output takes {other:?}, which isn't handled"),
        };
        stream.play()?;
        std::thread::sleep(std::time::Duration::from_secs_f32(CHIME_SECONDS + 0.15));
        Ok(())
    };
    if let Err(e) = play() {
        tracing::debug!("chime: {e:#}");
    }
}

#[cfg(test)]
mod chime_tests {
    use super::*;

    #[test]
    fn the_chime_is_soft_and_ends() {
        let peak = (0..(48_000.0 * CHIME_SECONDS) as usize).map(|i| chime_sample(i as f32 / 48_000.0).abs()).fold(0.0, f32::max);
        assert!(peak > 0.05 && peak < 0.3, "{peak}");
        assert_eq!(chime_sample(CHIME_SECONDS + 0.01), 0.0);
        assert_eq!(chime_sample(0.0), 0.0);
    }
}
