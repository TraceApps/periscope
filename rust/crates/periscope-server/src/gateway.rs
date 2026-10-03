//! Saved hosts and remote access in the browser: each person keeps a list of
//! machines (name, protocol, address, port, user) on the server, optionally
//! shared with everyone or with some people, and opens an SSH terminal (here)
//! or a VNC or RDP desktop (screen.rs) to one from the web console. The server makes the SSH connection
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

pub(crate) fn require(app: &App) -> ApiResult<()> {
    if enabled(app) {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::FORBIDDEN, "The web terminal is off. An admin can turn it on in Settings."))
    }
}

/// A saved host a person may open, and who owns it.
pub(crate) struct Row {
    pub label: String,
    pub protocol: String,
    pub address: String,
    pub port: i64,
    pub username: String,
    pub host_key: Option<String>,
    pub owner: i64,
    pub auth: String,
    pub options: String,
}

/// Host [id], if [user] owns it or it's shared with them (or everyone).
pub(crate) fn usable_host(app: &App, user: &User, id: i64) -> ApiResult<Option<Row>> {
    Ok(app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT label, protocol, address, port, username, host_key, user_id, auth, options FROM saved_hosts h
             WHERE id = ?1 AND (user_id = ?2 OR shared = 1 OR EXISTS (SELECT 1 FROM saved_host_shares s WHERE s.host_id = h.id AND s.user_id = ?2) OR (grp != '' AND EXISTS (
                SELECT 1 FROM saved_folders f WHERE f.user_id = h.user_id AND f.name = h.grp AND (f.shared = 1 OR EXISTS (
                    SELECT 1 FROM saved_folder_shares s WHERE s.user_id = f.user_id AND s.name = f.name AND s.with_user = ?2)))))",
            params![id, user.id],
            |r| Ok(Row { label: r.get(0)?, protocol: r.get(1)?, address: r.get(2)?, port: r.get(3)?, username: r.get(4)?, host_key: r.get(5)?, owner: r.get(6)?, auth: r.get(7)?, options: r.get(8)? }),
        )
        .optional()?)
}

/// A page on another site mustn't open a WebSocket with the person's cookie.
pub(crate) fn same_origin(headers: &HeaderMap) -> ApiResult<()> {
    let host = headers.get("host").and_then(|h| h.to_str().ok()).unwrap_or("");
    if let Some(origin) = headers.get("origin").and_then(|o| o.to_str().ok())
        && origin.split("://").nth(1).unwrap_or("") != host
    {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "That page isn't this server's."));
    }
    Ok(())
}

