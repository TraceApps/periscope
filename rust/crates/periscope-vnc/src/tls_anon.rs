//! Anonymous TLS 1.2 for VeNCrypt's TLSNone/TLSVnc/TLSPlain and the older
//! TLS security type: what TigerVNC offers out of the box, and what
//! libvncserver and QEMU offer without a certificate.
//!
//! rustls (rightly) has no anonymous cipher suites, so this is a small TLS
//! 1.2 client for exactly two: `TLS_DH_anon_WITH_AES_128_GCM_SHA256` and
//! `TLS_DH_anon_WITH_AES_256_GCM_SHA384` (RFC 5246, 5288), with the extended
//! master secret (RFC 7627) when the server has it. All cryptography is
//! aws-lc's. Anonymous TLS keeps what's said private from anyone listening,
//! but doesn't prove who the server is; the session says so.
//!
//! Once the handshake is done, two tasks carry the records, and the VNC
//! session reads and writes plain bytes through a pipe.

use aws_lc_rs::aead::{AES_128_GCM, AES_256_GCM, Aad, LessSafeKey, Nonce, UnboundKey};
use aws_lc_rs::digest;
use aws_lc_rs::hmac;
use aws_lc_rs::rand::{SecureRandom, SystemRandom};
use num_bigint::BigUint;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWriteExt};
use vnc::{BoxedStream, VncError};

const DH_ANON_AES_128_GCM_SHA256: u16 = 0x00A6;
const DH_ANON_AES_256_GCM_SHA384: u16 = 0x00A7;
const EXTENDED_MASTER_SECRET: u16 = 0x0017;
const RENEGOTIATION_INFO: u16 = 0xFF01;

const CHANGE_CIPHER_SPEC: u8 = 20;
const ALERT: u8 = 21;
const HANDSHAKE: u8 = 22;
const APPLICATION_DATA: u8 = 23;

const SERVER_HELLO: u8 = 2;
const SERVER_KEY_EXCHANGE: u8 = 12;
const SERVER_HELLO_DONE: u8 = 14;
const CLIENT_KEY_EXCHANGE: u8 = 16;
const FINISHED: u8 = 20;
const CLIENT_HELLO: u8 = 1;

const TLS12: [u8; 2] = [3, 3];
const MAX_PLAINTEXT: usize = 16 * 1024;
const MAX_CIPHERTEXT: usize = MAX_PLAINTEXT + 2048;
const TAG: usize = 16;
const EXPLICIT_NONCE: usize = 8;

fn fail(message: impl Into<String>) -> VncError {
    VncError::General(format!("anonymous TLS: {}", message.into()))
}

#[derive(Clone, Copy)]
struct Suite {
    id: u16,
    key_len: usize,
    hash: &'static digest::Algorithm,
    hmac: hmac::Algorithm,
}

impl Suite {
    fn for_id(id: u16) -> Option<Self> {
        match id {
            DH_ANON_AES_128_GCM_SHA256 => Some(Self {
                id,
                key_len: 16,
                hash: &digest::SHA256,
                hmac: hmac::HMAC_SHA256,
            }),
            DH_ANON_AES_256_GCM_SHA384 => Some(Self {
                id,
                key_len: 32,
                hash: &digest::SHA384,
                hmac: hmac::HMAC_SHA384,
            }),
            _ => None,
        }
    }

    fn aead(&self, key: &[u8]) -> Result<LessSafeKey, VncError> {
        let algorithm = if self.key_len == 16 {
            &AES_128_GCM
        } else {
            &AES_256_GCM
        };
        UnboundKey::new(algorithm, key)
            .map(LessSafeKey::new)
            .map_err(|_| fail("bad key"))
    }
}

