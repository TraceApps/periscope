//! What happened on the server, for admins: sign-ins (and failed ones),
//! connections and when computers were in use, computers added, shared and
//! removed, people invited, joining and leaving, roles and passwords
//! changed. Kept for [KEEP_DAYS].
//!
//! Each entry keeps the names as they were, so it still reads right after
//! a person or a computer is gone.

use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::{ConnectInfo, FromRequestParts, Query, State};
use axum::http::request::Parts;
use rusqlite::{Connection, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::auth::{ApiError, ApiResult, User, now};

const KEEP_DAYS: i64 = 90;
const PAGE: i64 = 50;

/// Where a request came from: the address it came from, or the one a proxy
/// on this machine or network says it forwarded (never a forwarded address
/// from the internet at large, which anyone could make up).
#[derive(Clone, Debug, Default)]
pub struct ClientIp(pub Option<String>);

impl<S: Send + Sync> FromRequestParts<S> for ClientIp {
    type Rejection = std::convert::Infallible;

    async fn from_request_parts(parts: &mut Parts, _: &S) -> Result<Self, Self::Rejection> {
        let peer = parts.extensions.get::<ConnectInfo<SocketAddr>>().map(|c| c.0.ip());
        let local = |ip: &IpAddr| match ip {
            IpAddr::V4(v4) => v4.is_loopback() || v4.is_private(),
            IpAddr::V6(v6) => v6.is_loopback() || v6.is_unique_local(),
        };
        let forwarded = parts
            .headers
            .get("x-forwarded-for")
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.split(',').next())
            .map(|v| v.trim().to_owned())
            .filter(|v| v.parse::<IpAddr>().is_ok());
        let ip = match (peer, forwarded) {
            (Some(p), Some(f)) if local(&p) => Some(f),
            (Some(p), _) => Some(p.to_canonical().to_string()),
            (None, f) => f,
        };
        Ok(Self(ip))
    }
}

/// Who did it, as they were then.
pub enum Actor<'a> {
    User(&'a User),
    /// Someone by id and name (the owner of an install link, say).
    Named(i64, &'a str),
    /// Not signed in (a failed sign-in).
    Nobody,
}

/// Notes [kind] in the log. Never fails what's being done: a note that
/// can't be written is only reported.
pub fn record(
    db: &Connection,
    actor: Actor,
    kind: &str,
    device: Option<(i64, &str)>,
    detail: Value,
    ip: &ClientIp,
) {
    let (actor_id, actor_name) = match actor {
        Actor::User(u) => (Some(u.id), Some(u.name.as_str())),
        Actor::Named(id, name) => (Some(id), Some(name)),
        Actor::Nobody => (None, None),
    };
    if let Err(e) = db.execute(
        "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail, ip)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
        params![
            now(),
            actor_id,
            actor_name,
            kind,
            device.map(|d| d.0),
            device.map(|d| d.1),
            detail.to_string(),
            ip.0
        ],
    ) {
        eprintln!("activity not recorded ({kind}): {e}");
    }
}

/// Clears out entries older than [KEEP_DAYS], now and once a day.
pub fn start_pruning(app: Arc<App>) {
    tokio::spawn(async move {
        let mut every = tokio::time::interval(Duration::from_secs(86_400));
        loop {
            every.tick().await;
            let cutoff = now() - KEEP_DAYS * 86_400;
            if let Err(e) = app
                .db
                .lock()
                .unwrap()
                .execute_batch(&format!(
                    "DELETE FROM events WHERE at < {cutoff}; DELETE FROM uninstalls WHERE created < {cutoff};"
                ))
            {
                eprintln!("activity not pruned: {e}");
            }
        }
    });
}

#[derive(Deserialize)]
pub struct Filter {
    /// Entries before this one, for the next page.
    before: Option<i64>,
    /// Only these kinds, comma-separated.
    kinds: Option<String>,
    /// Only entries naming this: a person, a computer, an address.
    q: Option<String>,
}

/// The newest entries first, a page at a time (admins).
pub async fn list(State(app): State<Arc<App>>, user: User, Query(f): Query<Filter>) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(axum::http::StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let kinds: Vec<String> = f
        .kinds
        .as_deref()
        .unwrap_or("")
        .split(',')
        .map(str::trim)
        .filter(|k| !k.is_empty())
        .map(str::to_owned)
        .collect();
    let q = f.q.as_deref().map(str::trim).filter(|q| !q.is_empty()).map(|q| format!("%{q}%"));
    let db = app.db.lock().unwrap();
    // The kinds as a JSON list, matched with json_each: any number, no
    // text pasted into the query.
    let kinds_json = serde_json::to_string(&kinds).unwrap_or_else(|_| "[]".into());
    let mut stmt = db.prepare(
        "SELECT id, at, actor_name, kind, device_id, device_name, detail, ip FROM events
         WHERE (?1 IS NULL OR id < ?1)
           AND (?2 = '[]' OR kind IN (SELECT value FROM json_each(?2)))
           AND (?3 IS NULL OR actor_name LIKE ?3 OR device_name LIKE ?3 OR ip LIKE ?3 OR detail LIKE ?3)
         ORDER BY id DESC LIMIT ?4",
    )?;
    let events = stmt
        .query_map(params![f.before, kinds_json, q, PAGE + 1], |r| {
            Ok(json!({
                "id": r.get::<_, i64>(0)?,
                "at": r.get::<_, i64>(1)?,
                "actor": r.get::<_, Option<String>>(2)?,
                "kind": r.get::<_, String>(3)?,
                "device_id": r.get::<_, Option<i64>>(4)?,
                "device": r.get::<_, Option<String>>(5)?,
                "detail": serde_json::from_str::<Value>(&r.get::<_, String>(6)?).unwrap_or(Value::Null),
                "ip": r.get::<_, Option<String>>(7)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let more = events.len() as i64 > PAGE;
    let events: Vec<Value> = events.into_iter().take(PAGE as usize).collect();
    Ok(Json(json!({ "events": events, "more": more })))
}
