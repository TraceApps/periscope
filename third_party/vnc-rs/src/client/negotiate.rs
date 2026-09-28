//! Periscope: choosing how to sign in, and signing in.
//!
//! Encrypted ways first: VeNCrypt with the server's certificate (X509*),
//! then VeNCrypt or the older TLS type over anonymous TLS (what TigerVNC
//! offers out of the box), then a Mac's account sign-in, then the classic
//! VNC password, then none. The same order TigerVNC's viewer uses by
//! default, with Apple's added. VeNCrypt's Plain without TLS sends the
//! password in the clear, so like TigerVNC it is never chosen.

use std::future::Future;
use std::pin::Pin;

use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tracing::info;

use super::auth::{AuthHelper, AuthResult, SecurityType};
use crate::{VncError, VncVersion};

/// A stream that TLS may have been layered onto.
pub trait AsyncStream: AsyncRead + AsyncWrite + Unpin + Send {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send> AsyncStream for T {}
pub type BoxedStream = Box<dyn AsyncStream>;

/// Which TLS a server wants.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TlsKind {
    /// No certificate: encrypted, but the server's identity is unchecked.
    Anonymous,
    /// The server's certificate, for the application to verify or pin.
    X509,
}

/// Layers TLS onto the stream. Supplied by the application, which knows how
/// to decide on a certificate.
pub type TlsUpgrade = Box<
    dyn FnOnce(
            BoxedStream,
            TlsKind,
        ) -> Pin<Box<dyn Future<Output = Result<BoxedStream, VncError>> + Send>>
        + Send,
>;

/// How the session was signed in, for telling the user.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Security {
    /// No sign-in, no encryption.
    None,
    /// The classic VNC password (DES challenge); the session isn't encrypted.
    VncPassword,
    /// A Mac's account sign-in; the session isn't encrypted.
    AppleAccount,
    /// Everything encrypted, the server's identity checked by certificate.
    Tls,
    /// Everything encrypted, but anonymously: the server's identity isn't
    /// checked.
    AnonymousTls,
    /// RSA-AES (RealVNC's RA2): everything encrypted, the server's key
    /// checked against the pinned one.
    RsaAes,
    /// RSA-AES for the sign-in only; the session itself isn't encrypted.
    RsaAesSignIn,
    /// UltraVNC's Windows account sign-in; the session isn't encrypted.
    WindowsAccount,
}

impl Security {
    pub fn encrypted(self) -> bool {
        matches!(self, Security::Tls | Security::AnonymousTls | Security::RsaAes)
    }

    /// Whether the server proved who it is (a pinned certificate or key).
    pub fn verified(self) -> bool {
        matches!(self, Security::Tls | Security::RsaAes)
    }
}

/// The error for a certificate or server key the user didn't trust.
pub const KEY_REJECTED: &str = "certificate not trusted";

/// In the error when an RSA-AES server refuses the sign-in, so a client can
/// tell it from other refusals (TigerVNC compares only a password's first
/// 8 characters there, for one).
pub const RA2_REFUSED: &str = "(RSA-AES)";

// VeNCrypt subtypes.
const PLAIN: u32 = 256;
const TLS_NONE: u32 = 257;
const TLS_VNC: u32 = 258;
const TLS_PLAIN: u32 = 259;
const X509_NONE: u32 = 260;
const X509_VNC: u32 = 261;
const X509_PLAIN: u32 = 262;

pub(super) struct Credentials<F> {
    pub username: Option<String>,
    pub password: Option<F>,
    pub resolved: Option<String>,
    pub tls: Option<TlsUpgrade>,
    pub key_check: Option<super::security::ra2::KeyCheck>,
}

