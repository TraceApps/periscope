//! Signed-In Devices (Account): each sign-in a person has, with what the
//! server knows of it, and ending one or all the others. A session ended
//! here is gone at once: its device is signed out at its next request.
//!
//! What's known is what the sign-in itself said: the browser or app and the
//! system from its User-Agent (the Periscope app names itself there), the
//! address it was last used from, and when it was made and last used.

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode, header};
use rusqlite::{OptionalExtension, params};
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, cookie_token, now, stored};

/// What a new session is kept with: where it was made from.
#[derive(Debug, Default, PartialEq)]
pub(crate) struct From {
    pub address: Option<String>,
    /// "Firefox", or "Periscope" for the app.
    pub client: Option<String>,
    /// "Linux", "Android"...
    pub system: Option<String>,
    /// Made by the Periscope app, not a browser.
    pub app: bool,
}

impl From {
    pub(crate) fn of(headers: &HeaderMap, ip: &ClientIp) -> Self {
        let (client, system, app) = device(headers.get(header::USER_AGENT).and_then(|v| v.to_str().ok()).unwrap_or(""));
        Self { address: ip.0.clone(), client, system, app }
    }
}

/// The browser or app, the system, and whether it's the Periscope app, as a
/// User-Agent says them. The app sends "Periscope (Linux)"; browsers
/// are told apart as the viewer does ([browserName] in viewer.html): Edge
/// and Opera say Chrome too, and Chrome says Safari, so the order matters.
pub(crate) fn device(agent: &str) -> (Option<String>, Option<String>, bool) {
    let own = |s: &str| Some(s.to_owned());
    // The app: "Periscope (Linux)" (a version after a slash is allowed for).
    if let Some(rest) = agent.strip_prefix("Periscope")
        && rest.chars().next().is_none_or(|c| c == ' ' || c == '/')
    {
        let system = rest
            .split_once('(')
            .and_then(|(_, s)| s.split_once(')'))
            .map(|(s, _)| s.trim().chars().filter(|c| c.is_ascii_alphanumeric() || *c == ' ').take(20).collect::<String>())
            .filter(|s| !s.is_empty());
        return (own("Periscope"), system, true);
    }
    let has = |s: &str| agent.contains(s);
    let client = if has("Edg/") || has("EdgA/") || has("EdgiOS/") {
        own("Edge")
    } else if has("OPR/") {
        own("Opera")
    } else if has("Firefox/") || has("FxiOS/") {
        own("Firefox")
    } else if has("Chrome/") || has("CriOS/") {
        own("Chrome")
    } else if has("Safari/") {
        own("Safari")
    } else {
        None
    };
    let system = if has("Android") {
        own("Android")
    } else if has("iPhone") || has("iPad") {
        own("iOS")
    } else if has("Windows") {
        own("Windows")
    } else if has("Mac OS") {
        own("macOS")
    } else if has("CrOS") {
        own("ChromeOS")
    } else if has("Linux") {
        own("Linux")
    } else {
        None
    };
    (client, system, false)
}

/// A session's handle in the list: the start of its token's hash, which
/// signs nobody in (the token itself is never kept).
fn handle(hash: &str) -> &str {
    &hash[..hash.len().min(16)]
}

/// A session made in a browser on the app's behalf (single sign-on goes
/// through the system browser) is the app's from here on: what the app says
/// of itself replaces what the browser said.
pub(crate) fn taken_by(app: &App, token: &str, from: &From) {
    let _ = app.db.lock().unwrap().execute(
        "UPDATE sessions SET client = ?2, system = ?3, app = ?4, address = COALESCE(?5, address) WHERE token = ?1",
        params![stored(token), from.client, from.system, from.app, from.address],
    );
}

/// The stored hash of the sign-in a request carries ("" with none).
pub(crate) fn hash_of(headers: &HeaderMap) -> String {
    cookie_token(headers).map(|t| stored(&t)).unwrap_or_default()
}

/// The stored hashes of [user]'s sign-ins but [except] (one's own, or "").
pub(crate) fn hashes_of(db: &rusqlite::Connection, user: i64, except: &str) -> rusqlite::Result<Vec<String>> {
    db.prepare("SELECT token FROM sessions WHERE user_id = ?1 AND token != ?2")?
        .query_map(params![user, except], |r| r.get(0))?
        .collect()
}

/// Sign-ins just ended (signed out, ended from Signed-In Devices, every
/// other one at a password change or reset, a person removed): what they
/// have open ends with them, not at its next request, which a web
/// terminal, remote desktop or bridged session never makes. Each such
/// socket waits on [until_gone]; a computer someone is connected to
/// straight from that sign-in is told to disconnect them.
pub(crate) fn gone(app: &App, hashes: &[String]) {
    for h in hashes.iter().filter(|h| !h.is_empty()) {
        let _ = app.signed_out.send(h.clone());
    }
    crate::agents::end_sessions_signed_in_as(app, hashes);
}

/// What a socket says to its page as it closes for [until_gone].
pub(crate) const GONE: &str = "You were signed out, so the session ended.";

