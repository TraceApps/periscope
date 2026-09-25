//! Periscope: Apple Remote Desktop authentication (security type 30), how
//! macOS Screen Sharing signs in with the Mac's own username and password.
//!
//! The server sends a Diffie-Hellman generator, key length, prime and its
//! public key. Both sides derive the shared secret; its MD5 is an AES-128
//! key; the username and password, each null-terminated in a 64-byte field
//! padded with random bytes, are encrypted with it in ECB mode and sent with
//! the client's public key. This is how libvncclient's `HandleARDAuth` and
//! other clients do it.

use aes::cipher::{BlockCipherEncrypt, KeyInit};
use md5::{Digest, Md5};
use num_bigint::BigUint;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::VncError;

/// Each field of the credentials block, terminator included.
const FIELD: usize = 64;

/// Runs the exchange on `stream`, up to (not including) the security result.
pub(crate) async fn authenticate<S>(
    stream: &mut S,
    username: &str,
    password: &str,
) -> Result<(), VncError>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    let generator = stream.read_u16().await?;
    let key_len = usize::from(stream.read_u16().await?);
    // Apple uses 128 bytes; anything wildly different is not this protocol.
    if !(16..=1024).contains(&key_len) {
        return Err(VncError::General(format!(
            "unexpected Apple sign-in key length {key_len}"
        )));
    }
    let mut prime = vec![0u8; key_len];
    stream.read_exact(&mut prime).await?;
    let mut server_public = vec![0u8; key_len];
    stream.read_exact(&mut server_public).await?;

    let mut private = vec![0u8; key_len];
    let mut filler = [0u8; 2 * FIELD];
    getrandom::fill(&mut private).map_err(|e| VncError::General(e.to_string()))?;
    getrandom::fill(&mut filler).map_err(|e| VncError::General(e.to_string()))?;

    let (ciphertext, public) = respond(
        generator,
        &prime,
        &server_public,
        &private,
        username,
        password,
        filler,
    )?;
    stream.write_all(&ciphertext).await?;
    stream.write_all(&public).await?;
    Ok(())
}

/// The client's answer: the encrypted credentials and its public key.
pub(crate) fn respond(
    generator: u16,
    prime: &[u8],
    server_public: &[u8],
    private: &[u8],
    username: &str,
    password: &str,
    filler: [u8; 2 * FIELD],
) -> Result<([u8; 2 * FIELD], Vec<u8>), VncError> {
    let key_len = prime.len();
    let p = BigUint::from_bytes_be(prime);
    if p < BigUint::from(3u8) {
        return Err(VncError::General("bad Apple sign-in prime".to_owned()));
    }
    let g = BigUint::from(generator);
    let x = BigUint::from_bytes_be(private) % &p;
    let public = padded(&g.modpow(&x, &p), key_len);
    let shared = padded(
        &BigUint::from_bytes_be(server_public).modpow(&x, &p),
        key_len,
    );
    let key = Md5::digest(&shared);

    let mut plain = filler;
    put_field(&mut plain[..FIELD], username);
    put_field(&mut plain[FIELD..], password);

    let cipher = aes::Aes128::new_from_slice(&key)
        .map_err(|_| VncError::General("bad Apple sign-in key".to_owned()))?;
    let mut out = plain;
    for block in out.chunks_exact_mut(16) {
        cipher.encrypt_block(block.try_into().expect("16-byte chunks"));
    }
    Ok((out, public))
}

/// `value` null-terminated at the start of `field`, cut to fit.
fn put_field(field: &mut [u8], value: &str) {
    let bytes = value.as_bytes();
    let n = bytes.len().min(field.len() - 1);
    field[..n].copy_from_slice(&bytes[..n]);
    field[n] = 0;
}

