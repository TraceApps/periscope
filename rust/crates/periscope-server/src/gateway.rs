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
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::Response;
use rusqlite::{OptionalExtension, params};
use russh::client::{self, AuthResult, Handler, KeyboardInteractiveAuthResponse};
use russh::keys::{HashAlg, PrivateKeyWithHashAlg, PublicKeyOrCertificate};
use russh::{ChannelMsg, Disconnect, MethodKind, MethodSet};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};
use crate::server_log::WakeTrace;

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
        Err(ApiError::new(StatusCode::FORBIDDEN, "The web terminal is off. An admin can turn it on in Server > Features."))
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

/// Whether [user] may open saved host [id] (their own, or shared with them,
/// alone or in a folder), as [visible_hosts] decides it.
pub(crate) fn may_open_host(db: &rusqlite::Connection, user: &User, id: i64) -> rusqlite::Result<bool> {
    Ok(!visible_hosts(db, user, Some(id))?.is_empty())
}

/// The hosts this person may open: their own, and those shared with them.
/// The hosts [user] may open, as the pages see them; with [only], just that
/// one (a host opened once, which the list leaves out, is found this way).
fn visible_hosts(db: &rusqlite::Connection, user: &User, only: Option<i64>) -> rusqlite::Result<Vec<Value>> {
    let hosts = db
        .prepare(
            "SELECT h.id, h.label, h.protocol, h.address, h.port, h.username, h.host_key IS NOT NULL, h.user_id, u.name, h.shared, h.grp, h.auth, h.options, h.updated, h.client_id, h.last_used, h.host_key, h.temp,
                (SELECT p.at FROM host_pictures p WHERE p.host_id = h.id AND p.user_id = ?1)
             FROM saved_hosts h JOIN users u ON u.id = h.user_id
             WHERE (h.temp = 0 OR h.id = ?2) AND (?2 < 0 OR h.id = ?2) AND (h.user_id = ?1 OR h.shared = 1 OR EXISTS (SELECT 1 FROM saved_host_shares s WHERE s.host_id = h.id AND s.user_id = ?1)
                OR (h.grp != '' AND EXISTS (SELECT 1 FROM saved_folders f WHERE f.user_id = h.user_id AND f.name = h.grp AND (f.shared = 1 OR EXISTS (
                    SELECT 1 FROM saved_folder_shares s WHERE s.user_id = f.user_id AND s.name = f.name AND s.with_user = ?1)))))
             ORDER BY h.label COLLATE NOCASE",
        )?
        .query_map(params![user.id, only.unwrap_or(-1)], |r| {
            let id: i64 = r.get(0)?;
            // A host opened once (Quick Connect), which has no power menu, as the app's.
            let temp: bool = r.get(17)?;
            Ok((id, r.get::<_, i64>(7)?, r.get::<_, Option<String>>(16)?, temp, json!({
                "id": id, "label": r.get::<_, String>(1)?, "protocol": r.get::<_, String>(2)?, "address": r.get::<_, String>(3)?,
                "port": r.get::<_, i64>(4)?, "username": r.get::<_, String>(5)?, "trusted": r.get::<_, bool>(6)?,
                "owner": r.get::<_, String>(8)?, "shared": r.get::<_, bool>(9)?, "group": r.get::<_, String>(10)?, "auth": r.get::<_, String>(11)?,
                "options": serde_json::from_str::<Value>(&r.get::<_, String>(12)?).unwrap_or_else(|_| json!({})),
                "modified": r.get::<_, i64>(13)?,
                "client": r.get::<_, Option<String>>(14)?,
                "last_used": r.get::<_, Option<i64>>(15)?,
                // When its latest picture was made (pictures.rs), if it has one.
                "picture": r.get::<_, Option<i64>>(18)?,
            })))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let mut out = Vec::new();
    for (id, owner, key, temp, mut v) in hosts {
        v["mine"] = json!(owner == user.id);
        if temp {
            v["temporary"] = json!(true);
        }
        // The key or certificate trusted for it (not a secret), for its owner
        // to check and forget in Edit; each person a host is shared with
        // confirms their own.
        if owner == user.id {
            v["fingerprint"] = json!(key);
        }
        if owner != user.id {
            // Their notes, tags, star and wake address are theirs.
            if let Some(o) = v["options"].as_object_mut() {
                for k in PRIVATE_OPTIONS {
                    o.remove(k);
                }
            }
        }
        if owner == user.id {
            let people: Vec<i64> = db
                .prepare("SELECT user_id FROM saved_host_shares WHERE host_id = ?1")?
                .query_map(params![id], |r| r.get(0))?
                .collect::<Result<_, _>>()?;
            v["shared_with"] = json!(people);
        }
        out.push(v);
    }
    Ok(out)
}

/// One host, for the page that opens it (including one opened once).
pub async fn one(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let db = app.db.lock().unwrap();
    visible_hosts(&db, &user, Some(id))?.into_iter().next().map(Json).ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."))
}

pub async fn list(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let out = visible_hosts(&db, &user, None)?;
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
    // When this person's app last kept their hosts in step: then every saved
    // host of theirs is the app's too, whichever side it was added on. Not
    // after a month without (an app gone, or one that stopped and couldn't
    // say).
    let synced: Option<i64> = db
        .query_row("SELECT at FROM host_sync WHERE user_id = ?1 AND at > ?2", params![user.id, now() - 30 * 86_400], |r| r.get(0))
        .optional()?;
    drop(db);
    Ok(Json(json!({ "enabled": enabled(&app), "hosts": out, "folders": folders, "synced": synced })))
}

/// The app stopped keeping this person's hosts in step (Show My Hosts in the
/// Web Console turned off): the web console stops saying it does.
pub async fn sync_off(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    app.db.lock().unwrap().execute("DELETE FROM host_sync WHERE user_id = ?1", params![user.id])?;
    Ok(Json(json!({ "ok": true })))
}

/// Notes that [user]'s app has just kept their hosts in step.
fn note_synced(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<()> {
    db.execute(
        "INSERT INTO host_sync (user_id, at) VALUES (?1, ?2) ON CONFLICT (user_id) DO UPDATE SET at = excluded.at",
        params![user, now()],
    )?;
    Ok(())
}

/// The first IPv4 address [host] is (an address, or a name that resolves), if
/// it can be told.
async fn ipv4_of(host: &str) -> Option<std::net::Ipv4Addr> {
    if let Ok(ip) = host.parse::<std::net::Ipv4Addr>() {
        return Some(ip);
    }
    let found = tokio::time::timeout(std::time::Duration::from_secs(2), tokio::net::lookup_host((host, 0))).await.ok()?.ok()?;
    found.into_iter().find_map(|a| match a.ip() {
        std::net::IpAddr::V4(v4) => Some(v4),
        _ => None,
    })
}

/// How to sign in to the router a host is woken through, typed in the Wake
/// dialog each time (never kept), and the router's key once confirmed. The
/// body of a computer's wake too (devices::wake), whose router is a Wake
/// Router.
#[derive(Deserialize, Default)]
pub struct WakeLogin {
    #[serde(default)]
    pub(crate) username: String,
    #[serde(default)]
    pub(crate) password: String,
    #[serde(default)]
    pub(crate) key: String,
    #[serde(default)]
    pub(crate) passphrase: String,
    #[serde(default)]
    pub(crate) trust: Option<String>,
    /// A resend while the page waits for the host to come up: sent the same
    /// way, but not written to Activity again.
    #[serde(default)]
    pub(crate) again: bool,
}

/// Wakes a saved host with Wake-on-LAN, if it has a MAC address.
///
/// Through the SSH host set as its Wake Through (a router, say; the same
/// setting the app has) when there is one: the page then types that host's
/// sign-in. Otherwise through an online agent on its network (the one the
/// address is on, when it can be told, else any), and from the server too for
/// a host on the server's own network; and when neither could send it, through
/// the person's Wake Router for its network (Account > Wake Routers), as the
/// app does.
pub async fn wake(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>, login: Option<Json<WakeLogin>>) -> Response {
    let mut trace = WakeTrace::new(format!("host #{id}"));
    let result = wake_host(&app, &user, &ip, id, login.map(|l| l.0).unwrap_or_default(), &mut trace).await;
    trace.answer(result)
}

async fn wake_host(app: &Arc<App>, user: &User, ip: &ClientIp, id: i64, login: WakeLogin, trace: &mut WakeTrace) -> ApiResult<Json<Value>> {
    require(app)?;
    let row = usable_host(app, user, id)?.ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."))?;
    trace.named(&row.label);
    // The wake address is the owner's own (it isn't shown to anyone a host is shared with).
    if row.owner != user.id {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only the person who saved this host can wake it."));
    }
    let options: Value = serde_json::from_str(&row.options).unwrap_or_else(|_| json!({}));
    let mac = options["mac"].as_str().filter(|m| !m.is_empty()).map(str::to_owned);
    let lan = ipv4_of(row.address.trim()).await;
    trace.line(format!(
        "asked by {} (saved host #{id}{}), MAC {} (host setting), address {}",
        user.username,
        if login.again { ", resend" } else { "" },
        mac.as_deref().unwrap_or("none"),
        crate::devices::address_text(row.address.trim(), lan),
    ));
    let Some(mac) = mac else {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "This host has no MAC address to wake it with. Add one in Edit."));
    };
    if let Some(via) = options["wake_via"].as_str().filter(|v| !v.is_empty()) {
        let Some(relay) = relay_host(app, user.id, via)? else {
            trace.line(format!("its Wake Through ({via}) isn't one of {}'s SSH hosts any more", user.username));
            return Err(ApiError::new(StatusCode::CONFLICT, format!("The host {} is woken through isn't there any more, or isn't an SSH host. Change Wake Through in Edit.", row.label)));
        };
        trace.line(format!("route: through {} at {}:{} (its Wake Through)", relay.label, relay.address, relay.port));
        let woken = Woken { kind: "host_wake_sent", device: None, detail: json!({ "host": row.label }) };
        return wake_through(app, user, ip, relay, &row.label, &mac, lan, login, woken, trace).await;
    }
    let again = login.again;
    // Through this person's own computers only (never another person's), on the
    // host's network when it's known, else any of theirs.
    let (from, server_on_lan) = crate::devices::server_here(&[], lan, crate::devices::address_toward);
    let on_its_network = |agent_nets: &[crate::devices::Net]| match lan {
        Some(ip) => agent_nets.iter().filter_map(|n| n.v4).any(|a| a.octets()[..3] == ip.octets()[..3]),
        None => true,
    };
    // One address: its network is the one it wakes on.
    let report = crate::devices::pass_wake(app, std::slice::from_ref(&mac), lan, Some(user.id), from, server_on_lan, trace, on_its_network, on_its_network);
    let detail = json!({ "host": row.label, "asked": report.asked, "skipped": report.skipped, "direct": report.direct, "server": report.server.map(|s| s.to_string()), "target": lan.map(|t| t.to_string()) });
    if !report.sent() {
        // Nothing on its network could send it: the Wake Router for it can.
        let client: Option<String> = app.db.lock().unwrap().query_row("SELECT client_id FROM saved_hosts WHERE id = ?1", params![id], |r| r.get(0)).optional()?.flatten();
        let (router, has_routers) = wake_router_for(app, user.id, client.as_deref(), lan, trace)?;
        if let Some(relay) = router {
            let woken = Woken { kind: "host_wake_sent", device: None, detail };
            return wake_through(app, user, ip, relay, &row.label, &mac, lan, login, woken, trace).await;
        }
        // No way onto its network: to its network's broadcast address and
        // straight to its address, as the app sends it too.
        if let Some(to) = lan
            && crate::devices::send_across(&mac, to, trace)
        {
            let network = crate::devices::network_broadcast(to).map(|n| n.to_string());
            if !again {
                let mut detail = detail;
                detail["unicast"] = json!(to.to_string());
                detail["network"] = json!(network);
                activity::record(&app.db.lock().unwrap(), Actor::User(user), "host_wake_sent", None, detail, ip);
            }
            return Ok(Json(json!({ "ok": true, "unicast": true, "to": to.to_string(), "network": network })));
        }
        if !again {
            activity::record(&app.db.lock().unwrap(), Actor::User(user), "host_wake_sent", None, detail, ip);
        }
        return Err(ApiError::new(StatusCode::CONFLICT, format!("Couldn't wake {}. {}", row.label, report.why_not(lan, true, has_routers))));
    }
    if !again {
        activity::record(&app.db.lock().unwrap(), Actor::User(user), "host_wake_sent", None, detail, ip);
    }
    Ok(Json(json!({ "ok": true, "relayed": !report.asked.is_empty(), "direct": report.direct, "through": report.asked })))
}

/// Whether one host answers, for the page waiting for it to wake: its port,
/// knocked on now (reach.rs Checks::port). Never a ping's reply: a machine
/// answers ping seconds into waking, long before its desktop or SSH is
/// ready, and connecting then fails.
pub async fn reachable(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let row = usable_host(&app, &user, id)?.ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."))?;
    let options = serde_json::from_str::<Value>(&row.options).unwrap_or(Value::Null);
    let up = match crate::reach::Target::of(&row.protocol, &row.address, row.port, &options) {
        Some(target) => crate::reach::CHECKS.port(&crate::reach::Real, &target, Duration::from_secs(2)).await,
        None => false,
    };
    Ok(Json(json!({ "up": up })))
}

#[derive(Deserialize)]
pub struct Recheck {
    /// Recheck All: asked for now, not what the last minute's check found.
    #[serde(default)]
    fresh: Option<String>,
}

/// Which of the hosts this person may open answer, for the dots on the list
/// (by id: true, false, or null for unknown). Every one of them, each checked
/// at most once a minute whoever asks and from however many tabs, Recheck
/// All at most once in fifteen seconds (reach.rs).
pub async fn reachable_all(State(app): State<Arc<App>>, user: User, Query(q): Query<Recheck>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let hosts: Vec<(i64, crate::reach::Target)> = {
        let db = app.db.lock().unwrap();
        visible_hosts(&db, &user, None)?
            .into_iter()
            .filter_map(|h| Some((h["id"].as_i64()?, crate::reach::Target::of(h["protocol"].as_str()?, h["address"].as_str()?, h["port"].as_i64()?, &h["options"])?)))
            .collect()
    };
    let found = crate::reach::CHECKS.all(&crate::reach::Real, &hosts, q.fresh.is_some()).await;
    // A host with nothing to check (a port that can't be one) isn't up; one
    // that can't be told without a knock it shouldn't have is null.
    let out: serde_json::Map<String, Value> = hosts.iter().map(|(id, _)| (id.to_string(), json!(found.get(id).copied().unwrap_or(Some(false))))).collect();
    Ok(Json(Value::Object(out)))
}

/// A saved SSH host a wake is sent through: a host's Wake Through, or a Wake
/// Router.
pub(crate) struct Relay {
    id: i64,
    /// Its id as the app keeps it (`client_id`).
    pub(crate) client: String,
    pub(crate) label: String,
    address: String,
    port: i64,
    username: String,
    known: Option<String>,
}

impl Relay {
    /// `address:port`, for the server's log.
    pub(crate) fn at(&self) -> String {
        format!("{}:{}", self.address, self.port)
    }
}

/// [user]'s own SSH host the app knows as [client], if it's there.
pub(crate) fn relay_host(app: &App, user: i64, client: &str) -> rusqlite::Result<Option<Relay>> {
    relay_in(&app.db.lock().unwrap(), user, client)
}

pub(crate) fn relay_in(db: &rusqlite::Connection, user: i64, client: &str) -> rusqlite::Result<Option<Relay>> {
    db
        .query_row(
            "SELECT id, label, address, port, username, host_key FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2 AND protocol = 'ssh' AND temp = 0",
            params![user, client],
            |r| Ok(Relay { id: r.get(0)?, client: client.to_owned(), label: r.get(1)?, address: r.get(2)?, port: r.get(3)?, username: r.get(4)?, known: r.get(5)? }),
        )
        .optional()
}

/// The Wake Router that wakes a machine at [target] for [user] (see
/// wake_router::choose_router), among their routers whose saved SSH host is
/// still there; none for a machine that is itself one of them ([woken], its
/// saved host's id), as a router never wakes itself. And whether they have
/// any routers at all, for saying why nothing could wake it.
pub(crate) fn wake_router_for(app: &App, user: i64, woken: Option<&str>, target: Option<std::net::Ipv4Addr>, trace: &mut WakeTrace) -> rusqlite::Result<(Option<Relay>, bool)> {
    let (router, has, why) = wake_router_in(&app.db.lock().unwrap(), user, woken, target)?;
    match &router {
        Some(r) => trace.line(format!("route: through Wake Router {} at {}:{} ({why})", r.label, r.address, r.port)),
        None => trace.line(format!("no Wake Router: {why}")),
    }
    Ok((router, has))
}

/// The Wake Router for [target] (see [wake_router_for]), whether there are
/// any, and why that one (or none), for the server's log.
fn wake_router_in(db: &rusqlite::Connection, user: i64, woken: Option<&str>, target: Option<std::net::Ipv4Addr>) -> rusqlite::Result<(Option<Relay>, bool, String)> {
    let (routers, _) = crate::prefs::wake_routers(db, user);
    if routers.is_empty() {
        return Ok((None, false, "none set up".to_owned()));
    }
    if woken.is_some_and(|w| routers.iter().any(|r| r.id == w)) {
        return Ok((None, true, "it is a Wake Router itself".to_owned()));
    }
    let mut present = Vec::new();
    let mut hosts = Vec::new();
    for r in routers {
        if let Some(host) = relay_in(db, user, &r.id)? {
            present.push((r, host.address.clone()));
            hosts.push(host);
        }
    }
    let has = !present.is_empty();
    let chosen = crate::wake_router::choose_router(&present, target);
    let why = crate::wake_router::router_reason(&present, target, chosen);
    Ok((chosen.map(|i| hosts.swap_remove(i)), has, why))
}

/// Signs in to [relay] with what the page typed. `Err` is the answer when the
/// page must ask the person first: for the sign-in, or whether to trust the
/// host's key (with `router`, the relay's id, so the page knows whose).
pub(crate) async fn sign_in_relay(app: &App, relay: &Relay, login: WakeLogin) -> ApiResult<Result<client::Handle<Client>, Value>> {
    if login.key.trim().is_empty() && login.password.is_empty() {
        return Ok(Err(json!({ "ask": "login", "via": relay.label, "router": relay.client, "username": relay.username })));
    }
    let creds = Credentials {
        username: if login.username.trim().is_empty() { relay.username.clone() } else { login.username.trim().to_owned() },
        password: login.password,
        key: login.key,
        passphrase: login.passphrase,
        trust: login.trust,
    };
    let keep_key = |fp: &str| {
        if relay.known.as_deref() != Some(fp) {
            let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![fp, relay.id]);
        }
    };
    match open_ssh(&relay.address, relay.port, relay.known.clone(), &creds, &mut NoAsker).await {
        Ok((session, fingerprint)) => {
            keep_key(&fingerprint);
            Ok(Ok(session))
        }
        Err(OpenError::HostKey { fingerprint, changed }) => {
            // What it was before, when it changed, so the two can be compared.
            let previous = if changed { relay.known.clone() } else { None };
            Ok(Err(json!({ "ask": "hostkey", "via": relay.label, "router": relay.client, "fingerprint": fingerprint, "changed": changed, "previous": previous })))
        }
        Err(OpenError::Failed { message, fingerprint }) => {
            if let Some(fp) = fingerprint {
                keep_key(&fp);
            }
            Err(ApiError::new(StatusCode::BAD_GATEWAY, format!("Couldn't sign in to {}. {message}", relay.label)))
        }
    }
}

