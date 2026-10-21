//! A computer's files in the browser, with no screen session: the server asks
//! the computer's agent, over its connection to the server, to list, send,
//! receive and change files (the agent's files.rs does the work, as the person
//! signed in there, never as root). Only for a computer set to let people in
//! right away (one that asks at the computer would be bypassed), and only for
//! people whose rights include files. Downloads and uploads stream through the
//! server and are noted in Activity.

use std::collections::HashMap;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::Duration;

use axum::Json;
use axum::body::{Body, Bytes};
use axum::extract::{Path, Query, State};
use axum::http::{StatusCode, header};
use axum::response::Response;
use base64::Engine as _;
use futures_util::StreamExt as _;
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::mpsc;

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};
use crate::connect::reachable;

/// What the agent sends back for a request.
pub enum Frame {
    Text(Value),
    Bin(Vec<u8>),
}

/// Requests under way, by id (the agent's files protocol numbers them).
pub type Pending = std::sync::Mutex<HashMap<u32, mpsc::UnboundedSender<Frame>>>;

static IDS: AtomicU32 = AtomicU32::new(1);

/// How long an answer may take, and the most one upload may weigh.
const ANSWER_WITHIN: Duration = Duration::from_secs(30);
const UPLOAD_MAX: usize = 100 * 1_000_000;
/// The most file bytes in a message to the agent (files.rs's CHUNK).
const CHUNK: usize = 48 * 1024;

/// An answer from the agent, routed by id (see agents.rs).
pub fn route(app: &App, message: &Value) {
    let (id, frame) = if let Some(text) = message.get("msg") {
        let Some(id) = text["id"].as_u64() else { return };
        (id as u32, Frame::Text(text.clone()))
    } else if let Some(b64) = message["bin"].as_str() {
        let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(b64) else { return };
        if bytes.len() < 4 {
            return;
        }
        (u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]), Frame::Bin(bytes))
    } else {
        return;
    };
    if let Some(tx) = app.files.lock().unwrap().get(&id) {
        let _ = tx.send(frame);
    }
}

/// A request in flight: its id and where the answers arrive; forgotten when dropped.
struct Call {
    app: Arc<App>,
    id: u32,
    device: i64,
    rx: mpsc::UnboundedReceiver<Frame>,
}

impl Drop for Call {
    fn drop(&mut self) {
        self.app.files.lock().unwrap().remove(&self.id);
        // Whatever it was doing, it stops.
        if let Some(live) = self.app.agents.lock().unwrap().get(&self.device) {
            let _ = live.tx.send(json!({ "type": "files", "req": { "op": "cancel", "id": self.id } }).to_string());
        }
    }
}

impl Call {
    fn start(app: &Arc<App>, device: i64, mut req: Value) -> ApiResult<Self> {
        let id = IDS.fetch_add(1, Ordering::Relaxed) & 0x7fff_ffff;
        req["id"] = json!(id);
        let (tx, rx) = mpsc::unbounded_channel();
        app.files.lock().unwrap().insert(id, tx);
        let call = Self { app: app.clone(), id, device, rx };
        call.send(json!({ "type": "files", "req": req }))?;
        Ok(call)
    }

    fn send(&self, message: Value) -> ApiResult<()> {
        let agents = self.app.agents.lock().unwrap();
        let live = agents.get(&self.device).ok_or_else(|| ApiError::new(StatusCode::CONFLICT, "The computer is offline."))?;
        live.tx.send(message.to_string()).map_err(|_| ApiError::new(StatusCode::CONFLICT, "The computer is offline."))
    }

    /// The next JSON answer (data frames are skipped); an error from the
    /// agent becomes one here.
    async fn text(&mut self) -> ApiResult<Value> {
        let mut parts = Vec::new();
        loop {
            match tokio::time::timeout(ANSWER_WITHIN, self.rx.recv()).await {
                Ok(Some(Frame::Text(v))) => {
                    if let Some(e) = refusal(&v) {
                        return Err(e);
                    }
                    match whole(&mut parts, v) {
                        Some(v) => return Ok(v),
                        None => continue,
                    }
                }
                Ok(Some(Frame::Bin(_))) => continue,
                Ok(None) => return Err(ApiError::new(StatusCode::BAD_GATEWAY, "The computer stopped answering.")),
                Err(_) => return Err(ApiError::new(StatusCode::GATEWAY_TIMEOUT, "The computer didn't answer.")),
            }
        }
    }
}

/// An agent's answer that ends a transfer early: the person at the computer
/// stopping it (410 Gone, so a browser can say "They stopped this transfer"
/// rather than Failed, as the app's agent_files does), or an error there.
fn refusal(v: &Value) -> Option<ApiError> {
    let e = v["error"].as_str()?;
    let status = if v["stopped"].as_bool() == Some(true) { StatusCode::GONE } else { StatusCode::BAD_REQUEST };
    Some(ApiError::new(status, e.to_owned()))
}