/// TLS 1.2's PRF (RFC 5246 section 5): P_hash of the suite's hash.
fn prf(suite: &Suite, secret: &[u8], label: &[u8], seed: &[u8], len: usize) -> Vec<u8> {
    let key = hmac::Key::new(suite.hmac, secret);
    let mut label_seed = label.to_vec();
    label_seed.extend_from_slice(seed);
    let mut out = Vec::with_capacity(len);
    let mut a = hmac::sign(&key, &label_seed).as_ref().to_vec();
    while out.len() < len {
        let mut input = a.clone();
        input.extend_from_slice(&label_seed);
        out.extend_from_slice(hmac::sign(&key, &input).as_ref());
        a = hmac::sign(&key, &a).as_ref().to_vec();
    }
    out.truncate(len);
    out
}

/// One direction's record protection.
struct Protection {
    key: LessSafeKey,
    iv: [u8; 4],
    sequence: u64,
}

impl Protection {
    fn seal(&mut self, content_type: u8, plaintext: &[u8]) -> Result<Vec<u8>, VncError> {
        let explicit = self.sequence.to_be_bytes();
        let nonce = self.nonce(explicit);
        let aad = self.aad(content_type, plaintext.len());
        let mut body = plaintext.to_vec();
        let tag = self
            .key
            .seal_in_place_separate_tag(nonce, Aad::from(aad), &mut body)
            .map_err(|_| fail("could not encrypt"))?;
        self.sequence += 1;
        let length = EXPLICIT_NONCE + body.len() + TAG;
        let mut record = Vec::with_capacity(5 + length);
        record.push(content_type);
        record.extend_from_slice(&TLS12);
        record.extend_from_slice(&(length as u16).to_be_bytes());
        record.extend_from_slice(&explicit);
        record.extend_from_slice(&body);
        record.extend_from_slice(tag.as_ref());
        Ok(record)
    }

    fn open(&mut self, content_type: u8, fragment: &[u8]) -> Result<Vec<u8>, VncError> {
        if fragment.len() < EXPLICIT_NONCE + TAG {
            return Err(fail("record too short"));
        }
        let mut explicit = [0u8; 8];
        explicit.copy_from_slice(&fragment[..EXPLICIT_NONCE]);
        let nonce = self.nonce(explicit);
        let aad = self.aad(content_type, fragment.len() - EXPLICIT_NONCE - TAG);
        let mut body = fragment[EXPLICIT_NONCE..].to_vec();
        let plain_len = self
            .key
            .open_in_place(nonce, Aad::from(aad), &mut body)
            .map_err(|_| fail("a record failed to decrypt"))?
            .len();
        body.truncate(plain_len);
        self.sequence += 1;
        Ok(body)
    }

    fn nonce(&self, explicit: [u8; 8]) -> Nonce {
        let mut nonce = [0u8; 12];
        nonce[..4].copy_from_slice(&self.iv);
        nonce[4..].copy_from_slice(&explicit);
        Nonce::assume_unique_for_key(nonce)
    }

    fn aad(&self, content_type: u8, length: usize) -> [u8; 13] {
        let mut aad = [0u8; 13];
        aad[..8].copy_from_slice(&self.sequence.to_be_bytes());
        aad[8] = content_type;
        aad[9..11].copy_from_slice(&TLS12);
        aad[11..].copy_from_slice(&(length as u16).to_be_bytes());
        aad
    }
}

async fn read_record<S: AsyncRead + Unpin>(stream: &mut S) -> Result<(u8, Vec<u8>), VncError> {
    let mut header = [0u8; 5];
    stream.read_exact(&mut header).await?;
    let length = usize::from(u16::from_be_bytes([header[3], header[4]]));
    if length > MAX_CIPHERTEXT {
        return Err(fail("record too long"));
    }
    let mut fragment = vec![0u8; length];
    stream.read_exact(&mut fragment).await?;
    Ok((header[0], fragment))
}

fn plain_record(content_type: u8, version: [u8; 2], body: &[u8]) -> Vec<u8> {
    let mut record = vec![content_type, version[0], version[1]];
    record.extend_from_slice(&(body.len() as u16).to_be_bytes());
    record.extend_from_slice(body);
    record
}