/// What a wake is of, for Activity: its kind (`host_wake_sent` or
/// `wake_sent`), the computer, and what's known already (the host's name,
/// the agents that were tried).
pub(crate) struct Woken<'a> {
    pub kind: &'static str,
    pub device: Option<(i64, &'a str)>,
    pub detail: Value,
}

/// Sends the wake from the SSH host [relay], the way the app does: lists the
/// host's interfaces, picks those on the computer's network and runs whichever
/// wake tool it has. `ask` in the answer says what the page must ask the
/// person for first (the sign-in, or whether to trust the host's key). Where
/// the relay is one of the person's Wake Routers, the networks it listed are
/// kept as the ones it serves (unless they were set by hand), as the app's
/// rememberRouterNetworks.
#[allow(clippy::too_many_arguments)]
pub(crate) async fn wake_through(app: &Arc<App>, user: &User, ip: &ClientIp, relay: Relay, label: &str, mac: &str, target: Option<std::net::Ipv4Addr>, login: WakeLogin, woken: Woken<'_>, trace: &mut WakeTrace) -> ApiResult<Json<Value>> {
    let again = login.again;
    let typed = if !login.key.trim().is_empty() { "a key" } else if !login.password.is_empty() { "a password" } else { "nothing typed" };
    let session = match sign_in_relay(app, &relay, login).await {
        Ok(Ok(session)) => {
            trace.line(format!("signed in to {} at {}:{} with {typed}", relay.label, relay.address, relay.port));
            session
        }
        Ok(Err(ask)) => {
            trace.line(format!("{} at {}:{}: the page or app has to ask for {}", relay.label, relay.address, relay.port, if ask["ask"] == "hostkey" { "trust in its host key" } else { "its sign-in" }));
            return Ok(Json(ask));
        }
        Err(e) => {
            trace.line(format!("sign-in to {} at {}:{} failed: {}", relay.label, relay.address, relay.port, e.1));
            return Err(e);
        }
    };
    let mac = crate::wake_router::normal_mac(mac).unwrap_or_else(|| mac.to_owned());
    trace.line(format!("sending MAC {mac} for {} through {}", target.map(|t| t.to_string()).unwrap_or_else(|| "an unknown address".into()), relay.label));
    let result = crate::wake_router::send(&session, &mac, target, trace).await;
    let _ = session.disconnect(Disconnect::ByApplication, "", "en").await;
    let sent = result.as_ref().map(|r| json!({ "on": r.on, "interfaces": r.seen })).unwrap_or_else(|e| json!({ "error": e.to_string() }));
    if let Ok(r) = &result {
        let nets = crate::wake_router::lan_networks(&r.listed);
        if !nets.is_empty() {
            let _ = crate::prefs::set_router_networks(&app.db.lock().unwrap(), user.id, &relay.client, &nets, false, true, crate::auth::now() * 1000);
        }
    }
    // A resend that worked isn't written again; one that failed is.
    if !again || result.is_err() {
        let mut detail = if woken.detail.is_object() { woken.detail } else { json!({}) };
        if woken.device.is_none() {
            detail["host"] = json!(label);
        }
        detail["via"] = json!(relay.label);
        detail["target"] = json!(target.map(|t| t.to_string()));
        detail["result"] = sent;
        activity::record(&app.db.lock().unwrap(), Actor::User(user), woken.kind, woken.device, detail, ip);
    }
    match result {
        Ok(r) => Ok(Json(json!({ "ok": true, "via": relay.label, "router": relay.client, "on": r.on }))),
        Err(e) => Err(ApiError::new(StatusCode::BAD_GATEWAY, e.message(&relay.label))),
    }
}

/// Reads the networks one of the person's Wake Routers serves, from its
/// interfaces over SSH (Detect Networks), and keeps them: the router's
/// sign-in is typed on the page each time, as for a wake (`ask` in the answer
/// when it's needed). Networks read here replace ones set by hand, as the
/// app's Detect Networks does.
pub async fn detect_router(State(app): State<Arc<App>>, user: User, Path(client): Path<String>, login: Option<Json<WakeLogin>>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let Some(relay) = relay_host(&app, user.id, &client)? else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That router isn't one of your SSH hosts any more."));
    };
    let session = match sign_in_relay(&app, &relay, login.map(|l| l.0).unwrap_or_default()).await? {
        Ok(session) => session,
        Err(ask) => return Ok(Json(ask)),
    };
    let listed = crate::wake_router::list_interfaces(&session).await;
    let _ = session.disconnect(Disconnect::ByApplication, "", "en").await;
    let listed = listed.map_err(|why| ApiError::new(StatusCode::BAD_GATEWAY, format!("Couldn't read {}'s networks: {why}.", relay.label)))?;
    let nets = crate::wake_router::lan_networks(&listed);
    let saved = !nets.is_empty() && crate::prefs::set_router_networks(&app.db.lock().unwrap(), user.id, &client, &nets, false, false, crate::auth::now() * 1000)?;
    Ok(Json(json!({
        "ok": true,
        "via": relay.label,
        "networks": nets.iter().map(|n| n.to_string()).collect::<Vec<_>>(),
        "interfaces": listed.iter().map(|i| i.to_string()).collect::<Vec<_>>(),
        "saved": saved,
    })))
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
    /// From the web page: the `modified` of the host as it was opened for
    /// editing. If the host has been changed since (by the app, say), the edit
    /// is refused rather than written over it.
    #[serde(default)]
    expected: Option<i64>,
    /// Opened once, not saved: left out of the lists and the app's mirror, and
    /// removed after an hour (see [forget_temporary]).
    #[serde(default)]
    temporary: bool,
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
        "sound" | "drive" | "view_only" | "favorite" | "microphone" => val.is_boolean(),
        // The saved SSH host that sends its wake-up (a router, say), by the id
        // the app keeps for it ("" for none).
        "wake_via" => val.as_str().is_some_and(|v| v.len() <= 64 && v.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))),
        // Wake-on-LAN: the machine's MAC address ("" for none).
        "mac" => val.as_str().is_some_and(|m| m.is_empty() || crate::devices::parse_mac(m).is_ok()),
        // The person's own description, and tags (both private to them).
        "notes" => val.as_str().is_some_and(|n| n.chars().count() <= 1000 && !n.chars().any(|c| c.is_control() && c != '\n' && c != '\t')),
        // As typed or as an app from before the one tag rule keeps them:
        // stored clean (see [clean_host_tags]).
        "tags" => val.as_array().is_some_and(|t| {
            t.len() <= 100 && t.iter().all(|x| x.as_str().is_some_and(|x| (1..=100).contains(&x.chars().count()) && !x.chars().any(char::is_control)))
        }),
        // What the machine runs, as the app found out: a logo id and a name.
        "os" => val.as_object().is_some_and(|o| {
            o.len() == 2
                && o.get("id").and_then(Value::as_str).is_some_and(|i| (1..=40).contains(&i.len()) && i.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'.' | b'_' | b'-')))
                && o.get("name").and_then(Value::as_str).is_some_and(|n| n.chars().count() <= 80 && !n.chars().any(char::is_control))
        }),
        _ => false,
    })
}

/// The options the app held before it kept the rest: the display choices.
const APP_OPTIONS_V1: [&str; 7] = ["quality", "layout", "size", "wallpaper", "animations", "visual_styles", "font_smoothing"];

/// The options the app has settings for (a newer app's: also how it connects
/// and what it knows of the machine); the web's own (text size) stay when the
/// app writes the rest.
const APP_OPTIONS_V2: [&str; 18] = [
    "quality", "layout", "size", "wallpaper", "animations", "visual_styles", "font_smoothing",
    "gateway", "gateway_user", "sound", "drive", "view_only", "mac", "favorite", "notes", "tags", "os", "microphone",
];

/// The same with the host a computer is woken through (the app's revision 3).
const APP_OPTIONS: [&str; 19] = [
    "quality", "layout", "size", "wallpaper", "animations", "visual_styles", "font_smoothing",
    "gateway", "gateway_user", "sound", "drive", "view_only", "mac", "favorite", "notes", "tags", "os", "microphone", "wake_via",
];

/// Options a person keeps for themselves: not shown to the people a host is
/// shared with.
const PRIVATE_OPTIONS: [&str; 5] = ["mac", "favorite", "notes", "tags", "wake_via"];

/// [old] with the app's keys replaced by [new]'s (those it left out are gone,
/// and those that aren't valid are left out), and the keys only the web keeps
/// left alone. An app from before it knew the longer lists ([rev] 0 or 1, then
/// 2) only writes the first seven (or eighteen), so what the web set beyond
/// them stays.
fn merge_app_options(old: &Value, new: &Value, rev: u32) -> Value {
    let keys: &[&str] = match rev {
        0 | 1 => &APP_OPTIONS_V1,
        2 => &APP_OPTIONS_V2,
        _ => &APP_OPTIONS,
    };
    let mut out = old.as_object().cloned().unwrap_or_default();
    for k in keys {
        out.remove(*k);
    }
    if let Some(n) = new.as_object() {
        for (k, v) in n {
            if keys.contains(&k.as_str()) && !v.is_null() && valid_options(&json!({ k.clone(): v.clone() })) {
                out.insert(k.clone(), v.clone());
            }
        }
    }
    clean_host_tags(&mut out);
    Value::Object(out)
}

/// A host's tags as a computer's are kept (devices.rs clean_tags: the one
/// rule for a tag), whoever wrote them: the web editor, the app's sync, an
/// import. None left: no `tags` at all. True if that changed anything.
pub(crate) fn clean_host_tags(o: &mut serde_json::Map<String, Value>) -> bool {
    let Some(was) = o.get("tags") else { return false };
    let typed: Vec<String> = was.as_array().map(|t| t.iter().filter_map(|x| x.as_str().map(str::to_owned)).collect()).unwrap_or_default();
    let clean = crate::devices::clean_tags(&typed);
    let now = json!(clean);
    if *was == now {
        return false;
    }
    if clean.is_empty() {
        o.remove("tags");
    } else {
        o.insert("tags".into(), now);
    }
    true
}

/// Saved hosts' tags from before the one tag rule ("Home Lab", kept as
/// typed) made what a computer's are ("home-lab"), once, as the server
/// starts: the Tags filter then lists one chip for both, and bulk Remove Tag
/// finds them. A host that changes is marked edited, so the app takes the
/// clean tags at its next sync (it cleans its own copy the same way).
pub(crate) fn clean_saved_tags(db: &rusqlite::Connection) -> rusqlite::Result<usize> {
    let rows: Vec<(i64, String)> = db
        .prepare("SELECT id, options FROM saved_hosts WHERE options LIKE '%\"tags\"%'")?
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    let mut changed = 0;
    for (id, options) in rows {
        let Ok(Value::Object(mut o)) = serde_json::from_str::<Value>(&options) else { continue };
        if clean_host_tags(&mut o) {
            db.execute("UPDATE saved_hosts SET options = ?1, updated = ?2 WHERE id = ?3", params![Value::Object(o).to_string(), now(), id])?;
            changed += 1;
        }
    }
    Ok(changed)
}

