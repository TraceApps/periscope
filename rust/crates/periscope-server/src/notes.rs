//! Leave a Note: a short note for whoever uses a computer, shown on a card
//! there once nobody's viewing it, and dismissed with Got It (the agent's
//! notes.rs). Left from the computer's page or a session's More, by anyone
//! who may connect to it (never a share link's guest, who has no sign-in
//! here); kept here whether the computer is online or not, and sent to its
//! agent whenever it's there and can show one (About::notes).
//!
//! The agent always gets the whole set still to be read
//! (`{"type":"notes","notes":[{id,from,text,at}]}`): on every hello, and
//! whenever one is left or deleted, so one deleted here goes there too,
//! even from the card. It answers `{"type":"note_status","id":N,
//! "state":"delivered"|"read"}`, for the page's Notes Left list and
//! Activity ("{host}: note read").
//!
//! Deleted by whoever left it, the computer's owner or an admin, while it
//! hasn't been read. One never delivered goes after [EXPIRE_AFTER].

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

/// The longest a note may be, in characters (the agent's cap too).
pub const MOST: usize = 2000;

/// A note never delivered (the computer never came back, or its agent
/// can't show one) goes after this.
pub const EXPIRE_AFTER: i64 = 30 * 86_400;

/// How many notes the page lists.
const LISTED: i64 = 10;

#[derive(Deserialize)]
pub struct Leave {
    text: String,
}

/// What the computer's agent says it can do with notes: "ok", "cant" (no
/// desktop to show one on), or "update" (from before notes).
fn agent_can(about: &str) -> &'static str {
    let about: Value = serde_json::from_str(about).unwrap_or(Value::Null);
    match about["notes"].as_bool() {
        Some(true) => "ok",
        Some(false) => "cant",
        None => "update",
    }
}

/// Notes never delivered for too long: gone.
fn expire(db: &rusqlite::Connection, at: i64) {
    let _ = db.execute("DELETE FROM notes WHERE delivered_at IS NULL AND created < ?1", params![at - EXPIRE_AFTER]);
}

/// The notes still to be read on [id], as its agent takes them.
fn unread(db: &rusqlite::Connection, id: i64) -> rusqlite::Result<Vec<Value>> {
    let mut q = db.prepare("SELECT id, from_name, text, created FROM notes WHERE device_id = ?1 AND read_at IS NULL ORDER BY created, id")?;
    let rows = q.query_map(params![id], |r| {
        Ok(json!({ "id": r.get::<_, i64>(0)?, "from": r.get::<_, String>(1)?, "text": r.get::<_, String>(2)?, "at": r.get::<_, i64>(3)? }))
    })?;
    rows.collect()
}

