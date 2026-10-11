//! Server backups (admins): a consistent copy of the database (people,
//! computers, hosts, settings, activity, everyone's encrypted sync), made now
//! or on a schedule, kept as the last few files in a folder, downloadable, and
//! restorable in place or from a file on a brand-new server.
//!
//! A backup is the SQLite file, gzipped, named for when it was made (UTC):
//! `periscope-20261002-030000.db.gz`. Restoring writes the chosen file beside
//! the database as `periscope.db.restore`; the server swaps it in the next
//! time it starts (before anything has the database open), and exits so the
//! container's restart policy brings it back. Before swapping in a restore
//! the server backs itself up first, so a wrong choice can be undone.
//!
//! PERISCOPE_BACKUP_SCHEDULE (off, daily, weekly, monthly), PERISCOPE_BACKUP_TIME
//! (HH:MM, UTC), PERISCOPE_BACKUP_RETENTION (1 to 99) and PERISCOPE_BACKUP_PATH
//! (the folder, `backups` in the data folder by default) set it from the
//! environment, and Settings shows the first three locked.

use std::io::{Read, Write};
use std::path::{Path as FsPath, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use axum::Json;
use axum::body::Body;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, HeaderValue, StatusCode, header};
use axum::response::{IntoResponse, Response};
use flate2::Compression;
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use futures_util::StreamExt;
use rusqlite::{Connection, OpenFlags, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::io::AsyncWriteExt;

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

const SCHEDULES: [&str; 4] = ["off", "daily", "weekly", "monthly"];
const DEFAULT_RETENTION: i64 = 7;
/// What an uploaded backup may weigh.
const UPLOAD_MAX: u64 = 2_000_000_000;
/// The most a backup may weigh once unpacked (a small gzip file can claim far more).
const UNPACKED_MAX: u64 = 8_000_000_000;

/// What the last scheduled or manual backup said, for Settings.
#[derive(Default)]
struct Status {
    last_error: Option<String>,
    running: bool,
}

fn status() -> &'static Mutex<Status> {
    static S: OnceLock<Mutex<Status>> = OnceLock::new();
    S.get_or_init(Mutex::default)
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().map(|v| v.trim().to_owned()).filter(|v| !v.is_empty())
}

/// Where backups are kept.
pub fn folder(app: &App) -> PathBuf {
    env("PERISCOPE_BACKUP_PATH").map(PathBuf::from).unwrap_or_else(|| app.data_dir.join("backups"))
}

#[derive(Clone, Debug, PartialEq)]
pub struct Schedule {
    pub schedule: String,
    /// "HH:MM", UTC.
    pub time: String,
    pub retention: i64,
}

fn locked() -> bool {
    env("PERISCOPE_BACKUP_SCHEDULE").is_some() || env("PERISCOPE_BACKUP_TIME").is_some() || env("PERISCOPE_BACKUP_RETENTION").is_some()
}

fn valid_time(t: &str) -> bool {
    let Some((h, m)) = t.split_once(':') else { return false };
    t.len() == 5 && h.parse::<u32>().is_ok_and(|h| h < 24) && m.parse::<u32>().is_ok_and(|m| m < 60)
}

fn clamp_retention(n: i64) -> i64 {
    n.clamp(1, 99)
}

/// The schedule in force: the environment where it says, else what an admin
/// chose, else off.
pub fn schedule(db: &Connection) -> Schedule {
    let saved = |key: &str| -> Option<String> {
        db.query_row("SELECT value FROM settings WHERE key = ?1", params![key], |r| r.get(0)).optional().ok().flatten()
    };
    let schedule = env("PERISCOPE_BACKUP_SCHEDULE")
        .map(|s| s.to_lowercase())
        .or_else(|| saved("backup_schedule"))
        .filter(|s| SCHEDULES.contains(&s.as_str()))
        .unwrap_or_else(|| "off".into());
    let time = env("PERISCOPE_BACKUP_TIME").or_else(|| saved("backup_time")).filter(|t| valid_time(t)).unwrap_or_else(|| "03:00".into());
    let retention = env("PERISCOPE_BACKUP_RETENTION")
        .or_else(|| saved("backup_retention"))
        .and_then(|r| r.parse::<i64>().ok())
        .map(clamp_retention)
        .unwrap_or(DEFAULT_RETENTION);
    Schedule { schedule, time, retention }
}

// Dates, without a calendar crate: days since 1970-01-01 and back.

fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

pub(crate) fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (yoe + era * 400 + i64::from(m <= 2), m, d)
}

/// 0 is Sunday.
fn weekday(days: i64) -> i64 {
    (days + 4).rem_euclid(7)
}

