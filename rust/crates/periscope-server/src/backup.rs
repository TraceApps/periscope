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
//! (HH:MM, in the server's time zone: TZ, else the system's), PERISCOPE_BACKUP_RETENTION (1 to 99) and PERISCOPE_BACKUP_PATH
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
    /// "HH:MM", in the server's time zone ([zone]).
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

/// `20261002-030000`, for a Unix time.
fn stamp(at: i64) -> String {
    let days = at.div_euclid(86_400);
    let secs = at.rem_euclid(86_400);
    let (y, m, d) = civil_from_days(days);
    format!("{y:04}{m:02}{d:02}-{:02}{:02}{:02}", secs / 3600, secs % 3600 / 60, secs % 60)
}

/// Why a backup was made: kept apart, so Back Up Now and each restore's
/// safety copy never push scheduled backups out of the number kept.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Made {
    Scheduled,
    /// Back Up Now.
    Manual,
    /// The copy a restore makes of the server as it was first.
    BeforeRestore,
}

impl Made {
    fn suffix(self) -> &'static str {
        match self {
            Made::Scheduled => "",
            Made::Manual => "-manual",
            Made::BeforeRestore => "-before-restore",
        }
    }

    fn of(name: &str) -> Made {
        if name.ends_with("-manual.db.gz") {
            Made::Manual
        } else if name.ends_with("-before-restore.db.gz") {
            Made::BeforeRestore
        } else {
            Made::Scheduled
        }
    }

    fn word(self) -> &'static str {
        match self {
            Made::Scheduled => "scheduled",
            Made::Manual => "manual",
            Made::BeforeRestore => "before_restore",
        }
    }
}

/// How many of each other kind (manual, before a restore) are kept.
const OTHERS_KEPT: usize = 5;

fn name_for(at: i64) -> String {
    name_made(at, Made::Scheduled)
}

fn name_made(at: i64, made: Made) -> String {
    format!("periscope-{}{}.db.gz", stamp(at), made.suffix())
}

