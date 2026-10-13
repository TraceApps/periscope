//! Record Session: what a session shows, saved as an MP4 file on this
//! device, as the browser viewer and the web console record theirs (WebM,
//! the browser's own format).
//!
//! An agent session records the H.264 or H.265 it receives, as it is
//! (periscope_stream::record), and the computer is told, so whoever is at
//! it knows. A remote desktop (RDP, VNC) has no video stream to keep: its
//! pictures are encoded to H.264 here with OpenH264, up to 30 a second and
//! only when the picture changed. Pictures only; the sound isn't recorded.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use openh264::encoder::{BitRate, Encoder, EncoderConfig, FrameRate, FrameType, IntraFramePeriod, UsageType};
use openh264::formats::{RgbaSliceU8, YUVBuffer};
use openh264::{OpenH264API, Timestamp};
use periscope_stream::record::{Codec, RecordTap, Recorder};

/// What a finished recording holds.
#[derive(Debug, Clone)]
pub struct RecordingSummary {
    pub seconds: f64,
}

enum Active {
    /// Fed by the agent session itself.
    Received(RecordTap),
    /// Fed by a thread encoding the texture's pictures.
    Encoded { stop: Arc<AtomicBool>, thread: JoinHandle<()>, tap: RecordTap },
}

fn active() -> &'static Mutex<HashMap<i64, Active>> {
    static ACTIVE: OnceLock<Mutex<HashMap<i64, Active>>> = OnceLock::new();
    ACTIVE.get_or_init(|| Mutex::new(HashMap::new()))
}

/// The most pictures a second a remote desktop's recording keeps.
const MOST_FPS: u32 = 30;

/// Wider pictures are scaled down to this for a remote desktop's
/// recording: OpenH264 is a software encoder, and a 4K desktop at 30 a
/// second is more than a phone (or many computers) can encode as it goes.
const MOST_WIDTH: u32 = 1920;

/// Starts recording the session drawing into `texture_id`, into a new MP4
/// file at `path` (the app's temporary folder; the app saves it where the
/// person wants when it stops). An error when it's already recording or
/// the file can't be made.
pub fn start_session_recording(texture_id: i64, path: String) -> Result<(), String> {
    let mut all = active().lock().unwrap();
    if all.contains_key(&texture_id) {
        return Err("this session is already being recorded".to_owned());
    }
    let tap = RecordTap::new(Recorder::create(&path)?);
    // An agent session records what it receives (and tells the computer).
    if super::agent::record(texture_id, Some(tap.clone())).is_ok() {
        all.insert(texture_id, Active::Received(tap));
        return Ok(());
    }
    let stop = Arc::new(AtomicBool::new(false));
    let thread = {
        let (tap, stop) = (tap.clone(), stop.clone());
        std::thread::Builder::new()
            .name(format!("periscope-record-{texture_id}"))
            .spawn(move || encode_pictures(texture_id, &tap, &stop))
            .map_err(|e| format!("couldn't start recording: {e}"))?
    };
    all.insert(texture_id, Active::Encoded { stop, thread, tap });
    Ok(())
}

/// Whether the session drawing into `texture_id` is being recorded.
#[flutter_rust_bridge::frb(sync)]
pub fn session_recording(texture_id: i64) -> bool {
    active().lock().unwrap().contains_key(&texture_id)
}

/// Stops recording and finishes the file. An error when nothing was being
/// recorded, no picture was (the file is removed then), or it couldn't be
/// written.
pub fn stop_session_recording(texture_id: i64) -> Result<RecordingSummary, String> {
    let entry = active().lock().unwrap().remove(&texture_id).ok_or_else(|| "this session isn't being recorded".to_owned())?;
    let tap = match entry {
        Active::Received(tap) => {
            // Ended already, or ending: nothing more is fed either way.
            let _ = super::agent::record(texture_id, None);
            tap
        }
        Active::Encoded { stop, thread, tap } => {
            stop.store(true, Ordering::Relaxed);
            let _ = thread.join();
            tap
        }
    };
    let summary = tap.finish()?;
    Ok(RecordingSummary { seconds: summary.seconds })
}

/// Bits a second for [width] x [height] at up to [MOST_FPS]: about 6
/// Mbit/s for 1080p, enough for sharp text, which is what desktops are.
fn bitrate(width: u32, height: u32) -> u32 {
    (u64::from(width) * u64::from(height) * 3).clamp(500_000, 12_000_000) as u32
}

