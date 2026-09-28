use crate::{Rect, VncError};
use tokio::io::{AsyncRead, AsyncReadExt};

// Periscope: room for an 8K desktop (7680x4320), which also covers a 5K or
// 6K Mac and two 4K monitors side by side (7680x2160). Was 3840x2160, which
// refused all of those.
pub(crate) const MAX_PIXELS: usize = 7680 * 4320;
pub(crate) const MAX_DIMENSION: u16 = 16384;
pub(crate) const MAX_COMPRESSED: usize = 64 * 1024 * 1024;
pub(crate) const MAX_TEXT: usize = 1024 * 1024;
pub(crate) const MAX_NAME: usize = 4096;

pub(crate) fn dimensions(width: u16, height: u16) -> Result<(), VncError> {
    if width == 0
        || height == 0
        || width > MAX_DIMENSION
        || height > MAX_DIMENSION
        || usize::from(width) * usize::from(height) > MAX_PIXELS
    {
        return Err(VncError::InvalidImageData);
    }
    Ok(())
}

pub(crate) fn rectangle(rect: &Rect, screen: (u16, u16)) -> Result<(), VncError> {
    dimensions(rect.width, rect.height)?;
    if u32::from(rect.x) + u32::from(rect.width) > u32::from(screen.0)
        || u32::from(rect.y) + u32::from(rect.height) > u32::from(screen.1)
    {
        return Err(VncError::InvalidImageData);
    }
    Ok(())
}

pub(crate) async fn string<S: AsyncRead + Unpin>(
    reader: &mut S,
    limit: usize,
) -> Result<String, VncError> {
    let length = reader.read_u32().await? as usize;
    if length > limit {
        return Err(VncError::General("VNC string exceeds size limit".into()));
    }
    let mut bytes = vec![0; length];
    reader.read_exact(&mut bytes).await?;
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

/// Periscope: cut text, which RFC 6143 says is Latin-1. Some servers send
/// UTF-8 anyway (they predate the extended clipboard), so text that is valid
/// UTF-8 with characters beyond ASCII is taken as that; Latin-1 prose almost
/// never is.
pub(crate) async fn cut_text<S: AsyncRead + Unpin>(reader: &mut S) -> Result<String, VncError> {
    let length = reader.read_u32().await? as usize;
    if length > MAX_TEXT {
        return Err(VncError::General("VNC string exceeds size limit".into()));
    }
    let mut bytes = vec![0; length];
    reader.read_exact(&mut bytes).await?;
    Ok(decode_cut_text(bytes))
}

pub(crate) fn decode_cut_text(bytes: Vec<u8>) -> String {
    match String::from_utf8(bytes) {
        Ok(text) => text,
        Err(e) => e.into_bytes().into_iter().map(char::from).collect(),
    }
}

/// Periscope: text for the server's clipboard, in Latin-1. A character
/// outside it has no byte to go as, so it goes as "?".
pub(crate) fn encode_cut_text(text: &str) -> Vec<u8> {
    text.chars()
        .map(|c| u8::try_from(u32::from(c)).unwrap_or(b'?'))
        .collect()
}

#[cfg(test)]
mod cut_text_tests {
    use super::*;

    #[test]
    fn latin1_both_ways_and_utf8_from_servers_that_send_it() {
        assert_eq!(decode_cut_text(vec![b'c', 0xE9]), "c\u{e9}");
        assert_eq!(decode_cut_text("caf\u{e9} \u{2713}".as_bytes().to_vec()), "caf\u{e9} \u{2713}");
        assert_eq!(encode_cut_text("caf\u{e9} \u{2713}"), b"caf\xe9 ?");
        assert_eq!(encode_cut_text("plain"), b"plain");
    }
}
