//! Recordings kept on the server: with Record Sessions on (Server >
//! Features, off until an admin turns it on), every session on a joined
//! computer is recorded by its agent, whoever connects and however (through
//! the server, a share link, or straight on its network), and sent here as
//! it ends, for admins and the computer's owner to watch, download and (an
//! admin) delete.
//!
//! The viewer and the agent talk directly (WebRTC), so the server never sees
//! a session's picture: the agent writes the H.264 or H.265 it already sends
//! into an MP4 (with the sound, while it sends sound), nothing encoded again,
//! and uploads it here in pieces ([begin], then [piece] from wherever the
//! server has got to), so a connection that drops, or a server that
//! restarts, carries on where it was. Kept in `recordings/` in the server's
//! data folder for [keep_days] and within [most_bytes] (the oldest go first).
//!
//! The agent is told the setting on every hello and whenever it changes
//! (`{"type":"recording","on":true}`), and keeps it, so a session while the
//! server can't be reached is recorded too and sent later. An agent from
//! before says nothing of recording in its hello: its sessions go on
//! unrecorded, Activity says so, and whoever manages the computer is told
//! as they connect (the `X-Periscope-Recording: older` header). Help
//! sessions aren't recorded (the computer is lent, and its Session Report
//! is the record).

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::Json;
use axum::body::{Body, Bytes};
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

/// How long recordings are kept, unless an admin says otherwise.
pub const KEEP_DAYS: i64 = 30;

/// The most space they take, in GB (powers of 1024), unless an admin says
/// otherwise: past it, the oldest go.
pub const MOST_GB: i64 = 10;

/// The most of a recording one request carries: the agent sends it in
/// pieces this size or smaller.
pub const PIECE: usize = 8 << 20;

/// How long a link to play a recording works (a player in the app opens
/// it, with no sign-in of its own).
const LINK_FOR: Duration = Duration::from_secs(6 * 3600);

/// How long after one person last played a recording a new play is said
/// again in Activity (a page opened again, the player seeking).
const VIEWED_AGAIN: i64 = 30 * 60;

/// Why a recording ended before its session did, as the agent says it.
const CUT: &[&str] = &["disk_full", "restarted", "failed"];

/// Whether sessions on joined computers are recorded.
pub fn enabled(db: &Connection) -> bool {
    setting(db, "record_sessions").is_some_and(|v| v == "on")
}

/// How many days recordings are kept.
pub fn keep_days(db: &Connection) -> i64 {
    setting(db, "recordings_keep_days").and_then(|v| v.parse().ok()).filter(|d| (1..=3650).contains(d)).unwrap_or(KEEP_DAYS)
}

/// The most space they may take, in GB.
pub fn most_gb(db: &Connection) -> i64 {
    setting(db, "recordings_most_gb").and_then(|v| v.parse().ok()).filter(|g| (1..=100_000).contains(g)).unwrap_or(MOST_GB)
}

fn most_bytes(db: &Connection) -> u64 {
    most_gb(db) as u64 * (1 << 30)
}

fn setting(db: &Connection, key: &str) -> Option<String> {
    db.query_row("SELECT value FROM settings WHERE key = ?1", params![key], |r| r.get(0)).optional().ok().flatten()
}

fn put(db: &Connection, key: &str, value: &str) -> rusqlite::Result<usize> {
    db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value", params![key, value])
}

/// Where they're kept: `recordings/` in the data folder.
pub fn dir(app: &App) -> PathBuf {
    app.data_dir.join("recordings")
}

fn file(app: &App, id: i64) -> PathBuf {
    dir(app).join(format!("{id}.mp4"))
}

fn part_file(app: &App, id: i64) -> PathBuf {
    dir(app).join(format!("{id}.mp4.part"))
}

/// How much space the recordings take now.
pub fn used(db: &Connection) -> u64 {
    db.query_row("SELECT COALESCE(SUM(size), 0) FROM recordings WHERE done IS NOT NULL", [], |r| r.get::<_, i64>(0)).unwrap_or(0) as u64
}

/// What the agent is told of the setting.
pub fn policy_message(on: bool) -> String {
    json!({ "type": "recording", "on": on }).to_string()
}

/// Tells every joined computer that's on (not one being helped) whether
/// to record.
pub fn tell_agents(app: &App) {
    let (on, lent): (bool, Vec<i64>) = {
        let db = app.db.lock().unwrap();
        let lent = db
            .prepare("SELECT id FROM devices WHERE temporary")
            .and_then(|mut q| q.query_map([], |r| r.get(0))?.collect())
            .unwrap_or_default();
        (enabled(&db), lent)
    };
    let message = policy_message(on);
    for (id, live) in app.agents.lock().unwrap().iter() {
        if !lent.contains(id) {
            let _ = live.tx.send(message.clone());
        }
    }
}

/// What the settings change: on or off, how long they're kept and how
/// much space they take. Activity says each.
pub fn change(app: &App, user: &User, ip: &ClientIp, on: Option<bool>, days: Option<i64>, gb: Option<i64>) -> ApiResult<()> {
    let db = app.db.lock().unwrap();
    if let Some(d) = days
        && !(1..=3650).contains(&d)
    {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Keep For is 1 to 3650 days."));
    }
    if let Some(g) = gb
        && !(1..=100_000).contains(&g)
    {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Most Space is 1 to 100000 GB."));
    }
    let mut told = false;
    if let Some(on) = on
        && on != enabled(&db)
    {
        put(&db, "record_sessions", if on { "on" } else { "off" })?;
        activity::record(&db, Actor::User(user), if on { "recording_on" } else { "recording_off" }, None, json!({}), ip);
        told = true;
    }
    let (was_days, was_gb) = (keep_days(&db), most_gb(&db));
    let (days, gb) = (days.unwrap_or(was_days), gb.unwrap_or(was_gb));
    if (days, gb) != (was_days, was_gb) {
        put(&db, "recordings_keep_days", &days.to_string())?;
        put(&db, "recordings_most_gb", &gb.to_string())?;
        activity::record(&db, Actor::User(user), "recordings_kept", None, json!({ "days": days, "gb": gb, "from": { "days": was_days, "gb": was_gb } }), ip);
    }
    drop(db);
    if told {
        tell_agents(app);
    }
    if (days, gb) != (was_days, was_gb) {
        prune(app, now());
    }
    Ok(())
}

