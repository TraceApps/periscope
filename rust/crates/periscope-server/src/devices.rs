//! Computers: adding them with one-time install links, and listing them.
//!
//! Adding one: someone signed in makes a link (`/join/<token>`), good for
//! one computer for a day. Opened on the computer, the page offers the
//! agent and a one-line install; the agent then enrolls with the token and
//! its own identity (its certificate's fingerprint), and gets a secret it
//! keeps, with which it connects to the server from then on (agents.rs).

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now, token};

/// How long an install link works.
const LINK_HOURS: i64 = 24;

/// A link's token: ten letters and digits in two fives, easy to read out,
/// with none that look alike (Crockford's base 32).
fn link_token() -> String {
    readable_token(2)
}

/// [groups] fives of letters and digits, none alike: a deploy key is four
/// (100 bits), since it works many times and for long.
pub fn readable_token(groups: usize) -> String {
    const ALPHABET: &[u8] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    let mut bytes = vec![0u8; groups * 5];
    getrandom::getrandom(&mut bytes).expect("the system has no randomness");
    let chars: Vec<char> = bytes.iter().map(|b| ALPHABET[(b & 31) as usize] as char).collect();
    chars.chunks(5).map(|c| c.iter().collect::<String>()).collect::<Vec<_>>().join("-")
}

pub fn secret_hash(secret: &str) -> String {
    Sha256::digest(secret.as_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

/// How people reach this server: its configured address, else the one the
/// request came to (through a proxy's forwarded headers when there is one).
pub fn base_url(app: &App, headers: &HeaderMap) -> String {
    if let Some(url) = &app.public_url {
        return url.trim_end_matches('/').to_owned();
    }
    let get = |name: &str| headers.get(name).and_then(|v| v.to_str().ok());
    let host = get("x-forwarded-host").or(get("host")).unwrap_or("localhost");
    let scheme = get("x-forwarded-proto").unwrap_or("http");
    format!("{scheme}://{host}")
}

fn access_ok(access: &str) -> ApiResult<()> {
    if access == "unattended" || access == "ask" {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::BAD_REQUEST, "Access is unattended or ask."))
    }
}

#[derive(Deserialize)]
pub struct NewLink {
    group: String,
    access: String,
}

/// A new install link, for the person asking.
pub async fn new_link(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(l): Json<NewLink>,
) -> ApiResult<Json<Value>> {
    access_ok(&l.access)?;
    let group = if l.group.trim().is_empty() { "Home" } else { l.group.trim() };
    let token = link_token();
    let expires = now() + LINK_HOURS * 3600;
    {
        let db = app.db.lock().unwrap();
        db.execute(
            "INSERT INTO join_links (token, owner_id, grp, access, expires) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![token, user.id, group, l.access, expires],
        )?;
        activity::record(&db, Actor::User(&user), "install_link_made", None, json!({ "group": group }), &ip);
    }
    let base = base_url(&app, &headers);
    Ok(Json(json!({
        "token": token,
        "url": format!("{base}/join/{token}"),
        "command": format!("curl -fsSL {base}/join/{token}/install.sh | sh"),
        "expires": expires,
    })))
}

/// Whether a link has been used yet, and by which computer: the Add a
/// Device dialog watches this.
pub async fn link_status(
    State(app): State<Arc<App>>,
    user: User,
    Path(token): Path<String>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let found: Option<(i64, Option<i64>)> = db
        .query_row(
            "SELECT owner_id, device_id FROM join_links WHERE token = ?1",
            params![token],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()?;
    let Some((_, device)) = found.filter(|(owner, _)| *owner == user.id || user.admin()) else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "No such link."));
    };
    let device: Option<String> = match device {
        Some(id) => db
            .query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))
            .optional()?,
        None => None,
    };
    Ok(Json(json!({ "joined": device })))
}

