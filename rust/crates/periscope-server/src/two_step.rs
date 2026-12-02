//! Two-step verification: after the password, a code from an
//! authenticator app (TOTP, RFC 6238: six digits, a new one every 30
//! seconds, from a secret the app and the server share). Turned on from
//! Account, once a code from the app checks out; ten recovery codes come
//! with it, each good once, for a lost phone. An admin can turn it off for
//! someone locked out.
//!
//! A code is good for its 30 seconds and one either side (clocks drift),
//! and only once: the step last used is kept, and a code from it or before
//! is turned away. Wrong codes count as wrong passwords do (auth::login).

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use hmac::{Hmac, Mac};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, matches, now};
use crate::devices::{readable_token, secret_hash};

/// Seconds each code lasts.
const PERIOD: i64 = 30;

/// Recovery codes given at a time.
const RECOVERY_CODES: usize = 10;

/// How long a setup started waits for its first code.
const SETUP_FOR: Duration = Duration::from_secs(15 * 60);

/// Setups started and not yet confirmed: the secret, by user.
#[derive(Default)]
pub struct Pending(Mutex<HashMap<i64, (Vec<u8>, Instant)>>);

/// The code for [secret] in 30-second [step] (RFC 4226's truncation).
fn code_at(secret: &[u8], step: i64) -> u32 {
    let mut mac = Hmac::<sha1::Sha1>::new_from_slice(secret).expect("any key length");
    mac.update(&step.to_be_bytes());
    let h = mac.finalize().into_bytes();
    let at = (h[19] & 0x0f) as usize;
    let n = u32::from_be_bytes([h[at] & 0x7f, h[at + 1], h[at + 2], h[at + 3]]);
    n % 1_000_000
}

/// The step [code] belongs to, if it's right for [secret] at [time] (or a
/// step either side) and newer than [last]; None otherwise.
fn check(secret: &[u8], code: &str, time: i64, last: i64) -> Option<i64> {
    let digits: String = code.chars().filter(|c| !c.is_whitespace()).collect();
    if digits.len() != 6 || !digits.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let wanted: u32 = digits.parse().ok()?;
    let now = time / PERIOD;
    (now - 1..=now + 1).find(|&step| step > last && code_at(secret, step) == wanted)
}

const BASE32: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

fn base32(bytes: &[u8]) -> String {
    let mut out = String::new();
    let (mut buffer, mut bits) = (0u32, 0);
    for &b in bytes {
        buffer = (buffer << 8) | u32::from(b);
        bits += 8;
        while bits >= 5 {
            out.push(BASE32[((buffer >> (bits - 5)) & 31) as usize] as char);
            bits -= 5;
        }
    }
    if bits > 0 {
        out.push(BASE32[((buffer << (5 - bits)) & 31) as usize] as char);
    }
    out
}

fn unbase32(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    let (mut buffer, mut bits) = (0u32, 0);
    for c in text.bytes() {
        let v = BASE32.iter().position(|&b| b == c)? as u32;
        buffer = (buffer << 5) | v;
        bits += 5;
        if bits >= 8 {
            out.push((buffer >> (bits - 8)) as u8);
            bits -= 8;
        }
    }
    Some(out)
}

/// A recovery code as typed, the way it's kept: capitals, no dash or
/// spaces, hashed.
fn recovery_hash(code: &str) -> String {
    let plain: String = code
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    secret_hash(&plain)
}

/// New recovery codes for [user], replacing any before; shown this once.
fn new_recovery_codes(db: &Connection, user: i64) -> rusqlite::Result<Vec<String>> {
    db.execute("DELETE FROM recovery_codes WHERE user_id = ?1", params![user])?;
    let codes: Vec<String> = (0..RECOVERY_CODES).map(|_| readable_token(2)).collect();
    for c in &codes {
        db.execute(
            "INSERT INTO recovery_codes (user_id, code) VALUES (?1, ?2)",
            params![user, recovery_hash(c)],
        )?;
    }
    Ok(codes)
}

/// Whether [user] has it on.
pub fn is_on(db: &Connection, user: i64) -> bool {
    db.query_row("SELECT totp_secret IS NOT NULL FROM users WHERE id = ?1", params![user], |r| r.get(0))
        .unwrap_or(false)
}