/// The stored form of options: an object, `{}` for none.
fn options_of(v: &Value) -> String {
    let Some(o) = v.as_object() else { return "{}".to_owned() };
    let mut o = o.clone();
    clean_host_tags(&mut o);
    // One spelling of an address, as the app keeps it, so the two never differ in form alone.
    if let Some(mac) = o.get("mac").and_then(Value::as_str).map(str::to_owned) {
        match crate::devices::parse_mac(&mac) {
            Ok(b) if !mac.is_empty() => {
                o.insert("mac".into(), json!(b.iter().map(|x| format!("{x:02x}")).collect::<Vec<_>>().join(":")));
            }
            _ => {
                o.remove("mac");
            }
        }
    }
    Value::Object(o).to_string()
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
    if !["ssh", "sftp", "vnc", "rdp"].contains(&h.protocol.as_str()) {
        return bad("That protocol isn't one of SSH, SFTP, VNC or RDP.");
    }
    if !(1..=65535).contains(&h.port()) {
        return bad("The port is 1 to 65535.");
    }
    if h.username.chars().count() > 64 || h.username.chars().any(char::is_control) {
        return bad("That isn't a username.");
    }
    if h.group.chars().count() > 60 || h.group.chars().any(char::is_control) {
        return bad("A group name up to 60 characters.");
    }
    // More tags than a host can have: refused, not cut short without a word.
    if let Some(tags) = h.options.get("tags").and_then(Value::as_array) {
        let typed: Vec<String> = tags.iter().filter_map(|t| t.as_str().map(str::to_owned)).collect();
        if crate::devices::clean_tags_all(&typed).len() > crate::devices::MAX_TAGS {
            return bad(&format!("A host can have up to {} tags.", crate::devices::MAX_TAGS));
        }
    }
    if !valid_options(&h.options) {
        return bad("Those display options aren't ones this server knows.");
    }
    if !matches!(h.auth.as_str(), "" | "auto" | "tls" | "nla") {
        return bad("Authentication must be Automatic, TLS only or NLA.");
    }
    Ok(())
}

/// Saves a host.
pub async fn add(State(app): State<Arc<App>>, user: User, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    forget_temporary(&db);
    db.execute(
        "INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, auth, options, updated, temp, client_id) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?8, ?11, lower(hex(randomblob(16))))",
        params![user.id, h.label.trim(), h.protocol, h.address.trim(), h.port(), h.username.trim(), if h.temporary { "" } else { h.group.trim() }, now(), auth_of(&h.auth), options_of(&h.options), h.temporary],
    )?;
    Ok(Json(json!({ "id": db.last_insert_rowid() })))
}

/// Removes hosts opened once (Quick Connect) that are over an hour old.
pub(crate) fn forget_temporary(db: &rusqlite::Connection) {
    let _ = db.execute("DELETE FROM saved_hosts WHERE temp = 1 AND created < ?1", params![now() - 3600]);
}

/// Changes a host. A new address or port forgets its host key.
pub async fn change(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Json(h): Json<Host>) -> ApiResult<Json<Value>> {
    require(&app)?;
    check(&h)?;
    let db = app.db.lock().unwrap();
    if let Some(expected) = h.expected {
        let current: Option<i64> = db.query_row("SELECT updated FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![id, user.id], |r| r.get(0)).optional()?;
        if current.is_some_and(|c| c != expected) {
            return Err(ApiError::new(StatusCode::CONFLICT, "This host was changed somewhere else (by the app, say) since you opened it, so your edit wasn't saved. The list now shows the new copy."));
        }
    }
    let n = db.execute(
        "UPDATE saved_hosts SET label = ?1, username = ?2, protocol = ?7, grp = ?8, auth = ?9, options = ?10, updated = ?11,
            host_key = CASE WHEN address = ?3 AND port = ?4 AND protocol = ?7 THEN host_key ELSE NULL END, address = ?3, port = ?4
         WHERE id = ?5 AND user_id = ?6",
        params![h.label.trim(), h.username.trim(), h.address.trim(), h.port(), id, user.id, h.protocol, h.group.trim(), auth_of(&h.auth), options_of(&h.options), now()],
    )?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
    }
    prune_folders(&db, user.id)?;
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
pub struct HostsBulk {
    ids: Vec<i64>,
    action: String,
    #[serde(default)]
    group: String,
    #[serde(default)]
    tag: String,
}

/// One action on several of this person's own saved hosts (the Computers
/// page's selection, beside the computers' /devices/bulk): move to a group
/// ("" for none), add or remove a tag, or delete. Each is answered on its
/// own, as the computers' are. Changed hosts go to the app at its next sync.
pub async fn bulk(State(app): State<Arc<App>>, user: User, Json(b): Json<HostsBulk>) -> ApiResult<Json<Value>> {
    require(&app)?;
    if b.ids.is_empty() || b.ids.len() > 500 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Select between 1 and 500 hosts."));
    }
    let group = b.group.trim();
    // A tag as a computer's is kept (lowercase, letters, digits, dashes and
    // dots), so one picked with computers is tagged the same.
    let cleaned = crate::devices::clean_tags(std::slice::from_ref(&b.tag));
    let tag = cleaned.first().map(String::as_str).unwrap_or("");
    let bad = |m: &str| Err(ApiError::new(StatusCode::BAD_REQUEST, m.to_owned()));
    match b.action.as_str() {
        "move" if group.chars().count() > 60 || group.chars().any(char::is_control) => return bad("A group name up to 60 characters."),
        "tag_add" | "tag_remove" if tag.is_empty() => return bad("A tag of letters, digits, dashes and dots."),
        "move" | "tag_add" | "tag_remove" | "delete" => {}
        _ => return bad("That isn't something to do to hosts."),
    }
    let db = app.db.lock().unwrap();
    // All of them or none, if the database fails partway.
    let tx = db.unchecked_transaction()?;
    let results = hosts_bulk(&tx, user.id, &b.action, group, tag, &b.ids)?;
    tx.commit()?;
    let ok = results.iter().filter(|r| r["ok"] == true).count();
    let changed = results.iter().filter(|r| r["ok"] == true && r["changed"] != false).count();
    Ok(Json(json!({ "ok": ok, "changed": changed, "failed": results.len() - ok, "results": results })))
}

/// [bulk]'s work on [user]'s hosts [ids], checked already: what happened to each.
fn hosts_bulk(db: &rusqlite::Connection, user: i64, action: &str, group: &str, tag: &str, ids: &[i64]) -> rusqlite::Result<Vec<Value>> {
    let mut results = Vec::new();
    for &id in ids {
        let row: Option<(String, String, String)> = db
            .query_row("SELECT label, options, grp FROM saved_hosts WHERE id = ?1 AND user_id = ?2 AND temp = 0", params![id, user], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .optional()?;
        let Some((label, options, was)) = row else {
            results.push(json!({ "id": id, "name": "", "ok": false, "message": "That host isn't there." }));
            continue;
        };
        let mut unchanged = false;
        let outcome: Result<String, String> = match action {
            "move" => {
                // Already there: not written, so it doesn't look like an edit
                // newer than one the app made since.
                if was != group {
                    db.execute("UPDATE saved_hosts SET grp = ?1, updated = ?2 WHERE id = ?3", params![group, now(), id])?;
                }
                Ok(if group.is_empty() { "Moved out of its group.".to_owned() } else { format!("Moved to {group}.") })
            }
            "delete" => {
                db.execute("DELETE FROM saved_hosts WHERE id = ?1", params![id])?;
                Ok("Deleted.".to_owned())
            }
            add_or_remove => {
                let mut options: Value = serde_json::from_str(&options).unwrap_or_else(|_| json!({}));
                let mut tags: Vec<String> = options["tags"].as_array().map(|t| t.iter().filter_map(|x| x.as_str().map(str::to_owned)).collect()).unwrap_or_default();
                // Its tags as they're kept (any from before the one rule,
                // clean), then worded as a computer's are: never "removed"
                // of a tag it didn't have.
                tags = crate::devices::clean_tags(&tags);
                match crate::devices::retag(&tags, tag, add_or_remove == "tag_add") {
                    Err(why) => Err(why),
                    Ok((_, message, false)) => {
                        unchanged = true;
                        Ok(message)
                    }
                    Ok((next, message, true)) => {
                        tags = next;
                        if let Some(o) = options.as_object_mut() {
                            if tags.is_empty() {
                                o.remove("tags");
                            } else {
                                o.insert("tags".into(), json!(tags));
                            }
                        }
                        db.execute("UPDATE saved_hosts SET options = ?1, updated = ?2 WHERE id = ?3", params![options.to_string(), now(), id])?;
                        Ok(message)
                    }
                }
            }
        };
        results.push(match outcome {
            Ok(message) => json!({ "id": id, "name": label, "ok": true, "changed": !unchanged, "message": message }),
            Err(message) => json!({ "id": id, "name": label, "ok": false, "message": message }),
        });
    }
    prune_folders(db, user)?;
    Ok(results)
}

/// Removes a host.
pub async fn remove(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let n = db.execute("DELETE FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![id, user.id])?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
    }
    prune_folders(&db, user.id)?;
    Ok(Json(json!({ "ok": true })))
}

/// What the SSH client says about the host key it was shown.
#[derive(Default)]
struct Seen {
    fingerprint: Option<String>,
}

pub(crate) struct Client {
    /// The key this host was trusted with, and the one the person just
    /// confirmed.
    known: Option<String>,
    trust: Option<String>,
    seen: Arc<Mutex<Seen>>,
}

impl Handler for Client {
    type Error = russh::Error;

    async fn check_server_key(&mut self, key: &PublicKeyOrCertificate) -> Result<bool, Self::Error> {
        // A host with a certificate is known by the key the certificate is
        // for, as one without is by its key: the same fingerprint either way.
        let fp = match key {
            PublicKeyOrCertificate::PublicKey { key, .. } => key.fingerprint(HashAlg::Sha256).to_string(),
            PublicKeyOrCertificate::Certificate(cert) => cert.public_key().fingerprint(HashAlg::Sha256).to_string(),
        };
        self.seen.lock().unwrap().fingerprint = Some(fp.clone());
        Ok(self.known.as_deref() == Some(fp.as_str()) || self.trust.as_deref() == Some(fp.as_str()))
    }
}

/// How to sign in to an SSH host, typed by the person each time (never kept),
/// and the host key they just confirmed.
pub(crate) struct Credentials {
    pub username: String,
    pub password: String,
    pub key: String,
    pub passphrase: String,
    pub trust: Option<String>,
}

pub(crate) enum OpenError {
    /// The host's key isn't one the person has trusted (or it changed): they
    /// are asked about it.
    HostKey { fingerprint: String, changed: bool },
    /// Anything else, said in words; the key the host showed, when it got that far.
    Failed { message: String, fingerprint: Option<String> },
}

/// Opens an SSH connection and signs in: with the key, else the password,
/// then (when the host still wants more, or only signs in that way) its
/// keyboard-interactive questions, put to [asker]. Returns it with the
/// fingerprint of the host key it showed (trusted: either [known] or just confirmed).
pub(crate) async fn open_ssh<A: Asker>(address: &str, port: i64, known: Option<String>, c: &Credentials, asker: &mut A) -> Result<(client::Handle<Client>, String), OpenError> {
    let failed = |message: String, fingerprint: Option<String>| OpenError::Failed { message, fingerprint };
    let seen = Arc::new(Mutex::new(Seen::default()));
    // Keepalives notice a connection that dropped without a word (a minute or
    // so), so the page can reconnect it.
    let config = Arc::new(client::Config { inactivity_timeout: Some(Duration::from_secs(3600)), keepalive_interval: Some(Duration::from_secs(20)), ..Default::default() });
    let handler = Client { known: known.clone(), trust: c.trust.clone(), seen: seen.clone() };
    let mut session = match tokio::time::timeout(Duration::from_secs(15), client::connect(config, (address, port as u16), handler)).await {
        Ok(Ok(s)) => s,
        Ok(Err(e)) => {
            // Refused for its key: the person is asked about it.
            let shown = seen.lock().unwrap().fingerprint.clone();
            return Err(match shown {
                Some(fingerprint) => OpenError::HostKey { fingerprint, changed: known.is_some() },
                None => failed(format!("Couldn't connect to {address}:{port}: {e}"), None),
            });
        }
        Err(_) => return Err(failed(format!("{address}:{port} didn't answer in time."), None)),
    };
    let fingerprint = seen.lock().unwrap().fingerprint.clone().unwrap_or_default();
    let refused = || failed("The host refused that sign-in.".into(), Some(fingerprint.clone()));
    // What the host signs in with, first: so nothing it doesn't take is tried
    // (a password it doesn't accept still counts against MaxAuthTries).
    let mut methods = match session.authenticate_none(&c.username).await {
        Ok(AuthResult::Success) => return Ok((session, fingerprint)),
        Ok(AuthResult::Failure { remaining_methods, .. }) => remaining_methods,
        Err(_) => return Err(refused()),
    };
    let offers = |m: &MethodSet, k: MethodKind| m.contains(&k);
    // What was tried and how it went, for saying why when it's refused.
    let mut tried = Tried::Nothing;
    if !c.key.trim().is_empty() {
        let key = match russh::keys::decode_secret_key(&c.key, if c.passphrase.is_empty() { None } else { Some(c.passphrase.as_str()) }) {
            Ok(key) => key,
            Err(e) => return Err(failed(format!("That key can't be read: {e}"), Some(fingerprint))),
        };
        let hash = session.best_supported_rsa_hash().await.ok().flatten().flatten();
        match session.authenticate_publickey(&c.username, PrivateKeyWithHashAlg::new(Arc::new(key), hash)).await {
            Ok(AuthResult::Success) => return Ok((session, fingerprint)),
            Ok(AuthResult::Failure { remaining_methods, partial_success }) => {
                methods = remaining_methods;
                tried = if partial_success { Tried::KeyTakenWantsMore } else { Tried::KeyRefused };
            }
            Err(_) => return Err(refused()),
        }
        // The key was right and the host wants a password too (sshd's
        // AuthenticationMethods publickey,password): asked for as one of the
        // host's own questions would be, since the form takes one or the other.
        if tried == Tried::KeyTakenWantsMore && offers(&methods, MethodKind::Password) && !offers(&methods, MethodKind::KeyboardInteractive) && asker.interactive() {
            // Whether the host took the password and asks for something
            // more still (publickey,password,keyboard-interactive): its
            // questions follow below.
            let mut more = false;
            let mut wrong = false;
            for _ in 0..3 {
                // Asked again: said that the last one was wrong.
                let instructions = if wrong { WRONG_PASSWORD.to_owned() } else { String::new() };
                let questions = Questions { name: String::new(), instructions, prompts: vec![(format!("{}'s password: ", c.username), false)], password: true };
                let password = match asker.ask(&questions).await {
                    Ok(mut a) if a.len() == 1 => a.remove(0),
                    Ok(_) => return Err(refused()),
                    Err(message) => return Err(failed(message, Some(fingerprint))),
                };
                match session.authenticate_password(&c.username, &password).await {
                    Ok(AuthResult::Success) => return Ok((session, fingerprint)),
                    Ok(AuthResult::Failure { remaining_methods, partial_success }) => {
                        let again = !partial_success && offers(&remaining_methods, MethodKind::Password);
                        methods = remaining_methods;
                        if partial_success {
                            more = true;
                            break;
                        }
                        if !again {
                            break;
                        }
                        wrong = true;
                    }
                    Err(_) => return Err(refused()),
                }
            }
            if !more {
                return Err(refused());
            }
            // What's refused from here is the next step's, not the key's.
            tried = Tried::Password;
        }
    } else if !c.password.is_empty() {
        if offers(&methods, MethodKind::Password) {
            match session.authenticate_password(&c.username, &c.password).await {
                Ok(AuthResult::Success) => return Ok((session, fingerprint)),
                Ok(AuthResult::Failure { remaining_methods, .. }) => methods = remaining_methods,
                Err(_) => return Err(refused()),
            }
            tried = Tried::Password;
        } else {
            tried = Tried::PasswordNotTaken;
        }
    }
    // Keyboard-interactive: the host's own questions (a verification code,
    // Duo, or its way of asking for the password, as PAM-only hosts do).
    if !offers(&methods, MethodKind::KeyboardInteractive) {
        return Err(failed(refusal(tried, &methods, asker.interactive()).into(), Some(fingerprint)));
    }
    // The typed password answers a lone password prompt once, as the app does;
    // asked again, it was wrong, and the person is asked instead.
    let mut password_offered = false;
    let mut reply = session.authenticate_keyboard_interactive_start(&c.username, None).await;
    // A refused answer starts the questions over, three rounds at most (as
    // OpenSSH's NumberOfPasswordPrompts), when there's someone to ask.
    let mut rounds = 1;
    // Whether the person answered anything this round: if not, a refusal was
    // the typed password's, and it isn't offered again.
    let mut asked_person = false;
    // Whether they were asked anything at all in this sign-in.
    let mut ever_asked = false;
    // A host can ask any number of times; not forever.
    for _ in 0..30 {
        let (name, instructions, prompts) = match reply {
            Ok(KeyboardInteractiveAuthResponse::Success) => return Ok((session, fingerprint)),
            Ok(KeyboardInteractiveAuthResponse::Failure { remaining_methods, .. }) => {
                if rounds >= 3 || !asker.interactive() || !offers(&remaining_methods, MethodKind::KeyboardInteractive) {
                    // A key that got nowhere, and no question the person
                    // answered since: said as the key's refusal, with what
                    // else the host takes.
                    if !ever_asked && matches!(tried, Tried::KeyRefused | Tried::KeyTakenWantsMore) {
                        return Err(failed(refusal(tried, &remaining_methods, asker.interactive()).into(), Some(fingerprint.clone())));
                    }
                    return Err(refused());
                }
                if asked_person {
                    password_offered = false;
                }
                rounds += 1;
                asked_person = false;
                reply = session.authenticate_keyboard_interactive_start(&c.username, None).await;
                continue;
            }
            Err(_) => return Err(refused()),
            Ok(KeyboardInteractiveAuthResponse::InfoRequest { name, instructions, prompts }) => (name, instructions, prompts),
        };
        let answers = if prompts.is_empty() {
            Vec::new()
        } else if let Some(answer) = (!password_offered).then(|| answer_with_password(&prompts, &c.password)).flatten() {
            password_offered = true;
            answer
        } else {
            asked_person = true;
            ever_asked = true;
            let questions = Questions { name, instructions, prompts: prompts.iter().map(|p| (p.prompt.clone(), p.echo)).collect(), password: false };
            match asker.ask(&questions).await {
                Ok(a) if a.len() == prompts.len() => a,
                Ok(_) => return Err(refused()),
                Err(message) => return Err(failed(message, Some(fingerprint))),
            }
        };
        reply = session.authenticate_keyboard_interactive_respond(answers).await;
    }
    Err(refused())
}

/// What was offered to the host before it said no.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Tried {
    /// Nothing typed that the host would take.
    Nothing,
    /// A password, tried and refused.
    Password,
    /// A password, never tried: the host doesn't sign in with one.
    PasswordNotTaken,
    /// A key the host refused.
    KeyRefused,
    /// A key the host accepted, wanting something more after it.
    KeyTakenWantsMore,
}