/// A long folder's answer put back together (the agent sends one too long
/// for a message in parts, each but the last saying "more"): None while
/// more is to come.
fn whole(parts: &mut Vec<Value>, mut v: Value) -> Option<Value> {
    let entries = v.get_mut("entries").and_then(Value::as_array_mut).map(std::mem::take).unwrap_or_default();
    parts.extend(entries);
    if v["more"].as_bool() == Some(true) {
        return None;
    }
    if v.get("entries").is_some() {
        v["entries"] = Value::Array(std::mem::take(parts));
    }
    Some(v)
}

/// The computer's name, if [user] may browse its files without a session.
fn allowed(app: &App, user: &User, id: i64) -> ApiResult<String> {
    let (name, access, rights) = reachable(app, user, id)?;
    if access != "unattended" {
        return Err(ApiError::new(
            StatusCode::FORBIDDEN,
            format!("{name} asks someone there to allow each connection, so open a session to use its files."),
        ));
    }
    if rights & 2 == 0 {
        return Err(ApiError::new(StatusCode::FORBIDDEN, format!("You may only watch {name}, not use its files.")));
    }
    if !app.agents.lock().unwrap().contains_key(&id) {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
    }
    Ok(name)
}

#[derive(Deserialize)]
pub struct Where {
    #[serde(default)]
    path: String,
}

/// A folder's entries, folders first; with no path, the person's home.
pub async fn list(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Query(w): Query<Where>) -> ApiResult<Json<Value>> {
    allowed(&app, &user, id)?;
    let mut path = w.path;
    let mut downloads = Value::Null;
    if path.is_empty() {
        let mut home = Call::start(&app, id, json!({ "op": "home" }))?;
        let h = home.text().await?;
        path = h["path"].as_str().unwrap_or("/").to_owned();
        downloads = h["downloads"].clone();
    }
    let mut call = Call::start(&app, id, json!({ "op": "list", "path": path }))?;
    let answer = call.text().await?;
    let mut entries: Vec<Value> = answer["entries"].as_array().cloned().unwrap_or_default();
    entries.sort_by(|a, b| {
        let (da, db) = (a["dir"].as_bool().unwrap_or(false), b["dir"].as_bool().unwrap_or(false));
        db.cmp(&da).then_with(|| {
            a["name"].as_str().unwrap_or("").to_lowercase().cmp(&b["name"].as_str().unwrap_or("").to_lowercase())
        })
    });
    Ok(Json(json!({ "path": path, "entries": entries, "downloads": downloads })))
}

/// The last part of [path], whichever separator it uses.
fn file_name(path: &str) -> &str {
    path.trim_end_matches(['/', '\\']).rsplit(['/', '\\']).next().unwrap_or("file")
}

/// A file's bytes, streamed from the computer.
pub async fn download(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Query(w): Query<Where>,
) -> ApiResult<Response> {
    let name = allowed(&app, &user, id)?;
    let mut call = Call::start(&app, id, json!({ "op": "read", "path": w.path }))?;
    let head = call.text().await?;
    let size = head["size"].as_u64();
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "file_downloaded", Some((id, &name)), json!({ "path": w.path, "size": size }), &ip);
    let stream = futures_util::stream::unfold(Some(call), |state| async move {
        let mut call = state?;
        loop {
            match tokio::time::timeout(ANSWER_WITHIN, call.rx.recv()).await {
                Ok(Some(Frame::Bin(b))) => return Some((Ok::<Bytes, std::io::Error>(Bytes::from(b[4..].to_vec())), Some(call))),
                Ok(Some(Frame::Text(v))) => {
                    if v["done"].as_bool() == Some(true) {
                        return None;
                    }
                    if let Some(e) = v["error"].as_str() {
                        return Some((Err(std::io::Error::other(e.to_owned())), None));
                    }
                }
                _ => return Some((Err(std::io::Error::other("the transfer stopped")), None)),
            }
        }
    });
    let file = file_name(&w.path).chars().filter(|c| !c.is_control() && *c != '"' && *c != '\\').collect::<String>();
    let ascii: String = file.chars().map(|c| if c.is_ascii() { c } else { '_' }).collect();
    let mut response = Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(
            header::CONTENT_DISPOSITION,
            format!("attachment; filename=\"{ascii}\"; filename*=UTF-8''{}", urlencode(&file)),
        );
    if let Some(n) = size {
        response = response.header(header::CONTENT_LENGTH, n);
    }
    response.body(Body::from_stream(stream)).map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't start the download."))
}

fn urlencode(s: &str) -> String {
    s.bytes()
        .map(|b| if b.is_ascii_alphanumeric() || b"-._~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") })
        .collect()
}