fn handshake_message(kind: u8, body: &[u8]) -> Vec<u8> {
    let mut message = vec![kind];
    message.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
    message.extend_from_slice(body);
    message
}

fn alert_error(fragment: &[u8]) -> VncError {
    match fragment {
        [_, 40] => fail("the server refused the handshake (no cipher suite in common)"),
        [_, description] => fail(format!("the server sent alert {description}")),
        _ => fail("the server sent an alert"),
    }
}

/// Reads handshake messages until one arrives, keeping unencrypted records'
/// leftovers between calls.
struct HandshakeReader {
    buffer: Vec<u8>,
}

impl HandshakeReader {
    async fn next<S: AsyncRead + Unpin>(
        &mut self,
        stream: &mut S,
        mut decrypt: Option<&mut Protection>,
    ) -> Result<(u8, Vec<u8>), VncError> {
        loop {
            if self.buffer.len() >= 4 {
                let length = u32::from_be_bytes([0, self.buffer[1], self.buffer[2], self.buffer[3]])
                    as usize;
                if length > 64 * 1024 {
                    return Err(fail("handshake message too long"));
                }
                if self.buffer.len() >= 4 + length {
                    let message: Vec<u8> = self.buffer.drain(..4 + length).collect();
                    return Ok((message[0], message));
                }
            }
            let (content_type, fragment) = read_record(stream).await?;
            let fragment = match decrypt.as_deref_mut() {
                Some(protection) => protection.open(content_type, &fragment)?,
                None => fragment,
            };
            match content_type {
                HANDSHAKE => self.buffer.extend_from_slice(&fragment),
                ALERT => return Err(alert_error(&fragment)),
                other => return Err(fail(format!("unexpected record type {other}"))),
            }
        }
    }
}

/// A tiny reader over a handshake message's body.
struct Fields<'a>(&'a [u8]);

impl<'a> Fields<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], VncError> {
        if self.0.len() < n {
            return Err(fail("handshake message truncated"));
        }
        let (head, rest) = self.0.split_at(n);
        self.0 = rest;
        Ok(head)
    }
    fn u8(&mut self) -> Result<u8, VncError> {
        Ok(self.take(1)?[0])
    }
    fn u16(&mut self) -> Result<u16, VncError> {
        let b = self.take(2)?;
        Ok(u16::from_be_bytes([b[0], b[1]]))
    }
    fn vec8(&mut self) -> Result<&'a [u8], VncError> {
        let n = usize::from(self.u8()?);
        self.take(n)
    }
    fn vec16(&mut self) -> Result<&'a [u8], VncError> {
        let n = usize::from(self.u16()?);
        self.take(n)
    }
}

struct ServerHello {
    random: [u8; 32],
    suite: Suite,
    extended_master_secret: bool,
}

fn parse_server_hello(body: &[u8]) -> Result<ServerHello, VncError> {
    let mut f = Fields(body);
    if f.take(2)? != TLS12 {
        return Err(fail("the server doesn't speak TLS 1.2"));
    }
    let mut random = [0u8; 32];
    random.copy_from_slice(f.take(32)?);
    f.vec8()?; // session id
    let suite = Suite::for_id(f.u16()?).ok_or_else(|| fail("the server chose a suite not offered"))?;
    if f.u8()? != 0 {
        return Err(fail("the server chose compression"));
    }
    let mut extended_master_secret = false;
    if !f.0.is_empty() {
        let mut extensions = Fields(f.vec16()?);
        while !extensions.0.is_empty() {
            let kind = extensions.u16()?;
            let data = extensions.vec16()?;
            match kind {
                EXTENDED_MASTER_SECRET => extended_master_secret = true,
                RENEGOTIATION_INFO if data != [0] => {
                    return Err(fail("bad renegotiation info"));
                }
                _ => {}
            }
        }
    }
    Ok(ServerHello {
        random,
        suite,
        extended_master_secret,
    })
}

