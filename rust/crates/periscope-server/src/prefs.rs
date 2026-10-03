//! A person's look (theme, accent, pure black, less motion, the terminal's
//! colors) and their Wake Routers, so the app and the web console follow each
//! other. Not secret and not much: a few choices, each with the time it was
//! made, the newest winning.

use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use rusqlite::{Connection, params};
use serde::Deserialize;
use serde_json::{Map, Value, json};

use crate::App;
use crate::auth::{ApiResult, User};
use crate::wake_router::{Net, RouterEntry};

const THEMES: [&str; 3] = ["system", "light", "dark"];
const TERMINAL: [&str; 7] = ["periscope", "midnight", "solarizedDark", "solarizedLight", "gruvbox", "nord", "paper"];

/// Whether [value] is something [key] can be.
fn valid(key: &str, value: &Value) -> bool {
    match key {
        "theme" => value.as_str().is_some_and(|v| THEMES.contains(&v)),
        // "" is the default accent.
        "accent" => value.as_str().is_some_and(|v| v.is_empty() || (v.len() == 7 && v.starts_with('#') && v[1..].bytes().all(|b| b.is_ascii_hexdigit()))),
        "black" | "calm" | "confirm_wake" => value.is_boolean(),
        "terminal_theme" => value.as_str().is_some_and(|v| TERMINAL.contains(&v)),
        "wake_routers" => routers_of(value).is_some(),
        _ => false,
    }
}

/// The most routers, and networks per router, a person keeps.
const MOST_ROUTERS: usize = 20;
const MOST_NETWORKS: usize = 32;

/// A saved host's id as the app and the web keep it.
fn router_id_ok(id: &str) -> bool {
    (1..=64).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
}

/// The routers in a `wake_routers` value (`[{id, networks: ["a.b.c.d/n"],
/// manual?}]`, in order, the first the default), or None if it isn't one.
fn routers_of(value: &Value) -> Option<Vec<RouterEntry>> {
    let list = value.as_array()?;
    if list.len() > MOST_ROUTERS {
        return None;
    }
    let mut out: Vec<RouterEntry> = Vec::new();
    for r in list {
        let r = r.as_object()?;
        if r.keys().any(|k| !matches!(k.as_str(), "id" | "networks" | "manual")) {
            return None;
        }
        let id = r.get("id")?.as_str().filter(|id| router_id_ok(id))?;
        let nets = r.get("networks")?.as_array().filter(|n| n.len() <= MOST_NETWORKS)?;
        let networks = nets.iter().map(|n| n.as_str().and_then(Net::parse)).collect::<Option<Vec<_>>>()?;
        let manual = match r.get("manual") {
            None => false,
            Some(m) => m.as_bool()?,
        };
        if out.iter().any(|o| o.id == id) {
            return None;
        }
        out.push(RouterEntry { id: id.to_owned(), networks, manual });
    }
    Some(out)
}

/// [routers] as the pref keeps them (as the app writes them: `manual` only
/// when it's set).
fn routers_value(routers: &[RouterEntry]) -> Value {
    Value::Array(
        routers
            .iter()
            .map(|r| {
                let mut v = json!({ "id": r.id, "networks": r.networks.iter().map(|n| n.to_string()).collect::<Vec<_>>() });
                if r.manual {
                    v["manual"] = json!(true);
                }
                v
            })
            .collect(),
    )
}

/// [user]'s Wake Routers, in order (none if they have none), and when the
/// list was last changed.
pub(crate) fn wake_routers(db: &Connection, user: i64) -> (Vec<RouterEntry>, i64) {
    db.query_row("SELECT value, at FROM user_prefs WHERE user_id = ?1 AND key = 'wake_routers'", params![user], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))
        .ok()
        .and_then(|(v, at)| Some((routers_of(&serde_json::from_str(&v).ok()?)?, at)))
        .unwrap_or_default()
}