impl<F> Credentials<F>
where
    F: Future<Output = Result<String, VncError>>,
{
    async fn password(&mut self) -> Result<String, VncError> {
        if let Some(password) = &self.resolved {
            return Ok(password.clone());
        }
        let password = self.password.take().ok_or(VncError::NoPassword)?.await?;
        self.resolved = Some(password.clone());
        Ok(password)
    }

    fn username(&self) -> Result<String, VncError> {
        self.username.clone().ok_or_else(|| {
            VncError::General("needs a username: this server signs in with an account".to_owned())
        })
    }

    async fn upgrade(&mut self, stream: BoxedStream, kind: TlsKind) -> Result<BoxedStream, VncError> {
        let upgrade = self
            .tls
            .take()
            .ok_or_else(|| VncError::General("TLS is not available".to_owned()))?;
        upgrade(stream, kind).await
    }
}

/// Picks a security type from the server's list, signs in, and hands back
/// the stream the session continues on (under TLS, if chosen).
pub(super) async fn sign_in<F>(
    mut stream: BoxedStream,
    version: VncVersion,
    credentials: &mut Credentials<F>,
) -> Result<(BoxedStream, Security), VncError>
where
    F: Future<Output = Result<String, VncError>>,
{
    let offered = SecurityType::read(&mut stream, &version).await?;
    if offered.is_empty() {
        return Err(VncError::ConnectError);
    }
    let has_tls = credentials.tls.is_some();
    // RSA-AES next: its key is pinned like a certificate, so it's checked
    // where anonymous TLS isn't; all encrypted before sign-in only.
    let ra2 = [
        SecurityType::RA2_256,
        SecurityType::RA2,
        SecurityType::RA2ne_256,
        SecurityType::RA2ne,
    ]
    .into_iter()
    .find(|t| credentials.key_check.is_some() && offered.contains(t));
    let chosen = if has_tls && offered.contains(&SecurityType::VeNCrypt) {
        SecurityType::VeNCrypt
    } else if let Some(ra2) = ra2 {
        ra2
    } else if has_tls && offered.contains(&SecurityType::Tls) {
        SecurityType::Tls
    } else {
        classic_choice(&offered, version, credentials).await?
    };
    info!("VNC security: offered {offered:?}, chose {chosen:?}");
    if version != VncVersion::RFB33 {
        chosen.write(&mut stream).await?;
    }

    match chosen {
        SecurityType::VeNCrypt => vencrypt(stream, version, credentials).await,
        SecurityType::RA2
        | SecurityType::RA2ne
        | SecurityType::RA2_256
        | SecurityType::RA2ne_256 => {
            let check = credentials.key_check.take().ok_or(VncError::ConnectError)?;
            let password = credentials.password().await?;
            let username = credentials.username.clone();
            let mut stream = super::security::ra2::authenticate(
                stream,
                chosen.into(),
                username.as_deref(),
                &password,
                check,
            )
            .await?;
            security_result(&mut stream, version).await.map_err(|e| {
                VncError::General(format!("authentication failed {RA2_REFUSED}: {e}"))
            })?;
            let security = if matches!(chosen, SecurityType::RA2 | SecurityType::RA2_256) {
                Security::RsaAes
            } else {
                Security::RsaAesSignIn
            };
            Ok((stream, security))
        }
        SecurityType::Tls => {
            // The old TLS type: anonymous TLS straight away, then the
            // security types all over again inside it.
            let mut stream = credentials.upgrade(stream, TlsKind::Anonymous).await?;
            let inner = SecurityType::read(&mut stream, &VncVersion::RFB38).await?;
            let chosen = classic_choice(&inner, VncVersion::RFB38, credentials).await?;
            chosen.write(&mut stream).await?;
            classic(&mut stream, chosen, VncVersion::RFB38, credentials).await?;
            Ok((stream, Security::AnonymousTls))
        }
        other => {
            let security = classic(&mut stream, other, version, credentials).await?;
            Ok((stream, security))
        }
    }
}

