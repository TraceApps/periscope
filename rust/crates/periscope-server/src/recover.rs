//! `periscope-server reset-password <username> [--two-step-off]
//! [--passwords-on]`: a way back in for whoever runs the server, when nobody
//! can sign in to make a reset link (the only admin forgot their password,
//! or lost their phone and recovery codes, on a server with no email). Run
//! on the server's own machine, with its data folder (PERISCOPE_DATA, as the
//! server has it): it prints a one-time reset link, as People > Reset
//! Password makes, with --two-step-off turns off two-step verification too,
//! and with --passwords-on turns password sign-in back on (a reset link is
//! refused while it's off). Recorded in Activity.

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
    let mut passwords_on = false;
    for a in &args[1..] {
        match a.as_str() {
            "--two-step-off" => two_step_off = true,
            "--passwords-on" => passwords_on = true,
            other if !other.starts_with('-') && username.is_none() => username = Some(other.to_owned()),
            _ => username = None,
        }
    }
    let Some(username) = username else {
        eprintln!("Usage: periscope-server reset-password <username> [--two-step-off] [--passwords-on]");
        return Some(2);
    };
    // Opening makes a database where there's none: run from the wrong
    // folder, or without PERISCOPE_DATA, that would be an empty new one.
    if let Err(e) = existing(data) {
        eprintln!("{e}");
        return Some(1);
    }
    let db = match crate::db::open(data) {
        Ok(db) => db,
        Err(e) => {
            eprintln!("Couldn't open the server's data in {}: {e:#}", data.display());
            return Some(1);
        }
    };
    match reset(&db, &username, two_step_off, passwords_on, public) {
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

/// Whether [data] holds the server's database: an error saying where it
/// looked if not.
fn existing(data: &Path) -> Result<(), String> {
    let file = data.join("periscope.db");
    if file.is_file() {
        return Ok(());
    }
    let shown = std::path::absolute(&file).unwrap_or(file);
    Err(format!(
        "There's no Periscope database at {}. Run this with the server's data folder: set PERISCOPE_DATA as the server has it (in Docker, run it inside the container with docker exec).",
        shown.display()
    ))
}

/// A reset link for [username] (an older one stops working), two-step
/// turned off and password sign-in turned back on if asked: what to tell
/// whoever ran it.
pub(crate) fn reset(db: &rusqlite::Connection, username: &str, two_step_off: bool, passwords_on: bool, public: Option<&str>) -> Result<String, String> {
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
    // With password sign-in off, the link is refused when it's opened.
    if !crate::oidc::password_login_in(db) {
        if crate::oidc::password_env() == Some(false) {
            out.push_str("Password sign-in is turned off by PERISCOPE_PASSWORD_LOGIN=off, so this link is refused until it's on: remove that setting (or set it to on) and restart the server.\n");
        } else if passwords_on {
            db.execute("DELETE FROM settings WHERE key = 'password_login'", []).map_err(sql)?;
            activity::record(db, Actor::Nobody, "password_login_on", None, json!({ "on_server": true }), &ClientIp::default());
            out.push_str("Password sign-in is on again.\n");
        } else {
            out.push_str(
                "Password sign-in is turned off on this server, so this link is refused until it's on: run this again with --passwords-on, or have an admin turn it on in Server > Sign-In.\n",
            );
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
        let out = reset(&db, "ALEX", false, false, Some("https://periscope.example.com/")).unwrap();
        let link: String = db.query_row("SELECT token FROM invites WHERE kind = 'reset' AND user_id = 1", [], |r| r.get(0)).unwrap();
        assert!(out.contains(&format!("https://periscope.example.com/reset/{link}")), "{out}");
        // Two-step stays unless asked; asked, it's off.
        let on = |db: &rusqlite::Connection| db.query_row("SELECT totp_secret IS NOT NULL FROM users WHERE id = 1", [], |r| r.get::<_, bool>(0)).unwrap();
        assert!(on(&db));
        let out = reset(&db, "alex", true, false, None).unwrap();
        assert!(!on(&db));
        assert!(out.starts_with("Two-step verification is off for Alex."), "{out}");
        assert_eq!(db.query_row("SELECT COUNT(*) FROM invites WHERE kind = 'reset'", [], |r| r.get::<_, i64>(0)).unwrap(), 1, "one link at a time");
        let kinds: Vec<String> = db.prepare("SELECT kind FROM events ORDER BY id").unwrap().query_map([], |r| r.get(0)).unwrap().collect::<Result<_, _>>().unwrap();
        assert_eq!(kinds, ["reset_link_made", "reset_link_made", "two_step_reset"]);
        assert!(reset(&db, "nobody", false, false, None).unwrap_err().contains("Admins: alex."));
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn it_never_makes_a_database_where_there_is_none() {
        let dir = std::env::temp_dir().join(format!("periscope-recover-none-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let args = ["reset-password".to_owned(), "alex".to_owned()];
        assert_eq!(run(&args, &dir, None), Some(1));
        assert!(!dir.join("periscope.db").exists(), "no empty database made");
        assert!(existing(&dir).unwrap_err().contains(&dir.join("periscope.db").display().to_string()), "it says where it looked");
        drop(crate::db::open(&dir).unwrap());
        assert!(existing(&dir).is_ok());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn with_passwords_off_it_says_so_and_can_turn_them_on() {
        let dir = std::env::temp_dir().join(format!("periscope-recover-off-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        // Off, and allowed to be: an admin signs in by a provider.
        db.execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0);
             INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Idp', 'http://192.0.2.7', 'c', 's', 0);
             INSERT INTO oidc_links (provider_id, subject, user_id) VALUES (1, 'alex-sub', 1);
             INSERT INTO settings (key, value) VALUES ('password_login', 'off');",
        ).unwrap();
        assert!(!crate::oidc::password_login_in(&db));
        let out = reset(&db, "alex", false, false, None).unwrap();
        assert!(out.contains("run this again with --passwords-on"), "{out}");
        assert!(!crate::oidc::password_login_in(&db), "not turned on unasked");
        let out = reset(&db, "alex", false, true, None).unwrap();
        assert!(out.starts_with("Password sign-in is on again."), "{out}");
        assert!(crate::oidc::password_login_in(&db));
        let out = reset(&db, "alex", false, false, None).unwrap();
        assert!(!out.contains("turned off"), "{out}");
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
