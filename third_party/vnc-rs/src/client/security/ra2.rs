//! Periscope: RSA-AES sign-in (RA2 and RA2_256, security types 5 and 129,
//! and their "ne" forms 6 and 130, which encrypt only the sign-in): RealVNC
//! Server's encrypted sign-in, which Raspberry Pi OS shipped for years, and
//! TigerVNC's. Follows TigerVNC's `CSecurityRSAAES`.
//!
//! The server sends its RSA key, which the application decides on (pinned,
//! as certificates are). The client answers with a key of its own; each
//! sends the other random bytes under the other's key, and both halves make
//! two AES keys, one for each direction. From then on messages are AES-EAX:
//! a 2-byte length (also authenticated), the ciphertext, a 16-byte tag, with
//! a 16-byte counter for a nonce, counted up little-endian per message.

use aws_lc_rs::digest;
use aws_lc_rs::encoding::AsDer;
use aws_lc_rs::rsa::{
    KeySize, Pkcs1PrivateDecryptingKey, Pkcs1PublicEncryptingKey, PrivateDecryptingKey,
    PublicEncryptingKey,
};
use eax::aead::{AeadInOut, KeyInit};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWriteExt};

use crate::{BoxedStream, VncError};

pub const RA2NE: u8 = 6;
pub const RA2_256: u8 = 129;
pub const RA2NE_256: u8 = 130;

const USER_PASS: u8 = 1;
const PASS: u8 = 2;
const MAX_MESSAGE: usize = 8192;
const TAG: usize = 16;

/// The server's RSA key, for the application to decide on.
#[derive(Debug, Clone)]
pub struct ServerKey {
    pub bits: u32,
    /// SHA-256 of the key as sent (length, modulus, exponent), lowercase
    /// hex: what gets pinned.
    pub sha256: String,
}

pub type KeyCheck = Box<dyn FnOnce(&ServerKey) -> bool + Send>;

fn fail(message: impl Into<String>) -> VncError {
    VncError::General(format!("RSA-AES: {}", message.into()))
}

/// One direction's AES-EAX, either key size.
enum Eax {
    Aes128(eax::Eax<aes::Aes128>),
    Aes256(eax::Eax<aes::Aes256>),
}

struct Direction {
    cipher: Eax,
    counter: [u8; 16],
}

impl Direction {
    fn new(key: &[u8]) -> Result<Self, VncError> {
        let cipher = match key.len() {
            16 => Eax::Aes128(eax::Eax::new_from_slice(key).map_err(|_| fail("bad key"))?),
            _ => Eax::Aes256(eax::Eax::new_from_slice(key).map_err(|_| fail("bad key"))?),
        };
        Ok(Self {
            cipher,
            counter: [0; 16],
        })
    }

    fn next_nonce(&mut self) -> [u8; 16] {
        let nonce = self.counter;
        for byte in self.counter.iter_mut() {
            *byte = byte.wrapping_add(1);
            if *byte != 0 {
                break;
            }
        }
        nonce
    }

    fn seal(&mut self, data: &[u8]) -> Result<Vec<u8>, VncError> {
        let header = (data.len() as u16).to_be_bytes();
        let nonce = self.next_nonce();
        let mut body = data.to_vec();
        let tag = match &self.cipher {
            Eax::Aes128(c) => c
                .encrypt_inout_detached(&nonce.into(), &header, body.as_mut_slice().into())
                .map(|t| t.to_vec()),
            Eax::Aes256(c) => c
                .encrypt_inout_detached(&nonce.into(), &header, body.as_mut_slice().into())
                .map(|t| t.to_vec()),
        }
        .map_err(|_| fail("could not encrypt"))?;
        let mut message = header.to_vec();
        message.extend(body);
        message.extend(tag);
        Ok(message)
    }

    fn open(&mut self, length: u16, body: &mut [u8], tag: &[u8]) -> Result<(), VncError> {
        let header = length.to_be_bytes();
        let nonce = self.next_nonce();
        match &self.cipher {
            Eax::Aes128(c) => c.decrypt_inout_detached(
                &nonce.into(),
                &header,
                body.into(),
                tag.try_into().map_err(|_| fail("bad tag"))?,
            ),
            Eax::Aes256(c) => c.decrypt_inout_detached(
                &nonce.into(),
                &header,
                body.into(),
                tag.try_into().map_err(|_| fail("bad tag"))?,
            ),
        }
        .map_err(|_| fail("a message failed to decrypt"))
    }
}

