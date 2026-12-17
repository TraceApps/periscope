//! Recording a session's pictures to an MP4 file on this device: Record
//! Session in the app, as the browser viewer's (which records WebM, the
//! browser's own format).
//!
//! An agent session records the H.264 or H.265 it receives as it is, with
//! nothing decoded or encoded again ([RecordTap], fed by the session); a
//! remote desktop session's pictures are encoded to H.264 by the app first
//! (periscope-api). Either way the access units come here in Annex B form,
//! and [Recorder] writes them to a plain MP4: `ftyp`, one `mdat` written as
//! the pictures come, and the `moov` that indexes them written at the end.
//! An agent's sound goes in too, as the Opus it comes in ([Recorder::push_sound]):
//! a second track, its start placed by when it came against the first
//! picture and its packets spaced by their own clock.

use std::fs::File;
use std::io::{BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Instant;

/// The codec a recording's pictures are in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Codec {
    H264,
    H265,
}

/// MP4 time units a second (the RTP video clock).
const TIMESCALE: u64 = 90_000;

/// The sound's: Opus is 48 kHz.
const SOUND_RATE: u64 = 48_000;

/// What an Opus packet from the agent lasts (10 ms), and the most a gap
/// between two is allowed to say.
const SOUND_PACKET: u64 = 480;

/// What a player decodes and drops at the start, and before wherever it
/// seeks to: 80 ms, the least the Opus in ISOBMFF encapsulation allows
/// (the sound comes in mid-stream, so its decoder starts cold).
const SOUND_PRE_SKIP: u16 = 3840;

/// Opus packets with no frame (decoded as silence: a frame lost, or not
/// sent), to fill a gap in the sound: 20 ms and 10 ms, CELT full band,
/// stereo (RFC 6716, section 3.1).
const SILENCE_20MS: [u8; 1] = [31 << 3 | 1 << 2];
const SILENCE_10MS: [u8; 1] = [30 << 3 | 1 << 2];

/// The NAL units of an Annex B access unit, without their start codes.
pub fn nal_units(data: &[u8]) -> Vec<&[u8]> {
    let mut out = Vec::new();
    let mut start: Option<usize> = None;
    let mut i = 0;
    while i + 3 <= data.len() {
        if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            if let Some(s) = start {
                // A four-byte start code's leading zero belongs to it, not
                // to the unit before (which never ends in a zero byte).
                let mut end = i;
                while end > s && data[end - 1] == 0 {
                    end -= 1;
                }
                if end > s {
                    out.push(&data[s..end]);
                }
            }
            i += 3;
            start = Some(i);
            continue;
        }
        i += 1;
    }
    if let Some(s) = start
        && s < data.len()
    {
        out.push(&data[s..]);
    }
    out
}

/// An Annex B access unit without its filler data NAL units (H.264 type 12,
/// H.265 type 38). Encoders held to a constant bitrate (VA-API's CBR, and
/// others) pad small pictures up to it with filler, which shows nothing: str0m
/// before 0.25 dropped it on the way out, and since 0.25 sends it, which
/// tripled what a still or simple screen cost on the network. Unchanged (and
/// not copied) when there is none.
pub fn without_filler(data: Vec<u8>, h265: bool) -> Vec<u8> {
    let filler = |nal: &[u8]| {
        let Some(&first) = nal.first() else { return false };
        if h265 { (first >> 1) & 0x3f == 38 } else { first & 0x1f == 12 }
    };
    let units = nal_units(&data);
    if !units.iter().any(|n| filler(n)) {
        return data;
    }
    let mut out = Vec::with_capacity(data.len());
    for nal in units.into_iter().filter(|n| !filler(n)) {
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(nal);
    }
    out
}

/// What a NAL unit is, as far as a recording cares.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Nal {
    Vps,
    Sps,
    Pps,
    /// An access unit delimiter: not kept in MP4 samples.
    Delimiter,
    /// A picture that starts again from nothing (IDR, or H.265's IRAP).
    Key,
    Other,
}

fn kind(nal: &[u8], codec: Codec) -> Nal {
    let Some(&first) = nal.first() else { return Nal::Other };
    match codec {
        Codec::H264 => match first & 0x1f {
            7 => Nal::Sps,
            8 => Nal::Pps,
            9 => Nal::Delimiter,
            5 => Nal::Key,
            _ => Nal::Other,
        },
        Codec::H265 => match (first >> 1) & 0x3f {
            32 => Nal::Vps,
            33 => Nal::Sps,
            34 => Nal::Pps,
            35 => Nal::Delimiter,
            16..=21 => Nal::Key,
            _ => Nal::Other,
        },
    }
}

/// The bytes of a NAL unit's payload with emulation prevention (the 3 in
/// 00 00 03) taken out.
fn unescape(nal: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(nal.len());
    let mut zeros = 0;
    for &b in nal {
        if zeros >= 2 && b == 3 {
            zeros = 0;
            continue;
        }
        zeros = if b == 0 { zeros + 1 } else { 0 };
        out.push(b);
    }
    out
}

/// One picture or sound packet in the file.
struct Sample {
    size: u32,
    /// In its track's units ([TIMESCALE] or [SOUND_RATE]) from its first.
    time: u64,
    key: bool,
    /// Where it is in the file: each is a chunk of its own, so the two
    /// tracks can lie interleaved as they came.
    offset: u64,
}

/// Writes the pictures (and sound) to a file as they come, and the index
/// at the end.
struct Mp4Writer {
    out: BufWriter<File>,
    /// Where the `mdat` box starts.
    mdat_at: u64,
    /// How far into the file it's written.
    at: u64,
    samples: Vec<Sample>,
    sound: Vec<Sample>,
    /// The index kept beside the file as it's written ([Recorder::indexed]),
    /// so a recording whose program ended without finishing it can still be
    /// made whole ([recover]); and when both were last written out.
    index: Option<BufWriter<File>>,
    flushed: Instant,
}

/// How often an indexed recording is written out to disk: what a crash
/// loses at most.
const FLUSH_EVERY: std::time::Duration = std::time::Duration::from_secs(2);

/// The `ftyp` every recording starts with.
fn ftyp() -> Vec<u8> {
    boxed(b"ftyp", &[b"isom".as_slice(), &0x200u32.to_be_bytes(), b"isom", b"iso2", b"mp41"].concat())
}

/// An index record: its kind (b'V' a picture, b'S' sound), whether it's a
/// keyframe, its size, time and place in the file.
const INDEX_RECORD: usize = 1 + 1 + 4 + 8 + 8;

/// The most one sample's time may be past the one before it (or the
/// first past the start) in an index being made whole: more is a spoiled
/// record, not a recording (a part is two hours at most).
const MOST_GAP: u64 = 4 * 3600 * TIMESCALE;

impl Mp4Writer {
    fn create(path: &Path) -> std::io::Result<Self> {
        let mut out = BufWriter::with_capacity(1 << 20, File::create(path)?);
        let ftyp = ftyp();
        out.write_all(&ftyp)?;
        let mdat_at = ftyp.len() as u64;
        // A 64-bit size, filled in at the end.
        out.write_all(&1u32.to_be_bytes())?;
        out.write_all(b"mdat")?;
        out.write_all(&0u64.to_be_bytes())?;
        Ok(Self { out, mdat_at, at: mdat_at + 16, samples: Vec::new(), sound: Vec::new(), index: None, flushed: Instant::now() })
    }

    /// The picture's codec, size and parameter sets, first in the index.
    fn index_config(&mut self, c: &Config) -> std::io::Result<()> {
        let Some(index) = self.index.as_mut() else { return Ok(()) };
        let mut b = vec![b'C', u8::from(c.codec == Codec::H265)];
        b.extend_from_slice(&c.width.to_be_bytes());
        b.extend_from_slice(&c.height.to_be_bytes());
        for set in [&c.vps, &c.sps, &c.pps] {
            b.extend_from_slice(&(set.len() as u16).to_be_bytes());
            b.extend_from_slice(set);
        }
        index.write_all(&b)
    }

