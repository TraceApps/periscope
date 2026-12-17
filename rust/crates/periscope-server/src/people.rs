//! People: who may sign in, and what they may do. An admin sees and
//! manages everything; a member, their own computers and the ones shared
//! with them.
//!
//! New people join with an invite link, choosing their own username and
//! password, which nobody else sees; a forgotten password gets a reset
//! link the same way. Nobody sets anyone else's password.

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{
    ApiError, ApiResult, SESSION_DAYS, User, check_new, check_password, cookie_token, hash, matches, now,
    session_cookie, start_session, token,
};
use crate::devices::base_url;

/// How long an invite works, and a reset link.
const INVITE_DAYS: i64 = 7;
const RESET_HOURS: i64 = 24;

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."))
    }
}

fn role_ok(role: &str) -> ApiResult<()> {
    if role == "admin" || role == "member" {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::BAD_REQUEST, "Role must be Admin or Member."))
    }
}

fn admins(db: &Connection) -> rusqlite::Result<i64> {
    db.query_row("SELECT COUNT(*) FROM users WHERE role = 'admin'", [], |r| r.get(0))
}

fn username_taken(db: &Connection, username: &str) -> rusqlite::Result<bool> {
    db.query_row(
        "SELECT EXISTS (SELECT 1 FROM users WHERE username = ?1)",
        params![username.trim()],
        |r| r.get(0),
    )
}

#[derive(Serialize)]
struct Person {
    id: i64,
    name: String,
    username: String,
    role: String,
    created: i64,
    last_active: Option<i64>,
    /// Computers they own.
    computers: i64,
    you: bool,
    /// Two-step verification is on for them.
    two_step: bool,
    /// When their picture was set, if they have one.
    picture: Option<i64>,
}