/// What the install page shows about its link (anyone with the link).
pub async fn link_info(State(app): State<Arc<App>>, Path(token): Path<String>) -> ApiResult<Json<Value>> {
    let found: Option<(String, i64, Option<i64>)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name, l.expires, l.device_id FROM join_links l JOIN users u ON u.id = l.owner_id
             WHERE l.token = ?1",
            params![token],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?;
    if let Some((inviter, expires, device)) = found {
        return Ok(Json(json!({
            "inviter": inviter,
            "expires": expires,
            "usable": device.is_none() && expires > now(),
            "used": device.is_some(),
            "many": false,
        })));
    }
    // A deploy key: for any number of computers, or up to its limit.
    let key: Option<(String, Option<i64>, Option<i64>, i64, Option<i64>)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name, k.expires, k.max_uses, k.uses, k.revoked FROM deploy_keys k
             JOIN users u ON u.id = k.owner_id WHERE k.token = ?1",
            params![token.trim().to_uppercase()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .optional()?;
    let Some((inviter, expires, max_uses, uses, revoked)) = key else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
    };
    Ok(Json(json!({
        "inviter": inviter,
        "expires": expires,
        "usable": revoked.is_none() && expires.is_none_or(|t| t > now()) && max_uses.is_none_or(|m| uses < m),
        "used": false,
        "many": true,
        "left": max_uses.map(|m| (m - uses).max(0)),
    })))
}

#[derive(Deserialize)]
pub struct Enroll {
    token: String,
    fingerprint: String,
    name: String,
    #[serde(default)]
    about: Value,
}

/// An agent joining with a link: the computer is added, and gets the
/// secret it signs in with from now on.
pub async fn enroll(State(app): State<Arc<App>>, ip: ClientIp, Json(e): Json<Enroll>) -> ApiResult<Json<Value>> {
    let secret = token(32);
    let name = e.name.trim().chars().take(80).collect::<String>();
    if name.is_empty() || e.fingerprint.len() < 32 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name and a fingerprint, please."));
    }
    let db = app.db.lock().unwrap();
    let tx = db.unchecked_transaction()?;
    let link: Option<(i64, String, String, i64, Option<i64>)> = tx
        .query_row(
            "SELECT owner_id, grp, access, expires, device_id FROM join_links WHERE token = ?1",
            params![e.token.trim().to_uppercase()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .optional()?;
    // Or a deploy key (deploy.rs), by its name.
    let (owner, group, access, key) = match link {
        Some((owner, group, access, expires, used)) => {
            if used.is_some() {
                return Err(ApiError::new(StatusCode::GONE, "This link has added a computer already. Make a new one."));
            }
            if expires <= now() {
                return Err(ApiError::new(StatusCode::GONE, "This link has run out. Make a new one."));
            }
            (owner, group, access, None)
        }
        None => {
            let key: Option<(i64, String, String, String, Option<i64>, Option<i64>, i64, Option<i64>)> = tx
                .query_row(
                    "SELECT owner_id, grp, access, name, expires, max_uses, uses, revoked FROM deploy_keys
                     WHERE token = ?1",
                    params![e.token.trim().to_uppercase()],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?, r.get(7)?)),
                )
                .optional()?;
            let Some((owner, group, access, key_name, expires, max_uses, uses, revoked)) = key else {
                return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
            };
            if revoked.is_some() {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has been turned off."));
            }
            if expires.is_some_and(|t| t <= now()) {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has run out."));
            }
            if max_uses.is_some_and(|m| uses >= m) {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has added all the computers it may."));
            }
            (owner, group, access, Some(key_name))
        }
    };
    let t = now();
    // A computer joining again (reinstalled, say) is the same computer: its
    // entry is updated rather than a second one added, and the secret it
    // had stops working. Only within one person's devices: a link can't
    // take over someone else's.
    let again: Option<i64> = tx
        .query_row(
            "SELECT id FROM devices WHERE fingerprint = ?1 AND owner_id = ?2",
            params![e.fingerprint, owner],
            |r| r.get(0),
        )
        .optional()?;
    let id = match again {
        Some(id) => {
            tx.execute(
                "UPDATE devices SET name = ?1, grp = ?2, access = ?3, secret = ?4, about = ?5, last_seen = ?6
                 WHERE id = ?7",
                params![name, group, access, secret_hash(&secret), e.about.to_string(), t, id],
            )?;
            id
        }
        None => {
            tx.execute(
                "INSERT INTO devices (name, owner_id, grp, access, fingerprint, secret, about, created, last_seen)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8)",
                params![name, owner, group, access, e.fingerprint, secret_hash(&secret), e.about.to_string(), t],
            )?;
            tx.last_insert_rowid()
        }
    };
    if key.is_some() {
        tx.execute(
            "UPDATE deploy_keys SET uses = uses + 1 WHERE token = ?1",
            params![e.token.trim().to_uppercase()],
        )?;
    } else {
        tx.execute(
            "UPDATE join_links SET device_id = ?1 WHERE token = ?2",
            params![id, e.token.trim().to_uppercase()],
        )?;
    }
    // In the log as the one who made the link: it's theirs, joined.
    let owner_name: String = tx.query_row("SELECT name FROM users WHERE id = ?1", params![owner], |r| r.get(0))?;
    activity::record(
        &tx,
        Actor::Named(owner, &owner_name),
        if again.is_some() { "device_rejoined" } else { "device_added" },
        Some((id, &name)),
        json!({ "system": e.about.get("name"), "group": group, "key": key }),
        &ip,
    );
    tx.commit()?;
    eprintln!("device {}: {name} (#{id})", if again.is_some() { "joined again" } else { "joined" });
    Ok(Json(json!({ "device": id, "secret": secret })))
}

