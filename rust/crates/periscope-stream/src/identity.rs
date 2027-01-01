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

    /// [message] signed with this identity's private key (ECDSA over its
    /// SHA-256, as DER): proof to someone who only knows the fingerprint
    /// that whoever sent it holds the key, with [proved]. None for a key
    /// this can't sign with (nothing made here is one).
    pub fn prove(&self, message: &[u8]) -> Option<Vec<u8>> {
        use p256::ecdsa::signature::hazmat::PrehashSigner as _;
        use p256::pkcs8::DecodePrivateKey as _;
        let key = p256::ecdsa::SigningKey::from_pkcs8_der(&self.0.private_key).ok()?;
        let signature: p256::ecdsa::Signature = key.sign_prehash(&Sha256::digest(message)).ok()?;
        Some(signature.to_der().as_bytes().to_vec())
    }

    /// What an agent sends with a link to join a server as the computer it
    /// is there already: its certificate, when it signed, and
    /// [rejoin_message] for that link and time signed with its key (the
    /// certificate and signature in base64). The server's devices.rs reads
    /// it.
    pub fn rejoin_proof(&self, token: &str, at: i64) -> Option<serde_json::Value> {
        let signature = self.prove(&rejoin_message(token, at))?;
        Some(serde_json::json!({
            "certificate": STANDARD.encode(&self.0.certificate),
            "at": at,
            "signature": STANDARD.encode(signature),
        }))
    }
}

/// Whether [signature] is [message] signed by the key of [certificate]
/// (DER), as [Identity::prove] makes it. The caller checks the certificate
/// is the one it knows, by [fingerprint_of].
pub fn proved(certificate: &[u8], message: &[u8], signature: &[u8]) -> bool {
    use p256::ecdsa::signature::hazmat::PrehashVerifier as _;
    use x509_cert::der::Decode as _;
    let Ok(cert) = x509_cert::Certificate::from_der(certificate) else {
        return false;
    };
    let Some(point) = cert.tbs_certificate().subject_public_key_info().subject_public_key.as_bytes() else {
        return false;
    };
    // A key that isn't on this curve doesn't read as one.
    let Ok(key) = p256::ecdsa::VerifyingKey::from_sec1_bytes(point) else {
        return false;
    };
    let Ok(signature) = p256::ecdsa::Signature::from_der(signature) else {
        return false;
    };
    key.verify_prehash(&Sha256::digest(message), &signature).is_ok()
}

/// What an agent signs to join a server again as the computer it is there
/// already (the server's devices.rs): the link it joins with and when, so a
/// proof is for that link, then.
pub fn rejoin_message(token: &str, at: i64) -> Vec<u8> {
    format!("periscope-rejoin 1\n{}\n{at}", token.trim().to_uppercase()).into_bytes()
}

/// A certificate's SHA-256 fingerprint as SDP writes it: upper-case hex
/// pairs joined by colons.
pub fn fingerprint_of(der: &[u8]) -> String {
    let digest = Sha256::digest(der);
    let hex: Vec<String> = digest.iter().map(|b| format!("{b:02X}")).collect();
    hex.join(":")
}

/// The SHA-256 fingerprint an offer or answer names, read strictly: every
/// `a=fingerprint` line in it must be a well-formed SHA-256 one and all must
/// name the same certificate, or there's none. Leniency here would let an
/// offer name one certificate to this check (another device's, say, with a
/// stray space the connection's own reader skips) and prove another to the
/// encryption.
pub fn sdp_fingerprint(sdp: &str) -> Option<String> {
    let mut found: Option<String> = None;
    for line in sdp.split('\n') {
        let line = line.strip_suffix('\r').unwrap_or(line);
        let Some(rest) = line.strip_prefix("a=fingerprint:") else {
            // Anything else that mentions one (with spaces before it, say)
            // isn't a line a reader should take or skip quietly.
            if line.contains("fingerprint:") {
                return None;
            }
            continue;
        };
        let (hash, value) = rest.split_once(' ')?;
        if !hash.eq_ignore_ascii_case("sha-256") || !well_formed(value) {
            return None;
        }
        let value = value.to_ascii_uppercase();
        match &found {
            Some(seen) if *seen != value => return None,
            _ => found = Some(value),
        }
    }
    found
}

