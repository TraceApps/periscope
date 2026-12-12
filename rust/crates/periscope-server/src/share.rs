//! Share links: a time-limited link to watch one computer, for someone who
//! has no account. Whoever manages the computer makes it (a few minutes to a
//! few days, optionally a number of uses); anyone with the link gets a
//! watch-only viewer (no pointer, keyboard, files or clipboard), asked at the
//! computer first unless the link says otherwise. A link works until it runs
//! out or is turned off; a session made through it ends with it.

use std::collections::HashMap;
use std::sync::{Arc, LazyLock, Mutex};
use std::time::{Duration, Instant};

use axum::Json;
use axum::extract::{Path, Query, State};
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
        // Not for a help session: the person being helped agreed to one
        // helper, not to a link anyone could open.
        let temporary: bool = db.query_row("SELECT temporary FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
        if temporary {
            return Err(ApiError::new(StatusCode::CONFLICT, "A help session can't be shared by a link."));
        }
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

/// The links for device [id] whose time hasn't run out. One with no opens
/// left stays listed until then: its guest may still be connected (the
/// session lasts as long as the link's time), and Turn Off is how the owner
/// ends that. "in_use" says someone is connected through it right now.
pub async fn list(State(app): State<Arc<App>>, user: User, headers: HeaderMap, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let base = base_url(&app, &headers);
    let mut links = {
    let db = app.db.lock().unwrap();
    manageable(&db, &user, id)?;
    db
        .prepare(
            "SELECT l.token, l.expires, l.uses_left, l.ask, u.name FROM share_links l JOIN users u ON u.id = l.created_by
             WHERE l.device_id = ?1 AND l.expires > ?2 ORDER BY l.created DESC",
        )?
        .query_map(params![id, now()], |r| {
            let token: String = r.get(0)?;
            Ok(json!({ "token": token, "url": format!("{base}/share/{token}"), "expires": r.get::<_, i64>(1)?, "uses_left": r.get::<_, Option<i64>>(2)?, "ask": r.get::<_, bool>(3)?, "by": r.get::<_, String>(4)? }))
        })?
        .collect::<Result<Vec<_>, _>>()?
    };
    let on: Vec<String> = app.agents.lock().unwrap().get(&id).map(|live| live.everyone().into_iter().map(str::to_owned).collect()).unwrap_or_default();
    for link in &mut links {
        let token = link["token"].as_str().unwrap_or_default().to_owned();
        link["in_use"] = json!(on.iter().any(|v| through(v, &token)));
    }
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

/// Whether [viewer] (as the agent names who's connected) came through
/// [token]'s link: the server lets a link's guest in as "Guest (link 3fK2)",
/// with their browser after it. A signed-in person's name comes first in
/// theirs, so naming a link in what their browser calls itself doesn't count.
fn through(viewer: &str, token: &str) -> bool {
    viewer.starts_with(&format!("Guest ({})", marker(token)))
}

/// Disconnects whoever is connected through [token]'s link.
pub(crate) fn end_sessions(app: &App, id: i64, token: &str) {
    let agents = app.agents.lock().unwrap();
    if let Some(live) = agents.get(&id) {
        for who in live.everyone().into_iter().filter(|v| through(v, token)) {
            live.end_for(who);
        }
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

/// Visits (a page load of the link: its token and the visit's own key) that
/// have used a use of it, lately: the page's direct connection and its
/// fallback through the server (bridge.rs) are one use, not two.
static VISITS: LazyLock<Mutex<HashMap<(String, String), Instant>>> = LazyLock::new(|| Mutex::new(HashMap::new()));

/// How long a visit's use covers its fallback.
const VISIT_LASTS: Duration = Duration::from_secs(600);

/// The visit's key, as the page sends it with its offers.
#[derive(Deserialize, Default)]
pub struct Visit {
    #[serde(default)]
    pub visit: String,
}

/// Whether [visit] of [token] used a use of it lately.
fn visited(token: &str, visit: &str) -> bool {
    let mut visits = VISITS.lock().unwrap();
    visits.retain(|_, at| at.elapsed() < VISIT_LASTS);
    !visit.is_empty() && visits.contains_key(&(token.to_owned(), visit.to_owned()))
}

/// One use of the link, once a visit's session opened: none more for the
/// same visit's second try.
fn use_once(app: &App, token: &str, visit: &str) {
    spend(&app.db.lock().unwrap(), token, visit);
}

fn spend(db: &rusqlite::Connection, token: &str, visit: &str) {
    if visited(token, visit) {
        return;
    }
    if !visit.is_empty() {
        VISITS.lock().unwrap().insert((token.to_owned(), visit.to_owned()), Instant::now());
    }
    let _ = db.execute(
        "UPDATE share_links SET uses_left = uses_left - 1 WHERE token = ?1 AND uses_left IS NOT NULL",
        params![token],
    );
}

/// The link, if it still works: its device, that device's name, and whether
/// to ask at the computer.
fn usable(app: &App, token: &str) -> Option<(i64, String, bool)> {
    usable_in(&app.db.lock().unwrap(), token, true)
}

/// As [usable] for [visit], which may try again on the use it took.
/// A link that doesn't work counted against whoever tried it, as a wrong
/// guess: unless it's one this server made that has since run out or been
/// used up, which is no guess (someone coming back to a link they were
/// given shouldn't be locked out of the next one).
fn wrong_guess(app: &App, ip: &ClientIp, token: &str) {
    let made: bool = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT 1 FROM share_links WHERE token = ?1", params![token], |_| Ok(true))
        .unwrap_or(false);
    if !made {
        app.limits.failed(ip, crate::guard::Guess::Code);
    }
}

fn usable_for(app: &App, token: &str, visit: &str) -> Option<(i64, String, bool)> {
    usable_for_in(&app.db.lock().unwrap(), token, visit)
}

fn usable_for_in(db: &rusqlite::Connection, token: &str, visit: &str) -> Option<(i64, String, bool)> {
    usable_in(db, token, true).or_else(|| if visited(token, visit) { usable_in(db, token, false) } else { None })
}

fn usable_in(db: &rusqlite::Connection, token: &str, uses: bool) -> Option<(i64, String, bool)> {
    let sql = if uses {
        "SELECT l.device_id, d.name, l.ask FROM share_links l JOIN devices d ON d.id = l.device_id
         WHERE l.token = ?1 AND l.expires > ?2 AND (l.uses_left IS NULL OR l.uses_left > 0)"
    } else {
        "SELECT l.device_id, d.name, l.ask FROM share_links l JOIN devices d ON d.id = l.device_id
         WHERE l.token = ?1 AND l.expires > ?2"
    };
    db.query_row(sql, params![token, now()], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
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
        wrong_guess(&app, &ip, &token);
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
    // This visit's own key, sent with its offers (see VISITS).
    let visit = token_of_visit();
    crate::connect::viewer_page(&app, &format!("/api/share/{token}/connect?visit={visit}"), &name, String::new(), None, json!({ "by": by, "expires": expires }))
}

/// A guest's offer through a link, for the server's own session with the
/// computer (bridge.rs): the answer, as [connect] gives it.
#[allow(clippy::too_many_arguments)]
pub(crate) async fn bridged(app: &Arc<App>, headers: &HeaderMap, ip: &ClientIp, token: &str, visit: &str, offer: String, viewer: Option<String>) -> ApiResult<String> {
    let Some((id, name, ask)) = usable_for(app, token, visit) else {
        wrong_guess(app, ip, token);
        return Err(ApiError::new(StatusCode::GONE, "This link has run out or been turned off."));
    };
    let by = crate::connect::label_with(viewer.as_deref(), &format!("Guest ({})", marker(token)));
    crate::connect::open_session(app, headers, ip, id, &name, Actor::Nobody, by, ask, false, 0, offer, || use_once(app, token, visit)).await
}

/// A guest's offer, through a link.
pub async fn connect(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    ip: ClientIp,
    Path(token): Path<String>,
    Query(visit): Query<Visit>,
    offer: String,
) -> ApiResult<Response> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let Some((id, name, ask)) = usable_for(&app, &token, &visit.visit) else {
        wrong_guess(&app, &ip, &token);
        return Err(ApiError::new(StatusCode::GONE, "This link has run out or been turned off."));
    };
    let by = crate::connect::viewer_label(&headers, &format!("Guest ({})", marker(&token)));
    // Opened: one use of it (one for the visit, whichever way it came).
    crate::connect::open_session(&app, &headers, &ip, id, &name, Actor::Nobody, by, ask, false, 0, offer, || use_once(&app, &token, &visit.visit))
        .await
        .map(crate::connect::sdp_response)
}

/// A visit's key: random, so no one can borrow another visit's use.
fn token_of_visit() -> String {
    token(16)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_visits_direct_try_and_its_fallback_are_one_use() {
        let dir = std::env::temp_dir().join(format!("periscope-share-visits-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'jo', 'jo', 'x', 'admin', 0)", []).unwrap();
        db.execute(
            "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'pc', 1, 'g', 'ask', 'f', 's', 0, 0)",
            [],
        )
        .unwrap();
        db.execute(
            "INSERT INTO share_links (token, device_id, created_by, created, expires, uses_left, ask) VALUES ('T', 7, 1, 0, ?1, 1, 1)",
            params![now() + 3600],
        )
        .unwrap();
        let uses = |db: &rusqlite::Connection| -> i64 { db.query_row("SELECT uses_left FROM share_links", [], |r| r.get(0)).unwrap() };

        // The page's direct connection opens: its one use.
        assert!(usable_for_in(&db, "T", "visit-a").is_some());
        spend(&db, "T", "visit-a");
        assert_eq!(uses(&db), 0);
        // Its fallback through the server is the same visit: still let in,
        // and nothing more is taken.
        assert_eq!(usable_for_in(&db, "T", "visit-a"), Some((7, "pc".to_owned(), true)));
        spend(&db, "T", "visit-a");
        assert_eq!(uses(&db), 0);
        // Anyone else (another page load, or no visit at all) finds it used.
        assert_eq!(usable_for_in(&db, "T", "visit-b"), None);
        assert_eq!(usable_for_in(&db, "T", ""), None);
        assert_eq!(usable_in(&db, "T", true), None);
        // Run out by time, not even the visit gets in.
        db.execute("UPDATE share_links SET expires = 1", []).unwrap();
        assert_eq!(usable_for_in(&db, "T", "visit-a"), None);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn the_bridge_keeps_the_offers_visit() {
        assert_eq!(crate::connect::bridge_url("/api/share/T/connect?visit=ab"), Some("/api/share/T/bridge?visit=ab".to_owned()));
        assert_eq!(crate::connect::bridge_url("/api/devices/3/connect"), Some("/api/devices/3/bridge".to_owned()));
        assert_eq!(crate::connect::bridge_url("/elsewhere"), None);
    }
}
