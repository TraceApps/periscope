//! How the server is doing, for its Overview (admins), in the web console
//! and in the app: one look at what's set up, what's working and what needs
//! an admin. Each check is the facts and a verdict, judged here so both
//! sides agree: "ok", "info" (a choice, not a problem) or "attention" (an
//! admin should do something). The words are the app's and the web's.
//!
//! Nothing here reaches outside the server: the relay's evidence is the last
//! connection that went through it (relay.rs counts what it passes on),
//! since the server started.

use std::collections::HashMap;
use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use serde_json::{Value, json};

use crate::App;
use crate::auth::{ApiError, ApiResult, User};
use crate::deploy::{self, ARCHES};

/// Less free space than this on the data folder's disk needs an admin
/// (backups and the database grow into it).
const LOW_DISK: u64 = 1 << 30;

fn verdict(ok: bool, problem: bool) -> &'static str {
    if problem {
        "attention"
    } else if ok {
        "ok"
    } else {
        "info"
    }
}

/// Free and total bytes on the disk that holds [path].
#[cfg(unix)]
fn disk(path: &std::path::Path) -> Option<(u64, u64)> {
    use std::os::unix::ffi::OsStrExt;
    let c = std::ffi::CString::new(path.as_os_str().as_bytes()).ok()?;
    let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
    // SAFETY: c is a valid C string and s a statvfs to fill.
    if unsafe { libc::statvfs(c.as_ptr(), &mut s) } != 0 {
        return None;
    }
    let block = s.f_frsize as u64;
    Some((s.f_bavail as u64 * block, s.f_blocks as u64 * block))
}

#[cfg(not(unix))]
fn disk(_: &std::path::Path) -> Option<(u64, u64)> {
    None
}

/// Free and total bytes on the disk that holds [path] (None where it can't be told).
pub(crate) fn disk_space(path: &std::path::Path) -> Option<(u64, u64)> {
    disk(path)
}

/// The fuller of the data folder's disk and the backups' (when they're kept
/// elsewhere), and whether it is low: what Overview and the alerts judge.
pub(crate) fn space(app: &App) -> Option<(u64, u64, bool)> {
    [disk(&app.data_dir), disk(&crate::backup::folder(app))]
        .into_iter()
        .flatten()
        .min_by_key(|(free, _)| *free)
        .map(|(free, total)| (free, total, low(free, total)))
}

fn low(free: u64, total: u64) -> bool {
    free < LOW_DISK || free * 20 < total
}

/// A size in powers of 1024, as the app and the web console say them ("1.5 GB").
pub(crate) fn human_bytes(n: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut v = n as f64;
    let mut unit = 0;
    while v >= 1024.0 && unit < UNITS.len() - 1 {
        v /= 1024.0;
        unit += 1;
    }
    if unit == 0 || v >= 100.0 { format!("{v:.0} {}", UNITS[unit]) } else { format!("{v:.1} {}", UNITS[unit]) }
}