    fn index_sample(&mut self, kind: u8, s: &Sample) -> std::io::Result<()> {
        let Some(index) = self.index.as_mut() else { return Ok(()) };
        let mut b = [0u8; INDEX_RECORD];
        b[0] = kind;
        b[1] = u8::from(s.key);
        b[2..6].copy_from_slice(&s.size.to_be_bytes());
        b[6..14].copy_from_slice(&s.time.to_be_bytes());
        b[14..22].copy_from_slice(&s.offset.to_be_bytes());
        index.write_all(&b)?;
        // Written out every so often: the pictures first, then what
        // indexes them (an index ahead of the file is cut back to it).
        if self.flushed.elapsed() >= FLUSH_EVERY {
            self.flushed = Instant::now();
            self.out.flush()?;
            if let Some(index) = self.index.as_mut() {
                index.flush()?;
            }
        }
        Ok(())
    }

    /// One picture: its NAL units, each with a four-byte length.
    fn push(&mut self, nals: &[&[u8]], time: u64, key: bool) -> std::io::Result<()> {
        let mut size = 0u32;
        for nal in nals {
            self.out.write_all(&(nal.len() as u32).to_be_bytes())?;
            self.out.write_all(nal)?;
            size += 4 + nal.len() as u32;
        }
        let sample = Sample { size, time, key, offset: self.at };
        self.index_sample(b'V', &sample)?;
        self.samples.push(sample);
        self.at += u64::from(size);
        Ok(())
    }

    /// One Opus packet, at [time] in [SOUND_RATE] units from the first
    /// picture (a whole number of packets), any gap before it filled with
    /// silence, so each sample lasts what its packet does.
    fn push_sound(&mut self, packet: &[u8], time: u64) -> std::io::Result<()> {
        if let Some(last) = self.sound.last() {
            let mut at = last.time + SOUND_PACKET;
            while at + SOUND_PACKET <= time {
                let filler: &[u8] = if at + 2 * SOUND_PACKET <= time { &SILENCE_20MS } else { &SILENCE_10MS };
                self.write_sound(filler, at)?;
                at += if filler == SILENCE_20MS { 2 * SOUND_PACKET } else { SOUND_PACKET };
            }
        }
        self.write_sound(packet, time)
    }

    fn write_sound(&mut self, packet: &[u8], time: u64) -> std::io::Result<()> {
        self.out.write_all(packet)?;
        let sample = Sample { size: packet.len() as u32, time, key: true, offset: self.at };
        self.index_sample(b'S', &sample)?;
        self.sound.push(sample);
        self.at += packet.len() as u64;
        Ok(())
    }

    /// The `mdat` size filled in and the index written after it. [last]
    /// is how long the last picture is shown.
    fn finish(mut self, config: &Config, last: u64) -> std::io::Result<()> {
        let data = self.at - (self.mdat_at + 16);
        let moov = moov(config, &self.samples, &self.sound, last);
        // Finished, the index isn't needed (and isn't kept open).
        self.index = None;
        self.out.write_all(&moov)?;
        self.out.flush()?;
        let mut file = self.out.into_inner().map_err(|e| e.into_error())?;
        file.seek(SeekFrom::Start(self.mdat_at + 8))?;
        file.write_all(&(16 + data).to_be_bytes())?;
        file.sync_all()
    }
}

/// What the index says about the pictures: their codec, size and the
/// parameter sets from the first keyframe.
struct Config {
    codec: Codec,
    width: u32,
    height: u32,
    vps: Vec<u8>,
    sps: Vec<u8>,
    pps: Vec<u8>,
    /// The size may change partway, each new one starting at a keyframe
    /// with its own parameter sets: H.264 as avc3 (parameter sets in the
    /// pictures too), which decoders follow; H.265 is hev1 either way.
    resizes: bool,
}

fn boxed(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(body.len() + 8);
    out.extend_from_slice(&(body.len() as u32 + 8).to_be_bytes());
    out.extend_from_slice(kind);
    out.extend_from_slice(body);
    out
}

fn full(kind: &[u8; 4], version: u8, flags: u32, body: &[u8]) -> Vec<u8> {
    let mut b = Vec::with_capacity(body.len() + 4);
    b.extend_from_slice(&((u32::from(version) << 24) | (flags & 0xff_ffff)).to_be_bytes());
    b.extend_from_slice(body);
    boxed(kind, &b)
}

/// The identity matrix, as movie and track headers carry it.
const MATRIX: [u32; 9] = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000];

fn moov(c: &Config, samples: &[Sample], sound: &[Sample], last: u64) -> Vec<u8> {
    // Each picture lasts until the next; the last as long as it was shown.
    let mut deltas: Vec<u32> = samples.windows(2).map(|w| (w[1].time - w[0].time).max(1) as u32).collect();
    if !samples.is_empty() {
        deltas.push(last.clamp(1, u64::from(u32::MAX)) as u32);
    }
    let duration: u64 = deltas.iter().map(|d| u64::from(*d)).sum();
    let millis = duration * 1000 / TIMESCALE;
    // The sound: each packet until the next (gaps were filled with
    // silence), the last its own length.
    let mut sound_deltas: Vec<u32> = sound
        .windows(2)
        .map(|w| (w[1].time.saturating_sub(w[0].time)).clamp(1, u64::from(u32::MAX)) as u32)
        .collect();
    if !sound.is_empty() {
        sound_deltas.push(SOUND_PACKET as u32);
    }
    let sound_duration: u64 = sound_deltas.iter().map(|d| u64::from(*d)).sum();
    let sound_start_ms = sound.first().map_or(0, |s| s.time * 1000 / SOUND_RATE);
    let sound_ms = sound_duration * 1000 / SOUND_RATE;
    // The pre-skip's first: what's presented starts that far in.
    let pre_skip_ms = u64::from(SOUND_PRE_SKIP) * 1000 / SOUND_RATE;
    let movie_ms = millis.max(sound_start_ms + sound_ms);

    let mut mvhd = Vec::new();
    mvhd.extend_from_slice(&[0u8; 8]); // created, modified
    mvhd.extend_from_slice(&1000u32.to_be_bytes());
    mvhd.extend_from_slice(&(movie_ms.min(u64::from(u32::MAX)) as u32).to_be_bytes());
    mvhd.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
    mvhd.extend_from_slice(&0x0100u16.to_be_bytes()); // volume 1.0
    mvhd.extend_from_slice(&[0u8; 10]);
    MATRIX.iter().for_each(|m| mvhd.extend_from_slice(&m.to_be_bytes()));
    mvhd.extend_from_slice(&[0u8; 24]);
    mvhd.extend_from_slice(&(if sound.is_empty() { 2u32 } else { 3 }).to_be_bytes()); // next track
    let mvhd = full(b"mvhd", 0, 0, &mvhd);

    let mut stsd = 1u32.to_be_bytes().to_vec();
    stsd.extend_from_slice(&sample_entry(c));
    let video = track(Track {
        id: 1,
        millis,
        size: Some((c.width, c.height)),
        timescale: TIMESCALE as u32,
        duration,
        handler: b"vide",
        header: full(b"vmhd", 0, 1, &[0u8; 8]),
        stsd: full(b"stsd", 0, 0, &stsd),
        deltas: &deltas,
        samples,
        keys: true,
        edit: None,
        roll: None,
    });
    let mut traks = vec![mvhd, video];
    if !sound.is_empty() {
        let mut stsd = 1u32.to_be_bytes().to_vec();
        stsd.extend_from_slice(&opus_entry());
        traks.push(track(Track {
            id: 2,
            millis: sound_ms,
            size: None,
            timescale: SOUND_RATE as u32,
            duration: sound_duration,
            handler: b"soun",
            // Balance in the middle.
            header: full(b"smhd", 0, 0, &[0u8; 4]),
            stsd: full(b"stsd", 0, 0, &stsd),
            deltas: &sound_deltas,
            samples: sound,
            keys: false,
            // Each packet presented when it came: the decoded pre-skip
            // dropped, so the track starts that much later.
            edit: Some(Edit { empty_ms: sound_start_ms + pre_skip_ms, media_time: u32::from(SOUND_PRE_SKIP), ms: sound_ms.saturating_sub(pre_skip_ms) }),
            roll: Some(-((u64::from(SOUND_PRE_SKIP) / SOUND_PACKET) as i16)),
        }));
    }
    boxed(b"moov", &traks.concat())
}

