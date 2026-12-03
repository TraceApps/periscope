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

/// The settings key of the server's data epoch: a random name for this copy of
/// the data, made anew by every restore from a backup (backup.rs `stage`), so
/// an app can tell the server's data went back in time and merge without
/// reading what's missing as deleted.
pub const EPOCH: &str = "data_epoch";

/// Set in a database a restore made (backup.rs `prepare_staged`): apps that
/// don't say the epoch can't sync to it any more.
pub const RESTORED: &str = "data_restored";

/// The server's data epoch, made the first time it's asked for.
pub fn epoch(db: &rusqlite::Connection) -> rusqlite::Result<String> {
    if let Some(e) = db.query_row("SELECT value FROM settings WHERE key = ?1", params![EPOCH], |r| r.get::<_, String>(0)).optional()? {
        return Ok(e);
    }
    let e = crate::auth::token(12);
    db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO NOTHING", params![EPOCH, e])?;
    db.query_row("SELECT value FROM settings WHERE key = ?1", params![EPOCH], |r| r.get(0))
}

/// A person's Delete from the Server mark (changed by each delete, so their
/// other devices stop syncing rather than put it all back), and when and where
/// their sync passphrase was last changed.
fn mark_key(user: i64) -> String {
    format!("sync_mark.{user}")
}

fn rekeyed_key(user: i64) -> String {
    format!("sync_rekeyed.{user}")
}

fn setting(db: &rusqlite::Connection, key: &str) -> rusqlite::Result<Option<String>> {
    db.query_row("SELECT value FROM settings WHERE key = ?1", params![key], |r| r.get(0)).optional()
}