/// The server's Diffie-Hellman group and share, checked for sanity: a group
/// too small to be safe, or a share that forces the secret, is refused.
fn parse_dh_params(body: &[u8]) -> Result<(BigUint, BigUint, BigUint), VncError> {
    let mut f = Fields(body);
    let p = BigUint::from_bytes_be(f.vec16()?);
    let g = BigUint::from_bytes_be(f.vec16()?);
    let ys = BigUint::from_bytes_be(f.vec16()?);
    let bits = p.bits();
    if !(1024..=8192).contains(&bits) {
        return Err(fail(format!("a {bits}-bit Diffie-Hellman group")));
    }
    let one = BigUint::from(1u8);
    let p_minus_one = &p - &one;
    if g <= one || g >= p_minus_one || ys <= one || ys >= p_minus_one {
        return Err(fail("bad Diffie-Hellman values"));
    }
    Ok((p, g, ys))
}

fn random<const N: usize>() -> Result<[u8; N], VncError> {
    let mut bytes = [0u8; N];
    SystemRandom::new()
        .fill(&mut bytes)
        .map_err(|_| fail("no randomness"))?;
    Ok(bytes)
}

fn client_hello(random: &[u8; 32]) -> Vec<u8> {
    let mut body = TLS12.to_vec();
    body.extend_from_slice(random);
    body.push(0); // no session id
    let suites = [DH_ANON_AES_256_GCM_SHA384, DH_ANON_AES_128_GCM_SHA256];
    body.extend_from_slice(&((suites.len() * 2) as u16).to_be_bytes());
    for suite in suites {
        body.extend_from_slice(&suite.to_be_bytes());
    }
    body.extend_from_slice(&[1, 0]); // null compression only
    let extensions = [
        // Extended master secret, empty.
        0x00, 0x17, 0x00, 0x00, //
        // Renegotiation info, empty (a new connection).
        0xFF, 0x01, 0x00, 0x01, 0x00, //
        // Supported groups: the RFC 7919 ones, ffdhe2048, 3072 and 4096.
        // Current GnuTLS (TigerVNC) has no Diffie-Hellman parameters of
        // its own and only offers these when a client names them.
        0x00, 0x0A, 0x00, 0x08, 0x00, 0x06, 0x01, 0x00, 0x01, 0x01, 0x01, 0x02,
    ];
    body.extend_from_slice(&(extensions.len() as u16).to_be_bytes());
    body.extend_from_slice(&extensions);
    handshake_message(CLIENT_HELLO, &body)
}