/// Everyone, and the invites still waiting (admins).
pub async fn list(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let base = base_url(&app, &headers);
    let db = app.db.lock().unwrap();
    let people = db
        .prepare(
            "SELECT u.id, u.name, u.username, u.role, u.created, u.last_active,
                (SELECT COUNT(*) FROM devices d WHERE d.owner_id = u.id), u.totp_secret IS NOT NULL,
                (SELECT p.at FROM user_pictures p WHERE p.user_id = u.id)
             FROM users u ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map([], |r| {
            let id: i64 = r.get(0)?;
            Ok(Person {
                id,
                name: r.get(1)?,
                username: r.get(2)?,
                role: r.get(3)?,
                created: r.get(4)?,
                last_active: r.get(5)?,
                computers: r.get(6)?,
                you: id == user.id,
                two_step: r.get(7)?,
                picture: r.get(8)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let invites = db
        .prepare(
            "SELECT i.token, i.role, i.expires, u.name FROM invites i JOIN users u ON u.id = i.created_by
             WHERE i.kind = 'invite' AND i.used IS NULL AND i.expires > ?1 ORDER BY i.created",
        )?
        .query_map(params![now()], |r| {
            let token: String = r.get(0)?;
            Ok(json!({
                "token": token,
                "url": format!("{base}/invite/{token}"),
                "role": r.get::<_, String>(1)?,
                "expires": r.get::<_, i64>(2)?,
                "by": r.get::<_, String>(3)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Json(json!({ "people": people, "invites": invites })))
}

/// Everyone's name, for sharing a computer with them (anyone signed in).
pub async fn directory(State(app): State<Arc<App>>, _user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let people = db
        .prepare(
            "SELECT u.id, u.name, u.username, (SELECT p.at FROM user_pictures p WHERE p.user_id = u.id)
             FROM users u ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map([], |r| {
            Ok(json!({ "id": r.get::<_, i64>(0)?, "name": r.get::<_, String>(1)?, "username": r.get::<_, String>(2)?, "picture": r.get::<_, Option<i64>>(3)? }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Json(json!({ "people": people })))
}

#[derive(Deserialize)]
pub struct NewInvite {
    role: String,
    /// Sent the invite by email too, when there's an SMTP server set up.
    #[serde(default)]
    email: String,
}

/// An invite link for someone new, as a member or an admin.
pub async fn invite(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(i): Json<NewInvite>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    role_ok(&i.role)?;
    let token = token(16);
    let expires = now() + INVITE_DAYS * 86_400;
    {
        let db = app.db.lock().unwrap();
        db.execute(
            "INSERT INTO invites (token, kind, role, created_by, created, expires) VALUES (?1, 'invite', ?2, ?3, ?4, ?5)",
            params![token, i.role, user.id, now(), expires],
        )?;
        activity::record(&db, Actor::User(&user), "invite_made", None, json!({ "role": i.role }), &ip);
    }
    let url = format!("{}/invite/{token}", base_url(&app, &headers));
    let to = i.email.trim();
    let emailed = !to.is_empty() && crate::email::enabled(&app);
    if emailed {
        // The emailed copy points at this server's own address where it
        // has one (see devices::mail_base), as every mailed link does.
        let mailed = crate::devices::mail_base(app.public_url.as_deref(), &app.db.lock().unwrap())
            .map_or_else(|| url.clone(), |base| format!("{base}/invite/{token}"));
        crate::email::invite(&app, to, &user.name, &i.role, &mailed);
    }
    Ok(Json(json!({
        "token": token,
        "url": url,
        "role": i.role,
        "expires": expires,
        "emailed": emailed,
    })))
}

pub async fn cancel_invite(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(t): Path<String>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let db = app.db.lock().unwrap();
    let canceled = db.execute(
        "DELETE FROM invites WHERE token = ?1 AND kind = 'invite' AND used IS NULL",
        params![t],
    )?;
    if canceled > 0 {
        activity::record(&db, Actor::User(&user), "invite_canceled", None, json!({}), &ip);
    }
    Ok(Json(json!({ "ok": true })))
}

/// A password reset link for someone, to send them.
pub async fn reset_link(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    // A link that sets a password is no use, and no way round the provider,
    // while passwords are off.
    if !crate::oidc::password_login(&app) {
        return Err(ApiError::new(StatusCode::CONFLICT, "Password sign-in is turned off on this server, so there's no password to reset."));
    }
    let db = app.db.lock().unwrap();
    let person: Option<(String, Option<String>)> = db
        .query_row("SELECT name, email FROM users WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    let Some((person, address)) = person else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That person isn't there."));
    };
    activity::record(&db, Actor::User(&user), "reset_link_made", None, json!({ "person": person }), &ip);
    // One link at a time: an older one stops working.
    db.execute("DELETE FROM invites WHERE kind = 'reset' AND user_id = ?1", params![id])?;
    let token = token(16);
    let expires = now() + RESET_HOURS * 3600;
    db.execute(
        "INSERT INTO invites (token, kind, user_id, created_by, created, expires) VALUES (?1, 'reset', ?2, ?3, ?4, ?5)",
        params![token, id, user.id, now(), expires],
    )?;
    // The database let go before email asks it for its settings.
    drop(db);
    let url = format!("{}/reset/{token}", base_url(&app, &headers));
    let mailed = crate::devices::mail_base(app.public_url.as_deref(), &app.db.lock().unwrap())
        .map_or_else(|| url.clone(), |base| format!("{base}/reset/{token}"));
    // To their inbox too, when they have an address and email is set up.
    let emailed = address.as_deref().filter(|a| !a.is_empty()).is_some_and(|a| {
        crate::email::enabled(&app) && {
            crate::email::reset(&app, a, &mailed, Some((&user.name, RESET_HOURS)));
            true
        }
    });
    Ok(Json(json!({
        "url": url,
        "expires": expires,
        "emailed": emailed,
    })))
}

/// An invite or reset link, as its page shows it (anyone with the link).
pub async fn link_info(State(app): State<Arc<App>>, ip: ClientIp, Path(t): Path<String>) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let db = app.db.lock().unwrap();
    let found: Option<(String, Option<String>, Option<String>, String, i64, Option<i64>)> = db
        .query_row(
            "SELECT i.kind, i.role, p.name, u.name, i.expires, i.used FROM invites i
             JOIN users u ON u.id = i.created_by LEFT JOIN users p ON p.id = i.user_id WHERE i.token = ?1",
            params![t],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?)),
        )
        .optional()?;
    let Some((kind, role, person, by, expires, used)) = found else {
        app.limits.failed(&ip, crate::guard::Guess::Code);
        return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
    };
    Ok(Json(json!({
        "kind": kind,
        "role": role,
        "person": person,
        "by": by,
        "expires": expires,
        "used": used.is_some(),
        "usable": used.is_none() && expires > now(),
    })))
}

#[derive(Deserialize)]
pub struct Accept {
    #[serde(default)]
    name: String,
    #[serde(default)]
    username: String,
    password: String,
    /// From the Periscope app: the session comes back as a token.
    #[serde(default)]
    app: bool,
}

/// An invite taken up (a new account) or a reset link used (a new
/// password); signed in either way.
pub async fn accept(
    State(app): State<Arc<App>>,
    ip: ClientIp,
    headers: HeaderMap,
    Path(t): Path<String>,
    Json(a): Json<Accept>,
) -> ApiResult<Response> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let passwords = crate::oidc::password_login(&app);
    let mut signed_out = Vec::new();
    let (id, sign_in) = {
        let db = app.db.lock().unwrap();
        let tx = db.unchecked_transaction()?;
        let found: Option<(String, Option<String>, Option<i64>, i64, Option<i64>)> = tx
            .query_row(
                "SELECT kind, role, user_id, expires, used FROM invites WHERE token = ?1",
                params![t],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
            )
            .optional()?;
        let Some((kind, role, person, expires, used)) = found else {
            app.limits.failed(&ip, crate::guard::Guess::Code);
            return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
        };
        if used.is_some() {
            return Err(ApiError::new(StatusCode::GONE, "This link has been used already."));
        }
        if expires <= now() {
            return Err(ApiError::new(StatusCode::GONE, "This link has run out. Ask for a new one."));
        }
        let strong = crate::settings::strong_passwords(&tx);
        let id = if kind == "invite" {
            check_new(&a.name, &a.username, &a.password, strong)?;
            if username_taken(&tx, &a.username)? {
                return Err(ApiError::new(StatusCode::CONFLICT, "That username is taken. Try another."));
            }
            tx.execute(
                "INSERT INTO users (name, username, password, role, created) VALUES (?1, ?2, ?3, ?4, ?5)",
                params![a.name.trim(), a.username.trim(), hash(&a.password)?, role.unwrap_or_default(), now()],
            )?;
            tx.last_insert_rowid()
        } else {
            // With passwords off everyone signs in through the provider (and
            // its checks): a link that sets a password isn't a way round it.
            if !passwords {
                return Err(ApiError::new(StatusCode::CONFLICT, "Password sign-in is turned off on this server. Sign in with your sign-in provider."));
            }
            let id = person.ok_or_else(|| ApiError::new(StatusCode::GONE, "That person is gone."))?;
            let (name, username): (String, String) = tx.query_row(
                "SELECT name, username FROM users WHERE id = ?1",
                params![id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )?;
            check_password(&a.password, &[&name, &username], strong)?;
            tx.execute("UPDATE users SET password = ?1 WHERE id = ?2", params![hash(&a.password)?, id])?;
            // Signed out everywhere: whoever had the old password is out.
            signed_out = crate::signed_in::hashes_of(&tx, id, "")?;
            tx.execute("DELETE FROM sessions WHERE user_id = ?1", params![id])?;
            id
        };
        tx.execute("UPDATE invites SET used = ?1 WHERE token = ?2", params![now(), t])?;
        let name: String = tx.query_row("SELECT name FROM users WHERE id = ?1", params![id], |r| r.get(0))?;
        let (what, detail) = if kind == "invite" {
            ("person_joined", json!({ "role": role_now(&tx, id)? }))
        } else {
            ("password_reset", json!({}))
        };
        activity::record(&tx, Actor::Named(id, &name), what, None, detail, &ip);
        tx.commit()?;
        crate::log_line!("{} (#{id})", if kind == "invite" { "person joined" } else { "password reset" });
        // A reset link is one factor (the mailbox, or whoever was handed
        // it): with two-step verification on, the new password still has to
        // be signed in with, code and all.
        let two_step: bool = kind != "invite"
            && db.query_row("SELECT totp_secret IS NOT NULL FROM users WHERE id = ?1", params![id], |r| r.get(0))?;
        (id, !two_step)
    };
    crate::signed_in::gone(&app, &signed_out);
    if !sign_in {
        return Ok(Json(json!({ "ok": true, "sign_in": true })).into_response());
    }
    let session = start_session(&app, id, &crate::signed_in::From::of(&headers, &ip))?;
    if a.app {
        return Ok(Json(json!({ "ok": true, "token": session })).into_response());
    }
    let cookie = session_cookie(&app, &session, SESSION_DAYS * 86_400);
    Ok(([(header::SET_COOKIE, cookie)], Json(json!({ "ok": true }))).into_response())
}

#[derive(Deserialize)]
pub struct Change {
    role: String,
}

/// Someone's role changed; there's always one admin left.
pub async fn update(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(c): Json<Change>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    role_ok(&c.role)?;
    let db = app.db.lock().unwrap();
    let current: Option<(String, String)> = db
        .query_row("SELECT role, name FROM users WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    let Some((current, person)) = current else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That person isn't there."));
    };
    if current == "admin" && c.role != "admin" && admins(&db)? <= 1 {
        return Err(ApiError::new(StatusCode::CONFLICT, "There has to be an admin. Make someone else one first."));
    }
    let mut demoted: Option<(Vec<i64>, Vec<(i64, String)>)> = None;
    if current != c.role {
        db.execute("UPDATE users SET role = ?1 WHERE id = ?2", params![c.role, id])?;
        activity::record(
            &db,
            Actor::User(&user),
            "role_changed",
            None,
            json!({ "person": person, "person_id": id, "role": c.role, "from": current }),
            &ip,
        );
        // No longer an admin: a session of theirs on a computer that isn't
        // their own had an admin's rights, so it ends (one shared with them
        // can be opened again, with what the share gives). Share links they
        // made as an admin on other people's computers go, with whoever is
        // connected through one.
        if current == "admin" {
            let own: Vec<i64> = db
                .prepare("SELECT id FROM devices WHERE owner_id = ?1")?
                .query_map(params![id], |r| r.get(0))?
                .collect::<Result<_, _>>()?;
            let links: Vec<(i64, String)> = db
                .prepare("SELECT l.device_id, l.token FROM share_links l JOIN devices d ON d.id = l.device_id WHERE l.created_by = ?1 AND d.owner_id != ?1")?
                .query_map(params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<Result<_, _>>()?;
            db.execute(
                "DELETE FROM share_links WHERE created_by = ?1 AND device_id IN (SELECT id FROM devices WHERE owner_id != ?1)",
                params![id],
            )?;
            demoted = Some((own, links));
        }
    }
    drop(db);
    if let Some((own, links)) = demoted {
        crate::agents::end_sessions_of(&app, id, &person, |device| !own.contains(&device));
        for (device, token) in links {
            crate::share::end_sessions(&app, device, &token);
        }
    }
    Ok(Json(json!({ "ok": true })))
}

/// What removing someone takes with it, counted as Remove will find it:
/// their computers (they become the remover's); and what stops working:
/// deploy keys that still work, invites still open, reset links they made
/// for others still unused, and share links still live. The confirmation on
/// both faces says each. Nothing the removed person has seen is handed on
/// still working: they could use an admin invite they made to come back as
/// an admin, a reset link to take someone's account, or a deploy key to go
/// on adding computers.
fn removal_in(db: &Connection, id: i64) -> rusqlite::Result<Value> {
    let count = |sql: &str| db.query_row(sql, params![id, now()], |r| r.get::<_, i64>(0));
    Ok(json!({
        "computers": db.query_row("SELECT COUNT(*) FROM devices WHERE owner_id = ?1", params![id], |r| r.get::<_, i64>(0))?,
        "deploy_keys": count(
            "SELECT COUNT(*) FROM deploy_keys WHERE owner_id = ?1 AND revoked IS NULL
               AND (expires IS NULL OR expires > ?2) AND (max_uses IS NULL OR uses < max_uses)"
        )?,
        "invites": count("SELECT COUNT(*) FROM invites WHERE created_by = ?1 AND kind = 'invite' AND used IS NULL AND expires > ?2")?,
        "reset_links": count(
            "SELECT COUNT(*) FROM invites WHERE created_by = ?1 AND kind = 'reset' AND user_id != ?1 AND used IS NULL AND expires > ?2"
        )?,
        "share_links": count("SELECT COUNT(*) FROM share_links WHERE created_by = ?1 AND expires > ?2")?,
    }))
}

/// What [from] had that would be lost with them, made [to]'s: their
/// computers and the links already tied to one. Everything they could still
/// use themselves goes: their deploy keys, every invite and reset link they
/// made, and the Add Computer and help links they made that nobody has used
/// yet (the database would let them go with the account, but said here so
/// nobody moves them again). How many computers moved.
pub(crate) fn take_over(db: &Connection, from: i64, to: i64) -> rusqlite::Result<usize> {
    let moved = db.execute("UPDATE devices SET owner_id = ?1, owner_since = ?3 WHERE owner_id = ?2", params![to, from, now()])?;
    db.execute("DELETE FROM join_links WHERE owner_id = ?1 AND device_id IS NULL AND from_device IS NULL", params![from])?;
    db.execute("UPDATE join_links SET owner_id = ?1 WHERE owner_id = ?2", params![to, from])?;
    db.execute("DELETE FROM deploy_keys WHERE owner_id = ?1", params![from])?;
    db.execute("DELETE FROM invites WHERE created_by = ?1", params![from])?;
    // Their help sessions' reports stay (an admin reads them), but aren't
    // theirs any more: the next account may be given their id.
    db.execute("UPDATE help_reports SET owner_id = NULL WHERE owner_id = ?1", params![from])?;
    // Shared with the one taking them over already: theirs outright now.
    db.execute(
        "DELETE FROM device_shares WHERE user_id = ?1 AND device_id IN (SELECT id FROM devices WHERE owner_id = ?1)",
        params![to],
    )?;
    Ok(moved)
}

pub async fn removal(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let db = app.db.lock().unwrap();
    let found = db.query_row("SELECT 1 FROM users WHERE id = ?1", params![id], |_| Ok(())).optional()?;
    if found.is_none() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That person isn't there."));
    }
    Ok(Json(removal_in(&db, id)?))
}

/// Someone removed: signed out, gone, and their computers are the admin's
/// now, rather than lost; their deploy keys, invites, reset links and share
/// links stop working.
pub async fn remove(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    if id == user.id {
        return Err(ApiError::new(StatusCode::CONFLICT, "You can't remove yourself."));
    }
    let (moved, links, person, gone, signed_out) = {
    let db = app.db.lock().unwrap();
    let tx = db.unchecked_transaction()?;
    let person: String = tx
        .query_row("SELECT name FROM users WHERE id = ?1", params![id], |r| r.get(0))
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That person isn't there."))?;
    // Their share links go with them: whoever is connected through one is
    // disconnected below, as Turn Off would.
    let links: Vec<(i64, String)> = tx
        .prepare("SELECT device_id, token FROM share_links WHERE created_by = ?1")?
        .query_map(params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    let gone = removal_in(&tx, id)?;
    let signed_out = crate::signed_in::hashes_of(&tx, id, "")?;
    let moved = take_over(&tx, id, user.id)?;
    let removed = tx.execute("DELETE FROM users WHERE id = ?1", params![id])?;
    if removed == 0 {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That person isn't there."));
    }
    activity::record(
        &tx,
        Actor::User(&user),
        "person_removed",
        None,
        json!({ "person": person, "moved": moved, "deploy_keys": gone["deploy_keys"], "invites": gone["invites"], "reset_links": gone["reset_links"], "share_links": gone["share_links"] }),
        &ip,
    );
    tx.commit()?;
    (moved, links, person, gone, signed_out)
    };
    // Gone means out now: their own sessions (on computers, and web
    // terminals and remote desktops), and their links' guests.
    crate::signed_in::gone(&app, &signed_out);
    crate::agents::end_sessions_of(&app, id, &person, |_| true);
    for (device, token) in links {
        crate::share::end_sessions(&app, device, &token);
    }
    crate::log_line!("person #{id} removed by {}, {moved} computers moved to them", user.username);
    Ok(Json(json!({ "moved": moved, "deploy_keys": gone["deploy_keys"], "invites": gone["invites"], "reset_links": gone["reset_links"], "share_links": gone["share_links"] })))
}

#[derive(Deserialize)]
pub struct MyName {
    name: String,
}

/// Your own name.
pub async fn rename_me(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(n): Json<MyName>,
) -> ApiResult<Json<Value>> {
    let name = n.name.trim();
    if name.is_empty() || name.chars().count() > 80 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name, up to 80 characters."));
    }
    let db = app.db.lock().unwrap();
    db.execute("UPDATE users SET name = ?1 WHERE id = ?2", params![name, user.id])?;
    if name != user.name {
        activity::record(&db, Actor::User(&user), "renamed", None, json!({ "to": name }), &ip);
    }
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
pub struct NewPassword {
    current: String,
    password: String,
}

/// Your own password, changed; signed out everywhere else.
pub async fn change_password(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(p): Json<NewPassword>,
) -> ApiResult<Json<Value>> {
    // A wrong current password counts as a wrong sign-in from here, so a
    // borrowed session can't be used to guess it.
    app.limits.check(&ip, crate::guard::Guess::SignIn)?;
    let db = app.db.lock().unwrap();
    check_password(
        &p.password,
        &[&user.name, &user.username],
        crate::settings::strong_passwords(&db),
    )?;
    let stored: String = db.query_row("SELECT password FROM users WHERE id = ?1", params![user.id], |r| r.get(0))?;
    if !matches(&p.current, &stored) {
        app.limits.failed(&ip, crate::guard::Guess::SignIn);
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Your current password isn't right."));
    }
    db.execute("UPDATE users SET password = ?1 WHERE id = ?2", params![hash(&p.password)?, user.id])?;
    let here = crate::signed_in::hash_of(&headers);
    let others = crate::signed_in::hashes_of(&db, user.id, &here)?;
    let ended = db.execute("DELETE FROM sessions WHERE user_id = ?1 AND token != ?2", params![user.id, here])?;
    activity::record(&db, Actor::User(&user), "password_changed", None, json!({}), &ip);
    drop(db);
    crate::signed_in::gone(&app, &others);
    Ok(Json(json!({ "ok": true, "signed_out": ended })))
}

/// Why a password can't be set while password sign-in is off.
const PASSWORDS_OFF: &str = "Password sign-in is turned off on this server, so a password can't be used to sign in. An admin can turn it on in Server > Sign-In.";

#[derive(Deserialize)]
pub struct FirstPassword {
    password: String,
}

/// A password for an account that has none (one a sign-in provider made),
/// so it can sign in without the provider too. There's no current password
/// to ask for, so it needs a fresh sign-in at the provider instead (see
/// [crate::oidc::fresh]): a session left open somewhere can't be used to
/// give the account a password someone else knows.
pub async fn set_first_password(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(p): Json<FirstPassword>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let stored: String = db.query_row("SELECT password FROM users WHERE id = ?1", params![user.id], |r| r.get(0))?;
    if !stored.is_empty() {
        return Err(ApiError::new(StatusCode::CONFLICT, "You have a password already: change it instead."));
    }
    // It couldn't be signed in with: a reset link isn't taken then either.
    if !crate::oidc::password_login_in(&db) {
        return Err(ApiError::new(StatusCode::CONFLICT, PASSWORDS_OFF));
    }
    let here = crate::auth::stored(&cookie_token(&headers).unwrap_or_default());
    if !crate::oidc::fresh(&db, &here) {
        return Err(ApiError::new(
            StatusCode::FORBIDDEN,
            "Sign in again with your provider first: a password can be set for 10 minutes after.",
        ));
    }
    check_password(&p.password, &[&user.name, &user.username], crate::settings::strong_passwords(&db))?;
    db.execute("UPDATE users SET password = ?1 WHERE id = ?2", params![hash(&p.password)?, user.id])?;
    let others = crate::signed_in::hashes_of(&db, user.id, &here)?;
    let ended = db.execute("DELETE FROM sessions WHERE user_id = ?1 AND token != ?2", params![user.id, here])?;
    activity::record(&db, Actor::User(&user), "password_set", None, json!({}), &ip);
    drop(db);
    crate::signed_in::gone(&app, &others);
    Ok(Json(json!({ "ok": true, "signed_out": ended })))
}

fn role_now(db: &Connection, id: i64) -> rusqlite::Result<String> {
    db.query_row("SELECT role FROM users WHERE id = ?1", params![id], |r| r.get(0))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn removing_someone_revokes_their_keys_invites_and_reset_links_and_counts_what_goes() {
        let dir = std::env::temp_dir().join(format!("periscope-people-removal-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0)", []).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (2, 'Sam', 'sam', 'x', 'admin', 0)", []).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (3, 'Kim', 'kim', 'x', 'member', 0)", []).unwrap();
        let later = now() + 3600;
        // Sam's: a key that works, one revoked, one used up; an open admin
        // invite, a used one, a reset link for Kim and Alex's for Sam.
        for (token, revoked, max, uses) in [("K1", None, None, 0), ("K2", Some(1), None, 0), ("K3", None, Some(2), 2)] {
            db.execute(
                "INSERT INTO deploy_keys (token, name, owner_id, grp, access, created, expires, max_uses, uses, revoked) VALUES (?1, 'Fleet', 2, '', 'unattended', 0, NULL, ?2, ?3, ?4)",
                params![token, max, uses, revoked],
            ).unwrap();
        }
        db.execute("INSERT INTO invites (token, kind, role, created_by, created, expires) VALUES ('I1', 'invite', 'admin', 2, 0, ?1)", params![later]).unwrap();
        db.execute("INSERT INTO invites (token, kind, role, created_by, created, expires, used) VALUES ('I2', 'invite', 'member', 2, 0, ?1, 5)", params![later]).unwrap();
        db.execute("INSERT INTO invites (token, kind, user_id, created_by, created, expires) VALUES ('R1', 'reset', 3, 2, 0, ?1)", params![later]).unwrap();
        db.execute("INSERT INTO invites (token, kind, user_id, created_by, created, expires) VALUES ('R2', 'reset', 2, 1, 0, ?1)", params![later]).unwrap();
        db.execute("INSERT INTO invites (token, kind, role, created_by, created, expires) VALUES ('I3', 'invite', 'member', 1, 0, ?1)", params![later]).unwrap();
        db.execute("INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'PC', 2, '', 'ask', 'f', 's', 0, 0)", []).unwrap();
        db.execute("INSERT INTO share_links (token, device_id, created_by, created, expires) VALUES ('S1', 7, 2, 0, ?1)", params![later]).unwrap();
        db.execute("INSERT INTO share_links (token, device_id, created_by, created, expires) VALUES ('S2', 7, 2, 0, 1)", []).unwrap();
        // An Add Computer link Sam made and nobody used, and one used for PC.
        db.execute("INSERT INTO join_links (token, owner_id, grp, access, expires) VALUES ('J1', 2, '', 'ask', ?1)", params![later]).unwrap();
        db.execute("INSERT INTO join_links (token, owner_id, grp, access, expires, device_id) VALUES ('J2', 2, '', 'ask', ?1, 7)", params![later]).unwrap();
        assert_eq!(
            removal_in(&db, 2).unwrap(),
            json!({ "computers": 1, "deploy_keys": 1, "invites": 1, "reset_links": 1, "share_links": 1 })
        );
        assert_eq!(take_over(&db, 2, 1).unwrap(), 1);
        db.execute("DELETE FROM users WHERE id = 2", []).unwrap();
        // The computer is Alex's; nothing Sam saw still works: no key, no
        // admin invite, no reset link for Kim. Alex's own invite stays.
        let owner: i64 = db.query_row("SELECT owner_id FROM devices WHERE id = 7", [], |r| r.get(0)).unwrap();
        assert_eq!(owner, 1);
        let keys: i64 = db.query_row("SELECT COUNT(*) FROM deploy_keys", [], |r| r.get(0)).unwrap();
        assert_eq!(keys, 0, "a removed person's deploy keys stop working");
        let invites: Vec<String> = db.prepare("SELECT token FROM invites ORDER BY token").unwrap()
            .query_map([], |r| r.get(0)).unwrap().collect::<Result<_, _>>().unwrap();
        assert_eq!(invites, ["I3"], "their invites and reset links stop working");
        let links: i64 = db.query_row("SELECT COUNT(*) FROM share_links", [], |r| r.get(0)).unwrap();
        assert_eq!(links, 0, "share links go with the one who made them");
        let joins: Vec<(String, i64)> = db.prepare("SELECT token, owner_id FROM join_links").unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?))).unwrap().collect::<Result<_, _>>().unwrap();
        assert_eq!(joins, [("J2".to_string(), 1)], "an unused Add Computer link of theirs stops working");
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[tokio::test]
    async fn a_first_password_needs_a_fresh_sign_in_and_passwords_on() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-people-first-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Kim', 'kim', '', 'member', 0)", []).unwrap();
            db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, 1, 9999999999, ?2)", params![crate::auth::stored("stale"), now() - 3600]).unwrap();
            db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, 1, 9999999999, ?2)", params![crate::auth::stored("new"), now() - 60]).unwrap();
        }
        let kim = User { id: 1, name: "Kim".into(), username: "kim".into(), role: "member".into(), two_step: false };
        let set = |token: &str| {
            let mut h = HeaderMap::new();
            h.insert(header::AUTHORIZATION, format!("Bearer {token}").parse().unwrap());
            set_first_password(State(app.clone()), kim.clone(), h, ClientIp::default(), Json(FirstPassword { password: "a-long-enough-password-77".into() }))
        };
        let password = |app: &App| app.db.lock().unwrap().query_row("SELECT password FROM users WHERE id = 1", [], |r| r.get::<_, String>(0)).unwrap();
        // A session signed in an hour ago (one left open somewhere): no.
        assert_eq!(set("stale").await.err().map(|e| e.0), Some(StatusCode::FORBIDDEN));
        assert_eq!(password(&app), "");
        // Fresh, but password sign-in is off (an admin signs in by a provider).
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (2, 'Alex', 'alex', 'x', 'admin', 0);
             INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Idp', 'http://192.0.2.7', 'c', 's', 0);
             INSERT INTO oidc_links (provider_id, subject, user_id) VALUES (1, 'alex-sub', 2);
             INSERT INTO settings (key, value) VALUES ('password_login', 'off');",
        ).unwrap();
        let refused = set("new").await.err().unwrap();
        assert_eq!((refused.0, refused.1.as_str()), (StatusCode::CONFLICT, PASSWORDS_OFF));
        assert_eq!(password(&app), "");
        // On again: set, and the stale session is signed out.
        app.db.lock().unwrap().execute("DELETE FROM settings WHERE key = 'password_login'", []).unwrap();
        let ok = set("new").await.unwrap();
        assert_eq!(ok.0["signed_out"], 1);
        assert!(!password(&app).is_empty());
    }
}