/// What a track's boxes are made of.
struct Track<'a> {
    id: u32,
    /// Its length, in the movie's milliseconds.
    millis: u64,
    /// A picture's size; none for sound.
    size: Option<(u32, u32)>,
    timescale: u32,
    duration: u64,
    handler: &'a [u8; 4],
    /// vmhd or smhd.
    header: Vec<u8>,
    stsd: Vec<u8>,
    deltas: &'a [u32],
    samples: &'a [Sample],
    /// Whether it says which samples are keyframes (pictures; every sound
    /// packet is one).
    keys: bool,
    /// Its edit list: none plays it from the movie's start.
    edit: Option<Edit>,
    /// The sound's roll recovery: how many packets before a seek's target
    /// a player decodes first (negative).
    roll: Option<i16>,
}

/// An edit list of an empty stretch, then the track from [media_time] (in
/// its own units) for [ms].
struct Edit {
    empty_ms: u64,
    media_time: u32,
    ms: u64,
}

fn track(t: Track) -> Vec<u8> {
    let mut tkhd = Vec::new();
    tkhd.extend_from_slice(&[0u8; 8]);
    tkhd.extend_from_slice(&t.id.to_be_bytes());
    tkhd.extend_from_slice(&[0u8; 4]);
    let presented = t.edit.as_ref().map_or(t.millis, |e| e.empty_ms + e.ms);
    tkhd.extend_from_slice(&(presented.min(u64::from(u32::MAX)) as u32).to_be_bytes());
    tkhd.extend_from_slice(&[0u8; 8]);
    // Layer, alternate group, volume (full for sound), reserved.
    tkhd.extend_from_slice(&[0u8; 4]);
    tkhd.extend_from_slice(&(if t.size.is_none() { 0x0100u16 } else { 0 }).to_be_bytes());
    tkhd.extend_from_slice(&[0u8; 2]);
    MATRIX.iter().for_each(|m| tkhd.extend_from_slice(&m.to_be_bytes()));
    let (w, h) = t.size.unwrap_or((0, 0));
    tkhd.extend_from_slice(&(w << 16).to_be_bytes());
    tkhd.extend_from_slice(&(h << 16).to_be_bytes());
    // Enabled, in the movie.
    let tkhd = full(b"tkhd", 0, 3, &tkhd);

    // Starting after the first picture: that long empty first.
    let edts = t.edit.as_ref().map(|e| {
        let mut elst = 2u32.to_be_bytes().to_vec();
        elst.extend_from_slice(&(e.empty_ms.min(u64::from(u32::MAX)) as u32).to_be_bytes());
        elst.extend_from_slice(&(-1i32).to_be_bytes());
        elst.extend_from_slice(&0x0001_0000u32.to_be_bytes());
        elst.extend_from_slice(&(e.ms.min(u64::from(u32::MAX)) as u32).to_be_bytes());
        elst.extend_from_slice(&e.media_time.to_be_bytes());
        elst.extend_from_slice(&0x0001_0000u32.to_be_bytes());
        boxed(b"edts", &full(b"elst", 0, 0, &elst))
    });

    let mut mdhd = Vec::new();
    mdhd.extend_from_slice(&[0u8; 16]); // created, modified (64-bit)
    mdhd.extend_from_slice(&t.timescale.to_be_bytes());
    mdhd.extend_from_slice(&t.duration.to_be_bytes());
    mdhd.extend_from_slice(&0x55c4u16.to_be_bytes()); // "und"
    mdhd.extend_from_slice(&[0u8; 2]);
    let mdhd = full(b"mdhd", 1, 0, &mdhd);

    let mut hdlr = Vec::new();
    hdlr.extend_from_slice(&[0u8; 4]);
    hdlr.extend_from_slice(t.handler);
    hdlr.extend_from_slice(&[0u8; 12]);
    hdlr.extend_from_slice(b"Periscope\0");
    let hdlr = full(b"hdlr", 0, 0, &hdlr);

    let dinf = boxed(b"dinf", &full(b"dref", 0, 0, &[1u32.to_be_bytes().as_slice(), &full(b"url ", 0, 1, &[])].concat()));

    // Runs of equal durations.
    let mut runs: Vec<(u32, u32)> = Vec::new();
    for d in t.deltas {
        match runs.last_mut() {
            Some((n, delta)) if delta == d => *n += 1,
            _ => runs.push((1, *d)),
        }
    }
    let mut stts = (runs.len() as u32).to_be_bytes().to_vec();
    for (n, d) in &runs {
        stts.extend_from_slice(&n.to_be_bytes());
        stts.extend_from_slice(&d.to_be_bytes());
    }
    let stts = full(b"stts", 0, 0, &stts);

    let stss = t.keys.then(|| {
        let keys: Vec<u32> = t.samples.iter().enumerate().filter(|(_, s)| s.key).map(|(i, _)| i as u32 + 1).collect();
        let mut stss = (keys.len() as u32).to_be_bytes().to_vec();
        keys.iter().for_each(|k| stss.extend_from_slice(&k.to_be_bytes()));
        full(b"stss", 0, 0, &stss)
    });

    let mut stsz = 0u32.to_be_bytes().to_vec();
    stsz.extend_from_slice(&(t.samples.len() as u32).to_be_bytes());
    t.samples.iter().for_each(|s| stsz.extend_from_slice(&s.size.to_be_bytes()));
    let stsz = full(b"stsz", 0, 0, &stsz);

    // Each sample a chunk of its own, wherever it lies.
    let stsc = full(b"stsc", 0, 0, &[1u32, 1, 1, 1].iter().flat_map(|v| v.to_be_bytes()).collect::<Vec<u8>>());
    let mut co64 = (t.samples.len() as u32).to_be_bytes().to_vec();
    t.samples.iter().for_each(|s| co64.extend_from_slice(&s.offset.to_be_bytes()));
    let co64 = full(b"co64", 0, 0, &co64);

    // Every sound packet in one roll recovery group.
    let roll = t.roll.map(|distance| {
        let mut sgpd = b"roll".to_vec();
        sgpd.extend_from_slice(&2u32.to_be_bytes()); // each entry's length
        sgpd.extend_from_slice(&1u32.to_be_bytes());
        sgpd.extend_from_slice(&distance.to_be_bytes());
        let mut sbgp = b"roll".to_vec();
        sbgp.extend_from_slice(&1u32.to_be_bytes());
        sbgp.extend_from_slice(&(t.samples.len() as u32).to_be_bytes());
        sbgp.extend_from_slice(&1u32.to_be_bytes());
        [full(b"sgpd", 1, 0, &sgpd), full(b"sbgp", 0, 0, &sbgp)].concat()
    });
    let stbl = boxed(b"stbl", &[t.stsd, stts, stss.unwrap_or_default(), stsz, stsc, co64, roll.unwrap_or_default()].concat());
    let minf = boxed(b"minf", &[t.header, dinf, stbl].concat());
    let mdia = boxed(b"mdia", &[mdhd, hdlr, minf].concat());
    boxed(b"trak", &[tkhd, edts.unwrap_or_default(), mdia].concat())
}