/// Big-endian, left-padded with zeros to `len` bytes.
fn padded(n: &BigUint, len: usize) -> Vec<u8> {
    let bytes = n.to_bytes_be();
    let mut out = vec![0u8; len.saturating_sub(bytes.len())];
    out.extend_from_slice(&bytes);
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use aes::cipher::BlockCipherDecrypt;

    /// RFC 2409's 1024-bit MODP group, generator 2: the same size Apple uses.
    const PRIME: &str = "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD1\
        29024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B\
        302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B\
        0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381\
        FFFFFFFFFFFFFFFF";

    #[test]
    fn a_server_recovers_the_credentials() {
        let prime = BigUint::parse_bytes(PRIME.as_bytes(), 16).unwrap();
        let prime_bytes = padded(&prime, 128);
        let g = BigUint::from(2u8);

        // The server's side of the exchange.
        let server_private = BigUint::from_bytes_be(&[7u8; 128]) % &prime;
        let server_public = padded(&g.modpow(&server_private, &prime), 128);

        let (ciphertext, client_public) = respond(
            2,
            &prime_bytes,
            &server_public,
            &[42u8; 128],
            "sam",
            "s3cret pass",
            [0xAAu8; 128],
        )
        .unwrap();
        assert_eq!(client_public.len(), 128);

        let shared = padded(
            &BigUint::from_bytes_be(&client_public).modpow(&server_private, &prime),
            128,
        );
        let cipher = aes::Aes128::new_from_slice(&Md5::digest(&shared)).unwrap();
        let mut plain = ciphertext;
        for block in plain.chunks_exact_mut(16) {
            cipher.decrypt_block(block.try_into().unwrap());
        }
        assert_eq!(&plain[..5], b"sam\0");
        assert_eq!(&plain[64..76], b"s3cret pass\0");
        // The rest is the random filler, not zeros.
        assert_eq!(plain[5], 0xAA);
        assert_eq!(plain[127], 0xAA);
    }

    /// The whole handshake against a pretend Mac: 003.889, Apple's sign-in
    /// only. It turns the credentials down, having checked them, so the
    /// client stops at WrongPassword without needing the rest of a server.
    #[tokio::test]
    async fn a_mac_gets_the_account_over_the_connector() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};

        let (client_io, mut server) = tokio::io::duplex(4096);
        let mac = tokio::spawn(async move {
            server.write_all(b"RFB 003.889\n").await.unwrap();
            let mut version = [0u8; 12];
            server.read_exact(&mut version).await.unwrap();
            assert_eq!(&version, b"RFB 003.008\n");
            server.write_all(&[1, 30]).await.unwrap();
            assert_eq!(server.read_u8().await.unwrap(), 30);

            let prime = BigUint::parse_bytes(PRIME.as_bytes(), 16).unwrap();
            let g = BigUint::from(2u8);
            let y = BigUint::from_bytes_be(&[9u8; 128]) % &prime;
            server.write_u16(2).await.unwrap();
            server.write_u16(128).await.unwrap();
            server.write_all(&padded(&prime, 128)).await.unwrap();
            server
                .write_all(&padded(&g.modpow(&y, &prime), 128))
                .await
                .unwrap();

            let mut ciphertext = [0u8; 128];
            server.read_exact(&mut ciphertext).await.unwrap();
            let mut public = [0u8; 128];
            server.read_exact(&mut public).await.unwrap();
            let shared = padded(&BigUint::from_bytes_be(&public).modpow(&y, &prime), 128);
            let cipher = aes::Aes128::new_from_slice(&Md5::digest(&shared)).unwrap();
            for block in ciphertext.chunks_exact_mut(16) {
                cipher.decrypt_block(block.try_into().unwrap());
            }
            server.write_u32(1).await.unwrap();
            ciphertext
        });

        let result = crate::VncConnector::new(client_io)
            .set_username("sam".to_owned())
            .set_auth_method(async { Ok("hunter2".to_owned()) })
            .add_encoding(crate::VncEncoding::Raw)
            .build()
            .unwrap()
            .try_start()
            .await;
        assert!(matches!(result, Err(VncError::WrongPassword)));
        let plain = mac.await.unwrap();
        assert_eq!(&plain[..5], b"sam\0");
        assert_eq!(&plain[64..72], b"hunter2\0");
    }

    #[test]
    fn long_values_are_cut_to_fit() {
        let mut field = [1u8; 64];
        put_field(&mut field, &"x".repeat(100));
        assert_eq!(field[62], b'x');
        assert_eq!(field[63], 0);
    }
}