/// What the app needs to sync: the versions, the most one may weigh, the
/// data epoch, the delete mark ("" for none) and the last passphrase change.
fn status_json(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Value> {
    let list = versions(db, user)?;
    let rekeyed = setting(db, &rekeyed_key(user))?.and_then(|v| serde_json::from_str::<Value>(&v).ok()).unwrap_or(Value::Null);
    Ok(json!({
        "latest": list.first(),
        "versions": list,
        "max_bytes": max_bytes(),
        "epoch": epoch(db)?,
        "mark": setting(db, &mark_key(user))?.unwrap_or_default(),
        "rekeyed": rekeyed,
    }))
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
    Ok(Json(status_json(&app.db.lock().unwrap(), user.id)?))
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
    /// The delete mark the device last saw ("" for none); one from before a
    /// Delete from the Server is refused (410), so it doesn't put it back.
    mark: Option<String>,
    /// The data epoch the device merged against; one from before a restore
    /// is a conflict (409), so it merges again knowing.
    epoch: Option<String>,
    /// "1": the first version under a new sync passphrase.
    #[serde(default)]
    rekey: String,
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
    // An app from before marks and epochs can't tell a delete or a restore
    // from its own edits (it would put deleted copies back, or delete what
    // was added since a backup): once either has happened, it's asked to
    // update first. Its words reach the person as the reason sync stopped.
    let marked = setting(&db, &mark_key(user.id)).ok().flatten().is_some();
    let restored = setting(&db, RESTORED).ok().flatten().is_some();
    if (p.mark.is_none() && marked) || (p.epoch.is_none() && restored) {
        return Err(ApiError::new(StatusCode::UPGRADE_REQUIRED, "Update Periscope on this device to keep syncing: this server's synced connections were restored or deleted, which this version can't tell from its own changes."));
    }
    if p.mark.as_ref().is_some_and(|m| *m != setting(&db, &mark_key(user.id)).ok().flatten().unwrap_or_default()) {
        return Ok((
            StatusCode::GONE,
            Json(json!({ "error": "Your synced connections were deleted from the server on another device, so this device stops syncing.", "deleted": true })),
        )
            .into_response());
    }
    let latest: i64 = db
        .query_row("SELECT COALESCE(MAX(version), 0) FROM user_sync WHERE user_id = ?1", params![user.id], |r| r.get(0))?;
    if latest != p.base || p.epoch.as_ref().is_some_and(|e| *e != epoch(&db).unwrap_or_default()) {
        let mut body = status_json(&db, user.id)?;
        body["error"] = json!("Another device has synced since. Bring that in first.");
        return Ok((StatusCode::CONFLICT, Json(body)).into_response());
    }
    let version = latest + 1;
    db.execute(
        "INSERT INTO user_sync (user_id, version, at, device, size, blob) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![user.id, version, now(), device, body.len() as i64, body.to_vec()],
    )?;
    db.execute("DELETE FROM user_sync WHERE user_id = ?1 AND version <= ?2", params![user.id, version - KEPT])?;
    if p.rekey == "1" {
        // The versions before are under the old passphrase (maybe the reason
        // it was changed): gone, so it opens nothing here any more.
        db.execute("DELETE FROM user_sync WHERE user_id = ?1 AND version < ?2", params![user.id, version])?;
        let at = json!({ "version": version, "at": now(), "device": device, "size": body.len() }).to_string();
        db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value", params![rekeyed_key(user.id), at])?;
    }
    Ok(Json(json!({ "version": version })).into_response())
}

/// Forgets everything kept for this person, with a new delete mark: their
/// other devices stop syncing at their next pass instead of putting it back.
/// The new mark goes back to the device that deleted, which holds it.
pub async fn delete(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let n = db.execute("DELETE FROM user_sync WHERE user_id = ?1", params![user.id])?;
    let mark = crate::auth::token(12);
    db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value", params![mark_key(user.id), mark])?;
    db.execute("DELETE FROM settings WHERE key = ?1", params![rekeyed_key(user.id)])?;
    if n > 0 {
        activity::record(&db, Actor::User(&user), "sync_deleted", None, json!({}), &ip);
    }
    Ok(Json(json!({ "ok": true, "mark": mark })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_limit_defaults_to_eight_megabytes() {
        // Not set in the test environment.
        assert_eq!(max_bytes(), 8_000_000);
    }

    fn push(base: i64, mark: Option<&str>, epoch: Option<&str>, rekey: bool) -> Query<Push> {
        Query(Push { base, device: "Laptop".into(), mark: mark.map(str::to_owned), epoch: epoch.map(str::to_owned), rekey: if rekey { "1".into() } else { String::new() } })
    }

    async fn body(r: Response) -> (StatusCode, Value) {
        let status = r.status();
        let bytes = axum::body::to_bytes(r.into_body(), 1 << 20).await.unwrap();
        (status, serde_json::from_slice(&bytes).unwrap())
    }

    /// Delete from the Server sticks: a device that synced before it is
    /// refused (and stops), while the one that deleted, holding the new mark,
    /// can start a new copy. The data epoch is stable until a restore, and a
    /// push merged against another epoch is a conflict.
    #[tokio::test]
    async fn a_delete_sticks_and_a_push_from_another_epoch_is_a_conflict() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-sync-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'member', 0);").unwrap();
        let alex = || User { id: 1, name: "Alex".into(), username: "alex".into(), role: "member".into(), two_step: false };
        let ip = ClientIp(Some("192.0.2.5".into()));
        let first = status(State(app.clone()), alex()).await.unwrap().0;
        let epoch = first["epoch"].as_str().unwrap().to_owned();
        assert_eq!(first["mark"], "");
        assert_eq!(status(State(app.clone()), alex()).await.unwrap().0["epoch"], epoch.as_str());

        let (code, v) = body(put(State(app.clone()), alex(), push(0, Some(""), Some(&epoch), false), Bytes::from_static(b"v1")).await.unwrap()).await;
        assert_eq!((code, v["version"].as_i64()), (StatusCode::OK, Some(1)));
        // Merged against data since restored (another epoch): a conflict, with what's there.
        let (code, v) = body(put(State(app.clone()), alex(), push(1, Some(""), Some("before-a-restore"), false), Bytes::from_static(b"v2")).await.unwrap()).await;
        assert_eq!(code, StatusCode::CONFLICT);
        assert_eq!(v["epoch"], epoch.as_str());

        let gone = delete(State(app.clone()), alex(), ip.clone()).await.unwrap().0;
        let mark = gone["mark"].as_str().unwrap().to_owned();
        assert!(!mark.is_empty());
        // Another device, which synced before the delete, can't put it back.
        let (code, v) = body(put(State(app.clone()), alex(), push(0, Some(""), Some(&epoch), false), Bytes::from_static(b"old")).await.unwrap()).await;
        assert_eq!(code, StatusCode::GONE);
        assert_eq!(v["deleted"], true);
        assert!(status(State(app.clone()), alex()).await.unwrap().0["latest"].is_null());
        // The device that deleted (it holds the new mark) starts afresh.
        let (code, _) = body(put(State(app.clone()), alex(), push(0, Some(&mark), Some(&epoch), true), Bytes::from_static(b"new")).await.unwrap()).await;
        assert_eq!(code, StatusCode::OK);
        let now = status(State(app.clone()), alex()).await.unwrap().0;
        assert_eq!(now["mark"], mark.as_str());
        // A new passphrase is said, with where it was changed.
        assert_eq!((now["rekeyed"]["version"].as_i64(), now["rekeyed"]["device"].as_str()), (Some(1), Some("Laptop")));
        // A second version, then a change of passphrase: only the new one stays.
        body(put(State(app.clone()), alex(), push(1, Some(&mark), Some(&epoch), false), Bytes::from_static(b"v2")).await.unwrap()).await;
        body(put(State(app.clone()), alex(), push(2, Some(&mark), Some(&epoch), true), Bytes::from_static(b"v3")).await.unwrap()).await;
        let kept = status(State(app.clone()), alex()).await.unwrap().0;
        assert_eq!(kept["versions"].as_array().unwrap().iter().map(|v| v["version"].as_i64().unwrap()).collect::<Vec<_>>(), vec![3]);
    }

    /// An app from before marks and epochs is turned away, with words, once
    /// a delete or a restore has happened (and only then).
    #[tokio::test]
    async fn an_older_app_is_asked_to_update_after_a_delete_or_restore() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-sync-old-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'member', 0);").unwrap();
        let alex = || User { id: 1, name: "Alex".into(), username: "alex".into(), role: "member".into(), two_step: false };
        let old = |base| push(base, None, None, false);
        let (code, _) = body(put(State(app.clone()), alex(), old(0), Bytes::from_static(b"v1")).await.unwrap()).await;
        assert_eq!(code, StatusCode::OK, "nothing has happened yet: an older app syncs as before");
        let _ = delete(State(app.clone()), alex(), ClientIp(None)).await.unwrap();
        let e = put(State(app.clone()), alex(), old(0), Bytes::from_static(b"back")).await.unwrap_err();
        assert_eq!(e.0, StatusCode::UPGRADE_REQUIRED);
        assert!(e.1.contains("Update Periscope"), "{}", e.1);
        // A restored database turns away one without the epoch too.
        let other = crate::test_app(&std::env::temp_dir().join(format!("periscope-sync-old2-{}", std::process::id())));
        other.db.lock().unwrap().execute_batch("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'member', 0); INSERT INTO settings (key, value) VALUES ('data_restored', '1');").unwrap();
        let e = put(State(other.clone()), alex(), Query(Push { base: 0, device: String::new(), mark: Some(String::new()), epoch: None, rekey: String::new() }), Bytes::from_static(b"x")).await.unwrap_err();
        assert_eq!(e.0, StatusCode::UPGRADE_REQUIRED);
    }
}