/// The sound's sample entry: Opus, stereo at 48 kHz, with its dOps (the
/// Opus in ISOBMFF encapsulation).
fn opus_entry() -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&[0u8; 6]);
    b.extend_from_slice(&1u16.to_be_bytes()); // data reference
    b.extend_from_slice(&[0u8; 8]);
    b.extend_from_slice(&2u16.to_be_bytes()); // channels
    b.extend_from_slice(&16u16.to_be_bytes()); // sample size
    b.extend_from_slice(&[0u8; 4]);
    b.extend_from_slice(&((SOUND_RATE as u32) << 16).to_be_bytes());
    let mut dops = vec![0u8, 2]; // version, output channels
    dops.extend_from_slice(&SOUND_PRE_SKIP.to_be_bytes());
    dops.extend_from_slice(&(SOUND_RATE as u32).to_be_bytes()); // input rate
    dops.extend_from_slice(&0i16.to_be_bytes()); // output gain
    dops.push(0); // channel mapping family: mono or stereo
    b.extend_from_slice(&boxed(b"dOps", &dops));
    boxed(b"Opus", &b)
}

/// The visual sample entry: avc1 with its avcC, or hev1 (parameter sets
/// may come again in the pictures) with its hvcC.
fn sample_entry(c: &Config) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&[0u8; 6]);
    b.extend_from_slice(&1u16.to_be_bytes()); // data reference
    b.extend_from_slice(&[0u8; 16]);
    b.extend_from_slice(&(c.width.min(0xffff) as u16).to_be_bytes());
    b.extend_from_slice(&(c.height.min(0xffff) as u16).to_be_bytes());
    b.extend_from_slice(&0x0048_0000u32.to_be_bytes()); // 72 dpi
    b.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    b.extend_from_slice(&[0u8; 4]);
    b.extend_from_slice(&1u16.to_be_bytes()); // a frame a sample
    b.extend_from_slice(&[0u8; 32]); // compressor name
    b.extend_from_slice(&0x0018u16.to_be_bytes()); // depth
    b.extend_from_slice(&0xffffu16.to_be_bytes());
    match c.codec {
        Codec::H264 => {
            b.extend_from_slice(&boxed(b"avcC", &avcc(&c.sps, &c.pps)));
            boxed(if c.resizes { b"avc3" } else { b"avc1" }, &b)
        }
        Codec::H265 => {
            b.extend_from_slice(&boxed(b"hvcC", &hvcc(&c.vps, &c.sps, &c.pps)));
            boxed(b"hev1", &b)
        }
    }
}

fn avcc(sps: &[u8], pps: &[u8]) -> Vec<u8> {
    let at = |i: usize| sps.get(i).copied().unwrap_or(0);
    let mut b = vec![1, at(1), at(2), at(3), 0xff, 0xe1];
    b.extend_from_slice(&(sps.len() as u16).to_be_bytes());
    b.extend_from_slice(sps);
    b.push(1);
    b.extend_from_slice(&(pps.len() as u16).to_be_bytes());
    b.extend_from_slice(pps);
    b
}

fn hvcc(vps: &[u8], sps: &[u8], pps: &[u8]) -> Vec<u8> {
    // The general profile, tier and level: twelve bytes of the SPS, after
    // its two-byte header and the byte with its VPS id and sub-layers.
    let raw = unescape(sps);
    let mut ptl = [0u8; 12];
    if raw.len() >= 15 {
        ptl.copy_from_slice(&raw[3..15]);
    }
    let mut b = vec![1];
    b.extend_from_slice(&ptl[..11]); // profile space/tier/idc, flags, constraints
    b.push(ptl[11]); // level
    b.extend_from_slice(&0xf000u16.to_be_bytes()); // min spatial segmentation
    b.push(0xfc); // parallelism
    b.push(0xfd); // 4:2:0
    b.push(0xf8); // 8-bit luma
    b.push(0xf8); // 8-bit chroma
    b.extend_from_slice(&0u16.to_be_bytes()); // average frame rate
    // One temporal layer, nested; four-byte lengths.
    b.push(0b0000_1111);
    let sets: Vec<(u8, &[u8])> = [(32u8, vps), (33, sps), (34, pps)].into_iter().filter(|(_, s)| !s.is_empty()).collect();
    b.push(sets.len() as u8);
    for (kind, set) in sets {
        b.push(kind & 0x3f);
        b.extend_from_slice(&1u16.to_be_bytes());
        b.extend_from_slice(&(set.len() as u16).to_be_bytes());
        b.extend_from_slice(set);
    }
    b
}

/// What a finished recording holds.
#[derive(Clone, Debug, PartialEq)]
pub struct Summary {
    pub frames: u64,
    pub seconds: f64,
    /// The pictures' codec and (first) size.
    pub codec: Codec,
    pub width: u32,
    pub height: u32,
    /// Whether the computer's sound is in it.
    pub sound: bool,
}

/// A recording in progress: pictures in, an MP4 file out. It starts with a
/// keyframe that carries its parameter sets; pictures before one are left
/// out, and it ends where the codec or the size changes (the file has one of
/// each), unless it was made to follow a new size ([Recorder::resizing]).
pub struct Recorder {
    path: PathBuf,
    writer: Option<Mp4Writer>,
    config: Option<Config>,
    /// The first picture's time, in microseconds of the caller's clock, and
    /// the last one's.
    first: Option<u64>,
    last: u64,
    /// When the first picture was written, for how long the last is shown.
    started: Option<Instant>,
    frames: u64,
    error: Option<String>,
    /// What kind of error stopped it ("the disk is full" is said apart).
    error_kind: Option<std::io::ErrorKind>,
    /// The picture changed codec or size partway (the H.265 fallback, a
    /// remote desktop resized): the file, which has one of each, ends there.
    cut: bool,
    /// When the first picture came, which the sound's start is placed by.
    first_arrived: Option<Instant>,
    /// The first sound packet's own clock, and where it starts after the
    /// first picture (both in [SOUND_RATE] units); and the last one's time.
    sound_base: Option<(u64, u64)>,
    sound_last: Option<u64>,
    /// A new size goes on in the same file ([Recorder::resizing]); the size
    /// the pictures are at now.
    resizes: bool,
    size: Option<(u32, u32)>,
    /// Pictures were left out ([Recorder::skipped]): nothing until the next
    /// keyframe, which decodes without them.
    gap: bool,
}

impl Recorder {
    /// Starts a recording into a new file at [path].
    pub fn create(path: impl Into<PathBuf>) -> Result<Self, String> {
        let path = path.into();
        let writer = Mp4Writer::create(&path).map_err(|e| format!("couldn't create {}: {e}", path.display()))?;
        Ok(Self {
            path,
            writer: Some(writer),
            config: None,
            first: None,
            last: 0,
            started: None,
            frames: 0,
            error: None,
            error_kind: None,
            cut: false,
            first_arrived: None,
            sound_base: None,
            sound_last: None,
            resizes: false,
            size: None,
            gap: false,
        })
    }

    /// The pictures may change size partway (an agent's own recording: its
    /// encoder starts again at a new size as the network changes), each new
    /// size from a keyframe that carries its parameter sets.
    pub fn resizing(mut self) -> Self {
        self.resizes = true;
        self
    }

    /// Keeps an index beside the file at [index] as it's written, so that
    /// what was recorded can be made whole ([recover]) if this program
    /// ends without finishing it.
    pub fn indexed(mut self, index: impl AsRef<Path>) -> Result<Self, String> {
        let index = index.as_ref();
        let f = File::create(index).map_err(|e| format!("couldn't create {}: {e}", index.display()))?;
        if let Some(w) = self.writer.as_mut() {
            w.index = Some(BufWriter::with_capacity(64 << 10, f));
        }
        Ok(self)
    }

    /// Whether a keyframe is still needed to start from, or to go on from
    /// after pictures were left out.
    pub fn waiting(&self) -> bool {
        self.config.is_none() || self.gap
    }

    /// Whether it has stopped taking pictures: the codec changed (or the
    /// size, unless [resizing]), or it couldn't write.
    pub fn ended(&self) -> bool {
        self.cut || self.error.is_some()
    }

    /// Why it couldn't write, if it couldn't, and whether that's a full disk.
    pub fn failed(&self) -> Option<(&str, bool)> {
        self.error.as_deref().map(|e| (e, self.error_kind == Some(std::io::ErrorKind::StorageFull)))
    }