/// 32 hex pairs joined by colons, nothing more.
fn well_formed(value: &str) -> bool {
    let pairs: Vec<&str> = value.split(':').collect();
    pairs.len() == 32 && pairs.iter().all(|p| p.len() == 2 && p.bytes().all(|b| b.is_ascii_hexdigit()))
}

/// The fingerprint the connection's encryption will hold the other end to,
/// as the connection's own reader takes it from the parsed offer or answer
/// (the session's, else the first media section's): the one that matters,
/// whatever the text seemed to say. None for anything but SHA-256.
fn held_to(fp: Option<str0m::crypto::Fingerprint>) -> Option<String> {
    let fp = fp?;
    fp.hash_func.eq_ignore_ascii_case("sha-256").then(|| {
        fp.bytes.iter().map(|b| format!("{b:02X}")).collect::<Vec<_>>().join(":")
    })
}

/// [held_to] for an offer.
pub fn offer_held_to(offer: &str0m::change::SdpOffer) -> Option<String> {
    held_to(offer.session.fingerprint().or_else(|| offer.media_lines.iter().find_map(|m| m.fingerprint())))
}

/// [held_to] for an answer.
pub fn answer_held_to(answer: &str0m::change::SdpAnswer) -> Option<String> {
    held_to(answer.session.fingerprint().or_else(|| answer.media_lines.iter().find_map(|m| m.fingerprint())))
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
    fn only_the_key_s_holder_proves_an_identity() {
        let id = Identity::generate().unwrap();
        let message = rejoin_message("abcde-12345", 1_700_000_000);
        assert_eq!(message, rejoin_message(" ABCDE-12345 ", 1_700_000_000));
        let proof = id.prove(&message).unwrap();
        assert!(proved(&id.0.certificate, &message, &proof));
        // Kept and read back, it still signs.
        let back = Identity::from_text(&id.to_text()).unwrap();
        assert!(proved(&id.0.certificate, &message, &back.prove(&message).unwrap()));
        // Another link, another time, another key, or nothing at all: no proof.
        assert!(!proved(&id.0.certificate, &rejoin_message("ABCDE-12346", 1_700_000_000), &proof));
        assert!(!proved(&id.0.certificate, &rejoin_message("ABCDE-12345", 1_700_000_001), &proof));
        let other = Identity::generate().unwrap();
        assert!(!proved(&id.0.certificate, &message, &other.prove(&message).unwrap()));
        assert!(!proved(&other.0.certificate, &message, &proof));
        assert!(!proved(&id.0.certificate, &message, b""));
        assert!(!proved(b"not a certificate", &message, &proof));
    }

    #[test]
    fn what_an_agent_sends_to_join_again_proves_it() {
        let id = Identity::generate().unwrap();
        let sent = id.rejoin_proof("abcde-12345", 1_700_000_000).unwrap();
        assert_eq!(sent["at"], 1_700_000_000);
        let certificate = STANDARD.decode(sent["certificate"].as_str().unwrap()).unwrap();
        let signature = STANDARD.decode(sent["signature"].as_str().unwrap()).unwrap();
        assert_eq!(fingerprint_of(&certificate), id.fingerprint());
        assert!(proved(&certificate, &rejoin_message("ABCDE-12345", 1_700_000_000), &signature));
    }

    const A: &str = "ab:cd:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab:cd:ef:01:23:45:67:89:ab";
    const B: &str = "11:22:33:44:55:66:77:88:99:00:aa:bb:cc:dd:ee:ff:11:22:33:44:55:66:77:88:99:00:aa:bb:cc:dd:ee:ff";

    #[test]
    fn the_fingerprint_is_read_from_sdp() {
        let sdp = format!("v=0\r\na=fingerprint:sha-256 {A}\r\na=setup:actpass\r\nm=application 9\r\na=fingerprint:sha-256 {A}\r\n");
        assert_eq!(sdp_fingerprint(&sdp), Some(A.to_ascii_uppercase()));
        assert_eq!(sdp_fingerprint("v=0\r\n"), None);
    }

    #[test]
    fn an_offer_naming_two_certificates_names_none() {
        // The spoof: another device's fingerprint with a trailing space (the
        // connection's reader skips it), and the sender's own after it.
        let spoof = format!("v=0\r\nt=0 0\r\na=fingerprint:sha-256 {A} \r\nm=application 9\r\na=fingerprint:sha-256 {B}\r\n");
        assert_eq!(sdp_fingerprint(&spoof), None);
        let two = format!("v=0\r\na=fingerprint:sha-256 {A}\r\na=fingerprint:sha-256 {B}\r\n");
        assert_eq!(sdp_fingerprint(&two), None);
        let indented = format!("v=0\r\n a=fingerprint:sha-256 {A}\r\na=fingerprint:sha-256 {B}\r\n");
        assert_eq!(sdp_fingerprint(&indented), None);
        let other_hash = format!("v=0\r\na=fingerprint:sha-1 ab:cd\r\na=fingerprint:sha-256 {B}\r\n");
        assert_eq!(sdp_fingerprint(&other_hash), None);
        assert_eq!(sdp_fingerprint("v=0\r\na=fingerprint:sha-256 ab:cd:01\r\n"), None);
    }

    #[test]
    fn a_real_offer_names_the_certificate_the_encryption_checks() {
        use std::net::Ipv4Addr;
        use std::time::Instant;
        str0m::crypto::from_feature_flags().install_process_default();
        let now = Instant::now();
        let mut viewer = str0m::Rtc::new(now);
        viewer.add_local_candidate(str0m::Candidate::host((Ipv4Addr::new(10, 0, 0, 2), 5000).into(), "udp").unwrap());
        let mut api = viewer.sdp_api();
        api.add_channel("input".into());
        let (offer, _) = api.apply().unwrap();
        let text = offer.to_sdp_string();
        let named = sdp_fingerprint(&text).expect("a real offer reads");
        let parsed = str0m::change::SdpOffer::from_sdp_string(&text).unwrap();
        assert_eq!(offer_held_to(&parsed), Some(named));
    }

    #[test]
    fn the_spoofed_offer_is_held_to_another_certificate_than_it_seems() {
        // What the connection's reader makes of the spoof: the sender's own
        // certificate, not the one the stray-space line names.
        use std::net::Ipv4Addr;
        use std::time::Instant;
        str0m::crypto::from_feature_flags().install_process_default();
        let mut viewer = str0m::Rtc::new(Instant::now());
        viewer.add_local_candidate(str0m::Candidate::host((Ipv4Addr::new(10, 0, 0, 2), 5000).into(), "udp").unwrap());
        let mut api = viewer.sdp_api();
        api.add_channel("input".into());
        let (offer, _) = api.apply().unwrap();
        let mut spoof = String::new();
        for line in offer.to_sdp_string().split_inclusive("\r\n") {
            spoof.push_str(line);
            if line.starts_with("t=") {
                spoof.push_str(&format!("a=fingerprint:sha-256 {} \r\n", A.to_ascii_uppercase()));
            }
        }
        let parsed = str0m::change::SdpOffer::from_sdp_string(&spoof).unwrap();
        assert_ne!(offer_held_to(&parsed).as_deref(), Some(A.to_ascii_uppercase().as_str()));
        assert_eq!(sdp_fingerprint(&spoof), None);
    }

    #[test]
    fn pairing_codes_agree_only_on_the_same_pair() {
        // The browser being helped works it out too (the web console's
        // help-device.test.mjs has this same vector).
        assert_eq!(pairing_code("AA:BB", "CC:DD", "x|y"), "560 749");
        let code = pairing_code("AA", "BB", "x|y");
        assert_eq!(code, pairing_code("AA", "BB", "x|y"));
        assert_ne!(code, pairing_code("AA", "CC", "x|y"));
        // Another connection between the same two: another code.
        assert_ne!(code, pairing_code("AA", "BB", "x|z"));
        assert_eq!(session_of("a=ice-ufrag:off\r\n", "v=0\r\na=ice-ufrag:ans\r\n"), "off|ans");
        assert_eq!(code.len(), 7);
    }
}