/// A computer as the Devices page lists it.
#[derive(Serialize)]
struct Listed {
    id: i64,
    name: String,
    owner: String,
    owner_id: i64,
    group: String,
    access: String,
    about: Value,
    /// Its certificate's, which the app checks the computer answering by.
    fingerprint: String,
    /// Yours, or shared with you by its owner.
    mine: bool,
    /// Yours to share, change and remove (the owner's, or an admin's).
    manage: bool,
    /// How many people it's shared with.
    shared_with: i64,
    online: bool,
    viewer: Option<String>,
    last_seen: i64,
}

/// Who may reach device `d`, in SQL: an admin, its owner, or someone
/// it's shared with. `?1` is whether they're an admin, `?2` who they are.
pub const REACHABLE: &str = "(?1 OR d.owner_id = ?2 OR EXISTS
    (SELECT 1 FROM device_shares s WHERE s.device_id = d.id AND s.user_id = ?2))";

/// The computers this person may see: an admin all of them, a member
/// their own and the ones shared with them.
pub async fn list(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let mut stmt = db.prepare(&format!(
        "SELECT d.id, d.name, u.name, d.grp, d.access, d.about, d.last_seen, d.fingerprint, d.owner_id,
            (SELECT COUNT(*) FROM device_shares s WHERE s.device_id = d.id)
         FROM devices d JOIN users u ON u.id = d.owner_id WHERE {REACHABLE} ORDER BY d.name COLLATE NOCASE"
    ))?;
    let agents = app.agents.lock().unwrap();
    let devices = stmt
        .query_map(params![user.admin(), user.id], |r| {
            let id: i64 = r.get(0)?;
            let live = agents.get(&id);
            Ok(Listed {
                id,
                name: r.get(1)?,
                owner: r.get(2)?,
                group: r.get(3)?,
                access: r.get(4)?,
                about: serde_json::from_str(&r.get::<_, String>(5)?).unwrap_or(Value::Null),
                fingerprint: r.get(7)?,
                owner_id: r.get(8)?,
                mine: r.get::<_, i64>(8)? == user.id,
                manage: user.admin() || r.get::<_, i64>(8)? == user.id,
                shared_with: r.get(9)?,
                online: live.is_some(),
                viewer: live.and_then(|a| a.viewer.clone()),
                last_seen: if live.is_some() { now() } else { r.get(6)? },
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Json(json!({ "devices": devices })))
}

/// Removes a computer: it's gone from the list, and its agent, signed out,
/// stops connecting (a 401 tells it so). Its install link goes with it,
/// rather than working again.
pub async fn remove(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    {
        let db = app.db.lock().unwrap();
        let tx = db.unchecked_transaction()?;
        let name: Option<String> = tx
            .query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))
            .optional()?;
        tx.execute("DELETE FROM join_links WHERE device_id = ?1", params![id])?;
        let removed = tx.execute(
            "DELETE FROM devices WHERE id = ?1 AND (?2 OR owner_id = ?3)",
            params![id, user.admin(), user.id],
        )?;
        if removed == 0 {
            return Err(ApiError::new(StatusCode::NOT_FOUND, "No such computer."));
        }
        activity::record(
            &tx,
            Actor::User(&user),
            "device_removed",
            Some((id, name.as_deref().unwrap_or(""))),
            json!({}),
            &ip,
        );
        tx.commit()?;
    }
    // Its connection ends with the sender it's read from.
    app.agents.lock().unwrap().remove(&id);
    eprintln!("device #{id} removed by {}", user.username);
    Ok(Json(json!({ "ok": true })))
}

/// Whether [user] may manage device [id] (share, remove): its owner or an
/// admin. Not found otherwise, as for a computer they can't see.
fn manageable(db: &rusqlite::Connection, user: &User, id: i64) -> ApiResult<i64> {
    db.query_row(
        "SELECT owner_id FROM devices WHERE id = ?1 AND (?2 OR owner_id = ?3)",
        params![id, user.admin(), user.id],
        |r| r.get(0),
    )
    .optional()?
    .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "No such computer."))
}

