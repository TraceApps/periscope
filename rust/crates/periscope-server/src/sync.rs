//! A person's saved connections, kept on the server: the app encrypts its
//! backup with the person's own sync passphrase and sends the result here, so
//! the server holds an opaque blob it can't read (an admin can't either), for
//! a new device to restore from. The last few versions are kept, so a bad
//! sync can be undone. Each person has their own; the server only checks the
//! size and the version it was made from.
//!
//! PERISCOPE_SYNC_MAX_MB (default 8) is the most one version may weigh;
//! 0 turns it off.

use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::{Path, Query, State};
use axum::http::{StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

/// How many versions of a person's connections are kept.
const KEPT: i64 = 5;

/// The most one version may weigh, in bytes.
pub fn max_bytes() -> usize {
    static MAX: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
    *MAX.get_or_init(|| {
        std::env::var("PERISCOPE_SYNC_MAX_MB")
            .ok()
            .and_then(|v| v.trim().parse::<usize>().ok())
            .map_or(8, |mb| mb)
            * 1_000_000
    })
}

fn off() -> ApiError {
    ApiError::new(StatusCode::NOT_FOUND, "Syncing connections is turned off on this server.")
}

/// What the versions are, newest first.
fn versions(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Vec<Value>> {
    db.prepare("SELECT version, at, device, size FROM user_sync WHERE user_id = ?1 ORDER BY version DESC")?
        .query_map(params![user], |r| {
            Ok(json!({ "version": r.get::<_, i64>(0)?, "at": r.get::<_, i64>(1)?, "device": r.get::<_, String>(2)?, "size": r.get::<_, i64>(3)? }))
        })?
        .collect()
}

/// What is kept for this person: its versions, and what one may weigh.
pub async fn status(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    if max_bytes() == 0 {
        return Err(off());
    }
    let list = versions(&app.db.lock().unwrap(), user.id)?;
    Ok(Json(json!({ "latest": list.first(), "versions": list, "max_bytes": max_bytes() })))
}

/// One version's bytes, or the latest ("latest").
pub async fn get(State(app): State<Arc<App>>, user: User, Path(which): Path<String>) -> ApiResult<Response> {
    if max_bytes() == 0 {
        return Err(off());
    }
    let db = app.db.lock().unwrap();
    let blob: Option<Vec<u8>> = if which == "latest" {
        db.query_row("SELECT blob FROM user_sync WHERE user_id = ?1 ORDER BY version DESC LIMIT 1", params![user.id], |r| r.get(0))
            .optional()?
    } else {
        let version: i64 = which.parse().map_err(|_| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a version."))?;
        db.query_row("SELECT blob FROM user_sync WHERE user_id = ?1 AND version = ?2", params![user.id, version], |r| r.get(0))
            .optional()?
    };
    let blob = blob.ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "Nothing is kept for you yet."))?;
    Ok(([(header::CONTENT_TYPE, "application/octet-stream"), (header::CACHE_CONTROL, "no-store")], blob).into_response())
}

#[derive(Deserialize)]
pub struct Push {
    /// The version this was made from (0 or missing: nothing kept yet).
    #[serde(default)]
    base: i64,
    /// Which device sent it, for the list of versions.
    #[serde(default)]
    device: String,
}

/// A new version, made from [Push::base]: refused (409, with what's kept) if
/// someone else has pushed since, so the two aren't silently overwritten.
pub async fn put(
    State(app): State<Arc<App>>,
    user: User,
    Query(p): Query<Push>,
    body: Bytes,
) -> ApiResult<Response> {
    let max = max_bytes();
    if max == 0 {
        return Err(off());
    }
    if body.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Nothing to keep."));
    }
    if body.len() > max {
        return Err(ApiError::new(
            StatusCode::PAYLOAD_TOO_LARGE,
            format!("That's {} MB; this server keeps up to {} MB.", body.len() / 1_000_000 + 1, max / 1_000_000),
        ));
    }
    let device: String = p.device.chars().filter(|c| !c.is_control()).take(60).collect();
    let db = app.db.lock().unwrap();
    let latest: i64 = db
        .query_row("SELECT COALESCE(MAX(version), 0) FROM user_sync WHERE user_id = ?1", params![user.id], |r| r.get(0))?;
    if latest != p.base {
        let list = versions(&db, user.id)?;
        return Ok((
            StatusCode::CONFLICT,
            Json(json!({ "error": "Another device has synced since. Bring that in first.", "latest": list.first(), "versions": list })),
        )
            .into_response());
    }
    let version = latest + 1;
    db.execute(
        "INSERT INTO user_sync (user_id, version, at, device, size, blob) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![user.id, version, now(), device, body.len() as i64, body.to_vec()],
    )?;
    db.execute("DELETE FROM user_sync WHERE user_id = ?1 AND version <= ?2", params![user.id, version - KEPT])?;
    Ok(Json(json!({ "version": version })).into_response())
}

/// Forgets everything kept for this person.
pub async fn delete(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let n = db.execute("DELETE FROM user_sync WHERE user_id = ?1", params![user.id])?;
    if n > 0 {
        activity::record(&db, Actor::User(&user), "sync_deleted", None, json!({}), &ip);
    }
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_limit_defaults_to_eight_megabytes() {
        // Not set in the test environment.
        assert_eq!(max_bytes(), 8_000_000);
    }
}
