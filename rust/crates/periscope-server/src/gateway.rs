//! Saved hosts and a terminal in the browser: each person keeps a list of
//! machines (name, address, port, user) on the server, and opens an SSH
//! session to one from the web console. The server makes the SSH connection
//! (so it must be able to reach the machine) and passes the terminal's bytes
//! over a WebSocket; the password or key is typed in the browser each time and
//! is never stored. The machine's host key is remembered the first time it's
//! trusted (asked about, with its fingerprint) and a changed one is refused
//! until the person says otherwise.
//!
//! Off by default: an admin turns it on (Settings, or PERISCOPE_WEB_TERMINAL),
//! because the server then opens connections wherever its people point it.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use axum::Json;
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::Response;
use rusqlite::{OptionalExtension, params};
use russh::client::{self, Handler};
use russh::keys::{HashAlg, PrivateKeyWithHashAlg, PublicKey};
use russh::{ChannelMsg, Disconnect};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

/// Whether the web terminal is on: PERISCOPE_WEB_TERMINAL says so when set
/// (and locks the setting), else what an admin chose; off until then.
pub fn enabled(app: &App) -> bool {
    match env_choice() {
        Some(on) => on,
        None => app
            .db
            .lock()
            .unwrap()
            .query_row("SELECT value FROM settings WHERE key = 'web_terminal'", [], |r| r.get::<_, String>(0))
            .optional()
            .ok()
            .flatten()
            .is_some_and(|v| v == "on"),
    }
}

/// The environment's word on it, if it gave one.
pub fn env_choice() -> Option<bool> {
    match std::env::var("PERISCOPE_WEB_TERMINAL").ok()?.trim().to_ascii_lowercase().as_str() {
        "on" | "1" | "true" | "yes" => Some(true),
        "off" | "0" | "false" | "no" => Some(false),
        _ => None,
    }
}

fn require(app: &App) -> ApiResult<()> {
    if enabled(app) {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::FORBIDDEN, "The web terminal is off. An admin can turn it on in Settings."))
    }
}

