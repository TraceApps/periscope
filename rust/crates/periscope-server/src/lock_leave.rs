//! Lock on Disconnect, from a computer's page: whether the computer locks
//! its session when the last viewer controlling it leaves, as its default
//! (each session can change it for itself from its menu). The agent keeps
//! it, as it keeps connection notices, and says it in what it can do
//! (About::lock_on_disconnect); its locking is in Activity (agents.rs).
//! For whoever manages the computer, never a help session's.

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};

#[derive(Deserialize)]
pub struct Set {
    on: bool,
}

pub async fn set(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(c): Json<Set>,
) -> ApiResult<Json<Value>> {
    let name: String = {
        let db = app.db.lock().unwrap();
        crate::devices::manageable(&db, &user, id)?;
        let (name, temporary): (String, bool) = db.query_row("SELECT name, temporary FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?;
        // The person being helped is at the computer.
        if temporary {
            return Err(ApiError::new(StatusCode::CONFLICT, "A help session never locks the computer."));
        }
        name
    };
    {
        let agents = app.agents.lock().unwrap();
        let Some(live) = agents.get(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline. It can be changed when it's online.")));
        };
        let _ = live.tx.send(json!({ "type": "lock_on_disconnect", "on": c.on, "by": user.name }).to_string());
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "lock_on_disconnect", Some((id, &name)), json!({ "on": c.on }), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn person(id: i64, role: &str) -> User {
        User { id, name: format!("P{id}"), username: format!("p{id}"), role: role.into(), two_step: false }
    }

    #[tokio::test]
    async fn only_its_owner_or_an_admin_sets_it_and_never_for_a_help_session() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-lock-leave-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0), (3, 'Kim', 'kim', 'x', 'member', 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'Desk', 2, '', 'ask', 'f7', 's', 0, 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (8, 'Helped', 2, '', 'ask', 'f8', 's', 0, 0, 1);
             INSERT INTO device_shares (device_id, user_id) VALUES (7, 3);",
        ).unwrap();
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let (helped, mut told_helped) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(8, helped);
        let set_as = |who: User, id: i64, on: bool| set(State(app.clone()), who, ClientIp::default(), Path(id), Json(Set { on }));
        // Shared with Kim, but not hers to manage: as if it weren't there.
        assert_eq!(set_as(person(3, "member"), 7, true).await.err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        assert!(told.try_recv().is_err(), "nothing sent");
        // Its owner and an admin: sent to the computer, in Activity.
        let _ = set_as(person(2, "member"), 7, true).await.unwrap();
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!((m["type"].as_str(), m["on"].as_bool()), (Some("lock_on_disconnect"), Some(true)));
        let _ = set_as(person(1, "admin"), 7, false).await.unwrap();
        assert!(told.try_recv().is_ok());
        let kinds: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'lock_on_disconnect'", [], |r| r.get(0)).unwrap();
        assert_eq!(kinds, 2);
        // A help session: never.
        assert_eq!(set_as(person(2, "member"), 8, true).await.err().map(|e| e.0), Some(StatusCode::CONFLICT));
        assert!(told_helped.try_recv().is_err());
        // Offline: says so.
        app.agents.lock().unwrap().remove(&7);
        assert_eq!(set_as(person(2, "member"), 7, true).await.err().map(|e| e.0), Some(StatusCode::CONFLICT));
    }
}
