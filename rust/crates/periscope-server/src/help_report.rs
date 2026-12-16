//! Session Reports: one for every help session (Get Help on a computer, a
//! phone being helped, Share My Screen), kept for [KEEP_DAYS] and shown to
//! the helpers who were in it and to admins.
//!
//! What the server saw is in Activity already (who joined and left, control
//! changing hands, invites, Privacy Mode, Block Input, how it ended), under
//! the help session's own computer number, which is never given out again
//! (devices.rs's next_device_id): the report reads it from there. What only
//! the computer saw (the chat, files, the person's answers, the clipboard,
//! Draw, its log) goes over the data channel between the two ends, so a
//! help session's agent from 1.0.0-dev23 on sends it here as the session
//! ends ([upload]): the transcript up to [MOST_TRANSCRIPT], its log up to
//! [MOST_LOG]. A phone or a browser being helped, an older agent, or one
//! that crashed sends none, and the report says which.
//!
//! A row is made as the help session starts ([open]), with the computer's
//! secret, so its agent can still send its part once the session is over
//! (the helper's End Help Session has removed the computer by then).

use std::sync::Arc;

use axum::Json;
use axum::body::Bytes;
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::auth::{ApiError, ApiResult, User, now};

/// How long a report is kept after its session (Activity's own 90 days).
pub const KEEP_DAYS: i64 = 90;

/// The most of the transcript the agent sends (it cuts it, and says so).
pub const MOST_TRANSCRIPT: usize = 1 << 20;

/// The most of the agent's log for the session (the agent's own cap).
pub const MOST_LOG: usize = 256 << 10;

/// The most an upload may be: the two, as JSON, with room.
pub const MOST_UPLOAD: usize = MOST_TRANSCRIPT + 2 * MOST_LOG + 64 * 1024;

/// How long after its session ends the agent may still send its part (an
/// agent whose network went comes back, is told it's over, and sends it).
const UPLOAD_FOR: i64 = 86_400;

/// How long after the end the agent's part is waited for before the
/// report says it never came.
const WAIT_FOR: i64 = 60;

/// What the agent's transcript may hold, and how much of each.
const ENTRY_TYPES: &[&str] = &["chat", "file", "asked", "draw", "clipboard"];

/// Who ended it: the person being helped, a helper (End Help Session), or
/// nobody (the connection went and didn't come back).
pub const HOW: &[&str] = &["person", "helper", "lost"];

/// A help session starting: its report, from now. [secret] is the hash the
/// computer's row keeps.
pub fn open(db: &Connection, id: i64, name: &str, owner: i64, owner_name: &str, secret: &str, about: &Value, at: i64) {
    if let Err(e) = db.execute(
        "INSERT INTO help_reports (device_id, name, owner_id, owner_name, secret, about, started)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (device_id) DO NOTHING",
        params![id, name, owner, owner_name, secret, about.to_string(), at],
    ) {
        crate::log_line!("help report not started (#{id}): {e}");
    }
}

/// A help session over: [how] it ended (one of [HOW]), and [by] whom when a
/// helper ended it. Read from the computer's row, which is still there:
/// its name, what it is, what its agent can send.
pub fn finish(db: &Connection, id: i64, how: &str, by: Option<&str>) {
    debug_assert!(HOW.contains(&how));
    let row: Option<(String, i64, String, String, String, String, i64)> = db
        .query_row(
            "SELECT d.name, d.owner_id, u.name, d.secret, d.about, d.agent, d.created FROM devices d JOIN users u ON u.id = d.owner_id WHERE d.id = ?1 AND d.temporary",
            params![id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?)),
        )
        .optional()
        .ok()
        .flatten();
    let Some((name, owner, owner_name, secret, about, agent, created)) = row else { return };
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    // One from before this server kept reports (it updated mid-session).
    open(db, id, &name, owner, &owner_name, &secret, &about, created);
    let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
    let kind = kind_of(&agent);
    if let Err(e) = db.execute(
        "UPDATE help_reports SET name = ?2, about = ?3, kind = ?4, ended = ?5, how = ?6, ended_by = ?7 WHERE device_id = ?1 AND ended IS NULL",
        params![id, name, about.to_string(), kind, now(), how, by],
    ) {
        crate::log_line!("help report not finished (#{id}): {e}");
    }
}

/// What's being helped, from its agent's hello: "computer" (an agent that
/// sends its part), "older" (one from before), "phone" (the app), "browser"
/// (Share My Screen).
fn kind_of(agent: &Value) -> &'static str {
    if agent["browser"] == true {
        "browser"
    } else if agent["version"] == "app" {
        "phone"
    } else if agent["report"] == true {
        "computer"
    } else {
        "older"
    }
}

/// Reports gone past [KEEP_DAYS] (with Activity's pruning, once a day).
pub fn prune(db: &Connection, at: i64) {
    let cutoff = at - KEEP_DAYS * 86_400;
    if let Err(e) = db.execute("DELETE FROM help_reports WHERE COALESCE(ended, started) < ?1", params![cutoff]) {
        crate::log_line!("help reports not pruned: {e}");
    }
}