/// `20261002-030000`, for a Unix time.
fn stamp(at: i64) -> String {
    let days = at.div_euclid(86_400);
    let secs = at.rem_euclid(86_400);
    let (y, m, d) = civil_from_days(days);
    format!("{y:04}{m:02}{d:02}-{:02}{:02}{:02}", secs / 3600, secs % 3600 / 60, secs % 60)
}

fn name_for(at: i64) -> String {
    format!("periscope-{}.db.gz", stamp(at))
}

/// The time a backup's name says, if it's one of ours.
fn parse_name(name: &str) -> Option<i64> {
    let s = name.strip_prefix("periscope-")?.strip_suffix(".db.gz")?;
    if s.len() != 15 || s.as_bytes()[8] != b'-' || !s.bytes().enumerate().all(|(i, b)| i == 8 || b.is_ascii_digit()) {
        return None;
    }
    let n = |a: usize, b: usize| s[a..b].parse::<i64>().ok();
    let (y, m, d, hh, mm, ss) = (n(0, 4)?, n(4, 6)?, n(6, 8)?, n(9, 11)?, n(11, 13)?, n(13, 15)?);
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) || hh > 23 || mm > 59 || ss > 59 {
        return None;
    }
    Some(days_from_civil(y, m, d) * 86_400 + hh * 3600 + mm * 60 + ss)
}

fn seconds_of(time: &str) -> i64 {
    let (h, m) = time.split_once(':').unwrap_or(("3", "0"));
    h.parse::<i64>().unwrap_or(3) * 3600 + m.parse::<i64>().unwrap_or(0) * 60
}

/// The latest moment on the schedule that isn't after `at`: today's time (or
/// yesterday's) for daily, the last Sunday's for weekly, the last 1st's for
/// monthly. None when off.
fn last_slot(s: &Schedule, at: i64) -> Option<i64> {
    let secs = seconds_of(&s.time);
    let day = at.div_euclid(86_400);
    match s.schedule.as_str() {
        "daily" => {
            let c = day * 86_400 + secs;
            Some(if c > at { c - 86_400 } else { c })
        }
        "weekly" => {
            let c = (day - weekday(day)) * 86_400 + secs;
            Some(if c > at { c - 7 * 86_400 } else { c })
        }
        "monthly" => {
            let (y, m, _) = civil_from_days(day);
            let c = days_from_civil(y, m, 1) * 86_400 + secs;
            if c <= at {
                return Some(c);
            }
            let (py, pm) = if m == 1 { (y - 1, 12) } else { (y, m - 1) };
            Some(days_from_civil(py, pm, 1) * 86_400 + secs)
        }
        _ => None,
    }
}

/// The next moment a backup runs, for Settings.
fn next_slot(s: &Schedule, at: i64) -> Option<i64> {
    let last = last_slot(s, at)?;
    // The slot after `last`: walk forward a minute past it.
    let after = match s.schedule.as_str() {
        "daily" => last + 86_400,
        "weekly" => last + 7 * 86_400,
        _ => {
            let (y, m, _) = civil_from_days(last.div_euclid(86_400));
            let (ny, nm) = if m == 12 { (y + 1, 1) } else { (y, m + 1) };
            days_from_civil(ny, nm, 1) * 86_400 + seconds_of(&s.time)
        }
    };
    Some(after)
}

struct Entry {
    name: String,
    at: i64,
    size: u64,
}

/// The backups in the folder, newest first.
fn list(dir: &FsPath) -> Vec<Entry> {
    let mut out: Vec<Entry> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            let at = parse_name(&name)?;
            Some(Entry { name, at, size: e.metadata().ok()?.len() })
        })
        .collect();
    out.sort_by_key(|e| std::cmp::Reverse(e.at));
    out
}

/// A name from the address that is one of ours and nothing else.
fn clean(name: &str) -> ApiResult<&str> {
    if parse_name(name).is_some() {
        Ok(name)
    } else {
        Err(ApiError::new(StatusCode::NOT_FOUND, "That isn't one of the backups."))
    }
}

/// A backup named for a time well ahead of now (the clock stepped back, or a
/// file was copied in) is left alone: it would sort as the newest and have the
/// real newest ones pruned in its place.
fn from_the_future(e: &Entry, now: i64) -> bool {
    e.at > now + 3600
}

fn keep_only(dir: &FsPath, keep: i64) {
    let now = now();
    for old in list(dir).into_iter().filter(|e| !from_the_future(e, now)).skip(keep.max(1) as usize) {
        let _ = std::fs::remove_file(dir.join(old.name));
    }
}

#[cfg(unix)]
fn private(file: &mut std::fs::OpenOptions) -> &mut std::fs::OpenOptions {
    use std::os::unix::fs::OpenOptionsExt;
    file.mode(0o600)
}

#[cfg(not(unix))]
fn private(file: &mut std::fs::OpenOptions) -> &mut std::fs::OpenOptions {
    file
}

