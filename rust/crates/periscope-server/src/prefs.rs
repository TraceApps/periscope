//! A person's look (theme, accent, pure black, less motion, the terminal's
//! colors), so the app and the web console follow each other. Not secret and
//! not much: five choices, each with the time it was made, the newest winning.

use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use rusqlite::{Connection, params};
use serde::Deserialize;
use serde_json::{Map, Value, json};

use crate::App;
use crate::auth::{ApiResult, User};

const THEMES: [&str; 3] = ["system", "light", "dark"];
const TERMINAL: [&str; 7] = ["periscope", "midnight", "solarizedDark", "solarizedLight", "gruvbox", "nord", "paper"];

/// Whether [value] is something [key] can be.
fn valid(key: &str, value: &Value) -> bool {
    match key {
        "theme" => value.as_str().is_some_and(|v| THEMES.contains(&v)),
        // "" is the default accent.
        "accent" => value.as_str().is_some_and(|v| v.is_empty() || (v.len() == 7 && v.starts_with('#') && v[1..].bytes().all(|b| b.is_ascii_hexdigit()))),
        "black" | "calm" => value.is_boolean(),
        "terminal_theme" => value.as_str().is_some_and(|v| TERMINAL.contains(&v)),
        _ => false,
    }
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
        let dir = std::env::temp_dir().join(format!("periscope-prefs-{}", std::process::id()));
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
}