/// How signing in goes past the password.
pub enum Second {
    /// Not on for them: in.
    NotOn,
    /// On, and no code given: ask.
    Needed,
    Wrong,
    /// In, with a code from the app, or a recovery code (now used up).
    Passed { recovery: bool },
}

/// The second step for [user], with the [code] they gave, if any.
pub fn sign_in(db: &Connection, user: i64, code: Option<&str>) -> rusqlite::Result<Second> {
    let Some((secret, last)): Option<(String, i64)> = db
        .query_row(
            "SELECT totp_secret, totp_step FROM users WHERE id = ?1 AND totp_secret IS NOT NULL",
            params![user],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?
    else {
        return Ok(Second::NotOn);
    };
    let Some(code) = code.map(str::trim).filter(|c| !c.is_empty()) else {
        return Ok(Second::Needed);
    };
    if let Some(step) = unbase32(&secret).and_then(|s| check(&s, code, now(), last)) {
        db.execute("UPDATE users SET totp_step = ?1 WHERE id = ?2", params![step, user])?;
        return Ok(Second::Passed { recovery: false });
    }
    let used = db.execute(
        "DELETE FROM recovery_codes WHERE user_id = ?1 AND code = ?2",
        params![user, recovery_hash(code)],
    )?;
    Ok(if used > 0 { Second::Passed { recovery: true } } else { Second::Wrong })
}

/// Starts setting it up: the secret, as a QR code for the app to scan and
/// as text to type, good for a while.
pub async fn start(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    // It's asked for at password sign-in; an account with no password signs
    // in by its provider, which asks for its own.
    if !has_password(&app.db.lock().unwrap(), user.id)? {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            "Two-step verification is asked for at password sign-in. Set a password first.",
        ));
    }
    let mut secret = vec![0u8; 20];
    getrandom::getrandom(&mut secret).map_err(|e| anyhow::anyhow!("{e}"))?;
    let issuer = crate::settings::name(&app.db.lock().unwrap()).unwrap_or_else(|| "Periscope".to_owned());
    let text = base32(&secret);
    let label = format!("{issuer}:{}", user.username);
    let uri = format!(
        "otpauth://totp/{}?secret={text}&issuer={}&algorithm=SHA1&digits=6&period={PERIOD}",
        encode(&label),
        encode(&issuer)
    );
    let qr = qrcode::QrCode::new(uri.as_bytes())
        .map_err(|e| anyhow::anyhow!("{e}"))?
        .render::<qrcode::render::svg::Color>()
        .min_dimensions(200, 200)
        .quiet_zone(true)
        .build();
    app.two_step.0.lock().unwrap().insert(user.id, (secret, Instant::now()));
    let spaced: Vec<String> = text.as_bytes().chunks(4).map(|c| String::from_utf8_lossy(c).into_owned()).collect();
    Ok(Json(json!({ "secret": spaced.join(" "), "uri": uri, "qr": qr })))
}

/// Percent-encoded, for the otpauth link.
fn encode(s: &str) -> String {
    s.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => (b as char).to_string(),
            _ => format!("%{b:02X}"),
        })
        .collect()
}

#[derive(Deserialize)]
pub struct Code {
    code: String,
}

/// Turns it on, with a code from the app just set up: the recovery codes.
pub async fn confirm(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(c): Json<Code>,
) -> ApiResult<Json<Value>> {
    let secret = {
        let pending = app.two_step.0.lock().unwrap();
        match pending.get(&user.id) {
            Some((s, at)) if at.elapsed() < SETUP_FOR => s.clone(),
            _ => return Err(ApiError::new(StatusCode::BAD_REQUEST, "That took too long. Start again.")),
        }
    };
    let Some(step) = check(&secret, &c.code, now(), 0) else {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "That code isn't right. Check the app's clock is right, and try the newest code.",
        ));
    };
    app.two_step.0.lock().unwrap().remove(&user.id);
    let db = app.db.lock().unwrap();
    db.execute(
        "UPDATE users SET totp_secret = ?1, totp_step = ?2 WHERE id = ?3",
        params![base32(&secret), step, user.id],
    )?;
    let codes = new_recovery_codes(&db, user.id)?;
    activity::record(&db, Actor::User(&user), "two_step_on", None, json!({}), &ip);
    Ok(Json(json!({ "recovery_codes": codes })))
}

#[derive(Deserialize)]
pub struct Password {
    #[serde(default)]
    password: String,
}

