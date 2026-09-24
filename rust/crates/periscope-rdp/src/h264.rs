//! H.264 in whichever framing the server sends.
//!
//! IronRDP's decoder expects each NAL unit behind a four-byte length (the
//! AVC form) and converts that to start codes for OpenH264. FreeRDP-based
//! servers, krdp among them, send the start-code form (Annex B) as their
//! encoder produced it. Read as lengths, `00 00 00 01` is a one-byte unit
//! followed by garbage, the frame decodes to nothing, and the session ends
//! with a PDU error before the first picture. This accepts both.

use ironrdp_egfx::decode::{DecodedFrame, DecoderResult, H264Decoder, OpenH264Decoder};
use ironrdp_egfx::pdu::annex_b_to_avc;

pub struct AnyFramingDecoder(OpenH264Decoder);

impl AnyFramingDecoder {
    pub fn new() -> DecoderResult<Self> {
        OpenH264Decoder::new().map(Self)
    }
}

/// Starts with a start code. A length-prefixed stream beginning the same
/// way would describe a one-byte NAL unit, which no encoder produces.
pub fn is_annex_b(data: &[u8]) -> bool {
    data.starts_with(&[0, 0, 0, 1]) || data.starts_with(&[0, 0, 1])
}

impl H264Decoder for AnyFramingDecoder {
    fn decode(&mut self, data: &[u8]) -> DecoderResult<DecodedFrame> {
        if is_annex_b(data) {
            self.0.decode(&annex_b_to_avc(data))
        } else {
            self.0.decode(data)
        }
    }

    fn reset(&mut self) {
        self.0.reset();
    }
}