    /// Pictures meant for it were left out (it couldn't keep up): it goes
    /// on from the next keyframe.
    pub fn skipped(&mut self) {
        if self.config.is_some() {
            self.gap = true;
        }
    }

    /// How long it covers so far, in seconds (pictures).
    pub fn seconds(&self) -> f64 {
        self.first.map_or(0.0, |f| (self.last - f) as f64 / 1e6)
    }

    /// How far into the file it's written.
    pub fn bytes(&self) -> u64 {
        self.writer.as_ref().map_or(0, |w| w.at)
    }

    fn fail(&mut self, e: std::io::Error) {
        self.error_kind = Some(e.kind());
        self.error = Some(format!("couldn't write the recording: {e}"));
    }

    /// One access unit (Annex B) at [micros] on the caller's clock, shown
    /// at [size] when known, arriving now.
    pub fn push(&mut self, data: &[u8], codec: Codec, micros: u64, size: Option<(u32, u32)>) {
        self.push_arrived(data, codec, micros, size, Instant::now());
    }

    /// As [push], for a picture that came off the network at [arrived] (an
    /// agent's), which the sound's start is placed against.
    pub fn push_arrived(&mut self, data: &[u8], codec: Codec, micros: u64, size: Option<(u32, u32)>, arrived: Instant) {
        if self.error.is_some() || self.cut {
            return;
        }
        let nals = nal_units(data);
        let key = nals.iter().any(|n| kind(n, codec) == Nal::Key);
        let has_sets = |nals: &[&[u8]]| {
            let has = |want: Nal| nals.iter().any(|n| kind(n, codec) == want);
            has(Nal::Sps) && has(Nal::Pps) && (codec == Codec::H264 || has(Nal::Vps))
        };
        if self.config.is_none() {
            let find = |want: Nal| nals.iter().find(|n| kind(n, codec) == want).map(|n| n.to_vec()).unwrap_or_default();
            let (vps, sps, pps) = (find(Nal::Vps), find(Nal::Sps), find(Nal::Pps));
            let complete = !sps.is_empty() && !pps.is_empty() && (codec == Codec::H264 || !vps.is_empty());
            let Some((width, height)) = size.filter(|_| key && complete) else { return };
            let config = Config { codec, width, height, vps, sps, pps, resizes: self.resizes };
            if let Some(w) = self.writer.as_mut()
                && let Err(e) = w.index_config(&config)
            {
                self.fail(e);
                return;
            }
            self.config = Some(config);
            self.size = Some((width, height));
        }
        if self.config.as_ref().is_some_and(|c| c.codec != codec) {
            self.cut = true;
            return;
        }
        if let Some(s) = size.filter(|s| Some(*s) != self.size) {
            if !self.resizes {
                self.cut = true;
                return;
            }
            // A new size starts from a keyframe that says it; until one
            // comes, nothing.
            if !(key && has_sets(&nals)) {
                return;
            }
            self.size = Some(s);
        }
        // After a gap, from a keyframe on.
        if self.gap {
            if !key {
                return;
            }
            self.gap = false;
        }
        let first = *self.first.get_or_insert(micros);
        // Always forward, if only by a tick.
        let micros = if self.frames > 0 { micros.max(self.last + 12) } else { micros };
        self.last = micros;
        self.started.get_or_insert_with(Instant::now);
        self.first_arrived.get_or_insert(arrived);
        let kept: Vec<&[u8]> = nals.into_iter().filter(|n| kind(n, codec) != Nal::Delimiter).collect();
        let time = (micros - first) * TIMESCALE / 1_000_000;
        if let Some(w) = self.writer.as_mut()
            && let Err(e) = w.push(&kept, time, key)
        {
            self.fail(e);
            return;
        }
        self.frames += 1;
    }

    /// One Opus packet of the computer's sound, at [clock] (its own, in
    /// [SOUND_RATE] units), off the network at [arrived]: placed after the
    /// first picture by when it came,
    /// and after the packet before it by its clock. Before the first
    /// picture, or once the pictures end, there's nothing to go with.
    pub fn push_sound(&mut self, packet: &[u8], clock: u64, arrived: Instant) {
        if self.error.is_some() || self.cut || packet.is_empty() {
            return;
        }
        let Some(first) = self.first_arrived else { return };
        // The first placed by when it came, in packets from the first
        // picture; the rest by its clock, which goes on through a silence
        // (the agent keeps it with real time) and isn't moved by the
        // network holding packets back.
        let came = arrived.saturating_duration_since(first).as_micros() as u64 * SOUND_RATE / 1_000_000 / SOUND_PACKET * SOUND_PACKET;
        let (base, start) = *self.sound_base.get_or_insert((clock, came));
        let mut time = start + clock.saturating_sub(base) / SOUND_PACKET * SOUND_PACKET;
        // Always forward, by a packet at least.
        if let Some(last) = self.sound_last {
            time = time.max(last + SOUND_PACKET);
        }
        self.sound_last = Some(time);
        if let Some(w) = self.writer.as_mut()
            && let Err(e) = w.push_sound(packet, time)
        {
            self.fail(e);
        }
    }

    /// Writes the index and closes the file. With no pictures at all, the
    /// file is removed and that's an error.
    pub fn finish(self) -> Result<Summary, String> {
        self.finish_at(None)
    }

    /// Finishes it as of [end] (when everyone left, for a recording kept
    /// open a while for them to come back), the last picture held until
    /// then rather than until now. None: until now.
    pub fn finish_at(mut self, end: Option<Instant>) -> Result<Summary, String> {
        let writer = self.writer.take();
        let Some(config) = self.config.take().filter(|_| self.frames > 0) else {
            drop(writer);
            let _ = std::fs::remove_file(&self.path);
            return Err("no pictures were recorded".to_owned());
        };
        if let Some(e) = self.error.take() {
            return Err(e);
        }
        // The last picture stays up for as long as it has been showing:
        // the time since the first, less the time the pictures cover.
        let covered = self.last - self.first.unwrap_or(self.last);
        let wall = self.started.map_or(0, |s| end.map_or_else(|| s.elapsed(), |e| e.saturating_duration_since(s)).as_micros() as u64);
        // Cut short, it ends with the last picture it has (not that picture
        // held for the rest of the session).
        let last_us = if self.cut { 1_000_000 / 30 } else { wall.saturating_sub(covered).max(1_000_000 / 30) };
        let seconds = (covered + last_us) as f64 / 1e6;
        let last = last_us * TIMESCALE / 1_000_000;
        let writer = writer.ok_or_else(|| "the recording was already finished".to_owned())?;
        let sound = !writer.sound.is_empty();
        writer.finish(&config, last).map_err(|e| format!("couldn't finish the recording: {e}"))?;
        Ok(Summary { frames: self.frames, seconds, codec: config.codec, width: config.width, height: config.height, sound })
    }
}

