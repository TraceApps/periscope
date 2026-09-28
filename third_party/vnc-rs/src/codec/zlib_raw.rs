// Periscope: the Zlib encoding (6), raw pixels through one zlib stream that
// lasts the whole connection. What servers without ZRLE or Tight offer for
// a slow link.
use crate::{PixelFormat, Rect, VncError, VncEvent};
use std::future::Future;
use std::io::Read;
use tokio::io::{AsyncRead, AsyncReadExt};

use super::{initialized_vec, zlib::ZlibReader};

pub struct Decoder {
    decompressor: Option<flate2::Decompress>,
}

impl Decoder {
    pub fn new() -> Self {
        Self {
            decompressor: Some(flate2::Decompress::new(true)),
        }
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
        let length = input.read_u32().await? as usize;
        if length > crate::limits::MAX_COMPRESSED {
            return Err(VncError::InvalidImageData);
        }
        let mut compressed = initialized_vec(length);
        input.read_exact(&mut compressed).await?;

        let bpp = usize::from(format.bits_per_pixel / 8);
        let mut pixels =
            initialized_vec(usize::from(rect.width) * usize::from(rect.height) * bpp);
        let mut reader = ZlibReader::new(
            self.decompressor
                .take()
                .ok_or(VncError::InvalidImageData)?,
            &compressed,
        );
        reader.read_exact(&mut pixels)?;
        self.decompressor = Some(reader.into_inner()?);
        output_func(VncEvent::RawImage(*rect, pixels)).await?;
        Ok(())
    }
}
