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

use ironrdp_egfx::decode::{H264Decoder as _, OpenH264Decoder};

/// RDP carries H.264 as length-prefixed NAL units (the AVC form), not the
/// start-code form a raw `.h264` file uses, so convert as a server would.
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

#[test]
fn a_real_h264_frame_decodes_to_rgba_red() {
    let stream = std::fs::read(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/red-64x48.h264"
    ))
    .unwrap();
    let mut decoder = OpenH264Decoder::new().expect("OpenH264 starts");
    let frame = decoder.decode(&annex_b_to_avc(&stream)).expect("decodes");
    assert_eq!((frame.width(), frame.height()), (64, 48));

    // YUV 4:2:0 is lossy; red comes back close to, not exactly, 255/0/0.
    let centre = ((24 * 64 + 32) * 4) as usize;
    let px = &frame.data()[centre..centre + 4];
    assert!(
        px[0] > 200 && px[1] < 60 && px[2] < 60,
        "expected red in RGBA order, got {px:?}"
    );
}