/// The agent's part, as it sends it: what happened there, in order, and its
/// log. Cleaned and capped here whatever it says.
fn cleaned(body: &Value) -> Option<(Value, String, bool)> {
    let clip = |v: &Value, most: usize| v.as_str().map(|s| s.chars().filter(|c| !c.is_control() || *c == '\n').take(most).collect::<String>());
    let mut entries = Vec::new();
    let mut size = 0usize;
    let mut cut = body["cut"] == true;
    for e in body["entries"].as_array()?.iter() {
        let Some(at) = e["at"].as_i64() else { continue };
        let Some(kind) = e["type"].as_str().filter(|k| ENTRY_TYPES.contains(k)) else { continue };
        let mut out = json!({ "at": at, "type": kind });
        match kind {
            "chat" => {
                out["from"] = clip(&e["from"], 120).unwrap_or_default().into();
                out["here"] = (e["here"] == true).into();
                if e["picture"] == true {
                    out["picture"] = true.into();
                } else {
                    out["text"] = clip(&e["text"], 4000).unwrap_or_default().into();
                }
            }
            "file" => {
                out["name"] = clip(&e["name"], 260).unwrap_or_default().into();
                out["incoming"] = (e["incoming"] == true).into();
                out["size"] = e["size"].as_u64().map_or(Value::Null, Into::into);
                out["bytes"] = e["bytes"].as_u64().unwrap_or(0).into();
                out["outcome"] = match e["outcome"].as_str() {
                    Some(o @ ("done" | "stopped" | "canceled" | "failed")) => o,
                    _ => "failed",
                }
                .into();
            }
            "asked" => {
                out["who"] = clip(&e["who"], 120).unwrap_or_default().into();
                out["answer"] = match e["answer"].as_str() {
                    Some(a @ ("allowed" | "view_only" | "ten_minutes" | "denied")) => a,
                    _ => "denied",
                }
                .into();
                out["asked_at"] = e["asked_at"].as_i64().unwrap_or(at).into();
            }
            "draw" => out["who"] = clip(&e["who"], 120).unwrap_or_default().into(),
            "clipboard" => {
                out["to"] = (e["to"] == true).into();
                out["what"] = match e["what"].as_str() {
                    Some(w @ ("text" | "picture" | "files")) => w,
                    _ => "text",
                }
                .into();
                out["count"] = e["count"].as_u64().unwrap_or(1).min(1_000_000).into();
            }
            _ => continue,
        }
        size += out.to_string().len();
        if size > MOST_TRANSCRIPT {
            cut = true;
            break;
        }
        entries.push(out);
    }
    let mut log = body["log"].as_str().unwrap_or("").to_owned();
    let mut log_cut = body["log_cut"] == true;
    if log.len() > MOST_LOG {
        let mut at = log.len() - MOST_LOG;
        while !log.is_char_boundary(at) {
            at += 1;
        }
        log = log[at..].to_owned();
        log_cut = true;
    }
    let person = clip(&body["person"], 120).filter(|p| !p.trim().is_empty());
    Some((json!({ "entries": entries, "cut": cut, "log_cut": log_cut, "person": person }), log, true))
}

