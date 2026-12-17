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

/// Whether a computer's owner and admins may block its keyboard and mouse
/// while they help (Block Input, see the agent's block.rs): on until an
/// admin turns it off.
pub fn block_input(db: &rusqlite::Connection) -> bool {
    db.query_row("SELECT value FROM settings WHERE key = 'block_input'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_none_or(|v| v != "off")
}

/// Whether a computer's owner and admins may turn on Privacy Mode (the
/// agent's privacy.rs): on until an admin turns it off.
pub fn privacy_mode(db: &rusqlite::Connection) -> bool {
    db.query_row("SELECT value FROM settings WHERE key = 'privacy_mode'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_none_or(|v| v != "off")
}

pub async fn get(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    // An admin's own browser says where this server is reached: mailed links
    // go there when no public address is configured. The first one seen is
    // kept (saving the Email settings sets it afresh), so opening Server
    // from the server's own machine later doesn't point emails at localhost.
    if app.public_url.is_none() {
        let db = app.db.lock().unwrap();
        if crate::devices::mail_base(None, &db).is_none() {
            crate::devices::remember_admin_address(&db, &base_url(&app, &headers));
        }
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
        "block_input": block_input(&app.db.lock().unwrap()),
        "privacy_mode": privacy_mode(&app.db.lock().unwrap()),
        "run_command": crate::commands::enabled(&app.db.lock().unwrap()),
        // Record Sessions (recordings.rs): on or off, how long they're
        // kept, the most space they take, and what they take now.
        "record_sessions": crate::recordings::enabled(&app.db.lock().unwrap()),
        "recordings": {
            "keep_days": crate::recordings::keep_days(&app.db.lock().unwrap()),
            "most_gb": crate::recordings::most_gb(&app.db.lock().unwrap()),
            "used": crate::recordings::used(&app.db.lock().unwrap()),
            "folder": crate::recordings::dir(&app).display().to_string(),
        },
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

/// What everything the server's image ships is licensed under, for the web
/// console's Licenses (gathered by tool/rust_licenses.py), for anyone
/// signed in (the exact versions say a lot about a server to a stranger).
pub async fn licenses(_user: User, headers: HeaderMap) -> axum::response::Response {
    licenses_for(&headers)
}

const LICENSES: &[u8] = include_bytes!("../licenses.json.gz");

/// Whether [headers] take gzip: named with a q above 0, or `*` above 0
/// without gzip turned down by name.
fn takes_gzip(headers: &HeaderMap) -> bool {
    let mut star = false;
    for part in headers.get_all(axum::http::header::ACCEPT_ENCODING).iter().filter_map(|v| v.to_str().ok()).flat_map(|v| v.split(',')) {
        let mut bits = part.split(';');
        let name = bits.next().unwrap_or("").trim();
        let q = bits
            .filter_map(|b| b.trim().strip_prefix("q="))
            .find_map(|q| q.trim().parse::<f32>().ok())
            .unwrap_or(1.0);
        if name.eq_ignore_ascii_case("gzip") {
            return q > 0.0;
        }
        if name == "*" {
            star = q > 0.0;
        }
    }
    star
}

/// The list as stored, compressed, to a browser that takes that, and opened
/// up (once, then kept) for anything that doesn't.
fn licenses_for(headers: &HeaderMap) -> axum::response::Response {
    use axum::http::header;
    use axum::response::IntoResponse;
    static PLAIN: std::sync::OnceLock<Option<Vec<u8>>> = std::sync::OnceLock::new();
    let kind = (header::CONTENT_TYPE, "application/json");
    let cache = (header::CACHE_CONTROL, "private, max-age=3600");
    let vary = (header::VARY, "Accept-Encoding");
    if takes_gzip(headers) {
        return ([kind, cache, vary, (header::CONTENT_ENCODING, "gzip")], LICENSES).into_response();
    }
    let plain = PLAIN.get_or_init(|| {
        let mut out = Vec::new();
        std::io::Read::read_to_end(&mut flate2::read::GzDecoder::new(LICENSES), &mut out).ok().map(|_| out)
    });
    match plain {
        Some(p) => ([kind, cache, vary], p.clone()).into_response(),
        None => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    }
}

#[derive(Deserialize)]
pub struct Change {
    name: Option<String>,
    password_policy: Option<String>,
    computer_pictures: Option<bool>,
    web_terminal: Option<bool>,
    block_input: Option<bool>,
    privacy_mode: Option<bool>,
    /// Run Command (commands.rs) for the whole server.
    run_command: Option<bool>,
    /// Record Sessions (recordings.rs), and how they're kept.
    record_sessions: Option<bool>,
    recordings_keep_days: Option<i64>,
    recordings_most_gb: Option<i64>,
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
    if let Some(on) = c.block_input
        && on != block_input(&db)
    {
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('block_input', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![if on { "on" } else { "off" }],
        )?;
        activity::record(&db, Actor::User(&user), if on { "block_input_on" } else { "block_input_off" }, None, json!({}), &ip);
    }
    if let Some(on) = c.privacy_mode
        && on != privacy_mode(&db)
    {
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('privacy_mode', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![if on { "on" } else { "off" }],
        )?;
        activity::record(&db, Actor::User(&user), if on { "privacy_mode_on" } else { "privacy_mode_off" }, None, json!({}), &ip);
    }
    if let Some(on) = c.run_command {
        crate::commands::switch(&db, &user, &ip, on)?;
    }
    if let Some(on) = c.computer_pictures {
        let before = crate::pictures::enabled(&db);
        crate::pictures::set_enabled(&db, on)?;
        if before != on {
            activity::record(&db, Actor::User(&user), if on { "pictures_on" } else { "pictures_off" }, None, json!({}), &ip);
        }
    }
    if c.record_sessions.is_some() || c.recordings_keep_days.is_some() || c.recordings_most_gb.is_some() {
        drop(db);
        crate::recordings::change(&app, &user, &ip, c.record_sessions, c.recordings_keep_days, c.recordings_most_gb)?;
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

#[cfg(test)]
mod licenses_tests {
    use axum::body::to_bytes;
    use axum::http::{HeaderMap, HeaderValue, header};

    async fn list(accept: Option<&str>) -> (HeaderMap, Vec<u8>) {
        let mut headers = HeaderMap::new();
        if let Some(a) = accept {
            headers.insert(header::ACCEPT_ENCODING, HeaderValue::from_str(a).unwrap());
        }
        let res = super::licenses_for(&headers);
        assert!(res.status().is_success());
        let headers = res.headers().clone();
        (headers, to_bytes(res.into_body(), usize::MAX).await.unwrap().to_vec())
    }

    #[tokio::test]
    async fn the_license_list_is_sent_compressed_only_to_who_takes_it() {
        let (headers, body) = list(Some("br;q=1.0, GZIP;q=0.8")).await;
        assert_eq!(headers[header::CONTENT_ENCODING], "gzip");
        assert_eq!(&body[..2], &[0x1f, 0x8b]);

        let (headers, _) = list(Some("*;q=0.5")).await;
        assert_eq!(headers[header::CONTENT_ENCODING], "gzip");

        for accept in [None, Some("br, deflate"), Some("gzipx"), Some("gzip;q=0, br"), Some("*, gzip;q=0")] {
            let (headers, body) = list(accept).await;
            assert!(headers.get(header::CONTENT_ENCODING).is_none(), "{accept:?}");
            let json: serde_json::Value = serde_json::from_slice(&body).unwrap();
            let packages: Vec<&str> = json["entries"]
                .as_array()
                .unwrap()
                .iter()
                .flat_map(|e| e["packages"].as_array().unwrap().iter().map(|p| p.as_str().unwrap()))
                .collect();
            for name in ["axum ", "@xterm/xterm ", "Phosphor Icons ", "Atkinson Hyperlegible"] {
                assert!(packages.iter().any(|p| p.starts_with(name)), "{name} missing");
            }
            assert!(!packages.iter().any(|p| p.starts_with("periscope")));
        }
    }
}