/// The person's saved hosts.
pub async fn list(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let hosts = db
        .prepare("SELECT id, label, address, port, username, host_key IS NOT NULL FROM saved_hosts WHERE user_id = ?1 ORDER BY label COLLATE NOCASE")?
        .query_map(params![user.id], |r| {
            Ok(json!({ "id": r.get::<_, i64>(0)?, "label": r.get::<_, String>(1)?, "address": r.get::<_, String>(2)?, "port": r.get::<_, i64>(3)?, "username": r.get::<_, String>(4)?, "trusted": r.get::<_, bool>(5)? }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    drop(db);
    Ok(Json(json!({ "enabled": enabled(&app), "hosts": hosts })))
}

#[derive(Deserialize)]
pub struct Host {
    label: String,
    address: String,
    #[serde(default = "ssh_port")]
    port: i64,
    #[serde(default)]
    username: String,
}

fn ssh_port() -> i64 {
    22
}

fn check(h: &Host) -> ApiResult<()> {
    let bad = |m: &str| Err(ApiError::new(StatusCode::BAD_REQUEST, m.to_owned()));
    if h.label.trim().is_empty() || h.label.chars().count() > 60 {
        return bad("A name up to 60 characters.");
    }
    let a = h.address.trim();
    if a.is_empty() || a.len() > 253 || a.chars().any(|c| c.is_whitespace() || c.is_control() || c == '/') {
        return bad("That isn't a host name or address.");
    }
    if !(1..=65535).contains(&h.port) {
        return bad("The port is 1 to 65535.");
    }
    if h.username.chars().count() > 64 || h.username.chars().any(char::is_control) {
        return bad("That isn't a user name.");
    }
    Ok(())
}

/// Saves a host.
pub async fn add(State(app): State<Arc<App>>, user: User, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    db.execute(
        "INSERT INTO saved_hosts (user_id, label, address, port, username, created) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![user.id, h.label.trim(), h.address.trim(), h.port, h.username.trim(), now()],
    )?;
    Ok(Json(json!({ "id": db.last_insert_rowid() })))
}

/// Changes a host. A new address or port forgets its host key.
pub async fn change(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    let n = db.execute(
        "UPDATE saved_hosts SET label = ?1, username = ?2,
            host_key = CASE WHEN address = ?3 AND port = ?4 THEN host_key ELSE NULL END, address = ?3, port = ?4
         WHERE id = ?5 AND user_id = ?6",
        params![h.label.trim(), h.username.trim(), h.address.trim(), h.port, id, user.id],
    )?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    }
    Ok(Json(json!({ "ok": true })))
}

/// Removes a host.
pub async fn remove(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let n = app.db.lock().unwrap().execute("DELETE FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![id, user.id])?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    }
    Ok(Json(json!({ "ok": true })))
}

/// What the SSH client says about the host key it was shown.
#[derive(Default)]
struct Seen {
    fingerprint: Option<String>,
}

struct Client {
    /// The key this host was trusted with, and the one the person just
    /// confirmed.
    known: Option<String>,
    trust: Option<String>,
    seen: Arc<Mutex<Seen>>,
}

impl Handler for Client {
    type Error = russh::Error;

    async fn check_server_key(&mut self, key: &PublicKey) -> Result<bool, Self::Error> {
        let fp = key.fingerprint(HashAlg::Sha256).to_string();
        self.seen.lock().unwrap().fingerprint = Some(fp.clone());
        Ok(self.known.as_deref() == Some(fp.as_str()) || self.trust.as_deref() == Some(fp.as_str()))
    }
}

/// The terminal: a WebSocket to the browser, an SSH session to the host.
pub async fn terminal(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
    Path(id): Path<i64>,
    ws: WebSocketUpgrade,
) -> ApiResult<Response> {
    require(&app)?;
    // A page on another site mustn't be able to open this with the person's cookie.
    let host = headers.get("host").and_then(|h| h.to_str().ok()).unwrap_or("");
    if let Some(origin) = headers.get("origin").and_then(|o| o.to_str().ok())
        && origin.split("://").nth(1).unwrap_or("") != host
    {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "That page isn't this server's."));
    }
    let saved: Option<(String, String, i64, String, Option<String>)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT label, address, port, username, host_key FROM saved_hosts WHERE id = ?1 AND user_id = ?2",
            params![id, user.id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .optional()?;
    let Some(saved) = saved else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    };
    Ok(ws.on_upgrade(move |socket| async move {
        if let Err(e) = run(app, user, ip, id, saved, socket).await {
            eprintln!("web terminal: {e:#}");
        }
    }))
}

#[derive(Deserialize)]
struct Start {
    #[serde(default)]
    username: String,
    #[serde(default)]
    password: String,
    #[serde(default)]
    key: String,
    #[serde(default)]
    passphrase: String,
    #[serde(default)]
    trust: Option<String>,
    cols: Option<u32>,
    rows: Option<u32>,
}

async fn say(socket: &mut WebSocket, v: Value) {
    let _ = socket.send(Message::Text(v.to_string().into())).await;
}

async fn run(
    app: Arc<App>,
    user: User,
    ip: ClientIp,
    id: i64,
    (label, address, port, saved_user, known): (String, String, i64, String, Option<String>),
    mut socket: WebSocket,
) -> anyhow::Result<()> {
    // The first message: how to sign in, and how big the window is.
    let first = tokio::time::timeout(Duration::from_secs(60), socket.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let Ok(start) = serde_json::from_str::<Start>(text.as_str()) else { return Ok(()) };
    let username = if start.username.trim().is_empty() { saved_user.clone() } else { start.username.trim().to_owned() };
    if username.is_empty() {
        say(&mut socket, json!({ "type": "error", "error": "Which user should it sign in as?" })).await;
        return Ok(());
    }
    let seen = Arc::new(Mutex::new(Seen::default()));
    let config = Arc::new(client::Config { inactivity_timeout: Some(Duration::from_secs(3600)), ..Default::default() });
    let handler = Client { known: known.clone(), trust: start.trust.clone(), seen: seen.clone() };
    let connecting = tokio::time::timeout(Duration::from_secs(15), client::connect(config, (address.as_str(), port as u16), handler)).await;
    let mut session = match connecting {
        Ok(Ok(s)) => s,
        Ok(Err(e)) => {
            // Refused for its key: the person is asked about it.
            let shown = seen.lock().unwrap().fingerprint.clone();
            if let Some(fp) = shown {
                say(&mut socket, json!({ "type": "hostkey", "fingerprint": fp, "changed": known.is_some() })).await;
            } else {
                say(&mut socket, json!({ "type": "error", "error": format!("Couldn't connect to {address}:{port}: {e}") })).await;
            }
            return Ok(());
        }
        Err(_) => {
            say(&mut socket, json!({ "type": "error", "error": format!("{address}:{port} didn't answer in time.") })).await;
            return Ok(());
        }
    };
    // Trusted now: remembered.
    let trusted_now = seen.lock().unwrap().fingerprint.clone();
    if let Some(fp) = trusted_now
        && known.as_deref() != Some(fp.as_str())
    {
        let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![fp, id]);
    }
    let signed_in = if !start.key.trim().is_empty() {
        match russh::keys::decode_secret_key(&start.key, if start.passphrase.is_empty() { None } else { Some(start.passphrase.as_str()) }) {
            Ok(key) => {
                let hash = session.best_supported_rsa_hash().await.ok().flatten().flatten();
                session.authenticate_publickey(&username, PrivateKeyWithHashAlg::new(Arc::new(key), hash)).await.map(|r| r.success())
            }
            Err(e) => {
                say(&mut socket, json!({ "type": "error", "error": format!("That key can't be read: {e}") })).await;
                return Ok(());
            }
        }
    } else {
        session.authenticate_password(&username, &start.password).await.map(|r| r.success())
    };
    if !matches!(signed_in, Ok(true)) {
        say(&mut socket, json!({ "type": "error", "error": "The host refused that sign-in." })).await;
        return Ok(());
    }
    let mut channel = session.channel_open_session().await?;
    channel.request_pty(false, "xterm-256color", start.cols.unwrap_or(80), start.rows.unwrap_or(24), 0, 0, &[]).await?;
    channel.request_shell(true).await?;
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "terminal_opened", None, json!({ "host": label, "address": format!("{address}:{port}"), "as": username }), &ip);
    say(&mut socket, json!({ "type": "ready" })).await;
    loop {
        tokio::select! {
            incoming = socket.recv() => {
                match incoming {
                    Some(Ok(Message::Binary(bytes))) => {
                        if channel.data(&bytes[..]).await.is_err() {
                            break;
                        }
                    }
                    Some(Ok(Message::Text(text))) => {
                        if let Ok(v) = serde_json::from_str::<Value>(text.as_str())
                            && v["type"] == "resize"
                        {
                            let _ = channel
                                .window_change(v["cols"].as_u64().unwrap_or(80) as u32, v["rows"].as_u64().unwrap_or(24) as u32, 0, 0)
                                .await;
                        }
                    }
                    Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break,
                    _ => {}
                }
            }
            msg = channel.wait() => {
                match msg {
                    Some(ChannelMsg::Data { data }) | Some(ChannelMsg::ExtendedData { data, .. }) => {
                        if socket.send(Message::Binary(data.to_vec().into())).await.is_err() {
                            break;
                        }
                    }
                    Some(ChannelMsg::ExitStatus { .. }) => {}
                    Some(ChannelMsg::Eof) | Some(ChannelMsg::Close) | None => break,
                    _ => {}
                }
            }
        }
    }
    say(&mut socket, json!({ "type": "closed" })).await;
    let _ = session.disconnect(Disconnect::ByApplication, "", "en").await;
    Ok(())
}
