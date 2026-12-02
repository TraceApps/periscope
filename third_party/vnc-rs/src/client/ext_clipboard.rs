//! Periscope: the Extended Clipboard pseudo-encoding (0xC0A1E5CE), which
//! carries UTF-8 text (and other formats) where plain cut text is Latin-1.
//! TigerVNC and libvncserver (so KRFB, x11vnc) have it.
//!
//! Cut text with a negative length is one of these messages: 4 bytes of
//! flags (formats in the low 16 bits, one action in the top 8), then that
//! action's payload. Provide's payload is zlib-compressed, one fresh stream
//! per message: for each format, a 4-byte size and the data.

use std::io::{Read, Write};

use crate::VncError;

/// Formats.
pub const TEXT: u32 = 1 << 0;
pub const RTF: u32 = 1 << 1;
pub const HTML: u32 = 1 << 2;
pub const DIB: u32 = 1 << 3;
pub const FILES: u32 = 1 << 4;
const FORMATS: u32 = 0xFFFF;

/// Actions.
pub const CAPS: u32 = 1 << 24;
pub const REQUEST: u32 = 1 << 25;
pub const PEEK: u32 = 1 << 26;
pub const NOTIFY: u32 = 1 << 27;
pub const PROVIDE: u32 = 1 << 28;

/// The most any one format may decompress to, so a server can't make the
/// client allocate without bound.
const MAX_FORMAT: usize = 16 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExtendedClipboard {
    /// What the sender can do (actions, without Caps' own bit) and take
    /// (formats), with the most it accepts of each format, in format order.
    Caps { flags: u32, sizes: Vec<u32> },
    /// Send these formats' data.
    Request(u32),
    /// Say what's on your clipboard (answered with Notify).
    Peek,
    /// These formats are on the clipboard now; 0 when it's empty.
    Notify(u32),
    /// The data, by format.
    Provide(Vec<(u32, Vec<u8>)>),
}

impl ExtendedClipboard {
    pub(crate) fn parse(message: &[u8]) -> Result<Self, VncError> {
        if message.len() < 4 {
            return Err(VncError::InvalidImageData);
        }
        let flags = u32::from_be_bytes([message[0], message[1], message[2], message[3]]);
        let payload = &message[4..];
        let formats = flags & FORMATS;
        // Caps carries every action the sender supports alongside its own
        // bit; any other message has exactly one.
        if flags & CAPS != 0 {
            let sizes = payload
                .chunks_exact(4)
                .take(formats.count_ones() as usize)
                .map(|b| u32::from_be_bytes([b[0], b[1], b[2], b[3]]))
                .collect();
            return Ok(ExtendedClipboard::Caps {
                flags: flags & !CAPS,
                sizes,
            });
        }
        Ok(match flags & !FORMATS {
            REQUEST => ExtendedClipboard::Request(formats),
            PEEK => ExtendedClipboard::Peek,
            NOTIFY => ExtendedClipboard::Notify(formats),
            PROVIDE => ExtendedClipboard::Provide(unpack(formats, payload)?),
            // No action, or more than one: not a message this defines.
            _ => return Err(VncError::InvalidImageData),
        })
    }

    pub(crate) fn encode(&self) -> Result<Vec<u8>, VncError> {
        let (flags, payload) = match self {
            ExtendedClipboard::Caps { flags, sizes } => (
                *flags | CAPS,
                sizes.iter().flat_map(|s| s.to_be_bytes()).collect(),
            ),
            ExtendedClipboard::Request(formats) => (formats | REQUEST, Vec::new()),
            ExtendedClipboard::Peek => (PEEK, Vec::new()),
            ExtendedClipboard::Notify(formats) => (formats | NOTIFY, Vec::new()),
            ExtendedClipboard::Provide(items) => {
                let formats = items.iter().fold(0, |f, (format, _)| f | format);
                (formats | PROVIDE, pack(items)?)
            }
        };
        let mut message = flags.to_be_bytes().to_vec();
        message.extend(payload);
        Ok(message)
    }
}

fn unpack(formats: u32, compressed: &[u8]) -> Result<Vec<(u32, Vec<u8>)>, VncError> {
    let mut reader = flate2::read::ZlibDecoder::new(compressed);
    let mut items = Vec::new();
    for bit in 0..16 {
        let format = 1u32 << bit;
        if formats & format == 0 {
            continue;
        }
        let mut size = [0u8; 4];
        reader.read_exact(&mut size)?;
        let size = u32::from_be_bytes(size) as usize;
        if size > MAX_FORMAT {
            return Err(VncError::General("clipboard data too large".to_owned()));
        }
        let mut data = vec![0u8; size];
        reader.read_exact(&mut data)?;
        items.push((format, data));
    }
    Ok(items)
}

