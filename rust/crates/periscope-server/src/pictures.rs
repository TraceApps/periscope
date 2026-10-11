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

/// A screen's picture: 320 pixels wide from every side, a tall screen from an
/// older viewer taller.
const SCREEN: (u32, u32) = (640, 2048);
/// A person's photo: a 256-pixel square from both sides.
const PHOTO: (u32, u32) = (512, 512);

/// Whether [bytes] is a JPEG (the browser's) or PNG (the app's) of a sensible
/// size, in bytes and in pixels as its header says ([most]: width, height),
/// so a small file can't unpack into a picture too big to show.
fn is_picture(bytes: &[u8], most: (u32, u32)) -> bool {
    bytes.len() > 4
        && bytes.len() <= LARGEST
        && (bytes[..3] == [0xff, 0xd8, 0xff] || bytes[..4] == PNG)
        && dimensions(bytes).is_some_and(|(w, h)| w > 0 && h > 0 && w <= most.0 && h <= most.1)
}

/// A PNG's or JPEG's width and height, from its header (IHDR; the first
/// start-of-frame).
fn dimensions(bytes: &[u8]) -> Option<(u32, u32)> {
    let be16 = |at: usize| Some(u16::from_be_bytes(bytes.get(at..at + 2)?.try_into().ok()?) as u32);
    let be32 = |at: usize| Some(u32::from_be_bytes(bytes.get(at..at + 4)?.try_into().ok()?));
    if bytes.starts_with(&PNG) {
        if bytes.get(12..16)? != b"IHDR" {
            return None;
        }
        return Some((be32(16)?, be32(20)?));
    }
    let mut at = 2;
    while at + 4 <= bytes.len() {
        if bytes[at] != 0xff {
            return None;
        }
        let marker = bytes[at + 1];
        // Fill bytes, and markers without a length.
        if marker == 0xff {
            at += 1;
            continue;
        }
        if marker == 0x01 || (0xd0..=0xd7).contains(&marker) {
            at += 2;
            continue;
        }
        let length = be16(at + 2)? as usize;
        // Start of frame (not DHT, JPG or DAC, which share the range).
        if (0xc0..=0xcf).contains(&marker) && !matches!(marker, 0xc4 | 0xc8 | 0xcc) {
            return Some((be16(at + 7)?, be16(at + 5)?));
        }
        if marker == 0xda || length < 2 {
            return None;
        }
        at += 2 + length;
    }
    None
}

/// The viewer's picture of computer [id].
pub async fn put(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    body: Bytes,
) -> ApiResult<Json<Value>> {
    crate::connect::reachable(&app, &user, id)?;
    if !is_picture(&body, SCREEN) {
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

/// [user]'s own picture of host [id]: each person's sessions on a host are
/// their own (a shared host opens with their own sign-in), so no one sees
/// another's desktop, or can put a picture on anyone else's card.
fn keep_host_picture(app: &App, id: i64, user: &User, body: &Bytes) -> ApiResult<Json<Value>> {
    if !is_picture(body, SCREEN) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a picture this server keeps."));
    }
    let db = app.db.lock().unwrap();
    if !enabled(&db) {
        return Ok(Json(json!({ "kept": false })));
    }
    db.execute(
        "INSERT INTO host_pictures (host_id, user_id, at, image) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (host_id, user_id) DO UPDATE SET at = excluded.at, image = excluded.image",
        params![id, user.id, now(), body.to_vec()],
    )?;
    Ok(Json(json!({ "kept": true })))
}

fn host_picture(app: &App, id: i64, user: &User) -> ApiResult<Response> {
    let image: Option<Vec<u8>> = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT image FROM host_pictures WHERE host_id = ?1 AND user_id = ?2", params![id, user.id], |r| r.get(0))
        .optional()?;
    let Some(image) = image else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No picture yet."));
    };
    let kind = if image.starts_with(&PNG) { "image/png" } else { "image/jpeg" };
    Ok(([(header::CONTENT_TYPE, kind), (header::CACHE_CONTROL, "private, max-age=60")], image).into_response())
}

/// A saved host's desktop as it was last seen, from its web desktop.
pub async fn host_put(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, body: Bytes) -> ApiResult<Json<Value>> {
    open_host(&app, &user, id)?;
    keep_host_picture(&app, id, &user, &body)
}

/// [user]'s latest picture of a saved host they may open.
pub async fn host_get(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Response> {
    open_host(&app, &user, id)?;
    host_picture(&app, id, &user)
}

/// The same from the app, for one of its own hosts kept in step with the
/// server, by the app's id for it: the app's sessions and the web desktop
/// share one picture of it.
pub async fn client_put(State(app): State<Arc<App>>, user: User, Path(client): Path<String>, body: Bytes) -> ApiResult<Json<Value>> {
    let id = own_host_by_client(&app, &user, &client)?;
    keep_host_picture(&app, id, &user, &body)
}

pub async fn client_get(State(app): State<Arc<App>>, user: User, Path(client): Path<String>) -> ApiResult<Response> {
    let id = own_host_by_client(&app, &user, &client)?;
    host_picture(&app, id, &user)
}

/// Your own picture (a small square the page or the app made), beside your
/// name everywhere it shows. Not under the Computer Pictures switch: that's
/// about screens.
pub async fn me_put(State(app): State<Arc<App>>, user: User, body: Bytes) -> ApiResult<Json<Value>> {
    if !is_picture(&body, PHOTO) {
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
        assert!(is_picture(&jpeg(320, 180), SCREEN));
        assert!(is_picture(&png(320, 200), SCREEN));
        assert!(is_picture(&png(256, 256), PHOTO));
        assert!(!is_picture(b"<html>", SCREEN));
        assert!(!is_picture(&[], SCREEN));
        let mut big = jpeg(320, 180);
        big.resize(LARGEST + 1, 0);
        assert!(!is_picture(&big, SCREEN));
        // A few hundred bytes that would unpack into billions of pixels.
        assert!(!is_picture(&png(40_000, 40_000), SCREEN));
        assert!(!is_picture(&jpeg(40_000, 40_000), SCREEN));
        assert!(!is_picture(&png(640, 640), PHOTO));
        assert!(!is_picture(&png(0, 10), SCREEN));
        // Only the magic bytes: no size to read.
        assert!(!is_picture(&[0xff, 0xd8, 0xff, 0xe0, 1, 2, 3], SCREEN));
        assert!(!is_picture(&[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a], SCREEN));
    }

    /// A PNG's signature and IHDR, which is all [dimensions] reads.
    fn png(w: u32, h: u32) -> Vec<u8> {
        let mut b = vec![0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13];
        b.extend_from_slice(b"IHDR");
        b.extend_from_slice(&w.to_be_bytes());
        b.extend_from_slice(&h.to_be_bytes());
        b.extend_from_slice(&[8, 6, 0, 0, 0, 0, 0, 0, 0]);
        b
    }

    /// A JPEG's start, an APP0 segment, then a baseline start of frame.
    fn jpeg(w: u16, h: u16) -> Vec<u8> {
        let mut b = vec![0xff, 0xd8, 0xff, 0xe0, 0, 16];
        b.extend_from_slice(b"JFIF\0");
        b.extend_from_slice(&[1, 1, 0, 0, 1, 0, 1, 0, 0]);
        b.extend_from_slice(&[0xff, 0xc0, 0, 17, 8]);
        b.extend_from_slice(&h.to_be_bytes());
        b.extend_from_slice(&w.to_be_bytes());
        b.extend_from_slice(&[3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1]);
        b
    }
}