/// Reads the encrypted stream as bytes, a message at a time.
struct Reader {
    direction: Direction,
    buffer: Vec<u8>,
}

impl Reader {
    async fn fill<S: AsyncRead + Unpin>(&mut self, stream: &mut S) -> Result<(), VncError> {
        let length = stream.read_u16().await?;
        let mut body = vec![0u8; usize::from(length)];
        stream.read_exact(&mut body).await?;
        let mut tag = [0u8; TAG];
        stream.read_exact(&mut tag).await?;
        self.direction.open(length, &mut body, &tag)?;
        self.buffer.extend(body);
        Ok(())
    }

    async fn read<S: AsyncRead + Unpin>(
        &mut self,
        stream: &mut S,
        n: usize,
    ) -> Result<Vec<u8>, VncError> {
        while self.buffer.len() < n {
            self.fill(stream).await?;
        }
        Ok(self.buffer.drain(..n).collect())
    }
}

/// The key as sent: its length in bits, then modulus and exponent, each as
/// many bytes as the modulus.
fn key_blob(bits: u32, n: &[u8], e: &[u8]) -> Vec<u8> {
    let mut blob = bits.to_be_bytes().to_vec();
    blob.extend_from_slice(n);
    blob.extend_from_slice(e);
    blob
}

fn padded(value: &[u8], size: usize) -> Result<Vec<u8>, VncError> {
    let value = &value[value.iter().take_while(|&&b| b == 0).count()..];
    if value.len() > size {
        return Err(fail("key component too long"));
    }
    let mut out = vec![0u8; size - value.len()];
    out.extend_from_slice(value);
    Ok(out)
}

/// A DER INTEGER for an unsigned big-endian value.
fn der_integer(value: &[u8]) -> Vec<u8> {
    let value = &value[value.iter().take_while(|&&b| b == 0).count()..];
    let mut body = Vec::new();
    if value.first().is_none_or(|&b| b & 0x80 != 0) {
        body.push(0);
    }
    body.extend_from_slice(value);
    der(0x02, &body)
}

fn der(tag: u8, body: &[u8]) -> Vec<u8> {
    let mut out = vec![tag];
    let len = body.len();
    if len < 0x80 {
        out.push(len as u8);
    } else {
        let bytes: Vec<u8> = len.to_be_bytes().into_iter().skip_while(|&b| b == 0).collect();
        out.push(0x80 | bytes.len() as u8);
        out.extend(bytes);
    }
    out.extend_from_slice(body);
    out
}

/// A raw RSA key as SubjectPublicKeyInfo DER, for aws-lc to take.
fn spki(n: &[u8], e: &[u8]) -> Vec<u8> {
    const RSA_ALGORITHM: &[u8] = &[
        0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00,
    ];
    let mut key = der_integer(n);
    key.extend(der_integer(e));
    let key = der(0x30, &key);
    let mut bits = vec![0u8];
    bits.extend(key);
    let mut body = RSA_ALGORITHM.to_vec();
    body.extend(der(0x03, &bits));
    der(0x30, &body)
}

/// The modulus and exponent back out of aws-lc's SubjectPublicKeyInfo DER.
fn components(spki: &[u8]) -> Result<(Vec<u8>, Vec<u8>), VncError> {
    fn element(input: &[u8]) -> Result<(u8, &[u8], &[u8]), VncError> {
        let bad = || fail("unreadable key");
        let tag = *input.first().ok_or_else(bad)?;
        let first = *input.get(1).ok_or_else(bad)?;
        let (len, start) = if first < 0x80 {
            (usize::from(first), 2)
        } else {
            let n = usize::from(first & 0x7F);
            let bytes = input.get(2..2 + n).ok_or_else(bad)?;
            (bytes.iter().fold(0usize, |a, &b| a << 8 | usize::from(b)), 2 + n)
        };
        let body = input.get(start..start + len).ok_or_else(bad)?;
        Ok((tag, body, &input[start + len..]))
    }
    let (_, outer, _) = element(spki)?;
    let (_, _algorithm, rest) = element(outer)?;
    let (_, bits, _) = element(rest)?;
    let (_, key, _) = element(bits.get(1..).ok_or_else(|| fail("unreadable key"))?)?;
    let (_, n, rest) = element(key)?;
    let (_, e, _) = element(rest)?;
    Ok((n.to_vec(), e.to_vec()))
}