/// Makes a backup now: a snapshot of the live database (taken without
/// stopping anything), gzipped into the folder, then the oldest beyond
/// the retention removed. Returns its file name.
fn make(app: &App, at: i64) -> anyhow::Result<String> {
    use anyhow::Context;
    let dir = folder(app);
    std::fs::create_dir_all(&dir).with_context(|| format!("can't make {}", dir.display()))?;
    let name = name_for(at);
    let snapshot = dir.join(format!(".{name}.db.part"));
    let _ = std::fs::remove_file(&snapshot);
    // Its own read-only connection, so a big database being copied never holds
    // up everything else that wants the live one (WAL lets it read beside the writers).
    {
        let reader = Connection::open_with_flags(app.data_dir.join("periscope.db"), OpenFlags::SQLITE_OPEN_READ_ONLY).context("couldn't open the database to copy it")?;
        reader.execute("VACUUM INTO ?1", params![snapshot.to_string_lossy()]).context("couldn't copy the database")?;
    }
    let target = dir.join(&name);
    let part = dir.join(format!(".{name}.part"));
    let result = (|| -> anyhow::Result<()> {
        let mut input = std::fs::File::open(&snapshot)?;
        let mut options = std::fs::OpenOptions::new();
        let out = private(options.write(true).create(true).truncate(true)).open(&part)?;
        let mut gz = GzEncoder::new(out, Compression::new(6));
        std::io::copy(&mut input, &mut gz)?;
        gz.finish()?.sync_all()?;
        std::fs::rename(&part, &target)?;
        Ok(())
    })();
    let _ = std::fs::remove_file(&snapshot);
    if result.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    result.with_context(|| format!("couldn't write {}", target.display()))?;
    let keep = schedule(&app.db.lock().unwrap()).retention;
    keep_only(&dir, keep);
    Ok(name)
}

/// Looks over a database file before it is trusted: it opens, passes
/// SQLite's own check, is a Periscope database, and isn't from a newer
/// server than this one (which would not understand it).
fn check_db(path: &FsPath) -> Result<(), String> {
    let conn = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_ONLY).map_err(|_| "That isn't a Periscope backup.".to_owned())?;
    let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).map_err(|_| "That isn't a Periscope backup.".to_owned())?;
    let has_users: i64 = conn
        .query_row("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name IN ('users', 'devices', 'settings')", [], |r| r.get(0))
        .map_err(|_| "That isn't a Periscope backup.".to_owned())?;
    if version < 1 || has_users != 3 {
        return Err("That isn't a Periscope backup.".into());
    }
    if version as usize > crate::db::steps() {
        return Err("That backup is from a newer Periscope Server. Update this one first.".into());
    }
    let ok: String = conn.query_row("PRAGMA integrity_check", [], |r| r.get(0)).map_err(|_| "That backup is damaged.".to_owned())?;
    if ok != "ok" {
        return Err("That backup is damaged.".into());
    }
    Ok(())
}

fn restore_path(data: &FsPath) -> PathBuf {
    data.join("periscope.db.restore")
}