/// Sends computer [id] its notes, when it's online and can show them.
pub(crate) fn push(app: &App, id: i64) {
    let notes = {
        let db = app.db.lock().unwrap();
        expire(&db, now());
        let about: String = db.query_row("SELECT about FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
        if agent_can(&about) != "ok" {
            return;
        }
        match unread(&db, id) {
            Ok(n) => n,
            Err(e) => {
                crate::log_line!("couldn't read device #{id}'s notes: {e}");
                return;
            }
        }
    };
    if let Some(live) = app.agents.lock().unwrap().get(&id) {
        let _ = live.tx.send(json!({ "type": "notes", "notes": notes }).to_string());
    }
}

/// The agent's word on one of its notes (agents.rs).
pub(crate) fn status(app: &App, id: i64, m: &Value) {
    let Some(note) = m["id"].as_i64() else { return };
    let at = now();
    let db = app.db.lock().unwrap();
    match m["state"].as_str() {
        Some("delivered") => {
            let _ = db.execute("UPDATE notes SET delivered_at = ?1 WHERE id = ?2 AND device_id = ?3 AND delivered_at IS NULL", params![at, note, id]);
        }
        Some("read") => {
            let read = db
                .execute("UPDATE notes SET read_at = ?1, delivered_at = COALESCE(delivered_at, ?1) WHERE id = ?2 AND device_id = ?3 AND read_at IS NULL", params![at, note, id])
                .unwrap_or(0);
            if read > 0 {
                let (name, from): (String, String) = db
                    .query_row("SELECT d.name, n.from_name FROM devices d JOIN notes n ON n.device_id = d.id WHERE n.id = ?1", params![note], |r| Ok((r.get(0)?, r.get(1)?)))
                    .unwrap_or_default();
                activity::record(&db, Actor::Nobody, "note_read", Some((id, &name)), json!({ "from": from }), &ClientIp::default());
            }
        }
        _ => {}
    }
}

/// Leave a note for whoever uses computer [id].
pub async fn leave(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>, Json(l): Json<Leave>) -> ApiResult<Json<Value>> {
    let (name, _, _) = crate::connect::reachable(&app, &user, id)?;
    let text = l.text.trim().replace("\r\n", "\n");
    if text.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Write a note first."));
    }
    if text.chars().count() > MOST {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, format!("A note can be up to {MOST} characters.")));
    }
    let note = {
        let db = app.db.lock().unwrap();
        // A help session's computer: its notes would go with the session.
        let temporary: bool = db.query_row("SELECT temporary FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or(false);
        if temporary {
            return Err(ApiError::new(StatusCode::CONFLICT, "A help session never takes notes."));
        }
        db.execute(
            "INSERT INTO notes (device_id, from_id, from_name, text, created) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![id, user.id, user.name, text, now()],
        )?;
        let note = db.last_insert_rowid();
        activity::record(&db, Actor::User(&user), "note_left", Some((id, &name)), json!({}), &ip);
        note
    };
    push(&app, id);
    Ok(Json(json!({ "ok": true, "id": note })))
}