/// Why a sign-in was refused, in words that say what the host takes when
/// that isn't what was given ([methods]: what it still offers). A plain
/// wrong password or key gets the plain sentence. [form]: it's said beside
/// the sign-in form (a terminal's or the file browser's), so it can point
/// at the form's own choices; a wake through a saved host has no form, and
/// gets the fact alone.
fn refusal(tried: Tried, methods: &MethodSet, form: bool) -> &'static str {
    let key = methods.contains(&MethodKind::PublicKey);
    let password = methods.contains(&MethodKind::Password) || methods.contains(&MethodKind::KeyboardInteractive);
    match tried {
        Tried::PasswordNotTaken if key && form => "This host signs in with a key only, not a password. Choose Private Key and try again.",
        Tried::PasswordNotTaken if key => "This host signs in with a key only, not a password.",
        Tried::PasswordNotTaken => "This host doesn't sign in with a password.",
        Tried::KeyRefused if password && form => "The host refused that key. It takes a password too: choose Password to sign in with one.",
        Tried::KeyRefused if password => "The host refused that key. It takes a password too.",
        Tried::KeyRefused => "The host refused that key.",
        Tried::KeyTakenWantsMore => "The host took that key and wants a password as well, which couldn't be given here.",
        Tried::Password | Tried::Nothing => "The host refused that sign-in.",
    }
}

/// What a host asks during a keyboard-interactive sign-in: its name for the
/// step, what it says, and each prompt with whether the answer may be shown.
pub(crate) struct Questions {
    pub name: String,
    pub instructions: String,
    pub prompts: Vec<(String, bool)>,
    /// The account's password, asked for by the server itself after a key
    /// (not one of the host's own questions): the page may keep the answer
    /// for this tab's reconnects, as it keeps the typed sign-in.
    pub password: bool,
}

/// Said with the password question when it's asked again.
const WRONG_PASSWORD: &str = "That password wasn't right. Try again.";

/// Whoever answers a host's sign-in questions: the person on the page, over
/// its WebSocket, or nobody (a wake sent over plain HTTP). The answers, one
/// per prompt, or why there are none, in words.
pub(crate) trait Asker {
    /// Whether a person is there to answer (and to try again after a refusal).
    fn interactive(&self) -> bool {
        true
    }
    fn ask(&mut self, questions: &Questions) -> impl std::future::Future<Output = Result<Vec<String>, String>> + Send;
}

/// Nobody to ask: only the typed password answers (see [answer_with_password]).
pub(crate) struct NoAsker;

impl Asker for NoAsker {
    fn interactive(&self) -> bool {
        false
    }
    async fn ask(&mut self, _: &Questions) -> Result<Vec<String>, String> {
        Err("It asks for more than a password to sign in (a verification code, say), which a wake can't answer. Use a key, or a host that takes a password alone.".into())
    }
}

/// Whether [prompt] asks for a one-time code rather than a password (the
/// app's isCodePrompt).
fn is_code_prompt(prompt: &str) -> bool {
    let p = prompt.to_lowercase();
    ["code", "otp", "token", "verification", "one-time", "2fa", "passcode"].iter().any(|w| p.contains(w))
        || p.match_indices("pin").any(|(i, _)| !p[i + 3..].starts_with(|c: char| c.is_alphanumeric() || c == '_'))
}

/// The typed [password] as the answer to [prompts], when they are only a
/// hidden prompt for a password (the way many hosts ask for it over
/// keyboard-interactive); None for anything else, a code included.
fn answer_with_password(prompts: &[russh::client::Prompt], password: &str) -> Option<Vec<String>> {
    let [p] = prompts else { return None };
    if password.is_empty() || p.echo {
        return None;
    }
    let text = p.prompt.to_lowercase();
    (text.contains("password") && !is_code_prompt(&text)).then(|| vec![password.to_owned()])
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
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
    };
    // SFTP is SSH opened at its files: its terminal is the same sign-in.
    if row.protocol != "ssh" && row.protocol != "sftp" {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That host is opened as a remote desktop."));
    }
    // A host shared with someone: its key is confirmed by each person, and kept
    // only for its owner.
    let keeps = row.owner == user.id;
    let os = serde_json::from_str::<Value>(&row.options).ok().and_then(|o| o["os"]["id"].as_str().map(str::to_owned));
    let saved = (row.label, row.address, row.port, row.username, row.host_key, keeps, os);
    let signed_in = crate::signed_in::hash_of(&headers);
    Ok(ws.on_upgrade(move |socket| async move {
        if let Err(e) = run(app, user, ip, signed_in, id, saved, socket).await {
            crate::log_line!("web terminal: {e:#}");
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
    signed_in: String,
    id: i64,
    (label, address, port, saved_user, known, keeps, os): (String, String, i64, String, Option<String>, bool, Option<String>),
    mut socket: WebSocket,
) -> anyhow::Result<()> {
    // The first message: how to sign in, and how big the window is.
    let first = tokio::time::timeout(Duration::from_secs(60), socket.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let Ok(start) = serde_json::from_str::<Start>(text.as_str()) else { return Ok(()) };
    let username = if start.username.trim().is_empty() { saved_user.clone() } else { start.username.trim().to_owned() };
    if username.is_empty() {
        say(&mut socket, json!({ "type": "error", "error": "This host has no username to sign in with." })).await;
        return Ok(());
    }
    // Twenty open at most per person (terminals and file sessions together).
    let Some(slot) = crate::terminal_tools::slot(&app, user.id) else {
        say(&mut socket, json!({ "type": "error", "error": crate::terminal_tools::TOO_MANY })).await;
        return Ok(());
    };
    let creds = Credentials { username: username.clone(), password: start.password.clone(), key: start.key.clone(), passphrase: start.passphrase.clone(), trust: start.trust.clone() };
    let (session, trusted_now) = match open_ssh(&address, port, known.clone(), &creds, &mut SocketAsker(&mut socket)).await {
        Ok(opened) => opened,
        Err(OpenError::HostKey { fingerprint, changed }) => {
            // What it was before, when it changed, so the two can be compared.
            let previous = if changed { known.clone() } else { None };
            say(&mut socket, json!({ "type": "hostkey", "fingerprint": fingerprint, "changed": changed, "previous": previous })).await;
            return Ok(());
        }
        Err(OpenError::Failed { message, fingerprint }) => {
            // Never reached the host (unreachable, or no answer): a page
            // reconnecting a dropped session tries again.
            let network = fingerprint.is_none();
            // A key the person confirmed is remembered even if the sign-in then fails.
            if keeps && let Some(fp) = fingerprint.filter(|fp| known.as_deref() != Some(fp.as_str())) {
                let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![fp, id]);
            }
            say(&mut socket, json!({ "type": "error", "error": message, "network": network })).await;
            return Ok(());
        }
    };
    // Trusted now: remembered.
    if keeps && known.as_deref() != Some(trusted_now.as_str()) {
        let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![trusted_now, id]);
    }
    let session = Arc::new(session);
    // The page can browse files and power the machine off through this same
    // connection while the session is open.
    let token = crate::auth::token(16);
    let live = Arc::new(crate::terminal_tools::Live::new(user.id, label.clone(), session.clone(), os.clone(), (start.key.trim().is_empty() && !start.password.is_empty()).then(|| start.password.clone())));
    // Counted among the open ones now, in the same step.
    slot.admit(&app, token.clone(), live.clone());
    let _forget = crate::terminal_tools::Forget(app.clone(), token.clone());
    let mut channel = session.channel_open_session().await?;
    channel.request_pty(false, "xterm-256color", start.cols.unwrap_or(80), start.rows.unwrap_or(24), 0, 0, &[]).await?;
    channel.request_shell(true).await?;
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "terminal_opened", None, json!({ "host": label, "address": format!("{address}:{port}"), "as": username }), &ip);
    touch_host(&app, id);
    say(&mut socket, json!({ "type": "ready", "session": token, "power": crate::terminal_tools::actions_for(os.as_deref()) })).await;
    // What the machine runs and its MAC, asked over this same connection, as
    // the app asks over its own: its Power follows on the page, and its
    // owner's hosts keep what was found.
    let (learned_tx, mut learned) = tokio::sync::mpsc::channel::<Value>(1);
    {
        let (app, session, live) = (app.clone(), session.clone(), live.clone());
        let owner = keeps.then_some(user.id);
        tokio::spawn(async move {
            if let Some(found) = learn_over_ssh(&app, owner, id, &session).await {
                live.set_os(found.clone());
                let _ = learned_tx.send(json!({ "type": "power", "power": crate::terminal_tools::actions_for(Some(&found)) })).await;
            }
        });
    }
    // Whether the shell ended on its own (exit, logout): the page reconnects
    // anything else, a dropped connection.
    let mut exited = false;
    // A ping now and then, as the files socket below: a shell sitting quiet
    // (a prompt, an editor, a long silent job) sends nothing, and a proxy in
    // between closes a socket that says nothing for a minute or so. The page
    // would then sign in again into a new shell, the old one's work gone.
    let mut tick = tokio::time::interval(SOCKET_PING);
    tick.tick().await;
    // Its sign-in ended (signed out, or ended from another device): so is
    // the terminal, at once.
    let gone = crate::signed_in::until_gone(app.clone(), Some(signed_in));
    tokio::pin!(gone);
    let mut signed_out = false;
    loop {
        tokio::select! {
            _ = &mut gone => {
                say(&mut socket, json!({ "type": "error", "error": crate::signed_in::GONE })).await;
                signed_out = true;
                break;
            }
            Some(update) = learned.recv() => say(&mut socket, update).await,
            _ = tick.tick() => {
                if socket.send(Message::Ping(Vec::new().into())).await.is_err() {
                    break;
                }
            }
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
                    // The exit status comes after the end of the output, before the close.
                    Some(ChannelMsg::ExitStatus { .. }) => exited = true,
                    Some(ChannelMsg::Close) | None => break,
                    _ => {}
                }
            }
        }
    }
    if !signed_out {
        say(&mut socket, json!({ "type": "closed", "clean": exited })).await;
    }
    let _ = session.disconnect(Disconnect::ByApplication, "", "en").await;
    Ok(())
}

/// What a host runs and its MAC, asked over its terminal's connection once
/// signed in (host_probe.rs, the app's commands, read the same way). Saved
/// to [owner]'s hosts at the same address, when it's theirs: the system
/// where it differs, the MAC where none is set. The system's logo id, if
/// one was found.
async fn learn_over_ssh(app: &App, owner: Option<i64>, id: i64, session: &client::Handle<Client>) -> Option<String> {
    use crate::host_probe as probe;
    use crate::terminal_tools::output;
    // All of it or nothing: one cut short (the session ending) could read a
    // NAS as plain Linux.
    let os = match output(session, probe::OS_COMMAND).await.filter(|o| o.contains("@@END")).as_deref().and_then(probe::parse_os_probe) {
        Some(os) => Some(os),
        None => output(session, probe::WINDOWS_COMMAND).await.as_deref().and_then(probe::parse_windows_ver),
    }
    .filter(probe::Os::savable);
    let mac = output(session, probe::MAC_COMMAND).await.as_deref().and_then(probe::parse_mac);
    if let Some(owner) = owner {
        save_learned(&app.db.lock().unwrap(), owner, id, os.as_ref(), mac.as_deref());
    }
    os.map(|o| o.id)
}

/// A saved host as same_machine weighs it.
pub(crate) struct Kept {
    pub id: i64,
    pub protocol: String,
    pub address: String,
    pub port: i64,
    /// The key or certificate it was trusted with.
    pub key: Option<String>,
}

fn kind(protocol: &str) -> &str {
    if protocol == "sftp" { "ssh" } else { protocol }
}

fn norm(address: &str) -> String {
    address.trim().to_lowercase()
}

