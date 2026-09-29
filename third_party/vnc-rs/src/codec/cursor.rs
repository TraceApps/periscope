use crate::{PixelFormat, Rect, VncError, VncEvent};
use std::future::Future;
use tokio::io::{AsyncRead, AsyncReadExt};

use super::initialized_vec;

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
        format.validate()?;
        if rect.width != 0 && rect.height != 0 {
            crate::limits::dimensions(rect.width, rect.height)?;
        }
        if rect.width == 0 || rect.height == 0 {
            return output_func(VncEvent::SetCursor(*rect, Vec::new())).await;
        }
        if format.bits_per_pixel != 32 || format.true_color_flag == 0 {
            return Err(VncError::WrongPixelFormat);
        }
        let _hotx = rect.x;
        let _hoty = rect.y;
        let w = rect.width;
        let h = rect.height;

        let pixels_length = w as usize * h as usize * format.bits_per_pixel as usize / 8;
        let mask_length = (w as usize).div_ceil(8) * h as usize;

        let _bytes = pixels_length + mask_length;

        let mut pixels = initialized_vec(pixels_length);
        input.read_exact(&mut pixels).await?;
        let mut mask = initialized_vec(mask_length);
        input.read_exact(&mut mask).await?;
        let mut image = initialized_vec(pixels_length);
        let mut pix_idx = 0;

        let pixel_mask = ((format.red_max as u32) << format.red_shift)
            | ((format.green_max as u32) << format.green_shift)
            | ((format.blue_max as u32) << format.blue_shift);

        let mut alpha_idx = match pixel_mask {
            0xff_ff_ff_00 => 3,
            0xff_ff_00_ff => 2,
            0xff_00_ff_ff => 1,
            0x00_ff_ff_ff => 0,
            _ => return Err(VncError::WrongPixelFormat),
        };
        if format.big_endian_flag == 0 {
            alpha_idx = 3 - alpha_idx;
        }
        for y in 0..h as usize {
            for x in 0..w as usize {
                let mask_idx = y * (w as usize).div_ceil(8) + (x / 8);
                let alpha = if (mask[mask_idx] << (x % 8)) & 0x80 > 0 {
                    255
                } else {
                    0
                };
                image[pix_idx] = pixels[pix_idx];
                image[pix_idx + 1] = pixels[pix_idx + 1];
                image[pix_idx + 2] = pixels[pix_idx + 2];
                image[pix_idx + 3] = pixels[pix_idx + 3];

                // use alpha from the bitmask to cover it.
                image[pix_idx + alpha_idx] = alpha;
                pix_idx += 4;
            }
        }

        output_func(VncEvent::SetCursor(*rect, image)).await?;

        Ok(())
    }
}

/// Periscope: a pointer shape with real transparency (Cursor With Alpha,
/// -314): the pixel data's own encoding, then red, green, blue and alpha
/// bytes with the colors premultiplied. Sent here as straight alpha, as the
/// plain cursor's shape is. TigerVNC's server always sends it Raw, the only
/// encoding taken.
pub async fn decode_with_alpha<S, F, Fut>(
    rect: &Rect,
    input: &mut S,
    output_func: &F,
) -> Result<(), VncError>
where
    S: AsyncRead + Unpin,
    F: Fn(VncEvent) -> Fut,
    Fut: Future<Output = Result<(), VncError>>,
{
    let encoding = input.read_i32().await?;
    if rect.width == 0 || rect.height == 0 {
        return output_func(VncEvent::SetCursor(*rect, Vec::new())).await;
    }
    crate::limits::dimensions(rect.width, rect.height)?;
    if encoding != 0 {
        return Err(VncError::General(format!(
            "a pointer with transparency in encoding {encoding}"
        )));
    }
    let mut pixels = initialized_vec(usize::from(rect.width) * usize::from(rect.height) * 4);
    input.read_exact(&mut pixels).await?;
    for pixel in pixels.chunks_exact_mut(4) {
        let alpha = u32::from(pixel[3].max(1));
        for channel in &mut pixel[..3] {
            *channel = (u32::from(*channel) * 255 / alpha).min(255) as u8;
        }
    }
    output_func(VncEvent::SetCursor(*rect, pixels)).await
}