/// A file sent to the computer, to the full path in `path` (written beside
/// it and moved into place once whole).
pub async fn upload(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Query(w): Query<Where>,
    body: Body,
) -> ApiResult<Json<Value>> {
    let name = allowed(&app, &user, id)?;
    if w.path.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Where should it go?"));
    }
    let mut call = Call::start(&app, id, json!({ "op": "write", "path": w.path }))?;
    let ready = call.text().await?;
    if ready["ready"].as_bool() != Some(true) {
        return Err(ApiError::new(StatusCode::BAD_GATEWAY, "The computer wouldn't take it."));
    }
    let mut stream = body.into_data_stream();
    let mut total = 0usize;
    // Stopped at the computer (its tray's Stop), or refused there: nothing
    // more goes to it, and the rest is read and dropped so the browser
    // hears why rather than a broken connection.
    let mut refused: Option<ApiError> = None;
    while let Some(part) = stream.next().await {
        let part = part.map_err(|_| ApiError::new(StatusCode::BAD_REQUEST, "The upload broke off."))?;
        total += part.len();
        if total > UPLOAD_MAX {
            return Err(ApiError::new(StatusCode::PAYLOAD_TOO_LARGE, format!("Up to {} MB at a time.", UPLOAD_MAX / 1_000_000)));
        }
        while refused.is_none() {
            match call.rx.try_recv() {
                Ok(Frame::Text(v)) => refused = refusal(&v),
                Ok(Frame::Bin(_)) => {}
                Err(_) => break,
            }
        }
        if refused.is_some() {
            continue;
        }
        for piece in part.chunks(CHUNK) {
            let mut frame = Vec::with_capacity(4 + piece.len());
            frame.extend_from_slice(&call.id.to_be_bytes());
            frame.extend_from_slice(piece);
            call.send(json!({ "type": "files_bin", "b64": base64::engine::general_purpose::STANDARD.encode(frame) }))?;
        }
        // The agent writes as it hears; a short pause now and then keeps the
        // server from far outrunning it.
        if total % (4 * 1024 * 1024) < part.len() {
            tokio::time::sleep(Duration::from_millis(40)).await;
        }
    }
    if let Some(e) = refused {
        return Err(e);
    }
    call.send(json!({ "type": "files", "req": { "op": "end", "id": call.id } }))?;
    // The agent's answer to the end, after everything it was sent.
    let done = tokio::time::timeout(Duration::from_secs(60 + (total / 1_000_000) as u64), call.text())
        .await
        .map_err(|_| ApiError::new(StatusCode::GATEWAY_TIMEOUT, "The computer didn't finish writing it."))??;
    if done["done"].as_bool() != Some(true) {
        return Err(ApiError::new(StatusCode::BAD_GATEWAY, "The computer didn't finish writing it."));
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "file_uploaded", Some((id, &name)), json!({ "path": w.path, "size": total }), &ip);
    Ok(Json(json!({ "ok": true, "size": total })))
}

#[derive(Deserialize)]
pub struct Change {
    op: String,
    #[serde(default)]
    path: String,
    #[serde(default)]
    from: String,
    #[serde(default)]
    to: String,
}

/// Makes a folder, renames, or deletes (a folder with all in it).
pub async fn change(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>, Json(c): Json<Change>) -> ApiResult<Json<Value>> {
    let name = allowed(&app, &user, id)?;
    let req = match c.op.as_str() {
        "mkdir" => json!({ "op": "mkdir", "path": c.path }),
        "rename" => json!({ "op": "rename", "from": c.from, "to": c.to }),
        "delete" => json!({ "op": "delete", "path": c.path }),
        _ => return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't something to do to a file.")),
    };
    let mut call = Call::start(&app, id, req)?;
    call.text().await?;
    let kind = match c.op.as_str() {
        "mkdir" => "folder_made",
        "rename" => "file_renamed",
        _ => "file_deleted",
    };
    let detail = if c.op == "rename" { json!({ "from": c.from, "to": c.to }) } else { json!({ "path": c.path }) };
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), kind, Some((id, &name)), detail, &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod whole_tests {
    use super::whole;
    use serde_json::json;

    #[test]
    fn a_long_folder_in_parts_is_listed_whole() {
        let mut parts = Vec::new();
        assert!(whole(&mut parts, json!({ "id": 1, "entries": [{ "name": "a" }], "more": true })).is_none());
        assert!(whole(&mut parts, json!({ "id": 1, "entries": [{ "name": "b" }], "more": true })).is_none());
        let v = whole(&mut parts, json!({ "id": 1, "entries": [{ "name": "c" }] })).unwrap();
        let names: Vec<&str> = v["entries"].as_array().unwrap().iter().map(|e| e["name"].as_str().unwrap()).collect();
        assert_eq!(names, ["a", "b", "c"]);
        // Anything else as it came.
        assert_eq!(whole(&mut Vec::new(), json!({ "id": 2, "ok": true })), Some(json!({ "id": 2, "ok": true })));
    }
}

#[cfg(test)]
mod refusal_tests {
    use super::refusal;
    use axum::http::StatusCode;
    use serde_json::json;

    #[test]
    fn a_stop_at_the_computer_is_gone_and_an_error_a_bad_request() {
        let stopped = refusal(&json!({ "id": 1, "error": "They stopped this transfer", "stopped": true })).unwrap();
        assert_eq!((stopped.0, stopped.1.as_str()), (StatusCode::GONE, "They stopped this transfer"));
        let failed = refusal(&json!({ "id": 1, "error": "Disk full" })).unwrap();
        assert_eq!(failed.0, StatusCode::BAD_REQUEST);
        assert!(refusal(&json!({ "id": 1, "ready": true })).is_none());
    }
}
