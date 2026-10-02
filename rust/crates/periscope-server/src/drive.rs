//! The folder a web remote desktop shares for one session (RDP): the server
//! makes an empty folder, the remote sees it as the drive "Periscope", and the
//! page lists, downloads, uploads and deletes the files in it. It is flat
//! (files at its top; what the remote puts in subfolders isn't listed), only
//! the person who opened the session may use it, and it's deleted, with
//! everything in it, when the session ends or the server starts again.

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;

use axum::Json;
use axum::body::{Body, Bytes};
use axum::extract::{Path, Query, State};
use axum::http::{StatusCode, header};
use axum::response::Response;
use futures_util::StreamExt as _;
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::io::AsyncWriteExt as _;

use crate::App;
use crate::auth::{ApiError, ApiResult, User};

/// The most one upload may weigh, and the most a session's folder may hold.
const FILE_MAX: u64 = 200 * 1_000_000;
const DRIVE_MAX: u64 = 1_000 * 1_000_000;

/// Drives open now, by token: who owns each and where it is.
pub type Open = std::sync::Mutex<HashMap<String, (i64, PathBuf)>>;

pub struct Drive {
    pub token: String,
    pub path: PathBuf,
}

fn root(app: &App) -> PathBuf {
    app.data_dir.join("web-drives")
}

/// Clears folders left by a server that stopped mid-session.
pub fn clear_stale(app: &App) {
    let _ = std::fs::remove_dir_all(root(app));
}

/// A new, empty folder for [user]'s session.
pub fn open(app: &App, user: i64) -> Option<Drive> {
    let token = crate::auth::token(16);
    let path = root(app).join(&token);
    std::fs::create_dir_all(&path).ok()?;
    app.drives.lock().unwrap().insert(token.clone(), (user, path.clone()));
    Some(Drive { token, path })
}

/// The session is over: the folder and its files go.
pub fn close(app: &App, token: &str) {
    if let Some((_, path)) = app.drives.lock().unwrap().remove(token) {
        let _ = std::fs::remove_dir_all(path);
    }
}

fn folder(app: &App, user: &User, token: &str) -> ApiResult<PathBuf> {
    match app.drives.lock().unwrap().get(token) {
        Some((owner, path)) if *owner == user.id => Ok(path.clone()),
        _ => Err(ApiError::new(StatusCode::NOT_FOUND, "That session's folder is gone.")),
    }
}

/// A file name that stays in the folder: no separators, dots-only names or control characters.
pub fn clean_name(name: &str) -> Option<&str> {
    let ok = !name.is_empty()
        && name.len() <= 200
        && name != "."
        && name != ".."
        && !name.chars().any(|c| c == '/' || c == '\\' || c.is_control() || c == '\0');
    ok.then_some(name)
}

fn size_of(dir: &std::path::Path) -> u64 {
    std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.metadata().ok())
        .filter(|m| m.is_file())
        .map(|m| m.len())
        .sum()
}

/// The files in the folder.
pub async fn list(State(app): State<Arc<App>>, user: User, Path(token): Path<String>) -> ApiResult<Json<Value>> {
    let dir = folder(&app, &user, &token)?;
    let mut files: Vec<Value> = std::fs::read_dir(&dir)
        .map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "That session's folder is gone."))?
        .flatten()
        .filter_map(|e| {
            let m = e.metadata().ok()?;
            m.is_file().then(|| {
                let modified = m.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map_or(0, |d| d.as_secs());
                json!({ "name": e.file_name().to_string_lossy(), "size": m.len(), "modified": modified })
            })
        })
        .collect();
    files.sort_by(|a, b| a["name"].as_str().cmp(&b["name"].as_str()));
    Ok(Json(json!({ "files": files })))
}

#[derive(Deserialize)]
pub struct Named {
    name: String,
}

/// One file's bytes.
pub async fn download(State(app): State<Arc<App>>, user: User, Path(token): Path<String>, Query(n): Query<Named>) -> ApiResult<Response> {
    let dir = folder(&app, &user, &token)?;
    let name = clean_name(&n.name).ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a file name."))?;
    let path = dir.join(name);
    let meta = tokio::fs::metadata(&path).await.map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "No such file."))?;
    if !meta.is_file() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such file."));
    }
    let file = tokio::fs::File::open(&path).await.map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "No such file."))?;
    let ascii: String = name.chars().map(|c| if c.is_ascii() && c != '"' { c } else { '_' }).collect();
    let stream = tokio_util_stream(file);
    Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CONTENT_LENGTH, meta.len())
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(header::CONTENT_DISPOSITION, format!("attachment; filename=\"{ascii}\""))
        .body(Body::from_stream(stream))
        .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't start the download."))
}

/// A file read in pieces.
fn tokio_util_stream(file: tokio::fs::File) -> impl futures_util::Stream<Item = std::io::Result<Bytes>> {
    use tokio::io::AsyncReadExt as _;
    futures_util::stream::unfold(file, |mut f| async move {
        let mut buf = vec![0u8; 64 * 1024];
        match f.read(&mut buf).await {
            Ok(0) => None,
            Ok(n) => {
                buf.truncate(n);
                Some((Ok(Bytes::from(buf)), f))
            }
            Err(e) => Some((Err(e), f)),
        }
    })
}

/// A file from the page, into the folder (the remote sees it at once).
pub async fn upload(State(app): State<Arc<App>>, user: User, Path(token): Path<String>, Query(n): Query<Named>, body: Body) -> ApiResult<Json<Value>> {
    let dir = folder(&app, &user, &token)?;
    let name = clean_name(&n.name).ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a file name."))?;
    let part = dir.join(format!(".{name}.part"));
    let mut file = tokio::fs::File::create(&part).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't make the file."))?;
    let mut stream = body.into_data_stream();
    let mut total = 0u64;
    let held = size_of(&dir);
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| ApiError::new(StatusCode::BAD_REQUEST, "The upload broke off."))?;
        total += chunk.len() as u64;
        if total > FILE_MAX || held + total > DRIVE_MAX {
            drop(file);
            let _ = tokio::fs::remove_file(&part).await;
            return Err(ApiError::new(StatusCode::PAYLOAD_TOO_LARGE, "That's more than this session's folder holds."));
        }
        file.write_all(&chunk).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't write the file."))?;
    }
    file.flush().await.ok();
    drop(file);
    tokio::fs::rename(&part, dir.join(name)).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't finish the file."))?;
    Ok(Json(json!({ "ok": true, "size": total })))
}

/// Removes a file from the folder.
pub async fn remove(State(app): State<Arc<App>>, user: User, Path(token): Path<String>, Query(n): Query<Named>) -> ApiResult<Json<Value>> {
    let dir = folder(&app, &user, &token)?;
    let name = clean_name(&n.name).ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a file name."))?;
    let _ = tokio::fs::remove_file(dir.join(name)).await;
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_stay_in_the_folder() {
        assert_eq!(clean_name("report.pdf"), Some("report.pdf"));
        assert_eq!(clean_name("a b (1).txt"), Some("a b (1).txt"));
        for bad in ["", ".", "..", "../etc/passwd", "a/b", "a\\b", "x\ny"] {
            assert_eq!(clean_name(bad), None, "{bad:?}");
        }
    }
}