/// Whether [other] is the same machine as [host], for sharing what's
/// learned about it: hosts at one address are one machine, unless the keys
/// they were trusted with say otherwise (two of one kind with different
/// keys: a router forwarding to two machines, a container's own SSH), and
/// then nothing crosses to that address's other kinds of host either. As
/// the app's sameMachine (same_machine.dart): design/host-probe.json holds
/// the cases both test.
pub(crate) fn same_machine(hosts: &[Kept], host: &Kept, other: &Kept) -> bool {
    if other.id == host.id {
        return true;
    }
    let address = norm(&host.address);
    if norm(&other.address) != address {
        return false;
    }
    if kind(&other.protocol) == kind(&host.protocol) {
        if let (Some(a), Some(b)) = (&host.key, &other.key) {
            return a == b;
        }
        if other.port == host.port {
            return true;
        }
    }
    !several_machines_at(hosts, &address)
}

/// Whether [address] is known to be several machines: two hosts of one kind
/// there trusted with different keys.
fn several_machines_at(hosts: &[Kept], address: &str) -> bool {
    let mut seen: std::collections::HashMap<&str, &str> = std::collections::HashMap::new();
    for h in hosts.iter().filter(|h| norm(&h.address) == address) {
        if let Some(k) = &h.key
            && *seen.entry(kind(&h.protocol)).or_insert(k.as_str()) != k.as_str()
        {
            return true;
        }
    }
    false
}

/// Puts what host [learner] was found to run, and its MAC, on it and on
/// [owner]'s other saved hosts for the same machine (same_machine, as the
/// app's saveHostOs and shareMacWithSameMachine). Not stamped as changed, as last_used isn't: a
/// stamp would refuse the person's next edit there as made elsewhere, and
/// the app's sync takes a changed field by itself (mirror_merge.dart).
fn save_learned(db: &rusqlite::Connection, owner: i64, learner: i64, os: Option<&crate::host_probe::Os>, mac: Option<&str>) {
    let Ok(address) = db.query_row("SELECT address FROM saved_hosts WHERE id = ?1 AND user_id = ?2", params![learner, owner], |r| r.get::<_, String>(0)) else { return };
    let rows: Vec<(Kept, Option<String>)> = db
        .prepare("SELECT id, protocol, address, port, host_key, options FROM saved_hosts WHERE user_id = ?1 AND lower(trim(address)) = ?2 AND temp = 0")
        .and_then(|mut q| {
            q.query_map(params![owner, norm(&address)], |r| {
                Ok((Kept { id: r.get(0)?, protocol: r.get(1)?, address: r.get(2)?, port: r.get(3)?, key: r.get(4)? }, r.get(5)?))
            })?
            .collect()
        })
        .unwrap_or_default();
    let seen: Vec<Kept> = rows.iter().map(|(s, _)| Kept { id: s.id, protocol: s.protocol.clone(), address: s.address.clone(), port: s.port, key: s.key.clone() }).collect();
    let Some(host) = seen.iter().find(|s| s.id == learner) else { return };
    for (s, options) in &rows {
        if !same_machine(&seen, host, s) {
            continue;
        }
        let id = s.id;
        let options = options.clone();
        let mut o: Value = options.and_then(|s| serde_json::from_str(&s).ok()).filter(Value::is_object).unwrap_or_else(|| json!({}));
        let mut changed = false;
        if let Some(os) = os
            && o["os"] != os.saved()
        {
            o["os"] = os.saved();
            changed = true;
        }
        if let Some(mac) = mac
            && o["mac"].as_str().unwrap_or("").is_empty()
        {
            o["mac"] = json!(mac);
            changed = true;
        }
        if changed {
            let _ = db.execute("UPDATE saved_hosts SET options = ?1 WHERE id = ?2", params![o.to_string(), id]);
        }
    }
}

/// A host's files with no terminal (the app's Browse Files): a WebSocket that
/// signs in as the terminal's does (the same first message, host key and
/// sign-in questions), then holds an SSH connection with no shell on it for
/// the page's file browser (the terminal's /terminal/{token}/files calls).
/// It ends when the page closes the socket, the connection drops, or nothing
/// is asked of it for half an hour.
pub async fn files(State(app): State<Arc<App>>, user: User, ip: ClientIp, headers: HeaderMap, Path(id): Path<i64>, ws: WebSocketUpgrade) -> ApiResult<Response> {
    require(&app)?;
    same_origin(&headers)?;
    let Some(row) = usable_host(&app, &user, id)? else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
    };
    // A remote desktop host's files, as the app's Browse Files there: over
    // SSH on port 22 of the same machine. Its saved key is the desktop's
    // certificate, so the SSH key is confirmed each time instead of kept.
    let desktop = row.protocol != "ssh" && row.protocol != "sftp";
    let keeps = row.owner == user.id && !desktop;
    let os = serde_json::from_str::<Value>(&row.options).ok().and_then(|o| o["os"]["id"].as_str().map(str::to_owned));
    let (port, known) = if desktop { (22, None) } else { (row.port, row.host_key) };
    let saved = (row.label, row.address, port, row.username, known, keeps, os);
    let signed_in = crate::signed_in::hash_of(&headers);
    Ok(ws.on_upgrade(move |socket| async move {
        if let Err(e) = run_files(app, user, ip, signed_in, id, saved, socket).await {
            crate::log_line!("web files: {e:#}");
        }
    }))
}

/// How often a terminal's or a files session's socket is pinged while
/// nothing else goes over it: well inside the minute a proxy (nginx by
/// default) waits before closing a silent one.
const SOCKET_PING: Duration = Duration::from_secs(25);

/// How long a files session lasts with nothing asked of it.
const FILES_IDLE: Duration = Duration::from_secs(30 * 60);

async fn run_files(
    app: Arc<App>,
    user: User,
    ip: ClientIp,
    signed_in: String,
    id: i64,
    (label, address, port, saved_user, known, keeps, os): (String, String, i64, String, Option<String>, bool, Option<String>),
    mut socket: WebSocket,
) -> anyhow::Result<()> {
    let first = tokio::time::timeout(Duration::from_secs(60), socket.recv()).await;
    let Ok(Some(Ok(Message::Text(text)))) = first else { return Ok(()) };
    let Ok(start) = serde_json::from_str::<Start>(text.as_str()) else { return Ok(()) };
    let username = if start.username.trim().is_empty() { saved_user.clone() } else { start.username.trim().to_owned() };
    if username.is_empty() {
        say(&mut socket, json!({ "type": "error", "error": "This host has no username to sign in with." })).await;
        return Ok(());
    }
    let Some(slot) = crate::terminal_tools::slot(&app, user.id) else {
        say(&mut socket, json!({ "type": "error", "error": crate::terminal_tools::TOO_MANY })).await;
        return Ok(());
    };
    let creds = Credentials { username: username.clone(), password: start.password, key: start.key, passphrase: start.passphrase, trust: start.trust };
    let (session, trusted_now) = match open_ssh(&address, port, known.clone(), &creds, &mut SocketAsker(&mut socket)).await {
        Ok(opened) => opened,
        Err(OpenError::HostKey { fingerprint, changed }) => {
            // What it was before, when it changed, so the two can be compared.
            let previous = if changed { known.clone() } else { None };
            say(&mut socket, json!({ "type": "hostkey", "fingerprint": fingerprint, "changed": changed, "previous": previous })).await;
            return Ok(());
        }
        Err(OpenError::Failed { message, fingerprint }) => {
            let network = fingerprint.is_none();
            if keeps && let Some(fp) = fingerprint.filter(|fp| known.as_deref() != Some(fp.as_str())) {
                let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![fp, id]);
            }
            say(&mut socket, json!({ "type": "error", "error": message, "network": network })).await;
            return Ok(());
        }
    };
    drop(creds);
    if keeps && known.as_deref() != Some(trusted_now.as_str()) {
        let _ = app.db.lock().unwrap().execute("UPDATE saved_hosts SET host_key = ?1 WHERE id = ?2", params![trusted_now, id]);
    }
    let session = Arc::new(session);
    let token = crate::auth::token(16);
    // No password kept: there's no power menu here, only files.
    let live = Arc::new(crate::terminal_tools::Live::new(user.id, label.clone(), session.clone(), os, None));
    // Counted among the open ones now, in the same step.
    slot.admit(&app, token.clone(), live.clone());
    let _forget = crate::terminal_tools::Forget(app.clone(), token.clone());
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "files_opened", None, json!({ "host": label, "address": format!("{address}:{port}"), "as": username }), &ip);
    touch_host(&app, id);
    say(&mut socket, json!({ "type": "ready", "session": token })).await;
    // A ping now and then keeps a proxy in between from closing a quiet
    // socket, and is when the connection and the idle time are checked.
    let mut tick = tokio::time::interval(SOCKET_PING);
    tick.tick().await;
    let gone = crate::signed_in::until_gone(app.clone(), Some(signed_in));
    tokio::pin!(gone);
    let why = loop {
        tokio::select! {
            _ = &mut gone => break Some(crate::signed_in::GONE),
            incoming = socket.recv() => match incoming {
                Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break None,
                _ => {}
            },
            _ = tick.tick() => {
                if session.is_closed() {
                    break Some("The connection was lost.");
                }
                if live.idle() > FILES_IDLE {
                    break Some("Closed after half an hour with nothing asked of it.");
                }
                if socket.send(Message::Ping(Vec::new().into())).await.is_err() {
                    break None;
                }
            }
        }
    };
    if let Some(why) = why {
        say(&mut socket, json!({ "type": "closed", "error": why })).await;
    }
    let _ = session.disconnect(Disconnect::ByApplication, "", "en").await;
    Ok(())
}

/// Notes that saved host [id] was just opened, for the lists' Recent order
/// (the web's and the app's). Not an edit: its `updated` stays.
pub fn touch_host(app: &App, id: i64) {
    touch(&app.db.lock().unwrap(), id);
}

fn touch(db: &rusqlite::Connection, id: i64) {
    let _ = db.execute("UPDATE saved_hosts SET last_used = ?1 WHERE id = ?2", params![now(), id]);
}

/// The person on the page answers the host's sign-in questions: they are
/// sent as `prompts`, and the page answers with `answers` (null to cancel),
/// within two minutes.
struct SocketAsker<'a>(&'a mut WebSocket);

impl Asker for SocketAsker<'_> {
    async fn ask(&mut self, q: &Questions) -> Result<Vec<String>, String> {
        let prompts: Vec<Value> = q.prompts.iter().map(|(prompt, echo)| json!({ "prompt": prompt, "echo": echo })).collect();
        say(self.0, json!({ "type": "prompts", "name": q.name, "instructions": q.instructions, "prompts": prompts, "password": q.password })).await;
        let deadline = tokio::time::Instant::now() + Duration::from_secs(120);
        loop {
            match tokio::time::timeout_at(deadline, self.0.recv()).await {
                Err(_) => return Err("No answer came in time. Connect again to sign in.".into()),
                Ok(Some(Ok(Message::Text(text)))) => {
                    let Ok(v) = serde_json::from_str::<Value>(text.as_str()) else { continue };
                    if v["type"] != "answers" {
                        continue;
                    }
                    let Some(list) = v["answers"].as_array() else { return Err("Sign-in canceled.".into()) };
                    return Ok(list.iter().map(|a| a.as_str().unwrap_or("").chars().take(1024).collect()).collect());
                }
                Ok(Some(Ok(Message::Close(_)) | Err(_)) | None) => return Err("Sign-in canceled.".into()),
                Ok(_) => {}
            }
        }
    }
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
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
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

/// The hosts other people shared with [user] (on their own, through a shared
/// group, or with everyone), as an app lists them: theirs to open, not to
/// change, with the owner's private options already left out.
fn shared_with(db: &rusqlite::Connection, user: &User) -> rusqlite::Result<Vec<Value>> {
    Ok(visible_hosts(db, user, None)?
        .into_iter()
        .filter(|h| h["mine"] == json!(false))
        .map(|h| {
            json!({
                "id": h["id"], "label": h["label"], "protocol": h["protocol"], "address": h["address"], "port": h["port"],
                "username": h["username"], "group": h["group"], "auth": h["auth"], "options": h["options"], "owner": h["owner"],
            })
        })
        .collect())
}