/// The notes left on [id] that [user] may see: everyone's for its owner
/// or an admin, their own for anyone else. Newest first, the last few.
pub async fn list(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    crate::connect::reachable(&app, &user, id)?;
    let db = app.db.lock().unwrap();
    expire(&db, now());
    let manager = crate::devices::manageable(&db, &user, id).is_ok();
    let about: String = db.query_row("SELECT about FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
    let mut q = db.prepare(
        "SELECT id, from_id, from_name, text, created, delivered_at, read_at FROM notes
         WHERE device_id = ?1 AND (?2 OR from_id = ?3) ORDER BY created DESC, id DESC LIMIT ?4",
    )?;
    let notes = q
        .query_map(params![id, manager, user.id, LISTED], |r| {
            let mine = r.get::<_, Option<i64>>(1)? == Some(user.id);
            let read = r.get::<_, Option<i64>>(6)?;
            Ok(json!({
                "id": r.get::<_, i64>(0)?,
                "from": r.get::<_, String>(2)?,
                "mine": mine,
                "text": r.get::<_, String>(3)?,
                "created": r.get::<_, i64>(4)?,
                "delivered_at": r.get::<_, Option<i64>>(5)?,
                "read_at": read,
                "can_delete": read.is_none() && (mine || manager),
            }))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Json(json!({ "notes": notes, "agent": agent_can(&about), "most": MOST })))
}

/// Deletes note [note] on [id], unread, by whoever left it, the
/// computer's owner or an admin; gone at the computer too.
pub async fn withdraw(State(app): State<Arc<App>>, user: User, Path((id, note)): Path<(i64, i64)>) -> ApiResult<Json<Value>> {
    crate::connect::reachable(&app, &user, id)?;
    {
        let db = app.db.lock().unwrap();
        let found: Option<(Option<i64>, Option<i64>)> =
            db.query_row("SELECT from_id, read_at FROM notes WHERE id = ?1 AND device_id = ?2", params![note, id], |r| Ok((r.get(0)?, r.get(1)?))).optional()?;
        let Some((from, read)) = found else {
            return Err(ApiError::new(StatusCode::NOT_FOUND, "That note isn't there."));
        };
        if from != Some(user.id) && crate::devices::manageable(&db, &user, id).is_err() {
            return Err(ApiError::new(StatusCode::FORBIDDEN, "Only whoever left it, the computer's owner or an admin can delete it."));
        }
        if read.is_some() {
            return Err(ApiError::new(StatusCode::CONFLICT, "It's been read already."));
        }
        db.execute("DELETE FROM notes WHERE id = ?1", params![note])?;
    }
    push(&app, id);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn person(id: i64, role: &str) -> User {
        User { id, name: format!("P{id}"), username: format!("p{id}"), role: role.into(), two_step: false }
    }

    fn app(tag: &str) -> Arc<App> {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-notes-{tag}-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0), (3, 'Kim', 'kim', 'x', 'member', 0), (4, 'Lee', 'lee', 'x', 'member', 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, about) VALUES (7, 'Desk', 2, '', 'ask', 'f7', 's', 0, 0, '{\"notes\":true}');
             INSERT INTO device_shares (device_id, user_id) VALUES (7, 3);",
        ).unwrap();
        app
    }

    async fn leave_as(app: &Arc<App>, who: User, text: &str) -> ApiResult<Json<Value>> {
        leave(State(app.clone()), who, ClientIp::default(), Path(7), Json(Leave { text: text.into() })).await
    }

    /// Anyone who may connect leaves one (someone it isn't shared with
    /// can't, as if it weren't there); empty or too long is said; it's in
    /// Activity, and the computer gets it at once when it's online.
    #[tokio::test]
    async fn who_may_leave_one_and_what_it_may_be() {
        let app = app("leave");
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        assert_eq!(leave_as(&app, person(4, "member"), "hi").await.err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        assert_eq!(leave_as(&app, person(3, "member"), "   ").await.err().map(|e| e.0), Some(StatusCode::BAD_REQUEST));
        let long = leave_as(&app, person(3, "member"), &"x".repeat(MOST + 1)).await.err().unwrap();
        assert_eq!((long.0, long.1.as_str()), (StatusCode::BAD_REQUEST, "A note can be up to 2000 characters."));
        assert!(told.try_recv().is_err(), "nothing sent");
        let _ = leave_as(&app, person(3, "member"), &"y".repeat(MOST)).await.unwrap();
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!(m["type"], "notes");
        assert_eq!((m["notes"][0]["from"].as_str(), m["notes"][0]["text"].as_str().map(str::len)), (Some("P3"), Some(MOST)));
        let kinds: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'note_left' AND device_id = 7", [], |r| r.get(0)).unwrap();
        assert_eq!(kinds, 1);        // Never on a help session's computer: its notes would go with it.
        app.db.lock().unwrap().execute("UPDATE devices SET temporary = 1 WHERE id = 7", []).unwrap();
        let helped = leave_as(&app, person(2, "member"), "hi").await.err().unwrap();
        assert_eq!((helped.0, helped.1.as_str()), (StatusCode::CONFLICT, "A help session never takes notes."));
    }

    /// Kept for a computer that's offline (and one whose agent can't take
    /// notes), sent when it says hello; delivered and read as it says;
    /// read in Activity once.
    #[tokio::test]
    async fn kept_until_the_computer_comes_and_followed_there() {
        let app = app("offline");
        let Json(left) = leave_as(&app, person(2, "member"), "Printer's updated.").await.unwrap();
        let note = left["id"].as_i64().unwrap();
        // Its agent from before notes: kept, not sent, and the page says so.
        app.db.lock().unwrap().execute("UPDATE devices SET about = '{}' WHERE id = 7", []).unwrap();
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        push(&app, 7);
        assert!(told.try_recv().is_err());
        let Json(l) = list(State(app.clone()), person(2, "member"), Path(7)).await.unwrap();
        assert_eq!((l["agent"].as_str(), l["notes"][0]["delivered_at"].is_null()), (Some("update"), true));
        // Updated: sent.
        app.db.lock().unwrap().execute("UPDATE devices SET about = '{\"notes\":true}' WHERE id = 7", []).unwrap();
        push(&app, 7);
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!(m["notes"][0]["id"].as_i64(), Some(note));
        status(&app, 7, &json!({ "type": "note_status", "id": note, "state": "delivered" }));
        status(&app, 7, &json!({ "type": "note_status", "id": note, "state": "read" }));
        status(&app, 7, &json!({ "type": "note_status", "id": note, "state": "read" }));
        // Another computer's word on it changes nothing.
        status(&app, 8, &json!({ "type": "note_status", "id": note, "state": "delivered" }));
        let Json(l) = list(State(app.clone()), person(2, "member"), Path(7)).await.unwrap();
        let n = &l["notes"][0];
        assert!(n["delivered_at"].is_i64() && n["read_at"].is_i64());
        assert_eq!(n["can_delete"], false, "read: kept as it is");
        let reads: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'note_read'", [], |r| r.get(0)).unwrap();
        assert_eq!(reads, 1);
        // Read: not sent again.
        push(&app, 7);
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!(m["notes"].as_array().map(Vec::len), Some(0));
    }

    /// Delete: only whoever left it, the owner or an admin, while unread;
    /// the computer's told. Each sees their own; the owner and admins see
    /// all. Never delivered for 30 days: gone.
    #[tokio::test]
    async fn who_sees_and_deletes_and_expiry() {
        let app = app("delete");
        let Json(kim) = leave_as(&app, person(3, "member"), "From Kim").await.unwrap();
        let Json(sam) = leave_as(&app, person(2, "member"), "From Sam").await.unwrap();
        let (kim, sam) = (kim["id"].as_i64().unwrap(), sam["id"].as_i64().unwrap());
        let seen = |who: User| {
            let app = app.clone();
            async move { list(State(app), who, Path(7)).await.unwrap().0["notes"].as_array().unwrap().iter().map(|n| n["id"].as_i64().unwrap()).collect::<Vec<_>>() }
        };
        assert_eq!(seen(person(3, "member")).await, vec![kim]);
        assert_eq!(seen(person(2, "member")).await.len(), 2);
        assert_eq!(seen(person(1, "admin")).await.len(), 2);
        let del = |who: User, note: i64| withdraw(State(app.clone()), who, Path((7, note)));
        // Kim can't delete Sam's (it isn't hers, and she doesn't manage it).
        assert_eq!(del(person(3, "member"), sam).await.err().map(|e| e.0), Some(StatusCode::FORBIDDEN));
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        // The owner deletes Kim's: the computer gets the rest.
        let _ = del(person(2, "member"), kim).await.unwrap();
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!(m["notes"].as_array().unwrap().iter().map(|n| n["id"].as_i64().unwrap()).collect::<Vec<_>>(), vec![sam]);
        assert_eq!(del(person(2, "member"), kim).await.err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        // Read: can't be deleted.
        status(&app, 7, &json!({ "id": sam, "state": "read" }));
        assert_eq!(del(person(1, "admin"), sam).await.err().map(|e| e.0), Some(StatusCode::CONFLICT));
        // Never delivered for 30 days: gone; delivered, kept.
        let Json(old) = leave_as(&app, person(2, "member"), "Old").await.unwrap();
        app.db.lock().unwrap().execute("UPDATE notes SET created = ?1 WHERE id = ?2", params![now() - EXPIRE_AFTER - 1, old["id"].as_i64().unwrap()]).unwrap();
        assert_eq!(seen(person(2, "member")).await, vec![sam]);
        // A note left after the newest was deleted gets an id of its own:
        // an agent still holding the deleted one mustn't take it for that.
        let Json(last) = leave_as(&app, person(2, "member"), "Last").await.unwrap();
        let Json(after) = leave_as(&app, person(2, "member"), "After").await.unwrap();
        let last = last["id"].as_i64().unwrap();
        let _ = del(person(2, "member"), after["id"].as_i64().unwrap()).await.unwrap();
        let Json(again) = leave_as(&app, person(2, "member"), "Again").await.unwrap();
        assert!(again["id"].as_i64().unwrap() > last + 1);
    }
}
