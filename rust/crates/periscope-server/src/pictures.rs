//! A computer's last picture, for the Devices page: the browser viewer sends
//! a small JPEG of what it's showing now and then (and as it closes), and the
//! server keeps the latest of each computer. Whoever may connect to a
//! computer may see its picture, no one else; it goes when the computer is
//! removed, and everywhere when an admin turns Computer Pictures off.

use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::{Path, State};
use axum::http::{StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{Connection, OptionalExtension, params};
use serde_json::{Value, json};

use crate::App;
use crate::auth::{ApiError, ApiResult, User, now};

/// The biggest picture kept: a 320-pixel-wide JPEG is about 15 KB, a PNG
/// from the app (which has no JPEG encoder) up to a few times that.
const LARGEST: usize = 300_000;

/// Whether pictures are kept (on unless an admin turned them off).
pub fn enabled(db: &Connection) -> bool {
    db.query_row("SELECT value FROM settings WHERE key = 'computer_pictures'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_none_or(|v| v != "off")
}

/// Turns pictures on or off; off forgets every one.
pub fn set_enabled(db: &Connection, on: bool) -> rusqlite::Result<()> {
    if on {
        db.execute("DELETE FROM settings WHERE key = 'computer_pictures'", [])?;
    } else {
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('computer_pictures', 'off')
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            [],
        )?;
        db.execute("DELETE FROM device_pictures", [])?;
        db.execute("DELETE FROM host_pictures", [])?;
    }
    Ok(())
}

const PNG: [u8; 4] = [0x89, 0x50, 0x4e, 0x47];

/// Whether [bytes] is a JPEG (the browser's) or PNG (the app's) of a sensible size.
fn is_picture(bytes: &[u8]) -> bool {
    bytes.len() > 4 && bytes.len() <= LARGEST && (bytes[..3] == [0xff, 0xd8, 0xff] || bytes[..4] == PNG)
}

/// The viewer's picture of computer [id].
pub async fn put(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    body: Bytes,
) -> ApiResult<Json<Value>> {
    crate::connect::reachable(&app, &user, id)?;
    if !is_picture(&body) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a picture this server keeps."));
    }
    let db = app.db.lock().unwrap();
    if !enabled(&db) {
        return Ok(Json(json!({ "kept": false })));
    }
    db.execute(
        "INSERT INTO device_pictures (device_id, at, jpeg) VALUES (?1, ?2, ?3)
         ON CONFLICT (device_id) DO UPDATE SET at = excluded.at, jpeg = excluded.jpeg",
        params![id, now(), body.to_vec()],
    )?;
    Ok(Json(json!({ "kept": true })))
}

/// The latest picture of computer [id].
pub async fn get(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Response> {
    crate::connect::reachable(&app, &user, id)?;
    let jpeg: Option<Vec<u8>> = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT jpeg FROM device_pictures WHERE device_id = ?1", params![id], |r| r.get(0))
        .optional()?;
    let Some(jpeg) = jpeg else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No picture yet."));
    };
    let kind = if jpeg.starts_with(&PNG) { "image/png" } else { "image/jpeg" };
    Ok((
        [(header::CONTENT_TYPE, kind), (header::CACHE_CONTROL, "private, max-age=60")],
        jpeg,
    )
        .into_response())
}

/// Saved host [id], if [user] may open it (their own, or shared with them).
fn open_host(app: &App, user: &User, id: i64) -> ApiResult<()> {
    let db = app.db.lock().unwrap();
    if crate::gateway::may_open_host(&db, user, id)? {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."))
    }
}

/// [user]'s own saved host with the app's id [client] (a host the app keeps
/// in step with the server): its id here.
fn own_host_by_client(app: &App, user: &User, client: &str) -> ApiResult<i64> {
    app.db
        .lock()
        .unwrap()
        .query_row("SELECT id FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2", params![user.id, client], |r| r.get(0))
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That host isn't on this server."))
}

fn keep_host_picture(app: &App, id: i64, body: &Bytes) -> ApiResult<Json<Value>> {
    if !is_picture(body) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a picture this server keeps."));
    }
    let db = app.db.lock().unwrap();
    if !enabled(&db) {
        return Ok(Json(json!({ "kept": false })));
    }
    db.execute(
        "INSERT INTO host_pictures (host_id, at, image) VALUES (?1, ?2, ?3)
         ON CONFLICT (host_id) DO UPDATE SET at = excluded.at, image = excluded.image",
        params![id, now(), body.to_vec()],
    )?;
    Ok(Json(json!({ "kept": true })))
}

