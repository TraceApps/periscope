//! Who's at each end of a link.
//!
//! Every agent and every viewer keeps a certificate of its own, made once
//! and kept, and is known by its fingerprint. The connection's encryption
//! (DTLS) proves each side holds the certificate its offer or answer names,
//! so a fingerprint the agent has on its list is that device, and the
//! agent's fingerprint as the app remembers it is that computer: no
//! passwords go anywhere to establish either.
//!
//! Pairing checks both at once with a short code worked out from the two
//! fingerprints, shown on the computer and on the device: they match only
//! when nothing sits between the two, as Bluetooth pairing does it.

use anyhow::{Context, Result};
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use sha2::{Digest, Sha256};
use str0m::crypto::dtls::DtlsCert;

/// A device's own certificate and key.
#[derive(Clone)]
pub struct Identity(pub DtlsCert);

const HEADER: &str = "periscope-identity 1";

impl Identity {
    pub fn generate() -> Result<Self> {
        str0m::crypto::from_feature_flags()
            .dtls_provider
            .generate_certificate()
            .map(Self)
            .context("couldn't make a certificate")
    }

    /// As text, for keeping (it holds the private key: keep it secret).
    pub fn to_text(&self) -> String {
        format!(
            "{HEADER}\n{}\n{}\n",
            STANDARD.encode(&self.0.certificate),
            STANDARD.encode(&self.0.private_key)
        )
    }

    pub fn from_text(text: &str) -> Option<Self> {
        let mut lines = text.lines().map(str::trim);
        if lines.next()? != HEADER {
            return None;
        }
        let certificate = STANDARD.decode(lines.next()?).ok()?;
        let private_key = STANDARD.decode(lines.next()?).ok()?;
        Some(Self(DtlsCert {
            certificate,
            private_key,
        }))
    }

    pub fn fingerprint(&self) -> String {
        fingerprint_of(&self.0.certificate)
    }
}

/// A certificate's SHA-256 fingerprint as SDP writes it: upper-case hex
/// pairs joined by colons.
pub fn fingerprint_of(der: &[u8]) -> String {
    let digest = Sha256::digest(der);
    let hex: Vec<String> = digest.iter().map(|b| format!("{b:02X}")).collect();
    hex.join(":")
}

/// The SHA-256 fingerprint an offer or answer names.
pub fn sdp_fingerprint(sdp: &str) -> Option<String> {
    sdp.lines().find_map(|l| {
        let rest = l.trim().strip_prefix("a=fingerprint:")?;
        let (hash, value) = rest.split_once(' ')?;
        hash.eq_ignore_ascii_case("sha-256")
            .then(|| value.trim().to_ascii_uppercase())
    })
}

/// This connection, as both ends know it: the ICE ufrags of the offer and
/// the answer, random for each connection.
pub fn session_of(offer: &str, answer: &str) -> String {
    let ufrag = |sdp: &str| {
        sdp.lines()
            .find_map(|l| l.trim().strip_prefix("a=ice-ufrag:").map(str::to_owned))
            .unwrap_or_default()
    };
    format!("{}|{}", ufrag(offer), ufrag(answer))
}

/// The code both ends show while one is let in: six digits from the
/// agent's and the viewer's fingerprints together, and this connection's
/// [session] (see [session_of]), so it's new each time and a glance at it
/// means something. Someone in between would have put their own
/// certificate in place of one of them, and the codes differ.
pub fn pairing_code(agent: &str, viewer: &str, session: &str) -> String {
    let digest = Sha256::digest(format!("periscope-pair|{agent}|{viewer}|{session}").as_bytes());
    let n = u32::from_be_bytes([digest[0], digest[1], digest[2], digest[3]]) % 1_000_000;
    format!("{:03} {:03}", n / 1000, n % 1000)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_identity_survives_being_kept() {
        let id = Identity::generate().unwrap();
        let back = Identity::from_text(&id.to_text()).unwrap();
        assert_eq!(back.fingerprint(), id.fingerprint());
        assert_eq!(back.0.private_key, id.0.private_key);
        assert!(Identity::from_text("something else").is_none());
    }

    #[test]
    fn the_fingerprint_is_read_from_sdp() {
        let sdp = "v=0\r\na=fingerprint:sha-256 ab:cd:01\r\na=setup:actpass\r\n";
        assert_eq!(sdp_fingerprint(sdp).as_deref(), Some("AB:CD:01"));
        assert_eq!(sdp_fingerprint("v=0\r\n"), None);
    }

    #[test]
    fn pairing_codes_agree_only_on_the_same_pair() {
        let code = pairing_code("AA", "BB", "x|y");
        assert_eq!(code, pairing_code("AA", "BB", "x|y"));
        assert_ne!(code, pairing_code("AA", "CC", "x|y"));
        // Another connection between the same two: another code.
        assert_ne!(code, pairing_code("AA", "BB", "x|z"));
        assert_eq!(session_of("a=ice-ufrag:off\r\n", "v=0\r\na=ice-ufrag:ans\r\n"), "off|ans");
        assert_eq!(code.len(), 7);
    }
}