/// The time a backup's name says, if it's one of ours.
fn parse_name(name: &str) -> Option<i64> {
    let s = name.strip_prefix("periscope-")?.strip_suffix(".db.gz")?;
    let s = s.strip_suffix("-manual").or_else(|| s.strip_suffix("-before-restore")).unwrap_or(s);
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

/// The server's own time zone, which the schedule's time is in: TZ, else
/// the system's, else UTC.
pub(crate) fn zone() -> jiff::tz::TimeZone {
    jiff::tz::TimeZone::try_system().unwrap_or(jiff::tz::TimeZone::UTC)
}

/// A time zone's name for Settings ("Europe/Berlin"): UTC for UTC by any
/// of its names, and its offset now ("UTC+02:00") for one with no name (a
/// copied /etc/localtime, a POSIX TZ string).
pub(crate) fn zone_name(tz: &jiff::tz::TimeZone) -> String {
    match tz.iana_name() {
        Some("UTC" | "Etc/UTC" | "Etc/Universal" | "Universal" | "Zulu" | "Etc/Zulu" | "Etc/UCT" | "UCT" | "GMT" | "Etc/GMT") => "UTC".into(),
        Some(name) => name.to_owned(),
        None => {
            let secs = jiff::Timestamp::now().to_zoned(tz.clone()).offset().seconds();
            if secs == 0 {
                "UTC".into()
            } else {
                format!("UTC{}{:02}:{:02}", if secs < 0 { '-' } else { '+' }, secs.abs() / 3600, secs.abs() % 3600 / 60)
            }
        }
    }
}

/// [time] on [date] in [tz], as a Unix time: on a day the clocks change, a
/// time that doesn't exist is taken as the one after the gap, and one that
/// happens twice as the first.
fn on(date: jiff::civil::Date, time: &str, tz: &jiff::tz::TimeZone) -> Option<i64> {
    let secs = seconds_of(time);
    let at = date.at((secs / 3600) as i8, (secs % 3600 / 60) as i8, 0, 0);
    Some(at.to_zoned(tz.clone()).ok()?.timestamp().as_second())
}

/// The day of the latest moment on the schedule that isn't after `at`, in
/// [tz]: today (or yesterday) for daily, the last Sunday for weekly, the
/// last 1st for monthly. None when off.
fn last_day(s: &Schedule, at: i64, tz: &jiff::tz::TimeZone) -> Option<jiff::civil::Date> {
    use jiff::ToSpan;
    let today = jiff::Timestamp::from_second(at).ok()?.to_zoned(tz.clone()).date();
    let (day, step) = match s.schedule.as_str() {
        "daily" => (today, 1.day()),
        "weekly" => (today.checked_sub(i64::from(today.weekday().to_sunday_zero_offset()).days()).ok()?, 7.days()),
        "monthly" => (today.first_of_month(), 1.month()),
        _ => return None,
    };
    if on(day, &s.time, tz)? > at { day.checked_sub(step).ok() } else { Some(day) }
}

/// The latest moment on the schedule that isn't after `at`, in [tz].
fn last_slot_in(s: &Schedule, at: i64, tz: &jiff::tz::TimeZone) -> Option<i64> {
    on(last_day(s, at, tz)?, &s.time, tz)
}

/// The next moment a backup runs, in [tz], for Settings.
fn next_slot_in(s: &Schedule, at: i64, tz: &jiff::tz::TimeZone) -> Option<i64> {
    use jiff::ToSpan;
    let last = last_day(s, at, tz)?;
    let next = match s.schedule.as_str() {
        "daily" => last.checked_add(1.day()),
        "weekly" => last.checked_add(7.days()),
        _ => last.checked_add(1.month()),
    };
    on(next.ok()?, &s.time, tz)
}

/// The latest moment on the schedule that isn't after `at`, in the server's
/// time zone.
fn last_slot(s: &Schedule, at: i64) -> Option<i64> {
    last_slot_in(s, at, &zone())
}

/// The next moment a backup runs, in the server's time zone.
fn next_slot(s: &Schedule, at: i64) -> Option<i64> {
    next_slot_in(s, at, &zone())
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

/// Keeps the newest [keep] scheduled backups, and the newest few of each
/// other kind on their own count.
fn keep_only(dir: &FsPath, keep: i64) {
    let now = now();
    let all: Vec<Entry> = list(dir).into_iter().filter(|e| !from_the_future(e, now)).collect();
    for made in [Made::Scheduled, Made::Manual, Made::BeforeRestore] {
        let n = if made == Made::Scheduled { keep.max(1) as usize } else { OTHERS_KEPT };
        for old in all.iter().filter(|e| Made::of(&e.name) == made).skip(n) {
            let _ = std::fs::remove_file(dir.join(&old.name));
        }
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
fn make(app: &App, at: i64, made: Made) -> anyhow::Result<String> {
    use anyhow::Context;
    let dir = folder(app);
    std::fs::create_dir_all(&dir).with_context(|| format!("can't make {}", dir.display()))?;
    let name = name_made(at, made);
    write_backup(app, &dir, &name)?;
    let keep = schedule(&app.db.lock().unwrap()).retention;
    keep_only(&dir, keep);
    Ok(name)
}

/// A snapshot of the live database, gzipped to [dir]/[name] (by way of
/// hidden files beside it, so a half-written one never has the name).
fn write_backup(app: &App, dir: &FsPath, name: &str) -> anyhow::Result<()> {
    use anyhow::Context;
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
        // The copy goes places the server doesn't (downloaded, fetched to
        // another computer): no link that lets someone in goes with it.
        {
            let copy = Connection::open(&snapshot)?;
            // One file, with nothing kept beside it once it's closed.
            copy.execute_batch("PRAGMA journal_mode = DELETE;")?;
            clear_links(&copy)?;
        }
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
    result.with_context(|| format!("couldn't write {}", target.display()))
}

/// The links that let someone in or add a computer, each kept as the link's
/// own token (the pages that list them show the link again): invites and
/// password reset links, install and help links, deploy keys, share links
/// and helper invites. None goes into a backup ([write_backup]), and a
/// restore clears them from whatever file it's given ([prepare_staged]).
const LINK_TABLES: [&str; 5] = ["invites", "join_links", "deploy_keys", "share_links", "helper_invites"];

/// Takes every link out of the database [conn] has open (a backup being
/// made, or one being restored), its bytes too: what's deleted is written
/// over with zeros, so none can be read out of the file's free pages.
/// Tables a very old backup doesn't have yet are skipped.
fn clear_links(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch("PRAGMA secure_delete = ON;")?;
    for table in LINK_TABLES {
        if let Err(e) = conn.execute(&format!("DELETE FROM {table}"), [])
            && !e.to_string().contains("no such table")
        {
            return Err(e);
        }
    }
    Ok(())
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

/// The start of a backup locked with a passphrase (age's format), and of
/// one in its armored text form (`age -a`).
const AGE_MAGIC: &[u8] = b"age-encryption.org/v1";
const AGE_ARMORED: &[u8] = b"-----BEGIN AGE ENCRYPTED FILE-----";

/// How hard a passphrase is made to guess (scrypt's log2 N): 17 is 128 MB
/// and a fraction of a second for each try. Fixed, rather than age's choice
/// by the processor's speed, which takes as much memory as it likes.
const LOCK_WORK: u8 = 17;
/// The most a backup to restore may ask for (1 GB, more than age itself
/// picks on a fast computer): a file asking more could take the server's
/// memory.
const UNLOCK_WORK_MAX: u8 = 20;

/// The shortest passphrase a backup downloaded from Server Backups may be
/// locked with (the app and the web console ask for the same).
const MIN_LOCK_CHARS: usize = 12;

/// One passphrase worked out at a time, each holding up to a GB of memory.
static SCRYPT: Mutex<()> = Mutex::new(());

/// The passphrase sent with a request, if any: in X-Backup-Passphrase, as
/// base64 of its UTF-8 (a header can't carry every character a passphrase
/// may have).
fn passphrase_of(headers: &HeaderMap) -> ApiResult<Option<String>> {
    use base64::Engine as _;
    let Some(v) = headers.get("x-backup-passphrase") else { return Ok(None) };
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(v.as_bytes())
        .map_err(|_| ApiError::new(StatusCode::BAD_REQUEST, "The passphrase didn't arrive whole (X-Backup-Passphrase is base64)."))?;
    let p = String::from_utf8(bytes).map_err(|_| ApiError::new(StatusCode::BAD_REQUEST, "The passphrase didn't arrive whole."))?;
    Ok(Some(p).filter(|p| !p.is_empty()))
}

/// [src] locked with [passphrase] into [dst] (age, scrypt), readable only by
/// the server's user.
fn lock_file(src: &FsPath, dst: &FsPath, passphrase: &str) -> anyhow::Result<()> {
    let mut recipient = age::scrypt::Recipient::new(age::secrecy::SecretString::from(passphrase.to_owned()));
    recipient.set_work_factor(LOCK_WORK);
    // The passphrase is worked out here, as the file's key is wrapped.
    let encryptor = {
        let _turn = SCRYPT.lock().unwrap_or_else(|e| e.into_inner());
        age::Encryptor::with_recipients(std::iter::once(&recipient as &dyn age::Recipient))?
    };
    let mut options = std::fs::OpenOptions::new();
    let out = private(options.write(true).create(true).truncate(true)).open(dst)?;
    let mut w = encryptor.wrap_output(out)?;
    std::io::copy(&mut std::fs::File::open(src)?, &mut w)?;
    w.finish()?.sync_all()?;
    Ok(())
}

/// What a locked backup holds, opened with [passphrase]: asked for (428)
/// when there's none or it's wrong (the app and the web ask again).
fn unlock(file: std::fs::File, passphrase: Option<&str>) -> ApiResult<Box<dyn Read>> {
    let bad = |why: &str| ApiError::new(StatusCode::UNPROCESSABLE_ENTITY, why);
    let pass = passphrase.ok_or_else(|| ApiError::new(StatusCode::PRECONDITION_REQUIRED, "That backup is locked with a passphrase."))?;
    let armored = age::armor::ArmoredReader::new(std::io::BufReader::new(file));
    let decryptor = age::Decryptor::new(armored).map_err(|_| bad("That backup is damaged."))?;
    if !decryptor.is_scrypt() {
        return Err(bad("That file is locked with a key, not a passphrase."));
    }
    let mut identity = age::scrypt::Identity::new(age::secrecy::SecretString::from(pass.to_owned()));
    identity.set_max_work_factor(UNLOCK_WORK_MAX);
    let _turn = SCRYPT.lock().unwrap_or_else(|e| e.into_inner());
    match decryptor.decrypt(std::iter::once(&identity as &dyn age::Identity)) {
        Ok(r) => Ok(Box::new(r)),
        Err(age::DecryptError::DecryptionFailed | age::DecryptError::NoMatchingKeys | age::DecryptError::KeyDecryptionFailed) => {
            Err(ApiError::new(StatusCode::PRECONDITION_REQUIRED, "That passphrase doesn't open this backup."))
        }
        Err(age::DecryptError::ExcessiveWork { .. }) => Err(bad(
            "That backup's passphrase takes more memory to work out than this server allows. Open it with age -d on a computer, then restore the file it gives.",
        )),
        Err(_) => Err(bad("That backup is damaged.")),
    }
}

/// Who restored what, kept in the staged file and written to its Activity
/// once it is the server's database (at the next start, [note_restored]).
const RESTORE_NOTE: &str = "restore_note";

/// What a restore changes in the file it stages, so the server it becomes is
/// safe and knows it was restored: no sign-in from the backup's time works
/// again, nor any link (see [clear_links]: one ended since would come back,
/// and a backup from before they were left out, or a bare database, has
/// them all), the copies-elsewhere token is off, the data gets a new epoch (sync.rs: the
/// apps merge without reading what's missing as deleted), and the note for its
/// Activity. Tables a very old backup doesn't have yet are skipped.
fn prepare_staged(conn: &Connection, note: &Value) -> rusqlite::Result<()> {
    conn.execute("DELETE FROM settings WHERE key IN (?1, ?2, ?3)", params![TOKEN, TOKEN_SINCE, TOKEN_LAST])?;
    put_setting(conn, crate::sync::EPOCH, &crate::auth::token(12))?;
    put_setting(conn, crate::sync::RESTORED, "1")?;
    // Who was alerted about what is the old server's: the restored one
    // starts its watching afresh (alerts.rs).
    conn.execute("DELETE FROM settings WHERE key = 'alerts_state'", [])?;
    put_setting(conn, RESTORE_NOTE, &note.to_string())?;
    conn.execute("DELETE FROM sessions", [])?;
    clear_links(conn)
}

/// At start, once the database is open: the Activity line of the restore that
/// made it (who, which file, when), and the note gone.
pub fn note_restored(db: &Connection) {
    let Some(note) = setting(db, RESTORE_NOTE).and_then(|v| serde_json::from_str::<Value>(&v).ok()) else { return };
    let _ = db.execute("DELETE FROM settings WHERE key = ?1", params![RESTORE_NOTE]);
    let name = note["actor_name"].as_str().map(str::to_owned);
    let actor = match (note["actor_id"].as_i64(), &name) {
        (Some(id), Some(n)) => Actor::Named(id, n),
        _ => Actor::Nobody,
    };
    let ip = ClientIp(note["ip"].as_str().map(str::to_owned));
    activity::record(db, actor, "backup_restored", None, json!({ "name": note["name"], "setup": note["setup"].as_bool().unwrap_or(false) }), &ip);
}

/// How much room a restore takes: in the data folder, the upload (when it's
/// one) and the unpacked database; in the backups folder, a safety backup of
/// the database as it is (its snapshot and its gzip). Each with some to spare.
fn room_needed(upload: u64, current_db: u64) -> (u64, u64) {
    const SPARE: u64 = 64 * 1024 * 1024;
    // A backup unpacks to about four times its gzip; a bare or locked file
    // about its own size: the larger is assumed.
    (upload.saturating_mul(4).saturating_add(SPARE), current_db.saturating_mul(2).saturating_add(SPARE))
}

/// Refuses a restore the disks haven't room for, saying how much. The data
/// folder's and the backups' are judged apart when they're different disks
/// (PERISCOPE_BACKUP_PATH), together when they're one.
fn check_room(data: &FsPath, backups: &FsPath, source_size: u64, needed_extra: u64) -> ApiResult<()> {
    // The database as it is: the file and its journal (the snapshot holds both).
    let current: u64 = ["periscope.db", "periscope.db-wal"].iter().map(|f| std::fs::metadata(data.join(f)).map(|m| m.len()).unwrap_or(0)).sum();
    let (on_data, on_backups) = room_needed(source_size, current);
    let on_data = on_data.saturating_add(needed_extra);
    let backups_disk = if backups.exists() { backups } else { data };
    match (crate::health::disk_space(data), crate::health::disk_space(backups_disk)) {
        (Some((free, total)), Some((bfree, btotal))) if (free, total) == (bfree, btotal) => {
            // One disk (the same free and total): both on it.
            let need = on_data.saturating_add(on_backups);
            if free < need {
                return Err(no_room(need, free));
            }
        }
        (data_disk, backup_disk) => {
            if let Some((free, _)) = data_disk
                && free < on_data
            {
                return Err(no_room(on_data, free));
            }
            if let Some((free, _)) = backup_disk
                && free < on_backups
            {
                return Err(no_room(on_backups, free));
            }
        }
    }
    Ok(())
}

fn no_room(need: u64, free: u64) -> ApiError {
    ApiError::new(
        StatusCode::INSUFFICIENT_STORAGE,
        format!("Not enough room on the server's disk to restore (needs about {}, has {}). Free some space and try again.", crate::health::human_bytes(need), crate::health::human_bytes(free)),
    )
}

/// A write that failed because the disk is full, said as that rather than as
/// a damaged backup.
fn disk_full(e: &std::io::Error) -> bool {
    e.raw_os_error() == Some(28) || e.kind() == std::io::ErrorKind::StorageFull
}

/// Unpacks `source` (a backup file, gzipped or the bare database, either
/// one locked with a passphrase or not) to the restore file, checks it, and
/// leaves it there for the next start, prepared ([prepare_staged]) with
/// [note] for its Activity.
fn stage(data: &FsPath, source: &FsPath, passphrase: Option<&str>, note: &Value) -> ApiResult<()> {
    let bad = |why: &str| ApiError::new(StatusCode::UNPROCESSABLE_ENTITY, why);
    let target = restore_path(data);
    let part = data.join(format!("periscope.db.restore.{}.part", crate::auth::token(6)));
    let result = (|| -> ApiResult<()> {
        let mut head = Vec::new();
        std::fs::File::open(source).and_then(|f| f.take(AGE_MAGIC.len() as u64).read_to_end(&mut head)).map_err(|_| bad("Couldn't read that file."))?;
        let file = std::fs::File::open(source).map_err(|_| bad("Couldn't read that file."))?;
        let locked = head == AGE_MAGIC || head.starts_with(&AGE_ARMORED[..AGE_MAGIC.len()]);
        let plain: Box<dyn Read> = if locked { unlock(file, passphrase)? } else { Box::new(file) };
        let mut plain = std::io::BufReader::new(plain);
        // The passphrase was right by now (its header checks it): what
        // doesn't read is damage.
        let gzipped = std::io::BufRead::fill_buf(&mut plain).map(|b| b.starts_with(&[0x1f, 0x8b])).map_err(|_| bad("That backup is damaged."))?;
        let mut options = std::fs::OpenOptions::new();
        let out = private(options.write(true).create(true).truncate(true)).open(&part).map_err(|_| bad("Couldn't write the restore file."))?;
        // A write that fails is the disk (full, or failing), not the backup.
        let mut out = WriteSide { inner: out, failed: None };
        let copied = if gzipped {
            std::io::copy(&mut GzDecoder::new(plain).take(UNPACKED_MAX + 1), &mut out)
        } else {
            std::io::copy(&mut plain.take(UNPACKED_MAX + 1), &mut out)
        };
        let wrote = match (copied, out.failed.take()) {
            (Ok(n), None) => n,
            (_, Some(e)) if disk_full(&e) => {
                let free = crate::health::disk_space(data).map_or(0, |(f, _)| f);
                return Err(ApiError::new(StatusCode::INSUFFICIENT_STORAGE, format!("The server's disk filled up while unpacking the backup ({} left); nothing was restored. Free some space and try again.", crate::health::human_bytes(free))));
            }
            (_, Some(_)) => return Err(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't write the restore file.")),
            (Err(_), None) => return Err(bad("That backup is damaged.")),
        };
        if wrote > UNPACKED_MAX {
            return Err(bad("That backup is far too big to be one."));
        }
        out.inner.flush().ok();
        drop(out);
        check_db(&part).map_err(|why| bad(&why))?;
        Connection::open(&part).and_then(|c| prepare_staged(&c, note)).map_err(|_| bad("Couldn't write the restore file."))?;
        std::fs::rename(&part, &target).map_err(|_| bad("Couldn't write the restore file."))
    })();
    if result.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    result
}

/// The file a restore unpacks to, remembering a write error of its own (a full
/// disk) apart from a read error of the backup's.
struct WriteSide {
    inner: std::fs::File,
    failed: Option<std::io::Error>,
}

impl Write for WriteSide {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        self.inner.write(buf).inspect_err(|e| {
            self.failed = Some(match e.raw_os_error() {
                Some(code) => std::io::Error::from_raw_os_error(code),
                None => std::io::Error::new(e.kind(), e.to_string()),
            });
        })
    }
    fn flush(&mut self) -> std::io::Result<()> {
        self.inner.flush()
    }
}

/// At start, before the database is opened: swaps in a staged restore. A
/// restore that doesn't check out is set aside and the current database is
/// used as it was.
pub fn apply_pending(data: &FsPath) {
    // Leftovers of uploads, stagings and fetches that were cut off.
    for e in std::fs::read_dir(data).into_iter().flatten().flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if name.starts_with("periscope.db.upload") || (name.starts_with("periscope.db.restore.") && name.ends_with(".part")) || is_pull_file(&name) {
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

/// What the server exits with to finish a restore: not 0, so a service
/// manager that restarts only on failure (systemd's `Restart=on-failure`)
/// brings it back too (75 is EX_TEMPFAIL, "try again").
pub const RESTART_CODE: i32 = 75;

/// The server leaves so its restart policy starts it again on the restored
/// database.
fn restart_soon() {
    tokio::spawn(async {
        tokio::time::sleep(Duration::from_millis(1500)).await;
        crate::log_line!("Restarting to finish restoring a backup.");
        std::process::exit(RESTART_CODE);
    });
}

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() { Ok(()) } else { Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that.")) }
}

fn entry_json(e: &Entry) -> Value {
    json!({ "name": e.name, "at": e.at, "size": e.size, "made": Made::of(&e.name).word() })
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
    let made = if who.is_some() { Made::Manual } else { Made::Scheduled };
    tokio::spawn(run_task(app.clone(), who, ip.clone(), made)).await.map_err(anyhow::Error::from)?
}

async fn run_task(app: Arc<App>, who: Option<(i64, String)>, ip: ClientIp, made: Made) -> anyhow::Result<String> {
    {
        let mut s = status().lock().unwrap();
        if s.running {
            anyhow::bail!("A backup is already running.");
        }
        s.running = true;
    }
    let _running = Running;
    let a = app.clone();
    let result = tokio::task::spawn_blocking(move || make(&a, now(), made)).await.map_err(anyhow::Error::from).and_then(|r| r);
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
        activity::record(&db, actor, "backup_made", None, json!({ "name": name, "scheduled": made == Made::Scheduled }), &ip);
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
    // Only scheduled ones count: a Back Up Now or a restore's copy isn't the
    // scheduled backup having been made.
    let newest = list(&folder(app)).into_iter().find(|e| !from_the_future(e, at) && Made::of(&e.name) == Made::Scheduled).map(|e| e.at);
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
    // Said once, so a mistyped TZ (which leaves it on UTC) shows in the log.
    let name = zone_name(&zone());
    match env("TZ") {
        Some(tz) if name == "UTC" && !tz.to_uppercase().contains("UTC") && !tz.to_uppercase().contains("GMT") => {
            crate::log_line!("backups: TZ={tz} isn't a time zone this server knows; scheduled backups use UTC")
        }
        _ => crate::log_line!("backups: scheduled times are in {name}"),
    }
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_secs(20)).await;
        loop {
            let s = schedule(&app.db.lock().unwrap());
            if let Some(slot) = last_slot(&s, now()) {
                let now_at = now();
                let newest = list(&folder(&app)).into_iter().find(|e| !from_the_future(e, now_at) && Made::of(&e.name) == Made::Scheduled).map(|e| e.at).unwrap_or(0);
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
        // The time's zone, and its offset from UTC now (seconds), so the
        // app and the web can say when that is for whoever's looking.
        "zone": zone_name(&zone()),
        "offset": jiff::Timestamp::now().to_zoned(zone()).offset().seconds(),
        "backups": kept.iter().map(entry_json).collect::<Vec<_>>(),
        "last_error": error,
        "running": running,
        "pull": pull_json(&app.db.lock().unwrap()),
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
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Time must look like 03:00."));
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
    activity::record(&db, Actor::User(&user), "backup_schedule", None, json!({ "schedule": current.schedule, "time": current.time, "zone": zone_name(&zone()), "retention": current.retention }), &ip);
    drop(db);
    // A lower number keeps fewer files from now on.
    keep_only(&folder(&app), current.retention);
    Ok(Json(json!({ "ok": true })))
}

pub async fn download(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(name): Path<String>) -> ApiResult<Response> {
    admin_only(&user)?;
    let name = clean(&name)?;
    let path = folder(&app).join(name);
    let file = tokio::fs::File::open(&path).await.map_err(|_| ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."))?;
    let size = file.metadata().await.map(|m| m.len()).unwrap_or(0);
    downloaded(&app, &user, &ip, name, size, false);
    let mut headers = HeaderMap::new();
    headers.insert(header::CONTENT_TYPE, HeaderValue::from_static("application/gzip"));
    headers.insert(header::CONTENT_LENGTH, HeaderValue::from(size));
    headers.insert(header::CONTENT_DISPOSITION, HeaderValue::from_str(&format!("attachment; filename=\"{name}\"")).unwrap());
    headers.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    Ok((headers, Body::from_stream(tokio_util_stream(file))).into_response())
}

// Copies elsewhere: one token, of which only a hash is kept, that fetches
// a fresh backup without signing in (GET /api/backups/pull with
// "Authorization: Bearer <token>"), for a cron job or another computer.
const TOKEN: &str = "backup_token";
const TOKEN_SINCE: &str = "backup_token_since";
const TOKEN_LAST: &str = "backup_token_last";

fn setting(db: &Connection, key: &str) -> Option<String> {
    db.query_row("SELECT value FROM settings WHERE key = ?1", params![key], |r| r.get(0)).optional().ok().flatten()
}

fn put_setting(db: &Connection, key: &str, value: &str) -> rusqlite::Result<usize> {
    db.execute("INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value", params![key, value])
}

/// The token's state for Settings: when it was made and last used, or null.
fn pull_json(db: &Connection) -> Value {
    if setting(db, TOKEN).is_none() {
        return Value::Null;
    }
    let num = |key| setting(db, key).and_then(|v| v.parse::<i64>().ok());
    json!({ "since": num(TOKEN_SINCE), "last": num(TOKEN_LAST) })
}

/// Makes the token (replacing any before it, which stops working), shown
/// this once.
pub async fn make_token(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let token = format!("pbk_{}", crate::auth::token(24));
    let db = app.db.lock().unwrap();
    let again = setting(&db, TOKEN).is_some();
    put_setting(&db, TOKEN, &crate::devices::secret_hash(&token))?;
    put_setting(&db, TOKEN_SINCE, &now().to_string())?;
    db.execute("DELETE FROM settings WHERE key = ?1", params![TOKEN_LAST])?;
    activity::record(&db, Actor::User(&user), "backup_token_made", None, json!({ "replaced": again }), &ip);
    Ok(Json(json!({ "token": token, "pull": pull_json(&db) })))
}

/// Turns copies elsewhere off: the token stops working.
pub async fn remove_token(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let db = app.db.lock().unwrap();
    db.execute("DELETE FROM settings WHERE key IN (?1, ?2, ?3)", params![TOKEN, TOKEN_SINCE, TOKEN_LAST])?;
    activity::record(&db, Actor::User(&user), "backup_token_off", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// One fetch at a time: each makes a copy of the whole database, kept on
/// disk until it's sent.
static PULLING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The fetch under way: held by the making (which a client leaving doesn't
/// stop) and then by the sending, so the next can't start until both end.
struct Pulling;

impl Drop for Pulling {
    fn drop(&mut self) {
        PULLING.store(false, std::sync::atomic::Ordering::SeqCst);
    }
}

/// The token in an Authorization header ("Bearer", in any case).
fn bearer(headers: &HeaderMap) -> Option<&str> {
    let (scheme, token) = headers.get(header::AUTHORIZATION)?.to_str().ok()?.trim().split_once(' ')?;
    scheme.eq_ignore_ascii_case("bearer").then(|| token.trim())
}

/// A fetch's or a locked download's own files in the data folder (the copy
/// and the parts it's made from), which one cut off may leave behind.
fn is_pull_file(name: &str) -> bool {
    name.starts_with('.') && (name.contains(".pull-") || name.contains(".lock-"))
}

/// A fresh backup for whoever has the token: made for this fetch alone (the
/// folder and its retention are left as they are), sent, and removed.
pub async fn pull(State(app): State<Arc<App>>, ip: ClientIp, headers: HeaderMap) -> ApiResult<Response> {
    app.limits.check(&ip, crate::guard::Guess::BackupToken)?;
    // Locked with this passphrase on the way, if one is sent.
    let passphrase = passphrase_of(&headers)?;
    let right = {
        let db = app.db.lock().unwrap();
        matches!((bearer(&headers), setting(&db, TOKEN)), (Some(g), Some(saved)) if crate::devices::secret_hash(g) == saved)
    };
    if !right {
        app.limits.failed(&ip, crate::guard::Guess::BackupToken);
        return Err(ApiError::new(StatusCode::UNAUTHORIZED, "That token isn't right, or copies elsewhere were turned off."));
    }
    if PULLING.swap(true, std::sync::atomic::Ordering::SeqCst) {
        return Err(ApiError::new(StatusCode::TOO_MANY_REQUESTS, "A backup is being fetched already; try again in a minute."));
    }
    let held = Arc::new(Pulling);
    let at = now();
    let name = name_for(at);
    let dir = app.data_dir.clone();
    let hidden = format!(".pull-{}.db.gz", crate::auth::token(6));
    // Any a fetch cut off before left behind (none is under way: this one
    // holds the turn). A locked download's are its own, cleared at start.
    for e in std::fs::read_dir(&dir).into_iter().flatten().flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if is_pull_file(&name) && name.contains(".pull-") {
            let _ = std::fs::remove_file(e.path());
        }
    }
    let locked = passphrase.is_some();
    let made = {
        let (app, dir, hidden, held) = (app.clone(), dir.clone(), hidden.clone(), held.clone());
        tokio::task::spawn_blocking(move || {
            let r = write_backup(&app, &dir, &hidden).and_then(|()| match &passphrase {
                Some(p) => {
                    let (plain, out) = (dir.join(&hidden), dir.join(format!("{hidden}.age")));
                    let r = lock_file(&plain, &out, p);
                    let _ = std::fs::remove_file(&plain);
                    r
                }
                None => Ok(()),
            });
            drop(held);
            r
        })
        .await
    };
    let (path, name) = if locked { (dir.join(format!("{hidden}.age")), format!("{name}.age")) } else { (dir.join(&hidden), name) };
    if let Err(e) = made.map_err(anyhow::Error::from).and_then(|r| r) {
        let _ = std::fs::remove_file(&path);
        return Err(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, format!("Couldn't make the backup: {e:#}")));
    }
    let file = tokio::fs::File::open(&path).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't read the backup."))?;
    let size = file.metadata().await.map(|m| m.len()).unwrap_or(0);
    // Gone from the folder at once where the system allows it (the open file
    // is still read to the end); elsewhere, the next fetch clears it.
    let _ = std::fs::remove_file(&path);
    // Used, and in Activity, once all of it has gone out.
    let sent = move || {
        let db = app.db.lock().unwrap();
        let _ = put_setting(&db, TOKEN_LAST, &at.to_string());
        activity::record(&db, Actor::Nobody, "backup_pulled", None, json!({ "size": size, "locked": locked }), &ip);
    };
    let mut out = HeaderMap::new();
    out.insert(header::CONTENT_TYPE, HeaderValue::from_static(if locked { "application/octet-stream" } else { "application/gzip" }));
    out.insert(header::CONTENT_LENGTH, HeaderValue::from(size));
    out.insert(header::CONTENT_DISPOSITION, HeaderValue::from_str(&format!("attachment; filename=\"{name}\"")).unwrap());
    out.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    Ok((out, Body::from_stream(stream_then(file, size, held, sent))).into_response())
}

/// A file of [size] bytes as a body stream, as [tokio_util_stream], holding
/// [keep] until it ends and calling [done] as its last byte is handed over
/// (the server stops asking for more once Content-Length is reached, so the
/// end of the file is never asked for).
fn stream_then<K: Send + Sync + 'static>(
    file: tokio::fs::File,
    size: u64,
    keep: Arc<K>,
    done: impl FnOnce() + Send + 'static,
) -> impl futures_util::Stream<Item = std::io::Result<Vec<u8>>> {
    use tokio::io::AsyncReadExt;
    futures_util::stream::unfold((file, size, keep, Some(done)), |(mut f, left, keep, mut done)| async move {
        let mut buf = vec![0u8; 65_536];
        match f.read(&mut buf).await {
            Ok(0) => None,
            Ok(n) => {
                buf.truncate(n);
                let left = left.saturating_sub(n as u64);
                if left == 0 {
                    if let Some(done) = done.take() {
                        done();
                    }
                }
                Some((Ok(buf), (f, left, keep, done)))
            }
            Err(e) => Some((Err(e), (f, left, keep, None))),
        }
    })
}

#[derive(Deserialize)]
pub struct Lock {
    passphrase: String,
}

/// A backup leaving the server is the whole database leaving it (every
/// password hash, two-step secret and device secret): who took which, in
/// Activity, as a fetch with the token is.
fn downloaded(app: &App, user: &User, ip: &ClientIp, name: &str, size: u64, locked: bool) {
    activity::record(&app.db.lock().unwrap(), Actor::User(user), "backup_downloaded", None, json!({ "name": name, "size": size, "locked": locked }), ip);
}

/// A kept backup locked with a passphrase on the way (age, scrypt): safe to
/// keep anywhere, and opened by Restore from File (or `age -d`) with it.
pub async fn download_locked(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(name): Path<String>, Json(l): Json<Lock>) -> ApiResult<Response> {
    admin_only(&user)?;
    let name = clean(&name)?.to_owned();
    if l.passphrase.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Enter a passphrase."));
    }
    // The file holds every password hash and two-step secret: a short
    // passphrase doesn't keep it safe, however hard each guess is made.
    if l.passphrase.chars().count() < MIN_LOCK_CHARS {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, format!("Use at least {MIN_LOCK_CHARS} characters for a backup's passphrase.")));
    }
    let source = folder(&app).join(&name);
    if !source.exists() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."));
    }
    let path = app.data_dir.join(format!(".lock-{}.age", crate::auth::token(6)));
    let locked = {
        let path = path.clone();
        tokio::task::spawn_blocking(move || lock_file(&source, &path, &l.passphrase)).await
    };
    if let Err(e) = locked.map_err(anyhow::Error::from).and_then(|r| r) {
        let _ = std::fs::remove_file(&path);
        return Err(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, format!("Couldn't lock the backup: {e:#}")));
    }
    let file = tokio::fs::File::open(&path).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't read the backup."))?;
    let size = file.metadata().await.map(|m| m.len()).unwrap_or(0);
    // As a fetch's: gone from the folder at once where the system allows it.
    let _ = std::fs::remove_file(&path);
    downloaded(&app, &user, &ip, &name, size, true);
    let mut headers = HeaderMap::new();
    headers.insert(header::CONTENT_TYPE, HeaderValue::from_static("application/octet-stream"));
    headers.insert(header::CONTENT_LENGTH, HeaderValue::from(size));
    headers.insert(header::CONTENT_DISPOSITION, HeaderValue::from_str(&format!("attachment; filename=\"{name}.age\"")).unwrap());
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
struct Restoring {
    source: PathBuf,
    /// The uploaded file, removed once it's staged (a kept backup stays).
    remove_source: bool,
    label: String,
    passphrase: Option<String>,
}

async fn restore_task(app: Arc<App>, who: (i64, String), ip: ClientIp, r: Restoring, _held: Staging) -> ApiResult<()> {
    let Restoring { source, remove_source, label, passphrase } = r;
    let data = app.data_dir.clone();
    let note = json!({ "actor_id": who.0, "actor_name": who.1, "name": label, "ip": ip.0, "at": now() });
    let backups = folder(&app);
    // Look it over before the server is backed up and restarts.
    let staged = {
        let (data, source) = (data.clone(), source.clone());
        tokio::task::spawn_blocking(move || {
            let size = std::fs::metadata(&source).map(|m| m.len()).unwrap_or(0);
            // An upload already takes its room; a kept backup is beside it.
            let r = check_room(&data, &backups, size, 0).and_then(|()| stage(&data, &source, passphrase.as_deref(), &note));
            if remove_source {
                let _ = std::fs::remove_file(&source);
            }
            r
        })
        .await
        .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't prepare the restore."))?
    };
    staged?;
    // The server as it is now, kept (a failed backup stops the restore).
    if let Err(e) = run_task(app.clone(), Some(who.clone()), ip.clone(), Made::BeforeRestore).await {
        let _ = std::fs::remove_file(restore_path(&data));
        return Err(ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, format!("Couldn't back up the server first, so nothing was restored: {e:#}")));
    }
    // Its Activity line is in the restored database (written there as it
    // starts, from the staged note): one here would be swapped away.
    restart_soon();
    Ok(())
}

async fn finish(task: tokio::task::JoinHandle<ApiResult<()>>) -> ApiResult<Json<Value>> {
    task.await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "The restore stopped."))??;
    Ok(Json(json!({ "ok": true, "restarting": true })))
}

/// Restores a kept backup: backs the server up as it is, stages the choice,
/// and restarts. Everyone is signed out (the staged file's sign-ins, reset
/// links and join links are cleared), and computers reconnect on their own.
pub async fn restore(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(name): Path<String>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let name = clean(&name)?.to_owned();
    let source = folder(&app).join(&name);
    if !source.exists() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That backup is gone."));
    }
    let held = Staging::take()?;
    let r = Restoring { source, remove_source: false, label: name, passphrase: None };
    finish(tokio::spawn(restore_task(app, (user.id, user.name.clone()), ip, r, held))).await
}

/// Restores from a file the admin brings (a backup downloaded earlier).
pub async fn upload_restore(State(app): State<Arc<App>>, user: User, ip: ClientIp, headers: HeaderMap, body: Body) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let passphrase = passphrase_of(&headers)?;
    let held = Staging::take()?;
    room_for_upload(&app, &headers)?;
    let upload = receive(&app, body).await?;
    let r = Restoring { source: upload, remove_source: true, label: "an uploaded file".to_owned(), passphrase };
    finish(tokio::spawn(restore_task(app, (user.id, user.name.clone()), ip, r, held))).await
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
    let passphrase = passphrase_of(&headers)?;
    let held = Staging::take()?;
    room_for_upload(&app, &headers)?;
    let upload = receive(&app, body).await?;
    let note = json!({ "name": "an uploaded file", "setup": true, "ip": ip.0, "at": now() });
    let backups = folder(&app);
    // Nothing to back up on a server with no one on it: staged, then restarted.
    let task = tokio::spawn(async move {
        let _held = held;
        let data = app.data_dir.clone();
        let staged = {
            let upload = upload.clone();
            tokio::task::spawn_blocking(move || {
                let size = std::fs::metadata(&upload).map(|m| m.len()).unwrap_or(0);
                let r = check_room(&data, &backups, size, 0).and_then(|()| stage(&data, &upload, passphrase.as_deref(), &note));
                let _ = std::fs::remove_file(&upload);
                r
            })
            .await
            .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't prepare the restore."))?
        };
        staged?;
        restart_soon();
        Ok(())
    });
    finish(task).await
}