/// Runs the handshake on `stream`, then hands back a stream that reads and
/// writes plain bytes through it.
pub(crate) async fn connect(mut stream: BoxedStream) -> Result<BoxedStream, VncError> {
    let client_random = random::<32>()?;
    let hello = client_hello(&client_random);
    // The first record says TLS 1.0, as clients do for the oldest servers.
    stream.write_all(&plain_record(HANDSHAKE, [3, 1], &hello)).await?;
    let mut transcript = hello;

    let mut reader = HandshakeReader { buffer: Vec::new() };
    let (kind, message) = reader.next(&mut stream, None).await?;
    if kind != SERVER_HELLO {
        return Err(fail(format!("expected ServerHello, got {kind}")));
    }
    let hello = parse_server_hello(&message[4..])?;
    transcript.extend_from_slice(&message);
    let suite = hello.suite;

    let (kind, message) = reader.next(&mut stream, None).await?;
    if kind != SERVER_KEY_EXCHANGE {
        // A certificate here means the server isn't anonymous after all.
        return Err(fail(format!("expected ServerKeyExchange, got {kind}")));
    }
    let (p, g, ys) = parse_dh_params(&message[4..])?;
    transcript.extend_from_slice(&message);

    let (kind, message) = reader.next(&mut stream, None).await?;
    if kind != SERVER_HELLO_DONE {
        return Err(fail(format!("expected ServerHelloDone, got {kind}")));
    }
    transcript.extend_from_slice(&message);

    // Our share, and the shared secret (leading zero bytes dropped, as TLS
    // says for Diffie-Hellman).
    let x = BigUint::from_bytes_be(&random::<64>()?);
    let yc = g.modpow(&x, &p);
    let shared = ys.modpow(&x, &p).to_bytes_be();
    let yc = yc.to_bytes_be();
    let mut exchange = (yc.len() as u16).to_be_bytes().to_vec();
    exchange.extend_from_slice(&yc);
    let exchange = handshake_message(CLIENT_KEY_EXCHANGE, &exchange);
    transcript.extend_from_slice(&exchange);

    let master = if hello.extended_master_secret {
        let session_hash = digest::digest(suite.hash, &transcript);
        prf(&suite, &shared, b"extended master secret", session_hash.as_ref(), 48)
    } else {
        let mut seed = client_random.to_vec();
        seed.extend_from_slice(&hello.random);
        prf(&suite, &shared, b"master secret", &seed, 48)
    };
    let mut seed = hello.random.to_vec();
    seed.extend_from_slice(&client_random);
    let keys = prf(&suite, &master, b"key expansion", &seed, 2 * suite.key_len + 8);
    let (client_key, rest) = keys.split_at(suite.key_len);
    let (server_key, ivs) = rest.split_at(suite.key_len);
    let mut write = Protection {
        key: suite.aead(client_key)?,
        iv: ivs[..4].try_into().unwrap(),
        sequence: 0,
    };
    let mut read = Protection {
        key: suite.aead(server_key)?,
        iv: ivs[4..8].try_into().unwrap(),
        sequence: 0,
    };

    let verify = prf(
        &suite,
        &master,
        b"client finished",
        digest::digest(suite.hash, &transcript).as_ref(),
        12,
    );
    let finished = handshake_message(FINISHED, &verify);
    let mut flight = plain_record(HANDSHAKE, TLS12, &exchange);
    flight.extend(plain_record(CHANGE_CIPHER_SPEC, TLS12, &[1]));
    flight.extend(write.seal(HANDSHAKE, &finished)?);
    stream.write_all(&flight).await?;
    stream.flush().await?;
    transcript.extend_from_slice(&finished);

    // The server's ChangeCipherSpec, then its Finished, encrypted.
    let (content_type, fragment) = read_record(&mut stream).await?;
    match content_type {
        CHANGE_CIPHER_SPEC if fragment == [1] => {}
        ALERT => return Err(alert_error(&fragment)),
        other => return Err(fail(format!("expected ChangeCipherSpec, got {other}"))),
    }
    let (kind, message) = reader.next(&mut stream, Some(&mut read)).await?;
    let expected = prf(
        &suite,
        &master,
        b"server finished",
        digest::digest(suite.hash, &transcript).as_ref(),
        12,
    );
    if kind != FINISHED || message[4..] != expected[..] {
        return Err(fail("the server's Finished didn't check out"));
    }
    tracing::info!("anonymous TLS up (suite {:#06x})", suite.id);
    Ok(pump(stream, read, write))
}