fn host_picture(app: &App, id: i64) -> ApiResult<Response> {
    let image: Option<Vec<u8>> =
        app.db.lock().unwrap().query_row("SELECT image FROM host_pictures WHERE host_id = ?1", params![id], |r| r.get(0)).optional()?;
    let Some(image) = image else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No picture yet."));
    };
    let kind = if image.starts_with(&PNG) { "image/png" } else { "image/jpeg" };
    Ok(([(header::CONTENT_TYPE, kind), (header::CACHE_CONTROL, "private, max-age=60")], image).into_response())
}

/// A saved host's desktop as it was last seen, from its web desktop.
pub async fn host_put(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, body: Bytes) -> ApiResult<Json<Value>> {
    open_host(&app, &user, id)?;
    keep_host_picture(&app, id, &body)
}

/// A saved host's latest picture, for whoever may open it.
pub async fn host_get(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Response> {
    open_host(&app, &user, id)?;
    host_picture(&app, id)
}

/// The same from the app, for one of its own hosts kept in step with the
/// server, by the app's id for it: the app's sessions and the web desktop
/// share one picture of it.
pub async fn client_put(State(app): State<Arc<App>>, user: User, Path(client): Path<String>, body: Bytes) -> ApiResult<Json<Value>> {
    let id = own_host_by_client(&app, &user, &client)?;
    keep_host_picture(&app, id, &body)
}

pub async fn client_get(State(app): State<Arc<App>>, user: User, Path(client): Path<String>) -> ApiResult<Response> {
    let id = own_host_by_client(&app, &user, &client)?;
    host_picture(&app, id)
}

/// Your own picture (a small square the page or the app made), beside your
/// name everywhere it shows. Not under the Computer Pictures switch: that's
/// about screens.
pub async fn me_put(State(app): State<Arc<App>>, user: User, body: Bytes) -> ApiResult<Json<Value>> {
    if !is_picture(&body) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a picture this server keeps."));
    }
    let at = now();
    app.db.lock().unwrap().execute(
        "INSERT INTO user_pictures (user_id, at, image) VALUES (?1, ?2, ?3)
         ON CONFLICT (user_id) DO UPDATE SET at = excluded.at, image = excluded.image",
        params![user.id, at, body.to_vec()],
    )?;
    Ok(Json(json!({ "picture": at })))
}

/// Back to your initial.
pub async fn me_delete(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    app.db.lock().unwrap().execute("DELETE FROM user_pictures WHERE user_id = ?1", params![user.id])?;
    Ok(Json(json!({ "picture": null })))
}

/// Someone's picture, for anyone signed in here (who sees their name in a
/// share list, Activity and the like anyway).
pub async fn person_get(State(app): State<Arc<App>>, _user: User, Path(id): Path<i64>) -> ApiResult<Response> {
    let image: Option<Vec<u8>> =
        app.db.lock().unwrap().query_row("SELECT image FROM user_pictures WHERE user_id = ?1", params![id], |r| r.get(0)).optional()?;
    let Some(image) = image else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No picture."));
    };
    let kind = if image.starts_with(&PNG) { "image/png" } else { "image/jpeg" };
    Ok(([(header::CONTENT_TYPE, kind), (header::CACHE_CONTROL, "private, max-age=300")], image).into_response())
}

/// When [user]'s picture was set, if they have one.
pub fn person_picture(db: &Connection, user: i64) -> Option<i64> {
    db.query_row("SELECT at FROM user_pictures WHERE user_id = ?1", params![user], |r| r.get(0)).optional().ok().flatten()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_jpeg_of_a_sensible_size_is_kept() {
        assert!(is_picture(&[0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]));
        assert!(is_picture(&[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a]));
        assert!(!is_picture(b"<html>"));
        assert!(!is_picture(&[]));
        let mut big = vec![0xff, 0xd8, 0xff, 0xe0];
        big.resize(LARGEST + 1, 0);
        assert!(!is_picture(&big));
    }
}