/// The unencrypted choices, best first.
async fn classic_choice<F>(
    offered: &[SecurityType],
    version: VncVersion,
    credentials: &mut Credentials<F>,
) -> Result<SecurityType, VncError>
where
    F: Future<Output = Result<String, VncError>>,
{
    let ard = offered.contains(&SecurityType::AppleRemoteDesktop) && version != VncVersion::RFB33;
    let ms_logon = offered.contains(&SecurityType::MsLogon2) && version != VncVersion::RFB33;
    let vnc = offered.contains(&SecurityType::VncAuth);
    let none = offered.contains(&SecurityType::None);
    // An account sign-in (a Mac's, or Windows' through UltraVNC) when a
    // username was given, or when there's nothing else to try.
    let account = credentials.username.is_some() || (!vnc && !none);
    if ard && account {
        return Ok(SecurityType::AppleRemoteDesktop);
    }
    if ms_logon && account {
        return Ok(SecurityType::MsLogon2);
    }
    if vnc && none {
        // Either works; no password saved means the server doesn't need one.
        let password = credentials.password().await.unwrap_or_default();
        return Ok(if password.is_empty() {
            SecurityType::None
        } else {
            SecurityType::VncAuth
        });
    }
    if vnc {
        return Ok(SecurityType::VncAuth);
    }
    if none {
        return Ok(SecurityType::None);
    }
    Err(VncError::General(format!(
        "unsupported security type: the server offers {offered:?}"
    )))
}

/// Signs in with None, a VNC password or a Mac account, then reads the
/// result.
async fn classic<S, F>(
    stream: &mut S,
    chosen: SecurityType,
    version: VncVersion,
    credentials: &mut Credentials<F>,
) -> Result<Security, VncError>
where
    S: AsyncRead + AsyncWrite + Unpin,
    F: Future<Output = Result<String, VncError>>,
{
    match chosen {
        SecurityType::None => {
            // Only 3.8 answers None with a result.
            if version == VncVersion::RFB38 {
                security_result(stream, version).await?;
            }
            Ok(Security::None)
        }
        SecurityType::VncAuth => {
            let password = credentials.password().await?;
            vnc_password(stream, &password).await?;
            security_result(stream, version).await?;
            Ok(Security::VncPassword)
        }
        SecurityType::AppleRemoteDesktop => {
            let username = credentials.username()?;
            let password = credentials.password().await?;
            super::security::ard::authenticate(stream, &username, &password).await?;
            security_result(stream, version).await?;
            Ok(Security::AppleAccount)
        }
        SecurityType::MsLogon2 => {
            let username = credentials.username()?;
            let password = credentials.password().await?;
            super::security::ms_logon::authenticate(stream, &username, &password).await?;
            security_result(stream, version).await?;
            Ok(Security::WindowsAccount)
        }
        other => Err(VncError::General(format!(
            "unsupported security type: {other:?}"
        ))),
    }
}

async fn vnc_password<S>(stream: &mut S, password: &str) -> Result<(), VncError>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    let auth = AuthHelper::read(stream, password).await?;
    auth.write(stream).await
}

/// The server's verdict. 3.8 explains a refusal; earlier versions just hang
/// up.
async fn security_result<S>(stream: &mut S, version: VncVersion) -> Result<(), VncError>
where
    S: AsyncRead + Unpin,
{
    let result: AuthResult = stream.read_u32().await?.try_into()?;
    match result {
        AuthResult::Ok => Ok(()),
        AuthResult::Failed if version == VncVersion::RFB38 => {
            let reason = crate::limits::string(stream, crate::limits::MAX_NAME)
                .await
                .unwrap_or_default();
            // A refusal is almost always the password; say so in the words
            // the app recognizes, with the server's reason alongside.
            Err(if reason.is_empty() {
                VncError::WrongPassword
            } else {
                VncError::General(format!("authentication failed: {reason}"))
            })
        }
        AuthResult::Failed => Err(VncError::WrongPassword),
    }
}