fn pack(items: &[(u32, Vec<u8>)]) -> Result<Vec<u8>, VncError> {
    let mut sorted: Vec<_> = items.iter().collect();
    sorted.sort_by_key(|(format, _)| *format);
    let mut writer = flate2::write::ZlibEncoder::new(Vec::new(), flate2::Compression::default());
    for (_, data) in sorted {
        writer.write_all(&(data.len() as u32).to_be_bytes())?;
        writer.write_all(data)?;
    }
    // Periscope: flushed, not finished, as TigerVNC writes it. libvncserver
    // up to 0.9.14 (x11vnc, KRFB) reads the data with an inflate that must
    // not reach the stream's end, and hangs up on a client whose stream
    // ends there ("zlib inflation error"): copying anything to such a
    // computer ended the session.
    writer.flush()?;
    Ok(writer.get_ref().clone())
}

/// Clipboard text as the extension carries it: UTF-8 with CRLF line ends
/// and a closing NUL.
pub fn text_to_wire(text: &str) -> Vec<u8> {
    let mut wire = text.replace("\r\n", "\n").replace('\n', "\r\n").into_bytes();
    wire.push(0);
    wire
}

/// And back: up to the first NUL, with LF line ends.
pub fn text_from_wire(wire: &[u8]) -> String {
    let end = wire.iter().position(|&b| b == 0).unwrap_or(wire.len());
    String::from_utf8_lossy(&wire[..end]).replace("\r\n", "\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_message_round_trips() {
        for message in [
            ExtendedClipboard::Caps {
                flags: TEXT | HTML | REQUEST | NOTIFY | PROVIDE,
                sizes: vec![1_000_000, 2_000],
            },
            ExtendedClipboard::Request(TEXT),
            ExtendedClipboard::Peek,
            ExtendedClipboard::Notify(TEXT | RTF),
            ExtendedClipboard::Notify(0),
            ExtendedClipboard::Provide(vec![
                (TEXT, text_to_wire("caf\u{e9} \u{2713}\nline two")),
                (HTML, b"<b>x</b>".to_vec()),
            ]),
        ] {
            let wire = message.encode().unwrap();
            assert_eq!(ExtendedClipboard::parse(&wire).unwrap(), message);
        }
    }

    #[test]
    fn text_is_crlf_and_nul_terminated_on_the_wire() {
        let wire = text_to_wire("a\nb\r\nc");
        assert_eq!(wire, b"a\r\nb\r\nc\0");
        assert_eq!(text_from_wire(&wire), "a\nb\nc");
        assert_eq!(text_from_wire("\u{e9}\u{2713}".as_bytes()), "\u{e9}\u{2713}");
    }

    /// libvncserver 0.9.14's reader (rfbProcessExtendedServerCutTextData):
    /// the size, then the data, each with an inflate that has to say there
    /// is more to come (Z_OK), never that the stream ended.
    #[test]
    fn provided_text_is_read_by_an_old_libvncserver() {
        let wire = text_to_wire("pasted-from-here");
        let message = ExtendedClipboard::Provide(vec![(TEXT, wire.clone())]).encode().unwrap();
        let mut z = flate2::Decompress::new(true);
        let mut size = [0u8; 4];
        let status = z.decompress(&message[4..], &mut size, flate2::FlushDecompress::None).unwrap();
        assert_eq!(status, flate2::Status::Ok);
        assert_eq!(u32::from_be_bytes(size) as usize, wire.len());
        let mut data = vec![0u8; wire.len()];
        let fed = z.total_in() as usize;
        let status = z.decompress(&message[4 + fed..], &mut data, flate2::FlushDecompress::None).unwrap();
        assert_eq!(status, flate2::Status::Ok, "the stream must not end with the data");
        assert_eq!(data, wire);
        // And by this client's own reader.
        assert_eq!(ExtendedClipboard::parse(&message).unwrap(), ExtendedClipboard::Provide(vec![(TEXT, wire)]));
    }

    #[test]
    fn a_huge_claimed_size_is_refused() {
        let mut writer = flate2::write::ZlibEncoder::new(Vec::new(), flate2::Compression::fast());
        writer.write_all(&u32::MAX.to_be_bytes()).unwrap();
        let mut message = (TEXT | PROVIDE).to_be_bytes().to_vec();
        message.extend(writer.finish().unwrap());
        assert!(ExtendedClipboard::parse(&message).is_err());
    }
}
