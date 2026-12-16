//! Run Command: a command run on one computer or several at once, from the
//! Computers page's selection or a computer's page, by whoever manages
//! each of them (its owner or an admin). Never a help session's computer,
//! never through a share link or for someone it's only shared with, and
//! not at all once an admin turns it off for the server (Server >
//! Features) or the person at the computer turns Allow Run Command off in
//! its agent's settings.
//!
//! The server keeps every run (who, what, as which account, how long it may
//! take) and each computer's result in the database, the newest [KEEP_RUNS]
//! for [KEEP_DAYS] days, so a run can be looked at again from the
//! computer's page. Nothing is queued: a computer that's offline when the
//! run starts says so and is never run on later.
//!
//! * client → server: `POST /api/commands {devices, command, run_as, timeout}`
//!   → `{id}`; `GET /api/commands/{id}`, polled while anything runs;
//!   `POST /api/commands/{id}/stop {device?}`; `GET /api/devices/{id}/commands`.
//! * server → agent: `{"type":"command","id":N,"command":"…","run_as":"agent"
//!   |"user","timeout":S,"by":"Jay"}` and `{"type":"command_stop","id":N}`.
//! * agent → server: `{"type":"command_started","id":N,"account":"root"}`,
//!   `{"type":"command_output","id":N,"data":"…"}` as it prints (stdout and
//!   stderr together, as they came), and `{"type":"command_done","id":N,
//!   "state":"done"|"failed"|"timed_out"|"stopped"|"not_allowed"|"no_user"|
//!   "error","exit":N?,"cut":bool}`.
//!
//! Activity has each computer's run ("ran a command on Desk"), written
//! before it's sent, and its outcome is added to that entry once known.

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

/// The longest command taken, in bytes.
pub const MAX_COMMAND: usize = 16 * 1024;
/// How much of what a computer prints is kept, in bytes; the rest is cut.
pub const MAX_OUTPUT: usize = 256 * 1024;
/// How many computers one run may go to.
pub const MAX_DEVICES: usize = 100;
/// The time limits offered, in seconds.
pub const TIMEOUTS: [i64; 4] = [30, 60, 300, 600];
/// Runs kept: the newest this many, none older than [KEEP_DAYS].
pub const KEEP_RUNS: i64 = 50;
pub const KEEP_DAYS: i64 = 7;
/// How long after its time limit a run still said to be running is taken
/// as lost: its agent stops it at the limit and says so, unless it (or this
/// server) went away meanwhile.
const LOST_AFTER: i64 = 30;

/// Whether Run Command is on for this server: on until an admin turns it off.
pub fn enabled(db: &Connection) -> bool {
    db.query_row("SELECT value FROM settings WHERE key = 'run_command'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_none_or(|v| v != "off")
}

/// What a computer's agent says of Run Command, from its About: "ok" (it
/// can, and it's allowed there), "off" (Allow Run Command is off at the
/// computer) or "update" (an agent from before Run Command).
pub fn verdict(about: &Value) -> &'static str {
    match about["run_command"].as_bool() {
        Some(true) => "ok",
        Some(false) => "off",
        None => "update",
    }
}

/// The command's first line, trimmed, at most 120 characters (with "…"
/// when there's more): how Activity and the lists name a run.
pub fn first_line(command: &str) -> String {
    let trimmed = command.trim();
    let line = trimmed.lines().next().unwrap_or("").trim_end();
    let short: String = line.chars().take(120).collect();
    if short.chars().count() < line.chars().count() || line.len() < trimmed.len() { format!("{short}…") } else { short }
}

#[derive(Deserialize)]
pub struct Ask {
    devices: Vec<i64>,
    command: String,
    #[serde(default = "agent_account")]
    run_as: String,
    #[serde(default = "a_minute")]
    timeout: i64,
}

fn agent_account() -> String {
    "agent".into()
}

fn a_minute() -> i64 {
    60
}

