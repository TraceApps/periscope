//! Share links: a time-limited link to watch one computer, for someone who
//! has no account. Whoever manages the computer makes it (a few minutes to a
//! few days, optionally a number of uses); anyone with the link gets a
//! watch-only viewer (no pointer, keyboard, files or clipboard), asked at the
//! computer first unless the link says otherwise. A link works until it runs
//! out or is turned off; a session made through it ends with it.

use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Redirect, Response};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now, token};
use crate::devices::{base_url, manageable};

/// The longest a link may last.
const LONGEST: i64 = 7 * 86_400;

#[derive(Deserialize)]
pub struct NewLink {
    /// How long it works, in minutes.
    minutes: i64,
    /// How many times it may be opened (None: as often as it's used).
    #[serde(default)]
    uses: Option<i64>,
    /// Whether someone at the computer must allow each viewer (on unless
    /// turned off, which suits a computer nobody sits at).
    #[serde(default = "yes")]
    ask: bool,
}

fn yes() -> bool {
    true
}

/// Makes a link to watch device [id].
pub async fn make(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
    Path(id): Path<i64>,
    Json(n): Json<NewLink>,
) -> ApiResult<Json<Value>> {
    let secs = n.minutes.clamp(1, LONGEST / 60) * 60;
    let uses = n.uses.filter(|u| *u > 0).map(|u| u.min(1000));
    let token = token(18);
    let expires = now() + secs;
    {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
        db.execute(
            "INSERT INTO share_links (token, device_id, created_by, created, expires, uses_left, ask) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![token, id, user.id, now(), expires, uses, n.ask],
        )?;
        activity::record(&db, Actor::User(&user), "share_link_made", Some((id, &name)), json!({ "minutes": secs / 60, "uses": uses, "ask": n.ask }), &ip);
    }
    spawn_end(&app, id, &token, expires);
    Ok(Json(json!({ "token": token, "url": format!("{}/share/{token}", base_url(&app, &headers)), "expires": expires, "uses_left": uses, "ask": n.ask })))
}