/// Unpacks `source` (a backup file, gzipped or the bare database) to the
/// restore file, checks it, and leaves it there for the next start.
fn stage(data: &FsPath, source: &FsPath) -> Result<(), String> {
    let target = restore_path(data);
    let part = data.join(format!("periscope.db.restore.{}.part", crate::auth::token(6)));
    let result = (|| -> Result<(), String> {
        let mut file = std::fs::File::open(source).map_err(|_| "Couldn't read that file.".to_owned())?;
        let mut magic = [0u8; 2];
        let n = file.read(&mut magic).map_err(|_| "Couldn't read that file.".to_owned())?;
        drop(file);
        let file = std::fs::File::open(source).map_err(|_| "Couldn't read that file.".to_owned())?;
        let mut options = std::fs::OpenOptions::new();
        let mut out = private(options.write(true).create(true).truncate(true)).open(&part).map_err(|_| "Couldn't write the restore file.".to_owned())?;
        let wrote = if n == 2 && magic == [0x1f, 0x8b] {
            std::io::copy(&mut GzDecoder::new(file).take(UNPACKED_MAX + 1), &mut out).map_err(|_| "That backup is damaged.".to_owned())?
        } else {
            std::io::copy(&mut (&file).take(UNPACKED_MAX + 1), &mut out).map_err(|_| "Couldn't write the restore file.".to_owned())?
        };
        if wrote > UNPACKED_MAX {
            return Err("That backup is far too big to be one.".into());
        }
        out.flush().ok();
        drop(out);
        check_db(&part)?;
        std::fs::rename(&part, &target).map_err(|_| "Couldn't write the restore file.".to_owned())
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    result
}

/// At start, before the database is opened: swaps in a staged restore. A
/// restore that doesn't check out is set aside and the current database is
/// used as it was.
pub fn apply_pending(data: &FsPath) {
    // Leftovers of uploads and stagings that were cut off.
    for e in std::fs::read_dir(data).into_iter().flatten().flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if name.starts_with("periscope.db.upload") || (name.starts_with("periscope.db.restore.") && name.ends_with(".part")) {
            let _ = std::fs::remove_file(e.path());
        }
    }
    let restore = restore_path(data);
    if !restore.exists() {
        return;
    }
    let db = data.join("periscope.db");
    if let Err(why) = check_db(&restore) {
        crate::log_line!("Not restoring: {why}");
        let _ = std::fs::rename(&restore, data.join("periscope.db.restore-refused"));
        return;
    }
    let old = data.join("periscope.db.replaced");
    let old_wal = data.join("periscope.db.replaced-wal");
    let wal = data.join("periscope.db-wal");
    let _ = std::fs::remove_file(&old);
    let _ = std::fs::remove_file(&old_wal);
    if db.exists() && std::fs::rename(&db, &old).is_err() {
        crate::log_line!("Not restoring: couldn't move the current database aside.");
        return;
    }
    // The old database's journal is its own: left beside the new file it would
    // be replayed into it. It's moved aside with it (not deleted), so a swap
    // that fails puts back everything, the writes not yet folded in included.
    let had_wal = wal.exists() && std::fs::rename(&wal, &old_wal).is_ok();
    let _ = std::fs::remove_file(data.join("periscope.db-shm"));
    if std::fs::rename(&restore, &db).is_err() {
        let _ = std::fs::rename(&old, &db);
        if had_wal {
            let _ = std::fs::rename(&old_wal, &wal);
        }
        crate::log_line!("Not restoring: couldn't put the backup in place.");
        return;
    }
    let _ = std::fs::remove_file(&old);
    let _ = std::fs::remove_file(&old_wal);
    crate::log_line!("Restored the database from a backup.");
}

/// The server leaves so its restart policy starts it again on the restored
/// database.
fn restart_soon() {
    tokio::spawn(async {
        tokio::time::sleep(Duration::from_millis(1500)).await;
        crate::log_line!("Restarting to finish restoring a backup.");
        std::process::exit(0);
    });
}

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() { Ok(()) } else { Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that.")) }
}

fn entry_json(e: &Entry) -> Value {
    json!({ "name": e.name, "at": e.at, "size": e.size })
}

/// Whether a backup is running, put back however its task ends.
struct Running;

impl Drop for Running {
    fn drop(&mut self) {
        status().lock().unwrap().running = false;
    }
}

/// Runs a backup and records how it went. It runs as a task of its own, so a
/// browser that leaves mid-request (a closed tab, a dropped connection) can't
/// stop it halfway, or leave it marked as running for good.
async fn run(app: &Arc<App>, by: Option<&User>, ip: &ClientIp) -> anyhow::Result<String> {
    let who = by.map(|u| (u.id, u.name.clone()));
    tokio::spawn(run_task(app.clone(), who, ip.clone())).await.map_err(anyhow::Error::from)?
}

async fn run_task(app: Arc<App>, who: Option<(i64, String)>, ip: ClientIp) -> anyhow::Result<String> {
    {
        let mut s = status().lock().unwrap();
        if s.running {
            anyhow::bail!("A backup is already running.");
        }
        s.running = true;
    }
    let _running = Running;
    let a = app.clone();
    let result = tokio::task::spawn_blocking(move || make(&a, now())).await.map_err(anyhow::Error::from).and_then(|r| r);
    {
        let mut s = status().lock().unwrap();
        match &result {
            Ok(_) => s.last_error = None,
            Err(e) => {
                s.last_error = Some(format!("{e:#}"));
                crate::log_line!("backup failed: {e:#}");
            }
        }
    }
    if let Ok(name) = &result {
        let db = app.db.lock().unwrap();
        let actor = match &who {
            Some((id, name)) => Actor::Named(*id, name),
            None => Actor::Nobody,
        };
        activity::record(&db, actor, "backup_made", None, json!({ "name": name, "scheduled": who.is_none() }), &ip);
    }
    result
}

/// For the server's health: the schedule, when the newest backup was made,
/// whether one that was due hasn't been (the scheduler catches up within a
/// minute, so ten minutes late, and none being made, means it couldn't),
/// and the last run's error.
pub(crate) fn health(app: &App) -> (Schedule, Option<i64>, bool, Option<String>) {
    let s = schedule(&app.db.lock().unwrap());
    let at = now();
    let newest = list(&folder(app)).into_iter().find(|e| !from_the_future(e, at)).map(|e| e.at);
    let (error, running) = {
        let st = status().lock().unwrap();
        (st.last_error.clone(), st.running)
    };
    // One being made now isn't one missed.
    let overdue = !running && last_slot(&s, at - 600).is_some_and(|due| newest.unwrap_or(0) < due);
    (s, newest, overdue, error)
}

/// Once a minute: is the newest backup older than the latest scheduled
/// moment? Then it's time. (A server that was off at that moment makes
/// its backup as it starts.)
pub fn start(app: Arc<App>) {
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_secs(20)).await;
        loop {
            let s = schedule(&app.db.lock().unwrap());
            if let Some(slot) = last_slot(&s, now()) {
                let now_at = now();
                let newest = list(&folder(&app)).into_iter().find(|e| !from_the_future(e, now_at)).map(|e| e.at).unwrap_or(0);
                let failing = status().lock().unwrap().last_error.is_some();
                // After a failure, try again every few minutes, not every minute.
                let hold = failing && now() % 600 > 60;
                if newest < slot && !hold {
                    let _ = run(&app, None, &ClientIp::default()).await;
                }
            }
            tokio::time::sleep(Duration::from_secs(60)).await;
        }
    });
}