/// What came of asking one computer, before it answers.
#[derive(Debug, PartialEq)]
enum Sent {
    Running,
    /// Not run, and why: "offline", "not_allowed" or "update".
    Not(&'static str),
}

/// Runs a command on the computers asked for: every one must be the
/// person's to manage (and not a help session's), or nothing runs.
pub async fn run(State(app): State<Arc<App>>, user: User, ip: ClientIp, Json(ask): Json<Ask>) -> ApiResult<Json<Value>> {
    let command = ask.command.trim_end().to_owned();
    if command.trim().is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Type a command to run."));
    }
    if command.len() > MAX_COMMAND {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That command is too long (16 KB at most)."));
    }
    if !matches!(ask.run_as.as_str(), "agent" | "user") {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't an account a command runs as."));
    }
    if !TIMEOUTS.contains(&ask.timeout) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a time limit Run Command offers."));
    }
    let mut ids = ask.devices.clone();
    ids.sort_unstable();
    ids.dedup();
    if ids.is_empty() || ids.len() > MAX_DEVICES {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, format!("Pick between 1 and {MAX_DEVICES} computers.")));
    }
    let db = app.db.lock().unwrap();
    if !enabled(&db) {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Run Command is turned off on this server."));
    }
    // Every one checked before anything is sent.
    let mut targets = Vec::new();
    for id in &ids {
        let (name, _) = crate::devices::power_target(&db, &user, *id)?;
        let about: String = db.query_row("SELECT about FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
        targets.push((*id, name, serde_json::from_str::<Value>(&about).unwrap_or(Value::Null)));
    }
    // One write to disk for the lot (a hundred computers is a hundred
    // Activity entries and results); sent once it's all written.
    let tx = db.unchecked_transaction()?;
    let db = &*tx;
    db.execute(
        "INSERT INTO command_runs (by_id, by_name, command, run_as, timeout, created) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![user.id, user.name, command, ask.run_as, ask.timeout, now()],
    )?;
    let run = db.last_insert_rowid();
    prune(db, now());
    let agents = app.agents.lock().unwrap();
    let mut send = Vec::new();
    for (id, name, about) in &targets {
        let live = agents.get(id);
        let sent = match (live, verdict(about)) {
            (None, _) => Sent::Not("offline"),
            (Some(_), "off") => Sent::Not("not_allowed"),
            (Some(_), "update") => Sent::Not("update"),
            (Some(_), _) => Sent::Running,
        };
        // In Activity before it's sent, the outcome added once known.
        activity::record(
            db,
            Actor::User(&user),
            "command_run",
            Some((*id, name)),
            json!({ "command": first_line(&command), "text": command, "run": run, "as": ask.run_as }),
            &ip,
        );
        let event = db.last_insert_rowid();
        let state = match sent {
            Sent::Running => "running",
            Sent::Not(why) => why,
        };
        db.execute(
            "INSERT INTO command_results (run_id, device_id, device_name, state, started, ended, event_id) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![run, id, name, state, now(), (state != "running").then(now), event],
        )?;
        if let Sent::Not(why) = sent {
            outcome(db, event, why, None);
        } else if let Some(live) = live {
            send.push(live.tx.clone());
        }
    }
    tx.commit()?;
    let message = json!({ "type": "command", "id": run, "command": command, "run_as": ask.run_as, "timeout": ask.timeout, "by": user.name }).to_string();
    for to in send {
        let _ = to.send(message.clone());
    }
    crate::log_line!("{} ran a command on {} computer(s) (run {run})", user.username, targets.len());
    Ok(Json(json!({ "id": run })))
}

/// An agent [device] said hello with [about]: one too old to run commands
/// isn't running any, whatever was sent to it in the moment between
/// connecting and saying so (the newer build's about still on file then),
/// so those end now, not as Connection Lost much later. (Allow Run Command
/// turned off isn't one: a run started before keeps going through a
/// reconnect.)
pub fn hello(db: &Connection, device: i64, about: &Value) {
    if verdict(about) != "update" {
        return;
    }
    let why = "update";
    let Ok(mut q) = db.prepare("SELECT run_id, event_id FROM command_results WHERE device_id = ?1 AND state = 'running'") else { return };
    let rows: Vec<(i64, Option<i64>)> = q.query_map(params![device], |r| Ok((r.get(0)?, r.get(1)?))).map(|r| r.flatten().collect()).unwrap_or_default();
    for (run, event) in rows {
        let _ = db.execute("UPDATE command_results SET state = ?1, ended = ?2 WHERE run_id = ?3 AND device_id = ?4", params![why, now(), run, device]);
        if let Some(event) = event {
            outcome(db, event, why, None);
        }
    }
}