/// On a computer's hello: the setting, unless it's being helped; and
/// whether its agent records (one from before doesn't say).
pub fn hello(app: &App, id: i64, agent: &Value) {
    let records = agent["record"] == true;
    if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
        live.records = records;
    }
    let (on, lent) = {
        let db = app.db.lock().unwrap();
        let lent = db.query_row("SELECT temporary FROM devices WHERE id = ?1", params![id], |r| r.get::<_, bool>(0)).unwrap_or(true);
        (enabled(&db), lent)
    };
    if !lent && let Some(live) = app.agents.lock().unwrap().get(&id) {
        let _ = live.tx.send(policy_message(on));
    }
}

/// Whether a session starting on computer [id] is recorded: "on", "older"
/// (it should be, and its agent can't), or None (not recorded: the setting
/// is off, or someone's being helped there).
pub fn verdict(app: &App, id: i64) -> Option<&'static str> {
    let (on, lent) = {
        let db = app.db.lock().unwrap();
        (enabled(&db), db.query_row("SELECT temporary FROM devices WHERE id = ?1", params![id], |r| r.get::<_, bool>(0)).unwrap_or(true))
    };
    if !on || lent {
        return None;
    }
    let records = app.agents.lock().unwrap().get(&id).is_some_and(|l| l.records);
    Some(if records { "on" } else { "older" })
}

/// A session starting on [id] that won't be recorded, its agent being
/// from before: Activity says so, once an hour for each computer.
pub fn missed(app: &App, id: i64, name: &str, by: &str, ip: &ClientIp) {
    static SAID: Mutex<Option<HashMap<i64, i64>>> = Mutex::new(None);
    let at = now();
    {
        let mut said = SAID.lock().unwrap();
        let said = said.get_or_insert_with(HashMap::new);
        if said.get(&id).is_some_and(|t| at - t < 3600) {
            return;
        }
        said.insert(id, at);
    }
    activity::record(&app.db.lock().unwrap(), Actor::Nobody, "recording_missed", Some((id, name)), json!({ "from": by }), ip);
}

// ---- From the agent -------------------------------------------------------

#[derive(Deserialize)]
pub struct Begin {
    /// The agent's own name for it, unique: a part of a session.
    key: String,
    /// The session it's a part of, and which part (a new codec partway,
    /// or a long session, starts a new one).
    #[serde(default)]
    session: String,
    #[serde(default = "one")]
    part: i64,
    /// The agent's clock as it sends this, and its times.
    now: i64,
    started: i64,
    ended: i64,
    seconds: f64,
    #[serde(default)]
    frames: i64,
    /// The file's size: 0 when nothing could be kept (see [cut]).
    size: u64,
    #[serde(default)]
    codec: String,
    #[serde(default)]
    width: i64,
    #[serde(default)]
    height: i64,
    #[serde(default)]
    sound: bool,
    /// Who was in it, by the names they connected as.
    #[serde(default)]
    people: Vec<String>,
    /// Why it ended before its session did: one of [CUT].
    #[serde(default)]
    cut: Option<String>,
}

const fn one() -> i64 {
    1
}