fn hash(bits256: bool, parts: &[&[u8]]) -> Vec<u8> {
    let algorithm = if bits256 {
        &digest::SHA256
    } else {
        &digest::SHA1_FOR_LEGACY_USE_ONLY
    };
    let mut context = digest::Context::new(algorithm);
    for part in parts {
        context.update(part);
    }
    context.finish().as_ref().to_vec()
}

/// Signs in. For RA2 and RA2_256 the session goes on encrypted, over the
/// stream returned; for the "ne" types it goes on as it was.
pub(crate) async fn authenticate(
    mut stream: BoxedStream,
    kind: u8,
    username: Option<&str>,
    password: &str,
    check: KeyCheck,
) -> Result<BoxedStream, VncError> {
    let bits256 = matches!(kind, RA2_256 | RA2NE_256);
    let random_len = if bits256 { 32 } else { 16 };

    // The server's key.
    let server_bits = stream.read_u32().await?;
    if !(1024..=8192).contains(&server_bits) {
        return Err(fail(format!("a {server_bits}-bit server key")));
    }
    let size = server_bits.div_ceil(8) as usize;
    let mut server_n = vec![0u8; size];
    stream.read_exact(&mut server_n).await?;
    let mut server_e = vec![0u8; size];
    stream.read_exact(&mut server_e).await?;
    let server_blob = key_blob(server_bits, &server_n, &server_e);
    let fingerprint = hash(true, &[&server_blob]);
    let key = ServerKey {
        bits: server_bits,
        sha256: fingerprint.iter().map(|b| format!("{b:02x}")).collect(),
    };
    // Before any password is sent.
    if !check(&key) {
        return Err(VncError::General(crate::client::negotiate::KEY_REJECTED.to_owned()));
    }
    let server_key = Pkcs1PublicEncryptingKey::new(
        PublicEncryptingKey::from_der(&spki(&server_n, &server_e))
            .map_err(|_| fail("the server's key is invalid"))?,
    )
    .map_err(|_| fail("the server's key is invalid"))?;

    // Ours: the same size where aws-lc makes that size, 2048 bits otherwise
    // (the server takes any length).
    let key_size = match server_bits {
        3072 => KeySize::Rsa3072,
        4096 => KeySize::Rsa4096,
        _ => KeySize::Rsa2048,
    };
    let private = PrivateDecryptingKey::generate(key_size).map_err(|_| fail("no key"))?;
    let (client_n, client_e) = components(private.public_key().as_der().map_err(|_| fail("no key"))?.as_ref())?;
    let client_bits = private.key_size_bits() as u32;
    let client_size = private.key_size_bytes();
    let (client_n, client_e) = (padded(&client_n, client_size)?, padded(&client_e, client_size)?);
    let client_blob = key_blob(client_bits, &client_n, &client_e);
    let private = Pkcs1PrivateDecryptingKey::new(private).map_err(|_| fail("no key"))?;
    stream.write_all(&client_blob).await?;

    // Our random, under the server's key.
    let mut client_random = vec![0u8; random_len];
    aws_lc_rs::rand::fill(&mut client_random).map_err(|_| fail("no randomness"))?;
    let mut sealed = vec![0u8; server_key.ciphertext_size()];
    let sealed = server_key
        .encrypt(&client_random, &mut sealed)
        .map_err(|_| fail("could not encrypt"))?;
    let mut message = (sealed.len() as u16).to_be_bytes().to_vec();
    message.extend_from_slice(sealed);
    stream.write_all(&message).await?;
    stream.flush().await?;

    // Theirs, under ours.
    let length = usize::from(stream.read_u16().await?);
    if length != client_size {
        return Err(fail("the server's random is the wrong size"));
    }
    let mut sealed = vec![0u8; length];
    stream.read_exact(&mut sealed).await?;
    let mut opened = vec![0u8; client_size];
    let server_random = private
        .decrypt(&sealed, &mut opened)
        .map_err(|_| fail("could not decrypt the server's random"))?
        .to_vec();
    if server_random.len() != random_len {
        return Err(fail("the server's random is the wrong size"));
    }

    let key_len = random_len;
    let read_key = &hash(bits256, &[&client_random, &server_random])[..key_len];
    let write_key = &hash(bits256, &[&server_random, &client_random])[..key_len];
    let mut reader = Reader {
        direction: Direction::new(read_key)?,
        buffer: Vec::new(),
    };
    let mut writer = Direction::new(write_key)?;

    // Each side proves it saw both keys as sent.
    let ours = hash(bits256, &[&client_blob, &server_blob]);
    stream.write_all(&writer.seal(&ours)?).await?;
    stream.flush().await?;
    let theirs = reader.read(&mut stream, ours.len()).await?;
    if theirs != hash(bits256, &[&server_blob, &client_blob]) {
        return Err(fail("the key exchange didn't check out"));
    }

    let subtype = reader.read(&mut stream, 1).await?[0];
    let username = match subtype {
        USER_PASS => username.unwrap_or_default(),
        PASS => "",
        other => return Err(fail(format!("unknown subtype {other}"))),
    };
    if username.len() > 255 || password.len() > 255 {
        return Err(fail("username or password too long"));
    }
    let mut credentials = vec![username.len() as u8];
    credentials.extend_from_slice(username.as_bytes());
    credentials.push(password.len() as u8);
    credentials.extend_from_slice(password.as_bytes());
    stream.write_all(&writer.seal(&credentials)?).await?;
    stream.flush().await?;

    if matches!(kind, RA2NE | RA2NE_256) {
        // Only the sign-in was encrypted; the result and the session aren't.
        return Ok(stream);
    }
    Ok(pump(stream, reader, writer))
}