/// Carries records between the network and a pipe the session uses.
fn pump(stream: BoxedStream, mut read: Protection, mut write: Protection) -> BoxedStream {
    let (session_end, tls_end) = tokio::io::duplex(256 * 1024);
    let (mut net_read, mut net_write) = tokio::io::split(stream);
    let (mut plain_read, mut plain_write) = tokio::io::split(tls_end);

    tokio::spawn(async move {
        loop {
            let (content_type, fragment) = match read_record(&mut net_read).await {
                Ok(record) => record,
                Err(_) => break,
            };
            let plain = match read.open(content_type, &fragment) {
                Ok(plain) => plain,
                Err(e) => {
                    tracing::warn!("{e}");
                    break;
                }
            };
            match content_type {
                APPLICATION_DATA => {
                    if plain_write.write_all(&plain).await.is_err() {
                        break;
                    }
                }
                // close_notify, or anything fatal: the connection is over.
                ALERT => break,
                // A renegotiation request; declined by ignoring it.
                HANDSHAKE => {}
                _ => break,
            }
        }
        // Dropping the pipe's writer ends the session's reads.
    });

    tokio::spawn(async move {
        let mut buffer = vec![0u8; MAX_PLAINTEXT];
        loop {
            let n = match plain_read.read(&mut buffer).await {
                Ok(0) | Err(_) => break,
                Ok(n) => n,
            };
            let record = match write.seal(APPLICATION_DATA, &buffer[..n]) {
                Ok(record) => record,
                Err(_) => break,
            };
            if net_write.write_all(&record).await.is_err() {
                break;
            }
        }
        if let Ok(alert) = write.seal(ALERT, &[1, 0]) {
            let _ = net_write.write_all(&alert).await;
        }
        let _ = net_write.shutdown().await;
    });

    Box::new(session_end)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// RFC 5246 has no official PRF vectors; these are the widely used ones
    /// from the IETF TLS list (P_SHA256, 100 bytes).
    #[test]
    fn prf_sha256_matches_the_published_vector() {
        let suite = Suite::for_id(DH_ANON_AES_128_GCM_SHA256).unwrap();
        let secret = hex("9bbe436ba940f017b17652849a71db35");
        let seed = hex("a0ba9f936cda311827a6f796ffd5198c");
        let out = prf(&suite, &secret, b"test label", &seed, 100);
        assert_eq!(
            out,
            hex(
                "e3f229ba727be17b8d122620557cd453c2aab21d07c3d495329b52d4e61edb5a6b301791e90d35c9c9a46b4e14baf9af0fa022f7077def17abfd3797c0564bab4fbc91666e9def9b97fce34f796789baa48082d122ee42c5a72e5a5110fff70187347b66"
            )
        );
    }

    #[test]
    fn records_seal_and_open_both_ways() {
        let suite = Suite::for_id(DH_ANON_AES_256_GCM_SHA384).unwrap();
        let key = [7u8; 32];
        let mut sender = Protection {
            key: suite.aead(&key).unwrap(),
            iv: [1, 2, 3, 4],
            sequence: 0,
        };
        let mut receiver = Protection {
            key: suite.aead(&key).unwrap(),
            iv: [1, 2, 3, 4],
            sequence: 0,
        };
        for text in [&b"RFB 003.008\n"[..], b"", &[0xAB; 1000]] {
            let record = sender.seal(APPLICATION_DATA, text).unwrap();
            assert_eq!(receiver.open(APPLICATION_DATA, &record[5..]).unwrap(), text);
        }
        // A flipped bit fails, and so does a record played twice.
        let record = sender.seal(APPLICATION_DATA, b"x").unwrap();
        let mut flipped = record.clone();
        flipped[20] ^= 1;
        assert!(receiver.open(APPLICATION_DATA, &flipped[5..]).is_err());
        assert_eq!(receiver.open(APPLICATION_DATA, &record[5..]).unwrap(), b"x");
        assert!(receiver.open(APPLICATION_DATA, &record[5..]).is_err());
    }

    #[test]
    fn weak_or_degenerate_groups_are_refused() {
        let param = |bytes: &[u8]| {
            let mut v = (bytes.len() as u16).to_be_bytes().to_vec();
            v.extend_from_slice(bytes);
            v
        };
        let p512 = [0xFFu8; 64];
        let p2048 = [0xFFu8; 256];
        let mut body = param(&p512);
        body.extend(param(&[2]));
        body.extend(param(&[5]));
        assert!(parse_dh_params(&body).is_err(), "512-bit group");
        let mut body = param(&p2048);
        body.extend(param(&[2]));
        body.extend(param(&[1]));
        assert!(parse_dh_params(&body).is_err(), "share of 1");
        let mut body = param(&p2048);
        body.extend(param(&[2]));
        body.extend(param(&[5]));
        assert!(parse_dh_params(&body).is_ok());
    }

    fn hex(s: &str) -> Vec<u8> {
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }
}