/// The app's ids of [user]'s own hosts that are shared on their own (with
/// everyone or with people), each with whether it's everyone's and with how
/// many people, for the cards' "Shared with everyone" / "Shared with 2
/// people" the web console shows too.
fn shared_out(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Vec<(String, bool, i64)>> {
    db.prepare(
        "SELECT client_id, shared, (SELECT COUNT(*) FROM saved_host_shares s WHERE s.host_id = h.id)
         FROM saved_hosts h WHERE user_id = ?1 AND temp = 0 AND client_id IS NOT NULL
         AND (shared = 1 OR EXISTS (SELECT 1 FROM saved_host_shares s WHERE s.host_id = h.id)) ORDER BY id",
    )?
    .query_map(params![user], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
    .collect()
}

/// The hosts others shared with this person, for an app to list beside its
/// own, and which of this person's own hosts are shared.
pub async fn shared_get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    require(&app)?;
    let db = app.db.lock().unwrap();
    let list = shared_with(&db, &user)?;
    let mine = shared_out(&db, user.id)?;
    // mine_shared: the ids alone (what older apps read); mine_shares: each
    // with everyone and how many people.
    let ids: Vec<&String> = mine.iter().map(|(id, _, _)| id).collect();
    let shares: Vec<Value> = mine.iter().map(|(id, everyone, people)| json!({ "id": id, "everyone": everyone, "people": people })).collect();
    Ok(Json(json!({ "hosts": list, "mine_shared": ids, "mine_shares": shares })))
}

/// The server's id of this person's host the app knows as [client_id].
fn mirrored_id(db: &rusqlite::Connection, user: i64, client_id: &str) -> ApiResult<i64> {
    db.query_row("SELECT id FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2 AND temp = 0", params![user, client_id], |r| r.get(0))
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."))
}

/// Who one of this person's mirrored hosts is shared with, by the app's id.
pub async fn mirror_shares_get(State(app): State<Arc<App>>, user: User, Path(client_id): Path<String>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let db = app.db.lock().unwrap();
    let id = mirrored_id(&db, user.id, &client_id)?;
    let everyone: bool = db.query_row("SELECT shared FROM saved_hosts WHERE id = ?1", params![id], |r| r.get(0))?;
    let users: Vec<i64> = db
        .prepare("SELECT user_id FROM saved_host_shares WHERE host_id = ?1 ORDER BY user_id")?
        .query_map(params![id], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    Ok(Json(json!({ "everyone": everyone, "users": users })))
}

/// Shares one of this person's mirrored hosts, by the app's id: the same as
/// sharing it from the web.
pub async fn mirror_shares_put(State(app): State<Arc<App>>, user: User, Path(client_id): Path<String>, s: Json<Shares>) -> ApiResult<Json<Value>> {
    let id = {
        require(&app)?;
        mirrored_id(&app.db.lock().unwrap(), user.id, &client_id)?
    };
    share(State(app), user, Path(id), s).await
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
    /// What the app holds of the options (see [APP_OPTIONS]).
    #[serde(default)]
    options: Value,
    /// 2 from an app that sends the longer list of options (0 before).
    #[serde(default)]
    rev: u32,
    /// When the host was last edited (Unix seconds): the server's own time of
    /// it going out, an app's time of its edit coming in (0 if unknown).
    #[serde(default)]
    modified: i64,
    /// From an app: the `modified` of the server's copy it merged against. A
    /// host the server has edited since is left as it is, for the app to
    /// merge again, so a web edit in between is never overwritten.
    #[serde(default, skip_serializing)]
    expected: Option<i64>,
    /// The fingerprint of the key or certificate trusted for this host (not a
    /// secret): the server's if it has one, an app's, kept only where the
    /// server has none, so a changed key is never quietly taken over.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    trust: Option<String>,
}

fn mirrored_list(db: &rusqlite::Connection, user: i64) -> rusqlite::Result<Vec<Mirrored>> {
    // Hosts made on the web get an id the app can adopt.
    db.execute(
        "UPDATE saved_hosts SET client_id = lower(hex(randomblob(16))) WHERE user_id = ?1 AND client_id IS NULL",
        params![user],
    )?;
    db.prepare("SELECT client_id, label, protocol, address, port, username, grp, auth, options, updated, host_key FROM saved_hosts WHERE user_id = ?1 AND temp = 0 ORDER BY id")?
        .query_map(params![user], |r| {
            Ok(Mirrored { client_id: r.get(0)?, label: r.get(1)?, protocol: r.get(2)?, address: r.get(3)?, port: r.get(4)?, username: r.get(5)?, group: r.get(6)?, auth: r.get(7)?, options: serde_json::from_str(&r.get::<_, String>(8)?).unwrap_or_else(|_| json!({})), rev: 3, modified: r.get(9)?, expected: None, trust: r.get(10)? })
        })?
        .collect()
}

/// This person's saved hosts for an app to match against its own.
pub async fn mirror_get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    require(&app)?;
    let db = app.db.lock().unwrap();
    note_synced(&db, user.id)?;
    let list = mirrored_list(&db, user.id)?;
    // The data epoch (sync.rs): a restore from a backup changes it, and the app
    // then merges without reading hosts missing here as deleted.
    Ok(Json(json!({ "hosts": list, "epoch": crate::sync::epoch(&db)? })))
}

/// Writes one host from an app, unless it's one the server won't keep or one
/// the server has changed since the app last saw it. Whether it was written.
fn write_mirrored(tx: &rusqlite::Connection, user: i64, h: &Mirrored) -> rusqlite::Result<bool> {
    // Each option is checked on its own below: one the server doesn't keep is left out, not a reason to refuse the host.
    let check_as = Host { label: h.label.clone(), protocol: h.protocol.clone(), address: h.address.clone(), port: Some(h.port), username: h.username.clone(), group: h.group.clone(), auth: h.auth.clone(), options: json!({}), expected: None, temporary: false };
    if h.client_id.is_empty() || h.client_id.len() > 64 || check(&check_as).is_err() {
        return Ok(false);
    }
    let current: Option<(String, i64)> = tx
        .query_row("SELECT options, updated FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2", params![user, h.client_id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    if let (Some((_, updated)), Some(expected)) = (&current, h.expected)
        && *updated != expected
    {
        return Ok(false);
    }
    // What the app doesn't hold (the web's text size) stays as it was.
    let old: Value = current.as_ref().and_then(|(o, _)| serde_json::from_str(o).ok()).unwrap_or_else(|| json!({}));
    let merged = merge_app_options(&old, &h.options, h.rev);
    // The time of the newest edit it holds: the app's, if it says, never in the future.
    let at = if h.modified > 0 { h.modified.min(now()) } else { now() };
    // Never earlier than what the server already holds, so an edit's time can't
    // go backwards and make the next web save look stale.
    let at = at.max(current.as_ref().map_or(0, |(_, updated)| *updated));
    tx.execute(
        "INSERT INTO saved_hosts (user_id, client_id, label, protocol, address, port, username, grp, created, auth, options, updated) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?9, ?8, ?10, ?11, ?12)
         ON CONFLICT (user_id, client_id) WHERE client_id IS NOT NULL DO UPDATE SET
            label = excluded.label, username = excluded.username, grp = excluded.grp, auth = excluded.auth, options = excluded.options, updated = excluded.updated,
            host_key = CASE WHEN saved_hosts.address = excluded.address AND saved_hosts.port = excluded.port AND saved_hosts.protocol = excluded.protocol THEN saved_hosts.host_key ELSE NULL END,
            address = excluded.address, port = excluded.port, protocol = excluded.protocol",
        params![user, h.client_id, h.label.trim(), h.protocol, h.address.trim(), h.port, h.username.trim(), now(), h.group.trim(), auth_of(&h.auth), options_of(&merged), at],
    )?;
    // A key trusted on the app's side comes across only where the server has
    // none (the upsert above forgets one when the address changed).
    if let Some(fp) = h.trust.as_deref().filter(|f| valid_fingerprint(f)) {
        tx.execute("UPDATE saved_hosts SET host_key = ?3 WHERE user_id = ?1 AND client_id = ?2 AND host_key IS NULL", params![user, h.client_id, fp])?;
    }
    Ok(true)
}

/// A key fingerprint as SSH (`SHA256:...`) or a certificate (hex) writes it.
fn valid_fingerprint(f: &str) -> bool {
    (8..=128).contains(&f.len()) && f.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=' | b':' | b'.' | b'-'))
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
        write_mirrored(&tx, user.id, h)?;
    }
    for id in &m.deleted {
        tx.execute("DELETE FROM saved_hosts WHERE user_id = ?1 AND client_id = ?2", params![user.id, id])?;
    }
    tx.commit()?;
    prune_folders(&db, user.id)?;
    note_synced(&db, user.id)?;
    let list = mirrored_list(&db, user.id)?;
    // The data epoch (sync.rs): a restore from a backup changes it, and the app
    // then merges without reading hosts missing here as deleted.
    Ok(Json(json!({ "hosts": list, "epoch": crate::sync::epoch(&db)? })))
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
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Which group?"));
    }
    let db = app.db.lock().unwrap();
    let hosts: i64 = db.query_row("SELECT COUNT(*) FROM saved_hosts WHERE user_id = ?1 AND grp = ?2", params![user.id, name], |r| r.get(0))?;
    if hosts == 0 {
        prune_folders(&db, user.id)?;
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That group has no hosts in it."));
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

#[derive(Deserialize)]
pub struct FolderRename {
    from: String,
    #[serde(default)]
    to: String,
}

/// A group name as the host form takes one: up to 60 characters, none of them
/// control characters ("" for none).
fn valid_group(name: &str) -> bool {
    name.chars().count() <= 60 && !name.chars().any(char::is_control)
}

/// Renames [user]'s group [from] to [to] on every host of theirs in it, and
/// who it's shared with along with it; [to] "" takes the hosts out of any
/// group. Into a group that's already there, the hosts join it under that
/// group's sharing (never the other way round, which would open the hosts
/// already in it to more people). Each host counts as edited, so the apps take
/// the new name. How many hosts moved.
fn rename_folder(db: &rusqlite::Connection, user: i64, from: &str, to: &str) -> rusqlite::Result<usize> {
    let tx = db.unchecked_transaction()?;
    let joins: bool = tx.query_row(
        "SELECT EXISTS (SELECT 1 FROM saved_hosts WHERE user_id = ?1 AND grp = ?2) OR EXISTS (SELECT 1 FROM saved_folders WHERE user_id = ?1 AND name = ?2)",
        params![user, to],
        |r| r.get(0),
    )?;
    let n = tx.execute("UPDATE saved_hosts SET grp = ?3, updated = ?4 WHERE user_id = ?1 AND grp = ?2", params![user, from, to, now()])?;
    // A new name: who it's shared with goes with it.
    if !to.is_empty() && !joins {
        tx.execute("UPDATE saved_folders SET name = ?3 WHERE user_id = ?1 AND name = ?2", params![user, from, to])?;
        tx.execute("UPDATE saved_folder_shares SET name = ?3 WHERE user_id = ?1 AND name = ?2", params![user, from, to])?;
    }
    tx.commit()?;
    prune_folders(db, user)?;
    Ok(n)
}

/// Renames one of this person's groups (or, to "", ungroups its hosts).
pub async fn rename_group(State(app): State<Arc<App>>, user: User, Json(r): Json<FolderRename>) -> ApiResult<Json<Value>> {
    require(&app)?;
    let (from, to) = (r.from.trim(), r.to.trim());
    if from.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Which group?"));
    }
    if !valid_group(to) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A group name up to 60 characters."));
    }
    if from == to {
        return Ok(Json(json!({ "ok": true, "hosts": 0 })));
    }
    let n = rename_folder(&app.db.lock().unwrap(), user.id, from, to)?;
    if n == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That group isn't there."));
    }
    Ok(Json(json!({ "ok": true, "hosts": n })))
}

/// Forgets the key (or certificate) trusted for [user]'s own host [id]. Whether
/// it was theirs to forget.
fn forget_key(db: &rusqlite::Connection, user: i64, id: i64) -> rusqlite::Result<bool> {
    Ok(db.execute("UPDATE saved_hosts SET host_key = NULL WHERE id = ?1 AND user_id = ?2", params![id, user])? > 0)
}