/// Makes whole a recording whose program ended before it was finished
/// (the computer restarted, the agent crashed): from the index kept beside
/// it ([Recorder::indexed]), what was written is indexed and the file
/// closed, cut back to the last picture or sound written out whole. Errs
/// when nothing in it can be played.
pub fn recover(path: &Path, index: &Path) -> Result<Summary, String> {
    let bytes = std::fs::read(index).map_err(|e| format!("couldn't read {}: {e}", index.display()))?;
    let len = std::fs::metadata(path).map_err(|e| format!("couldn't read {}: {e}", path.display()))?.len();
    let mdat_at = ftyp().len() as u64;
    // The picture's codec, size and parameter sets, first.
    let mut at = 0usize;
    let take = |at: &mut usize, n: usize| -> Option<&[u8]> {
        let s = bytes.get(*at..*at + n)?;
        *at += n;
        Some(s)
    };
    let config = (|| {
        if take(&mut at, 1)? != b"C" {
            return None;
        }
        let codec = if take(&mut at, 1)?[0] == 1 { Codec::H265 } else { Codec::H264 };
        let width = u32::from_be_bytes(take(&mut at, 4)?.try_into().ok()?);
        let height = u32::from_be_bytes(take(&mut at, 4)?.try_into().ok()?);
        let mut sets = Vec::new();
        for _ in 0..3 {
            let n = u16::from_be_bytes(take(&mut at, 2)?.try_into().ok()?) as usize;
            sets.push(take(&mut at, n)?.to_vec());
        }
        let pps = sets.pop()?;
        let sps = sets.pop()?;
        let vps = sets.pop()?;
        Some(Config { codec, width, height, vps, sps, pps, resizes: true })
    })()
    .ok_or_else(|| "nothing was recorded".to_owned())?;
    let mut samples: Vec<Sample> = Vec::new();
    let mut sound: Vec<Sample> = Vec::new();
    let first = mdat_at + 16;
    let mut end = first;
    // The index is trusted only as far as it makes sense: each sample in
    // the media data, whole in the file, and its time on from the last
    // one's (a spoiled record ends it there, keeping what came before).
    while let Some(r) = take(&mut at, INDEX_RECORD) {
        let s = Sample {
            key: r[1] == 1,
            size: u32::from_be_bytes(r[2..6].try_into().unwrap()),
            time: u64::from_be_bytes(r[6..14].try_into().unwrap()),
            offset: u64::from_be_bytes(r[14..22].try_into().unwrap()),
        };
        let Some(last) = s.offset.checked_add(u64::from(s.size)).filter(|l| *l <= len && s.offset >= first) else { break };
        let track = match r[0] {
            b'V' => &mut samples,
            b'S' => &mut sound,
            _ => break,
        };
        if track.last().is_some_and(|p| s.time < p.time || s.time - p.time > MOST_GAP) || (track.is_empty() && s.time > MOST_GAP) {
            break;
        }
        end = end.max(last);
        track.push(s);
    }
    if samples.is_empty() {
        return Err("nothing was recorded".to_owned());
    }
    let frames = samples.len() as u64;
    let covered = samples.last().map_or(0, |s| s.time);
    let last = TIMESCALE / 30;
    let file = std::fs::OpenOptions::new().write(true).open(path).map_err(|e| format!("couldn't open {}: {e}", path.display()))?;
    file.set_len(end).map_err(|e| format!("couldn't cut {}: {e}", path.display()))?;
    let mut out = BufWriter::new(file);
    let has_sound = !sound.is_empty();
    let mut write = || -> std::io::Result<()> {
        out.seek(SeekFrom::End(0))?;
        out.write_all(&moov(&config, &samples, &sound, last))?;
        out.seek(SeekFrom::Start(mdat_at + 8))?;
        out.write_all(&(end - mdat_at).to_be_bytes())?;
        out.flush()?;
        out.get_ref().sync_all()
    };
    write().map_err(|e| format!("couldn't finish {}: {e}", path.display()))?;
    Ok(Summary { frames, seconds: (covered + last) as f64 / TIMESCALE as f64, codec: config.codec, width: config.width, height: config.height, sound: has_sound })
}

/// A recording a session feeds with what it receives: shared between the
/// session and whoever started it, who takes it out to finish it (after
/// which the session's pushes go nowhere).
#[derive(Clone)]
pub struct RecordTap(pub Arc<Mutex<Option<Recorder>>>);

impl RecordTap {
    pub fn new(recorder: Recorder) -> Self {
        Self(Arc::new(Mutex::new(Some(recorder))))
    }

    /// Feeds it one access unit, off the network at [arrived].
    pub fn push(&self, data: &[u8], codec: Codec, micros: u64, size: Option<(u32, u32)>, arrived: Instant) {
        if let Some(r) = self.0.lock().unwrap().as_mut() {
            r.push_arrived(data, codec, micros, size, arrived);
        }
    }

    /// Feeds it one packet of the computer's sound, off the network at
    /// [arrived].
    pub fn push_sound(&self, packet: &[u8], clock: u64, arrived: Instant) {
        if let Some(r) = self.0.lock().unwrap().as_mut() {
            r.push_sound(packet, clock, arrived);
        }
    }

    /// Whether it still wants a keyframe to start from.
    pub fn waiting(&self) -> bool {
        self.0.lock().unwrap().as_ref().is_some_and(Recorder::waiting)
    }

    /// Takes the recording out and finishes it.
    pub fn finish(&self) -> Result<Summary, String> {
        let taken = self.0.lock().unwrap().take();
        taken.ok_or_else(|| "the recording was already finished".to_owned())?.finish()
    }
}

impl PartialEq for RecordTap {
    fn eq(&self, other: &Self) -> bool {
        Arc::ptr_eq(&self.0, &other.0)
    }
}

impl std::fmt::Debug for RecordTap {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("RecordTap")
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn filler_is_dropped_and_the_picture_kept() {
        // H.264: SPS, PPS, an IDR slice, then filler (type 12, 0xff... 0x80).
        let sps = [0x67, 0x64, 0x00, 0x1f];
        let pps = [0x68, 0xee, 0x3c, 0x80];
        let idr = [0x65, 0x88, 0x84, 0x00, 0x33];
        let fill = [0x0c, 0xff, 0xff, 0xff, 0x80];
        let mut au = Vec::new();
        for (code, nal) in [(&[0, 0, 0, 1][..], &sps[..]), (&[0, 0, 1], &pps), (&[0, 0, 0, 1], &idr), (&[0, 0, 0, 1], &fill)] {
            au.extend_from_slice(code);
            au.extend_from_slice(nal);
        }
        let out = without_filler(au, false);
        assert_eq!(nal_units(&out), vec![&sps[..], &pps[..], &idr[..]]);
        // Nothing to drop: the same bytes, as they were.
        let plain = [&[0, 0, 0, 1][..], &idr].concat();
        assert_eq!(without_filler(plain.clone(), false), plain);
        // H.265: FD_NUT is type 38 (0x4c 0x01), a TRAIL_R slice (type 1) stays.
        let slice = [0x02, 0x01, 0xd0, 0x10];
        let fd = [0x4c, 0x01, 0xff, 0xff, 0x80];
        let au = [&[0, 0, 0, 1][..], &slice, &[0, 0, 0, 1], &fd].concat();
        assert_eq!(nal_units(&without_filler(au, true)), vec![&slice[..]]);
        // An H.265 picture's own units stay: 0x26 0x01 is an IDR (type 19),
        // which as H.264 would read as type 6, not filler, either way.
        let idr = [0x26, 0x01, 0xaf, 0x00];
        let au = [&[0, 0, 0, 1][..], &idr].concat();
        assert_eq!(without_filler(au.clone(), true), au);
    }

    use super::*;

    const SPS: [u8; 8] = [0x67, 0x64, 0x00, 0x1f, 0xac, 0xd9, 0x40, 0x50];
    const PPS: [u8; 4] = [0x68, 0xeb, 0xe3, 0xcb];

    fn annexb(nals: &[&[u8]]) -> Vec<u8> {
        nals.iter().flat_map(|n| [&[0u8, 0, 0, 1][..], n].concat()).collect()
    }

    fn temp(name: &str) -> PathBuf {
        std::env::temp_dir().join(format!("periscope-record-{}-{name}", std::process::id()))
    }

    /// The boxes at the top of a file, with their sizes.
    fn top_boxes(bytes: &[u8]) -> Vec<(String, u64)> {
        let mut out = Vec::new();
        let mut at = 0usize;
        while at + 8 <= bytes.len() {
            let size32 = u32::from_be_bytes(bytes[at..at + 4].try_into().unwrap()) as u64;
            let kind = String::from_utf8_lossy(&bytes[at + 4..at + 8]).into_owned();
            let size = if size32 == 1 { u64::from_be_bytes(bytes[at + 8..at + 16].try_into().unwrap()) } else { size32 };
            out.push((kind, size));
            at += size as usize;
        }
        out
    }

    #[test]
    fn start_codes_of_both_lengths_split_units() {
        let data = [0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 4, 5];
        let units = nal_units(&data);
        assert_eq!(units, vec![&[0x67, 1, 2][..], &[0x68, 3][..], &[0x65, 4, 5][..]]);
        assert!(nal_units(&[1, 2, 3]).is_empty());
    }