pub async fn get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    // Each of these takes the database itself: before it's held here.
    let email = crate::email::enabled(&app);
    let alerts = crate::alerts::active(&app, &crate::alerts::config(&app));
    let passwords = crate::oidc::password_login(&app);
    let (schedule, last_backup, overdue, backup_error) = crate::backup::health(&app);
    let builds: HashMap<&str, Option<deploy::Build>> = ARCHES.iter().map(|a| (*a, app.builds.get(&app, a))).collect();
    let (online, in_use) = {
        let agents = app.agents.lock().unwrap();
        (agents.len(), agents.values().filter(|a| a.viewer.is_some()).count())
    };
    let relay_on = app.relay.is_some() && !crate::connect::relay_off(&app);
    let relayed = app.relay.as_ref().and_then(|r| r.last_carried());
    let space = space(&app);

    let db = app.db.lock().unwrap();
    let count = |sql: &str| -> rusqlite::Result<i64> { db.query_row(sql, [], |r| r.get(0)) };
    let people = count("SELECT COUNT(*) FROM users")?;
    let computers = count("SELECT COUNT(*) FROM devices")?;
    let watched = count("SELECT COUNT(*) FROM devices WHERE watch = 1")?;
    // Admins who sign in with a password and no second step. One who only
    // signs in through a provider has none to add.
    let without: Vec<String> = db
        .prepare("SELECT name FROM users WHERE role = 'admin' AND password != '' AND totp_secret IS NULL ORDER BY name COLLATE NOCASE")?
        .query_map([], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    let strong = crate::settings::strong_passwords(&db);
    // Agents behind the server's build, as the Deploy page counts them, and
    // those that can't be told (no download for their system here, or an
    // agent that hasn't said which build it runs).
    let (mut behind, mut unchecked) = (0, 0);
    for row in db.prepare("SELECT about, agent FROM devices")?.query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))? {
        let (about, agent) = row?;
        let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
        let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
        let running = agent["build"].as_str().filter(|b| !b.is_empty());
        let build = builds.get(deploy::platform(&about).as_str()).and_then(Option::as_ref);
        match deploy::agent_state(build, running) {
            "behind" => behind += 1,
            "current" => {}
            _ => unchecked += 1,
        }
    }
    drop(db);

    let missing: Vec<&str> = ARCHES.iter().copied().filter(|a| builds[a].is_none()).collect();
    let without_two_step = if passwords { without } else { Vec::new() };
    Ok(Json(json!({
        "version": env!("CARGO_PKG_VERSION"),
        "people": people,
        "computers": computers,
        "online": online,
        "in_use": in_use,
        "address": {
            "url": app.public_url,
            // Without one, links go out with whatever address a page was opened at.
            "state": verdict(app.public_url.is_some(), false),
        },
        "relay": {
            "on": relay_on,
            "last": relayed,
            "state": verdict(relay_on, false),
        },
        "email": { "on": email, "state": verdict(email, false) },
        "alerts": {
            "on": alerts,
            "watched": watched,
            // Computers watched with nowhere for the alert to go.
            "state": verdict(alerts, watched > 0 && !alerts),
        },
        "backups": {
            "schedule": schedule.schedule,
            "last": last_backup,
            "overdue": overdue,
            "error": backup_error,
            "state": verdict(true, schedule.schedule == "off" || overdue || backup_error.is_some()),
        },
        "agents": {
            "computers": computers,
            "behind": behind,
            "unchecked": unchecked,
            "state": verdict(computers > 0 && unchecked == 0, behind > 0),
        },
        "two_step": {
            "passwords": passwords,
            "without": without_two_step,
            "state": verdict(true, !without_two_step.is_empty()),
        },
        "passwords": { "strong": strong, "state": verdict(strong, false) },
        "builds": {
            "missing": missing,
            // None at all: no computer can be added or updated.
            "state": verdict(missing.is_empty(), missing.len() == ARCHES.len()),
        },
        "disk": match space {
            Some((free, total, low)) => json!({
                "free": free,
                "total": total,
                "state": verdict(true, low),
            }),
            None => Value::Null,
        },
    })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_choice_is_info_and_a_problem_wins() {
        assert_eq!(verdict(true, false), "ok");
        assert_eq!(verdict(false, false), "info");
        assert_eq!(verdict(true, true), "attention");
        assert_eq!(verdict(false, true), "attention");
    }

    #[cfg(unix)]
    #[test]
    fn the_data_folder_disk_has_room_reported() {
        let (free, total) = disk(std::path::Path::new(env!("CARGO_MANIFEST_DIR"))).unwrap();
        assert!(total > 0 && free <= total);
        assert!(disk(std::path::Path::new("/nowhere/at/all")).is_none());
    }

    #[test]
    fn sizes_are_said_in_powers_of_1024() {
        assert_eq!(human_bytes(512), "512 B");
        assert_eq!(human_bytes(1536), "1.5 KB");
        assert_eq!(human_bytes(3 * 1024 * 1024 * 1024), "3.0 GB");
        assert_eq!(human_bytes(40 * 1024 * 1024 * 1024), "40.0 GB");
        assert_eq!(human_bytes(400 * 1024 * 1024 * 1024), "400 GB");
    }
}