/// Waits until the sign-in [hash] is ended ([gone]), or returns at once if
/// it's gone already. None (a share link's guest, signed in as nobody):
/// never.
pub(crate) async fn until_gone(app: Arc<App>, hash: Option<String>) {
    let Some(hash) = hash else { return std::future::pending().await };
    // Listening first, then looking: nothing ended in between is missed.
    let mut ended = app.signed_out.subscribe();
    let here = |app: &App| {
        app.db
            .lock()
            .unwrap()
            .query_row("SELECT 1 FROM sessions WHERE token = ?1 AND expires > ?2", params![hash, now()], |_| Ok(()))
            .optional()
            .ok()
            .flatten()
            .is_some()
    };
    if !here(&app) {
        return;
    }
    loop {
        match ended.recv().await {
            Ok(h) if h == hash => return,
            Ok(_) => {}
            // Too many at once to hear each: the database says.
            Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                if !here(&app) {
                    return;
                }
            }
            Err(tokio::sync::broadcast::error::RecvError::Closed) => return std::future::pending().await,
        }
    }
}

/// Your sign-ins, the one asking first, then the latest used.
pub async fn list(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    let here = cookie_token(&headers).map(|t| stored(&t)).unwrap_or_default();
    let db = app.db.lock().unwrap();
    // The ones that ran out are no use to anyone.
    db.execute("DELETE FROM sessions WHERE user_id = ?1 AND expires <= ?2", params![user.id, now()])?;
    let mut sessions = db
        .prepare(
            "SELECT token, created, used, address, client, system, app FROM sessions
             WHERE user_id = ?1 ORDER BY used DESC, created DESC",
        )?
        .query_map(params![user.id], |r| {
            let hash: String = r.get(0)?;
            Ok(json!({
                "id": handle(&hash),
                "current": hash == here,
                "created": r.get::<_, Option<i64>>(1)?,
                "used": r.get::<_, Option<i64>>(2)?,
                "address": r.get::<_, Option<String>>(3)?,
                "client": r.get::<_, Option<String>>(4)?,
                "system": r.get::<_, Option<String>>(5)?,
                "app": r.get::<_, bool>(6)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    sessions.sort_by_key(|s| s["current"] != true);
    Ok(Json(json!({ "sessions": sessions })))
}

/// One of your sign-ins, ended: that device is signed out the next time it
/// asks for anything.
pub async fn end(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<String>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    // Only among their own, whatever the handle says.
    let found: Option<(String, Option<String>, Option<String>, Option<String>)> = db
        .query_row(
            "SELECT token, client, system, address FROM sessions WHERE user_id = ?1 AND substr(token, 1, 16) = ?2",
            params![user.id, id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .optional()?;
    let Some((hash, client, system, address)) = found else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That device is signed out already."));
    };
    db.execute("DELETE FROM sessions WHERE token = ?1", params![hash])?;
    activity::record(
        &db,
        Actor::User(&user),
        "device_signed_out",
        None,
        json!({ "client": client, "system": system, "address": address }),
        &ip,
    );
    drop(db);
    gone(&app, &[hash]);
    Ok(Json(json!({ "ok": true })))
}

/// Every sign-in of yours but the one asking, ended.
pub async fn end_others(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
) -> ApiResult<Json<Value>> {
    let here = hash_of(&headers);
    let db = app.db.lock().unwrap();
    let hashes = hashes_of(&db, user.id, &here)?;
    let ended = db.execute("DELETE FROM sessions WHERE user_id = ?1 AND token != ?2", params![user.id, here])?;
    if ended > 0 {
        activity::record(&db, Actor::User(&user), "devices_signed_out", None, json!({ "count": ended }), &ip);
    }
    drop(db);
    gone(&app, &hashes);
    Ok(Json(json!({ "ended": ended })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_user_agent_says_the_browser_or_app_and_the_system() {
        let d = |a: &str| {
            let (c, s, app) = device(a);
            (c.unwrap_or_default(), s.unwrap_or_default(), app)
        };
        assert_eq!(d("Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"), ("Firefox".into(), "Linux".into(), false));
        assert_eq!(d("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 Edg/140.0.0.0"), ("Edge".into(), "Windows".into(), false));
        assert_eq!(d("Mozilla/5.0 (Linux; Android 16; Pixel 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36"), ("Chrome".into(), "Android".into(), false));
        assert_eq!(d("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"), ("Safari".into(), "macOS".into(), false));
        assert_eq!(d("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"), ("Safari".into(), "iOS".into(), false));
        // The app names itself and its system.
        assert_eq!(d("Periscope (Android)"), ("Periscope".into(), "Android".into(), true));
        assert_eq!(d("Periscope/1.0.0 (Linux)"), ("Periscope".into(), "Linux".into(), true));
        assert_eq!(d("Periscope"), ("Periscope".into(), String::new(), true));
        assert_eq!(d("PeriscopeLookalike (Linux)"), (String::new(), "Linux".into(), false));
        // Nothing known: nothing made up.
        assert_eq!(d("curl/8.5.0"), (String::new(), String::new(), false));
        assert_eq!(d(""), (String::new(), String::new(), false));
    }

    #[test]
    fn sessions_from_before_gain_the_columns_empty() {
        let dir = std::env::temp_dir().join(format!("periscope-signed-in-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0)", []).unwrap();
        // As a session from before the columns: only what there always was.
        db.execute("INSERT INTO sessions (token, user_id, expires) VALUES ('abc', 1, 99)", []).unwrap();
        let (created, client, app): (Option<i64>, Option<String>, bool) =
            db.query_row("SELECT created, client, app FROM sessions WHERE token = 'abc'", [], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))).unwrap();
        assert_eq!((created, client, app), (None, None, false));
        assert_eq!(handle("0123456789abcdef0123"), "0123456789abcdef");
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    fn user(id: i64) -> User {
        User { id, name: format!("P{id}"), username: format!("p{id}"), role: "member".into(), two_step: false }
    }

    fn with_session(token: &str) -> HeaderMap {
        let mut h = HeaderMap::new();
        h.insert(header::AUTHORIZATION, format!("Bearer {token}").parse().unwrap());
        h
    }

    fn sessions(app: &App) -> Vec<String> {
        app.db.lock().unwrap().prepare("SELECT token FROM sessions ORDER BY token").unwrap().query_map([], |r| r.get(0)).unwrap().collect::<Result<_, _>>().unwrap()
    }

    #[tokio::test]
    async fn ending_a_device_ends_only_your_own_and_what_it_has_open() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-signed-in-end-{}", std::process::id())));
        let (a1, a2, b1) = (stored("alex-one"), stored("alex-two"), stored("sam-one"));
        {
            let db = app.db.lock().unwrap();
            db.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0);",
            ).unwrap();
            for (t, u) in [(&a1, 1), (&a2, 1), (&b1, 2)] {
                db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, ?2, 9999999999, 0)", params![t, u]).unwrap();
            }
        }
        // Alex's web terminal open in his second sign-in, Sam's in his.
        let alex_two = tokio::spawn(until_gone(app.clone(), Some(a2.clone())));
        let sam = tokio::spawn(until_gone(app.clone(), Some(b1.clone())));
        tokio::task::yield_now().await;
        // Sam's handle, asked by Alex: not his to end.
        let r = end(State(app.clone()), user(1), ClientIp::default(), Path(handle(&b1).to_owned())).await;
        assert_eq!(r.err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        assert_eq!(sessions(&app).len(), 3);
        // His own second one: gone, and what it had open closes at once.
        let _ = end(State(app.clone()), user(1), ClientIp::default(), Path(handle(&a2).to_owned())).await.unwrap();
        tokio::time::timeout(std::time::Duration::from_secs(2), alex_two).await.expect("the terminal closes").unwrap();
        let mut left = vec![a1.clone(), b1.clone()];
        left.sort();
        assert_eq!(sessions(&app), left);
        assert!(!sam.is_finished(), "someone else's stays open");
        // Already ended: nothing waits.
        tokio::time::timeout(std::time::Duration::from_secs(1), until_gone(app.clone(), Some(a2.clone()))).await.expect("ended already");
        // A share link's guest has no sign-in to end.
        assert!(tokio::time::timeout(std::time::Duration::from_millis(100), until_gone(app.clone(), None)).await.is_err());
        sam.abort();
    }

    #[tokio::test]
    async fn end_all_others_keeps_the_one_asking_and_closes_the_rest() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-signed-in-others-{}", std::process::id())));
        let (a1, a2, a3, b1) = (stored("alex-one"), stored("alex-two"), stored("alex-three"), stored("sam-one"));
        {
            let db = app.db.lock().unwrap();
            db.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0);",
            ).unwrap();
            for (t, u) in [(&a1, 1), (&a2, 1), (&a3, 1), (&b1, 2)] {
                db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, ?2, 9999999999, 0)", params![t, u]).unwrap();
            }
        }
        let open: Vec<_> = [&a1, &a2, &a3, &b1].into_iter().map(|h| tokio::spawn(until_gone(app.clone(), Some(h.clone())))).collect();
        tokio::task::yield_now().await;
        let r = end_others(State(app.clone()), user(1), ClientIp::default(), with_session("alex-one")).await.unwrap();
        assert_eq!(r.0["ended"], 2);
        let mut left = vec![a1.clone(), b1.clone()];
        left.sort();
        assert_eq!(sessions(&app), left);
        let mut open = open.into_iter();
        let (one, two, three, sam) = (open.next().unwrap(), open.next().unwrap(), open.next().unwrap(), open.next().unwrap());
        for closed in [two, three] {
            tokio::time::timeout(std::time::Duration::from_secs(2), closed).await.expect("closed").unwrap();
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        assert!(!one.is_finished(), "the one asking stays");
        assert!(!sam.is_finished(), "someone else's stays");
        one.abort();
        sam.abort();
    }
}