/// VeNCrypt (security type 19), version 0.2.
async fn vencrypt<F>(
    mut stream: BoxedStream,
    version: VncVersion,
    credentials: &mut Credentials<F>,
) -> Result<(BoxedStream, Security), VncError>
where
    F: Future<Output = Result<String, VncError>>,
{
    let major = stream.read_u8().await?;
    let minor = stream.read_u8().await?;
    if (major, minor) < (0, 2) {
        return Err(VncError::General(format!(
            "unsupported security type: VeNCrypt {major}.{minor}"
        )));
    }
    stream.write_all(&[0, 2]).await?;
    if stream.read_u8().await? != 0 {
        return Err(VncError::General(
            "the server turned down VeNCrypt 0.2".to_owned(),
        ));
    }
    let count = stream.read_u8().await?;
    let mut offered = Vec::with_capacity(usize::from(count));
    for _ in 0..count {
        offered.push(stream.read_u32().await?);
    }
    let chosen = choose_vencrypt(&offered, credentials.username.is_some()).ok_or_else(|| {
        VncError::General(if offered.contains(&PLAIN) {
            "unsupported security type: the server only signs in without encryption (VeNCrypt Plain)".to_owned()
        } else {
            format!("unsupported security type: VeNCrypt offers {offered:?}")
        })
    })?;
    info!("VeNCrypt: offered {offered:?}, chose {chosen}");
    stream.write_u32(chosen).await?;

    let (mut stream, security) = match chosen {
        TLS_NONE | TLS_VNC | TLS_PLAIN | X509_NONE | X509_VNC | X509_PLAIN => {
            if stream.read_u8().await? != 1 {
                return Err(VncError::General(
                    "the server could not start TLS".to_owned(),
                ));
            }
            let kind = if chosen >= X509_NONE {
                TlsKind::X509
            } else {
                TlsKind::Anonymous
            };
            let stream = credentials.upgrade(stream, kind).await?;
            let security = match kind {
                TlsKind::X509 => Security::Tls,
                TlsKind::Anonymous => Security::AnonymousTls,
            };
            (stream, security)
        }
        // A plain VNC password or none, offered as a VeNCrypt subtype.
        _ => (stream, Security::None),
    };

    match chosen {
        TLS_VNC | X509_VNC | 2 => {
            let password = credentials.password().await?;
            vnc_password(&mut stream, &password).await?;
        }
        TLS_PLAIN | X509_PLAIN => {
            let username = credentials.username()?;
            let password = credentials.password().await?;
            let mut message = Vec::with_capacity(8 + username.len() + password.len());
            message.extend_from_slice(&(username.len() as u32).to_be_bytes());
            message.extend_from_slice(&(password.len() as u32).to_be_bytes());
            message.extend_from_slice(username.as_bytes());
            message.extend_from_slice(password.as_bytes());
            stream.write_all(&message).await?;
        }
        _ => {}
    }
    security_result(&mut stream, version).await?;
    let security = match (chosen, security) {
        (2, Security::None) => Security::VncPassword,
        (_, security) => security,
    };
    Ok((stream, security))
}