/// The links that still work for device [id].
pub async fn list(State(app): State<Arc<App>>, user: User, headers: HeaderMap, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    manageable(&db, &user, id)?;
    let base = base_url(&app, &headers);
    let links = db
        .prepare(
            "SELECT l.token, l.expires, l.uses_left, l.ask, u.name FROM share_links l JOIN users u ON u.id = l.created_by
             WHERE l.device_id = ?1 AND l.expires > ?2 AND (l.uses_left IS NULL OR l.uses_left > 0) ORDER BY l.created DESC",
        )?
        .query_map(params![id, now()], |r| {
            let token: String = r.get(0)?;
            Ok(json!({ "token": token, "url": format!("{base}/share/{token}"), "expires": r.get::<_, i64>(1)?, "uses_left": r.get::<_, Option<i64>>(2)?, "ask": r.get::<_, bool>(3)?, "by": r.get::<_, String>(4)? }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Json(json!({ "links": links })))
}

/// Turns a link off, and ends a session made through it.
pub async fn revoke(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(token): Path<String>) -> ApiResult<Json<Value>> {
    let (id, name) = {
        let db = app.db.lock().unwrap();
        let id: i64 = db
            .query_row("SELECT device_id FROM share_links WHERE token = ?1", params![token], |r| r.get(0))
            .optional()?
            .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That link isn't there."))?;
        manageable(&db, &user, id)?;
        let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
        db.execute("DELETE FROM share_links WHERE token = ?1", params![token])?;
        activity::record(&db, Actor::User(&user), "share_link_revoked", Some((id, &name)), json!({}), &ip);
        (id, name)
    };
    end_sessions(&app, id, &token);
    let _ = name;
    Ok(Json(json!({ "ok": true })))
}

/// What a link's guest is called at the computer: "Guest (link 3fK2)", a
/// marker the link's sessions can be found by.
fn marker(token: &str) -> String {
    format!("link {}", &token[..token.len().min(4)])
}

/// Disconnects whoever is connected through [token]'s link.
fn end_sessions(app: &App, id: i64, token: &str) {
    let agents = app.agents.lock().unwrap();
    if let Some(live) = agents.get(&id)
        && live.viewer.as_deref().is_some_and(|v| v.contains(&marker(token)))
    {
        let _ = live.tx.send(json!({ "type": "disconnect" }).to_string());
    }
}

/// When a link runs out, a session made through it ends.
fn spawn_end(app: &Arc<App>, id: i64, token: &str, expires: i64) {
    let (app, token) = (app.clone(), token.to_owned());
    let wait = Duration::from_secs((expires - now()).max(0) as u64 + 1);
    tokio::spawn(async move {
        tokio::time::sleep(wait).await;
        end_sessions(&app, id, &token);
    });
}

/// Links that outlived a restart get their ending scheduled again.
pub fn resume(app: &Arc<App>) {
    let rows: Vec<(String, i64, i64)> = {
        let db = app.db.lock().unwrap();
        let Ok(mut stmt) = db.prepare("SELECT token, device_id, expires FROM share_links WHERE expires > ?1") else { return };
        let Ok(rows) = stmt.query_map(params![now()], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))) else { return };
        rows.flatten().collect()
    };
    for (token, id, expires) in rows {
        spawn_end(app, id, &token, expires);
    }
}

/// The link, if it still works: its device, that device's name, and whether
/// to ask at the computer.
fn usable(app: &App, token: &str) -> Option<(i64, String, bool)> {
    app.db
        .lock()
        .unwrap()
        .query_row(
            "SELECT l.device_id, d.name, l.ask FROM share_links l JOIN devices d ON d.id = l.device_id
             WHERE l.token = ?1 AND l.expires > ?2 AND (l.uses_left IS NULL OR l.uses_left > 0)",
            params![token, now()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .ok()
        .flatten()
}

/// The viewer page for a link: no sign-in, watch only, saying who shared it
/// and until when.
pub async fn page(State(app): State<Arc<App>>, ip: ClientIp, Path(token): Path<String>) -> Response {
    if app.limits.check(&ip, crate::guard::Guess::Code).is_err() {
        return Redirect::to("/").into_response();
    }
    let Some((_, name, _)) = usable(&app, &token) else {
        app.limits.failed(&ip, crate::guard::Guess::Code);
        // The viewer's own page, saying so, rather than bare text: the first
        // thing a guest ever sees.
        let mut gone = crate::connect::viewer_page(&app, "", "Periscope", String::new(), None,
            json!({ "gone": "This link has run out or been turned off. Ask whoever sent it for a new one." }));
        *gone.status_mut() = StatusCode::GONE;
        return gone;
    };
    let (by, expires) = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name, l.expires FROM share_links l JOIN users u ON u.id = l.created_by WHERE l.token = ?1",
            params![token],
            |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
        )
        .unwrap_or_default();
    crate::connect::viewer_page(&app, &format!("/api/share/{token}/connect"), &name, String::new(), None, json!({ "by": by, "expires": expires }))
}

/// A guest's offer through a link, for the server's own session with the
/// computer (bridge.rs): the answer, as [connect] gives it.
pub(crate) async fn bridged(app: &Arc<App>, headers: &HeaderMap, ip: &ClientIp, token: &str, offer: String, viewer: Option<String>) -> ApiResult<String> {
    let Some((id, name, ask)) = usable(app, token) else {
        app.limits.failed(ip, crate::guard::Guess::Code);
        return Err(ApiError::new(StatusCode::GONE, "This link has run out or been turned off."));
    };
    let by = crate::connect::label_with(viewer.as_deref(), &format!("Guest ({})", marker(token)));
    crate::connect::open_session(app, headers, ip, id, &name, Actor::Nobody, by, ask, 0, offer, || {
        let _ = app.db.lock().unwrap().execute(
            "UPDATE share_links SET uses_left = uses_left - 1 WHERE token = ?1 AND uses_left IS NOT NULL",
            params![token],
        );
    })
    .await
}

/// A guest's offer, through a link.
pub async fn connect(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    ip: ClientIp,
    Path(token): Path<String>,
    offer: String,
) -> ApiResult<Response> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let Some((id, name, ask)) = usable(&app, &token) else {
        app.limits.failed(&ip, crate::guard::Guess::Code);
        return Err(ApiError::new(StatusCode::GONE, "This link has run out or been turned off."));
    };
    let by = crate::connect::viewer_label(&headers, &format!("Guest ({})", marker(&token)));
    crate::connect::open_session(&app, &headers, &ip, id, &name, Actor::Nobody, by, ask, 0, offer, || {
        // Opened: one use of it.
        let _ = app.db.lock().unwrap().execute(
            "UPDATE share_links SET uses_left = uses_left - 1 WHERE token = ?1 AND uses_left IS NOT NULL",
            params![token],
        );
    })
    .await
    .map(crate::connect::sdp_response)
}
