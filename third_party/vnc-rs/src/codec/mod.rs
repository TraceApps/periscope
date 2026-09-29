mod cursor;
mod hextile;
mod raw;
mod tight;
mod trle;
mod zlib;
mod zlib_raw;
mod zrle;
pub(crate) use cursor::{decode_with_alpha as decode_cursor_with_alpha, Decoder as CursorDecoder};
pub(crate) use hextile::Decoder as HextileDecoder;
pub(crate) use raw::Decoder as RawDecoder;
pub(crate) use tight::Decoder as TightDecoder;
pub(crate) use trle::Decoder as TrleDecoder;
pub(crate) use zlib_raw::Decoder as ZlibDecoder;
pub(crate) use zrle::Decoder as ZrleDecoder;

fn initialized_vec(len: usize) -> Vec<u8> {
    vec![0; len]
}

#[cfg(test)]
mod tests;