/// The hosts this person may open: their own, and those shared with them.
pub async fn list(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let hosts = db
        .prepare(
            "SELECT h.id, h.label, h.protocol, h.address, h.port, h.username, h.host_key IS NOT NULL, h.user_id, u.name, h.shared, h.grp, h.auth, h.options
             FROM saved_hosts h JOIN users u ON u.id = h.user_id
             WHERE h.user_id = ?1 OR h.shared = 1 OR EXISTS (SELECT 1 FROM saved_host_shares s WHERE s.host_id = h.id AND s.user_id = ?1)
                OR (h.grp != '' AND EXISTS (SELECT 1 FROM saved_folders f WHERE f.user_id = h.user_id AND f.name = h.grp AND (f.shared = 1 OR EXISTS (
                    SELECT 1 FROM saved_folder_shares s WHERE s.user_id = f.user_id AND s.name = f.name AND s.with_user = ?1))))
             ORDER BY h.label COLLATE NOCASE",
        )?
        .query_map(params![user.id], |r| {
            let id: i64 = r.get(0)?;
            Ok((id, r.get::<_, i64>(7)?, json!({
                "id": id, "label": r.get::<_, String>(1)?, "protocol": r.get::<_, String>(2)?, "address": r.get::<_, String>(3)?,
                "port": r.get::<_, i64>(4)?, "username": r.get::<_, String>(5)?, "trusted": r.get::<_, bool>(6)?,
                "owner": r.get::<_, String>(8)?, "shared": r.get::<_, bool>(9)?, "group": r.get::<_, String>(10)?, "auth": r.get::<_, String>(11)?,
                "options": serde_json::from_str::<Value>(&r.get::<_, String>(12)?).unwrap_or_else(|_| json!({})),
            })))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let mut out = Vec::new();
    for (id, owner, mut v) in hosts {
        v["mine"] = json!(owner == user.id);
        if owner == user.id {
            let people: Vec<i64> = db
                .prepare("SELECT user_id FROM saved_host_shares WHERE host_id = ?1")?
                .query_map(params![id], |r| r.get(0))?
                .collect::<Result<_, _>>()?;
            v["shared_with"] = json!(people);
        }
        out.push(v);
    }
    // The folders you share, and who with.
    let mut folders = Vec::new();
    for name in own_folders(&db, user.id)? {
        let shared: bool = db
            .query_row("SELECT shared FROM saved_folders WHERE user_id = ?1 AND name = ?2", params![user.id, name], |r| r.get(0))
            .optional()?
            .unwrap_or(false);
        let with: Vec<i64> = db
            .prepare("SELECT with_user FROM saved_folder_shares WHERE user_id = ?1 AND name = ?2")?
            .query_map(params![user.id, name], |r| r.get(0))?
            .collect::<Result<_, _>>()?;
        folders.push(json!({ "name": name, "shared": shared, "shared_with": with }));
    }
    drop(db);
    Ok(Json(json!({ "enabled": enabled(&app), "hosts": out, "folders": folders })))
}

/// Forgets who a folder was shared with once no host of this person is in it.
/// Otherwise a later folder of the same name would be open to the same people
/// from the first moment, with nothing on the page to say so.
fn prune_folders(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<()> {
    for table in ["saved_folders", "saved_folder_shares"] {
        db.execute(
            &format!("DELETE FROM {table} WHERE user_id = ?1 AND name NOT IN (SELECT grp FROM saved_hosts WHERE user_id = ?1 AND grp != '')"),
            params![user],
        )?;
    }
    Ok(())
}

/// The names of this person's folders: those their hosts are in, and any shared.
fn own_folders(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Vec<String>> {
    db.prepare(
        "SELECT grp FROM saved_hosts WHERE user_id = ?1 AND grp != ''
         UNION SELECT name FROM saved_folders WHERE user_id = ?1 ORDER BY 1 COLLATE NOCASE",
    )?
    .query_map(params![user], |r| r.get(0))?
    .collect()
}

#[derive(Deserialize)]
pub struct Host {
    label: String,
    #[serde(default = "ssh")]
    protocol: String,
    address: String,
    #[serde(default)]
    port: Option<i64>,
    #[serde(default)]
    username: String,
    /// The folder it's kept in ("" for none).
    #[serde(default)]
    group: String,
    /// RDP sign-in security: auto, tls or nla ("" is auto).
    #[serde(default)]
    auth: String,
    /// Picture and connection choices for a desktop host (see [valid_options]).
    #[serde(default)]
    options: Value,
}

/// What a desktop host's options may hold: quality (auto, best, balanced or
/// bandwidth), scale (100 to 500 percent), layout (a Windows keyboard layout
/// id), size ("1920x1080", or empty to follow the window) and the desktop
/// effects (wallpaper, animations, visual_styles, font_smoothing: on or off),
/// and how it connects (gateway, gateway_user, sound, drive, view_only).
pub(crate) fn valid_options(v: &Value) -> bool {
    let Some(o) = v.as_object() else { return v.is_null() };
    o.iter().all(|(k, val)| match k.as_str() {
        "quality" => matches!(val.as_str(), Some("auto" | "best" | "balanced" | "bandwidth")),
        "scale" => val.as_u64().is_some_and(|n| (100..=500).contains(&n)),
        "layout" => val.as_u64().is_some_and(|n| n <= 0xffff),
        "size" => val.as_str().is_some_and(|s| {
            s.is_empty()
                || s.split_once('x').is_some_and(|(w, h)| {
                    w.parse::<u16>().is_ok_and(|w| (640..=3840).contains(&w)) && h.parse::<u16>().is_ok_and(|h| (480..=2160).contains(&h))
                })
        }),
        "wallpaper" | "animations" | "visual_styles" | "font_smoothing" => val.is_boolean() || val.is_null(),
        // How it connects: through a Remote Desktop Gateway (host and port, and
        // its user name; the password is typed each time), with sound, with a
        // session folder, and whether it starts view only.
        "gateway" | "gateway_user" => val.as_str().is_some_and(|s| s.chars().count() <= 255 && !s.chars().any(char::is_control)),
        "sound" | "drive" | "view_only" => val.is_boolean(),
        _ => false,
    })
}

/// The options the app has settings for; the web's own (text size) stay when
/// the app writes the rest.
const APP_OPTIONS: [&str; 7] = ["quality", "layout", "size", "wallpaper", "animations", "visual_styles", "font_smoothing"];

/// [old] with the app's keys replaced by [new]'s (those it left out are gone),
/// and the keys only the web keeps left alone.
fn merge_app_options(old: &Value, new: &Value) -> Value {
    let mut out = old.as_object().cloned().unwrap_or_default();
    for k in APP_OPTIONS {
        out.remove(k);
    }
    if let Some(n) = new.as_object() {
        for (k, v) in n {
            if APP_OPTIONS.contains(&k.as_str()) && !v.is_null() {
                out.insert(k.clone(), v.clone());
            }
        }
    }
    Value::Object(out)
}

/// The stored form of options: an object, `{}` for none.
fn options_of(v: &Value) -> String {
    if v.is_object() { v.to_string() } else { "{}".to_owned() }
}

/// The stored form of a sign-in security choice.
fn auth_of(a: &str) -> &str {
    if a.is_empty() { "auto" } else { a }
}

fn ssh() -> String {
    "ssh".to_owned()
}

impl Host {
    /// The port, or the protocol's own.
    fn port(&self) -> i64 {
        self.port.unwrap_or(match self.protocol.as_str() {
            "vnc" => 5900,
            "rdp" => 3389,
            _ => 22,
        })
    }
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
    if !["ssh", "vnc", "rdp"].contains(&h.protocol.as_str()) {
        return bad("That protocol isn't one of SSH, VNC or RDP.");
    }
    if !(1..=65535).contains(&h.port()) {
        return bad("The port is 1 to 65535.");
    }
    if h.username.chars().count() > 64 || h.username.chars().any(char::is_control) {
        return bad("That isn't a user name.");
    }
    if h.group.chars().count() > 60 || h.group.chars().any(char::is_control) {
        return bad("A folder name up to 60 characters.");
    }
    if !valid_options(&h.options) {
        return bad("Those display options aren't ones this knows.");
    }
    if !matches!(h.auth.as_str(), "" | "auto" | "tls" | "nla") {
        return bad("Sign-in security is automatic, TLS only or NLA.");
    }
    Ok(())
}

/// Saves a host.
pub async fn add(State(app): State<Arc<App>>, user: User, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    db.execute(
        "INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, auth, options) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
        params![user.id, h.label.trim(), h.protocol, h.address.trim(), h.port(), h.username.trim(), h.group.trim(), now(), auth_of(&h.auth), options_of(&h.options)],
    )?;
    Ok(Json(json!({ "id": db.last_insert_rowid() })))
}

/// Changes a host. A new address or port forgets its host key.
pub async fn change(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    let n = db.execute(
        "UPDATE saved_hosts SET label = ?1, username = ?2, protocol = ?7, grp = ?8, auth = ?9, options = ?10,
            host_key = CASE WHEN address = ?3 AND port = ?4 AND protocol = ?7 THEN host_key ELSE NULL END, address = ?3, port = ?4
         WHERE id = ?5 AND user_id = ?6",
        params![h.label.trim(), h.username.trim(), h.address.trim(), h.port(), id, user.id, h.protocol, h.group.trim(), auth_of(&h.auth), options_of(&h.options)],
    )?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    }
    prune_folders(&db, user.id)?;
    Ok(Json(json!({ "ok": true })))
}

/// Removes a host.
pub async fn remove(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let n = db.execute("DELETE FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![id, user.id])?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    }
    prune_folders(&db, user.id)?;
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
    same_origin(&headers)?;
    let Some(row) = usable_host(&app, &user, id)? else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    };
    if row.protocol != "ssh" {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That host is opened as a remote desktop."));
    }
    // A host shared with someone: its key is confirmed by each person, and kept
    // only for its owner.
    let keeps = row.owner == user.id;
    let saved = (row.label, row.address, row.port, row.username, row.host_key, keeps);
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
    (label, address, port, saved_user, known, keeps): (String, String, i64, String, Option<String>, bool),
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
    if keeps
        && let Some(fp) = trusted_now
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

#[derive(Deserialize)]
pub struct Shares {
    #[serde(default)]
    everyone: bool,
    #[serde(default)]
    users: Vec<i64>,
}

/// Who a host is shared with: everyone on the server, or these people.
pub async fn share(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Json(s): Json<Shares>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let db = app.db.lock().unwrap();
    let owns: Option<i64> = db
        .query_row("SELECT id FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![id, user.id], |r| r.get(0))
        .optional()?;
    if owns.is_none() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such host."));
    }
    db.execute("UPDATE saved_hosts SET shared = ?1 WHERE id = ?2", params![s.everyone, id])?;
    db.execute("DELETE FROM saved_host_shares WHERE host_id = ?1", params![id])?;
    for u in s.users.iter().filter(|u| **u != user.id) {
        // Only people who exist.
        db.execute(
            "INSERT OR IGNORE INTO saved_host_shares (host_id, user_id) SELECT ?1, id FROM users WHERE id = ?2",
            params![id, u],
        )?;
    }
    Ok(Json(json!({ "ok": true })))
}

/// One of the apps' hosts, as mirrored here (no passwords or keys, ever):
/// [client_id] is the app's own id for it, so the two lists can be matched.
#[derive(Deserialize, serde::Serialize)]
pub struct Mirrored {
    client_id: String,
    label: String,
    protocol: String,
    address: String,
    port: i64,
    #[serde(default)]
    username: String,
    #[serde(default)]
    group: String,
    #[serde(default)]
    auth: String,
    /// What the app holds of the display options (see [APP_OPTIONS]).
    #[serde(default)]
    options: Value,
}

fn mirrored_list(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Vec<Mirrored>> {
    // Hosts made on the web get an id the app can adopt.
    db.execute(
        "UPDATE saved_hosts SET client_id = lower(hex(randomblob(16))) WHERE user_id = ?1 AND client_id IS NULL",
        params![user],
    )?;
    db.prepare("SELECT client_id, label, protocol, address, port, username, grp, auth, options FROM saved_hosts WHERE user_id = ?1 ORDER BY id")?
        .query_map(params![user], |r| {
            Ok(Mirrored { client_id: r.get(0)?, label: r.get(1)?, protocol: r.get(2)?, address: r.get(3)?, port: r.get(4)?, username: r.get(5)?, group: r.get(6)?, auth: r.get(7)?, options: serde_json::from_str(&r.get::<_, String>(8)?).unwrap_or_else(|_| json!({})) })
        })?
        .collect()
}

/// This person's saved hosts for an app to match against its own.
pub async fn mirror_get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    require(&app)?;
    let list = mirrored_list(&app.db.lock().unwrap(), user.id)?;
    Ok(Json(json!({ "hosts": list })))
}

#[derive(Deserialize)]
pub struct MirrorPut {
    #[serde(default)]
    hosts: Vec<Mirrored>,
    #[serde(default)]
    deleted: Vec<String>,
}

/// An app's version of the hosts it mirrors: added or changed ones, and ones it
/// removed. What the app doesn't mention stays.
pub async fn mirror_put(State(app): State<Arc<App>>, user: User, Json(m): Json<MirrorPut>) -> ApiResult<Json<Value>> {
    require(&app)?;
    if m.hosts.len() > 500 || m.deleted.len() > 500 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That's more hosts than this keeps."));
    }
    let db = app.db.lock().unwrap();
    let tx = db.unchecked_transaction()?;
    for h in &m.hosts {
        let check_as = Host { label: h.label.clone(), protocol: h.protocol.clone(), address: h.address.clone(), port: Some(h.port), username: h.username.clone(), group: h.group.clone(), auth: h.auth.clone(), options: h.options.clone() };
        if h.client_id.is_empty() || h.client_id.len() > 64 || check(&check_as).is_err() {
            continue;
        }
        // What the app doesn't hold (the web's text size) stays as it was.
        let old: Value = tx
            .query_row("SELECT options FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2", params![user.id, h.client_id], |r| r.get::<_, String>(0))
            .ok()
            .and_then(|s| serde_json::from_str(&s).ok())
            .unwrap_or_else(|| json!({}));
        let merged = merge_app_options(&old, &h.options);
        tx.execute(
            "INSERT INTO saved_hosts (user_id, client_id, label, protocol, address, port, username, grp, created, auth, options) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?9, ?8, ?10, ?11)
             ON CONFLICT (user_id, client_id) WHERE client_id IS NOT NULL DO UPDATE SET
                label = excluded.label, username = excluded.username, grp = excluded.grp, auth = excluded.auth, options = excluded.options,
                host_key = CASE WHEN saved_hosts.address = excluded.address AND saved_hosts.port = excluded.port AND saved_hosts.protocol = excluded.protocol THEN saved_hosts.host_key ELSE NULL END,
                address = excluded.address, port = excluded.port, protocol = excluded.protocol",
            params![user.id, h.client_id, h.label.trim(), h.protocol, h.address.trim(), h.port, h.username.trim(), now(), h.group.trim(), auth_of(&h.auth), options_of(&merged)],
        )?;
    }
    for id in &m.deleted {
        tx.execute("DELETE FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2", params![user.id, id])?;
    }
    tx.commit()?;
    prune_folders(&db, user.id)?;
    let list = mirrored_list(&db, user.id)?;
    Ok(Json(json!({ "hosts": list })))
}

#[derive(Deserialize)]
pub struct FolderShares {
    name: String,
    #[serde(default)]
    everyone: bool,
    #[serde(default)]
    users: Vec<i64>,
}

/// Who a folder of hosts is shared with: everyone on the server, or these
/// people. Every host in it (now or later) opens for them, with their own password.
pub async fn share_folder(State(app): State<Arc<App>>, user: User, Json(s): Json<FolderShares>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let name = s.name.trim().to_owned();
    if name.is_empty() || name.chars().count() > 60 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Which folder?"));
    }
    let db = app.db.lock().unwrap();
    let hosts: i64 = db.query_row("SELECT COUNT(*) FROM saved_hosts WHERE user_id = ?1 AND grp = ?2", params![user.id, name], |r| r.get(0))?;
    if hosts == 0 {
        prune_folders(&db, user.id)?;
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That folder has no hosts in it."));
    }
    db.execute(
        "INSERT INTO saved_folders (user_id, name, shared) VALUES (?1, ?2, ?3)
         ON CONFLICT (user_id, name) DO UPDATE SET shared = excluded.shared",
        params![user.id, name, s.everyone],
    )?;
    db.execute("DELETE FROM saved_folder_shares WHERE user_id = ?1 AND name = ?2", params![user.id, name])?;
    for u in s.users.iter().filter(|u| **u != user.id) {
        db.execute(
            "INSERT OR IGNORE INTO saved_folder_shares (user_id, name, with_user) SELECT ?1, ?2, id FROM users WHERE id = ?3",
            params![user.id, name, u],
        )?;
    }
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_folder_forgets_its_shares_when_it_empties() {
        let dir = std::env::temp_dir().join(format!("periscope-folders-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alice"), (2, "bob")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created) VALUES (1, 'a', 'ssh', 'h', 22, '', 'Clients', 0)", []).unwrap();
        db.execute("INSERT INTO saved_folders (user_id, name, shared) VALUES (1, 'Clients', 1)", []).unwrap();
        db.execute("INSERT INTO saved_folder_shares (user_id, name, with_user) VALUES (1, 'Clients', 2)", []).unwrap();

        // Still has a host: the share stays.
        prune_folders(&db, 1).unwrap();
        let shares = |db: &rusqlite::Connection| -> i64 { db.query_row("SELECT (SELECT COUNT(*) FROM saved_folders) + (SELECT COUNT(*) FROM saved_folder_shares)", [], |r| r.get(0)).unwrap() };
        assert_eq!(shares(&db), 2);

        // The host moves to another folder: nothing is left shared under the old name.
        db.execute("UPDATE saved_hosts SET grp = 'Other'", []).unwrap();
        prune_folders(&db, 1).unwrap();
        assert_eq!(shares(&db), 0);
        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod options_merge_tests {
    use super::merge_app_options;
    use serde_json::json;

    #[test]
    fn the_app_writes_its_keys_and_the_webs_stay() {
        let old = json!({ "quality": "best", "scale": 150, "wallpaper": false });
        let merged = merge_app_options(&old, &json!({ "quality": "bandwidth", "layout": 1033 }));
        assert_eq!(merged, json!({ "quality": "bandwidth", "layout": 1033, "scale": 150 }));
    }
}
