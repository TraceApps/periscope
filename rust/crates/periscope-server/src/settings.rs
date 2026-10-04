//! The server's own settings (admins): its name, and how it's set up,
//! which the environment decides and this only shows.

use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};
use crate::devices::base_url;

/// What the server is called, where people see it: signing in, invites,
/// install pages, and the app's list. None until an admin names it.
pub fn name(db: &Connection) -> Option<String> {
    db.query_row("SELECT value FROM settings WHERE key = 'name'", [], |r| r.get(0))
        .optional()
        .ok()
        .flatten()
}

/// Whether new passwords must be hard to guess (Security, below), or only
/// at least 10 characters.
pub fn strong_passwords(db: &Connection) -> bool {
    db.query_row("SELECT value FROM settings WHERE key = 'password_policy'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_some_and(|v| v == "strong")
}

pub async fn get(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let (name, strong, people, devices, pictures) = {
        let db = app.db.lock().unwrap();
        let count = |table: &str| -> rusqlite::Result<i64> {
            db.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get(0))
        };
        (name(&db), strong_passwords(&db), count("users")?, count("devices")?, crate::pictures::enabled(&db))
    };
    let data_size = std::fs::read_dir(&app.data_dir)
        .map(|d| d.flatten().filter_map(|e| e.metadata().ok()).map(|m| m.len()).sum::<u64>())
        .unwrap_or(0);
    Ok(Json(json!({
        "name": name,
        "password_policy": if strong { "strong" } else { "standard" },
        "computer_pictures": pictures,
        "web_terminal": crate::gateway::enabled(&app),
        "web_terminal_locked": crate::gateway::env_choice().is_some(),
        "version": env!("CARGO_PKG_VERSION"),
        "address": base_url(&app, &headers),
        "public_url": app.public_url,
        "relay": app.relay.as_ref().filter(|_| !crate::connect::relay_off(&app)).map(|r| json!({
            "port": r.port,
            "address": app.relay_address,
            "only": app.relay_only,
        })),
        "data": { "folder": app.data_dir.display().to_string(), "size": data_size },
        "agents_folder": app.agents_dir.display().to_string(),
        "people": people,
        "devices": devices,
    })))
}

#[derive(Deserialize)]
pub struct Change {
    name: Option<String>,
    password_policy: Option<String>,
    computer_pictures: Option<bool>,
    web_terminal: Option<bool>,
}

pub async fn set(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(c): Json<Change>,
) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let db = app.db.lock().unwrap();
    let name_before = name(&db);
    let policy_before = if strong_passwords(&db) { "strong" } else { "standard" };
    if let Some(name) = &c.name {
        let name = name.trim();
        if name.chars().count() > 60 {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name up to 60 characters."));
        }
        if name.is_empty() {
            db.execute("DELETE FROM settings WHERE key = 'name'", [])?;
        } else {
            db.execute(
                "INSERT INTO settings (key, value) VALUES ('name', ?1)
                 ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                params![name],
            )?;
        }
        activity::record(&db, Actor::User(&user), "server_renamed", None, json!({ "to": name, "from": name_before.clone().unwrap_or_default() }), &ip);
    }
    if let Some(policy) = &c.password_policy {
        if policy != "standard" && policy != "strong" {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "Password Policy must be Standard or Strong."));
        }
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('password_policy', ?1)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![policy],
        )?;
        activity::record(&db, Actor::User(&user), "password_policy", None, json!({ "policy": policy, "from": policy_before }), &ip);
    }
    if let Some(on) = c.web_terminal {
        if crate::gateway::env_choice().is_some() {
            return Err(ApiError::new(StatusCode::CONFLICT, "PERISCOPE_WEB_TERMINAL sets this; change it there."));
        }
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('web_terminal', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![if on { "on" } else { "off" }],
        )?;
        activity::record(&db, Actor::User(&user), if on { "web_terminal_on" } else { "web_terminal_off" }, None, json!({}), &ip);
    }
    if let Some(on) = c.computer_pictures {
        let before = crate::pictures::enabled(&db);
        crate::pictures::set_enabled(&db, on)?;
        if before != on {
            activity::record(&db, Actor::User(&user), if on { "pictures_on" } else { "pictures_off" }, None, json!({}), &ip);
        }
    }
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod version_tests {
    /// The app, the agent, the server and its web console carry one version
    /// (tool/set_version.sh); a hand edit to one of them shows up here.
    #[test]
    fn every_part_carries_one_version() {
        let version = env!("CARGO_PKG_VERSION");
        let root = concat!(env!("CARGO_MANIFEST_DIR"), "/../../..");
        let pubspec = std::fs::read_to_string(format!("{root}/pubspec.yaml")).unwrap();
        assert!(pubspec.lines().any(|l| l.starts_with(&format!("version: {version}+"))), "pubspec.yaml is not {version}");
        let web = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/web/package.json")).unwrap();
        assert!(web.contains(&format!("\"version\": \"{version}\"")), "web/package.json is not {version}");
    }
}