pub async fn overview(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let (s, dir) = (schedule(&app.db.lock().unwrap()), folder(&app));
    let (error, running) = {
        let st = status().lock().unwrap();
        (st.last_error.clone(), st.running)
    };
    let kept = list(&dir);
    Ok(Json(json!({
        "schedule": s.schedule,
        "time": s.time,
        "retention": s.retention,
        "locked": locked(),
        "folder": dir.display().to_string(),
        "next": next_slot(&s, now()),
        "backups": kept.iter().map(entry_json).collect::<Vec<_>>(),
        "last_error": error,
        "running": running,
    })))
}

pub async fn make_now(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let name = run(&app, Some(&user), &ip).await.map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, format!("{e:#}")))?;
    let at = parse_name(&name).unwrap_or_else(now);
    let size = std::fs::metadata(folder(&app).join(&name)).map(|m| m.len()).unwrap_or(0);
    Ok(Json(json!({ "ok": true, "backup": entry_json(&Entry { name, at, size }) })))
}

#[derive(Deserialize)]
pub struct Change {
    schedule: Option<String>,
    time: Option<String>,
    retention: Option<i64>,
}

pub async fn set_schedule(State(app): State<Arc<App>>, user: User, ip: ClientIp, Json(c): Json<Change>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    if locked() {
        return Err(ApiError::new(StatusCode::CONFLICT, "The server's environment sets this (PERISCOPE_BACKUP_*); change it there."));
    }
    if c.schedule.as_deref().is_some_and(|s| !SCHEDULES.contains(&s)) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Schedule must be Off, Daily, Weekly or Monthly."));
    }
    if c.time.as_deref().is_some_and(|t| !valid_time(t)) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Time must look like 03:00 (UTC)."));
    }
    if c.retention.is_some_and(|r| !(1..=99).contains(&r)) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Keep between 1 and 99 backups."));
    }
    let db = app.db.lock().unwrap();
    let put = |key: &str, value: &str| {
        db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value", params![key, value])
    };
    if let Some(s) = &c.schedule {
        put("backup_schedule", s)?;
    }
    if let Some(t) = &c.time {
        put("backup_time", t)?;
    }
    if let Some(r) = c.retention {
        put("backup_retention", &r.to_string())?;
    }
    let current = schedule(&db);
    activity::record(&db, Actor::User(&user), "backup_schedule", None, json!({ "schedule": current.schedule, "time": current.time, "retention": current.retention }), &ip);
    drop(db);
    // A lower number keeps fewer files from now on.
    keep_only(&folder(&app), current.retention);
    Ok(Json(json!({ "ok": true })))
}

pub async fn download(State(app): State<Arc<App>>, user: User, Path(name): Path<String>) -> ApiResult<Response> {
    admin_only(&user)?;
    let name = clean(&name)?;
    let path = folder(&app).join(name);
    let file = tokio::fs::File::open(&path).await.map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."))?;
    let size = file.metadata().await.map(|m| m.len()).unwrap_or(0);
    let mut headers = HeaderMap::new();
    headers.insert(header::CONTENT_TYPE, HeaderValue::from_static("application/gzip"));
    headers.insert(header::CONTENT_LENGTH, HeaderValue::from(size));
    headers.insert(header::CONTENT_DISPOSITION, HeaderValue::from_str(&format!("attachment; filename=\"{name}\"")).unwrap());
    headers.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    Ok((headers, Body::from_stream(tokio_util_stream(file))).into_response())
}