/// Adds what came of a run to its Activity entry.
fn outcome(db: &Connection, event: i64, state: &str, exit: Option<i64>) {
    let _ = db.execute(
        "UPDATE events SET detail = json_set(detail, '$.outcome', ?1, '$.exit', ?2) WHERE id = ?3",
        params![state, exit, event],
    );
}

/// Forgets runs past the newest [KEEP_RUNS] or older than [KEEP_DAYS],
/// never one still running somewhere (someone may be watching it).
fn prune(db: &Connection, now: i64) {
    let _ = db.execute(
        "DELETE FROM command_runs WHERE (created < ?1 OR id NOT IN (SELECT id FROM command_runs ORDER BY id DESC LIMIT ?2))
         AND id NOT IN (SELECT run_id FROM command_results WHERE state = 'running')",
        params![now - KEEP_DAYS * 86_400, KEEP_RUNS],
    );
}

/// Runs still said to be running long past their time limit: lost (the
/// computer, or this server, went away while it ran).
fn settle_lost(db: &Connection, now: i64) {
    let lost: Vec<(i64, i64, Option<i64>)> = db
        .prepare(
            "SELECT r.run_id, r.device_id, r.event_id FROM command_results r JOIN command_runs c ON c.id = r.run_id
             WHERE r.state = 'running' AND r.started + c.timeout + ?1 < ?2",
        )
        .and_then(|mut s| s.query_map(params![LOST_AFTER, now], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?.collect())
        .unwrap_or_default();
    for (run, device, event) in lost {
        let _ = db.execute("UPDATE command_results SET state = 'lost', ended = ?1 WHERE run_id = ?2 AND device_id = ?3", params![now, run, device]);
        if let Some(event) = event {
            outcome(db, event, "lost", None);
        }
    }
}

/// Whether [user] may see (and stop) computer [device]'s part of a run made
/// by [by]: whoever manages the computer now, or, for a computer that's
/// gone since, an admin or whoever ran it.
fn sees(db: &Connection, user: &User, device: i64, by: Option<i64>) -> bool {
    if user.admin() {
        return true;
    }
    match db.query_row("SELECT owner_id FROM devices WHERE id = ?1", params![device], |r| r.get::<_, i64>(0)).optional() {
        Ok(Some(owner)) => owner == user.id,
        Ok(None) => by == Some(user.id),
        Err(_) => false,
    }
}

/// One run, with each computer [user] may see: none, and it isn't there.
fn view(db: &Connection, user: &User, run: i64) -> ApiResult<Value> {
    settle_lost(db, now());
    let (by_id, by, command, run_as, timeout, created): (Option<i64>, String, String, String, i64, i64) = db
        .query_row("SELECT by_id, by_name, command, run_as, timeout, created FROM command_runs WHERE id = ?1", params![run], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?))
        })
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That run isn't there any more."))?;
    let rows: Vec<Value> = db
        .prepare(
            "SELECT device_id, device_name, state, exit_code, output, cut, account, started, ended FROM command_results
             WHERE run_id = ?1 ORDER BY device_name COLLATE NOCASE",
        )?
        .query_map(params![run], |r| {
            Ok(json!({
                "device": r.get::<_, i64>(0)?,
                "name": r.get::<_, String>(1)?,
                "state": r.get::<_, String>(2)?,
                "exit": r.get::<_, Option<i64>>(3)?,
                "output": r.get::<_, String>(4)?,
                "cut": r.get::<_, bool>(5)?,
                "account": r.get::<_, Option<String>>(6)?,
                "started": r.get::<_, i64>(7)?,
                "ended": r.get::<_, Option<i64>>(8)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?
        .into_iter()
        .filter(|row| sees(db, user, row["device"].as_i64().unwrap_or(0), by_id))
        .collect();
    if rows.is_empty() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That run isn't there any more."));
    }
    Ok(json!({ "id": run, "by": by, "command": command, "run_as": run_as, "timeout": timeout, "created": created, "results": rows }))
}

pub async fn get(State(app): State<Arc<App>>, user: User, Path(run): Path<i64>) -> ApiResult<Json<Value>> {
    Ok(Json(view(&app.db.lock().unwrap(), &user, run)?))
}

#[derive(Deserialize, Default)]
pub struct Stop {
    /// One computer's; every one still running when none.
    #[serde(default)]
    device: Option<i64>,
}

/// Stops a run on each computer it's still running on (or on [Stop::device]
/// alone) that [user] manages: its agent ends the command and everything it
/// started, and says so.
pub async fn stop(State(app): State<Arc<App>>, user: User, Path(run): Path<i64>, body: Option<Json<Stop>>) -> ApiResult<Json<Value>> {
    let only = body.map(|b| b.0).unwrap_or_default().device;
    let db = app.db.lock().unwrap();
    db.query_row("SELECT id FROM command_runs WHERE id = ?1", params![run], |r| r.get::<_, i64>(0))
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That run isn't there any more."))?;
    let running: Vec<i64> = db
        .prepare("SELECT device_id FROM command_results WHERE run_id = ?1 AND state = 'running'")?
        .query_map(params![run], |r| r.get(0))?
        .collect::<Result<Vec<_>, _>>()?;
    let mine: Vec<i64> = running
        .into_iter()
        .filter(|d| only.is_none_or(|o| o == *d))
        // Stopping is managing it: never someone it's only shared with.
        .filter(|d| crate::devices::manageable(&db, &user, *d).is_ok())
        .collect();
    let agents = app.agents.lock().unwrap();
    for d in &mine {
        if let Some(live) = agents.get(d) {
            let _ = live.tx.send(json!({ "type": "command_stop", "id": run, "by": user.name }).to_string());
        } else {
            // Its agent has dropped: nothing can reach it to stop it, so it
            // ends now as lost (what's true: whether the command still runs
            // there isn't known), not Running until its time limit is long past.
            let event: Option<i64> = db
                .query_row("SELECT event_id FROM command_results WHERE run_id = ?1 AND device_id = ?2", params![run, d], |r| r.get(0))
                .optional()?
                .flatten();
            db.execute("UPDATE command_results SET state = 'lost', ended = ?1 WHERE run_id = ?2 AND device_id = ?3 AND state = 'running'", params![now(), run, d])?;
            if let Some(event) = event {
                outcome(&db, event, "lost", None);
            }
        }
    }
    Ok(Json(json!({ "ok": true, "stopping": mine.len() })))
}

/// The runs that went to computer [id], newest first, for its page: each
/// with how it went there.
pub fn recent_for(db: &Connection, id: i64, limit: i64) -> rusqlite::Result<Vec<Value>> {
    settle_lost(db, now());
    db.prepare(
        "SELECT c.id, c.by_name, c.command, c.run_as, c.created, r.state, r.exit_code FROM command_results r
         JOIN command_runs c ON c.id = r.run_id WHERE r.device_id = ?1 ORDER BY c.id DESC LIMIT ?2",
    )?
    .query_map(params![id, limit], |r| {
        Ok(json!({
            "id": r.get::<_, i64>(0)?,
            "by": r.get::<_, String>(1)?,
            "command": first_line(&r.get::<_, String>(2)?),
            "run_as": r.get::<_, String>(3)?,
            "created": r.get::<_, i64>(4)?,
            "state": r.get::<_, String>(5)?,
            "exit": r.get::<_, Option<i64>>(6)?,
        }))
    })?
    .collect()
}

pub async fn for_device(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    crate::devices::manageable(&db, &user, id)?;
    Ok(Json(json!({ "runs": recent_for(&db, id, KEEP_RUNS)? })))
}

/// What computer [device]'s agent says of a run it was sent: only about a
/// run sent to it, and only while that's running there.
pub fn heard(app: &App, device: i64, message: &Value) {
    let Some(run) = message["id"].as_i64() else { return };
    let db = app.db.lock().unwrap();
    let row: Option<(String, Option<i64>, i64)> = db
        .query_row(
            "SELECT state, event_id, length(CAST(output AS BLOB)) FROM command_results WHERE run_id = ?1 AND device_id = ?2",
            params![run, device],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .ok()
        .flatten();
    let Some((state, event, size)) = row else { return };
    if state != "running" {
        return;
    }
    match message["type"].as_str() {
        Some("command_started") => {
            let account: String = message["account"].as_str().unwrap_or("").chars().take(64).collect();
            let _ = db.execute("UPDATE command_results SET account = ?1 WHERE run_id = ?2 AND device_id = ?3", params![account, run, device]);
        }
        Some("command_output") => {
            let data = message["data"].as_str().unwrap_or("");
            let room = MAX_OUTPUT.saturating_sub(size as usize);
            let (kept, cut) = cut_at(data, room);
            let _ = db.execute(
                "UPDATE command_results SET output = output || ?1, cut = cut OR ?2 WHERE run_id = ?3 AND device_id = ?4",
                params![kept, cut, run, device],
            );
        }
        Some("command_done") => {
            let state = match message["state"].as_str() {
                Some(s @ ("done" | "failed" | "timed_out" | "stopped" | "not_allowed" | "no_user" | "error")) => s,
                _ => "error",
            };
            let exit = message["exit"].as_i64();
            let _ = db.execute(
                "UPDATE command_results SET state = ?1, exit_code = ?2, cut = cut OR ?3, ended = ?4 WHERE run_id = ?5 AND device_id = ?6",
                params![state, exit, message["cut"].as_bool() == Some(true), now(), run, device],
            );
            if let Some(event) = event {
                outcome(&db, event, state, exit);
            }
            crate::log_line!("device #{device}: run {run} {state}{}", exit.map(|e| format!(" (exit {e})")).unwrap_or_default());
        }
        _ => {}
    }
}

/// [text] cut to at most [room] bytes, on a character's edge, and whether
/// anything was cut.
fn cut_at(text: &str, room: usize) -> (&str, bool) {
    if text.len() <= room {
        return (text, false);
    }
    let mut end = room;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    (&text[..end], true)
}

/// Run Command on or off for the whole server (Server > Features; the
/// settings' `run_command`, for admins, checked there).
pub fn switch(db: &Connection, user: &User, ip: &ClientIp, on: bool) -> rusqlite::Result<()> {
    if on != enabled(db) {
        db.execute(
            "INSERT INTO settings (key, value) VALUES ('run_command', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![if on { "on" } else { "off" }],
        )?;
        activity::record(db, Actor::User(user), if on { "run_command_on" } else { "run_command_off" }, None, json!({}), ip);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn person(id: i64, role: &str) -> User {
        User { id, name: format!("P{id}"), username: format!("p{id}"), role: role.into(), two_step: false }
    }

    fn rig(name: &str) -> Arc<App> {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-commands-{name}-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch(
            r#"INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0), (3, 'Kim', 'kim', 'x', 'member', 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, about) VALUES (7, 'Desk', 2, '', 'ask', 'f7', 's', 0, 0, '{"run_command":true}');
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, about) VALUES (9, 'Laptop', 3, '', 'ask', 'f9', 's', 0, 0, '{"run_command":true}');
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, about) VALUES (10, 'Old', 2, '', 'ask', 'f10', 's', 0, 0, '{}');
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, about) VALUES (11, 'Quiet', 2, '', 'ask', 'f11', 's', 0, 0, '{"run_command":false}');
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary, about) VALUES (8, 'Helped', 2, '', 'ask', 'f8', 's', 0, 0, 1, '{"run_command":true}');
             INSERT INTO device_shares (device_id, user_id) VALUES (7, 3);"#,
        ).unwrap();
        app
    }

    fn ask(devices: &[i64], command: &str) -> Ask {
        Ask { devices: devices.to_vec(), command: command.into(), run_as: "agent".into(), timeout: 60 }
    }

    async fn run_as(app: &Arc<App>, who: User, a: Ask) -> Result<i64, StatusCode> {
        run(State(app.clone()), who, ClientIp::default(), Json(a)).await.map(|j| j.0["id"].as_i64().unwrap()).map_err(|e| e.0)
    }

    #[tokio::test]
    async fn only_whoever_manages_every_computer_runs_and_never_on_a_help_session() {
        let app = rig("who");
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        // Shared with Kim, but not hers to manage: as if it weren't there.
        assert_eq!(run_as(&app, person(3, "member"), ask(&[7], "echo hi")).await, Err(StatusCode::NOT_FOUND));
        // Sam's own and Kim's together: nothing runs, not even on Sam's.
        assert_eq!(run_as(&app, person(2, "member"), ask(&[7, 9], "echo hi")).await, Err(StatusCode::NOT_FOUND));
        assert!(told.try_recv().is_err(), "nothing sent");
        // A help session's computer: never.
        assert_eq!(run_as(&app, person(2, "member"), ask(&[8], "echo hi")).await, Err(StatusCode::CONFLICT));
        // Its owner, and an admin.
        let run = run_as(&app, person(2, "member"), ask(&[7], "echo hi")).await.unwrap();
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!((m["type"].as_str(), m["id"].as_i64(), m["command"].as_str(), m["run_as"].as_str()), (Some("command"), Some(run), Some("echo hi"), Some("agent")));
        assert!(run_as(&app, person(1, "admin"), ask(&[7, 9], "echo hi")).await.is_ok());
        // In Activity before it went, one entry for each computer.
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'command_run'", [], |r| r.get(0)).unwrap();
        assert_eq!(n, 3);
        // Turned off for the server: refused, for an admin too.
        app.db.lock().unwrap().execute("INSERT INTO settings (key, value) VALUES ('run_command', 'off')", []).unwrap();
        assert_eq!(run_as(&app, person(1, "admin"), ask(&[7], "echo hi")).await, Err(StatusCode::FORBIDDEN));
    }

    #[tokio::test]
    async fn what_isnt_a_command_is_refused() {
        let app = rig("refused");
        let admin = || person(1, "admin");
        assert_eq!(run_as(&app, admin(), ask(&[7], "   \n")).await, Err(StatusCode::BAD_REQUEST));
        assert_eq!(run_as(&app, admin(), ask(&[7], &"x".repeat(MAX_COMMAND + 1))).await, Err(StatusCode::BAD_REQUEST));
        assert!(run_as(&app, admin(), ask(&[7], &"x".repeat(MAX_COMMAND))).await.is_ok());
        assert_eq!(run_as(&app, admin(), ask(&[], "echo")).await, Err(StatusCode::BAD_REQUEST));
        assert_eq!(run_as(&app, admin(), Ask { timeout: 45, ..ask(&[7], "echo") }).await, Err(StatusCode::BAD_REQUEST));
        assert_eq!(run_as(&app, admin(), Ask { run_as: "root".into(), ..ask(&[7], "echo") }).await, Err(StatusCode::BAD_REQUEST));
    }

    #[tokio::test]
    async fn each_computer_says_how_it_went_and_nothing_is_queued() {
        let app = rig("states");
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let (old, mut told_old) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(10, old);
        let (quiet, mut told_quiet) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(11, quiet);
        let admin = person(1, "admin");
        // Laptop (9) is offline.
        let run = run_as(&app, admin.clone(), ask(&[7, 9, 10, 11], "uname -a")).await.unwrap();
        assert!(told.try_recv().is_ok());
        assert!(told_old.try_recv().is_err(), "an agent from before isn't asked");
        assert!(told_quiet.try_recv().is_err(), "nor one where it's turned off");
        let state = |app: &Arc<App>| {
            let v = view(&app.db.lock().unwrap(), &admin, run).unwrap();
            v["results"].as_array().unwrap().iter().map(|r| (r["name"].as_str().unwrap().to_owned(), r["state"].as_str().unwrap().to_owned())).collect::<Vec<_>>()
        };
        assert_eq!(
            state(&app),
            [("Desk", "running"), ("Laptop", "offline"), ("Old", "update"), ("Quiet", "not_allowed")].map(|(a, b)| (a.to_owned(), b.to_owned()))
        );
        // Its agent's word: who it runs as, what it prints, how it ended.
        crate::agents::handle(&app, 7, &json!({ "type": "command_started", "id": run, "account": "root" }).to_string());
        crate::agents::handle(&app, 7, &json!({ "type": "command_output", "id": run, "data": "Linux desk " }).to_string());
        crate::agents::handle(&app, 7, &json!({ "type": "command_output", "id": run, "data": "6.1\n" }).to_string());
        // Another computer can't speak for it.
        crate::agents::handle(&app, 9, &json!({ "type": "command_output", "id": run, "data": "forged" }).to_string());
        crate::agents::handle(&app, 7, &json!({ "type": "command_done", "id": run, "state": "failed", "exit": 3 }).to_string());
        // Said once: nothing after it's done counts.
        crate::agents::handle(&app, 7, &json!({ "type": "command_output", "id": run, "data": "late" }).to_string());
        let v = view(&app.db.lock().unwrap(), &admin, run).unwrap();
        let desk = &v["results"][0];
        assert_eq!((desk["state"].as_str(), desk["exit"].as_i64(), desk["output"].as_str(), desk["account"].as_str()), (Some("failed"), Some(3), Some("Linux desk 6.1\n"), Some("root")));
        assert_eq!(v["results"][1]["output"], "");
        // Activity has the outcome.
        let detail: String = app.db.lock().unwrap().query_row("SELECT detail FROM events WHERE kind = 'command_run' AND device_id = 7", [], |r| r.get(0)).unwrap();
        let detail: Value = serde_json::from_str(&detail).unwrap();
        assert_eq!((detail["command"].as_str(), detail["outcome"].as_str(), detail["exit"].as_i64()), (Some("uname -a"), Some("failed"), Some(3)));
    }

    #[tokio::test]
    async fn a_run_sent_to_an_older_agent_before_its_hello_ends_as_update_the_agent() {
        let app = rig("hello");
        // Desk just put back to a build from before: connected, but its
        // newer about is still on file until it says hello.
        let (desk, _told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let admin = person(1, "admin");
        let run = run_as(&app, admin.clone(), ask(&[7], "uname -a")).await.unwrap();
        crate::agents::handle(&app, 7, &json!({ "type": "hello", "about": { "host": "desk" }, "agent": {} }).to_string());
        let v = view(&app.db.lock().unwrap(), &admin, run).unwrap();
        assert_eq!(v["results"][0]["state"], "update");
        let detail: String = app.db.lock().unwrap().query_row("SELECT detail FROM events WHERE kind = 'command_run'", [], |r| r.get(0)).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&detail).unwrap()["outcome"], "update");
        // A current agent's hello (a reconnect mid-run) leaves its runs be.
        crate::agents::handle(&app, 7, &json!({ "type": "hello", "about": { "run_command": true }, "agent": {} }).to_string());
        let again = run_as(&app, admin.clone(), ask(&[7], "sleep 5")).await.unwrap();
        crate::agents::handle(&app, 7, &json!({ "type": "hello", "about": { "run_command": false }, "agent": {} }).to_string());
        assert_eq!(view(&app.db.lock().unwrap(), &admin, again).unwrap()["results"][0]["state"], "running");
    }

    #[tokio::test]
    async fn output_is_cut_at_256_kb() {
        let app = rig("cut");
        let (desk, _told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let run = run_as(&app, person(2, "member"), ask(&[7], "yes")).await.unwrap();
        let chunk = "é".repeat(50_000);
        for _ in 0..4 {
            crate::agents::handle(&app, 7, &json!({ "type": "command_output", "id": run, "data": chunk }).to_string());
        }
        let v = view(&app.db.lock().unwrap(), &person(2, "member"), run).unwrap();
        let out = v["results"][0]["output"].as_str().unwrap();
        assert!(out.len() <= MAX_OUTPUT && out.len() > MAX_OUTPUT - 4, "{}", out.len());
        assert_eq!(v["results"][0]["cut"], true);
    }

    #[tokio::test]
    async fn a_run_is_seen_and_stopped_only_by_whoever_manages_the_computer() {
        let app = rig("see");
        let (desk, mut told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let run = run_as(&app, person(1, "admin"), ask(&[7], "sleep 100")).await.unwrap();
        let _ = told.try_recv();
        assert!(view(&app.db.lock().unwrap(), &person(2, "member"), run).is_ok(), "its owner");
        assert_eq!(view(&app.db.lock().unwrap(), &person(3, "member"), run).err().map(|e| e.0), Some(StatusCode::NOT_FOUND), "shared with, not managed");
        let stopped = stop(State(app.clone()), person(3, "member"), Path(run), None).await.unwrap();
        assert_eq!(stopped.0["stopping"], 0);
        assert!(told.try_recv().is_err());
        let stopped = stop(State(app.clone()), person(2, "member"), Path(run), None).await.unwrap();
        assert_eq!(stopped.0["stopping"], 1);
        let m: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!((m["type"].as_str(), m["id"].as_i64()), (Some("command_stop"), Some(run)));
        // Its page lists it, for its owner; not for Kim.
        assert_eq!(for_device(State(app.clone()), person(2, "member"), Path(7)).await.unwrap().0["runs"][0]["id"], run);
        assert!(for_device(State(app.clone()), person(3, "member"), Path(7)).await.is_err());
    }

    #[tokio::test]
    async fn a_run_never_heard_from_again_is_lost_and_old_runs_are_forgotten() {
        let app = rig("lost");
        let (desk, _told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let run = run_as(&app, person(2, "member"), ask(&[7], "sleep 100")).await.unwrap();
        settle_lost(&app.db.lock().unwrap(), now() + 60 + LOST_AFTER - 1);
        assert_eq!(view(&app.db.lock().unwrap(), &person(2, "member"), run).unwrap()["results"][0]["state"], "running");
        settle_lost(&app.db.lock().unwrap(), now() + 60 + LOST_AFTER + 1);
        assert_eq!(view(&app.db.lock().unwrap(), &person(2, "member"), run).unwrap()["results"][0]["state"], "lost");
        // (To Quiet, where they end at once: one still running is kept.)
        for _ in 0..KEEP_RUNS + 5 {
            run_as(&app, person(2, "member"), ask(&[11], "true")).await.unwrap();
        }
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM command_runs", [], |r| r.get(0)).unwrap();
        assert_eq!(n, KEEP_RUNS);
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM command_results", [], |r| r.get(0)).unwrap();
        assert_eq!(n, KEEP_RUNS, "results go with their run");
        prune(&app.db.lock().unwrap(), now() + KEEP_DAYS * 86_400 + 1);
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM command_runs", [], |r| r.get(0)).unwrap();
        assert_eq!(n, 0);
    }

    #[tokio::test]
    async fn stop_ends_a_run_at_once_where_the_agent_has_dropped() {
        let app = rig("dropped");
        let (desk, _told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let run = run_as(&app, person(2, "member"), ask(&[7], "sleep 100")).await.unwrap();
        app.agents.lock().unwrap().remove(&7);
        let stopped = stop(State(app.clone()), person(2, "member"), Path(run), None).await.unwrap();
        assert_eq!(stopped.0["stopping"], 1);
        assert_eq!(view(&app.db.lock().unwrap(), &person(2, "member"), run).unwrap()["results"][0]["state"], "lost");
        let detail: String = app.db.lock().unwrap().query_row("SELECT detail FROM events WHERE kind = 'command_run'", [], |r| r.get(0)).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&detail).unwrap()["outcome"], "lost");
    }

    #[tokio::test]
    async fn a_run_still_running_is_never_forgotten() {
        let app = rig("keep");
        let (desk, _told) = crate::agents::test_live();
        app.agents.lock().unwrap().insert(7, desk);
        let first = run_as(&app, person(2, "member"), ask(&[7], "sleep 100")).await.unwrap();
        for _ in 0..KEEP_RUNS + 5 {
            run_as(&app, person(2, "member"), ask(&[11], "true")).await.unwrap();
        }
        assert_eq!(view(&app.db.lock().unwrap(), &person(2, "member"), first).unwrap()["results"][0]["state"], "running");
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM command_runs", [], |r| r.get(0)).unwrap();
        assert_eq!(n, KEEP_RUNS + 1, "the newest 50 and the one still running");
    }

    #[test]
    fn a_run_is_named_by_its_first_line() {
        assert_eq!(first_line("  uname -a  "), "uname -a");
        assert_eq!(first_line("echo one\necho two"), "echo one…");
        assert_eq!(first_line(&"a".repeat(130)), format!("{}…", "a".repeat(120)));
        assert_eq!(verdict(&json!({ "run_command": true })), "ok");
        assert_eq!(verdict(&json!({ "run_command": false })), "off");
        assert_eq!(verdict(&json!({})), "update");
    }

    #[tokio::test]
    async fn only_an_admin_turns_it_off_for_the_server() {
        let app = rig("switch");
        let change = |on| serde_json::from_value::<crate::settings::Change>(json!({ "run_command": on })).unwrap();
        assert!(crate::settings::set(State(app.clone()), person(2, "member"), ClientIp::default(), Json(change(false))).await.is_err());
        assert!(enabled(&app.db.lock().unwrap()));
        let _ = crate::settings::set(State(app.clone()), person(1, "admin"), ClientIp::default(), Json(change(false))).await.unwrap();
        assert!(!enabled(&app.db.lock().unwrap()));
        // Said again: nothing new in Activity.
        let _ = crate::settings::set(State(app.clone()), person(1, "admin"), ClientIp::default(), Json(change(false))).await.unwrap();
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'run_command_off'", [], |r| r.get(0)).unwrap();
        assert_eq!(n, 1);
    }
}
