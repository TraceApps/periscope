//! TLS for VeNCrypt: with the server's certificate, pinned the way RDP's is,
//! or anonymous (see `tls_anon.rs`).

use std::sync::Arc;

use periscope_core::tls::{
    CERTIFICATE_REJECTED, PinnedLater, ServerCertificate, certificate_matches,
    describe_certificate,
};
use vnc::{BoxedStream, TlsKind, TlsUpgrade, VncError};

/// Decides on a certificate that isn't the pinned one: asks the user.
pub type Trust = Box<dyn FnMut(&ServerCertificate) -> bool + Send>;

/// One prompt for whichever the server has, a certificate or an RSA-AES
/// key. What the user trusts is remembered for the session's own retries,
/// so they aren't asked twice.
#[derive(Clone)]
pub(crate) struct SharedTrust(Arc<std::sync::Mutex<(Trust, Option<String>)>>);

impl SharedTrust {
    pub(crate) fn new(trust: Trust) -> Self {
        Self(Arc::new(std::sync::Mutex::new((trust, None))))
    }

    /// Whether to go on with this server: it's the pinned one, one trusted
    /// a moment ago, or the user says so now.
    fn decide(&self, pin: Option<&str>, described: &ServerCertificate) -> bool {
        let mut state = self.0.lock().unwrap();
        if certificate_matches(pin, described)
            || certificate_matches(state.1.as_deref(), described)
        {
            return true;
        }
        let trusted = (state.0)(described);
        if trusted {
            state.1 = Some(described.sha256.clone());
        }
        trusted
    }
}

pub(crate) fn upgrader(host: String, pin: Option<String>, trust: SharedTrust) -> TlsUpgrade {
    Box::new(move |stream, kind| {
        Box::pin(async move {
            match kind {
                TlsKind::X509 => with_certificate(stream, &host, pin.as_deref(), trust).await,
                TlsKind::Anonymous => crate::tls_anon::connect(stream).await,
            }
        })
    })
}

/// RSA-AES's server key, decided on the way certificates are: the pinned
/// one passes, anything else is asked about. Shown as a certificate with
/// the key's size in place of a name, since a bare key has nothing else.
pub(crate) fn key_check(pin: Option<String>, trust: SharedTrust) -> vnc::KeyCheck {
    Box::new(move |key: &vnc::ServerKey| {
        let described = ServerCertificate {
            sha256: key.sha256.clone(),
            subject: format!("RSA key, {} bits", key.bits),
            issuer: format!("RSA key, {} bits", key.bits),
            not_after: "never".to_owned(),
        };
        trust.decide(pin.as_deref(), &described)
    })
}

async fn with_certificate(
    stream: BoxedStream,
    host: &str,
    pin: Option<&str>,
    trust: SharedTrust,
) -> Result<BoxedStream, VncError> {
    let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
    let config = rustls::ClientConfig::builder_with_provider(provider.clone())
        .with_safe_default_protocol_versions()
        .map_err(|e| VncError::General(format!("TLS configuration: {e}")))?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PinnedLater::new(provider)))
        .with_no_client_auth();
    let tls = tokio_rustls::TlsConnector::from(Arc::new(config))
        .connect(server_name(host), stream)
        .await
        .map_err(|e| VncError::General(format!("TLS handshake failed: {e}")))?;
    let certificate = tls
        .get_ref()
        .1
        .peer_certificates()
        .and_then(|c| c.first())
        .ok_or_else(|| VncError::General("the server presented no certificate".to_owned()))?;
    let described = describe_certificate(certificate).map_err(VncError::General)?;
    // Before any password goes over it: a server that isn't the trusted one
    // is stopped here.
    if !trust.decide(pin, &described) {
        return Err(VncError::General(CERTIFICATE_REJECTED.to_owned()));
    }
    Ok(Box::new(tls))
}

/// The name TLS is told it's talking to. The certificate is pinned rather
/// than checked against it, so anything valid does; the host's own name or
/// address when it is one.
fn server_name(host: &str) -> rustls::pki_types::ServerName<'static> {
    rustls::pki_types::ServerName::try_from(host.to_owned())
        .unwrap_or_else(|_| rustls::pki_types::ServerName::try_from("periscope.invalid").unwrap())
}

#[cfg(test)]
mod tests {
    #[test]
    fn any_host_gives_a_server_name() {
        for host in ["198.51.100.159", "desk.local", "fe80::1", "not a name"] {
            let _ = super::server_name(host);
        }
    }
}