/// Before an upload is taken: room for it and what it unpacks to, when its
/// size is said (Content-Length).
fn room_for_upload(app: &App, headers: &HeaderMap) -> ApiResult<()> {
    let size = headers.get(header::CONTENT_LENGTH).and_then(|v| v.to_str().ok()).and_then(|v| v.parse::<u64>().ok());
    match size {
        Some(n) => check_room(&app.data_dir, &folder(app), n, n),
        None => Ok(()),
    }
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
        if let Err(e) = file.write_all(&chunk).await {
            fail = Some(if disk_full(&e) {
                no_room(total, crate::health::disk_space(&data).map_or(0, |(f, _)| f))
            } else {
                ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't write the file.")
            });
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

    /// Every line of .env.example, uncommented as it stands, is a value
    /// the server takes: a note on the line (`daily   (off, daily, ...)`)
    /// became part of the value, so backups were off and ntfy alerts went
    /// as raw JSON, with nothing said.
    #[test]
    fn env_example_lines_work_uncommented() {
        let example = include_str!("../.env.example");
        let mut seen = 0;
        for line in example.lines() {
            let line = line.trim_start_matches('#');
            let Some((name, value)) = line.split_once('=') else { continue };
            if !name.starts_with("PERISCOPE_") {
                continue;
            }
            seen += 1;
            assert!(!value.contains("  ") && !value.contains(" ("), "{name}: a note after the value would become part of it: {value:?}");
            match name {
                "PERISCOPE_BACKUP_SCHEDULE" => assert!(SCHEDULES.contains(&value), "{value:?}"),
                "PERISCOPE_BACKUP_TIME" => assert!(valid_time(value), "{value:?}"),
                "PERISCOPE_ALERT_FORMAT" => assert!(crate::alerts::FORMATS.contains(&value), "{value:?}"),
                _ => {}
            }
        }
        assert!(seen > 20, "read {seen} settings");
    }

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

    const UTC: jiff::tz::TimeZone = jiff::tz::TimeZone::UTC;

    #[test]
    fn the_schedule_keeps_the_servers_own_time() {
        let chicago = jiff::tz::TimeZone::get("America/Chicago").unwrap();
        // 03:00 in Chicago in October (CDT, UTC-5) is 08:00 UTC; in
        // December (CST, UTC-6), 09:00.
        assert_eq!(last_slot_in(&sched("daily", "03:00"), at(2026, 10, 2, 12, 0), &chicago), Some(at(2026, 10, 2, 8, 0)));
        assert_eq!(next_slot_in(&sched("daily", "03:00"), at(2026, 12, 2, 12, 0), &chicago), Some(at(2026, 12, 3, 9, 0)));
        // Before 03:00 there (07:00 UTC is 02:00 CDT): yesterday's.
        assert_eq!(last_slot_in(&sched("daily", "03:00"), at(2026, 10, 2, 7, 0), &chicago), Some(at(2026, 10, 1, 8, 0)));
        // The clocks go forward at 02:00 on 2026-03-08: 02:30 doesn't exist
        // there, so it's the moment after the gap (03:30 CDT, 08:30 UTC).
        assert_eq!(next_slot_in(&sched("daily", "02:30"), at(2026, 3, 7, 12, 0), &chicago), Some(at(2026, 3, 8, 8, 30)));
        // Weekly is Sunday there: 22:00 on Sunday in Chicago is Monday in
        // UTC, and late Saturday there (Sunday in UTC) is still last week's.
        assert_eq!(last_slot_in(&sched("weekly", "22:00"), at(2026, 10, 5, 4, 0), &chicago), Some(at(2026, 10, 5, 3, 0)));
        assert_eq!(last_slot_in(&sched("weekly", "22:00"), at(2026, 10, 4, 4, 0), &chicago), Some(at(2026, 9, 28, 3, 0)));
        assert_eq!(zone_name(&chicago), "America/Chicago");
        assert_eq!(zone_name(&UTC), "UTC");
    }

    #[test]
    fn the_latest_slot_follows_the_schedule() {
        let now = at(2026, 10, 2, 12, 0); // a Friday
        assert_eq!(last_slot_in(&sched("daily", "03:00"), now, &UTC), Some(at(2026, 10, 2, 3, 0)));
        assert_eq!(last_slot_in(&sched("daily", "18:30"), now, &UTC), Some(at(2026, 10, 1, 18, 30)));
        assert_eq!(last_slot_in(&sched("weekly", "03:00"), now, &UTC), Some(at(2026, 9, 27, 3, 0)));
        assert_eq!(last_slot_in(&sched("monthly", "03:00"), now, &UTC), Some(at(2026, 10, 1, 3, 0)));
        assert_eq!(last_slot_in(&sched("monthly", "03:00"), at(2026, 10, 1, 1, 0), &UTC), Some(at(2026, 9, 1, 3, 0)));
        assert_eq!(last_slot_in(&sched("monthly", "03:00"), at(2026, 1, 1, 1, 0), &UTC), Some(at(2025, 12, 1, 3, 0)));
        assert_eq!(last_slot_in(&sched("weekly", "03:00"), at(2026, 10, 4, 2, 0), &UTC), Some(at(2026, 9, 27, 3, 0)));
        assert_eq!(last_slot_in(&sched("off", "03:00"), now, &UTC), None);
        assert_eq!(next_slot_in(&sched("daily", "03:00"), now, &UTC), Some(at(2026, 10, 3, 3, 0)));
        assert_eq!(next_slot_in(&sched("weekly", "03:00"), now, &UTC), Some(at(2026, 10, 4, 3, 0)));
        assert_eq!(next_slot_in(&sched("monthly", "03:00"), now, &UTC), Some(at(2026, 11, 1, 3, 0)));
        assert_eq!(next_slot_in(&sched("monthly", "03:00"), at(2026, 12, 20, 0, 0), &UTC), Some(at(2027, 1, 1, 3, 0)));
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

    /// Back Up Now and a restore's safety copy never push scheduled backups
    /// out of the number kept: each kind keeps its own.
    #[test]
    fn manual_and_safety_backups_are_kept_apart_from_scheduled_ones() {
        let dir = scratch("kinds");
        for day in 1..=7 {
            std::fs::write(dir.join(name_for(at(2026, 9, day, 3, 0))), b"x").unwrap();
        }
        for minute in 0..8 {
            std::fs::write(dir.join(name_made(at(2026, 9, 8, 12, minute), Made::Manual)), b"x").unwrap();
        }
        std::fs::write(dir.join(name_made(at(2026, 9, 8, 13, 0), Made::BeforeRestore)), b"x").unwrap();
        keep_only(&dir, 7);
        let kept = list(&dir);
        let count = |m: Made| kept.iter().filter(|e| Made::of(&e.name) == m).count();
        assert_eq!((count(Made::Scheduled), count(Made::Manual), count(Made::BeforeRestore)), (7, OTHERS_KEPT, 1));
        assert_eq!(parse_name(&name_made(at(2026, 9, 8, 13, 0), Made::BeforeRestore)), Some(at(2026, 9, 8, 13, 0)));
        assert_eq!(entry_json(&kept[0])["made"], "before_restore");
        let _ = std::fs::remove_dir_all(&dir);
    }

    fn database(dir: &FsPath, who: &str) -> PathBuf {
        let conn = crate::db::open(&dir.join(who)).unwrap();
        conn.execute("INSERT INTO settings (key, value) VALUES ('name', ?1)", params![who]).unwrap();
        drop(conn);
        dir.join(who).join("periscope.db")
    }

    /// One of each link that lets someone in or adds a computer, and what
    /// a backup must still hold beside them.
    const LINKS: &str = "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'admin', 0);
         INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'Desk', 1, '', 'ask', 'f7', 'hash-of-its-secret', 0, 0);
         INSERT INTO sessions (token, user_id, expires) VALUES ('hash-of-a-sign-in', 1, 9999999999);
         INSERT INTO invites (token, kind, role, user_id, created_by, created, expires) VALUES ('tok-reset-1', 'reset', NULL, 1, 1, 0, 9999999999), ('tok-invite-1', 'invite', 'member', NULL, 1, 0, 9999999999);
         INSERT INTO invites (token, kind, role, user_id, created_by, created, expires, used) VALUES ('tok-invite-used', 'invite', 'member', NULL, 1, 0, 9999999999, 5);
         INSERT INTO join_links (token, owner_id, grp, access, expires) VALUES ('TOKJN-11111', 1, '', 'ask', 9999999999);
         INSERT INTO deploy_keys (token, name, owner_id, grp, access, created) VALUES ('TOKDK-11111-22222-33333', 'Fleet', 1, '', 'ask', 0);
         INSERT INTO share_links (token, device_id, created_by, created, expires) VALUES ('tok-share-1', 7, 1, 0, 9999999999);
         INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('tok-helper-1', 7, 1, 0, 9999999999);";
    const LINK_TOKENS: [&str; 7] = ["tok-reset-1", "tok-invite-1", "tok-invite-used", "TOKJN-11111", "TOKDK-11111-22222-33333", "tok-share-1", "tok-helper-1"];

    /// A backup is a file that travels (downloaded, fetched to another
    /// computer): no invite, reset link, join link, deploy key, share link
    /// or helper invite is in it, as a row or as bytes left in the file,
    /// and the live database keeps every one.
    #[test]
    fn a_backup_holds_no_link_that_lets_anyone_in() {
        let dir = scratch("no-links");
        let app = crate::test_app(&dir.join("data"));
        app.db.lock().unwrap().execute_batch(LINKS).unwrap();
        let out = dir.join("backups");
        std::fs::create_dir_all(&out).unwrap();
        write_backup(&app, &out, "periscope-20261002-030000.db.gz").unwrap();
        let mut raw = Vec::new();
        flate2::read::GzDecoder::new(std::fs::File::open(out.join("periscope-20261002-030000.db.gz")).unwrap()).read_to_end(&mut raw).unwrap();
        for token in LINK_TOKENS {
            assert!(!raw.windows(token.len()).any(|w| w == token.as_bytes()), "{token} is in the backup");
        }
        let plain = dir.join("plain.db");
        std::fs::write(&plain, &raw).unwrap();
        check_db(&plain).unwrap();
        let conn = Connection::open(&plain).unwrap();
        let count = |conn: &Connection, table: &str| -> i64 { conn.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get(0)).unwrap() };
        for table in LINK_TABLES {
            assert_eq!(count(&conn, table), 0, "{table}");
        }
        // The rest is all there: people, computers and their secrets' hashes.
        assert_eq!(count(&conn, "users"), 1);
        assert_eq!(conn.query_row("SELECT secret FROM devices WHERE id = 7", [], |r| r.get::<_, String>(0)).unwrap(), "hash-of-its-secret");
        // Nothing beside the backup, and the server's own links untouched.
        let left: Vec<String> = std::fs::read_dir(&out).unwrap().flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        assert_eq!(left, ["periscope-20261002-030000.db.gz"]);
        let live = app.db.lock().unwrap();
        assert_eq!(count(&live, "invites"), 3);
        for table in &LINK_TABLES[1..] {
            assert_eq!(count(&live, table), 1, "{table}");
        }
        drop(live);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A backup from before that (or a database copied by hand) still has
    /// them: restored, none works again.
    #[test]
    fn a_restore_brings_no_link_back() {
        let dir = scratch("restore-no-links");
        let backup = database(&dir, "from-backup");
        Connection::open(&backup).unwrap().execute_batch(LINKS).unwrap();
        let live = database(&dir, "live");
        let data = live.parent().unwrap().to_path_buf();
        stage(&data, &backup, None, &json!({})).unwrap();
        apply_pending(&data);
        let conn = crate::db::open(&data).unwrap();
        for table in LINK_TABLES {
            assert_eq!(conn.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get::<_, i64>(0)).unwrap(), 0, "{table}");
        }
        assert_eq!(conn.query_row("SELECT COUNT(*) FROM devices", [], |r| r.get::<_, i64>(0)).unwrap(), 1);
        drop(conn);
        let raw = std::fs::read(data.join("periscope.db")).unwrap();
        for token in LINK_TOKENS {
            assert!(!raw.windows(token.len()).any(|w| w == token.as_bytes()), "{token} is in the restored database");
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_staged_restore_replaces_the_database_at_start() {
        let dir = scratch("swap");
        let backup = database(&dir, "from-backup");
        // A token for copies elsewhere, kept in that backup (since turned off).
        Connection::open(&backup).unwrap().execute("INSERT INTO settings (key, value) VALUES ('backup_token', 'old-hash')", []).unwrap();
        let live = database(&dir, "live");
        let data = live.parent().unwrap().to_path_buf();
        // A stale journal beside the live database, which must not follow it.
        std::fs::write(data.join("periscope.db-wal"), b"stale").unwrap();
        // Gzipped, as a backup is.
        let gz = dir.join(name_for(at(2026, 10, 2, 3, 0)));
        let mut enc = GzEncoder::new(std::fs::File::create(&gz).unwrap(), Compression::new(1));
        enc.write_all(&std::fs::read(&backup).unwrap()).unwrap();
        enc.finish().unwrap();
        stage(&data, &gz, None, &json!({})).unwrap();
        assert!(restore_path(&data).exists());
        apply_pending(&data);
        assert!(!restore_path(&data).exists());
        assert!(!data.join("periscope.db-wal").exists());
        let conn = Connection::open(data.join("periscope.db")).unwrap();
        let name: String = conn.query_row("SELECT value FROM settings WHERE key = 'name'", [], |r| r.get(0)).unwrap();
        assert_eq!(name, "from-backup");
        // ...comes back off.
        let token: i64 = conn.query_row("SELECT COUNT(*) FROM settings WHERE key = 'backup_token'", [], |r| r.get(0)).unwrap();
        assert_eq!(token, 0);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// What the backup's time held that has ended since must not work again:
    /// sign-ins (a Sign Out Everywhere after a lost laptop), password reset
    /// links, invites and join links. The data gets a new epoch, so the apps know it was
    /// restored, and the restore is in the restored server's Activity.
    #[test]
    fn a_restore_signs_everyone_out_ends_old_links_and_is_in_its_activity() {
        let dir = scratch("restore-clean");
        let backup = database(&dir, "from-backup");
        {
            let c = Connection::open(&backup).unwrap();
            c.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0);
                 INSERT INTO sessions (token, user_id, expires) VALUES ('hash-of-an-ended-sign-in', 1, 9999999999);
                 INSERT INTO invites (token, kind, role, user_id, created_by, created, expires) VALUES ('reset-1', 'reset', NULL, 1, 1, 0, 9999999999), ('invite-1', 'invite', 'member', NULL, 1, 0, 9999999999);
                 INSERT INTO join_links (token, owner_id, grp, access, expires) VALUES ('join-1', 1, '', 'ask', 9999999999);
                 INSERT INTO settings (key, value) VALUES ('data_epoch', 'old-epoch'), ('alerts_state', '{\"alerted\":[7]}');",
            )
            .unwrap();
        }
        let live = database(&dir, "live");
        let data = live.parent().unwrap().to_path_buf();
        let note = json!({ "actor_id": 7, "actor_name": "Robin", "name": "periscope-20261002-030000.db.gz", "ip": "192.0.2.9" });
        stage(&data, &backup, None, &note).unwrap();
        apply_pending(&data);
        let conn = crate::db::open(&data).unwrap();
        let count = |sql: &str| -> i64 { conn.query_row(sql, [], |r| r.get(0)).unwrap() };
        assert_eq!(count("SELECT COUNT(*) FROM sessions"), 0);
        assert_eq!(count("SELECT COUNT(*) FROM invites WHERE kind = 'reset'"), 0);
        assert_eq!(count("SELECT COUNT(*) FROM invites WHERE kind = 'invite'"), 0);
        assert_eq!(count("SELECT COUNT(*) FROM join_links"), 0);
        // The old server's alert state goes; the restored one is marked so.
        assert_eq!(count("SELECT COUNT(*) FROM settings WHERE key = 'alerts_state'"), 0);
        assert_eq!(count("SELECT COUNT(*) FROM settings WHERE key = 'data_restored'"), 1);
        let epoch = crate::sync::epoch(&conn).unwrap();
        assert!(epoch != "old-epoch" && !epoch.is_empty());
        note_restored(&conn);
        let (actor, name, detail, ip): (String, i64, String, String) =
            conn.query_row("SELECT actor_name, actor_id, detail, ip FROM events WHERE kind = 'backup_restored'", [], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))).unwrap();
        assert_eq!((actor.as_str(), name, ip.as_str()), ("Robin", 7, "192.0.2.9"));
        assert!(detail.contains("periscope-20261002-030000.db.gz"), "{detail}");
        // Once: the note is gone.
        note_restored(&conn);
        assert_eq!(count("SELECT COUNT(*) FROM events WHERE kind = 'backup_restored'"), 1);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_restore_needs_room_and_a_full_disk_is_said_as_one() {
        // About four times the upload and two of the database, with a margin.
        assert_eq!(room_needed(100 << 20, 50 << 20), ((400 << 20) + (64 << 20), (100 << 20) + (64 << 20)));
        let e = no_room(5 << 30, 1 << 30);
        assert_eq!(e.0, StatusCode::INSUFFICIENT_STORAGE);
        assert!(e.1.contains("Not enough room") && e.1.contains("5.0 GB") && e.1.contains("1.0 GB"), "{}", e.1);
        assert!(disk_full(&std::io::Error::from_raw_os_error(28)));
        assert!(!disk_full(&std::io::Error::from_raw_os_error(13)));
        // A disk that has room passes.
        let dir = scratch("room");
        assert!(check_room(&dir, &dir.join("backups"), 1024, 0).is_ok());
        // The journal counts: a database whose -wal is bigger than any disk
        // has no room for its safety backup.
        std::fs::write(dir.join("periscope.db"), b"x").unwrap();
        let wal = std::fs::File::create(dir.join("periscope.db-wal")).unwrap();
        wal.set_len(1 << 60).unwrap_or(());
        if std::fs::metadata(dir.join("periscope.db-wal")).map(|m| m.len()).unwrap_or(0) == 1 << 60 {
            let e = check_room(&dir, &dir, 1024, 0).unwrap_err();
            assert_eq!(e.0, StatusCode::INSUFFICIENT_STORAGE);
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_restore_exits_so_any_restart_policy_brings_it_back() {
        assert_ne!(RESTART_CODE, 0);
    }

    #[test]
    fn a_locked_backup_opens_only_with_its_passphrase() {
        let dir = scratch("locked");
        let backup = database(&dir, "from-locked");
        let gz = dir.join(name_for(at(2026, 10, 2, 3, 0)));
        let mut enc = GzEncoder::new(std::fs::File::create(&gz).unwrap(), Compression::new(1));
        enc.write_all(&std::fs::read(&backup).unwrap()).unwrap();
        enc.finish().unwrap();
        let locked = dir.join("locked.db.gz.age");
        lock_file(&gz, &locked, "correct horse ünïcödé").unwrap();
        assert!(std::fs::read(&locked).unwrap().starts_with(AGE_MAGIC));
        let data = dir.join("data");
        std::fs::create_dir_all(&data).unwrap();
        // None given: asked for, so the app and the web know to ask.
        let e = stage(&data, &locked, None, &json!({})).unwrap_err();
        assert_eq!((e.0, e.1.as_str()), (StatusCode::PRECONDITION_REQUIRED, "That backup is locked with a passphrase."));
        let e = stage(&data, &locked, Some("wrong"), &json!({})).unwrap_err();
        assert_eq!((e.0, e.1.as_str()), (StatusCode::PRECONDITION_REQUIRED, "That passphrase doesn't open this backup."));
        assert!(!restore_path(&data).exists());
        stage(&data, &locked, Some("correct horse ünïcödé"), &json!({})).unwrap();
        let conn = Connection::open(restore_path(&data)).unwrap();
        let name: String = conn.query_row("SELECT value FROM settings WHERE key = 'name'", [], |r| r.get(0)).unwrap();
        assert_eq!(name, "from-locked");
        drop(conn);
        // The same, armored as text (age -a): opened the same way.
        let mut recipient = age::scrypt::Recipient::new(age::secrecy::SecretString::from("armored".to_owned()));
        recipient.set_work_factor(LOCK_WORK);
        let encryptor = age::Encryptor::with_recipients(std::iter::once(&recipient as &dyn age::Recipient)).unwrap();
        let text = dir.join("armored.age");
        let armor = age::armor::ArmoredWriter::wrap_output(std::fs::File::create(&text).unwrap(), age::armor::Format::AsciiArmor).unwrap();
        let mut w = encryptor.wrap_output(armor).unwrap();
        std::io::copy(&mut std::fs::File::open(&gz).unwrap(), &mut w).unwrap();
        w.finish().unwrap().finish().unwrap();
        assert!(std::fs::read(&text).unwrap().starts_with(AGE_ARMORED));
        assert_eq!(stage(&data, &text, None, &json!({})).unwrap_err().0, StatusCode::PRECONDITION_REQUIRED);
        stage(&data, &text, Some("armored"), &json!({})).unwrap();
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_passphrase_arrives_as_base64() {
        use base64::Engine as _;
        let mut h = HeaderMap::new();
        assert_eq!(passphrase_of(&h).unwrap(), None);
        let sent = base64::engine::general_purpose::STANDARD.encode("ünïcödé phrase".as_bytes());
        h.insert("x-backup-passphrase", HeaderValue::from_str(&sent).unwrap());
        assert_eq!(passphrase_of(&h).unwrap().as_deref(), Some("ünïcödé phrase"));
        h.insert("x-backup-passphrase", HeaderValue::from_static("not base64!"));
        assert_eq!(passphrase_of(&h).unwrap_err().0, StatusCode::BAD_REQUEST);
    }

    #[test]
    fn a_fetch_takes_its_token_and_leaves_nothing_behind() {
        let with = |v: &str| {
            let mut h = HeaderMap::new();
            h.insert(header::AUTHORIZATION, HeaderValue::from_str(v).unwrap());
            h
        };
        assert_eq!(bearer(&with("Bearer pbk_1")), Some("pbk_1"));
        assert_eq!(bearer(&with("bearer  pbk_1 ")), Some("pbk_1"));
        assert_eq!(bearer(&with("Basic pbk_1")), None);
        assert_eq!(bearer(&HeaderMap::new()), None);
        // The fetch's files, and the parts they're made from, are swept;
        // the database and kept backups never are.
        for name in [".pull-ab12cd.db.gz", "..pull-ab12cd.db.gz.db.part", "..pull-ab12cd.db.gz.part", ".pull-ab12cd.db.gz.age", ".lock-ab12cd.age"] {
            assert!(is_pull_file(name), "{name}");
        }
        for name in ["periscope.db", "periscope-20261002-030000.db.gz", "pull-notes.txt"] {
            assert!(!is_pull_file(name), "{name}");
        }
    }

    #[test]
    fn a_zone_is_named_plainly() {
        for utc in ["UTC", "Etc/UTC"] {
            assert_eq!(zone_name(&jiff::tz::TimeZone::get(utc).unwrap()), "UTC", "{utc}");
        }
        // Old names, where the system still has them (Ubuntu 24.04 moved
        // them to tzdata-legacy).
        for utc in ["Etc/Universal", "Zulu"] {
            if let Ok(zone) = jiff::tz::TimeZone::get(utc) {
                assert_eq!(zone_name(&zone), "UTC", "{utc}");
            }
        }
        assert_eq!(zone_name(&jiff::tz::TimeZone::fixed(jiff::tz::offset(2))), "UTC+02:00");
        assert_eq!(zone_name(&jiff::tz::TimeZone::fixed(jiff::tz::Offset::from_seconds(-(5 * 3600 + 1800)).unwrap())), "UTC-05:30");
    }

    #[test]
    fn what_isnt_a_backup_is_refused() {
        let dir = scratch("refuse");
        let junk = dir.join("junk");
        std::fs::write(&junk, b"definitely not a database, just some text that is long enough").unwrap();
        assert!(stage(&dir, &junk, None, &json!({})).is_err());
        assert!(!restore_path(&dir).exists());
        // A real SQLite file that isn't ours.
        let other = dir.join("other.db");
        Connection::open(&other).unwrap().execute_batch("CREATE TABLE t (a); PRAGMA user_version = 3;").unwrap();
        assert_eq!(stage(&dir, &other, None, &json!({})).unwrap_err().1, "That isn't a Periscope backup.");
        // One from a newer server.
        let newer = database(&dir, "newer");
        Connection::open(&newer).unwrap().pragma_update(None, "user_version", crate::db::steps() as i64 + 1).unwrap();
        assert!(stage(&dir, &newer, None, &json!({})).unwrap_err().1.contains("newer"));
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

    #[tokio::test]
    async fn a_backup_downloaded_is_in_activity_and_only_an_admin_may() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-backup-download-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0);",
        ).unwrap();
        std::fs::create_dir_all(folder(&app)).unwrap();
        let name = "periscope-20261201-030000.db.gz";
        std::fs::write(folder(&app).join(name), b"backup bytes").unwrap();
        let who = |id: i64, role: &str| User { id, name: if id == 1 { "Alex".into() } else { "Sam".into() }, username: String::new(), role: role.into(), two_step: false };
        let ip = ClientIp(Some("192.0.2.5".into()));
        let events = |app: &App| -> Vec<(String, Value)> {
            app.db.lock().unwrap().prepare("SELECT kind, detail FROM events WHERE kind = 'backup_downloaded' ORDER BY id").unwrap()
                .query_map([], |r| Ok((r.get::<_, String>(0)?, serde_json::from_str(&r.get::<_, String>(1)?).unwrap()))).unwrap()
                .collect::<Result<_, _>>().unwrap()
        };
        assert!(download(State(app.clone()), who(2, "member"), ip.clone(), Path(name.into())).await.is_err());
        assert!(events(&app).is_empty(), "a refused one isn't recorded");
        download(State(app.clone()), who(1, "admin"), ip.clone(), Path(name.into())).await.unwrap();
        // A short passphrase is refused, before anything is recorded.
        let short = download_locked(State(app.clone()), who(1, "admin"), ip.clone(), Path(name.into()), Json(Lock { passphrase: "a".into() })).await.unwrap_err();
        assert!(short.1.contains("at least 12"), "{}", short.1);
        download_locked(State(app.clone()), who(1, "admin"), ip.clone(), Path(name.into()), Json(Lock { passphrase: "correct horse battery".into() })).await.unwrap();
        let got = events(&app);
        assert_eq!(got.len(), 2);
        assert_eq!((got[0].1["name"].as_str(), got[0].1["size"].as_u64(), got[0].1["locked"].as_bool()), (Some(name), Some(12), Some(false)));
        assert_eq!(got[1].1["locked"].as_bool(), Some(true));
        let by: String = app.db.lock().unwrap().query_row("SELECT actor_name FROM events WHERE kind = 'backup_downloaded' LIMIT 1", [], |r| r.get(0)).unwrap();
        assert_eq!(by, "Alex");
    }
}