/// Carries the encrypted messages between the network and a pipe the rest
/// of the session reads and writes as plain bytes.
fn pump(stream: BoxedStream, mut reader: Reader, mut writer: Direction) -> BoxedStream {
    let (session_end, ra2_end) = tokio::io::duplex(256 * 1024);
    let (mut net_read, mut net_write) = tokio::io::split(stream);
    let (mut plain_read, mut plain_write) = tokio::io::split(ra2_end);
    tokio::spawn(async move {
        // Anything read past the sign-in comes first.
        if !reader.buffer.is_empty() {
            let early = std::mem::take(&mut reader.buffer);
            if plain_write.write_all(&early).await.is_err() {
                return;
            }
        }
        loop {
            if reader.fill(&mut net_read).await.is_err() {
                break;
            }
            let chunk = std::mem::take(&mut reader.buffer);
            if plain_write.write_all(&chunk).await.is_err() {
                break;
            }
        }
    });
    tokio::spawn(async move {
        let mut buffer = vec![0u8; MAX_MESSAGE];
        loop {
            let n = match plain_read.read(&mut buffer).await {
                Ok(0) | Err(_) => break,
                Ok(n) => n,
            };
            let message = match writer.seal(&buffer[..n]) {
                Ok(message) => message,
                Err(_) => break,
            };
            if net_write.write_all(&message).await.is_err() {
                break;
            }
        }
        let _ = net_write.shutdown().await;
    });
    Box::new(session_end)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_raw_key_survives_the_trip_through_der() {
        let private = PrivateDecryptingKey::generate(KeySize::Rsa2048).unwrap();
        let der = private.public_key().as_der().unwrap();
        let (n, e) = components(der.as_ref()).unwrap();
        assert_eq!(n.len(), 257, "a leading zero keeps the modulus positive");
        assert_eq!(spki(&n, &e), der.as_ref());
        assert!(PublicEncryptingKey::from_der(&spki(&padded(&n, 256).unwrap(), &padded(&e, 256).unwrap())).is_ok());
    }

    #[test]
    fn messages_seal_and_open_in_step() {
        for key in [&[3u8; 16][..], &[4u8; 32]] {
            let mut out = Direction::new(key).unwrap();
            let mut back = Direction::new(key).unwrap();
            for text in [&b"hash"[..], b"", &[9u8; 5000]] {
                let message = out.seal(text).unwrap();
                let length = u16::from_be_bytes([message[0], message[1]]);
                let mut body = message[2..message.len() - TAG].to_vec();
                back.open(length, &mut body, &message[message.len() - TAG..]).unwrap();
                assert_eq!(body, text);
            }
            // A flipped bit fails, and the counters must stay in step.
            let mut message = out.seal(b"x").unwrap();
            message[2] ^= 1;
            let mut body = message[2..3].to_vec();
            assert!(back.open(1, &mut body, &message[3..]).is_err());
        }
    }

    #[test]
    fn the_counter_counts_up_little_endian() {
        let mut d = Direction::new(&[0u8; 16]).unwrap();
        d.counter = [0xFF, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        assert_eq!(d.next_nonce()[0], 0xFF);
        assert_eq!(&d.counter[..3], &[0, 0, 1]);
    }
}