/// Keeps [nets] as the networks router [id] serves (read from it, or set by
/// hand when [manual]), as a change made now, so the app takes it on its next
/// sync. Nothing if it isn't one of [user]'s routers, or nothing changed.
/// [only_if_read]: not over networks set by hand (a wake reading them on the
/// way, where Detect Networks replaces them).
pub(crate) fn set_router_networks(db: &Connection, user: i64, id: &str, nets: &[Net], manual: bool, only_if_read: bool, now_ms: i64) -> rusqlite::Result<bool> {
    let (mut routers, at) = wake_routers(db, user);
    let Some(r) = routers.iter_mut().find(|r| r.id == id) else { return Ok(false) };
    if (only_if_read && r.manual) || (r.manual == manual && r.networks.len() == nets.len() && nets.iter().all(|n| r.networks.contains(n))) {
        return Ok(false);
    }
    r.networks = nets.to_vec();
    r.manual = manual;
    // Newer than what's kept, even on a clock that's behind.
    let at = now_ms.max(at + 1);
    db.execute(
        "INSERT INTO user_prefs (user_id, key, value, at) VALUES (?1, 'wake_routers', ?2, ?3)
         ON CONFLICT (user_id, key) DO UPDATE SET value = excluded.value, at = excluded.at",
        params![user, routers_value(&routers).to_string(), at],
    )?;
    Ok(true)
}

fn read(db: &Connection, user: i64) -> rusqlite::Result<Map<String, Value>> {
    let mut out = Map::new();
    let mut q = db.prepare("SELECT key, value, at FROM user_prefs WHERE user_id = ?1")?;
    let rows = q.query_map(params![user], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?, r.get::<_, i64>(2)?)))?;
    for row in rows {
        let (k, v, at) = row?;
        if let Ok(v) = serde_json::from_str::<Value>(&v) {
            out.insert(k, json!({ "v": v, "at": at }));
        }
    }
    Ok(out)
}

pub async fn get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    Ok(Json(json!({ "prefs": read(&db, user.id)? })))
}

#[derive(Deserialize)]
pub struct Put {
    #[serde(default)]
    prefs: Map<String, Value>,
}

/// Takes each choice that's newer than the one kept (a choice never made has
/// no time and loses), and answers with what's kept now.
pub async fn put(State(app): State<Arc<App>>, user: User, Json(p): Json<Put>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    keep(&db, user.id, &p.prefs, crate::auth::now() * 1000)?;
    Ok(Json(json!({ "prefs": read(&db, user.id)? })))
}

