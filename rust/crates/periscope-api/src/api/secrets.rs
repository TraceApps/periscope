//! Password hashing and encryption for the app lock and for backups.
//!
//! Both stretch a short human secret with Argon2id before using it, so a
//! stolen hash or backup file cannot be guessed at the speed of a plain hash.

use anyhow::{Result, anyhow, bail};
use argon2::password_hash::rand_core::{OsRng, RngCore};
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{XChaCha20Poly1305, XNonce};

/// Argon2id for a PIN: OWASP's minimum (19 MiB, two passes), a fraction of a
/// second on a phone. The app lock also rate-limits attempts.
fn pin_hasher() -> Argon2<'static> {
    Argon2::new(
        Algorithm::Argon2id,
        Version::V0x13,
        Params::new(19 * 1024, 2, 1, None).expect("valid Argon2 parameters"),
    )
}

/// Hashes the app lock's PIN into a self-describing PHC string.
pub fn hash_pin(pin: String) -> Result<String> {
    let salt = SaltString::generate(&mut OsRng);
    let hash = pin_hasher()
        .hash_password(pin.as_bytes(), &salt)
        .map_err(|e| anyhow!("{e}"))?;
    Ok(hash.to_string())
}

/// Whether [pin] matches a hash from [hash_pin].
pub fn verify_pin(pin: String, hash: String) -> bool {
    let Ok(parsed) = PasswordHash::new(&hash) else {
        return false;
    };
    pin_hasher()
        .verify_password(pin.as_bytes(), &parsed)
        .is_ok()
}

const MAGIC: &[u8; 4] = b"PSCB";
const FORMAT: u8 = 1;
const SALT_LEN: usize = 16;
const NONCE_LEN: usize = 24;
const HEADER_LEN: usize = 4 + 1 + 12 + SALT_LEN + NONCE_LEN;

/// Encrypts [plaintext] under [password] for a backup file.
///
/// Layout: `PSCB`, format byte, Argon2id memory KiB, passes and lanes (each a
/// little-endian u32), salt, XChaCha20 nonce, then the ciphertext with its
/// Poly1305 tag. The whole header is authenticated, so none of it can be
/// altered without the file failing to open.
pub fn seal_backup(password: String, plaintext: Vec<u8>) -> Result<Vec<u8>> {
    let (m, t, p) = (64 * 1024, 3, 1);
    let mut salt = [0u8; SALT_LEN];
    let mut nonce = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut salt);
    OsRng.fill_bytes(&mut nonce);

    let mut header = Vec::with_capacity(HEADER_LEN);
    header.extend_from_slice(MAGIC);
    header.push(FORMAT);
    for v in [m, t, p] {
        header.extend_from_slice(&u32::to_le_bytes(v));
    }
    header.extend_from_slice(&salt);
    header.extend_from_slice(&nonce);

    let key = derive(&password, &salt, m, t, p)?;
    let cipher = XChaCha20Poly1305::new((&key).into());
    let sealed = cipher
        .encrypt(
            XNonce::from_slice(&nonce),
            Payload {
                msg: &plaintext,
                aad: &header,
            },
        )
        .map_err(|_| anyhow!("encryption failed"))?;
    header.extend_from_slice(&sealed);
    Ok(header)
}

/// Whether [data] looks like a file from [seal_backup].
#[flutter_rust_bridge::frb(sync)]
pub fn is_sealed_backup(data: Vec<u8>) -> bool {
    data.len() > HEADER_LEN && &data[..4] == MAGIC
}

/// Decrypts a file from [seal_backup]. A wrong password and a damaged file
/// fail the same way; the tag cannot tell them apart.
pub fn open_backup(password: String, data: Vec<u8>) -> Result<Vec<u8>> {
    if data.len() <= HEADER_LEN || &data[..4] != MAGIC {
        bail!("not a Periscope backup");
    }
    if data[4] != FORMAT {
        bail!("made by a newer Periscope");
    }
    let word = |i: usize| u32::from_le_bytes(data[5 + i * 4..9 + i * 4].try_into().unwrap());
    let (m, t, p) = (word(0), word(1), word(2));
    // A crafted header could ask for gigabytes; nothing Periscope writes
    // comes near this.
    if m > 1024 * 1024 || t > 16 || p > 8 {
        bail!("not a Periscope backup");
    }
    let salt = &data[17..17 + SALT_LEN];
    let nonce = &data[17 + SALT_LEN..HEADER_LEN];
    let key = derive(&password, salt, m, t, p)?;
    let cipher = XChaCha20Poly1305::new((&key).into());
    cipher
        .decrypt(
            XNonce::from_slice(nonce),
            Payload {
                msg: &data[HEADER_LEN..],
                aad: &data[..HEADER_LEN],
            },
        )
        .map_err(|_| anyhow!("wrong password"))
}

fn derive(password: &str, salt: &[u8], m: u32, t: u32, p: u32) -> Result<[u8; 32]> {
    let params = Params::new(m, t, p, Some(32)).map_err(|e| anyhow!("{e}"))?;
    let mut key = [0u8; 32];
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
        .hash_password_into(password.as_bytes(), salt, &mut key)
        .map_err(|e| anyhow!("{e}"))?;
    Ok(key)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pin_round_trip() {
        let h = hash_pin("2468".into()).unwrap();
        assert!(h.starts_with("$argon2id$"));
        assert!(verify_pin("2468".into(), h.clone()));
        assert!(!verify_pin("2469".into(), h.clone()));
        assert!(!verify_pin("2468".into(), "garbage".into()));
    }

    #[test]
    fn backup_round_trip() {
        let sealed = seal_backup("correct horse".into(), b"hosts".to_vec()).unwrap();
        assert!(is_sealed_backup(sealed.clone()));
        assert_eq!(
            open_backup("correct horse".into(), sealed.clone()).unwrap(),
            b"hosts"
        );
        assert!(open_backup("wrong".into(), sealed.clone()).is_err());
    }

    #[test]
    fn tampered_header_fails() {
        let mut sealed = seal_backup("pw".into(), b"x".to_vec()).unwrap();
        sealed[20] ^= 1; // inside the salt
        assert!(open_backup("pw".into(), sealed).is_err());
    }

    #[test]
    fn rejects_other_files() {
        assert!(!is_sealed_backup(b"[{\"id\":1}]".to_vec()));
        assert!(open_backup("pw".into(), b"[]".to_vec()).is_err());
    }
}
