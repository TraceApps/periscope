//! The desktop's hardware decoder (the periscope-hwdec library) on real
//! streams. Skipped where there's no graphics card to decode on (CI);
//! PERISCOPE_EXPECT_HW=1 makes that a failure, for a computer that has one.

#![cfg(any(target_os = "linux", windows))]

use periscope_rdp::h264::AnyFramingDecoder;
use periscope_rdp::video_hw::{Codec, FfmpegDecoder, hevc_available};

/// The access units of an Annex B stream, split at each access unit
/// delimiter (H.264 type 9, H.265 type 35).
fn units(stream: &[u8], hevc: bool) -> Vec<&[u8]> {
    let mut starts = Vec::new();
    let mut i = 0;
    while i + 4 < stream.len() {
        if stream[i..i + 4] == [0, 0, 0, 1] {
            let kind = if hevc { (stream[i + 4] >> 1) & 0x3f } else { stream[i + 4] & 0x1f };
            if kind == if hevc { 35 } else { 9 } {
                starts.push(i);
            }
            i += 4;
        } else {
            i += 1;
        }
    }
    starts.iter().enumerate().map(|(n, &s)| &stream[s..*starts.get(n + 1).unwrap_or(&stream.len())]).collect()
}

fn have_hardware(codec: Codec) -> bool {
    match FfmpegDecoder::new(codec) {
        Ok(_) => true,
        Err(e) => {
            assert!(std::env::var("PERISCOPE_EXPECT_HW").is_err(), "expected a hardware decoder: {e}");
            eprintln!("skipped: {e}");
            false
        }
    }
}

// H.264: tried against OpenH264, then used, every picture shown.
#[test]
fn h264_moves_to_the_graphics_card() {
    if !have_hardware(Codec::H264) {
        return;
    }
    let stream = std::fs::read("tests/fixtures/stream_360p.h264").unwrap();
    let units = units(&stream, false);
    assert_eq!(units.len(), 60);
    let mut decoder = AnyFramingDecoder::for_stream(true).unwrap();
    for (n, unit) in units.iter().enumerate() {
        let (_, w, h) = decoder.decode_rgba(unit).unwrap_or_else(|| panic!("unit {n} made no picture"));
        assert_eq!((w, h), (640, 360));
    }
    assert!(decoder.on_hardware(), "still on OpenH264 after 60 pictures");
}

// H.265: every picture, on the card.
#[test]
fn h265_decodes_on_the_graphics_card() {
    if !have_hardware(Codec::H265) {
        return;
    }
    assert!(hevc_available());
    let stream = std::fs::read("tests/fixtures/stream_360p.h265").unwrap();
    let units = units(&stream, true);
    assert_eq!(units.len(), 60);
    let mut decoder = FfmpegDecoder::new(Codec::H265).unwrap();
    for (n, unit) in units.iter().enumerate() {
        let (rgba, w, h) = decoder.decode_rgba(unit).unwrap_or_else(|| panic!("unit {n} made no picture"));
        assert_eq!((w, h), (640, 360));
        assert_eq!(rgba.len(), 640 * 360 * 4);
    }
}

/// How two RGBA pictures differ: the largest shift of a color on average
/// (the same color math gives about none), the mean difference, and the
/// share of pixels a color of which is more than 32 apart (where the card
/// blends color between pixels at a sharp edge and memory doesn't).
fn apart(a: &[u8], b: &[u8]) -> (f64, f64, f64) {
    assert_eq!(a.len(), b.len());
    let mut shift = [0i64; 3];
    let mut sum = 0u64;
    let mut far = 0usize;
    for (pa, pb) in a.chunks_exact(4).zip(b.chunks_exact(4)) {
        let mut off = false;
        for c in 0..3 {
            let d = i64::from(pb[c]) - i64::from(pa[c]);
            shift[c] += d;
            sum += d.unsigned_abs();
            off |= d.abs() > 32;
        }
        far += usize::from(off);
    }
    let n = (a.len() / 4) as f64;
    let most = shift.iter().map(|s| (*s as f64 / n).abs()).fold(0.0, f64::max);
    (most, sum as f64 / (n * 3.0), far as f64 / n)
}

/// Kept on the card and turned to RGB there, each picture is what the app
/// shows from memory, give or take rounding, and it's shared as one plane.
fn on_card_matches_memory(codec: Codec, file: &str, hevc: bool) {
    use periscope_core::GpuPicture;
    if !have_hardware(codec) {
        return;
    }
    let stream = std::fs::read(file).unwrap();
    let units = units(&stream, hevc);
    let mut memory = FfmpegDecoder::new(codec).unwrap();
    let mut card = FfmpegDecoder::new(codec).unwrap();
    let mut worst = (0.0f64, 0.0f64, 0.0f64);
    for (n, unit) in units.iter().enumerate() {
        let (rgba, w, h) = memory.decode_rgba(unit).unwrap_or_else(|| panic!("unit {n} made no picture"));
        let picture = card.decode_on_card(unit, n as i64).unwrap().unwrap_or_else(|| panic!("unit {n} made no picture on the card"));
        assert_eq!((picture.width(), picture.height()), (w, h));
        let plane = picture.dma_buf().expect("a DMA-BUF");
        assert!(plane.fd >= 0 && plane.pitch >= w * 4, "{plane:?}");
        let pixels = picture.pixels().expect("its pixels");
        let (shift, mean, far) = apart(&rgba, &pixels);
        worst = (worst.0.max(shift), worst.1.max(mean), worst.2.max(far));
    }
    eprintln!("{file}: color shift {:.2}, mean difference {:.2}, edge pixels {:.1}%", worst.0, worst.1, worst.2 * 100.0);
    // H.264 from the agent carries no color tags: the card reads it as
    // video range, which is how the agent writes it (measured against its
    // own test pattern: nearer than memory, which reads it as full range).
    // So a little apart there; a swapped color or a wrong plane is far more.
    assert!(worst.0 < 4.0 && worst.1 < 12.0 && worst.2 < 0.06, "the card's RGB isn't the picture shown from memory: {worst:?}");
}

#[test]
fn h264_on_the_card_is_the_same_picture() {
    on_card_matches_memory(Codec::H264, "tests/fixtures/stream_360p.h264", false);
}

#[test]
fn h265_on_the_card_is_the_same_picture() {
    on_card_matches_memory(Codec::H265, "tests/fixtures/stream_360p.h265", true);
}