/// A file as a body stream, in 64 KB pieces.
fn tokio_util_stream(file: tokio::fs::File) -> impl futures_util::Stream<Item = std::io::Result<Vec<u8>>> {
    use tokio::io::AsyncReadExt;
    futures_util::stream::unfold(file, |mut f| async move {
        let mut buf = vec![0u8; 65_536];
        match f.read(&mut buf).await {
            Ok(0) => None,
            Ok(n) => {
                buf.truncate(n);
                Some((Ok(buf), f))
            }
            Err(e) => Some((Err(e), f)),
        }
    })
}

pub async fn remove(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(name): Path<String>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let name = clean(&name)?;
    std::fs::remove_file(folder(&app).join(name)).map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."))?;
    let db = app.db.lock().unwrap();
    activity::record(&db, Actor::User(&user), "backup_deleted", None, json!({ "name": name }), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// One restore at a time: staging uses one file beside the database.
static STAGING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

struct Staging;

impl Staging {
    fn take() -> ApiResult<Self> {
        if STAGING.swap(true, std::sync::atomic::Ordering::SeqCst) {
            return Err(ApiError::new(StatusCode::CONFLICT, "A restore is already being prepared."));
        }
        Ok(Self)
    }
}

impl Drop for Staging {
    fn drop(&mut self) {
        STAGING.store(false, std::sync::atomic::Ordering::SeqCst);
    }
}

/// From a file in hand to a restarting server: it's checked and staged, the
/// server is backed up as it is, and the restart is set going. As a task of its
/// own, so a browser leaving partway can't leave a restore staged that nobody
/// finished (which the next unrelated restart would then swap in).
async fn restore_task(app: Arc<App>, who: (i64, String), ip: ClientIp, source: PathBuf, remove_source: bool, label: String, _held: Staging) -> ApiResult<()> {
    let data = app.data_dir.clone();
    // Look it over before the server is backed up and restarts.
    let staged = {
        let (data, source) = (data.clone(), source.clone());
        tokio::task::spawn_blocking(move || {
            let r = stage(&data, &source);
            if remove_source {
                let _ = std::fs::remove_file(&source);
            }
            r
        })
        .await
        .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't prepare the restore."))?
    };
    staged.map_err(|why| ApiError::new(StatusCode::UNPROCESSABLE_ENTITY, why))?;
    // The server as it is now, kept (a failed backup stops the restore).
    if let Err(e) = run_task(app.clone(), Some(who.clone()), ip.clone()).await {
        let _ = std::fs::remove_file(restore_path(&data));
        return Err(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, format!("Couldn't back up the server first, so nothing was restored: {e:#}")));
    }
    {
        let db = app.db.lock().unwrap();
        activity::record(&db, Actor::Named(who.0, &who.1), "backup_restored", None, json!({ "name": label }), &ip);
    }
    restart_soon();
    Ok(())
}

async fn finish(task: tokio::task::JoinHandle<ApiResult<()>>) -> ApiResult<Json<Value>> {
    task.await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "The restore stopped."))??;
    Ok(Json(json!({ "ok": true, "restarting": true })))
}

/// Restores a kept backup: backs the server up as it is, stages the choice,
/// and restarts. Everyone is signed out (the restored database has its own
/// sessions), and computers reconnect on their own.
pub async fn restore(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(name): Path<String>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let name = clean(&name)?.to_owned();
    let source = folder(&app).join(&name);
    if !source.exists() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."));
    }
    let held = Staging::take()?;
    finish(tokio::spawn(restore_task(app, (user.id, user.name.clone()), ip, source, false, name, held))).await
}

/// Restores from a file the admin brings (a backup downloaded earlier).
pub async fn upload_restore(State(app): State<Arc<App>>, user: User, ip: ClientIp, body: Body) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let held = Staging::take()?;
    let upload = receive(&app, body).await?;
    finish(tokio::spawn(restore_task(app, (user.id, user.name.clone()), ip, upload, true, "an uploaded file".to_owned(), held))).await
}

/// A new server's first page can restore too, with the setup code: the only
/// time nobody is signed in and the database is empty.
pub async fn setup_restore(State(app): State<Arc<App>>, ip: ClientIp, headers: HeaderMap, body: Body) -> ApiResult<Json<Value>> {
    use crate::guard::Guess;
    app.limits.check(&ip, Guess::Code)?;
    let typed = headers.get("x-setup-code").and_then(|v| v.to_str().ok()).unwrap_or("").trim().to_uppercase();
    let allowed = {
        let code = app.setup_code.lock().unwrap();
        code.as_deref().is_some_and(|c| c == typed)
    };
    if !allowed {
        app.limits.failed(&ip, Guess::Code);
        return Err(ApiError::new(StatusCode::FORBIDDEN, "That setup code isn't right. It's in the server's log."));
    }
    let users: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM users", [], |r| r.get(0))?;
    if users > 0 {
        return Err(ApiError::new(StatusCode::CONFLICT, "This server is set up already."));
    }
    let held = Staging::take()?;
    let upload = receive(&app, body).await?;
    // Nothing to back up on a server with no one on it: staged, then restarted.
    let task = tokio::spawn(async move {
        let _held = held;
        let data = app.data_dir.clone();
        let staged = {
            let upload = upload.clone();
            tokio::task::spawn_blocking(move || {
                let r = stage(&data, &upload);
                let _ = std::fs::remove_file(&upload);
                r
            })
            .await
            .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't prepare the restore."))?
        };
        staged.map_err(|why| ApiError::new(StatusCode::UNPROCESSABLE_ENTITY, why))?;
        restart_soon();
        Ok(())
    });
    finish(task).await
}