/// The help session's agent sends its part, as it ends: by its computer's
/// number and secret, while its session is on or up to [UPLOAD_FOR] after.
pub async fn upload(State(app): State<Arc<App>>, headers: HeaderMap, body: Bytes) -> Response {
    let Some((id, secret)) = crate::agents::credentials_of(&headers) else {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    if body.len() > MOST_UPLOAD {
        return (StatusCode::PAYLOAD_TOO_LARGE, "That's more than a report keeps.").into_response();
    }
    let Ok(body) = serde_json::from_slice::<Value>(&body) else {
        return (StatusCode::BAD_REQUEST, "That isn't a report.").into_response();
    };
    let Some((part, log, _)) = cleaned(&body) else {
        return (StatusCode::BAD_REQUEST, "That isn't a report.").into_response();
    };
    let db = app.db.lock().unwrap();
    let found: Option<(String, i64, Option<i64>, bool)> = db
        .query_row("SELECT secret, started, ended, uploaded IS NOT NULL FROM help_reports WHERE device_id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
        .optional()
        .ok()
        .flatten();
    let Some((stored, started, ended, sent)) = found else {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    if stored != crate::devices::secret_hash(&secret) {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    }
    let at = now();
    if ended.is_some_and(|t| t + UPLOAD_FOR < at) {
        return (StatusCode::GONE, "This help session's report is closed.").into_response();
    }
    // Sent once: a second (a retry after it went) never replaces the first.
    if sent {
        return (StatusCode::CONFLICT, "This help session's report is already in.").into_response();
    }
    // The computer's clock may be off: its times moved onto the server's
    // (by how far apart the two were as it sent them), and kept within the
    // session, so the timeline reads in the order things happened.
    let mut part = part;
    let by = body["now"].as_i64().map_or(0, |then| at - then);
    on_server_clock(&mut part, by, started, ended.unwrap_or(at));
    match db.execute(
        "UPDATE help_reports SET part = ?2, log = ?3, uploaded = ?4 WHERE device_id = ?1 AND uploaded IS NULL",
        params![id, part.to_string(), log, at],
    ) {
        Ok(1) => {
            crate::log_line!("help report: #{id} sent its part ({} entries, log {} bytes)", part["entries"].as_array().map_or(0, Vec::len), log.len());
            (StatusCode::OK, "Kept.").into_response()
        }
        Ok(_) => (StatusCode::CONFLICT, "This help session's report is already in.").into_response(),
        Err(e) => {
            crate::log_line!("help report not kept (#{id}): {e}");
            (StatusCode::INTERNAL_SERVER_ERROR, "Couldn't keep the report.").into_response()
        }
    }
}

/// The agent's times ([part]'s entries) moved [by] seconds onto the
/// server's clock and kept between [from] and [to].
fn on_server_clock(part: &mut Value, by: i64, from: i64, to: i64) {
    let to = to.max(from);
    for e in part["entries"].as_array_mut().into_iter().flatten() {
        for key in ["at", "asked_at"] {
            if let Some(t) = e[key].as_i64() {
                e[key] = (t.saturating_add(by)).clamp(from, to).into();
            }
        }
    }
}

/// Who may see a report, as SQL on `r` (the help_reports row), with ?1
/// whether the reader is an admin and ?2 their id: an admin, or a helper
/// who was in it (made its link, or was let in by the person at the
/// computer: asking to connect, or an invite used, isn't being in it). Only
/// what they did since their account was made: a removed person's id is
/// given to the next account, and their old entries stay.
const SEES: &str = "(?1 OR (r.owner_id = ?2 AND r.started >= (SELECT created FROM users WHERE id = ?2))
     OR EXISTS (SELECT 1 FROM events e WHERE e.device_id = r.device_id AND e.actor_id = ?2
                AND e.kind IN ('help_started', 'session_start', 'session_joined')
                AND e.at >= (SELECT created FROM users WHERE id = ?2)))";

/// Whether [user] may see help session [id]'s report (and there is one).
pub fn may_see(db: &Connection, user: &User, id: i64) -> rusqlite::Result<bool> {
    db.query_row(
        &format!("SELECT EXISTS (SELECT 1 FROM help_reports r WHERE r.device_id = ?3 AND {SEES})"),
        params![user.admin(), user.id, id],
        |r| r.get(0),
    )
}

#[derive(Deserialize, Default)]
pub struct Page {
    /// Reports that started before this one (its id), for the next page.
    before: Option<i64>,
    limit: Option<i64>,
}

/// The reports [user] may see, newest first, a page at a time.
pub async fn list(State(app): State<Arc<App>>, user: User, Query(p): Query<Page>) -> ApiResult<Json<Value>> {
    let page = p.limit.unwrap_or(50).clamp(1, 200);
    let db = app.db.lock().unwrap();
    prune(&db, now());
    let mut q = db.prepare(&format!(
        "SELECT r.device_id, r.name, r.about, r.owner_name, r.started, r.ended, r.how, r.kind, r.uploaded IS NOT NULL,
                r.ended_by, (SELECT json_group_array(DISTINCT actor_name) FROM events e WHERE e.device_id = r.device_id AND e.actor_name IS NOT NULL
                   AND e.kind IN ('help_started', 'session_start', 'session_joined'))
         FROM help_reports r
         WHERE (?3 IS NULL OR r.device_id < ?3) AND {SEES}
         ORDER BY r.device_id DESC LIMIT ?4"
    ))?;
    let at = now();
    let rows = q
        .query_map(params![user.admin(), user.id, p.before, page + 1], |r| {
            let about: Value = serde_json::from_str(&r.get::<_, String>(2)?).unwrap_or(Value::Null);
            let started: i64 = r.get(4)?;
            let ended: Option<i64> = r.get(5)?;
            let helpers: Vec<String> = serde_json::from_str(&r.get::<_, String>(10)?).unwrap_or_default();
            let kind: Option<String> = r.get(7)?;
            Ok(json!({
                "id": r.get::<_, i64>(0)?,
                "computer": r.get::<_, String>(1)?,
                "os": about["name"],
                "helper": r.get::<_, String>(3)?,
                "helpers": helpers,
                "started": started,
                "ended": ended,
                "seconds": ended.unwrap_or(at) - started,
                "how": r.get::<_, Option<String>>(6)?,
                "ended_by": r.get::<_, Option<String>>(9)?,
                "source": source(kind.as_deref(), r.get(8)?, ended, at),
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let more = rows.len() as i64 > page;
    Ok(Json(json!({ "reports": rows.into_iter().take(page as usize).collect::<Vec<_>>(), "more": more, "keep_days": KEEP_DAYS })))
}

/// Where the computer's part of a report stands: "agent" (it came),
/// "live" (the session is still on), "waiting" (just ended, on its way),
/// "missing" (it should have come and didn't: the agent crashed or never
/// came back), "older" (an agent from before reports), "phone", "browser"
/// (only what the server saw, by design).
fn source(kind: Option<&str>, uploaded: bool, ended: Option<i64>, at: i64) -> &'static str {
    if uploaded {
        return "agent";
    }
    match (kind, ended) {
        (_, None) => "live",
        (Some("phone"), _) => "phone",
        (Some("browser"), _) => "browser",
        (Some("older"), _) => "older",
        (_, Some(t)) if at - t < WAIT_FOR => "waiting",
        _ => "missing",
    }
}

/// One help session's report, put together: the header, who was in it,
/// and everything in time order (what the server saw, as Activity entries
/// the app and the web word as Activity does, with the computer's own part
/// between them), then the computer's log.
pub async fn get(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let gone = || ApiError::new(StatusCode::NOT_FOUND, "That report isn't there.");
    if !may_see(&db, &user, id)? {
        return Err(gone());
    }
    build(&db, id, now())?.map(Json).ok_or_else(gone)
}

/// The report for help session [id] as of [at], or None if there's none.
pub fn build(db: &Connection, id: i64, at: i64) -> rusqlite::Result<Option<Value>> {
    let row: Option<(String, String, String, i64, Option<i64>, Option<String>, Option<String>, Option<String>, Option<String>, Option<String>, Option<i64>)> = db
        .query_row(
            "SELECT name, about, owner_name, started, ended, how, ended_by, kind, part, log, uploaded FROM help_reports WHERE device_id = ?1",
            params![id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?, r.get(7)?, r.get(8)?, r.get(9)?, r.get(10)?)),
        )
        .optional()?;
    let Some((name, about, helper, started, ended, how, ended_by, kind, part, log, uploaded)) = row else { return Ok(None) };
    // A session still on: what it is, from its computer's row.
    let kind = match kind {
        Some(k) => Some(k),
        None => db
            .query_row("SELECT agent FROM devices WHERE id = ?1", params![id], |r| r.get::<_, String>(0))
            .optional()?
            .map(|a| kind_of(&serde_json::from_str(&a).unwrap_or(Value::Null)).to_owned()),
    };
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    let part: Value = part.as_deref().and_then(|p| serde_json::from_str(p).ok()).unwrap_or(Value::Null);
    // What the server saw: every entry for this computer but the bare
    // connects (each try and retry; who came is in joined and left).
    let mut q = db.prepare(
        "SELECT id, at, actor_name, kind, device_id, device_name, detail FROM events
         WHERE device_id = ?1 AND kind != 'connect' ORDER BY at, id",
    )?;
    let mut timeline: Vec<Value> = q
        .query_map(params![id], |r| {
            let at: i64 = r.get(1)?;
            Ok(json!({
                "at": at,
                "type": "event",
                "event": {
                    "id": r.get::<_, i64>(0)?,
                    "at": at,
                    "actor": r.get::<_, Option<String>>(2)?,
                    "kind": r.get::<_, String>(3)?,
                    "device_id": r.get::<_, Option<i64>>(4)?,
                    "device": r.get::<_, Option<String>>(5)?,
                    "detail": serde_json::from_str::<Value>(&r.get::<_, String>(6)?).unwrap_or(Value::Null),
                },
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let people = people(&timeline);
    // The clipboard is counted, never shown (nor what was on it).
    let mut clipboard = json!({ "to": 0, "from": 0 });
    let mut counts = json!({ "messages": 0, "files": 0, "denied": 0 });
    for e in part["entries"].as_array().into_iter().flatten() {
        match e["type"].as_str() {
            Some("clipboard") => {
                let side = if e["to"] == true { "to" } else { "from" };
                clipboard[side] = (clipboard[side].as_u64().unwrap_or(0) + e["count"].as_u64().unwrap_or(1)).into();
                continue;
            }
            Some("chat") => counts["messages"] = (counts["messages"].as_u64().unwrap_or(0) + 1).into(),
            Some("file") => counts["files"] = (counts["files"].as_u64().unwrap_or(0) + 1).into(),
            Some("asked") if e["answer"] == "denied" => counts["denied"] = (counts["denied"].as_u64().unwrap_or(0) + 1).into(),
            _ => {}
        }
        timeline.push(e.clone());
    }
    // In time order; at the same second, the server's first (who came in
    // before what they said).
    timeline.sort_by_key(|e| (e["at"].as_i64().unwrap_or(0), e["type"] != "event"));
    let end = ended.unwrap_or(at);
    Ok(Some(json!({
        "id": id,
        "computer": name,
        "os": about["name"],
        "system": {
            "os": about["name"],
            "kernel": about["kernel"],
            "arch": about["arch"],
            "desktop": about["desktop"],
            "host": about["host"],
            "gpu": about["gpu"],
        },
        "kind": kind,
        "person": part["person"],
        "helper": helper,
        "started": started,
        "ended": ended,
        "seconds": end - started,
        "how": how,
        "ended_by": ended_by,
        "source": source(kind.as_deref(), uploaded.is_some(), ended, at),
        "people": people,
        "timeline": timeline,
        "clipboard": clipboard,
        "counts": counts,
        "cut": part["cut"] == true,
        "log": log.filter(|l| !l.is_empty()),
        "log_cut": part["log_cut"] == true,
        "keep_days": KEEP_DAYS,
        "expires": end + KEEP_DAYS * 86_400,
    })))
}

/// Who was in it, from who joined and left: each name once, when they
/// first came and last went (None: on at the end), how many times they
/// came, and whether through an invite.
fn people(timeline: &[Value]) -> Vec<Value> {
    let mut out: Vec<Value> = Vec::new();
    let invited: Vec<String> = timeline
        .iter()
        .filter(|e| e["event"]["kind"] == "helper_invite_used")
        .filter_map(|e| e["event"]["detail"]["viewer"].as_str().map(str::to_owned))
        .collect();
    for e in timeline {
        let ev = &e["event"];
        let Some(name) = ev["detail"]["viewer"].as_str() else { continue };
        let at = ev["at"].clone();
        match ev["kind"].as_str() {
            Some("session_start" | "session_joined") => match out.iter_mut().find(|p| p["name"] == name) {
                Some(p) => {
                    p["times"] = (p["times"].as_u64().unwrap_or(1) + 1).into();
                    p["left"] = Value::Null;
                }
                None => out.push(json!({ "name": name, "joined": at, "left": null, "times": 1, "invited": invited.iter().any(|i| i == name) })),
            },
            Some("session_end") => {
                if let Some(p) = out.iter_mut().find(|p| p["name"] == name) {
                    p["left"] = at;
                }
            }
            _ => {}
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn app(tag: &str) -> Arc<App> {
        let dir = std::env::temp_dir().join(format!("periscope-help-report-{tag}-{}", std::process::id()));
        let app = crate::test_app(&dir);
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES
               (1, 'Sam', 'sam', 'x', 'member', 0), (2, 'Kim', 'kim', 'x', 'member', 0),
               (3, 'Pat', 'pat', 'x', 'member', 0), (4, 'Ada', 'ada', 'x', 'admin', 0);",
        ).unwrap();
        app
    }

    fn who(id: i64, name: &str, role: &str) -> User {
        User { id, name: name.into(), username: name.to_lowercase(), role: role.into(), two_step: false }
    }

    /// A help session on #7, Sam's link, as enroll makes it.
    fn helped(db: &Connection, agent: &str, at: i64) {
        db.execute(
            "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, about, agent, created, last_seen, temporary)
             VALUES (7, 'DESK-7', 1, 'Help', 'ask', 'f7', ?1, '{\"name\":\"Windows 11 Pro\",\"arch\":\"x86_64\"}', ?2, ?3, ?3, 1)",
            params![crate::devices::secret_hash("s3cret"), agent, at],
        ).unwrap();
        open(db, 7, "DESK-7", 1, "Sam", &crate::devices::secret_hash("s3cret"), &json!({ "name": "Windows 11 Pro" }), at);
        db.execute(
            "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail) VALUES (?1, 1, 'Sam', 'help_started', 7, 'DESK-7', '{}')",
            params![at],
        ).unwrap();
    }

    fn event(db: &Connection, at: i64, actor: Option<(i64, &str)>, kind: &str, detail: Value) {
        db.execute(
            "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail) VALUES (?1, ?2, ?3, ?4, 7, 'DESK-7', ?5)",
            params![at, actor.map(|a| a.0), actor.map(|a| a.1), kind, detail.to_string()],
        ).unwrap();
    }

    fn bearer(secret: &str) -> HeaderMap {
        let mut h = HeaderMap::new();
        h.insert("authorization", format!("Bearer 7.{secret}").parse().unwrap());
        h
    }

    #[tokio::test]
    async fn a_session_is_put_together_from_what_the_server_and_the_computer_saw() {
        let app = app("whole");
        let t = now() - 600;
        {
            let db = app.db.lock().unwrap();
            helped(&db, r#"{"version":"1.0.0-dev23","report":true}"#, t);
            event(&db, t + 5, Some((1, "Sam")), "connect", json!({ "from": "Sam (Chrome on Linux)" }));
            event(&db, t + 10, Some((1, "Sam")), "session_start", json!({ "viewer": "Sam (Chrome on Linux)" }));
            event(&db, t + 60, Some((1, "Sam")), "helper_invited", json!({ "minutes": 15 }));
            event(&db, t + 90, Some((2, "Kim")), "helper_invite_used", json!({ "viewer": "Kim (Periscope for Linux)" }));
            event(&db, t + 91, Some((2, "Kim")), "connect", json!({ "from": "Kim (Periscope for Linux)" }));
            event(&db, t + 95, Some((2, "Kim")), "session_joined", json!({ "viewer": "Kim (Periscope for Linux)" }));
            event(&db, t + 200, None, "handed_over", json!({ "viewer": "Kim", "by": "Sam" }));
            event(&db, t + 300, None, "session_end", json!({ "viewer": "Sam (Chrome on Linux)", "seconds": 290 }));
            finish(&db, 7, "helper", Some("Kim"));
            db.execute("DELETE FROM devices WHERE id = 7", []).unwrap();
        }
        // The agent's part, after the computer is gone (End Help Session).
        let part = json!({
            "person": "jo",
            "entries": [
                { "at": t + 12, "type": "asked", "who": "Sam", "answer": "allowed", "asked_at": t + 6 },
                { "at": t + 20, "type": "chat", "from": "Sam", "here": false, "text": "Hi, I'm here" },
                { "at": t + 25, "type": "chat", "from": "jo", "here": true, "text": "Thanks\u{0007}!" },
                { "at": t + 40, "type": "file", "name": "fix.reg", "incoming": true, "size": 2048, "bytes": 2048, "outcome": "done" },
                { "at": t + 41, "type": "clipboard", "to": true, "what": "text", "count": 3 },
                { "at": t + 93, "type": "asked", "who": "Kim", "answer": "allowed", "asked_at": t + 92 },
                { "at": t + 99, "type": "nonsense" },
            ],
            "log": "line one\nline two\n",
        });
        let r = upload(State(app.clone()), bearer("s3cret"), Bytes::from(part.to_string())).await;
        assert_eq!(r.status(), StatusCode::OK);
        let report = build(&app.db.lock().unwrap(), 7, now()).unwrap().unwrap();
        assert_eq!(report["computer"], "DESK-7");
        assert_eq!(report["os"], "Windows 11 Pro");
        assert_eq!(report["helper"], "Sam");
        assert_eq!(report["person"], "jo");
        assert_eq!(report["how"], "helper");
        assert_eq!(report["ended_by"], "Kim");
        assert_eq!(report["source"], "agent");
        assert_eq!(report["kind"], "computer");
        assert_eq!(report["clipboard"], json!({ "to": 3, "from": 0 }));
        assert_eq!(report["counts"], json!({ "messages": 2, "files": 1, "denied": 0 }));
        assert_eq!(report["log"], "line one\nline two\n");
        // In time order, the bare connects left out, nonsense dropped,
        // control characters gone from what was said.
        let order: Vec<String> = report["timeline"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| e["event"]["kind"].as_str().or(e["type"].as_str()).unwrap().to_owned())
            .collect();
        assert_eq!(order, ["help_started", "session_start", "asked", "chat", "chat", "file", "helper_invited", "helper_invite_used", "asked", "session_joined", "handed_over", "session_end"]);
        assert_eq!(report["timeline"][4]["text"], "Thanks!");
        // Who was in it, and how they came.
        assert_eq!(report["people"][0]["name"], "Sam (Chrome on Linux)");
        assert_eq!(report["people"][0]["left"], t + 300);
        assert_eq!(report["people"][1]["invited"], true);
        assert_eq!(report["people"][1]["left"], Value::Null);
        // The list says the same of it (who ended it too, for "Kim ended it").
        let listed = list(State(app.clone()), who(1, "Sam", "member"), Query(Page::default())).await.unwrap().0;
        let row = &listed["reports"][0];
        assert_eq!((row["how"].as_str(), row["ended_by"].as_str(), row["source"].as_str()), (Some("helper"), Some("Kim"), Some("agent")));
        let mut helpers: Vec<&str> = row["helpers"].as_array().unwrap().iter().filter_map(Value::as_str).collect();
        helpers.sort_unstable();
        assert_eq!(helpers, ["Kim", "Sam"]);
    }

    #[tokio::test]
    async fn only_helpers_in_it_and_admins_see_a_report() {
        let app = app("who");
        let t = now() - 100;
        {
            let db = app.db.lock().unwrap();
            helped(&db, "{}", t);
            // Kim was let in; Pat asked (and used an invite) and was turned
            // away at the computer.
            event(&db, t + 5, Some((2, "Kim")), "connect", json!({ "from": "Kim" }));
            event(&db, t + 8, Some((2, "Kim")), "session_start", json!({ "viewer": "Kim" }));
            event(&db, t + 9, Some((3, "Pat")), "helper_invite_used", json!({ "viewer": "Pat" }));
            event(&db, t + 10, Some((3, "Pat")), "connect", json!({ "from": "Pat" }));
            finish(&db, 7, "person", None);
        }
        let sees = |u: User| {
            let app = app.clone();
            async move { get(State(app), u, Path(7)).await.is_ok() }
        };
        assert!(sees(who(1, "Sam", "member")).await, "its helper");
        assert!(sees(who(2, "Kim", "member")).await, "a helper who was let in");
        assert!(!sees(who(3, "Pat", "member")).await, "a helper turned away");
        assert!(sees(who(4, "Ada", "admin")).await, "an admin");
        let denied = get(State(app.clone()), who(3, "Pat", "member"), Path(7)).await.err().unwrap();
        assert_eq!(denied.0, StatusCode::NOT_FOUND);
        let listed = |u: User| {
            let app = app.clone();
            async move { list(State(app), u, Query(Page::default())).await.unwrap().0["reports"].as_array().unwrap().len() }
        };
        assert_eq!(listed(who(3, "Pat", "member")).await, 0);
        assert_eq!(listed(who(2, "Kim", "member")).await, 1);
        assert_eq!(listed(who(4, "Ada", "admin")).await, 1);
        // Who was in it, by name: not the one turned away.
        let row = list(State(app.clone()), who(4, "Ada", "admin"), Query(Page::default())).await.unwrap().0["reports"][0].clone();
        let mut helpers: Vec<&str> = row["helpers"].as_array().unwrap().iter().filter_map(Value::as_str).collect();
        helpers.sort_unstable();
        assert_eq!(helpers, ["Kim", "Sam"]);
    }

    #[tokio::test]
    async fn a_removed_helpers_reports_arent_the_next_accounts_with_their_id() {
        let app = app("reuse");
        let t = now() - 1000;
        {
            let db = app.db.lock().unwrap();
            // Lee, the newest account (the highest id), had the link (#7)
            // and was in it.
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (5, 'Lee', 'lee', 'x', 'member', 0)", []).unwrap();
            helped(&db, "{}", t);
            db.execute("UPDATE help_reports SET owner_id = 5 WHERE device_id = 7", []).unwrap();
            event(&db, t + 8, Some((5, "Lee")), "session_start", json!({ "viewer": "Lee" }));
            finish(&db, 7, "person", None);
            // Lee removed (as people.rs does: its reports no longer theirs),
            // and the next account made gets id 9 again.
            crate::people::take_over(&db, 5, 4).unwrap();
            db.execute("DELETE FROM users WHERE id = 5", []).unwrap();
            db.execute("INSERT INTO users (name, username, password, role, created) VALUES ('New', 'new', 'x', 'member', ?1)", params![now()]).unwrap();
            let id: i64 = db.query_row("SELECT id FROM users WHERE username = 'new'", [], |r| r.get(0)).unwrap();
            assert_eq!(id, 5, "the id is given again");
            let owner: Option<i64> = db.query_row("SELECT owner_id FROM help_reports WHERE device_id = 7", [], |r| r.get(0)).unwrap();
            assert_eq!(owner, None);
        }
        let new = who(5, "New", "member");
        assert!(get(State(app.clone()), new.clone(), Path(7)).await.is_err());
        assert_eq!(list(State(app.clone()), new.clone(), Query(Page::default())).await.unwrap().0["reports"].as_array().unwrap().len(), 0);
        // Even with the owner still set (a report from before the fix, or
        // a database restored): the account is newer than the session.
        app.db.lock().unwrap().execute("UPDATE help_reports SET owner_id = 5 WHERE device_id = 7", []).unwrap();
        assert!(get(State(app.clone()), new.clone(), Path(7)).await.is_err());
        assert_eq!(list(State(app.clone()), new, Query(Page::default())).await.unwrap().0["reports"].as_array().unwrap().len(), 0);
        assert!(get(State(app.clone()), who(4, "Ada", "admin"), Path(7)).await.is_ok(), "an admin still reads it");
    }

    #[tokio::test]
    async fn activity_says_which_help_sessions_have_a_report_to_open() {
        let app = app("activity");
        let t = now() - 100;
        {
            let db = app.db.lock().unwrap();
            helped(&db, "{}", t);
            // One from before reports: in Activity, with no report.
            db.execute(
                "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail) VALUES (?1, 1, 'Sam', 'help_started', 6, 'OLD-6', '{}')",
                params![t - 50],
            ).unwrap();
        }
        let events = crate::activity::list(State(app.clone()), who(4, "Ada", "admin"), Query(Default::default())).await.unwrap().0;
        let report_of = |device: i64| events["events"].as_array().unwrap().iter().find(|e| e["device_id"] == device).unwrap()["report"].clone();
        assert_eq!(report_of(7), true);
        assert_eq!(report_of(6), false);
    }

    #[tokio::test]
    async fn a_part_is_sent_once_and_after_the_computer_is_gone() {
        let app = app("once");
        let t = now() - 100;
        {
            let db = app.db.lock().unwrap();
            helped(&db, r#"{"report":true}"#, t);
            finish(&db, 7, "person", None);
            // The person closed the window: the computer goes first.
            db.execute("DELETE FROM devices WHERE id = 7", []).unwrap();
        }
        let first = json!({ "entries": [{ "at": t + 5, "type": "chat", "from": "jo", "here": true, "text": "first" }] }).to_string();
        let second = json!({ "entries": [{ "at": t + 6, "type": "chat", "from": "jo", "here": true, "text": "second" }] }).to_string();
        assert_eq!(upload(State(app.clone()), bearer("s3cret"), Bytes::from(first)).await.status(), StatusCode::OK);
        assert_eq!(upload(State(app.clone()), bearer("s3cret"), Bytes::from(second)).await.status(), StatusCode::CONFLICT);
        let report = build(&app.db.lock().unwrap(), 7, now()).unwrap().unwrap();
        let said: Vec<&str> = report["timeline"].as_array().unwrap().iter().filter_map(|e| e["text"].as_str()).collect();
        assert_eq!(said, ["first"]);
    }

    #[tokio::test]
    async fn a_computer_with_its_clock_off_lands_on_the_servers() {
        let app = app("clock");
        let t = now() - 600;
        {
            let db = app.db.lock().unwrap();
            helped(&db, r#"{"report":true}"#, t);
            event(&db, t + 30, Some((1, "Sam")), "session_start", json!({ "viewer": "Sam" }));
            finish(&db, 7, "person", None);
        }
        // Seven minutes fast: what it says happened at t + 40 (its t + 460),
        // and one it puts past the end, which can't be.
        let fast = 7 * 60;
        let part = json!({
            "now": now() + fast,
            "entries": [
                { "at": t + 40 + fast, "type": "asked", "who": "Sam", "answer": "allowed", "asked_at": t + 35 + fast },
                { "at": t + 100_000, "type": "chat", "from": "jo", "here": true, "text": "late" },
                { "at": t - 100_000, "type": "chat", "from": "jo", "here": true, "text": "early" },
            ],
        });
        assert_eq!(upload(State(app.clone()), bearer("s3cret"), Bytes::from(part.to_string())).await.status(), StatusCode::OK);
        let report = build(&app.db.lock().unwrap(), 7, now()).unwrap().unwrap();
        let (started, ended) = (report["started"].as_i64().unwrap(), report["ended"].as_i64().unwrap());
        let asked = report["timeline"].as_array().unwrap().iter().find(|e| e["type"] == "asked").unwrap();
        // Within a second or two of when it happened (the upload took a moment).
        assert!((asked["at"].as_i64().unwrap() - (t + 40)).abs() <= 2, "{asked}");
        assert!((asked["asked_at"].as_i64().unwrap() - (t + 35)).abs() <= 2, "{asked}");
        for e in report["timeline"].as_array().unwrap() {
            let at = e["at"].as_i64().unwrap();
            assert!(at >= started && at <= ended, "{e} outside {started}..{ended}");
        }
        // In order: who came in (t + 30), then what they were asked.
        let kinds: Vec<&str> = report["timeline"].as_array().unwrap().iter().map(|e| e["event"]["kind"].as_str().or(e["type"].as_str()).unwrap()).collect();
        assert_eq!(kinds, ["help_started", "chat", "session_start", "asked", "chat"]);
    }

    #[tokio::test]
    async fn only_its_own_computer_sends_a_part_and_not_forever() {
        let app = app("upload");
        let t = now() - 100;
        {
            let db = app.db.lock().unwrap();
            helped(&db, r#"{"report":true}"#, t);
        }
        let part = json!({ "entries": [] }).to_string();
        let wrong = upload(State(app.clone()), bearer("guess"), Bytes::from(part.clone())).await;
        assert_eq!(wrong.status(), StatusCode::UNAUTHORIZED);
        let big = upload(State(app.clone()), bearer("s3cret"), Bytes::from(vec![b' '; MOST_UPLOAD + 1])).await;
        assert_eq!(big.status(), StatusCode::PAYLOAD_TOO_LARGE);
        {
            let db = app.db.lock().unwrap();
            finish(&db, 7, "lost", None);
            db.execute("UPDATE help_reports SET ended = ?1 WHERE device_id = 7", params![now() - UPLOAD_FOR - 1]).unwrap();
        }
        let late = upload(State(app.clone()), bearer("s3cret"), Bytes::from(part)).await;
        assert_eq!(late.status(), StatusCode::GONE);
        // Never sent: said so once the wait is over.
        let report = build(&app.db.lock().unwrap(), 7, now()).unwrap().unwrap();
        assert_eq!(report["source"], "missing");
        assert_eq!(report["how"], "lost");
    }

    #[test]
    fn a_transcript_past_its_cap_is_cut_and_says_so_and_the_log_keeps_its_end() {
        let long = "x".repeat(3000);
        let entries: Vec<Value> = (0..500).map(|i| json!({ "at": i, "type": "chat", "from": "Sam", "text": long })).collect();
        let log = format!("{}THE END", "y".repeat(MOST_LOG));
        let (part, kept, _) = cleaned(&json!({ "entries": entries, "log": log })).unwrap();
        assert!(part["cut"] == true);
        assert!(part.to_string().len() <= MOST_TRANSCRIPT + 4096);
        assert!(part["entries"].as_array().unwrap().len() < 500);
        assert_eq!(kept.len(), MOST_LOG);
        assert!(kept.ends_with("THE END"));
        assert!(part["log_cut"] == true);
    }

    #[test]
    fn what_was_being_helped_says_what_the_report_can_have() {
        assert_eq!(kind_of(&json!({ "version": "browser", "browser": true })), "browser");
        assert_eq!(kind_of(&json!({ "version": "app", "runs_as": "help" })), "phone");
        assert_eq!(kind_of(&json!({ "version": "1.0.0-dev22", "runs_as": "help" })), "older");
        assert_eq!(kind_of(&json!({ "version": "1.0.0-dev23", "report": true })), "computer");
        let t = 1_000;
        assert_eq!(source(Some("computer"), true, Some(t), t + 5), "agent");
        assert_eq!(source(Some("computer"), false, None, t), "live");
        assert_eq!(source(Some("computer"), false, Some(t), t + 5), "waiting");
        assert_eq!(source(Some("computer"), false, Some(t), t + WAIT_FOR + 1), "missing");
        assert_eq!(source(Some("older"), false, Some(t), t + 5), "older");
        assert_eq!(source(Some("phone"), false, Some(t), t + 5), "phone");
    }

    #[test]
    fn reports_go_after_ninety_days() {
        let app = app("prune");
        let db = app.db.lock().unwrap();
        let old = now() - (KEEP_DAYS + 1) * 86_400;
        helped(&db, "{}", old);
        db.execute("UPDATE help_reports SET ended = ?1 WHERE device_id = 7", params![old + 60]).unwrap();
        open(&db, 8, "LAPTOP", 1, "Sam", "h", &json!({}), now() - 86_400);
        prune(&db, now());
        let left: Vec<i64> = db.prepare("SELECT device_id FROM help_reports").unwrap().query_map([], |r| r.get(0)).unwrap().map(Result::unwrap).collect();
        assert_eq!(left, [8]);
    }
}