/// The top-left [width] x [height] of an RGBA picture [stride] pixels wide.
fn crop(rgba: &[u8], stride: u32, width: u32, height: u32) -> Vec<u8> {
    let mut out = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height as usize {
        let at = y * stride as usize * 4;
        out.extend_from_slice(&rgba[at..at + width as usize * 4]);
    }
    out
}

/// Encodes the texture's pictures into [tap] until [stop], or the texture
/// is gone.
fn encode_pictures(texture_id: i64, tap: &RecordTap, stop: &AtomicBool) {
    let frame = Duration::from_secs(1) / MOST_FPS;
    let started = Instant::now();
    let mut seen = 0u64;
    let mut encoder: Option<Encoder> = None;
    while !stop.load(Ordering::Relaxed) {
        let tick = Instant::now();
        let picture = match super::texture::frame_if_new(texture_id, &mut seen) {
            Err(()) => break,
            Ok(p) => p,
        };
        if let Some((w, h, rgba)) = picture {
            let (w, h, rgba) = if w > MOST_WIDTH { super::texture::shrink(&rgba, w, h, MOST_WIDTH) } else { (w, h, rgba) };
            // 4:2:0 takes even sizes.
            let (ew, eh) = (w & !1, h & !1);
            if ew >= 16 && eh >= 16 {
                let rgba = if (ew, eh) == (w, h) { rgba } else { crop(&rgba, w, ew, eh) };
                if encoder.is_none() {
                    let config = EncoderConfig::new()
                        .bitrate(BitRate::from_bps(bitrate(ew, eh)))
                        .max_frame_rate(FrameRate::from_hz(MOST_FPS as f32))
                        .usage_type(UsageType::ScreenContentRealTime)
                        .skip_frames(false)
                        .adaptive_quantization(false)
                        .background_detection(false)
                        // A keyframe every few seconds, so the file can be
                        // skipped through.
                        .intra_frame_period(IntraFramePeriod::from_num_frames(MOST_FPS * 4));
                    match Encoder::with_api_config(OpenH264API::from_source(), config) {
                        Ok(e) => encoder = Some(e),
                        Err(e) => {
                            tracing::warn!("recording: no H.264 encoder: {e}");
                            break;
                        }
                    }
                }
                if let Some(enc) = encoder.as_mut() {
                    let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (ew as usize, eh as usize)));
                    let at = started.elapsed();
                    match enc.encode_at(&yuv, Timestamp::from_millis(at.as_millis() as u64)) {
                        Ok(bits) if !matches!(bits.frame_type(), FrameType::Skip | FrameType::Invalid) => {
                            tap.push(&bits.to_vec(), Codec::H264, at.as_micros() as u64, Some((ew, eh)), std::time::Instant::now());
                        }
                        Ok(_) => {}
                        Err(e) => tracing::warn!("recording: a picture wouldn't encode: {e}"),
                    }
                }
            }
        }
        if let Some(rest) = frame.checked_sub(tick.elapsed()) {
            std::thread::sleep(rest);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cropping_keeps_the_top_left() {
        // 3x2: pixels numbered 0..6.
        let src: Vec<u8> = (0u8..6).flat_map(|i| [i, i, i, 255]).collect();
        let out = crop(&src, 3, 2, 2);
        assert_eq!(out, vec![0, 0, 0, 255, 1, 1, 1, 255, 3, 3, 3, 255, 4, 4, 4, 255]);
    }

    #[test]
    fn bitrate_follows_the_size_within_bounds() {
        assert_eq!(bitrate(1920, 1080), 6_220_800);
        assert_eq!(bitrate(16, 16), 500_000);
        assert_eq!(bitrate(7680, 4320), 12_000_000);
    }

    /// Real pictures through OpenH264 into a file ffprobe reads back, when
    /// ffprobe is installed.
    #[test]
    fn encoded_pictures_make_a_playable_mp4() {
        let path = std::env::temp_dir().join(format!("periscope-recording-{}.mp4", std::process::id()));
        let tap = RecordTap::new(Recorder::create(&path).unwrap());
        let (w, h) = (320u32, 240u32);
        let config = EncoderConfig::new()
            .bitrate(BitRate::from_bps(bitrate(w, h)))
            .usage_type(UsageType::ScreenContentRealTime)
            .skip_frames(false)
            .adaptive_quantization(false)
            .background_detection(false);
        let mut enc = Encoder::with_api_config(OpenH264API::from_source(), config).unwrap();
        for i in 0..30u32 {
            let rgba: Vec<u8> = (0..w * h).flat_map(|p| [((p % w + i * 8) % 256) as u8, (p / w) as u8, 128, 255]).collect();
            let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (w as usize, h as usize)));
            let bits = enc.encode_at(&yuv, Timestamp::from_millis(u64::from(i) * 33)).unwrap();
            tap.push(&bits.to_vec(), Codec::H264, u64::from(i) * 33_333, Some((w, h)), std::time::Instant::now());
        }
        let summary = tap.finish().unwrap();
        assert_eq!(summary.frames, 30);
        let probe = std::process::Command::new("ffprobe")
            .args(["-v", "error", "-count_frames", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height,nb_read_frames", "-of", "csv=p=0"])
            .arg(&path)
            .output();
        if let Ok(out) = probe {
            let text = String::from_utf8_lossy(&out.stdout);
            assert!(out.status.success(), "ffprobe: {}", String::from_utf8_lossy(&out.stderr));
            assert_eq!(text.trim(), "h264,320,240,30");
        }
        let _ = std::fs::remove_file(&path);
    }

    /// An agent's pictures and sound (real H.264 and real Opus) into a file
    /// that ffprobe reads both tracks of and ffmpeg decodes without a
    /// complaint, with the sound starting where it came: half a second in.
    #[test]
    fn an_agents_sound_goes_into_the_recording() {
        let path = std::env::temp_dir().join(format!("periscope-recording-sound-{}.mp4", std::process::id()));
        let tap = RecordTap::new(Recorder::create(&path).unwrap());
        let (w, h) = (320u32, 240u32);
        let config = EncoderConfig::new()
            .bitrate(BitRate::from_bps(bitrate(w, h)))
            .usage_type(UsageType::ScreenContentRealTime)
            .skip_frames(false)
            .adaptive_quantization(false)
            .background_detection(false);
        let mut enc = Encoder::with_api_config(OpenH264API::from_source(), config).unwrap();
        let mut opus = opus2::Encoder::new(48_000, opus2::Channels::Stereo, opus2::Application::LowDelay).unwrap();
        let start = std::time::Instant::now();
        let at = |ms: u64| start + std::time::Duration::from_millis(ms);
        // Two seconds of pictures at 30 a second; the sound (a tone, 10 ms
        // packets) from half a second in, its clock starting anywhere.
        let mut out = vec![0u8; 4000];
        let clock0 = 1_234_567u64;
        for i in 0..60u32 {
            let rgba: Vec<u8> = (0..w * h).flat_map(|p| [((p % w + i * 8) % 256) as u8, (p / w) as u8, 128, 255]).collect();
            let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (w as usize, h as usize)));
            let bits = enc.encode_at(&yuv, Timestamp::from_millis(u64::from(i) * 33)).unwrap();
            let ms = u64::from(i) * 33;
            tap.push(&bits.to_vec(), Codec::H264, ms * 1000, Some((w, h)), at(ms));
            for p in 0..3u64 {
                let sound_ms = ms + p * 10;
                if sound_ms < 500 {
                    continue;
                }
                let n = (sound_ms - 500) / 10;
                let pcm: Vec<f32> = (0..480)
                    .flat_map(|s| {
                        let v = ((n * 480 + s) as f32 * 440.0 * std::f32::consts::TAU / 48_000.0).sin() * 0.3;
                        [v, v]
                    })
                    .collect();
                let len = opus.encode_float(&pcm, &mut out).unwrap();
                tap.push_sound(&out[..len], clock0 + n * 480, at(sound_ms));
            }
        }
        tap.finish().unwrap();
        let probe = std::process::Command::new("ffprobe")
            .args(["-v", "error", "-show_entries", "stream=codec_type,codec_name,sample_rate,channels:stream_tags=:format=duration", "-of", "compact=p=0"])
            .arg(&path)
            .output();
        if let Ok(out) = probe {
            let text = String::from_utf8_lossy(&out.stdout).to_string();
            assert!(out.status.success(), "ffprobe: {}", String::from_utf8_lossy(&out.stderr));
            assert!(text.contains("codec_name=h264|codec_type=video"), "{text}");
            assert!(text.contains("codec_name=opus|codec_type=audio|sample_rate=48000|channels=2"), "{text}");
            // Decodes clean, both tracks.
            let decode = std::process::Command::new("ffmpeg")
                .args(["-v", "error", "-i"])
                .arg(&path)
                .args(["-f", "null", "-"])
                .output()
                .unwrap();
            assert!(decode.status.success() && decode.stderr.is_empty(), "ffmpeg: {}", String::from_utf8_lossy(&decode.stderr));
            // The sound starts half a second in.
            let start = std::process::Command::new("ffprobe")
                .args(["-v", "error", "-select_streams", "a:0", "-show_entries", "stream=start_time", "-of", "csv=p=0"])
                .arg(&path)
                .output()
                .unwrap();
            let start: f64 = String::from_utf8_lossy(&start.stdout).trim().parse().unwrap_or(-1.0);
            // Half a second in, plus the 80 ms the decoder warms up on.
            assert!((0.53..=0.64).contains(&start), "sound starts at {start}");
        }
        let _ = std::fs::remove_file(&path);
    }

    /// The sound's decoded samples (mono, 16-bit, 48 kHz) as the file plays
    /// them, edit list and all.
    fn decoded_sound(path: &std::path::Path) -> Option<Vec<i16>> {
        let out = std::process::Command::new("ffmpeg")
            .args(["-v", "error", "-i"])
            .arg(path)
            .args(["-map", "0:a", "-af", "aresample=async=1:first_pts=0", "-ac", "1", "-ar", "48000", "-f", "s16le", "-"])
            .output()
            .ok()?;
        out.status.success().then(|| out.stdout.chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]])).collect())
    }

    /// Where loud sound first is at or after [from] seconds, in seconds.
    fn sound_from(pcm: &[i16], from: f64) -> Option<f64> {
        let at = (from * 48_000.0) as usize;
        pcm.iter().skip(at).position(|v| v.unsigned_abs() > 3000).map(|i| (at + i) as f64 / 48_000.0)
    }

    #[test]
    fn sound_after_a_silence_stays_with_its_pictures() {
        // A computer sends no sound while nothing plays; its sound clock
        // goes on meanwhile (the agent keeps it with real time).
        let path = std::env::temp_dir().join(format!("periscope-recording-silence-{}.mp4", std::process::id()));
        let tap = RecordTap::new(Recorder::create(&path).unwrap());
        let (w, h) = (320u32, 240u32);
        let config = EncoderConfig::new()
            .bitrate(BitRate::from_bps(bitrate(w, h)))
            .usage_type(UsageType::ScreenContentRealTime)
            .skip_frames(false)
            .adaptive_quantization(false)
            .background_detection(false);
        let mut enc = Encoder::with_api_config(OpenH264API::from_source(), config).unwrap();
        let mut opus = opus2::Encoder::new(48_000, opus2::Channels::Stereo, opus2::Application::LowDelay).unwrap();
        let start = std::time::Instant::now();
        let at = |ms: u64| start + std::time::Duration::from_millis(ms);
        let mut out = vec![0u8; 4000];
        let clock0 = 5_000u64;
        let mut n = 0u64;
        for i in 0..120u32 {
            let rgba: Vec<u8> = (0..w * h).flat_map(|p| [((p % w + i * 8) % 256) as u8, (p / w) as u8, 128, 255]).collect();
            let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (w as usize, h as usize)));
            let ms = u64::from(i) * 33;
            let bits = enc.encode_at(&yuv, Timestamp::from_millis(ms)).unwrap();
            tap.push(&bits.to_vec(), Codec::H264, ms * 1000, Some((w, h)), at(ms));
            for p in 0..3u64 {
                let sound_ms = ms + p * 10;
                // A tone from 0.5 s to 1 s, nothing at all, then from 2.5 s.
                if !(500..1000).contains(&sound_ms) && !(2500..3500).contains(&sound_ms) {
                    continue;
                }
                let pcm: Vec<f32> = (0..480)
                    .flat_map(|s| {
                        let v = ((n * 480 + s) as f32 * 440.0 * std::f32::consts::TAU / 48_000.0).sin() * 0.3;
                        [v, v]
                    })
                    .collect();
                n += 1;
                let len = opus.encode_float(&pcm, &mut out).unwrap();
                tap.push_sound(&out[..len], clock0 + sound_ms * 48, at(sound_ms));
            }
        }
        tap.finish().unwrap();
        let Some(pcm) = decoded_sound(&path) else {
            let _ = std::fs::remove_file(&path);
            return;
        };
        let first = sound_from(&pcm, 0.0).unwrap();
        assert!((0.45..=0.62).contains(&first), "first tone at {first}");
        // The second tone where it came, with its pictures, not straight
        // after the first.
        let second = sound_from(&pcm, 1.2).unwrap();
        assert!((2.4..=2.62).contains(&second), "second tone at {second}");
        // No sample longer than an Opus packet can be.
        let probe = std::process::Command::new("ffprobe")
            .args(["-v", "error", "-select_streams", "a:0", "-show_entries", "packet=duration", "-of", "csv=p=0"])
            .arg(&path)
            .output()
            .unwrap();
        let longest = String::from_utf8_lossy(&probe.stdout).lines().filter_map(|l| l.trim().parse::<u64>().ok()).max().unwrap();
        assert!(longest <= 960, "a sound sample lasts {longest}");
        let decode = std::process::Command::new("ffmpeg").args(["-v", "error", "-i"]).arg(&path).args(["-f", "null", "-"]).output().unwrap();
        assert!(decode.status.success() && decode.stderr.is_empty(), "ffmpeg: {}", String::from_utf8_lossy(&decode.stderr));
        // Kept to try in other players: PERISCOPE_KEEP_RECORDING=<folder>.
        if let Ok(dir) = std::env::var("PERISCOPE_KEEP_RECORDING") {
            let _ = std::fs::copy(&path, std::path::Path::new(&dir).join("silence.mp4"));
        }
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn sound_held_back_by_the_network_stays_where_its_clock_says() {
        // A Wi-Fi stall: packets sent on time, arriving 400 ms late in a
        // burst. The tone goes on unbroken in the file.
        let path = std::env::temp_dir().join(format!("periscope-recording-stall-{}.mp4", std::process::id()));
        let tap = RecordTap::new(Recorder::create(&path).unwrap());
        let (w, h) = (320u32, 240u32);
        let config = EncoderConfig::new()
            .bitrate(BitRate::from_bps(bitrate(w, h)))
            .usage_type(UsageType::ScreenContentRealTime)
            .skip_frames(false)
            .adaptive_quantization(false)
            .background_detection(false);
        let mut enc = Encoder::with_api_config(OpenH264API::from_source(), config).unwrap();
        let mut opus = opus2::Encoder::new(48_000, opus2::Channels::Stereo, opus2::Application::LowDelay).unwrap();
        let start = std::time::Instant::now();
        let at = |ms: u64| start + std::time::Duration::from_millis(ms);
        let mut out = vec![0u8; 4000];
        let mut n = 0u64;
        for i in 0..90u32 {
            let rgba: Vec<u8> = (0..w * h).flat_map(|p| [((p % w + i * 8) % 256) as u8, (p / w) as u8, 128, 255]).collect();
            let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (w as usize, h as usize)));
            let ms = u64::from(i) * 33;
            let bits = enc.encode_at(&yuv, Timestamp::from_millis(ms)).unwrap();
            tap.push(&bits.to_vec(), Codec::H264, ms * 1000, Some((w, h)), at(ms));
            for p in 0..3u64 {
                let sound_ms = ms + p * 10;
                if !(500..2800).contains(&sound_ms) {
                    continue;
                }
                let pcm: Vec<f32> = (0..480)
                    .flat_map(|s| {
                        let v = ((n * 480 + s) as f32 * 440.0 * std::f32::consts::TAU / 48_000.0).sin() * 0.3;
                        [v, v]
                    })
                    .collect();
                n += 1;
                let len = opus.encode_float(&pcm, &mut out).unwrap();
                // Sent from 1.5 s to 1.9 s, they come at 1.9 s.
                let came = if (1500..1900).contains(&sound_ms) { 1900 } else { sound_ms };
                tap.push_sound(&out[..len], 9_000 + sound_ms * 48, at(came));
            }
        }
        tap.finish().unwrap();
        let Some(pcm) = decoded_sound(&path) else {
            let _ = std::fs::remove_file(&path);
            return;
        };
        // From where it starts to where it ends, never quiet for long.
        let first = sound_from(&pcm, 0.0).unwrap();
        assert!((0.45..=0.62).contains(&first), "tone starts at {first}");
        let from = (first * 48_000.0) as usize;
        let to = (2.7 * 48_000.0) as usize;
        let quiet = pcm[from..to.min(pcm.len())].windows(4800).filter(|w| w.iter().all(|v| v.unsigned_abs() < 1000)).count();
        assert_eq!(quiet, 0, "a silence of 100 ms or more inside the tone");
        let _ = std::fs::remove_file(&path);
    }
}
