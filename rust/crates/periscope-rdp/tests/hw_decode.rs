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
