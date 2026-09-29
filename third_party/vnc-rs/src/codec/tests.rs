use super::*;
use crate::{PixelFormat, Rect, VncError, VncEvent};
use std::sync::Mutex;

#[tokio::test]
async fn tight_fill_copy_and_palette_modes_preserve_pixels() {
    let rect = Rect {
        x: 0,
        y: 0,
        width: 2,
        height: 1,
    };
    for (bytes, expected) in [
        (vec![0x80, 1, 2, 3], vec![1, 2, 3, 255, 1, 2, 3, 255]),
        (vec![0, 1, 2, 3, 4, 5, 6], vec![1, 2, 3, 255, 4, 5, 6, 255]),
        (
            vec![0x40, 1, 1, 1, 2, 3, 4, 5, 6, 0x40],
            vec![1, 2, 3, 255, 4, 5, 6, 255],
        ),
        (
            vec![0x40, 1, 2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0, 2],
            vec![1, 2, 3, 255, 7, 8, 9, 255],
        ),
    ] {
        let output = Mutex::new(Vec::new());
        TightDecoder::new()
            .decode(
                &PixelFormat::rgba(),
                &rect,
                &mut bytes.as_slice(),
                &|event| {
                    output.lock().unwrap().push(event);
                    async { Ok(()) }
                },
            )
            .await
            .unwrap();
        assert!(
            matches!(&output.into_inner().unwrap()[0], VncEvent::RawImage(_, pixels) if pixels == &expected)
        );
    }
}

#[tokio::test]
async fn tight_rejects_invalid_palette_indexes_and_unsupported_formats() {
    let rect = Rect {
        x: 0,
        y: 0,
        width: 2,
        height: 1,
    };
    for bytes in [
        vec![0x40, 1, 0], // a single color must use Fill
        vec![0x40, 1, 2, 1, 2, 3, 4, 5, 6, 7, 8, 9, 3, 0],
    ] {
        let result = TightDecoder::new()
            .decode(
                &PixelFormat::rgba(),
                &rect,
                &mut bytes.as_slice(),
                &|_| async { Ok(()) },
            )
            .await;
        assert!(matches!(result, Err(VncError::InvalidImageData)));
    }
    let mut format = PixelFormat::rgba();
    format.true_color_flag = 0;
    format.red_shift = 255; // ignored for indexed color, must never be shifted
    let result = TightDecoder::new()
        .decode(&format, &rect, &mut &[][..], &|_| async { Ok(()) })
        .await;
    assert!(matches!(result, Err(VncError::WrongPixelFormat)));
}

#[tokio::test]
async fn cursor_preserves_alpha_mask_and_accepts_empty_shapes() {
    for (width, bytes, expected) in [
        (1, vec![1, 2, 3, 0, 0x80], vec![1, 2, 3, 255]),
        (1, vec![1, 2, 3, 255, 0], vec![1, 2, 3, 0]),
        (0, vec![], vec![]),
    ] {
        let output = Mutex::new(Vec::new());
        CursorDecoder::new()
            .decode(
                &PixelFormat::rgba(),
                &Rect {
                    x: 0,
                    y: 0,
                    width,
                    height: 1,
                },
                &mut bytes.as_slice(),
                &|event| {
                    output.lock().unwrap().push(event);
                    async { Ok(()) }
                },
            )
            .await
            .unwrap();
        assert!(
            matches!(&output.into_inner().unwrap()[0], VncEvent::SetCursor(_, pixels) if pixels == &expected)
        );
    }
}

#[tokio::test]
async fn tight_rejects_component_widths_its_filters_cannot_decode() {
    let mut format = PixelFormat::rgba();
    format.red_max = 65535;
    format.red_shift = 0;
    format.green_max = 127;
    format.green_shift = 16;
    format.blue_max = 1;
    format.blue_shift = 23;
    assert!(format.validate().is_ok());
    let result = TightDecoder::new()
        .decode(
            &format,
            &Rect {
                x: 0,
                y: 0,
                width: 1,
                height: 1,
            },
            &mut &[0x40, 2, 255, 255, 255][..],
            &|_| async { Ok(()) },
        )
        .await;
    assert!(matches!(result, Err(VncError::WrongPixelFormat)));
}

async fn decode_one(
    decode: impl AsyncFnOnce(&mut &[u8], &Mutex<Vec<VncEvent>>) -> Result<(), VncError>,
    bytes: &[u8],
) -> Result<Vec<u8>, VncError> {
    let output = Mutex::new(Vec::new());
    decode(&mut &bytes[..], &output).await?;
    match output.into_inner().unwrap().pop() {
        Some(VncEvent::RawImage(_, pixels)) => Ok(pixels),
        other => panic!("expected one image, got {other:?}"),
    }
}

