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