fn has_password(db: &Connection, user: i64) -> rusqlite::Result<bool> {
    db.query_row("SELECT password != '' FROM users WHERE id = ?1", params![user], |r| r.get(0))
}

fn password_right(db: &Connection, user: i64, password: &str) -> ApiResult<()> {
    let stored: String = db.query_row("SELECT password FROM users WHERE id = ?1", params![user], |r| r.get(0))?;
    if matches(password, &stored) {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::BAD_REQUEST, "Your password isn't right."))
    }
}

/// Turns it off, with the password. An account with no password (turned
/// on before that was refused) has nothing it protects: off without one.
pub async fn turn_off(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(p): Json<Password>,
) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, crate::guard::Guess::SignIn)?;
    let db = app.db.lock().unwrap();
    if has_password(&db, user.id)? {
        password_right(&db, user.id, &p.password).inspect_err(|_| app.limits.failed(&ip, crate::guard::Guess::SignIn))?;
    }
    db.execute("UPDATE users SET totp_secret = NULL, totp_step = 0 WHERE id = ?1", params![user.id])?;
    db.execute("DELETE FROM recovery_codes WHERE user_id = ?1", params![user.id])?;
    activity::record(&db, Actor::User(&user), "two_step_off", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// New recovery codes, with the password; the old ones stop working.
pub async fn recovery_codes(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(p): Json<Password>,
) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, crate::guard::Guess::SignIn)?;
    let db = app.db.lock().unwrap();
    password_right(&db, user.id, &p.password).inspect_err(|_| app.limits.failed(&ip, crate::guard::Guess::SignIn))?;
    if !is_on(&db, user.id) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Two-step verification is off."));
    }
    let codes = new_recovery_codes(&db, user.id)?;
    activity::record(&db, Actor::User(&user), "recovery_codes", None, json!({}), &ip);
    Ok(Json(json!({ "recovery_codes": codes })))
}

/// How many recovery codes are left.
pub fn codes_left(db: &Connection, user: i64) -> i64 {
    db.query_row("SELECT COUNT(*) FROM recovery_codes WHERE user_id = ?1", params![user], |r| r.get(0))
        .unwrap_or(0)
}

/// Turned off for someone else (admins): someone locked out, their phone
/// lost and their recovery codes with it.
pub async fn reset(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let db = app.db.lock().unwrap();
    let name: Option<String> = db
        .query_row("SELECT name FROM users WHERE id = ?1", params![id], |r| r.get(0))
        .optional()?;
    let Some(name) = name else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "There's no such person."));
    };
    db.execute("UPDATE users SET totp_secret = NULL, totp_step = 0 WHERE id = ?1", params![id])?;
    db.execute("DELETE FROM recovery_codes WHERE user_id = ?1", params![id])?;
    activity::record(&db, Actor::User(&user), "two_step_reset", None, json!({ "for": name }), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes_match_the_rfc() {
        // RFC 6238's SHA-1 test key and times (the last six digits).
        let key = b"12345678901234567890";
        for (time, code) in [(59, 287_082), (1_111_111_109, 81_804), (1_234_567_890, 5_924), (2_000_000_000, 279_037)] {
            assert_eq!(code_at(key, time / PERIOD), code, "at {time}");
        }
    }

    #[test]
    fn a_code_works_once_and_only_near_its_time() {
        let key = b"12345678901234567890";
        let code = format!("{:06}", code_at(key, 1_111_111_109 / PERIOD));
        let step = check(key, &code, 1_111_111_109, 0).unwrap();
        // Half a minute later still, with a space in it.
        let spaced = format!("{} {}", &code[..3], &code[3..]);
        assert!(check(key, &spaced, 1_111_111_109 + 30, 0).is_some());
        // Not twice, nor a minute and a half on.
        assert!(check(key, &code, 1_111_111_109, step).is_none());
        assert!(check(key, &code, 1_111_111_109 + 90, 0).is_none());
        assert!(check(key, "12345", 1_111_111_109, 0).is_none());
    }

    #[test]
    fn secrets_survive_base32() {
        let secret: Vec<u8> = (0..20).map(|i| i * 13).collect();
        assert_eq!(unbase32(&base32(&secret)).unwrap(), secret);
        assert_eq!(base32(b"12345678901234567890"), "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ");
        assert_eq!(recovery_hash("abcde-12345"), recovery_hash("ABCDE12345"));
    }
}
