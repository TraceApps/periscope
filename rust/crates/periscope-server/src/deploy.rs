//! Deploying (admins): deploy keys, which add any number of computers from
//! one command (for a script, or a fleet), and keeping every computer's
//! agent on the server's build.
//!
//! The server's builds are the files in PERISCOPE_AGENTS, one per
//! architecture. Each agent says which build it runs (its checksum); one
//! that differs from the server's is offered the server's, which it
//! downloads, checks, and swaps in when nobody's connected (the agent's
//! update.rs).

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode};
use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};
use crate::devices::{base_url, readable_token};

/// The platforms there are builds for: a Linux processor, or Windows. Each
/// is a key a computer's agent is matched to (see [platform]) and has its
/// own file.
pub const ARCHES: [&str; 3] = ["x86_64", "aarch64", "windows-x64"];

/// The Windows build's platform key.
pub const WINDOWS: &str = "windows-x64";

/// The Windows build (one file, x86-64).
pub const WINDOWS_FILE: &str = "periscope-agent-windows-x64.exe";

/// The Periscope app for Android, for a phone being helped: the help page
/// downloads it from here (it's in the agents folder too, but no computer
/// runs it, so it isn't one of [ARCHES]).
pub const ANDROID: &str = "android";
pub const ANDROID_FILE: &str = "periscope-android.apk";

pub fn build_file(platform: &str) -> String {
    if platform == WINDOWS {
        WINDOWS_FILE.to_owned()
    } else if platform == ANDROID {
        ANDROID_FILE.to_owned()
    } else {
        format!("periscope-agent-linux-{platform}")
    }
}

/// Which build a computer's agent is for, from what it says it is (its
/// About): Windows has its own, and the rest go by processor. Windows
/// reports x86_64 just as Linux does, so the processor alone isn't enough.
pub fn platform(about: &Value) -> String {
    if about["id"].as_str() == Some("windows") {
        WINDOWS.to_owned()
    } else {
        about["arch"].as_str().unwrap_or("").to_owned()
    }
}

/// How a platform reads on the Deploy page.
pub fn platform_label(platform: &str) -> &'static str {
    match platform {
        "x86_64" => "Linux x86_64",
        "aarch64" => "Linux aarch64",
        WINDOWS => "Windows x64",
        ANDROID => "Android App",
        _ => "Unknown",
    }
}

/// A build on the server.
#[derive(Clone)]
pub struct Build {
    pub sha256: String,
    pub size: u64,
    pub modified: i64,
}

/// Checksums, worked out once per file as it is (its size and time).
#[derive(Default)]
pub struct Builds(Mutex<HashMap<String, (u64, SystemTime, String)>>);

impl Builds {
    /// The server's build for [arch], if it has one.
    pub fn get(&self, app: &App, arch: &str) -> Option<Build> {
        let path = app.agents_dir.join(build_file(arch));
        let meta = std::fs::metadata(&path).ok()?;
        let modified = meta.modified().ok()?;
        let mut cache = self.0.lock().unwrap();
        let sha256 = match cache.get(arch) {
            Some((size, when, sha)) if *size == meta.len() && *when == modified => sha.clone(),
            _ => {
                let bytes = std::fs::read(&path).ok()?;
                let sha: String = Sha256::digest(&bytes).iter().map(|b| format!("{b:02x}")).collect();
                cache.insert(arch.to_owned(), (meta.len(), modified, sha.clone()));
                sha
            }
        };
        Some(Build {
            sha256,
            size: meta.len(),
            modified: modified
                .duration_since(SystemTime::UNIX_EPOCH)
                .map_or(0, |d| d.as_secs() as i64),
        })
    }
}

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."))
    }
}

/// Where each computer's agent stands against the server's build.
pub(crate) fn agent_state(build: Option<&Build>, running: Option<&str>) -> &'static str {
    match (build, running) {
        (_, None) => "unknown",
        (None, Some(_)) => "no-build",
        (Some(b), Some(r)) if b.sha256.eq_ignore_ascii_case(r) => "current",
        (Some(_), Some(_)) => "behind",
    }
}