fn keep(db: &Connection, user: i64, prefs: &Map<String, Value>, now_ms: i64) -> rusqlite::Result<()> {
    for (k, entry) in prefs {
        let (Some(v), Some(at)) = (entry.get("v"), entry.get("at").and_then(Value::as_i64)) else { continue };
        if !valid(k, v) || at <= 0 {
            continue;
        }
        // A clock set far ahead must not hold a choice that nothing can beat.
        let at = at.min(now_ms + 86_400_000);
        db.execute(
            "INSERT INTO user_prefs (user_id, key, value, at) VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (user_id, key) DO UPDATE SET value = excluded.value, at = excluded.at WHERE excluded.at > user_prefs.at",
            params![user, k, v.to_string(), at],
        )?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn db() -> Connection {
        static N: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let n = N.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!("periscope-prefs-{}-{n}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'a', 'a', 'x', 'member', 0)", []).unwrap();
        db
    }

    fn set(pairs: &[(&str, Value, i64)]) -> Map<String, Value> {
        pairs.iter().map(|(k, v, at)| ((*k).to_owned(), json!({ "v": v, "at": at }))).collect()
    }

    #[test]
    fn the_newest_choice_wins_and_bad_ones_are_dropped() {
        let db = db();
        keep(&db, 1, &set(&[("theme", json!("dark"), 100), ("accent", json!("#45d6c6"), 100), ("black", json!(true), 100)]), 1000).unwrap();
        // Older loses, newer wins, equal keeps what's there.
        keep(&db, 1, &set(&[("theme", json!("light"), 50), ("accent", json!("#ff0000"), 200), ("black", json!(false), 100)]), 1000).unwrap();
        let got = read(&db, 1).unwrap();
        assert_eq!(got["theme"], json!({ "v": "dark", "at": 100 }));
        assert_eq!(got["accent"], json!({ "v": "#ff0000", "at": 200 }));
        assert_eq!(got["black"], json!({ "v": true, "at": 100 }));
        // Not allowed: an unknown key, a wrong value, no time.
        keep(&db, 1, &set(&[("wallpaper", json!("x"), 9), ("theme", json!("purple"), 900), ("calm", json!(true), 0), ("terminal_theme", json!("nord"), 5)]), 1000).unwrap();
        let got = read(&db, 1).unwrap();
        assert!(!got.contains_key("wallpaper") && !got.contains_key("calm"));
        assert_eq!(got["theme"]["v"], "dark");
        assert_eq!(got["terminal_theme"]["v"], "nord");
        // A time far in the future is held back to a day ahead.
        keep(&db, 1, &set(&[("calm", json!(true), i64::MAX)]), 1000).unwrap();
        assert!(read(&db, 1).unwrap()["calm"]["at"].as_i64().unwrap() <= 1000 + 86_400_000);
    }

    #[test]
    fn wake_routers_are_checked_before_they_are_kept() {
        let ok = json!([{ "id": "3f2a-b_c.d", "networks": ["192.168.1.0/24", "10.0.20.0/24"] }, { "id": "r2", "networks": [], "manual": true }]);
        assert!(valid("wake_routers", &ok));
        assert!(valid("wake_routers", &json!([])));
        let bad = [
            json!({ "id": "x", "networks": [] }),
            json!([{ "id": "", "networks": [] }]),
            json!([{ "id": "a b", "networks": [] }]),
            json!([{ "id": "x".repeat(65), "networks": [] }]),
            json!([{ "id": "x" }]),
            json!([{ "id": "x", "networks": ["192.168.1.0"] }]),
            json!([{ "id": "x", "networks": ["192.168.1.0/40"] }]),
            json!([{ "id": "x", "networks": ["300.1.1.0/24"] }]),
            json!([{ "id": "x", "networks": [24] }]),
            json!([{ "id": "x", "networks": [], "manual": "yes" }]),
            json!([{ "id": "x", "networks": [], "password": "p" }]),
            json!([{ "id": "x", "networks": [] }, { "id": "x", "networks": [] }]),
            json!((0..21).map(|i| json!({ "id": format!("r{i}"), "networks": [] })).collect::<Vec<_>>()),
            json!([{ "id": "x", "networks": (0..33).map(|i| format!("10.0.{i}.0/24")).collect::<Vec<_>>() }]),
        ];
        for b in &bad {
            assert!(!valid("wake_routers", b), "{b}");
        }
    }

    #[test]
    fn networks_read_from_a_router_are_kept_as_a_newer_change() {
        let db = db();
        let list = json!([{ "id": "r1", "networks": [] }, { "id": "r2", "networks": ["10.0.9.0/24"], "manual": true }]);
        keep(&db, 1, &set(&[("wake_routers", list, 5000)]), 1000).unwrap();
        let lan = [Net::parse("172.17.0.0/16").unwrap()];
        // Read while waking: kept, newer than the list it changed.
        assert!(set_router_networks(&db, 1, "r1", &lan, false, true, 1000).unwrap());
        let got = read(&db, 1).unwrap();
        assert_eq!(got["wake_routers"]["v"], json!([{ "id": "r1", "networks": ["172.17.0.0/16"] }, { "id": "r2", "networks": ["10.0.9.0/24"], "manual": true }]));
        assert_eq!(got["wake_routers"]["at"], 5001);
        // The same again: nothing written.
        assert!(!set_router_networks(&db, 1, "r1", &lan, false, true, 9000).unwrap());
        // Set by hand: a wake leaves them, Detect Networks replaces them.
        assert!(!set_router_networks(&db, 1, "r2", &lan, false, true, 9000).unwrap());
        assert!(set_router_networks(&db, 1, "r2", &lan, false, false, 9000).unwrap());
        assert_eq!(wake_routers(&db, 1).0[1], RouterEntry { id: "r2".into(), networks: lan.to_vec(), manual: false });
        // Not a router of theirs: nothing.
        assert!(!set_router_networks(&db, 1, "nope", &lan, false, false, 9000).unwrap());
    }
}