/// The computer signing in with [headers], if its secret is its own (not
/// one being helped).
fn computer(db: &Connection, headers: &HeaderMap) -> Option<(i64, String, i64)> {
    let (id, secret) = crate::agents::credentials_of(headers)?;
    let (stored, name, owner, lent): (String, String, i64, bool) = db
        .query_row("SELECT secret, name, owner_id, temporary FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))
        .optional()
        .ok()??;
    (stored == crate::devices::secret_hash(&secret) && !lent).then_some((id, name, owner))
}

fn refused(status: StatusCode, why: &str) -> Response {
    (status, Json(json!({ "error": why }))).into_response()
}

fn key_ok(key: &str) -> bool {
    (8..=64).contains(&key.len()) && key.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
}

/// A recording the agent is about to send: what it is. Answered with how
/// much of it the server has (0 for a new one), so the agent goes on from
/// there; a second time (after a dropped connection) changes nothing.
pub async fn begin(State(app): State<Arc<App>>, headers: HeaderMap, Json(b): Json<Begin>) -> Response {
    let db = app.db.lock().unwrap();
    let Some((device, name, owner)) = computer(&db, &headers) else {
        return refused(StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.");
    };
    if !key_ok(&b.key) {
        return refused(StatusCode::BAD_REQUEST, "That isn't a recording.");
    }
    let found: Option<(i64, i64, Option<i64>)> = db
        .query_row("SELECT id, device_id, done FROM recordings WHERE key = ?1", params![b.key], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .optional()
        .ok()
        .flatten();
    if let Some((id, of, done)) = found {
        if of != device {
            return refused(StatusCode::CONFLICT, "That isn't this computer's recording.");
        }
        let received = if done.is_some() { b.size } else { std::fs::metadata(part_file(&app, id)).map_or(0, |m| m.len()) };
        if done.is_none() {
            crate::log_line!("recording #{id} from {name}: picking up at {received} of {} bytes", b.size);
        }
        return Json(json!({ "id": id, "received": received, "done": done.is_some() })).into_response();
    }
    if b.size > most_bytes(&db) {
        crate::log_line!("recording from #{device} not kept: {} bytes is more than the {} GB recordings may take", b.size, most_gb(&db));
        return refused(StatusCode::PAYLOAD_TOO_LARGE, "That recording is bigger than the space recordings may take on the server.");
    }
    // The computer's clock may be off: its times moved onto the server's.
    let at = now();
    let by = at - b.now;
    let ended = (b.ended + by).min(at);
    let started = (b.started + by).min(ended);
    let people: Vec<String> = b.people.iter().map(|p| p.chars().filter(|c| !c.is_control()).take(120).collect::<String>()).filter(|p| !p.trim().is_empty()).take(32).collect();
    let cut = b.cut.as_deref().filter(|c| CUT.contains(c));
    let codec = if b.codec == "h265" { "h265" } else { "h264" };
    let done = (b.size == 0).then_some(at);
    let id = match db.execute(
        "INSERT INTO recordings (key, device_id, computer, owner_id, session, part, started, ended, seconds, frames, size, codec, width, height, sound, people, cut, done, created)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19)",
        params![
            b.key, device, name, owner, b.session.chars().take(64).collect::<String>(), b.part.clamp(1, 10_000), started, ended, b.seconds.max(0.0), b.frames.max(0),
            b.size as i64, codec, b.width.max(0), b.height.max(0), b.sound, json!(people).to_string(), cut, done, at
        ],
    ) {
        Ok(_) => db.last_insert_rowid(),
        Err(e) => {
            crate::log_line!("recording from #{device} not started: {e}");
            return refused(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't keep the recording.");
        }
    };
    if done.is_some() {
        // Nothing to send: it says why.
        saved(&db, id);
    }
    crate::log_line!("recording #{id} from {name}: {} bytes on their way", b.size);
    Json(json!({ "id": id, "received": 0, "done": done.is_some() })).into_response()
}

/// Activity: a recording's all here.
fn saved(db: &Connection, id: i64) {
    let row: Option<(i64, String, f64, i64, String, Option<String>)> = db
        .query_row("SELECT device_id, computer, seconds, size, people, cut FROM recordings WHERE id = ?1", params![id], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?))
        })
        .optional()
        .ok()
        .flatten();
    let Some((device, name, seconds, size, people, cut)) = row else { return };
    let people: Value = serde_json::from_str(&people).unwrap_or(json!([]));
    activity::record(db, Actor::Nobody, "recording_saved", Some((device, &name)), json!({ "recording": id, "seconds": seconds.round() as i64, "size": size, "people": people, "cut": cut }), &ClientIp::default());
}

#[derive(Deserialize)]
pub struct At {
    at: u64,
}

/// The recordings being sent now, by key: one request each at a time.
static SENDING: Mutex<Vec<String>> = Mutex::new(Vec::new());

struct Sending(String);

impl Drop for Sending {
    fn drop(&mut self) {
        SENDING.lock().unwrap().retain(|k| *k != self.0);
    }
}

/// A piece of a recording, from [At] on (where the server has got to: a
/// piece from elsewhere is refused with where that is). The last piece
/// makes it whole: kept, and said in Activity.
pub async fn piece(State(app): State<Arc<App>>, headers: HeaderMap, Path(key): Path<String>, Query(at): Query<At>, body: Bytes) -> Response {
    let row = {
        let db = app.db.lock().unwrap();
        let Some((device, _, _)) = computer(&db, &headers) else {
            return refused(StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.");
        };
        db.query_row("SELECT id, size, done FROM recordings WHERE key = ?1 AND device_id = ?2", params![key, device], |r| {
            Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)? as u64, r.get::<_, Option<i64>>(2)?))
        })
        .optional()
        .ok()
        .flatten()
    };
    let Some((id, size, done)) = row else {
        return refused(StatusCode::NOT_FOUND, "That recording hasn't been started here.");
    };
    if done.is_some() {
        return Json(json!({ "received": size, "done": true })).into_response();
    }
    {
        let mut sending = SENDING.lock().unwrap();
        if sending.contains(&key) {
            return refused(StatusCode::CONFLICT, "That recording is already being sent.");
        }
        sending.push(key.clone());
    }
    let _sending = Sending(key);
    let part = part_file(&app, id);
    let _ = tokio::fs::create_dir_all(dir(&app)).await;
    let received = tokio::fs::metadata(&part).await.map_or(0, |m| m.len());
    if at.at != received {
        return (StatusCode::CONFLICT, Json(json!({ "error": "That isn't where the recording has got to.", "received": received }))).into_response();
    }
    if received + body.len() as u64 > size {
        return refused(StatusCode::BAD_REQUEST, "That's more than the recording said it was.");
    }
    let wrote = async {
        use tokio::io::AsyncWriteExt as _;
        let mut f = tokio::fs::OpenOptions::new().create(true).append(true).open(&part).await?;
        f.write_all(&body).await?;
        f.flush().await?;
        f.sync_data().await
    }
    .await;
    if let Err(e) = wrote {
        crate::log_line!("recording #{id} not written: {e}");
        // What was half written goes, so the agent can send it again.
        if let Ok(f) = std::fs::OpenOptions::new().write(true).open(&part) {
            let _ = f.set_len(received);
        }
        return if e.kind() == std::io::ErrorKind::StorageFull {
            refused(StatusCode::INSUFFICIENT_STORAGE, "The server's disk is full.")
        } else {
            refused(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't keep the recording.")
        };
    }
    let received = received + body.len() as u64;
    if received < size {
        return Json(json!({ "received": received, "done": false })).into_response();
    }
    if let Err(e) = tokio::fs::rename(&part, file(&app, id)).await {
        crate::log_line!("recording #{id} not kept: {e}");
        return refused(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't keep the recording.");
    }
    {
        let db = app.db.lock().unwrap();
        let _ = db.execute("UPDATE recordings SET done = ?2 WHERE id = ?1", params![id, now()]);
        saved(&db, id);
    }
    crate::log_line!("recording #{id} is in ({received} bytes)");
    prune(&app, now());
    Json(json!({ "received": received, "done": true })).into_response()
}

// ---- Keeping them within bounds -------------------------------------------

/// Recordings past [keep_days] go, and the oldest past [most_bytes]; and
/// any still on their way after a week (the computer's gone).
pub fn prune(app: &App, at: i64) {
    let db = app.db.lock().unwrap();
    let cutoff = at - keep_days(&db) * 86_400;
    let mut gone: Vec<i64> = db
        .prepare("SELECT id FROM recordings WHERE (done IS NOT NULL AND ended < ?1) OR (done IS NULL AND created < ?2)")
        .and_then(|mut q| q.query_map(params![cutoff, at - 7 * 86_400], |r| r.get(0))?.collect())
        .unwrap_or_default();
    let most = most_bytes(&db);
    let mut total = used(&db);
    if total > most {
        let oldest: Vec<(i64, i64)> = db
            .prepare("SELECT id, size FROM recordings WHERE done IS NOT NULL AND size > 0 ORDER BY ended, id")
            .and_then(|mut q| q.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?.collect())
            .unwrap_or_default();
        for (id, size) in oldest {
            if total <= most {
                break;
            }
            if !gone.contains(&id) {
                gone.push(id);
            }
            total = total.saturating_sub(size as u64);
        }
    }
    for id in &gone {
        let _ = std::fs::remove_file(file(app, *id));
        let _ = std::fs::remove_file(part_file(app, *id));
        let _ = db.execute("DELETE FROM recordings WHERE id = ?1", params![id]);
    }
    if !gone.is_empty() {
        crate::log_line!("recordings: {} removed (kept {} days, within {} GB)", gone.len(), keep_days(&db), most_gb(&db));
    }
}

// ---- For people -----------------------------------------------------------

/// Who may see a recording, as SQL on `r`, with ?1 whether the reader is an
/// admin and ?2 their id: an admin, or the computer's owner (as it was when
/// it was recorded), for what was recorded since their account was made (a
/// removed person's id is given to the next account).
const SEES: &str = "(?1 OR (r.owner_id = ?2 AND r.started >= (SELECT created FROM users WHERE id = ?2)))";

/// Whether [user] may see recording [id] (and there is one).
pub fn may_see(db: &Connection, user: &User, id: i64) -> rusqlite::Result<bool> {
    db.query_row(&format!("SELECT EXISTS (SELECT 1 FROM recordings r WHERE r.id = ?3 AND {SEES})"), params![user.admin(), user.id, id], |r| r.get(0))
}

/// "Sam Rivera" from "Sam Rivera (Chrome on Linux)": the person, without
/// what they connected with.
pub fn person_of(name: &str) -> &str {
    match name.strip_suffix(')').and_then(|n| n.rfind(" (").map(|i| &name[..i])) {
        Some(p) if !p.trim().is_empty() => p,
        _ => name,
    }
}

#[derive(Deserialize, Default)]
pub struct Page {
    before: Option<i64>,
    limit: Option<i64>,
    /// Only this computer's.
    device: Option<i64>,
    /// Only those this person was in (by name, as [person_of] gives it).
    person: Option<String>,
}

/// Every recording [user] may see, newest first, as the list gives each.
fn rows(app: &App, db: &Connection, user: &User) -> rusqlite::Result<Vec<Value>> {
    let mut q = db.prepare(&format!(
        "SELECT r.id, r.device_id, r.computer, r.started, r.ended, r.seconds, r.size, r.codec, r.width, r.height, r.sound, r.people, r.cut, r.done, r.part,
                (SELECT about FROM devices WHERE id = r.device_id)
         FROM recordings r WHERE {SEES} ORDER BY r.started DESC, r.id DESC"
    ))?;
    let all = q
        .query_map(params![user.admin(), user.id], |r| {
            let people: Vec<String> = serde_json::from_str(&r.get::<_, String>(11)?).unwrap_or_default();
            let about: Value = r.get::<_, Option<String>>(15)?.and_then(|a| serde_json::from_str(&a).ok()).unwrap_or(Value::Null);
            let id: i64 = r.get(0)?;
            let size: i64 = r.get(6)?;
            let done: Option<i64> = r.get(13)?;
            Ok(json!({
                "id": id,
                "device_id": r.get::<_, i64>(1)?,
                "computer": r.get::<_, String>(2)?,
                "os": about["name"],
                "started": r.get::<_, i64>(3)?,
                "ended": r.get::<_, i64>(4)?,
                "seconds": r.get::<_, f64>(5)?.round() as i64,
                "size": size,
                "codec": r.get::<_, String>(7)?,
                "width": r.get::<_, i64>(8)?,
                "height": r.get::<_, i64>(9)?,
                "sound": r.get::<_, bool>(10)?,
                "people": people,
                "cut": r.get::<_, Option<String>>(12)?,
                "part": r.get::<_, i64>(14)?,
                // "kept", "arriving" (on its way from the computer), or
                // "empty" (nothing could be kept: see cut).
                "state": match (done, size) {
                    (Some(_), 0) => "empty",
                    (Some(_), _) => "kept",
                    (None, _) => "arriving",
                },
                "received": if done.is_some() { size as u64 } else { std::fs::metadata(part_file(&app, id)).map_or(0, |m| m.len()) },
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(all)
}

/// The recordings [user] may see, newest first, a page at a time, with
/// what they can be filtered by.
pub async fn list(State(app): State<Arc<App>>, user: User, Query(p): Query<Page>) -> ApiResult<Json<Value>> {
    prune(&app, now());
    let page = p.limit.unwrap_or(50).clamp(1, 200) as usize;
    let db = app.db.lock().unwrap();
    let all = rows(&app, &db, &user)?;
    // What there is to filter by: every computer and person in what they
    // may see.
    let mut computers: Vec<(i64, String)> = Vec::new();
    let mut people: Vec<String> = Vec::new();
    for r in &all {
        let id = r["device_id"].as_i64().unwrap_or(0);
        if !computers.iter().any(|(c, _)| *c == id) {
            computers.push((id, r["computer"].as_str().unwrap_or("").to_owned()));
        }
        for n in r["people"].as_array().into_iter().flatten().filter_map(Value::as_str) {
            let n = person_of(n).to_owned();
            if !people.contains(&n) {
                people.push(n);
            }
        }
    }
    // The computer filtered on, even with nothing recorded yet (opened from
    // its page), so the filter still says which it is.
    if let Some(d) = p.device.filter(|d| !computers.iter().any(|(c, _)| c == d)) {
        let name: Option<String> = db
            .query_row("SELECT name FROM devices WHERE id = ?1 AND (?2 OR owner_id = ?3)", params![d, user.admin(), user.id], |r| r.get(0))
            .ok();
        if let Some(name) = name {
            computers.push((d, name));
        }
    }
    computers.sort_by_key(|(_, n)| n.to_lowercase());
    people.sort_by_key(|n| n.to_lowercase());
    let shown: Vec<&Value> = all
        .iter()
        .filter(|r| p.device.is_none_or(|d| r["device_id"] == d))
        .filter(|r| p.person.as_deref().is_none_or(|who| r["people"].as_array().into_iter().flatten().filter_map(Value::as_str).any(|n| person_of(n) == who)))
        .filter(|r| p.before.is_none_or(|b| r["id"].as_i64().unwrap_or(0) != b))
        .collect();
    // Paged by the last one shown: everything after it.
    let start = p.before.and_then(|b| {
        let ordered: Vec<i64> = all.iter().map(|r| r["id"].as_i64().unwrap_or(0)).collect();
        let at = ordered.iter().position(|i| *i == b)?;
        Some(shown.iter().position(|r| ordered.iter().position(|i| Some(*i) == r["id"].as_i64()).unwrap_or(0) > at).unwrap_or(shown.len()))
    });
    let rest = &shown[start.unwrap_or(0).min(shown.len())..];
    let more = rest.len() > page;
    Ok(Json(json!({
        "recordings": rest.iter().take(page).collect::<Vec<_>>(),
        "more": more,
        "computers": computers.into_iter().map(|(id, name)| json!({ "id": id, "name": name })).collect::<Vec<_>>(),
        "people": people,
        "keep_days": keep_days(&db),
        "most_gb": most_gb(&db),
        "used": used(&db),
        "on": enabled(&db),
        "may_delete": user.admin(),
    })))
}

/// One recording, as the list gives it, with whether this reader may
/// delete it.
pub async fn get(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let found = rows(&app, &db, &user)?.into_iter().find(|r| r["id"] == id);
    let mut r = found.ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That recording isn't there."))?;
    r["may_delete"] = json!(user.admin());
    Ok(Json(r))
}

/// Links to play recordings (see [play]): the link, and the recording,
/// person and time it's for.
static LINKS: Mutex<Vec<(String, i64, i64, Instant)>> = Mutex::new(Vec::new());

/// When each person last played each recording (Activity says it once in
/// [VIEWED_AGAIN]).
static VIEWED: Mutex<Vec<(i64, i64, i64)>> = Mutex::new(Vec::new());

/// Playing a recording: a link to it that works for a while without a
/// sign-in (for the app's player, or the browser's), and Activity says
/// who watched it.
pub async fn play(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let gone = || ApiError::new(StatusCode::NOT_FOUND, "That recording isn't there.");
    if !may_see(&db, &user, id)? {
        return Err(gone());
    }
    let row: Option<(i64, String, Option<i64>, i64)> =
        db.query_row("SELECT device_id, computer, done, size FROM recordings WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))).optional()?;
    let Some((device, name, Some(_), size)) = row.filter(|r| r.3 > 0) else {
        return Err(ApiError::new(StatusCode::CONFLICT, "That recording isn't on the server yet."));
    };
    let mut raw = [0u8; 18];
    getrandom::getrandom(&mut raw).map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't make a link."))?;
    use base64::Engine as _;
    let token = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(raw);
    {
        let mut links = LINKS.lock().unwrap();
        links.retain(|l| l.3.elapsed() < LINK_FOR);
        links.push((token.clone(), id, user.id, Instant::now()));
    }
    let at = now();
    let again = {
        let mut viewed = VIEWED.lock().unwrap();
        viewed.retain(|v| at - v.2 < VIEWED_AGAIN);
        let seen = viewed.iter().any(|v| v.0 == id && v.1 == user.id);
        if !seen {
            viewed.push((id, user.id, at));
        }
        seen
    };
    if !again {
        activity::record(&db, Actor::User(&user), "recording_viewed", Some((device, &name)), json!({ "recording": id }), &ip);
    }
    Ok(Json(json!({ "url": format!("/api/recordings/{id}/video?t={token}"), "size": size })))
}

#[derive(Deserialize, Default)]
pub struct Video {
    /// A link from [play].
    t: Option<String>,
    /// Saved, not played: Activity says it was downloaded (`download=1`,
    /// as the app and the web console ask, or `true`).
    #[serde(default, deserialize_with = "flag")]
    download: bool,
}

/// A query flag: "1", "true" or "yes" (anything else is no).
fn flag<'de, D: serde::Deserializer<'de>>(d: D) -> Result<bool, D::Error> {
    let s = String::deserialize(d)?;
    Ok(matches!(s.to_ascii_lowercase().as_str(), "1" | "true" | "yes"))
}

/// A recording's file: to play (in pieces, as a player asks for them) with
/// a link from [play], or signed in; or to save (`download`, signed in).
pub async fn video(State(app): State<Arc<App>>, user: Result<User, ApiError>, ip: ClientIp, Path(id): Path<i64>, Query(v): Query<Video>, headers: HeaderMap) -> ApiResult<Response> {
    let gone = || ApiError::new(StatusCode::NOT_FOUND, "That recording isn't there.");
    let by_link = v.t.as_deref().is_some_and(|t| LINKS.lock().unwrap().iter().any(|l| l.0 == t && l.1 == id && l.3.elapsed() < LINK_FOR));
    let (device, name, started, codec) = {
        let db = app.db.lock().unwrap();
        match &user {
            Ok(u) if may_see(&db, u, id)? => {}
            _ if by_link && !v.download => {}
            Err(e) if !by_link => return Err(ApiError::new(e.0, e.1.clone())),
            _ => return Err(gone()),
        }
        let row: Option<(i64, String, i64, String)> = db
            .query_row("SELECT device_id, computer, started, codec FROM recordings WHERE id = ?1 AND done IS NOT NULL AND size > 0", params![id], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })
            .optional()?;
        let Some(row) = row else { return Err(gone()) };
        if v.download && let Ok(u) = &user {
            activity::record(&db, Actor::User(u), "recording_downloaded", Some((row.0, &row.1)), json!({ "recording": id }), &ip);
        }
        row
    };
    let _ = (device, codec);
    let path = file(&app, id);
    let len = tokio::fs::metadata(&path).await.map_err(|_| gone())?.len();
    let mut f = tokio::fs::File::open(&path).await.map_err(|_| gone())?;
    let range = headers.get(header::RANGE).and_then(|r| r.to_str().ok()).and_then(|r| byte_range(r, len));
    let (status, from, to) = match range {
        Some((a, b)) => (StatusCode::PARTIAL_CONTENT, a, b),
        None if headers.contains_key(header::RANGE) => {
            return Ok((StatusCode::RANGE_NOT_SATISFIABLE, [(header::CONTENT_RANGE, format!("bytes */{len}"))]).into_response());
        }
        None => (StatusCode::OK, 0, len.saturating_sub(1)),
    };
    use tokio::io::{AsyncReadExt as _, AsyncSeekExt as _};
    f.seek(std::io::SeekFrom::Start(from)).await.map_err(|_| gone())?;
    let count = if len == 0 { 0 } else { to - from + 1 };
    let stream = crate::drive::tokio_util_stream_take(f.take(count));
    let mut r = Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, "video/mp4")
        .header(header::CONTENT_LENGTH, count)
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CACHE_CONTROL, "private, no-store")
        .header(header::X_CONTENT_TYPE_OPTIONS, "nosniff");
    if status == StatusCode::PARTIAL_CONTENT {
        r = r.header(header::CONTENT_RANGE, format!("bytes {from}-{to}/{len}"));
    }
    if v.download {
        let ascii: String = file_name(&name, started).chars().map(|c| if c.is_ascii() && !c.is_ascii_control() && c != '"' { c } else { '_' }).collect();
        r = r.header(header::CONTENT_DISPOSITION, format!("attachment; filename=\"{ascii}\""));
    }
    r.body(Body::from_stream(stream)).map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't send the recording."))
}

/// The first range of a `Range: bytes=…` header, within a file of [len]
/// bytes: (first, last), both in it.
fn byte_range(header: &str, len: u64) -> Option<(u64, u64)> {
    let spec = header.trim().strip_prefix("bytes=")?.split(',').next()?.trim();
    let (a, b) = spec.split_once('-')?;
    if len == 0 {
        return None;
    }
    let (from, to) = match (a.trim(), b.trim()) {
        ("", n) => {
            let n: u64 = n.parse().ok()?;
            (len.saturating_sub(n), len - 1)
        }
        (a, "") => (a.parse().ok()?, len - 1),
        (a, b) => (a.parse().ok()?, b.parse::<u64>().ok()?.min(len - 1)),
    };
    (from <= to && from < len).then_some((from, to))
}

/// "Desk 2026-12-17-14-05-09.mp4": the computer and when it started (the
/// server's own time), as the app and the browser name a recording.
fn file_name(computer: &str, started: i64) -> String {
    let name: String = computer.chars().map(|c| if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') { '-' } else { c }).collect();
    let t = jiff::Timestamp::from_second(started).unwrap_or(jiff::Timestamp::UNIX_EPOCH).to_zoned(jiff::tz::TimeZone::system());
    format!("{} {}.mp4", name.trim(), t.strftime("%Y-%m-%d-%H-%M-%S"))
}

/// Deleting a recording: an admin, after they confirmed. Activity says so.
pub async fn remove(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let db = app.db.lock().unwrap();
    let row: Option<(i64, String, f64)> = db.query_row("SELECT device_id, computer, seconds FROM recordings WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))).optional()?;
    let Some((device, name, seconds)) = row else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That recording isn't there."));
    };
    let _ = std::fs::remove_file(file(&app, id));
    let _ = std::fs::remove_file(part_file(&app, id));
    db.execute("DELETE FROM recordings WHERE id = ?1", params![id])?;
    activity::record(&db, Actor::User(&user), "recording_deleted", Some((device, &name)), json!({ "recording": id, "seconds": seconds.round() as i64 }), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn app(tag: &str) -> Arc<App> {
        let dir = std::env::temp_dir().join(format!("periscope-recordings-{tag}-{}", std::process::id()));
        let app = crate::test_app(&dir);
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES
               (1, 'Sam', 'sam', 'x', 'member', 0), (2, 'Kim', 'kim', 'x', 'member', 0), (4, 'Ada', 'ada', 'x', 'admin', 0);",
        ).unwrap();
        for (id, name, owner, lent) in [(7, "Desk", 1, 0), (8, "Lab", 2, 0), (9, "DESK-9", 1, 1)] {
            app.db.lock().unwrap().execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, about, agent, created, last_seen, temporary)
                 VALUES (?1, ?2, ?3, '', 'unattended', ?4, ?5, '{\"name\":\"Arch Linux\"}', '{}', 0, 0, ?6)",
                params![id, name, owner, format!("f{id}"), crate::devices::secret_hash(&format!("s{id}")), lent],
            ).unwrap();
        }
        app
    }

    fn who(id: i64, name: &str, role: &str) -> User {
        User { id, name: name.into(), username: name.to_lowercase(), role: role.into(), two_step: false }
    }

    fn bearer(device: i64) -> HeaderMap {
        let mut h = HeaderMap::new();
        h.insert("authorization", format!("Bearer {device}.s{device}").parse().unwrap());
        h
    }

    fn meta(key: &str, size: u64, people: &[&str]) -> Begin {
        let t = now();
        serde_json::from_value(json!({
            "key": key, "session": "s1", "part": 1, "now": t, "started": t - 120, "ended": t, "seconds": 120.0, "frames": 3600,
            "size": size, "codec": "h264", "width": 1920, "height": 1080, "sound": true, "people": people,
        }))
        .unwrap()
    }

    async fn body(r: Response) -> (StatusCode, Value) {
        let status = r.status();
        let bytes = axum::body::to_bytes(r.into_body(), usize::MAX).await.unwrap();
        (status, serde_json::from_slice(&bytes).unwrap_or(Value::Null))
    }

    async fn send(app: &Arc<App>, device: i64, key: &str, at: u64, bytes: &[u8]) -> (StatusCode, Value) {
        body(piece(State(app.clone()), bearer(device), Path(key.to_owned()), Query(At { at }), Bytes::copy_from_slice(bytes)).await).await
    }

    #[tokio::test]
    async fn a_recording_comes_in_pieces_and_carries_on_where_it_was() {
        let app = app("pieces");
        let data: Vec<u8> = (0..300u32).map(|i| i as u8).collect();
        let (s, b) = body(begin(State(app.clone()), bearer(7), Json(meta("abcdef0123-1", 300, &["Sam Rivera (Chrome on Linux)"]))).await).await;
        assert_eq!((s, b["received"].as_u64()), (StatusCode::OK, Some(0)));
        assert_eq!(send(&app, 7, "abcdef0123-1", 0, &data[..100]).await.1["received"], 100);
        // A piece from the wrong place: refused, with where it's got to.
        let (s, b) = send(&app, 7, "abcdef0123-1", 0, &data[..100]).await;
        assert_eq!((s, b["received"].as_u64()), (StatusCode::CONFLICT, Some(100)));
        // The connection dropped and the agent asks again: from 100.
        let (_, b) = body(begin(State(app.clone()), bearer(7), Json(meta("abcdef0123-1", 300, &[]))).await).await;
        assert_eq!(b["received"], 100);
        // Another computer can't send to it.
        assert_eq!(send(&app, 8, "abcdef0123-1", 100, &data[100..]).await.0, StatusCode::NOT_FOUND);
        // Nor one being helped, nor a stranger.
        assert_eq!(send(&app, 9, "abcdef0123-1", 100, &data[100..]).await.0, StatusCode::UNAUTHORIZED);
        // More than it said: refused.
        assert_eq!(send(&app, 7, "abcdef0123-1", 100, &[0u8; 201]).await.0, StatusCode::BAD_REQUEST);
        let (s, b) = send(&app, 7, "abcdef0123-1", 100, &data[100..]).await;
        assert_eq!((s, b["done"].as_bool()), (StatusCode::OK, Some(true)));
        let id: i64 = app.db.lock().unwrap().query_row("SELECT id FROM recordings WHERE key = 'abcdef0123-1'", [], |r| r.get(0)).unwrap();
        assert_eq!(std::fs::read(file(&app, id)).unwrap(), data);
        let saved: String = app.db.lock().unwrap().query_row("SELECT detail FROM events WHERE kind = 'recording_saved'", [], |r| r.get(0)).unwrap();
        let saved: Value = serde_json::from_str(&saved).unwrap();
        assert_eq!((saved["seconds"].as_i64(), saved["size"].as_i64()), (Some(120), Some(300)));
        // Sent again after it's in: nothing changes.
        assert_eq!(send(&app, 7, "abcdef0123-1", 0, &data).await.1["done"], true);
        let count: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'recording_saved'", [], |r| r.get(0)).unwrap();
        assert_eq!(count, 1);
    }

    #[tokio::test]
    async fn one_that_couldnt_be_kept_says_why_and_bigger_than_allowed_is_refused() {
        let app = app("empty");
        let mut m = meta("emptyrec-0001", 0, &["Kim"]);
        m.cut = Some("disk_full".into());
        assert_eq!(body(begin(State(app.clone()), bearer(7), Json(m)).await).await.1["done"], true);
        let l = list(State(app.clone()), who(4, "Ada", "admin"), Query(Page::default())).await.unwrap().0;
        assert_eq!(l["recordings"][0]["state"], "empty");
        assert_eq!(l["recordings"][0]["cut"], "disk_full");
        let r = begin(State(app.clone()), bearer(7), Json(meta("toobig-00001", 11 << 30, &[]))).await;
        assert_eq!(r.status(), StatusCode::PAYLOAD_TOO_LARGE);
    }

    #[tokio::test]
    async fn admins_see_all_and_owners_their_computers_and_only_admins_delete() {
        let app = app("rights");
        for (device, key) in [(7, "desk-rec-001"), (8, "lab-rec-0001")] {
            let _ = body(begin(State(app.clone()), bearer(device), Json(meta(key, 4, &["Sam Rivera (Chrome on Linux)", "Kim Lee (Periscope for Android)"]))).await).await;
            send(&app, device, key, 0, b"mp4!").await;
        }
        let ids = |v: &Value| v["recordings"].as_array().unwrap().iter().map(|r| r["computer"].as_str().unwrap().to_owned()).collect::<Vec<_>>();
        let admin = list(State(app.clone()), who(4, "Ada", "admin"), Query(Page::default())).await.unwrap().0;
        assert_eq!(ids(&admin).len(), 2);
        assert_eq!(admin["people"], json!(["Kim Lee", "Sam Rivera"]));
        let sam = list(State(app.clone()), who(1, "Sam", "member"), Query(Page::default())).await.unwrap().0;
        assert_eq!(ids(&sam), ["Desk"]);
        assert_eq!(sam["may_delete"], false);
        let desk: i64 = sam["recordings"][0]["id"].as_i64().unwrap();
        let lab: i64 = admin["recordings"].as_array().unwrap().iter().find(|r| r["computer"] == "Lab").unwrap()["id"].as_i64().unwrap();
        // Kim owns Lab, not Desk.
        assert!(play(State(app.clone()), who(2, "Kim", "member"), ClientIp::default(), Path(desk)).await.is_err());
        assert!(play(State(app.clone()), who(2, "Kim", "member"), ClientIp::default(), Path(lab)).await.is_ok());
        let v = video(State(app.clone()), Ok(who(2, "Kim", "member")), ClientIp::default(), Path(desk), Query(Video::default()), HeaderMap::new()).await;
        assert_eq!(v.err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        assert_eq!(remove(State(app.clone()), who(1, "Sam", "member"), ClientIp::default(), Path(desk)).await.err().map(|e| e.0), Some(StatusCode::FORBIDDEN));
        let _ = remove(State(app.clone()), who(4, "Ada", "admin"), ClientIp::default(), Path(desk)).await.unwrap();
        assert!(!file(&app, desk).exists());
        let kinds: Vec<String> = app.db.lock().unwrap().prepare("SELECT kind FROM events ORDER BY id").unwrap().query_map([], |r| r.get(0)).unwrap().map(Result::unwrap).collect();
        assert!(kinds.contains(&"recording_viewed".to_owned()) && kinds.contains(&"recording_deleted".to_owned()));
        // Filtered by person and by computer.
        let by = |device: Option<i64>, person: Option<&str>| Query(Page { device, person: person.map(str::to_owned), ..Page::default() });
        assert_eq!(ids(&list(State(app.clone()), who(4, "Ada", "admin"), by(Some(8), None)).await.unwrap().0), ["Lab"]);
        assert_eq!(ids(&list(State(app.clone()), who(4, "Ada", "admin"), by(None, Some("Kim Lee"))).await.unwrap().0), ["Lab"]);
        assert!(ids(&list(State(app.clone()), who(4, "Ada", "admin"), by(None, Some("Pat"))).await.unwrap().0).is_empty());
        // A computer of theirs with nothing recorded yet is still named for
        // its filter; someone else's isn't.
        let named = |v: &Value| v["computers"].as_array().unwrap().iter().map(|c| c["name"].as_str().unwrap().to_owned()).collect::<Vec<_>>();
        let mine = list(State(app.clone()), who(1, "Sam", "member"), by(Some(9), None)).await.unwrap().0;
        assert!(ids(&mine).is_empty() && named(&mine).contains(&"DESK-9".to_owned()));
        let theirs = list(State(app.clone()), who(2, "Kim", "member"), by(Some(9), None)).await.unwrap().0;
        assert!(!named(&theirs).contains(&"DESK-9".to_owned()));
    }

    #[tokio::test]
    async fn a_link_plays_it_in_pieces_and_nothing_else() {
        let app = app("link");
        let _ = body(begin(State(app.clone()), bearer(7), Json(meta("linked-00001", 10, &[]))).await).await;
        send(&app, 7, "linked-00001", 0, b"0123456789").await;
        let id: i64 = app.db.lock().unwrap().query_row("SELECT id FROM recordings", [], |r| r.get(0)).unwrap();
        let url = play(State(app.clone()), who(1, "Sam", "member"), ClientIp::default(), Path(id)).await.unwrap().0["url"].as_str().unwrap().to_owned();
        let t = url.split("t=").nth(1).unwrap().to_owned();
        let mut h = HeaderMap::new();
        h.insert(header::RANGE, "bytes=2-5".parse().unwrap());
        let signed_out = || Err(ApiError::new(StatusCode::UNAUTHORIZED, "Sign in first."));
        let r = video(State(app.clone()), signed_out(), ClientIp::default(), Path(id), Query(Video { t: Some(t.clone()), download: false }), h).await.unwrap();
        assert_eq!(r.status(), StatusCode::PARTIAL_CONTENT);
        assert_eq!(r.headers()[header::CONTENT_RANGE], "bytes 2-5/10");
        assert_eq!(&axum::body::to_bytes(r.into_body(), 100).await.unwrap()[..], b"2345");
        // Asked as the app and the web console ask.
        let q = |u: &str| Query::<Video>::try_from_uri(&u.parse().unwrap()).map(|q| q.0.download);
        assert_eq!(q("http://x/v?download=1").ok(), Some(true));
        assert_eq!(q("http://x/v?download=true").ok(), Some(true));
        assert_eq!(q("http://x/v?t=abc").ok(), Some(false));
        // Not for downloading, nor another recording, nor a made-up link.
        assert!(video(State(app.clone()), signed_out(), ClientIp::default(), Path(id), Query(Video { t: Some(t.clone()), download: true }), HeaderMap::new()).await.is_err());
        assert!(video(State(app.clone()), signed_out(), ClientIp::default(), Path(id + 1), Query(Video { t: Some(t), download: false }), HeaderMap::new()).await.is_err());
        assert!(video(State(app.clone()), signed_out(), ClientIp::default(), Path(id), Query(Video { t: Some("guess".into()), download: false }), HeaderMap::new()).await.is_err());
        // Played twice in a row: Activity says it once.
        let _ = play(State(app.clone()), who(1, "Sam", "member"), ClientIp::default(), Path(id)).await.unwrap();
        let viewed: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'recording_viewed'", [], |r| r.get(0)).unwrap();
        assert_eq!(viewed, 1);
        // Downloaded, signed in: named, and said.
        let r = video(State(app.clone()), Ok(who(1, "Sam", "member")), ClientIp::default(), Path(id), Query(Video { t: None, download: true }), HeaderMap::new()).await.unwrap();
        assert!(r.headers()[header::CONTENT_DISPOSITION].to_str().unwrap().starts_with("attachment; filename=\"Desk 20"));
    }

    #[test]
    fn ranges_as_players_ask_for_them() {
        assert_eq!(byte_range("bytes=0-", 100), Some((0, 99)));
        assert_eq!(byte_range("bytes=10-19", 100), Some((10, 19)));
        assert_eq!(byte_range("bytes=90-500", 100), Some((90, 99)));
        assert_eq!(byte_range("bytes=-10", 100), Some((90, 99)));
        assert_eq!(byte_range("bytes=100-", 100), None);
        assert_eq!(byte_range("bytes=5-1", 100), None);
        assert_eq!(byte_range("items=0-1", 100), None);
    }

    #[test]
    fn people_are_named_without_what_they_connected_with() {
        assert_eq!(person_of("Sam Rivera (Chrome on Linux)"), "Sam Rivera");
        assert_eq!(person_of("Kim"), "Kim");
        assert_eq!(person_of("(odd)"), "(odd)");
    }

    #[tokio::test]
    async fn old_ones_go_and_the_oldest_past_the_space_allowed() {
        let app = app("prune");
        let t = now();
        for (i, ended) in [(1, t - 40 * 86_400), (2, t - 3 * 86_400), (3, t - 2 * 86_400), (4, t - 86_400 - 10)] {
            let key = format!("prune-rec-{i}");
            let mut m = meta(&key, 4, &[]);
            m.now = t;
            m.ended = ended;
            m.started = ended - 60;
            let _ = body(begin(State(app.clone()), bearer(7), Json(m)).await).await;
            send(&app, 7, &key, 0, b"abcd").await;
        }
        let keys = || -> Vec<String> { app.db.lock().unwrap().prepare("SELECT key FROM recordings ORDER BY id").unwrap().query_map([], |r| r.get(0)).unwrap().map(Result::unwrap).collect() };
        // Past 30 days: gone (the last piece pruned as it came in).
        assert_eq!(keys(), ["prune-rec-2", "prune-rec-3", "prune-rec-4"]);
        // 4 GB each, 12 GB in all, past the 10 GB allowed: the oldest goes.
        app.db.lock().unwrap().execute("UPDATE recordings SET size = size * (1 << 30)", []).unwrap();
        prune(&app, t);
        assert_eq!(keys(), ["prune-rec-3", "prune-rec-4"]);
        // Kept for a day: what's older goes.
        change(&app, &who(4, "Ada", "admin"), &ClientIp::default(), Some(true), Some(1), Some(10)).unwrap();
        assert!(enabled(&app.db.lock().unwrap()));
        assert!(keys().is_empty());
        assert!(change(&app, &who(4, "Ada", "admin"), &ClientIp::default(), None, Some(0), None).is_err());
    }

    #[tokio::test]
    async fn a_session_says_whether_its_recorded() {
        let app = app("verdict");
        assert_eq!(verdict(&app, 7), None);
        change(&app, &who(4, "Ada", "admin"), &ClientIp::default(), Some(true), None, None).unwrap();
        // Not on: as an older agent (nothing said it records).
        assert_eq!(verdict(&app, 7), Some("older"));
        // Being helped: never.
        assert_eq!(verdict(&app, 9), None);
        missed(&app, 7, "Desk", "Sam", &ClientIp::default());
        missed(&app, 7, "Desk", "Sam", &ClientIp::default());
        let n: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'recording_missed'", [], |r| r.get(0)).unwrap();
        assert_eq!(n, 1);
    }
}