/// The builds, every computer's agent, and the deploy keys.
pub async fn overview(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let base = base_url(&app, &headers);
    let builds: HashMap<&str, Option<Build>> = ARCHES.iter().map(|a| (*a, app.builds.get(&app, a))).collect();
    let live: HashMap<i64, bool> = app
        .agents
        .lock()
        .unwrap()
        .iter()
        .map(|(id, a)| (*id, a.viewer.is_some()))
        .collect();
    let db = app.db.lock().unwrap();
    let devices = db
        .prepare("SELECT id, name, about, agent FROM devices WHERE NOT temporary ORDER BY name COLLATE NOCASE")?
        .query_map([], |r| {
            let id: i64 = r.get(0)?;
            let about: Value = serde_json::from_str(&r.get::<_, String>(2)?).unwrap_or(Value::Null);
            let agent: Value = serde_json::from_str(&r.get::<_, String>(3)?).unwrap_or(Value::Null);
            let arch = platform(&about);
            let running = agent["build"].as_str().filter(|b| !b.is_empty()).map(str::to_owned);
            let build = builds.get(arch.as_str()).and_then(Option::as_ref);
            Ok(json!({
                "id": id,
                "name": r.get::<_, String>(1)?,
                "arch": arch,
                "label": platform_label(&arch),
                "system": about["name"],
                "os": about["id"],
                "version": agent["version"],
                "build": running,
                "state": agent_state(build, running.as_deref()),
                "online": live.contains_key(&id),
                "in_use": live.get(&id).copied().unwrap_or(false),
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let keys = db
        .prepare(
            "SELECT k.token, k.name, u.name, k.grp, k.access, k.created, k.expires, k.max_uses, k.uses, k.revoked
             FROM deploy_keys k JOIN users u ON u.id = k.owner_id ORDER BY k.created DESC",
        )?
        .query_map([], |r| {
            let token: String = r.get(0)?;
            Ok(json!({
                "token": token,
                "name": r.get::<_, String>(1)?,
                "owner": r.get::<_, String>(2)?,
                "group": r.get::<_, String>(3)?,
                "access": r.get::<_, String>(4)?,
                "created": r.get::<_, i64>(5)?,
                "expires": r.get::<_, Option<i64>>(6)?,
                "max_uses": r.get::<_, Option<i64>>(7)?,
                "uses": r.get::<_, i64>(8)?,
                "revoked": r.get::<_, Option<i64>>(9)?.is_some(),
                "url": format!("{base}/join/{token}"),
                "command": format!("curl -fsSL {base}/join/{token}/install.sh | sh"),
                "windows_command": format!("irm {base}/join/{token}/install.ps1 | iex"),
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    // And the Android app, for phones being helped, listed the same way.
    let android = app.builds.get(&app, ANDROID);
    let builds: Vec<Value> = ARCHES
        .iter()
        .chain([&ANDROID])
        .map(|a| match if *a == ANDROID { &android } else { &builds[a] } {
            Some(b) => json!({ "arch": a, "label": platform_label(a), "file": build_file(a), "sha256": b.sha256, "size": b.size, "modified": b.modified }),
            None => json!({ "arch": a, "label": platform_label(a), "file": build_file(a), "sha256": null }),
        })
        .collect();
    Ok(Json(json!({ "builds": builds, "devices": devices, "keys": keys })))
}

#[derive(Deserialize)]
pub struct NewKey {
    name: String,
    group: String,
    access: String,
    /// How many computers it may add; none for no limit.
    max_uses: Option<i64>,
    /// How many days it works; none for until turned off.
    days: Option<i64>,
}

pub async fn new_key(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(k): Json<NewKey>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let name = k.name.trim();
    if name.is_empty() || name.chars().count() > 60 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name for it, up to 60 characters."));
    }
    if k.access != "unattended" && k.access != "ask" {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Access must be Connect Right Away or Ask Every Time."));
    }
    if k.max_uses.is_some_and(|m| m < 1) || k.days.is_some_and(|d| d < 1) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A limit and a number of days are 1 or more."));
    }
    let group = if k.group.trim().is_empty() { "Home" } else { k.group.trim() };
    let token = readable_token(4);
    let expires = k.days.map(|d| now() + d * 86_400);
    let db = app.db.lock().unwrap();
    db.execute(
        "INSERT INTO deploy_keys (token, name, owner_id, grp, access, created, expires, max_uses)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
        params![token, name, user.id, group, k.access, now(), expires, k.max_uses],
    )?;
    activity::record(&db, Actor::User(&user), "deploy_key_made", None, json!({ "name": name, "group": group }), &ip);
    let base = base_url(&app, &headers);
    Ok(Json(json!({
        "token": token,
        "url": format!("{base}/join/{token}"),
        "command": format!("curl -fsSL {base}/join/{token}/install.sh | sh"),
        "windows_command": format!("irm {base}/join/{token}/install.ps1 | iex"),
    })))
}

/// Turns a deploy key off, for good: computers it added stay.
pub async fn revoke_key(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(token): Path<String>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let db = app.db.lock().unwrap();
    let name: Option<String> = db
        .query_row(
            "UPDATE deploy_keys SET revoked = ?1 WHERE token = ?2 AND revoked IS NULL RETURNING name",
            params![now(), token],
            |r| r.get(0),
        )
        .ok();
    if let Some(name) = name {
        activity::record(&db, Actor::User(&user), "deploy_key_revoked", None, json!({ "name": name }), &ip);
    }
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
pub struct Update {
    /// These computers; none for every one that's behind.
    devices: Option<Vec<i64>>,
}

/// Tells computers whose agent isn't the server's build to update. They
/// do once nobody's connected to them.
pub async fn update(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(u): Json<Update>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let rows: Vec<(i64, String, String, String)> = {
        let db = app.db.lock().unwrap();
        db.prepare("SELECT id, name, about, agent FROM devices WHERE NOT temporary")?
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))?
            .collect::<Result<Vec<_>, _>>()?
    };
    let mut sent = Vec::new();
    for (id, name, about, agent) in rows {
        if u.devices.as_ref().is_some_and(|only| !only.contains(&id)) {
            continue;
        }
        let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
        let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
        let arch = platform(&about);
        let arch = arch.as_str();
        let Some(build) = app.builds.get(&app, arch) else { continue };
        if agent_state(Some(&build), agent["build"].as_str()) != "behind" {
            continue;
        }
        let message = json!({ "type": "update", "path": format!("/downloads/{}", build_file(arch)), "sha256": build.sha256 });
        let told = app
            .agents
            .lock()
            .unwrap()
            .get(&id)
            .is_some_and(|a| a.tx.send(message.to_string()).is_ok());
        if told {
            if let Some(a) = app.agents.lock().unwrap().get_mut(&id) {
                a.sent_update();
            }
            sent.push((id, name));
        }
    }
    let db = app.db.lock().unwrap();
    for (id, name) in &sent {
        activity::record(&db, Actor::User(&user), "agent_update", Some((*id, name)), json!({}), &ip);
    }
    Ok(Json(json!({ "sent": sent.len() })))
}

/// Tells one computer to update, and says what happened, for a bulk
/// action (see devices::bulk): it needs an admin, a build for its
/// processor, and its agent behind and online.
pub async fn update_one(app: &Arc<App>, user: &User, ip: &ClientIp, id: i64) -> ApiResult<String> {
    admin_only(user)?;
    let (name, about, agent): (String, String, String) = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT name, about, agent FROM devices WHERE id = ?1 AND NOT temporary", params![id], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?))
        })?;
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
    let arch = platform(&about);
    let arch = arch.as_str();
    let Some(build) = app.builds.get(app, arch) else {
        return Err(ApiError::new(StatusCode::CONFLICT, "The server has no build for this computer."));
    };
    if agent_state(Some(&build), agent["build"].as_str()) != "behind" {
        return Err(ApiError::new(StatusCode::CONFLICT, "Its agent is up to date already."));
    }
    let message = json!({ "type": "update", "path": format!("/downloads/{}", build_file(arch)), "sha256": build.sha256 });
    let told = app.agents.lock().unwrap().get_mut(&id).is_some_and(|a| {
        a.sent_update();
        a.tx.send(message.to_string()).is_ok()
    });
    if !told {
        return Err(ApiError::new(StatusCode::CONFLICT, "It's offline, so it can't be told."));
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(user), "agent_update", Some((id, &name)), json!({}), ip);
    Ok("Told to update when nobody's connected.".to_owned())
}

#[cfg(test)]
mod platform_tests {
    use super::*;

    #[test]
    fn windows_is_its_own_platform_even_though_it_says_x86_64() {
        assert_eq!(platform(&json!({ "id": "windows", "arch": "x86_64" })), WINDOWS);
        assert_eq!(platform(&json!({ "id": "arch", "arch": "x86_64" })), "x86_64");
        assert_eq!(platform(&json!({ "id": "debian", "arch": "aarch64" })), "aarch64");
        assert_eq!(build_file(WINDOWS), "periscope-agent-windows-x64.exe");
        assert_eq!(build_file("aarch64"), "periscope-agent-linux-aarch64");
        assert!(ARCHES.iter().all(|a| build_file(a) != "periscope-agent-linux-windows-x64"));
    }
}
