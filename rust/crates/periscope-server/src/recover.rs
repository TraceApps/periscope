//! `periscope-server reset-password <username> [--two-step-off]`: a way back
//! in for whoever runs the server, when nobody can sign in to make a reset
//! link (the only admin forgot their password, or lost their phone and
//! recovery codes, on a server with no email). Run on the server's own
//! machine, with its data folder (PERISCOPE_DATA, as the server has it): it
//! prints a one-time reset link, as People > Reset Password makes, and with
//! --two-step-off turns off two-step verification too. Recorded in Activity.

use std::path::Path;

use rusqlite::{OptionalExtension, params};
use serde_json::json;

use crate::activity::{self, Actor, ClientIp};
use crate::auth::{now, token};

const RESET_HOURS: i64 = 24;

/// What the command line asks for, if it's this command: Some(exit code).
pub fn run(args: &[String], data: &Path, public: Option<&str>) -> Option<i32> {
    if args.first().map(String::as_str) != Some("reset-password") {
        return None;
    }
    let mut username = None;
    let mut two_step_off = false;
    for a in &args[1..] {
        match a.as_str() {
            "--two-step-off" => two_step_off = true,
            other if !other.starts_with('-') && username.is_none() => username = Some(other.to_owned()),
            _ => username = None,
        }
    }
    let Some(username) = username else {
        eprintln!("Usage: periscope-server reset-password <username> [--two-step-off]");
        return Some(2);
    };
    let db = match crate::db::open(data) {
        Ok(db) => db,
        Err(e) => {
            eprintln!("Couldn't open the server's data in {}: {e:#}", data.display());
            return Some(1);
        }
    };
    match reset(&db, &username, two_step_off, public) {
        Ok(out) => {
            println!("{out}");
            Some(0)
        }
        Err(e) => {
            eprintln!("{e}");
            Some(1)
        }
    }
}

/// A reset link for [username] (an older one stops working), and two-step
/// turned off if asked: what to tell whoever ran it.
pub(crate) fn reset(db: &rusqlite::Connection, username: &str, two_step_off: bool, public: Option<&str>) -> Result<String, String> {
    let sql = |e: rusqlite::Error| format!("Couldn't make the link: {e}");
    let found: Option<(i64, String)> = db
        .query_row(
            "SELECT id, name FROM users WHERE username = ?1 COLLATE NOCASE",
            params![username],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()
        .map_err(sql)?;
    let Some((id, name)) = found else {
        let names: Vec<String> = db
            .prepare("SELECT username FROM users WHERE role = 'admin' ORDER BY username")
            .and_then(|mut s| s.query_map([], |r| r.get(0))?.collect())
            .unwrap_or_default();
        return Err(format!("Nobody here has the username \"{username}\". Admins: {}.", names.join(", ")));
    };
    db.execute("DELETE FROM invites WHERE kind = 'reset' AND user_id = ?1", params![id]).map_err(sql)?;
    let link = token(16);
    let expires = now() + RESET_HOURS * 3600;
    db.execute(
        "INSERT INTO invites (token, kind, user_id, created_by, created, expires) VALUES (?1, 'reset', ?2, ?2, ?3, ?4)",
        params![link, id, now(), expires],
    )
    .map_err(sql)?;
    activity::record(db, Actor::Nobody, "reset_link_made", None, json!({ "person": name, "on_server": true }), &ClientIp::default());
    let mut out = String::new();
    if two_step_off {
        let was_on: bool = db.query_row("SELECT totp_secret IS NOT NULL FROM users WHERE id = ?1", params![id], |r| r.get(0)).map_err(sql)?;
        if was_on {
            db.execute("UPDATE users SET totp_secret = NULL, totp_step = 0 WHERE id = ?1", params![id]).map_err(sql)?;
            db.execute("DELETE FROM recovery_codes WHERE user_id = ?1", params![id]).map_err(sql)?;
            activity::record(db, Actor::Nobody, "two_step_reset", None, json!({ "for": name, "on_server": true }), &ClientIp::default());
            out.push_str(&format!("Two-step verification is off for {name}.\n"));
        }
    }
    let path = format!("/reset/{link}");
    match crate::devices::mail_base(public, db) {
        Some(base) => out.push_str(&format!("A password reset link for {name} ({username}), good once for {RESET_HOURS} hours:\n\n  {base}{path}\n")),
        None => out.push_str(&format!(
            "A password reset link for {name} ({username}), good once for {RESET_HOURS} hours. Open it at the server's address:\n\n  {path}\n\n(for example http://this-server:28740{path})\n"
        )),
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_owner_gets_a_reset_link_on_the_server_itself() {
        let dir = std::env::temp_dir().join(format!("periscope-recover-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created, totp_secret) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0, 'SECRET')", []).unwrap();
        db.execute("INSERT INTO recovery_codes (user_id, code) VALUES (1, 'h')", []).ok();
        let out = reset(&db, "ALEX", false, Some("https://periscope.example.com/")).unwrap();
        let link: String = db.query_row("SELECT token FROM invites WHERE kind = 'reset' AND user_id = 1", [], |r| r.get(0)).unwrap();
        assert!(out.contains(&format!("https://periscope.example.com/reset/{link}")), "{out}");
        // Two-step stays unless asked; asked, it's off.
        let on = |db: &rusqlite::Connection| db.query_row("SELECT totp_secret IS NOT NULL FROM users WHERE id = 1", [], |r| r.get::<_, bool>(0)).unwrap();
        assert!(on(&db));
        let out = reset(&db, "alex", true, None).unwrap();
        assert!(!on(&db));
        assert!(out.starts_with("Two-step verification is off for Alex."), "{out}");
        assert_eq!(db.query_row("SELECT COUNT(*) FROM invites WHERE kind = 'reset'", [], |r| r.get::<_, i64>(0)).unwrap(), 1, "one link at a time");
        let kinds: Vec<String> = db.prepare("SELECT kind FROM events ORDER BY id").unwrap().query_map([], |r| r.get(0)).unwrap().collect::<Result<_, _>>().unwrap();
        assert_eq!(kinds, ["reset_link_made", "reset_link_made", "two_step_reset"]);
        assert!(reset(&db, "nobody", false, None).unwrap_err().contains("Admins: alex."));
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