/// Forgets a host's trusted key, so the next connection shows it and asks
/// again (the fix when a machine was reinstalled). Only its owner can.
pub async fn forget_host_key(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    require(&app)?;
    if !forget_key(&app.db.lock().unwrap(), user.id, id)? {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That host isn't there."));
    }
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_refused_sign_in_says_what_the_host_takes() {
        let set = |kinds: &[MethodKind]| MethodSet::from(kinds);
        let key_only = set(&[MethodKind::PublicKey]);
        let both = set(&[MethodKind::PublicKey, MethodKind::Password]);
        let questions = set(&[MethodKind::PublicKey, MethodKind::KeyboardInteractive]);
        // A password typed for a host that takes keys only: said, with what to do.
        assert_eq!(refusal(Tried::PasswordNotTaken, &key_only, true), "This host signs in with a key only, not a password. Choose Private Key and try again.");
        assert_eq!(refusal(Tried::PasswordNotTaken, &MethodSet::empty(), true), "This host doesn't sign in with a password.");
        // A key the host refused, where a password would do.
        assert_eq!(refusal(Tried::KeyRefused, &both, true), "The host refused that key. It takes a password too: choose Password to sign in with one.");
        assert_eq!(refusal(Tried::KeyRefused, &questions, true), "The host refused that key. It takes a password too: choose Password to sign in with one.");
        assert_eq!(refusal(Tried::KeyRefused, &key_only, true), "The host refused that key.");
        // A wrong password stays the plain sentence (never "takes a key only").
        assert_eq!(refusal(Tried::Password, &both, true), "The host refused that sign-in.");
        assert_eq!(refusal(Tried::Nothing, &key_only, true), "The host refused that sign-in.");
        assert!(refusal(Tried::KeyTakenWantsMore, &set(&[MethodKind::Password]), false).contains("wants a password as well"));
        // Where there's no form (a wake through a saved host), the fact
        // alone: nothing about choosing what isn't there to choose.
        for tried in [Tried::PasswordNotTaken, Tried::KeyRefused, Tried::KeyTakenWantsMore, Tried::Password, Tried::Nothing] {
            for methods in [&key_only, &both, &questions, &MethodSet::empty()] {
                let said = refusal(tried, methods, false);
                assert!(!said.to_lowercase().contains("choose"), "{tried:?}: {said}");
            }
        }
        assert_eq!(refusal(Tried::PasswordNotTaken, &key_only, false), "This host signs in with a key only, not a password.");
        assert_eq!(refusal(Tried::KeyRefused, &both, false), "The host refused that key. It takes a password too.");
    }

    #[test]
    fn the_same_machine_as_the_app_tells_it() {
        let doc: Value = serde_json::from_str(include_str!("../../../../design/host-probe.json")).unwrap();
        for c in doc["same_machine"].as_array().unwrap() {
            let specs = c["hosts"].as_array().unwrap();
            // The server's hosts have no jump hosts (they stay on the device).
            if specs.iter().any(|h| h.get("jump").is_some()) {
                continue;
            }
            let hosts: Vec<Kept> = specs
                .iter()
                .enumerate()
                .map(|(i, h)| Kept { id: i as i64, protocol: h["protocol"].as_str().unwrap().into(), address: h["address"].as_str().unwrap().into(), port: h["port"].as_i64().unwrap(), key: h["key"].as_str().map(str::to_owned) })
                .collect();
            let name = |i: i64| specs[i as usize]["id"].as_str().unwrap().to_owned();
            let learner = hosts.iter().find(|h| name(h.id) == c["learner"].as_str().unwrap()).unwrap();
            let mut got: Vec<String> = hosts.iter().filter(|h| same_machine(&hosts, learner, h)).map(|h| name(h.id)).collect();
            got.sort();
            let want: Vec<String> = c["expect"].as_array().unwrap().iter().map(|v| v.as_str().unwrap().to_owned()).collect();
            assert_eq!(got, want, "{}", c["name"]);
        }
    }

    #[test]
    fn what_ssh_found_goes_on_the_same_machines_hosts_only() {
        let dir = std::env::temp_dir().join(format!("periscope-learned-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alice"), (2, "bob")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        for (user, label, address, options) in [
            (1, "box ssh", "192.0.2.5", r#"{}"#),
            (1, "box rdp", " 192.0.2.5 ", r#"{"mac":"11:22:33:44:55:66","os":{"id":"linux","name":"Linux"}}"#),
            (1, "other", "192.0.2.6", r#"{}"#),
            (2, "bob's", "192.0.2.5", r#"{}"#),
        ] {
            db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, options) VALUES (?1, ?2, 'ssh', ?3, 22, '', '', 0, ?4)", params![user, label, address, options]).unwrap();
        }
        let os = crate::host_probe::Os { id: "ubuntu".into(), name: "Ubuntu 24.04.1 LTS".into(), version: None, kernel: None, arch: None };
        save_learned(&db, 1, 1, Some(&os), Some("aa:bb:cc:dd:ee:ff"));
        let options = |label: &str| -> Value { serde_json::from_str(&db.query_row("SELECT options FROM saved_hosts WHERE label = ?1", [label], |r| r.get::<_, String>(0)).unwrap()).unwrap() };
        assert_eq!(options("box ssh"), json!({ "os": { "id": "ubuntu", "name": "Ubuntu 24.04.1 LTS" }, "mac": "aa:bb:cc:dd:ee:ff" }));
        // The same machine by another way in: the system, and its own MAC kept.
        assert_eq!(options("box rdp")["os"]["id"], "ubuntu");
        assert_eq!(options("box rdp")["mac"], "11:22:33:44:55:66");
        // Another machine, and someone else's host: untouched.
        assert_eq!(options("other"), json!({}));
        assert_eq!(options("bob's"), json!({}));
        // Not stamped as changed: the person's next edit isn't refused as one
        // made elsewhere.
        let stamped: i64 = db.query_row("SELECT COUNT(*) FROM saved_hosts WHERE updated > 0", [], |r| r.get(0)).unwrap();
        assert_eq!(stamped, 0);
        // A name with control characters in it (a host's own words) is saved
        // as the validator takes it: none.
        let odd = crate::host_probe::Os { name: "Evil\u{1b}[2J\tOS".into(), ..os };
        save_learned(&db, 1, 3, Some(&odd), None);
        assert_eq!(options("other")["os"]["name"], "Evil [2J OS");
        assert!(valid_options(&options("other")));
        let _ = std::fs::remove_dir_all(&dir);
    }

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

    #[test]
    fn renaming_a_group_moves_its_hosts_and_its_sharing_and_only_the_owners() {
        let dir = std::env::temp_dir().join(format!("periscope-rename-group-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alice"), (2, "bob"), (3, "carol")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        let add = |owner: i64, label: &str, grp: &str| {
            db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, updated) VALUES (?1, ?2, 'ssh', 'h', 22, '', ?3, 0, 0)", params![owner, label, grp]).unwrap();
        };
        add(1, "a1", "Lab");
        add(1, "a2", "Lab");
        add(1, "a3", "Home");
        add(2, "b1", "Lab");
        db.execute("INSERT INTO saved_folders (user_id, name, shared) VALUES (1, 'Lab', 0), (2, 'Lab', 1)", []).unwrap();
        db.execute("INSERT INTO saved_folder_shares (user_id, name, with_user) VALUES (1, 'Lab', 2)", []).unwrap();
        let group_of = |db: &rusqlite::Connection, label: &str| -> String { db.query_row("SELECT grp FROM saved_hosts WHERE label = ?1", params![label], |r| r.get(0)).unwrap() };
        let folders = |db: &rusqlite::Connection, user: i64| -> Vec<String> {
            db.prepare("SELECT name FROM saved_folders WHERE user_id = ?1 UNION ALL SELECT name || '>' || with_user FROM saved_folder_shares WHERE user_id = ?1 ORDER BY 1").unwrap().query_map(params![user], |r| r.get(0)).unwrap().map(Result::unwrap).collect()
        };

        // A new name: alice's two hosts move, and who it's shared with goes along.
        assert_eq!(rename_folder(&db, 1, "Lab", "Lab 2").unwrap(), 2);
        assert_eq!((group_of(&db, "a1"), group_of(&db, "a2"), group_of(&db, "a3")), ("Lab 2".into(), "Lab 2".into(), "Home".into()));
        assert_eq!(folders(&db, 1), vec!["Lab 2", "Lab 2>2"]);
        // Each counts as an edit, so the apps take the new name.
        let updated: i64 = db.query_row("SELECT updated FROM saved_hosts WHERE label = 'a1'", [], |r| r.get(0)).unwrap();
        assert!(updated >= now() - 5);
        // Bob's group of the same name is his own: untouched.
        assert_eq!(group_of(&db, "b1"), "Lab");
        assert_eq!(folders(&db, 2), vec!["Lab"]);

        // Into a group that's there: they join it, and its (lack of) sharing
        // stays, so Home's host isn't opened to bob.
        assert_eq!(rename_folder(&db, 1, "Lab 2", "Home").unwrap(), 2);
        assert_eq!(group_of(&db, "a1"), "Home");
        assert!(folders(&db, 1).is_empty());

        // To nothing: ungrouped. Nothing in it: nothing moves.
        assert_eq!(rename_folder(&db, 1, "Home", "").unwrap(), 3);
        assert_eq!(group_of(&db, "a3"), "");
        assert_eq!(rename_folder(&db, 3, "Lab", "Mine").unwrap(), 0);
        assert_eq!(group_of(&db, "b1"), "Lab");
        assert!(valid_group("") && valid_group(&"x".repeat(60)) && !valid_group(&"x".repeat(61)) && !valid_group("a\nb"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_its_owner_forgets_a_hosts_key() {
        let dir = std::env::temp_dir().join(format!("periscope-forget-key-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alice"), (2, "bob")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, shared, host_key) VALUES (1, 'box', 'ssh', 'h', 22, '', '', 0, 1, 'SHA256:abc')", []).unwrap();
        let id = db.last_insert_rowid();
        let key = |db: &rusqlite::Connection| -> Option<String> { db.query_row("SELECT host_key FROM saved_hosts", [], |r| r.get(0)).unwrap() };
        let alice = crate::auth::User { id: 1, name: "alice".into(), username: "alice".into(), role: "member".into(), two_step: false };
        let bob = crate::auth::User { id: 2, name: "bob".into(), username: "bob".into(), role: "member".into(), two_step: false };
        // Its owner sees the fingerprint; someone it's shared with doesn't.
        assert_eq!(visible_hosts(&db, &alice, None).unwrap()[0]["fingerprint"], "SHA256:abc");
        assert!(visible_hosts(&db, &bob, None).unwrap()[0].get("fingerprint").is_none());
        // Shared with bob, but not his to forget.
        assert!(!forget_key(&db, 2, id).unwrap());
        assert_eq!(key(&db).as_deref(), Some("SHA256:abc"));
        assert!(forget_key(&db, 1, id).unwrap());
        assert_eq!(key(&db), None);
        assert_eq!(visible_hosts(&db, &alice, None).unwrap()[0]["trusted"], false);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_typed_password_answers_only_a_lone_hidden_password_prompt() {
        let p = |prompt: &str, echo: bool| russh::client::Prompt { prompt: prompt.into(), echo };
        assert_eq!(answer_with_password(&[p("Password: ", false)], "pw"), Some(vec!["pw".to_owned()]));
        assert_eq!(answer_with_password(&[p("jay@box's password:", false)], "pw"), Some(vec!["pw".to_owned()]));
        // Nothing typed, shown as typed, a code, or more than one question: the person is asked.
        assert_eq!(answer_with_password(&[p("Password: ", false)], ""), None);
        assert_eq!(answer_with_password(&[p("Password: ", true)], "pw"), None);
        assert_eq!(answer_with_password(&[p("One-time password (OATH) for `jay':", false)], "pw"), None);
        assert_eq!(answer_with_password(&[p("Verification code: ", false)], "pw"), None);
        assert_eq!(answer_with_password(&[p("Password: ", false), p("Verification code: ", false)], "pw"), None);
        assert!(is_code_prompt("Enter PIN:") && is_code_prompt("pin") && !is_code_prompt("Spinning password:"));
    }

    #[test]
    fn opening_a_host_records_when_without_counting_as_an_edit() {
        let dir = std::env::temp_dir().join(format!("periscope-last-used-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'a', 'a', 'x', 'member', 0)", []).unwrap();
        db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, updated) VALUES (1, 'box', 'ssh', 'h', 22, '', '', 0, 5)", []).unwrap();
        let id = db.last_insert_rowid();
        let me = crate::auth::User { id: 1, name: "a".into(), username: "a".into(), role: "member".into(), two_step: false };
        assert_eq!(visible_hosts(&db, &me, None).unwrap()[0]["last_used"], Value::Null);
        touch(&db, id);
        let host = &visible_hosts(&db, &me, None).unwrap()[0];
        assert!(host["last_used"].as_i64().is_some_and(|t| t >= now() - 5));
        assert_eq!(host["modified"], 5);
        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod options_merge_tests {
    use super::{Mirrored, forget_temporary, merge_app_options, mirrored_list, options_of, visible_hosts, write_mirrored};
    use rusqlite::params;
    use serde_json::json;

    #[test]
    fn the_app_writes_its_keys_and_the_webs_stay() {
        let old = json!({ "quality": "best", "scale": 150, "wallpaper": false });
        let merged = merge_app_options(&old, &json!({ "quality": "bandwidth", "layout": 1033 }), 3);
        assert_eq!(merged, json!({ "quality": "bandwidth", "layout": 1033, "scale": 150 }));
    }

    #[test]
    fn a_newer_app_owns_how_it_connects_and_an_older_one_leaves_it() {
        let old = json!({ "gateway": "gw.example.com", "sound": false, "scale": 150, "quality": "best" });
        // Newer: what it leaves out goes, the web's text size stays.
        let newer = merge_app_options(&old, &json!({ "mac": "AA:BB:CC:DD:EE:FF", "favorite": true, "tags": ["lab"] }), 2);
        assert_eq!(newer, json!({ "scale": 150, "mac": "AA:BB:CC:DD:EE:FF", "favorite": true, "tags": ["lab"] }));
        // Older: only the display choices are its to write.
        let older = merge_app_options(&old, &json!({ "layout": 1033, "mac": "aa:bb:cc:dd:ee:ff" }), 1);
        assert_eq!(older, json!({ "gateway": "gw.example.com", "sound": false, "scale": 150, "layout": 1033 }));
    }

    #[test]
    fn the_wake_host_is_the_apps_only_from_revision_three() {
        let old = json!({ "wake_via": "abc123", "scale": 150 });
        // An app that doesn't know it yet leaves it alone.
        assert_eq!(merge_app_options(&old, &json!({ "favorite": true }), 2), json!({ "wake_via": "abc123", "scale": 150, "favorite": true }));
        // One that does owns it: cleared when it leaves it out, set when it sends it.
        assert_eq!(merge_app_options(&old, &json!({}), 3), json!({ "scale": 150 }));
        assert_eq!(merge_app_options(&old, &json!({ "wake_via": "def-456" }), 3), json!({ "wake_via": "def-456", "scale": 150 }));
        // Only an id: nothing that could be a path or a command.
        assert_eq!(merge_app_options(&json!({}), &json!({ "wake_via": "a b; ls" }), 3), json!({}));
    }

    #[test]
    fn what_isnt_valid_is_left_out_of_the_merge() {
        let merged = merge_app_options(&json!({}), &json!({ "mac": "nope", "notes": "x".repeat(1001), "tags": [""], "favorite": "yes", "quality": "best", "os": { "id": "arch", "name": "Arch Linux" } }), 3);
        assert_eq!(merged, json!({ "quality": "best", "os": { "id": "arch", "name": "Arch Linux" } }));
    }

    #[test]
    fn a_mac_has_one_spelling() {
        assert_eq!(options_of(&json!({ "mac": "AA-BB-CC-DD-EE-0F" })), r#"{"mac":"aa:bb:cc:dd:ee:0f"}"#);
        assert_eq!(options_of(&json!({ "mac": "" })), "{}");
    }

    fn host(label: &str, modified: i64, expected: Option<i64>) -> Mirrored {
        Mirrored { client_id: "h1".into(), label: label.into(), protocol: "ssh".into(), address: "10.0.0.2".into(), port: 22, username: String::new(), group: String::new(), auth: "auto".into(), options: json!({}), rev: 3, modified, expected, trust: None }
    }

    #[test]
    fn a_host_the_web_changed_meanwhile_is_not_overwritten() {
        let dir = std::env::temp_dir().join(format!("periscope-mirror-race-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'a', 'a', 'x', 'member', 0)", []).unwrap();
        assert!(write_mirrored(&db, 1, &host("first", 1000, None)).unwrap());
        let updated = |db: &rusqlite::Connection| -> i64 { db.query_row("SELECT updated FROM saved_hosts", [], |r| r.get(0)).unwrap() };
        assert_eq!(updated(&db), 1000);
        // The web edits it (a newer time).
        db.execute("UPDATE saved_hosts SET label = 'web edit', updated = 2000", []).unwrap();
        // The app merged against the older copy: refused, the web's stays.
        assert!(!write_mirrored(&db, 1, &host("app edit", 1500, Some(1000))).unwrap());
        let label: String = db.query_row("SELECT label FROM saved_hosts", [], |r| r.get(0)).unwrap();
        assert_eq!(label, "web edit");
        // Merged against the current copy: written, and keeps the time of its newest edit.
        assert!(write_mirrored(&db, 1, &host("merged", 2500, Some(2000))).unwrap());
        assert_eq!(updated(&db), 2500);
        // A time in the future is never kept.
        assert!(write_mirrored(&db, 1, &host("later", i64::MAX, None)).unwrap());
        assert!(updated(&db) <= crate::auth::now());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_host_opened_once_is_unlisted_and_forgotten_after_an_hour() {
        let dir = std::env::temp_dir().join(format!("periscope-temp-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'a', 'a', 'x', 'member', 0)", []).unwrap();
        let now = crate::auth::now();
        for (label, temp, created) in [("kept", 0, 0), ("fresh", 1, now), ("stale", 1, now - 7200)] {
            db.execute("INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, temp) VALUES (1, ?1, 'ssh', 'h', 22, '', '', ?2, ?3)", params![label, created, temp]).unwrap();
        }
        // Not in what the app mirrors.
        assert_eq!(mirrored_list(&db, 1).unwrap().len(), 1);
        // Opened by itself, it says so (the desktop page leaves Power out for it).
        let me = crate::auth::User { id: 1, name: "a".into(), username: "a".into(), role: "member".into(), two_step: false };
        let fresh: i64 = db.query_row("SELECT id FROM saved_hosts WHERE label = 'fresh'", [], |r| r.get(0)).unwrap();
        assert_eq!(visible_hosts(&db, &me, Some(fresh)).unwrap()[0]["temporary"], true);
        assert!(visible_hosts(&db, &me, None).unwrap()[0].get("temporary").is_none());
        forget_temporary(&db);
        let left: Vec<String> = db.prepare("SELECT label FROM saved_hosts ORDER BY id").unwrap().query_map([], |r| r.get(0)).unwrap().map(Result::unwrap).collect();
        assert_eq!(left, vec!["kept", "fresh"]);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_shared_list_holds_only_others_hosts_without_their_private_options() {
        let dir = std::env::temp_dir().join(format!("periscope-shared-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alice"), (2, "bob"), (3, "carol")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        let add = |owner: i64, label: &str, grp: &str, shared: bool, temp: bool| {
            db.execute(
                "INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, shared, temp, options) VALUES (?1, ?2, 'ssh', 'h', 22, 'u', ?3, 0, ?4, ?5, ?6)",
                params![owner, label, grp, shared, temp, r#"{"notes":"private","favorite":true,"quality":"best"}"#],
            )
            .unwrap();
            db.last_insert_rowid()
        };
        add(2, "mine", "", false, false);
        let to_me = add(1, "to bob", "", false, false);
        db.execute("INSERT INTO saved_host_shares (host_id, user_id) VALUES (?1, 2)", params![to_me]).unwrap();
        add(1, "to everyone", "", true, false);
        add(1, "in a shared group", "Lab", false, false);
        db.execute("INSERT INTO saved_folders (user_id, name, shared) VALUES (1, 'Lab', 0)", []).unwrap();
        db.execute("INSERT INTO saved_folder_shares (user_id, name, with_user) VALUES (1, 'Lab', 2)", []).unwrap();
        add(1, "not shared", "", false, false);
        let to_carol = add(3, "to carol", "", false, false);
        db.execute("INSERT INTO saved_host_shares (host_id, user_id) VALUES (?1, 3)", params![to_carol]).unwrap();
        add(1, "opened once", "", true, true);

        let bob = crate::auth::User { id: 2, name: "bob".into(), username: "bob".into(), role: "member".into(), two_step: false };
        let list = super::shared_with(&db, &bob).unwrap();
        let labels: Vec<&str> = list.iter().map(|h| h["label"].as_str().unwrap()).collect();
        assert_eq!(labels, vec!["in a shared group", "to bob", "to everyone"]);
        for h in &list {
            assert_eq!(h["owner"], "alice");
            assert_eq!(h["options"], json!({ "quality": "best" }));
            assert!(h.get("shared_with").is_none() && h.get("mine").is_none());
        }
        // Alice's own hosts shared on their own (not through a group), by the app's id.
        db.execute("UPDATE saved_hosts SET client_id = 'c' || id WHERE user_id = 1 AND temp = 0", []).unwrap();
        let out = super::shared_out(&db, 1).unwrap();
        assert_eq!(out, vec![(format!("c{to_me}"), false, 1), (format!("c{}", to_me + 1), true, 0)]);
        assert!(super::shared_out(&db, 2).unwrap().is_empty());
        // Sharing by the app's id: only the owner finds the host.
        assert_eq!(super::mirrored_id(&db, 1, &format!("c{to_me}")).ok(), Some(to_me));
        assert!(super::mirrored_id(&db, 2, &format!("c{to_me}")).is_err());
        assert!(super::mirrored_id(&db, 1, "nope").is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_trusted_key_comes_across_only_where_the_server_has_none() {
        let dir = std::env::temp_dir().join(format!("periscope-trust-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'a', 'a', 'x', 'member', 0)", []).unwrap();
        let key = |db: &rusqlite::Connection| -> Option<String> { db.query_row("SELECT host_key FROM saved_hosts", [], |r| r.get(0)).unwrap() };
        let mut h = host("box", 100, None);
        h.trust = Some("SHA256:abcdefghijklmnop".into());
        assert!(write_mirrored(&db, 1, &h).unwrap());
        assert_eq!(key(&db).as_deref(), Some("SHA256:abcdefghijklmnop"));
        // A different key from the app never replaces the one the server holds.
        h.trust = Some("SHA256:zzzzzzzzzzzzzzzz".into());
        h.modified = 200;
        assert!(write_mirrored(&db, 1, &h).unwrap());
        assert_eq!(key(&db).as_deref(), Some("SHA256:abcdefghijklmnop"));
        // A moved host forgets the key, and the app's (for the new address) is taken.
        h.address = "10.0.0.3".into();
        h.modified = 300;
        assert!(write_mirrored(&db, 1, &h).unwrap());
        assert_eq!(key(&db).as_deref(), Some("SHA256:zzzzzzzzzzzzzzzz"));
        // Not a fingerprint: ignored.
        db.execute("UPDATE saved_hosts SET host_key = NULL", []).unwrap();
        h.trust = Some("not a key; drop table".into());
        assert!(write_mirrored(&db, 1, &h).unwrap());
        assert_eq!(key(&db), None);
        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod wake_router_tests {
    use super::wake_router_in;
    use rusqlite::params;
    use serde_json::json;

    fn db() -> rusqlite::Connection {
        let dir = std::env::temp_dir().join(format!("periscope-wake-routers-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "a"), (2, "b")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        let host = |user: i64, client: &str, address: &str, protocol: &str, temp: bool| {
            db.execute(
                "INSERT INTO saved_hosts (user_id, label, address, protocol, client_id, temp, created) VALUES (?1, ?2, ?3, ?4, ?2, ?5, 0)",
                params![user, client, address, protocol, temp],
            )
            .unwrap();
        };
        host(1, "home", "192.168.1.1", "ssh", false);
        host(1, "office", "10.0.5.1", "ssh", false);
        host(1, "desk", "10.0.5.1", "rdp", false);
        host(1, "once", "172.16.0.1", "ssh", true);
        host(2, "theirs", "172.17.0.1", "ssh", false);
        db
    }

    fn routers(db: &rusqlite::Connection, list: serde_json::Value) {
        db.execute("INSERT OR REPLACE INTO user_prefs (user_id, key, value, at) VALUES (1, 'wake_routers', ?1, 1)", params![list.to_string()]).unwrap();
    }

    fn chosen(db: &rusqlite::Connection, woken: Option<&str>, target: Option<&str>) -> (Option<String>, bool) {
        let (r, has, _) = wake_router_in(db, 1, woken, target.map(|t| t.parse().unwrap())).unwrap();
        (r.map(|r| r.client), has)
    }

    #[test]
    fn only_your_own_saved_ssh_hosts_are_routers() {
        let db = db();
        assert_eq!(chosen(&db, None, Some("192.168.1.9")), (None, false));
        // Another person's host, a desktop, a host opened once, one deleted: none of them.
        routers(&db, json!([{ "id": "theirs", "networks": [] }, { "id": "desk", "networks": [] }, { "id": "once", "networks": [] }, { "id": "gone", "networks": [] }]));
        assert_eq!(chosen(&db, None, None), (None, false));
        routers(&db, json!([{ "id": "gone", "networks": [] }, { "id": "home", "networks": [] }, { "id": "office", "networks": ["10.0.5.0/24"] }]));
        // The one serving it, its own /24 for one whose networks aren't read yet.
        assert_eq!(chosen(&db, None, Some("10.0.5.20")), (Some("office".into()), true));
        assert_eq!(chosen(&db, None, Some("192.168.1.9")), (Some("home".into()), true));
        // On none, with one unread: the first that's there.
        assert_eq!(chosen(&db, None, Some("172.20.0.9")), (Some("home".into()), true));
        // A router isn't woken through a router.
        assert_eq!(chosen(&db, Some("office"), Some("10.0.5.1")), (None, true));
        // Every router's networks read, none serving it: none, and it's said why.
        routers(&db, json!([{ "id": "home", "networks": ["192.168.1.0/24"] }, { "id": "office", "networks": ["10.0.5.0/24"] }]));
        assert_eq!(chosen(&db, None, Some("172.20.0.9")), (None, true));
        assert_eq!(chosen(&db, None, Some("100.100.1.2")), (None, true));
    }
}

#[cfg(test)]
mod hosts_bulk_tests {
    use super::*;

    fn db() -> (std::path::PathBuf, rusqlite::Connection) {
        let dir = std::env::temp_dir().join(format!("periscope-hosts-bulk-{}-{:?}", std::process::id(), std::thread::current().id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, name) in [(1, "alex"), (2, "blair")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'member', 0)", params![id, name]).unwrap();
        }
        for (id, user, label, grp) in [(1, 1, "Studio", ""), (2, 1, "Den", "Home"), (3, 2, "Blair's", "")] {
            db.execute("INSERT INTO saved_hosts (id, user_id, label, protocol, address, port, username, grp, created, options) VALUES (?1, ?2, ?3, 'ssh', '192.0.2.9', 22, '', ?4, 0, '{\"tags\":[\"lab\"]}')", params![id, user, label, grp]).unwrap();
        }
        (dir, db)
    }

    fn group(db: &rusqlite::Connection, id: i64) -> String {
        db.query_row("SELECT grp FROM saved_hosts WHERE id = ?1", [id], |r| r.get(0)).unwrap()
    }

    #[test]
    fn a_hosts_tag_is_kept_as_a_computers_is() {
        // The same cases as the app's test/clean_tag_test.dart.
        let one = |t: &str| crate::devices::clean_tags(&[t.to_owned()]).first().cloned().unwrap_or_default();
        assert_eq!(one("Web Server"), "web-server");
        assert_eq!(one("#lab"), "lab");
        assert_eq!(one("  v1.2_beta "), "v1.2-beta");
        assert_eq!(one("--edge--"), "edge");
        assert_eq!(one("Café"), "café");
        assert_eq!(one(&"a".repeat(30)), "a".repeat(30));
        assert_eq!(one(&"a".repeat(50)), "a".repeat(40));
        // Two long tags alike in their first 24 stay two.
        assert_eq!(crate::devices::clean_tags(&["kitchen-and-living-room-left".to_owned(), "kitchen-and-living-room-right".to_owned()]).len(), 2);
        // Letters keep their combining marks: Devanagari, Thai.
        assert_eq!(one("हिन्दी"), "हिन्दी");
        assert_eq!(one("ภาษาไทย"), "ภาษาไทย");
        assert_eq!(one("ห้องนั่งเล่น"), "ห้องนั่งเล่น");
        // Symbols that Rust calls alphabetic aren't letters: as the app's.
        assert_eq!(one("Ⓐb"), "b");
        assert_eq!(one("!!!"), "");
    }

    #[test]
    fn more_tags_than_a_host_can_have_are_refused_with_words() {
        let host = |n: usize| -> Host { serde_json::from_value(json!({ "label": "Desk", "address": "192.0.2.4", "protocol": "ssh", "options": { "tags": (0..n).map(|i| format!("t{i:02}")).collect::<Vec<_>>() } })).unwrap() };
        assert!(check(&host(crate::devices::MAX_TAGS)).is_ok());
        let no = check(&host(crate::devices::MAX_TAGS + 1)).unwrap_err();
        assert_eq!((no.0, no.1.as_str()), (StatusCode::BAD_REQUEST, "A host can have up to 20 tags."));
        // Typed twice (or twice once cleaned) is one tag.
        let twice: Host = serde_json::from_value(json!({ "label": "Desk", "address": "192.0.2.4", "protocol": "ssh", "options": { "tags": (0..30).map(|i| if i % 2 == 0 { format!("t{:02}", i / 2) } else { format!("T{:02}", i / 2) }).collect::<Vec<_>>() } })).unwrap();
        assert!(check(&twice).is_ok());
    }

    #[test]
    fn an_sftp_host_is_kept_as_the_apps_is() {
        // SSH opened at its files: saved from the web's editor and mirrored
        // from the app alike, on port 22 unless it says otherwise.
        let host = |p: &str| -> Host { serde_json::from_value(json!({ "label": "Files", "address": "192.0.2.4", "protocol": p })).unwrap() };
        assert!(check(&host("sftp")).is_ok());
        assert_eq!(host("sftp").port(), 22);
        let no = check(&host("ftp")).unwrap_err();
        assert_eq!(no.1, "That protocol isn't one of SSH, SFTP, VNC or RDP.");
    }

    #[test]
    fn host_tags_are_stored_as_a_computers_are_whoever_writes_them() {
        // The web editor's save and the app's sync both go through these.
        let stored: Value = serde_json::from_str(&options_of(&json!({ "tags": ["Home Lab", "#NAS", "home lab", "!!!"], "notes": "x" }))).unwrap();
        assert_eq!(stored, json!({ "tags": ["home-lab", "nas"], "notes": "x" }));
        assert_eq!(serde_json::from_str::<Value>(&options_of(&json!({ "tags": ["!!!"] }))).unwrap(), json!({}));
        let merged = merge_app_options(&json!({}), &json!({ "tags": ["Home Lab", "Office"] }), 3);
        assert_eq!(merged, json!({ "tags": ["home-lab", "office"] }));
        // As many as a computer can have, no more.
        let many: Vec<String> = (0..30).map(|i| format!("t{i:02}")).collect();
        let kept: Value = serde_json::from_str(&options_of(&json!({ "tags": many }))).unwrap();
        assert_eq!(kept["tags"].as_array().unwrap().len(), crate::devices::MAX_TAGS);
    }

    #[test]
    fn tags_from_before_the_one_rule_are_cleaned_once_as_the_server_starts() {
        let (dir, db) = db();
        db.execute(r#"UPDATE saved_hosts SET updated = 7, options = '{"tags":["Home Lab","NAS"],"notes":"kept"}' WHERE id = 1"#, []).unwrap();
        db.execute(r#"UPDATE saved_hosts SET updated = 7, options = '{"tags":["lab"]}' WHERE id = 2"#, []).unwrap();
        assert_eq!(clean_saved_tags(&db).unwrap(), 1);
        let (options, at): (String, i64) = db.query_row("SELECT options, updated FROM saved_hosts WHERE id = 1", [], |r| Ok((r.get(0)?, r.get(1)?))).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&options).unwrap(), json!({ "tags": ["home-lab", "nas"], "notes": "kept" }));
        // Marked edited, so the app takes it at its next sync.
        assert!(at > 7);
        // One that was clean already isn't touched; nor is anything a second time.
        let at2: i64 = db.query_row("SELECT updated FROM saved_hosts WHERE id = 2", [], |r| r.get(0)).unwrap();
        assert_eq!(at2, 7);
        assert_eq!(clean_saved_tags(&db).unwrap(), 0);
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn retagging_says_what_happened() {
        use crate::devices::{MAX_TAGS, retag};
        let tags = vec!["lab".to_owned()];
        assert_eq!(retag(&tags, "work", true), Ok((vec!["lab".into(), "work".into()], "Tag work added.".into(), true)));
        assert_eq!(retag(&tags, "lab", true), Ok((tags.clone(), "Already tagged lab.".into(), false)));
        assert_eq!(retag(&tags, "lab", false), Ok((vec![], "Tag lab removed.".into(), true)));
        assert_eq!(retag(&tags, "work", false), Ok((tags.clone(), "Didn't have the tag work.".into(), false)));
        let full: Vec<String> = (0..MAX_TAGS).map(|i| format!("t{i:02}")).collect();
        assert_eq!(retag(&full, "one-more", true), Err("It has 20 tags already, as many as it can have.".into()));
    }

    #[test]
    fn several_of_your_own_hosts_move_tag_and_go_together() {
        let (dir, db) = db();
        let r = hosts_bulk(&db, 1, "move", "Office", "", &[1, 2, 3]).unwrap();
        assert_eq!((group(&db, 1), group(&db, 2)), ("Office".into(), "Office".into()));
        // Someone else's isn't touched, and says why.
        assert_eq!(group(&db, 3), "");
        assert_eq!((r[2]["ok"].as_bool(), r[2]["message"].as_str()), (Some(false), Some("That host isn't there.")));
        assert_eq!(r[0]["message"], "Moved to Office.");
        hosts_bulk(&db, 1, "move", "", "", &[2]).unwrap();
        assert_eq!(group(&db, 2), "");
        // Moved where it is: not written (its edit time stays).
        let at = |db: &rusqlite::Connection| db.query_row("SELECT updated FROM saved_hosts WHERE id = 2", [], |r| r.get::<_, i64>(0)).unwrap();
        db.execute("UPDATE saved_hosts SET updated = 7 WHERE id = 2", []).unwrap();
        hosts_bulk(&db, 1, "move", "", "", &[2]).unwrap();
        assert_eq!(at(&db), 7);
        let r = hosts_bulk(&db, 1, "tag_add", "", "work", &[1]).unwrap();
        assert_eq!(r[0]["message"], "Tag work added.");
        let tags: String = db.query_row("SELECT options FROM saved_hosts WHERE id = 1", [], |r| r.get(0)).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&tags).unwrap()["tags"], json!(["lab", "work"]));
        // Already: said so, not "added" again, and not doubled or written.
        let again = hosts_bulk(&db, 1, "tag_add", "", "lab", &[1]).unwrap();
        assert_eq!((again[0]["message"].as_str(), again[0]["ok"].as_bool(), again[0]["changed"].as_bool()), (Some("Already tagged lab."), Some(true), Some(false)));
        // A tag it never had isn't "removed".
        let never = hosts_bulk(&db, 1, "tag_remove", "", "attic", &[1]).unwrap();
        assert_eq!((never[0]["message"].as_str(), never[0]["changed"].as_bool()), (Some("Didn't have the tag attic."), Some(false)));
        // One kept as typed before the one tag rule is found by its clean form.
        db.execute(r#"UPDATE saved_hosts SET options = '{"tags":["Home Lab","work"]}' WHERE id = 2"#, []).unwrap();
        let old = hosts_bulk(&db, 1, "tag_remove", "", "home-lab", &[2]).unwrap();
        assert_eq!((old[0]["message"].as_str(), old[0]["changed"].as_bool()), (Some("Tag home-lab removed."), Some(true)));
        let tags: String = db.query_row("SELECT options FROM saved_hosts WHERE id = 2", [], |r| r.get(0)).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&tags).unwrap()["tags"], json!(["work"]));
        let gone = hosts_bulk(&db, 1, "tag_remove", "", "lab", &[1]).unwrap();
        assert_eq!((gone[0]["message"].as_str(), gone[0]["changed"].as_bool()), (Some("Tag lab removed."), Some(true)));
        hosts_bulk(&db, 1, "tag_remove", "", "work", &[1]).unwrap();
        let tags: String = db.query_row("SELECT options FROM saved_hosts WHERE id = 1", [], |r| r.get(0)).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&tags).unwrap().get("tags"), None);
        hosts_bulk(&db, 1, "delete", "", "", &[1, 3]).unwrap();
        let left: i64 = db.query_row("SELECT COUNT(*) FROM saved_hosts", [], |r| r.get(0)).unwrap();
        assert_eq!(left, 2);
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