/// Who a computer is shared with.
pub async fn shares(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    manageable(&db, &user, id)?;
    let people = db
        .prepare("SELECT user_id FROM device_shares WHERE device_id = ?1")?
        .query_map(params![id], |r| r.get::<_, i64>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Json(json!({ "people": people })))
}

#[derive(Deserialize)]
pub struct Shares {
    people: Vec<i64>,
}

/// A computer shared with exactly these people (its owner has it anyway).
pub async fn set_shares(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(sh): Json<Shares>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let owner = manageable(&db, &user, id)?;
    let tx = db.unchecked_transaction()?;
    tx.execute("DELETE FROM device_shares WHERE device_id = ?1", params![id])?;
    for person in sh.people.iter().filter(|p| **p != owner) {
        tx.execute(
            "INSERT OR IGNORE INTO device_shares (device_id, user_id)
             SELECT ?1, id FROM users WHERE id = ?2",
            params![id, person],
        )?;
    }
    let device: String = tx.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
    let with = tx
        .prepare(
            "SELECT u.name FROM device_shares s JOIN users u ON u.id = s.user_id
             WHERE s.device_id = ?1 ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map(params![id], |r| r.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    activity::record(&tx, Actor::User(&user), "device_shared", Some((id, &device)), json!({ "with": with }), &ip);
    tx.commit()?;
    Ok(Json(json!({ "ok": true })))
}

/// The one-line install: fetches the agent for this computer, joins it to
/// the server with the link, and runs it as the person's service.
pub async fn install_script(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    let base = base_url(&app, &headers);
    let script = format!(
        r#"#!/bin/sh
# Periscope Agent: download it, join {base}, and run it with your desktop.
set -eu
if [ "$(id -u)" = 0 ]; then
  echo "Run this as yourself, not as root: the agent shares your desktop." >&2
  exit 1
fi
arch=$(uname -m)
case "$arch" in
  x86_64|aarch64) ;;
  *) echo "Periscope Agent runs on x86_64 and aarch64 Linux; this computer is $arch." >&2; exit 1 ;;
esac
dir="${{XDG_CACHE_HOME:-$HOME/.cache}}/periscope-agent"
mkdir -p "$dir"
echo "Downloading Periscope Agent..."
curl -fsSL "{base}/downloads/periscope-agent-linux-$arch" -o "$dir/periscope-agent"
chmod +x "$dir/periscope-agent"
"$dir/periscope-agent" join "{base}/join/{token}"
"$dir/periscope-agent" install
"#
    );
    ([(header::CONTENT_TYPE, "text/x-shellscript; charset=utf-8")], script).into_response()
}

/// The agent's builds, from the folder they're kept in (PERISCOPE_AGENTS).
pub async fn download(State(app): State<Arc<App>>, Path(file): Path<String>) -> Response {
    let allowed = crate::deploy::ARCHES.iter().any(|a| crate::deploy::build_file(a) == file);
    let path = app.agents_dir.join(&file);
    match std::fs::read(&path).ok().filter(|_| allowed) {
        Some(bytes) => (
            [
                (header::CONTENT_TYPE, "application/octet-stream".to_owned()),
                (header::CONTENT_DISPOSITION, format!("attachment; filename=\"{file}\"")),
            ],
            bytes,
        )
            .into_response(),
        None => (StatusCode::NOT_FOUND, "This server doesn't have that download.").into_response(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn link_tokens_are_two_readable_fives() {
        let t = link_token();
        assert_eq!(t.len(), 11);
        assert_eq!(&t[5..6], "-");
        assert!(t.chars().all(|c| c == '-' || c.is_ascii_digit() || c.is_ascii_uppercase()));
        assert!(!t.contains(['I', 'L', 'O', 'U']));
        // A deploy key's: four fives.
        let k = readable_token(4);
        assert_eq!(k.len(), 23);
        assert_eq!(k.matches('-').count(), 3);
    }
}