async fn hextile(rect: Rect, bytes: &[u8]) -> Result<Vec<u8>, VncError> {
    decode_one(
        async |input, output| {
            HextileDecoder::new()
                .decode(&PixelFormat::rgba(), &rect, input, &|event| {
                    output.lock().unwrap().push(event);
                    async { Ok(()) }
                })
                .await
        },
        bytes,
    )
    .await
}

#[tokio::test]
async fn hextile_background_subrects_and_raw_tiles() {
    // 3x2, one tile: gray background, a red 2x1 subrect at (1,1) in the
    // foreground color.
    let rect = Rect {
        x: 0,
        y: 0,
        width: 3,
        height: 2,
    };
    let bytes = [
        2 | 4 | 8, // background, foreground, subrects
        9, 9, 9, 0, // background
        255, 0, 0, 0, // foreground
        1,    // one subrect
        0x11, // x 1, y 1
        0x10, // 2 wide, 1 high
    ];
    let gray = [9, 9, 9, 0];
    let red = [255, 0, 0, 0];
    let expected: Vec<u8> = [gray, gray, gray, gray, red, red].concat();
    assert_eq!(hextile(rect, &bytes).await.unwrap(), expected);

    // Two tiles across (17 wide): a raw tile, then one that keeps the
    // background the first tile never set, so it's zero.
    let rect = Rect {
        x: 0,
        y: 0,
        width: 17,
        height: 1,
    };
    let mut bytes = vec![1];
    bytes.extend((0..16u8).flat_map(|i| [i, i, i, 0]));
    bytes.push(0);
    let mut expected: Vec<u8> = (0..16u8).flat_map(|i| [i, i, i, 0]).collect();
    expected.extend([0, 0, 0, 0]);
    assert_eq!(hextile(rect, &bytes).await.unwrap(), expected);
}

#[tokio::test]
async fn hextile_rejects_a_subrect_outside_its_tile() {
    let rect = Rect {
        x: 0,
        y: 0,
        width: 2,
        height: 2,
    };
    let bytes = [8, 1, 0x11, 0x11]; // 2x2 at (1,1) in a 2x2 tile
    assert!(hextile(rect, &bytes).await.is_err());
}

#[tokio::test]
async fn zlib_decodes_across_updates_on_one_stream() {
    use std::io::Write;
    let rect = Rect {
        x: 0,
        y: 0,
        width: 2,
        height: 1,
    };
    // The server keeps one compressor for the connection and sync-flushes
    // after each rectangle.
    let mut compressor = flate2::write::ZlibEncoder::new(Vec::new(), flate2::Compression::fast());
    let mut decoder = ZlibDecoder::new();
    for frame in [[1u8, 2, 3, 0, 4, 5, 6, 0], [7, 8, 9, 0, 1, 1, 1, 0]] {
        compressor.write_all(&frame).unwrap();
        compressor.flush().unwrap();
        let chunk = std::mem::take(compressor.get_mut());
        let mut bytes = (chunk.len() as u32).to_be_bytes().to_vec();
        bytes.extend(chunk);
        let output = Mutex::new(Vec::new());
        decoder
            .decode(&PixelFormat::rgba(), &rect, &mut bytes.as_slice(), &|event| {
                output.lock().unwrap().push(event);
                async { Ok(()) }
            })
            .await
            .unwrap();
        assert!(
            matches!(&output.into_inner().unwrap()[0], VncEvent::RawImage(_, pixels) if pixels == &frame)
        );
    }
}

#[tokio::test]
async fn a_cursor_with_alpha_comes_out_straight() {
    let rect = Rect {
        x: 1,
        y: 1,
        width: 2,
        height: 1,
    };
    // Raw; half-transparent red premultiplied to 128, then opaque blue.
    let bytes = [0, 0, 0, 0, 128, 0, 0, 128, 0, 0, 255, 255];
    let output = Mutex::new(Vec::new());
    decode_cursor_with_alpha(&rect, &mut bytes.as_slice(), &|event| {
        output.lock().unwrap().push(event);
        async { Ok(()) }
    })
    .await
    .unwrap();
    assert!(
        matches!(&output.into_inner().unwrap()[0], VncEvent::SetCursor(_, rgba) if rgba == &[255, 0, 0, 128, 0, 0, 255, 255])
    );
}