    #[test]
    fn emulation_prevention_is_taken_out() {
        assert_eq!(unescape(&[0x42, 0, 0, 3, 0, 0, 3, 1]), vec![0x42, 0, 0, 0, 0, 1]);
        assert_eq!(unescape(&[1, 3, 0, 3]), vec![1, 3, 0, 3]);
    }

    #[test]
    fn pictures_before_a_keyframe_are_left_out() {
        let path = temp("wait.mp4");
        let mut r = Recorder::create(&path).unwrap();
        r.push(&annexb(&[&[0x41, 9, 9]]), Codec::H264, 0, Some((640, 480)));
        assert!(r.waiting());
        // A keyframe without its parameter sets doesn't start it either.
        r.push(&annexb(&[&[0x65, 9, 9]]), Codec::H264, 10_000, Some((640, 480)));
        assert!(r.waiting());
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 20_000, Some((640, 480)));
        assert!(!r.waiting());
        r.push(&annexb(&[&[0x41, 4, 5]]), Codec::H264, 53_333, Some((640, 480)));
        // In another codec: left out.
        r.push(&annexb(&[&[0x02, 1]]), Codec::H265, 80_000, Some((640, 480)));
        let summary = r.finish().unwrap();
        assert_eq!(summary.frames, 2);
        let bytes = std::fs::read(&path).unwrap();
        let kinds: Vec<String> = top_boxes(&bytes).into_iter().map(|(k, _)| k).collect();
        assert_eq!(kinds, vec!["ftyp", "mdat", "moov"]);
        // Both pictures, length-prefixed: SPS, PPS and IDR, then the P.
        let (_, mdat) = top_boxes(&bytes)[1].clone();
        assert_eq!(mdat, 16 + (4 + 8) + (4 + 4) + (4 + 4) + (4 + 3));
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn finished_as_of_when_everyone_left() {
        let path = temp("left.mp4");
        let mut r = Recorder::create(&path).unwrap();
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 0, Some((640, 480)));
        r.push(&annexb(&[&[0x41, 4, 5]]), Codec::H264, 33_333, Some((640, 480)));
        let left = Instant::now();
        // Kept open a while for them to come back, then let go: the last
        // picture isn't held for that wait.
        std::thread::sleep(std::time::Duration::from_millis(300));
        let summary = r.finish_at(Some(left)).unwrap();
        assert_eq!(summary.frames, 2);
        assert!(summary.seconds < 0.15, "{} s: the wait was recorded", summary.seconds);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_new_size_ends_the_recording_without_a_frozen_tail() {
        let path = temp("cut.mp4");
        let mut r = Recorder::create(&path).unwrap();
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 0, Some((640, 480)));
        r.push(&annexb(&[&[0x41, 4, 5]]), Codec::H264, 33_333, Some((640, 480)));
        // Resized: the file ends here, even when the old size comes back.
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 6]]), Codec::H264, 66_666, Some((800, 600)));
        r.push(&annexb(&[&[0x41, 7]]), Codec::H264, 99_999, Some((640, 480)));
        std::thread::sleep(std::time::Duration::from_millis(150));
        let summary = r.finish().unwrap();
        assert_eq!(summary.frames, 2);
        assert!(summary.seconds < 0.1, "{} s: the last picture was held on", summary.seconds);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn nothing_recorded_removes_the_file() {
        let path = temp("empty.mp4");
        let r = Recorder::create(&path).unwrap();
        assert!(r.finish().is_err());
        assert!(!path.exists());
    }

    #[test]
    fn the_tap_finishes_once() {
        let path = temp("tap.mp4");
        let tap = RecordTap::new(Recorder::create(&path).unwrap());
        assert_eq!(tap, tap.clone());
        tap.push(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 5, Some((16, 16)), Instant::now());
        assert!(!tap.waiting());
        assert!(tap.finish().is_ok());
        assert!(tap.finish().is_err());
        // Pushes after it's finished go nowhere.
        tap.push(&annexb(&[&[0x41, 1]]), Codec::H264, 50, Some((16, 16)), Instant::now());
        let _ = std::fs::remove_file(&path);
    }

    /// A real stream from ffmpeg, split at its access unit delimiters as
    /// the agent's arrive, recorded and read back by ffprobe. Skipped where
    /// ffmpeg isn't installed.
    fn real_stream_round_trip(codec: Codec) {
        let (encoder, params, format, aud) = match codec {
            Codec::H264 => ("libx264", "-x264-params", "h264", 9u8),
            Codec::H265 => ("libx265", "-x265-params", "hevc", 35u8),
        };
        let raw = temp(&format!("src.{format}"));
        let made = std::process::Command::new("ffmpeg")
            .args(["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=30", "-frames:v", "45", "-pix_fmt", "yuv420p", "-c:v", encoder, "-g", "15", params])
            .arg(if codec == Codec::H264 { "aud=1" } else { "aud=1:log-level=error" })
            .args(["-f", format])
            .arg(&raw)
            .status();
        if !made.is_ok_and(|s| s.success()) {
            return;
        }
        let data = std::fs::read(&raw).unwrap();
        let _ = std::fs::remove_file(&raw);
        // Access units, each from its delimiter.
        let mut units: Vec<Vec<u8>> = Vec::new();
        for nal in nal_units(&data) {
            let is_aud = match codec {
                Codec::H264 => nal[0] & 0x1f == aud,
                Codec::H265 => (nal[0] >> 1) & 0x3f == aud,
            };
            if is_aud || units.is_empty() {
                units.push(Vec::new());
            }
            let unit = units.last_mut().unwrap();
            unit.extend_from_slice(&[0, 0, 0, 1]);
            unit.extend_from_slice(nal);
        }
        let path = temp(&format!("real-{format}.mp4"));
        let mut r = Recorder::create(&path).unwrap();
        for (i, unit) in units.iter().enumerate() {
            r.push(unit, codec, 1_000_000 + i as u64 * 33_333, Some((320, 240)));
        }
        assert_eq!(r.finish().unwrap().frames, 45);
        let out = std::process::Command::new("ffprobe")
            .args(["-v", "error", "-count_frames", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height,nb_read_frames", "-of", "csv=p=0"])
            .arg(&path)
            .output()
            .unwrap();
        assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
        assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), format!("{format},320,240,45"));
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_real_h264_stream_makes_a_playable_mp4() {
        real_stream_round_trip(Codec::H264);
    }

    #[test]
    fn a_real_h265_stream_makes_a_playable_mp4() {
        real_stream_round_trip(Codec::H265);
    }

    #[test]
    fn a_resizing_recording_goes_on_at_a_new_size_from_its_keyframe() {
        let path = temp("resize.mp4");
        let mut r = Recorder::create(&path).unwrap().resizing();
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 0, Some((640, 480)));
        r.push(&annexb(&[&[0x41, 4, 5]]), Codec::H264, 33_333, Some((640, 480)));
        // A picture at the new size before its keyframe: left out.
        r.push(&annexb(&[&[0x41, 6]]), Codec::H264, 50_000, Some((800, 600)));
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 7]]), Codec::H264, 66_666, Some((800, 600)));
        r.push(&annexb(&[&[0x41, 8]]), Codec::H264, 99_999, Some((800, 600)));
        assert!(!r.ended());
        // Another codec still ends it.
        r.push(&annexb(&[&[0x26, 1]]), Codec::H265, 120_000, Some((800, 600)));
        assert!(r.ended());
        let summary = r.finish().unwrap();
        assert_eq!(summary.frames, 4);
        assert_eq!((summary.width, summary.height), (640, 480));
        let bytes = std::fs::read(&path).unwrap();
        assert!(bytes.windows(4).any(|w| w == b"avc3"), "a resizing recording says avc3");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn after_pictures_are_skipped_it_goes_on_from_a_keyframe() {
        let path = temp("gap.mp4");
        let mut r = Recorder::create(&path).unwrap();
        // Nothing to skip before it's started.
        r.skipped();
        assert!(r.waiting());
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1]]), Codec::H264, 0, Some((64, 64)));
        r.skipped();
        assert!(r.waiting());
        r.push(&annexb(&[&[0x41, 2]]), Codec::H264, 33_333, Some((64, 64)));
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 3]]), Codec::H264, 66_666, Some((64, 64)));
        assert!(!r.waiting());
        r.push(&annexb(&[&[0x41, 4]]), Codec::H264, 99_999, Some((64, 64)));
        assert_eq!(r.finish().unwrap().frames, 3);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_recording_left_unfinished_is_made_whole_from_its_index() {
        let (path, index) = (temp("crash.mp4"), temp("crash.idx"));
        let mut r = Recorder::create(&path).unwrap().resizing().indexed(&index).unwrap();
        r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 0, Some((640, 480)));
        for i in 1..30u64 {
            r.push(&annexb(&[&[0x41, i as u8]]), Codec::H264, i * 33_333, Some((640, 480)));
        }
        r.push_sound(&[0xfc, 1, 2], 0, Instant::now());
        // The program ends here: what's buffered is written out (as the
        // periodic flush does), nothing is finished.
        if let Some(w) = r.writer.as_mut() {
            w.out.flush().unwrap();
            w.index.as_mut().unwrap().flush().unwrap();
        }
        std::mem::forget(r);
        // A torn last record and a half-written picture: left out.
        let mut f = std::fs::OpenOptions::new().append(true).open(&index).unwrap();
        f.write_all(&[b'V', 0, 0, 0]).unwrap();
        let summary = recover(&path, &index).unwrap();
        assert_eq!(summary.frames, 30);
        assert!(summary.sound);
        assert!((summary.seconds - 1.0).abs() < 0.01, "{}", summary.seconds);
        let bytes = std::fs::read(&path).unwrap();
        let kinds: Vec<String> = top_boxes(&bytes).into_iter().map(|(k, _)| k).collect();
        assert_eq!(kinds, vec!["ftyp", "mdat", "moov"]);
        // An index with nothing in it: nothing to make whole.
        std::fs::write(&index, b"").unwrap();
        assert!(recover(&path, &index).is_err());
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(&index);
    }

    #[test]
    fn a_spoiled_index_is_trusted_only_as_far_as_it_makes_sense() {
        let rec = |v: u8, size: u32, time: u64, offset: u64| -> Vec<u8> {
            let mut r = vec![v, 0];
            r.extend_from_slice(&size.to_be_bytes());
            r.extend_from_slice(&time.to_be_bytes());
            r.extend_from_slice(&offset.to_be_bytes());
            r
        };
        for (tag, bad) in [
            // Past the end of numbers (unchecked, it panicked or wrapped).
            ("overflow", rec(b'V', 9, 6000, u64::MAX - 4)),
            // Before the media data.
            ("before", rec(b'V', 4, 6000, 4)),
            // Back in time, and far past it.
            ("backwards", rec(b'V', 4, 1, 0)),
            ("far", rec(b'V', 4, 3000 + MOST_GAP + 1, 0)),
        ] {
            let (path, index) = (temp(&format!("spoiled-{tag}.mp4")), temp(&format!("spoiled-{tag}.idx")));
            let mut r = Recorder::create(&path).unwrap().resizing().indexed(&index).unwrap();
            r.push(&annexb(&[&SPS, &PPS, &[0x65, 1, 2, 3]]), Codec::H264, 0, Some((640, 480)));
            r.push(&annexb(&[&[0x41, 2]]), Codec::H264, 33_333, Some((640, 480)));
            if let Some(w) = r.writer.as_mut() {
                w.out.flush().unwrap();
                w.index.as_mut().unwrap().flush().unwrap();
            }
            std::mem::forget(r);
            // A record that points at a real place in the file, for those
            // that are wrong only in time.
            let mut bad = bad;
            if tag == "backwards" || tag == "far" {
                bad[14..22].copy_from_slice(&(ftyp().len() as u64 + 16).to_be_bytes());
            }
            let mut f = std::fs::OpenOptions::new().append(true).open(&index).unwrap();
            f.write_all(&bad).unwrap();
            f.write_all(&rec(b'V', 1, 9000, ftyp().len() as u64 + 16)).unwrap();
            drop(f);
            let summary = recover(&path, &index).unwrap();
            assert_eq!(summary.frames, 2, "{tag}: what came before the spoiled record, no more");
            assert!(summary.seconds < 1.0, "{tag}: {}", summary.seconds);
            let _ = std::fs::remove_file(&path);
            let _ = std::fs::remove_file(&index);
        }
    }

    /// Two real streams of different sizes, as an agent's encoder makes
    /// them when it starts again at a new size, in one resizing recording
    /// (and then made whole from its index instead): ffprobe reads every
    /// picture. Skipped where ffmpeg isn't installed.
    #[test]
    fn a_real_stream_that_changes_size_plays_through() {
        let mut units: Vec<(Vec<u8>, (u32, u32))> = Vec::new();
        for (w, h) in [(320u32, 240u32), (480, 270)] {
            let raw = temp(&format!("size-{w}.h264"));
            let made = std::process::Command::new("ffmpeg")
                .args(["-v", "error", "-y", "-f", "lavfi", "-i", &format!("testsrc=size={w}x{h}:rate=30"), "-frames:v", "30", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-g", "15", "-x264-params", "aud=1", "-f", "h264"])
                .arg(&raw)
                .status();
            if !made.is_ok_and(|s| s.success()) {
                return;
            }
            let data = std::fs::read(&raw).unwrap();
            let _ = std::fs::remove_file(&raw);
            for nal in nal_units(&data) {
                if nal[0] & 0x1f == 9 || units.is_empty() || units.last().unwrap().1 != (w, h) {
                    units.push((Vec::new(), (w, h)));
                }
                let unit = &mut units.last_mut().unwrap().0;
                unit.extend_from_slice(&[0, 0, 0, 1]);
                unit.extend_from_slice(nal);
            }
        }
        units.retain(|(u, _)| nal_units(u).iter().any(|n| !matches!(n[0] & 0x1f, 9)));
        for crash in [false, true] {
            let (path, index) = (temp(&format!("sizes-{crash}.mp4")), temp(&format!("sizes-{crash}.idx")));
            let mut r = Recorder::create(&path).unwrap().resizing().indexed(&index).unwrap();
            for (i, (unit, size)) in units.iter().enumerate() {
                r.push(unit, Codec::H264, i as u64 * 33_333, Some(*size));
            }
            let frames = if crash {
                if let Some(w) = r.writer.as_mut() {
                    w.out.flush().unwrap();
                    w.index.as_mut().unwrap().flush().unwrap();
                }
                std::mem::forget(r);
                recover(&path, &index).unwrap().frames
            } else {
                r.finish().unwrap().frames
            };
            assert_eq!(frames, 60);
            let out = std::process::Command::new("ffprobe")
                .args(["-v", "error", "-count_frames", "-select_streams", "v:0", "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0"])
                .arg(&path)
                .output()
                .unwrap();
            assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
            assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), "60");
            let _ = std::fs::remove_file(&path);
            let _ = std::fs::remove_file(&index);
        }
    }

    #[test]
    fn hvcc_takes_the_profile_from_the_sps() {
        // Header (2), VPS id/sub-layers (1), then the profile, tier and
        // level, with an emulation prevention byte among the zeros.
        let sps = [0x42, 0x01, 0x01, 0x01, 0x60, 0, 0, 0, 0x90, 0, 0, 3, 0, 0, 0, 0x5d, 0xa0];
        let c = hvcc(&[0x40, 0x01, 0x0c], &sps, &[0x44, 0x01, 0xc1]);
        assert_eq!(c[0], 1);
        assert_eq!(c[1], 0x01); // Main
        assert_eq!(&c[2..6], &[0x60, 0, 0, 0]);
        assert_eq!(c[12], 0x5d); // level 3.1
        assert_eq!(c[22], 3); // VPS, SPS, PPS
    }
}
