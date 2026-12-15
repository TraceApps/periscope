//! Invite a Helper (Get Help on a computer): a helper in a help session
//! makes a one-time link for a colleague on this server. Opened by someone
//! signed in, it joins them to that help session watching, and the person
//! being helped is asked to allow them first, as they allowed the first
//! helper (their say is the point: never let in silently). It works once,
//! and only for [LASTS]; making one and using it are in Activity. A phone or
//! a browser being helped takes one helper at a time, so it has none.

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now, token};
use crate::devices::base_url;

/// How long an invite works.
pub const LASTS: i64 = 15 * 60;

/// Why an invite doesn't work (the ARB's helperInviteGone).
pub const GONE: &str = "That invite has been used or has run out. Ask for a new one.";

/// Something pasted as an invite that has no code (the ARB's
/// helperInviteLinkBad).
pub const NOT_A_LINK: &str = "That isn't a helper invite link. Paste the whole link.";

/// Its page's title (the ARB's helperInviteBadTitle).
pub const BAD_TITLE: &str = "This Invite Doesn't Work";

/// "?invite=..." on the viewer page and its offer.
#[derive(Deserialize, Default)]
pub struct Invited {
    #[serde(default)]
    pub invite: Option<String>,
}

/// What reaching a computer through an invite gives: what a helper may do
/// there (control, files, clipboard), asked at the computer, joining
/// whoever's helping, watching.
pub const RIGHTS: i64 = 7;