/// Streams an uploaded backup to a file of its own beside the database, and
/// gives its path (the caller stages it).
async fn receive(app: &Arc<App>, body: Body) -> ApiResult<PathBuf> {
    let data = app.data_dir.clone();
    let part = data.join(format!("periscope.db.upload-{}", crate::auth::token(6)));
    let mut file = tokio::fs::File::create(&part).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't make the file."))?;
    let mut stream = body.into_data_stream();
    let mut total = 0u64;
    let mut fail = None;
    while let Some(chunk) = stream.next().await {
        let chunk = match chunk {
            Ok(c) => c,
            Err(_) => {
                fail = Some(ApiError::new(StatusCode::BAD_REQUEST, "The upload broke off."));
                break;
            }
        };
        total += chunk.len() as u64;
        if total > UPLOAD_MAX {
            fail = Some(ApiError::new(StatusCode::PAYLOAD_TOO_LARGE, "That file is too big to be a backup."));
            break;
        }
        if file.write_all(&chunk).await.is_err() {
            fail = Some(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't write the file."));
            break;
        }
    }
    file.flush().await.ok();
    drop(file);
    if let Some(e) = fail {
        let _ = std::fs::remove_file(&part);
        return Err(e);
    }
    Ok(part)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(y: i64, m: i64, d: i64, hh: i64, mm: i64) -> i64 {
        days_from_civil(y, m, d) * 86_400 + hh * 3600 + mm * 60
    }

    fn sched(kind: &str, time: &str) -> Schedule {
        Schedule { schedule: kind.into(), time: time.into(), retention: 7 }
    }

    #[test]
    fn dates_round_trip() {
        for days in [-1, 0, 59, 60, 365, 11_017, 20_000, 20_361, 47_540] {
            let (y, m, d) = civil_from_days(days);
            assert_eq!(days_from_civil(y, m, d), days);
        }
        assert_eq!(civil_from_days(0), (1970, 1, 1));
        assert_eq!(weekday(0), 4); // a Thursday
        assert_eq!(weekday(days_from_civil(2026, 10, 4)), 0); // a Sunday
    }

    #[test]
    fn names_say_when() {
        let t = at(2026, 10, 2, 3, 5) + 9;
        assert_eq!(name_for(t), "periscope-20261002-030509.db.gz");
        assert_eq!(parse_name(&name_for(t)), Some(t));
        for bad in ["periscope-20261302-030509.db.gz", "periscope-2026100-2030509.db.gz", "../periscope-20261002-030509.db.gz", "periscope-20261002-030509.db", "other.db.gz", "periscope-20261002-030560.db.gz"] {
            assert_eq!(parse_name(bad), None, "{bad}");
        }
    }

    #[test]
    fn the_latest_slot_follows_the_schedule() {
        let now = at(2026, 10, 2, 12, 0); // a Friday
        assert_eq!(last_slot(&sched("daily", "03:00"), now), Some(at(2026, 10, 2, 3, 0)));
        assert_eq!(last_slot(&sched("daily", "18:30"), now), Some(at(2026, 10, 1, 18, 30)));
        assert_eq!(last_slot(&sched("weekly", "03:00"), now), Some(at(2026, 9, 27, 3, 0)));
        assert_eq!(last_slot(&sched("monthly", "03:00"), now), Some(at(2026, 10, 1, 3, 0)));
        assert_eq!(last_slot(&sched("monthly", "03:00"), at(2026, 10, 1, 1, 0)), Some(at(2026, 9, 1, 3, 0)));
        assert_eq!(last_slot(&sched("monthly", "03:00"), at(2026, 1, 1, 1, 0)), Some(at(2025, 12, 1, 3, 0)));
        assert_eq!(last_slot(&sched("weekly", "03:00"), at(2026, 10, 4, 2, 0)), Some(at(2026, 9, 27, 3, 0)));
        assert_eq!(last_slot(&sched("off", "03:00"), now), None);
        assert_eq!(next_slot(&sched("daily", "03:00"), now), Some(at(2026, 10, 3, 3, 0)));
        assert_eq!(next_slot(&sched("weekly", "03:00"), now), Some(at(2026, 10, 4, 3, 0)));
        assert_eq!(next_slot(&sched("monthly", "03:00"), now), Some(at(2026, 11, 1, 3, 0)));
        assert_eq!(next_slot(&sched("monthly", "03:00"), at(2026, 12, 20, 0, 0)), Some(at(2027, 1, 1, 3, 0)));
    }

    #[test]
    fn times_are_checked() {
        assert!(valid_time("03:00") && valid_time("23:59") && valid_time("00:00"));
        assert!(!valid_time("3:00") && !valid_time("24:00") && !valid_time("03:60") && !valid_time("0300") && !valid_time(""));
    }

    fn scratch(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("periscope-backup-{tag}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn only_the_newest_are_kept_and_only_ours() {
        let dir = scratch("keep");
        for day in 1..=5 {
            std::fs::write(dir.join(name_for(at(2026, 9, day, 3, 0))), b"x").unwrap();
        }
        // One named for a time far ahead (a clock stepped back, a copied file) is
        // left alone and doesn't push the real newest out.
        let future = name_for(now() + 30 * 86_400);
        std::fs::write(dir.join(&future), b"x").unwrap();
        std::fs::write(dir.join("notes.txt"), b"mine").unwrap();
        keep_only(&dir, 3);
        let names: Vec<String> = list(&dir).into_iter().map(|e| e.name).filter(|n| *n != future).collect();
        assert_eq!(names, vec![name_for(at(2026, 9, 5, 3, 0)), name_for(at(2026, 9, 4, 3, 0)), name_for(at(2026, 9, 3, 3, 0))]);
        assert!(dir.join("notes.txt").exists() && dir.join(&future).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn database(dir: &FsPath, who: &str) -> PathBuf {
        let conn = crate::db::open(&dir.join(who)).unwrap();
        conn.execute("INSERT INTO settings (key, value) VALUES ('name', ?1)", params![who]).unwrap();
        drop(conn);
        dir.join(who).join("periscope.db")
    }

    #[test]
    fn a_staged_restore_replaces_the_database_at_start() {
        let dir = scratch("swap");
        let backup = database(&dir, "from-backup");
        let live = database(&dir, "live");
        let data = live.parent().unwrap().to_path_buf();
        // A stale journal beside the live database, which must not follow it.
        std::fs::write(data.join("periscope.db-wal"), b"stale").unwrap();
        // Gzipped, as a backup is.
        let gz = dir.join(name_for(at(2026, 10, 2, 3, 0)));
        let mut enc = GzEncoder::new(std::fs::File::create(&gz).unwrap(), Compression::new(1));
        enc.write_all(&std::fs::read(&backup).unwrap()).unwrap();
        enc.finish().unwrap();
        stage(&data, &gz).unwrap();
        assert!(restore_path(&data).exists());
        apply_pending(&data);
        assert!(!restore_path(&data).exists());
        assert!(!data.join("periscope.db-wal").exists());
        let conn = Connection::open(data.join("periscope.db")).unwrap();
        let name: String = conn.query_row("SELECT value FROM settings WHERE key = 'name'", [], |r| r.get(0)).unwrap();
        assert_eq!(name, "from-backup");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn what_isnt_a_backup_is_refused() {
        let dir = scratch("refuse");
        let junk = dir.join("junk");
        std::fs::write(&junk, b"definitely not a database, just some text that is long enough").unwrap();
        assert!(stage(&dir, &junk).is_err());
        assert!(!restore_path(&dir).exists());
        // A real SQLite file that isn't ours.
        let other = dir.join("other.db");
        Connection::open(&other).unwrap().execute_batch("CREATE TABLE t (a); PRAGMA user_version = 3;").unwrap();
        assert_eq!(stage(&dir, &other).unwrap_err(), "That isn't a Periscope backup.");
        // One from a newer server.
        let newer = database(&dir, "newer");
        Connection::open(&newer).unwrap().pragma_update(None, "user_version", crate::db::steps() as i64 + 1).unwrap();
        assert!(stage(&dir, &newer).unwrap_err().contains("newer"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_refused_restore_leaves_the_database_alone() {
        let dir = scratch("refused-start");
        let live = database(&dir, "live");
        let data = live.parent().unwrap().to_path_buf();
        std::fs::write(restore_path(&data), b"garbage").unwrap();
        apply_pending(&data);
        let conn = Connection::open(&live).unwrap();
        let name: String = conn.query_row("SELECT value FROM settings WHERE key = 'name'", [], |r| r.get(0)).unwrap();
        assert_eq!(name, "live");
        assert!(!restore_path(&data).exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