/// Certificate before anonymous, an account (when there's a username)
/// before a password before nothing.
fn choose_vencrypt(offered: &[u32], has_username: bool) -> Option<u32> {
    let order: &[u32] = if has_username {
        &[X509_PLAIN, X509_VNC, X509_NONE, TLS_PLAIN, TLS_VNC, TLS_NONE, 2, 1]
    } else {
        &[X509_VNC, X509_NONE, TLS_VNC, TLS_NONE, X509_PLAIN, TLS_PLAIN, 2, 1]
    };
    order.iter().copied().find(|t| offered.contains(t))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vencrypt_prefers_certificates_then_anonymous_and_never_bare_plain() {
        assert_eq!(choose_vencrypt(&[TLS_VNC, X509_VNC], false), Some(X509_VNC));
        assert_eq!(choose_vencrypt(&[TLS_NONE, TLS_VNC], false), Some(TLS_VNC));
        assert_eq!(choose_vencrypt(&[TLS_PLAIN, TLS_VNC], true), Some(TLS_PLAIN));
        assert_eq!(choose_vencrypt(&[TLS_PLAIN, TLS_VNC], false), Some(TLS_VNC));
        // An account sign-in is still tried without a username, so the
        // server can say it needs one.
        assert_eq!(choose_vencrypt(&[X509_PLAIN], false), Some(X509_PLAIN));
        assert_eq!(choose_vencrypt(&[PLAIN], true), None);
        assert_eq!(choose_vencrypt(&[PLAIN, 2], true), Some(2));
    }

    fn credentials(
        username: Option<&str>,
        password: &str,
    ) -> Credentials<std::future::Ready<Result<String, VncError>>> {
        Credentials {
            username: username.map(str::to_owned),
            password: Some(std::future::ready(Ok(password.to_owned()))),
            resolved: None,
            tls: None,
            key_check: None,
        }
    }

    #[tokio::test]
    async fn classic_choices() {
        use SecurityType::{AppleRemoteDesktop as Ard, VeNCrypt, VncAuth};
        const NONE: SecurityType = SecurityType::None;
        let pick = async |offered: &[SecurityType], user: Option<&str>, password: &str| {
            classic_choice(offered, VncVersion::RFB38, &mut credentials(user, password)).await
        };
        assert_eq!(pick(&[VncAuth, NONE], None, "pw").await.unwrap(), VncAuth);
        assert_eq!(pick(&[VncAuth, NONE], None, "").await.unwrap(), NONE);
        assert_eq!(pick(&[Ard, VncAuth], Some("me"), "pw").await.unwrap(), Ard);
        assert_eq!(pick(&[Ard, VncAuth], None, "pw").await.unwrap(), VncAuth);
        assert_eq!(pick(&[Ard], None, "pw").await.unwrap(), Ard);
        let ms = SecurityType::MsLogon2;
        assert_eq!(pick(&[ms, VncAuth], Some("me"), "pw").await.unwrap(), ms);
        assert_eq!(pick(&[ms, VncAuth], None, "pw").await.unwrap(), VncAuth);
        let refused = pick(&[VeNCrypt], None, "pw").await.unwrap_err().to_string();
        assert!(refused.contains("security type"), "{refused}");
    }

    #[tokio::test]
    async fn vencrypt_plain_over_tls_sends_the_account() {
        let (client, mut server) = tokio::io::duplex(1024);
        let mut credentials = credentials(Some("me"), "secret");
        credentials.tls = Some(Box::new(|stream, kind| {
            assert_eq!(kind, TlsKind::X509);
            Box::pin(async move { Ok(stream) })
        }));
        let server = tokio::spawn(async move {
            server.write_all(&[0, 2]).await.unwrap();
            let mut version = [0; 2];
            server.read_exact(&mut version).await.unwrap();
            assert_eq!(version, [0, 2]);
            server.write_all(&[0, 2]).await.unwrap();
            server.write_u32(TLS_VNC).await.unwrap();
            server.write_u32(X509_PLAIN).await.unwrap();
            assert_eq!(server.read_u32().await.unwrap(), X509_PLAIN);
            server.write_u8(1).await.unwrap();
            assert_eq!(server.read_u32().await.unwrap(), 2);
            assert_eq!(server.read_u32().await.unwrap(), 6);
            let mut account = [0; 8];
            server.read_exact(&mut account).await.unwrap();
            assert_eq!(&account, b"mesecret");
            server.write_u32(0).await.unwrap();
        });
        let (_, security) = vencrypt(Box::new(client), VncVersion::RFB38, &mut credentials)
            .await
            .unwrap();
        assert_eq!(security, Security::Tls);
        server.await.unwrap();
    }

    #[tokio::test]
    async fn a_refusal_carries_the_servers_reason() {
        let mut bytes = 1u32.to_be_bytes().to_vec();
        bytes.extend(9u32.to_be_bytes());
        bytes.extend(b"bad login");
        let err = security_result(&mut bytes.as_slice(), VncVersion::RFB38)
            .await
            .unwrap_err()
            .to_string();
        assert!(err.contains("authentication failed: bad login"), "{err}");
    }
}