/// Makes an invite to device [id]'s help session.
pub async fn make(State(app): State<Arc<App>>, user: User, ip: ClientIp, headers: HeaderMap, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let (name, _, rights) = crate::connect::reachable(&app, &user, id)?;
    // Taken several at once (Together), or a phone or browser being
    // helped (one helper at a time), and online at all.
    let together = app.agents.lock().unwrap().get(&id).map(|a| a.together);
    let db = app.db.lock().unwrap();
    let temporary: bool = db.query_row("SELECT temporary FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
    if !temporary {
        return Err(ApiError::new(StatusCode::CONFLICT, "Only a help session takes a helper this way. Share the computer instead."));
    }
    // Its helper (the help session is theirs) or an admin; not one who
    // came in through an invite themselves.
    if rights & 64 == 0 {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only a helper in this session can invite another."));
    }
    match together {
        None => return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline."))),
        Some(false) => return Err(ApiError::new(StatusCode::CONFLICT, "A phone or browser being helped has one helper at a time.")),
        Some(true) => {}
    }
    let code = token(12);
    let expires = now() + LASTS;
    db.execute(
        "INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES (?1, ?2, ?3, ?4, ?5)",
        params![code, id, user.id, now(), expires],
    )?;
    activity::record(&db, Actor::User(&user), "helper_invited", Some((id, &name)), json!({ "minutes": LASTS / 60 }), &ip);
    Ok(Json(json!({ "url": format!("{}/connect/{id}?invite={code}", base_url(&app, &headers)), "expires": expires })))
}

/// Whether [code] lets [user] into device [id]'s help session now: who
/// made it. Unused and in time; or, once used, by the one who used it, for
/// as long as the help session lasts (their viewer connecting again).
pub fn valid(db: &rusqlite::Connection, id: i64, code: &str, user: i64) -> Option<String> {
    db.query_row(
        "SELECT u.name FROM helper_invites h JOIN users u ON u.id = h.created_by JOIN devices d ON d.id = h.device_id
         WHERE h.token = ?1 AND h.device_id = ?2 AND d.temporary
           AND ((h.used = 0 AND h.expires > ?3) OR h.used_by = ?4)",
        params![code, id, now(), user],
        |r| r.get(0),
    )
    .optional()
    .ok()
    .flatten()
}

/// Claims [code] for [user] as their offer goes to the computer, in one
/// UPDATE, so two opening it at once can't both get in: Some(true) the
/// first use, Some(false) its helper connecting again, None for anyone
/// else (used by another, run out, or not this help session's).
pub fn claim(db: &rusqlite::Connection, id: i64, code: &str, user: i64) -> Option<bool> {
    let first = db
        .execute(
            "UPDATE helper_invites SET used = 1, used_by = ?3
             WHERE token = ?1 AND device_id = ?2 AND used = 0 AND expires > ?4
               AND device_id IN (SELECT id FROM devices WHERE temporary)",
            params![code, id, user, now()],
        )
        .ok()?;
    if first == 1 {
        return Some(true);
    }
    valid(db, id, code, user).map(|_| false)
}

/// Device [id] as [user] reaches it: by their own access, or through an
/// invite (then [RIGHTS], asked at the computer, and joining). The name,
/// whether to ask, what they may do, whether they join watching, and the
/// invite to claim as the offer goes ([claim]; this only checks it).
pub fn reach(app: &App, user: &User, id: i64, invited: &Invited) -> ApiResult<(String, bool, i64, bool, Option<String>)> {
    let code = invited.invite.as_deref().map(str::trim).filter(|c| !c.is_empty());
    match crate::connect::reachable(app, user, id) {
        Ok((name, access, rights)) => Ok((name, access == "ask", rights, code.is_some(), None)),
        Err(e) => {
            let Some(code) = code else { return Err(e) };
            let db = app.db.lock().unwrap();
            if valid(&db, id, code, user.id).is_none() {
                return Err(ApiError::new(StatusCode::GONE, GONE));
            }
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
            Ok((name, true, RIGHTS, true, Some(code.to_owned())))
        }
    }
}

/// The computer an invite is for, as the devices list gives one (its
/// fingerprint above all), for the app: someone it invites isn't on the
/// computer's list, and the app checks the computer answering by it. Opened
/// with the same verdict as the offer's ([reach]: 410 with [GONE] once it's
/// used by another or has run out, or isn't this help session's), and
/// claiming nothing: that's done by the offer, atomically ([claim]). Someone
/// who can reach it by their own access gets its entry as their list has it.
pub async fn invited(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Query(invited): Query<Invited>) -> ApiResult<Json<Value>> {
    if invited.invite.as_deref().map(str::trim).is_none_or(str::is_empty) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, NOT_A_LINK));
    }
    let (_, _, _, _, through) = reach(&app, &user, id, &invited)?;
    crate::devices::invited_entry(&app, &user, id, through.is_some())?
        .map(Json)
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_invite_works_once_for_a_help_session_until_it_runs_out() {
        let db = rusqlite::Connection::open_in_memory().unwrap();
        db.execute_batch(
            "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
             CREATE TABLE devices (id INTEGER PRIMARY KEY, name TEXT, temporary INTEGER);
             CREATE TABLE helper_invites (token TEXT PRIMARY KEY, device_id INTEGER, created_by INTEGER, created INTEGER, expires INTEGER, used INTEGER NOT NULL DEFAULT 0, used_by INTEGER);
             INSERT INTO users VALUES (1, 'Sam');
             INSERT INTO devices VALUES (7, 'Help', 1), (8, 'Desk', 0);",
        )
        .unwrap();
        let t = now();
        db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('a', 7, 1, ?1, ?2)", params![t, t + LASTS]).unwrap();
        db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('old', 7, 1, ?1, ?2)", params![t - 2 * LASTS, t - LASTS]).unwrap();
        db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('desk', 8, 1, ?1, ?2)", params![t, t + LASTS]).unwrap();
        assert_eq!(valid(&db, 7, "a", 2).as_deref(), Some("Sam"));
        // Not for another computer, nor once run out, nor for a computer
        // that isn't being helped.
        assert!(valid(&db, 8, "a", 2).is_none());
        assert!(valid(&db, 7, "old", 2).is_none());
        assert!(valid(&db, 8, "desk", 2).is_none());
        // Once: for whoever used it (connecting again), and nobody else,
        // even after its time.
        assert_eq!(claim(&db, 7, "a", 2), Some(true));
        assert_eq!(claim(&db, 7, "a", 2), Some(false));
        assert!(valid(&db, 7, "a", 3).is_none());
        assert!(valid(&db, 7, "a", 2).is_some());
        db.execute("UPDATE helper_invites SET expires = 0", []).unwrap();
        assert!(valid(&db, 7, "a", 2).is_some());
        assert!(valid(&db, 7, "a", 3).is_none());
    }

    #[test]
    fn two_opening_it_at_once_one_gets_in() {
        let db = rusqlite::Connection::open_in_memory().unwrap();
        db.execute_batch(
            "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT);
             CREATE TABLE devices (id INTEGER PRIMARY KEY, name TEXT, temporary INTEGER);
             CREATE TABLE helper_invites (token TEXT PRIMARY KEY, device_id INTEGER, created_by INTEGER, created INTEGER, expires INTEGER, used INTEGER NOT NULL DEFAULT 0, used_by INTEGER);
             INSERT INTO users VALUES (1, 'Sam'), (2, 'Kim'), (3, 'Pat');
             INSERT INTO devices VALUES (7, 'Help', 1), (8, 'Desk', 0);",
        )
        .unwrap();
        let t = now();
        db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('a', 7, 1, ?1, ?2)", params![t, t + LASTS]).unwrap();
        db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('desk', 8, 1, ?1, ?2)", params![t, t + LASTS]).unwrap();
        // Both had the page (each checked it while it was unused) ...
        assert!(valid(&db, 7, "a", 2).is_some());
        assert!(valid(&db, 7, "a", 3).is_some());
        // ... and both offers come: the first claims it, the second is
        // refused, and only the first may connect again.
        assert_eq!(claim(&db, 7, "a", 2), Some(true));
        assert_eq!(claim(&db, 7, "a", 3), None);
        assert_eq!(claim(&db, 7, "a", 2), Some(false));
        let used_by: i64 = db.query_row("SELECT used_by FROM helper_invites WHERE token = 'a'", [], |r| r.get(0)).unwrap();
        assert_eq!(used_by, 2);
        // Not for another computer, nor one that isn't being helped.
        assert_eq!(claim(&db, 8, "a", 3), None);
        assert_eq!(claim(&db, 8, "desk", 3), None);
    }

    /// The app's look at an invite: the invited computer's entry, as the
    /// devices list gives one (its fingerprint above all), without claiming
    /// the invite; gone once another has used it, once it's run out, for
    /// another computer, and once the help session is over; and a computer
    /// someone can reach anyway is theirs as their list has it.
    #[tokio::test]
    async fn the_app_looks_at_an_invite_without_using_it() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-invited-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'member', 0), (2, 'Kim', 'kim', 'x', 'member', 0), (3, 'Pat', 'pat', 'x', 'member', 0), (4, 'Ada', 'ada', 'x', 'admin', 0);
                 INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary, about, machine) VALUES
                   (7, 'Help', 1, 'g', 'ask', 'ab:cd:ef', 's', 0, 0, 1, '{\"name\":\"Ubuntu\"}', '{\"addresses\":[{\"kind\":\"wired\",\"address\":\"192.0.2.9\",\"mac\":\"02:00:00:00:00:01\"}]}'),
                   (8, 'Desk', 1, 'g', 'ask', 'f8', 's', 0, 0, 0, '{}', '{}');",
            )
            .unwrap();
            let t = now();
            for (code, device, expires) in [("code", 7, t + LASTS), ("old", 7, t - 1), ("desk", 8, t + LASTS)] {
                db.execute("INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES (?1, ?2, 1, ?3, ?4)", params![code, device, t, expires]).unwrap();
            }
        }
        let who = |id: i64, name: &str, role: &str| User { id, name: name.into(), username: name.to_lowercase(), role: role.into(), two_step: false };
        let look = |user: User, id: i64, code: Option<&str>| {
            let app = app.clone();
            let code = code.map(str::to_owned);
            async move { invited(State(app), user, Path(id), Query(Invited { invite: code })).await }
        };
        let status = |r: &ApiResult<Json<Value>>| match r {
            Ok(_) => StatusCode::OK,
            Err(ApiError(s, _)) => *s,
        };
        // Kim, invited: its entry, fingerprint and all, and nothing private.
        let kim = look(who(2, "Kim", "member"), 7, Some("code")).await.ok().unwrap().0;
        assert_eq!(kim["id"], 7);
        assert_eq!(kim["name"], "Help");
        assert_eq!(kim["fingerprint"], "ab:cd:ef");
        assert_eq!(kim["temporary"], true);
        assert_eq!(kim["about"]["name"], "Ubuntu");
        assert_eq!(kim["mine"], false);
        assert_eq!(kim["manage"], false);
        assert_eq!(kim["lan"], json!([]));
        assert_eq!(kim["macs"], json!([]));
        assert_eq!(kim["group"], "");
        assert_eq!(kim["watch"], false);
        // Looking claimed nothing: it still works for anyone, Pat too.
        let used: i64 = app.db.lock().unwrap().query_row("SELECT used FROM helper_invites WHERE token = 'code'", [], |r| r.get(0)).unwrap();
        assert_eq!(used, 0);
        assert_eq!(status(&look(who(3, "Pat", "member"), 7, Some("code")).await), StatusCode::OK);
        // No code: not a link. Run out, or another computer's: gone.
        let none = look(who(2, "Kim", "member"), 7, Some("  ")).await;
        assert!(matches!(none, Err(ApiError(StatusCode::BAD_REQUEST, ref why)) if why == NOT_A_LINK));
        let old = look(who(2, "Kim", "member"), 7, Some("old")).await;
        assert!(matches!(old, Err(ApiError(StatusCode::GONE, ref why)) if why == GONE));
        assert_eq!(status(&look(who(2, "Kim", "member"), 8, Some("code")).await), StatusCode::GONE);
        assert_eq!(status(&look(who(2, "Kim", "member"), 8, Some("desk")).await), StatusCode::GONE);
        assert_eq!(status(&look(who(2, "Kim", "member"), 99, Some("code")).await), StatusCode::GONE);
        // Kim's offer claims it: Kim may look again (connecting again), Pat
        // is told it's gone.
        assert_eq!(claim(&app.db.lock().unwrap(), 7, "code", 2), Some(true));
        assert_eq!(status(&look(who(2, "Kim", "member"), 7, Some("code")).await), StatusCode::OK);
        assert_eq!(status(&look(who(3, "Pat", "member"), 7, Some("code")).await), StatusCode::GONE);
        // An admin reaches it anyway: its entry as their list has it.
        let ada = look(who(4, "Ada", "admin"), 7, Some("old")).await.ok().unwrap().0;
        assert_eq!(ada["manage"], true);
        assert_eq!(ada["lan"], json!(["192.0.2.9"]));
        assert_eq!(ada["group"], "g");
        // The help session over (its computer gone): gone, for Kim too.
        app.db.lock().unwrap().execute("DELETE FROM devices WHERE id = 7", []).unwrap();
        assert_eq!(status(&look(who(2, "Kim", "member"), 7, Some("code")).await), StatusCode::GONE);
        let _ = std::fs::remove_dir_all(&app.data_dir);
    }
}
