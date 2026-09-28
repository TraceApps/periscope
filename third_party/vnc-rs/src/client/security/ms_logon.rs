//! Periscope: UltraVNC's MS-Logon II (security type 113), which signs in
//! with a Windows account. A 64-bit Diffie-Hellman exchange makes a DES key,
//! which encrypts the username and password (DES-CBC with the key as its IV,
//! libvncclient's `rfbClientEncryptBytes2`). Weak by today's standards, and
//! the session after it isn't encrypted; libvncclient warns the same.

use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

use crate::VncError;

pub(crate) async fn authenticate<S>(
    stream: &mut S,
    username: &str,
    password: &str,
) -> Result<(), VncError>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    let generator = stream.read_u64().await?;
    let modulus = stream.read_u64().await?;
    let theirs = stream.read_u64().await?;
    if modulus < 2 {
        return Err(VncError::General("MS-Logon: a bad modulus".to_owned()));
    }
    let mut random = [0u8; 8];
    aws_lc_rs::rand::fill(&mut random)
        .map_err(|_| VncError::General("MS-Logon: no randomness".to_owned()))?;
    let private = u64::from_be_bytes(random);
    let ours = pow_mod(generator, private, modulus);
    let key = pow_mod(theirs, private, modulus).to_be_bytes();

    let mut user = [0u8; 256];
    fill(&mut user, username);
    let mut pass = [0u8; 64];
    fill(&mut pass, password);
    encrypt(&mut user, &key);
    encrypt(&mut pass, &key);

    let mut message = ours.to_be_bytes().to_vec();
    message.extend_from_slice(&user);
    message.extend_from_slice(&pass);
    stream.write_all(&message).await?;
    Ok(())
}

/// Zero-padded, and at least one zero at the end, as strncpy leaves it.
fn fill(field: &mut [u8], text: &str) {
    let bytes = text.as_bytes();
    let n = bytes.len().min(field.len() - 1);
    field[..n].copy_from_slice(&bytes[..n]);
}

fn pow_mod(base: u64, mut exponent: u64, modulus: u64) -> u64 {
    let modulus = u128::from(modulus);
    let mut base = u128::from(base) % modulus;
    let mut result = 1u128 % modulus;
    while exponent > 0 {
        if exponent & 1 == 1 {
            result = result * base % modulus;
        }
        base = base * base % modulus;
        exponent >>= 1;
    }
    result as u64
}

/// DES-CBC with the key as the IV, and the key's bits reversed in each byte
/// as VNC's DES has them.
fn encrypt(buffer: &mut [u8], key: &[u8; 8]) {
    let des_key = key.map(u8::reverse_bits);
    let mut previous = *key;
    for block in buffer.chunks_exact_mut(8) {
        for (b, p) in block.iter_mut().zip(previous) {
            *b ^= p;
        }
        let sealed = super::des::encrypt(block, &des_key);
        block.copy_from_slice(&sealed);
        previous.copy_from_slice(block);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(s: &str) -> Vec<u8> {
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }

    /// From libvncclient 0.9.15's own `rfbClientEncryptBytes2`, called
    /// from C with these inputs.
    #[test]
    fn encrypts_as_libvncclient_does() {
        let key = [0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef];
        let mut user = [0u8; 256];
        fill(&mut user, "periscope");
        encrypt(&mut user, &key);
        assert_eq!(user.to_vec(), hex("e347bd2eb0bd18432daadb852eb667567725b462d183f093c252cb8a7266e3bc35d8e68e144270d0d71d10e82c028924684a8cb38d6cad2ea2c03141d88e1d8e55af96d6c942637d1d8e99714deead589aa5fb2051669eadebffa56d5cfe731994b33f6866094e60420a4eb949de79fac50244e0fee9648d24ef9c089e4c7cd12ede953cc175e3ddb5c7cfc83163a7a90e5dcc2f9800918c7021bde1bfdc27b3614f40cde964f9ca6342f5b73b4b377e74f9b6f99bead5bfd590676349149f3f5aaff9fcfad092c903f361b30807fc06660fb1abc6359a9b65bf1ca3c288a83edce827ff2946f2e15568a34c1b4d1c3c68d66added6cd15138b09b1bd8bacbb2"));
        let mut pass = [0u8; 64];
        fill(&mut pass, "hunter2");
        encrypt(&mut pass, &key);
        assert_eq!(pass.to_vec(), hex("8f7e09216cd3efe0a6fed7913807713bc789360507ff2d3a2337979a8de31b507ece9b949d96310b63ae113f094de28053665297cb0af4a9cb67c44aa7065a86"));
    }

    /// A stand-in UltraVNC server: its half of the exchange, then the
    /// account decrypted with the key it arrives at.
    #[tokio::test]
    async fn the_server_reads_the_account_back() {
        let (mut client, mut server) = tokio::io::duplex(1024);
        let (generator, modulus, private) = (5u64, 0xFFFF_FFFF_FFFF_FFC5, 0x1234_5678_9ABC);
        let server_side = tokio::spawn(async move {
            server.write_u64(generator).await.unwrap();
            server.write_u64(modulus).await.unwrap();
            server.write_u64(pow_mod(generator, private, modulus)).await.unwrap();
            let theirs = server.read_u64().await.unwrap();
            let key = pow_mod(theirs, private, modulus).to_be_bytes();
            let mut user = [0u8; 256];
            server.read_exact(&mut user).await.unwrap();
            let mut pass = [0u8; 64];
            server.read_exact(&mut pass).await.unwrap();
            (decrypt(&user, &key), decrypt(&pass, &key))
        });
        authenticate(&mut client, "DOMAIN\\alice", "correct horse").await.unwrap();
        let (user, pass) = server_side.await.unwrap();
        assert!(user.starts_with(b"DOMAIN\\alice\0"));
        assert!(pass.starts_with(b"correct horse\0"));
    }

    fn decrypt(buffer: &[u8], key: &[u8; 8]) -> Vec<u8> {
        let des_key = key.map(u8::reverse_bits);
        let mut previous = key.to_vec();
        let mut out = Vec::new();
        for block in buffer.chunks_exact(8) {
            let plain = super::super::des::decrypt(block, &des_key);
            out.extend(plain.iter().zip(&previous).map(|(a, b)| a ^ b));
            previous = block.to_vec();
        }
        out
    }

    #[test]
    fn modular_powers() {
        assert_eq!(pow_mod(4, 13, 497), 445);
        assert_eq!(pow_mod(u64::MAX, u64::MAX, u64::MAX - 58), pow_mod(58, u64::MAX, u64::MAX - 58));
        assert_eq!(pow_mod(7, 0, 13), 1);
    }
}
