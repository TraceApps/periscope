//! TLS pieces shared by the protocols: accepting a server's certificate by
//! pinning it (remote desktops rarely have one a CA signed), and describing
//! it for the user to decide on.

use std::sync::Arc;

/// The certificate a server presented, for the user to decide on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerCertificate {
    /// SHA-256 of the DER certificate, lowercase hex. This is the identity
    /// that gets pinned.
    pub sha256: String,
    pub subject: String,
    pub issuer: String,
    pub not_after: String,
}

/// The error a session ends with when the user declines a certificate.
pub const CERTIFICATE_REJECTED: &str = "certificate not trusted";

/// Whether `certificate` is the one the user pinned. Case-insensitive, and
/// tolerant of the colon-separated form people paste from `openssl`.
pub fn certificate_matches(pin: Option<&str>, certificate: &ServerCertificate) -> bool {
    let Some(pin) = pin else { return false };
    let normalized: String = pin
        .chars()
        .filter(char::is_ascii_hexdigit)
        .map(|c| c.to_ascii_lowercase())
        .collect();
    normalized == certificate.sha256
}

/// Accepts whichever certificate the server presents, because identity is
/// decided afterwards by pinning, but verifies the handshake signatures
/// properly. Skipping those as well would let anyone replay a pinned
/// certificate without holding its private key, making the pin worthless.
#[derive(Debug)]
pub struct PinnedLater(Arc<rustls::crypto::CryptoProvider>);

impl PinnedLater {
    pub fn new(provider: Arc<rustls::crypto::CryptoProvider>) -> Self {
        Self(provider)
    }
}

impl rustls::client::danger::ServerCertVerifier for PinnedLater {
    fn verify_server_cert(
        &self,
        _end_entity: &rustls::pki_types::CertificateDer<'_>,
        _intermediates: &[rustls::pki_types::CertificateDer<'_>],
        _server_name: &rustls::pki_types::ServerName<'_>,
        _ocsp: &[u8],
        _now: rustls::pki_types::UnixTime,
    ) -> Result<rustls::client::danger::ServerCertVerified, rustls::Error> {
        // Remote desktop servers routinely present self-signed
        // certificates with no trust anchor to check against; see
        // `certificate_matches`.
        Ok(rustls::client::danger::ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &rustls::pki_types::CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &self.0.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &rustls::pki_types::CertificateDer<'_>,
        dss: &rustls::DigitallySignedStruct,
    ) -> Result<rustls::client::danger::HandshakeSignatureValid, rustls::Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.0.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<rustls::SignatureScheme> {
        self.0.signature_verification_algorithms.supported_schemes()
    }
}

pub fn describe_certificate(
    der: &rustls::pki_types::CertificateDer<'_>,
) -> Result<ServerCertificate, String> {
    use std::fmt::Write as _;
    use x509_cert::der::Decode as _;

    let digest = aws_lc_rs::digest::digest(&aws_lc_rs::digest::SHA256, der.as_ref());
    let mut sha256 = String::with_capacity(64);
    for byte in digest.as_ref() {
        let _ = write!(sha256, "{byte:02x}");
    }

    let cert = x509_cert::Certificate::from_der(der.as_ref())
        .map_err(|e| format!("could not parse certificate: {e}"))?;
    let tbs = cert.tbs_certificate();
    Ok(ServerCertificate {
        sha256,
        subject: tbs.subject().to_string(),
        issuer: tbs.issuer().to_string(),
        not_after: tbs.validity().not_after.to_string(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cert(sha256: &str) -> ServerCertificate {
        ServerCertificate {
            sha256: sha256.to_owned(),
            subject: String::new(),
            issuer: String::new(),
            not_after: String::new(),
        }
    }

    #[test]
    fn no_pin_never_matches() {
        assert!(!certificate_matches(None, &cert("ab")));
    }

    #[test]
    fn pins_match_in_any_case_and_with_colons() {
        let c = cert("abcd12");
        assert!(certificate_matches(Some("abcd12"), &c));
        assert!(certificate_matches(Some("AB:CD:12"), &c));
        assert!(certificate_matches(Some(" ab cd 12 "), &c));
    }

    #[test]
    fn a_different_pin_does_not_match() {
        assert!(!certificate_matches(Some("abcd13"), &cert("abcd12")));
        // A prefix is not the certificate.
        assert!(!certificate_matches(Some("abcd"), &cert("abcd12")));
        // Nor is an empty pin, even though it has no wrong digits.
        assert!(!certificate_matches(Some(""), &cert("abcd12")));
    }
}
