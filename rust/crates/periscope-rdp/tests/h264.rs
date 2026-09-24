//! H.264 through the decoder the session uses.
//!
//! The fixture is one 64x48 frame of solid red, encoded by ffmpeg (libx264,
//! baseline profile, Annex B), so this checks a real encoder's output rather
//! than anything round-tripped through OpenH264 itself:
//!
//! ```text
//! ffmpeg -f lavfi -i "color=c=0xff0000:s=64x48" -frames:v 1 -c:v libx264 \
//!   -profile:v baseline -pix_fmt yuv420p -bsf:v h264_mp4toannexb -f h264 red-64x48.h264
//! ```

use ironrdp_egfx::decode::H264Decoder as _;
use periscope_rdp::h264::{AnyFramingDecoder, is_annex_b};

/// The length-prefixed (AVC) form, which some servers send instead of the
/// start codes a raw `.h264` file has.
fn annex_b_to_avc(stream: &[u8]) -> Vec<u8> {
    let mut starts = Vec::new();
    let mut i = 0;
    while i + 3 <= stream.len() {
        if stream[i..i + 3] == [0, 0, 1] {
            starts.push(i + 3);
            i += 3;
        } else {
            i += 1;
        }
    }
    let mut out = Vec::new();
    for (n, &start) in starts.iter().enumerate() {
        let mut end = starts.get(n + 1).map_or(stream.len(), |next| next - 3);
        // A four-byte start code leaves a zero on the previous unit.
        while end > start && stream[end - 1] == 0 {
            end -= 1;
        }
        let nal = &stream[start..end];
        out.extend_from_slice(&u32::try_from(nal.len()).unwrap().to_be_bytes());
        out.extend_from_slice(nal);
    }
    out
}

fn fixture() -> Vec<u8> {
    std::fs::read(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/red-64x48.h264"
    ))
    .unwrap()
}

fn assert_decodes_red(input: &[u8]) {
    let mut decoder = AnyFramingDecoder::new().expect("OpenH264 starts");
    let frame = decoder.decode(input).expect("decodes");
    assert_eq!((frame.width(), frame.height()), (64, 48));

    // YUV 4:2:0 is lossy; red comes back close to, not exactly, 255/0/0.
    let center = ((24 * 64 + 32) * 4) as usize;
    let px = &frame.data()[center..center + 4];
    assert!(
        px[0] > 200 && px[1] < 60 && px[2] < 60,
        "expected red in RGBA order, got {px:?}"
    );
}

#[test]
fn a_length_prefixed_frame_decodes_to_rgba_red() {
    let avc = annex_b_to_avc(&fixture());
    assert!(!is_annex_b(&avc));
    assert_decodes_red(&avc);
}

/// What krdp and other FreeRDP-based servers send: the encoder's start-code
/// output, untouched. IronRDP's decoder alone returns "no picture" for it,
/// which ended every such session with a PDU error before the first frame.
#[test]
fn a_start_code_frame_as_servers_send_it_decodes_too() {
    let stream = fixture();
    assert!(is_annex_b(&stream));
    assert_decodes_red(&stream);
}
