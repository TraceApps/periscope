// Periscope: Hextile (RFC 6143 section 7.7.4). Older servers and small
// embedded ones (KVM switches, printers, Raspberry Pi's RealVNC in its
// compatibility mode) offer it when they have no ZRLE or Tight.
use crate::{PixelFormat, Rect, VncError, VncEvent};
use std::future::Future;
use tokio::io::{AsyncRead, AsyncReadExt};

use super::initialized_vec;

const RAW: u8 = 1;
const BACKGROUND_SPECIFIED: u8 = 2;
const FOREGROUND_SPECIFIED: u8 = 4;
const ANY_SUBRECTS: u8 = 8;
const SUBRECTS_COLORED: u8 = 16;

pub struct Decoder {}

impl Decoder {
    pub fn new() -> Self {
        Self {}
    }

    pub async fn decode<S, F, Fut>(
        &mut self,
        format: &PixelFormat,
        rect: &Rect,
        input: &mut S,
        output_func: &F,
    ) -> Result<(), VncError>
    where
        S: AsyncRead + Unpin,
        F: Fn(VncEvent) -> Fut,
        Fut: Future<Output = Result<(), VncError>>,
    {
        crate::limits::dimensions(rect.width, rect.height)?;
        format.validate()?;
        let bpp = usize::from(format.bits_per_pixel / 8);
        let (width, height) = (usize::from(rect.width), usize::from(rect.height));
        let mut pixels = initialized_vec(width * height * bpp);
        // Both colors carry over from one tile to the next until a tile
        // sets them again.
        let mut background = [0u8; 4];
        let mut foreground = [0u8; 4];

        for tile_y in (0..height).step_by(16) {
            let tile_height = (height - tile_y).min(16);
            for tile_x in (0..width).step_by(16) {
                let tile_width = (width - tile_x).min(16);
                let subencoding = input.read_u8().await?;

                if subencoding & RAW != 0 {
                    let mut row = [0u8; 16 * 4];
                    for y in 0..tile_height {
                        let row = &mut row[..tile_width * bpp];
                        input.read_exact(row).await?;
                        let start = ((tile_y + y) * width + tile_x) * bpp;
                        pixels[start..start + row.len()].copy_from_slice(row);
                    }
                    continue;
                }

                if subencoding & BACKGROUND_SPECIFIED != 0 {
                    input.read_exact(&mut background[..bpp]).await?;
                }
                fill(
                    &mut pixels,
                    width,
                    bpp,
                    (tile_x, tile_y, tile_width, tile_height),
                    &background[..bpp],
                );
                if subencoding & FOREGROUND_SPECIFIED != 0 {
                    input.read_exact(&mut foreground[..bpp]).await?;
                }
                if subencoding & ANY_SUBRECTS == 0 {
                    continue;
                }
                let count = input.read_u8().await?;
                for _ in 0..count {
                    let mut color = foreground;
                    if subencoding & SUBRECTS_COLORED != 0 {
                        input.read_exact(&mut color[..bpp]).await?;
                    }
                    let xy = input.read_u8().await?;
                    let wh = input.read_u8().await?;
                    let (x, y) = (usize::from(xy >> 4), usize::from(xy & 15));
                    let (w, h) = (usize::from(wh >> 4) + 1, usize::from(wh & 15) + 1);
                    // A server is untrusted input: a subrectangle may not
                    // reach outside its tile.
                    if x + w > tile_width || y + h > tile_height {
                        return Err(VncError::InvalidImageData);
                    }
                    fill(
                        &mut pixels,
                        width,
                        bpp,
                        (tile_x + x, tile_y + y, w, h),
                        &color[..bpp],
                    );
                }
            }
        }
        output_func(VncEvent::RawImage(*rect, pixels)).await?;
        Ok(())
    }
}

fn fill(
    pixels: &mut [u8],
    stride: usize,
    bpp: usize,
    (x, y, width, height): (usize, usize, usize, usize),
    color: &[u8],
) {
    for row in y..y + height {
        let start = (row * stride + x) * bpp;
        for pixel in pixels[start..start + width * bpp].chunks_exact_mut(bpp) {
            pixel.copy_from_slice(color);
        }
    }
}
