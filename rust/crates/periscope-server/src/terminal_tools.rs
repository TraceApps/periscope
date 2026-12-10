//! What a web terminal session can do besides show a shell: browse and move
//! files over SFTP, and switch the machine off or restart it, both through the
//! SSH connection the session already has (so nothing is asked for again, and
//! it only ever has the access the person signed in with).
//!
//! A session is registered under a token while it's open ([Open]); the page
//! names it in each request, and only the person who opened it may.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use axum::Json;
use axum::body::{Body, Bytes};
use axum::extract::{Path, Query, State};
use axum::http::{StatusCode, header};
use axum::response::Response;
use futures_util::StreamExt;
use russh::ChannelMsg;
use russh::client::Handle;
use russh_sftp::client::SftpSession;
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};
use crate::gateway::Client;

/// The most one upload may weigh: 1 GB as sizes are shown (powers of
/// 1024); the browser checks it first, told it with each folder.
const UPLOAD_MAX: u64 = 1024 * 1024 * 1024;
const PIECE: usize = 64 * 1024;
/// Where Linux keeps the commands that power a machine off, for a shell whose
/// path leaves them out.
const SBIN: &str = "/usr/sbin:/sbin:/usr/local/sbin";

pub struct Live {
    user: i64,
    label: String,
    handle: Arc<Handle<Client>>,
    /// What the machine runs (a logo id), if the app or the page knew, or
    /// the session found out once in (set_os).
    os: Mutex<Option<String>>,
    /// The password this session signed in with, for `sudo` (kept only while
    /// the session is open, as the app does for its own power menu).
    password: Option<String>,
    sftp: tokio::sync::Mutex<Option<Arc<SftpSession>>>,
    /// When the page last asked something of it (a files-only session ends
    /// after a while with nothing asked).
    used: Mutex<std::time::Instant>,
}

/// The open sessions, by token.
pub type Open = Mutex<HashMap<String, Arc<Live>>>;

impl Live {
    pub(crate) fn new(user: i64, label: String, handle: Arc<Handle<Client>>, os: Option<String>, password: Option<String>) -> Self {
        Self { user, label, handle, os: Mutex::new(os), password, sftp: tokio::sync::Mutex::new(None), used: Mutex::new(std::time::Instant::now()) }
    }

    /// What it runs, learned over this session: its power actions follow.
    pub(crate) fn set_os(&self, id: String) {
        *self.os.lock().unwrap() = Some(id);
    }

    fn os(&self) -> Option<String> {
        self.os.lock().unwrap().clone()
    }

    /// How long since the page last asked something of it.
    pub(crate) fn idle(&self) -> Duration {
        self.used.lock().unwrap().elapsed()
    }
}

/// Web terminals and file sessions one person may have open (or opening)
/// at once: each holds an outbound SSH connection and server tasks, and a
/// script or a page looping on Reconnect could otherwise hold hundreds.
pub const MOST_PER_PERSON: usize = 20;

/// What a person past [MOST_PER_PERSON] is told.
pub const TOO_MANY: &str = "You have 20 terminals and file sessions open. Close one to open another.";

/// Each person's sessions opening and open, under one lock: taking a place,
/// being let in and closing all change it in one step, so sessions opening
/// at once can't both see room for one.
#[derive(Default)]
struct Counts(HashMap<i64, (usize, usize)>);

impl Counts {
    /// A place for one more of [user]'s, if they're under the limit.
    fn take(&mut self, user: i64) -> bool {
        let (opening, open) = self.0.entry(user).or_default();
        if *opening + *open >= MOST_PER_PERSON {
            return false;
        }
        *opening += 1;
        true
    }

    /// One opening is open now.
    fn admitted(&mut self, user: i64) {
        let (opening, open) = self.0.entry(user).or_default();
        *opening = opening.saturating_sub(1);
        *open += 1;
    }

    /// One opening gave up.
    fn gave_up(&mut self, user: i64) {
        let (opening, _) = self.0.entry(user).or_default();
        *opening = opening.saturating_sub(1);
    }

    /// One open closed.
    fn closed(&mut self, user: i64) {
        let (_, open) = self.0.entry(user).or_default();
        *open = open.saturating_sub(1);
    }
}

static COUNTS: Mutex<Option<Counts>> = Mutex::new(None);

fn counts<T>(change: impl FnOnce(&mut Counts) -> T) -> T {
    change(COUNTS.lock().unwrap().get_or_insert_with(Counts::default))
}

/// A place for one more of a person's sessions while it opens: given back
/// when dropped, or counted as open by [Slot::admit].
pub struct Slot(i64);

impl Drop for Slot {
    fn drop(&mut self) {
        counts(|c| c.gave_up(self.0));
    }
}

/// A place for one more terminal or file session of [user]'s, or None when
/// they have [MOST_PER_PERSON] open or opening already.
pub fn slot(_app: &App, user: i64) -> Option<Slot> {
    counts(|c| c.take(user)).then_some(Slot(user))
}

impl Slot {
    /// The session, open now: listed under [token] and counted as open in
    /// the same step.
    pub fn admit(self, app: &App, token: String, live: Arc<Live>) {
        let user = self.0;
        std::mem::forget(self);
        counts(|c| {
            app.terminals.lock().unwrap().insert(token, live);
            c.admitted(user);
        });
    }
}

/// Takes the session off the list however its function is left, and off
/// its person's count.
pub struct Forget(pub Arc<App>, pub String);

impl Drop for Forget {
    fn drop(&mut self) {
        let gone = self.0.terminals.lock().unwrap().remove(&self.1);
        if let Some(live) = gone {
            counts(|c| c.closed(live.user));
        }
    }
}

fn live(app: &App, user: &User, token: &str) -> ApiResult<Arc<Live>> {
    app.terminals
        .lock()
        .unwrap()
        .get(token)
        .filter(|l| l.user == user.id)
        .cloned()
        .inspect(|l| *l.used.lock().unwrap() = std::time::Instant::now())
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That session has ended."))
}

fn failed(e: impl std::fmt::Display) -> ApiError {
    ApiError::new(StatusCode::BAD_GATEWAY, format!("{e}"))
}

/// The session's SFTP channel, opened the first time it's wanted.
async fn sftp(live: &Live) -> ApiResult<Arc<SftpSession>> {
    let mut slot = live.sftp.lock().await;
    if let Some(s) = slot.as_ref() {
        return Ok(s.clone());
    }
    let channel = live.handle.channel_open_session().await.map_err(failed)?;
    channel
        .request_subsystem(true, "sftp")
        .await
        .map_err(|_| ApiError::new(StatusCode::BAD_GATEWAY, "This host doesn't offer file access."))?;
    let session = SftpSession::new(channel.into_stream())
        .await
        .map_err(|_| ApiError::new(StatusCode::BAD_GATEWAY, "This host doesn't offer file access."))?;
    let session = Arc::new(session);
    *slot = Some(session.clone());
    Ok(session)
}

/// Forgets the channel after it failed, so the next request opens a fresh one.
async fn reset(live: &Live) {
    *live.sftp.lock().await = None;
}

#[derive(Deserialize)]
pub struct Where {
    #[serde(default)]
    path: String,
}

fn name_of(path: &str) -> &str {
    path.trim_end_matches('/').rsplit('/').next().unwrap_or("file")
}

/// A folder's entries, folders first; with no path, the sign-in's home.
pub async fn list(State(app): State<Arc<App>>, user: User, Path(token): Path<String>, Query(w): Query<Where>) -> ApiResult<Json<Value>> {
    let live = live(&app, &user, &token)?;
    let s = sftp(&live).await?;
    let path = if w.path.is_empty() { s.canonicalize(".").await.map_err(failed)? } else { w.path };
    let read = match s.read_dir(path.clone()).await {
        Ok(r) => r,
        Err(e) => {
            reset(&live).await;
            return Err(failed(e));
        }
    };
    let mut entries = Vec::new();
    for e in read {
        let name = e.file_name();
        // A file still on its way (any upload's, the app's too) isn't there yet.
        if name == "." || name == ".." || periscope_stream::host_files::is_part(&name) {
            continue;
        }
        let meta = e.metadata();
        let link = e.file_type().is_symlink();
        let mut dir = e.file_type().is_dir();
        let mut size = meta.len();
        let mut modified = meta.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map(|d| d.as_secs());
        // A link is what it points at.
        if link
            && let Ok(target) = s.metadata(e.path()).await
        {
            dir = target.file_type().is_dir();
            size = target.len();
            modified = target.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map(|d| d.as_secs());
        }
        entries.push(entry_json(&name, dir, link, size, modified));
    }
    entries.sort_by(|a, b| {
        let (da, db) = (a["dir"].as_bool().unwrap_or(false), b["dir"].as_bool().unwrap_or(false));
        db.cmp(&da).then_with(|| a["name"].as_str().unwrap_or("").to_lowercase().cmp(&b["name"].as_str().unwrap_or("").to_lowercase()))
    });
    Ok(Json(json!({ "path": path, "entries": entries, "upload_most": UPLOAD_MAX })))
}

/// One entry as a folder's list sends it, as the computer's agent sends its
/// own (files.rs): a link says so, and both sides draw a linked folder with
/// its own icon. A folder has no size.
fn entry_json(name: &str, dir: bool, link: bool, size: u64, modified: Option<u64>) -> Value {
    json!({ "name": name, "dir": dir, "link": link, "size": if dir { Value::Null } else { json!(size) }, "modified": modified })
}

fn urlencode(s: &str) -> String {
    s.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-._~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect()
}

/// Noted in Activity as the same entries a computer's files make, with the
/// saved host's name where the computer's would be.
fn note(app: &App, user: &User, ip: &ClientIp, live: &Live, op: &str, detail: Value) {
    let mut d = detail;
    d["host"] = json!(live.label);
    let kind = match op {
        "download" => "file_downloaded",
        "upload" => "file_uploaded",
        "mkdir" => "folder_made",
        "rename" => "file_renamed",
        _ => "file_deleted",
    };
    activity::record(&app.db.lock().unwrap(), Actor::User(user), kind, None, d, ip);
}

/// A file's bytes, streamed from the host.
pub async fn download(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(token): Path<String>, Query(w): Query<Where>) -> ApiResult<Response> {
    let live = live(&app, &user, &token)?;
    let s = sftp(&live).await?;
    let file = s.open(w.path.clone()).await.map_err(failed)?;
    let size = file.metadata().await.ok().map(|m| m.len());
    note(&app, &user, &ip, &live, "download", json!({ "path": w.path, "size": size }));
    let stream = futures_util::stream::unfold(Some(file), |state| async move {
        let mut file = state?;
        let mut buf = vec![0u8; PIECE];
        match file.read(&mut buf).await {
            Ok(0) => None,
            Ok(n) => {
                buf.truncate(n);
                Some((Ok::<Bytes, std::io::Error>(Bytes::from(buf)), Some(file)))
            }
            Err(e) => Some((Err(e), None)),
        }
    });
    let leaf: String = name_of(&w.path).chars().filter(|c| !c.is_control() && *c != '"' && *c != '\\').collect();
    let ascii: String = leaf.chars().map(|c| if c.is_ascii() { c } else { '_' }).collect();
    let mut response = Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CACHE_CONTROL, "no-store")
        .header(header::X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(header::CONTENT_DISPOSITION, format!("attachment; filename=\"{ascii}\"; filename*=UTF-8''{}", urlencode(&leaf)));
    if let Some(n) = size {
        response = response.header(header::CONTENT_LENGTH, n);
    }
    response.body(Body::from_stream(stream)).map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't start the download."))
}

/// A file sent to the host, to the full path in `path`: written beside it and
/// moved into place once whole, the file it replaces kept until then.
pub async fn upload(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(token): Path<String>, Query(w): Query<Where>, headers: axum::http::HeaderMap, body: Body) -> ApiResult<Json<Value>> {
    let live = live(&app, &user, &token)?;
    if w.path.is_empty() || w.path.ends_with('/') {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Where should it go?"));
    }
    // Too big: refused before a byte goes, when the browser says its size.
    if crate::browse::told_size(&headers).is_some_and(|n| n > UPLOAD_MAX) {
        return Err(crate::browse::too_big(UPLOAD_MAX));
    }
    let s = sftp(&live).await?;
    // As a task of its own: a browser that leaves partway ends the body with an
    // error, which this then cleans up after, instead of being dropped with its
    // half-written file left on the host.
    let path = w.path.clone();
    let total = tokio::spawn(receive_file(s, path, body)).await.map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "The upload stopped."))??;
    note(&app, &user, &ip, &live, "upload", json!({ "path": w.path, "size": total }));
    Ok(Json(json!({ "ok": true, "size": total })))
}

/// Where an upload to [path] is written until it's whole: the agent's and
/// the app's name for it ([periscope_stream::host_files::part_name]).
/// Where an upload to [path] is written until it's whole: hidden, ending in
/// the agent's part name (so every listing leaves it out), with [tag] of its
/// own, so two uploads to one place at once (two tabs, or the app's SFTP)
/// never write or remove each other's.
fn part_path(path: &str, tag: &str) -> String {
    let (dir, leaf) = match path.rfind('/') {
        Some(i) => (&path[..=i], &path[i + 1..]),
        None => ("", path),
    };
    format!("{dir}{}", periscope_stream::host_files::part_name(&format!("{leaf}.{tag}")))
}

/// A part file's own tag: 8 hex digits.
fn part_tag() -> String {
    use rand_core::RngCore as _;
    format!("{:08x}", rand_core::OsRng.next_u32())
}

async fn receive_file(s: Arc<SftpSession>, path: String, body: Body) -> ApiResult<u64> {
    let part = part_path(&path, &part_tag());
    let mut file = s.create(part.clone()).await.map_err(failed)?;
    let mut stream = body.into_data_stream();
    let mut total = 0u64;
    let mut problem: Option<ApiError> = None;
    while let Some(chunk) = stream.next().await {
        let chunk = match chunk {
            Ok(c) => c,
            Err(_) => {
                problem = Some(ApiError::new(StatusCode::BAD_REQUEST, "The upload broke off."));
                break;
            }
        };
        total += chunk.len() as u64;
        if total > UPLOAD_MAX {
            problem = Some(crate::browse::too_big(UPLOAD_MAX));
            break;
        }
        if let Err(e) = file.write_all(&chunk).await {
            problem = Some(failed(e));
            break;
        }
    }
    let closed = file.shutdown().await;
    if problem.is_none()
        && let Err(e) = closed
    {
        problem = Some(failed(e));
    }
    if problem.is_none() {
        // SFTP's rename won't replace a file: the old one steps aside first, and
        // comes back if the new one can't take its place.
        let old = format!("{path}.periscope-{}.old", crate::auth::token(6));
        let had = s.rename(path.clone(), old.clone()).await.is_ok();
        match s.rename(part.clone(), path.clone()).await {
            Ok(()) => {
                if had {
                    let _ = s.remove_file(old).await;
                }
            }
            Err(e) => {
                if had {
                    let _ = s.rename(old, path.clone()).await;
                }
                problem = Some(failed(e));
            }
        }
    }
    if let Some(e) = problem {
        let _ = s.remove_file(part).await;
        return Err(e);
    }
    Ok(total)
}

#[derive(Deserialize)]
pub struct Change {
    op: String,
    #[serde(default)]
    path: String,
    #[serde(default)]
    from: String,
    #[serde(default)]
    to: String,
}

/// A folder and everything in it, deepest first.
async fn remove_tree(s: &SftpSession, root: &str) -> Result<(), russh_sftp::client::error::Error> {
    let mut dirs = vec![root.to_owned()];
    let mut at = 0;
    while at < dirs.len() {
        let dir = dirs[at].clone();
        at += 1;
        for e in s.read_dir(dir.clone()).await? {
            let name = e.file_name();
            if name == "." || name == ".." {
                continue;
            }
            let full = format!("{}/{}", dir.trim_end_matches('/'), name);
            // A link is removed as a link, never followed.
            if e.file_type().is_dir() {
                dirs.push(full);
            } else {
                s.remove_file(full).await?;
            }
        }
    }
    for dir in dirs.into_iter().rev() {
        s.remove_dir(dir).await?;
    }
    Ok(())
}

/// Makes a folder, renames, or deletes (a folder with all in it).
pub async fn change(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(token): Path<String>, Json(c): Json<Change>) -> ApiResult<Json<Value>> {
    let live = live(&app, &user, &token)?;
    let s = sftp(&live).await?;
    match c.op.as_str() {
        "mkdir" => {
            s.create_dir(c.path.clone()).await.map_err(failed)?;
            note(&app, &user, &ip, &live, "mkdir", json!({ "path": c.path }));
        }
        "rename" => {
            s.rename(c.from.clone(), c.to.clone()).await.map_err(failed)?;
            note(&app, &user, &ip, &live, "rename", json!({ "from": c.from, "to": c.to }));
        }
        "delete" => {
            // Never a disk's top, however it's spelled (`/`, `/.`, `/..`, `/a/..`): the
            // path as the host itself resolves it is what's checked.
            let resolved = s.canonicalize(c.path.clone()).await.map_err(failed)?;
            if is_top(&resolved) || c.path.split('/').any(|part| part == "." || part == "..") {
                return Err(ApiError::new(StatusCode::BAD_REQUEST, "Not the whole disk."));
            }
            let meta = s.symlink_metadata(c.path.clone()).await.map_err(failed)?;
            if meta.file_type().is_dir() {
                remove_tree(&s, &c.path).await.map_err(failed)?;
            } else {
                s.remove_file(c.path.clone()).await.map_err(failed)?;
            }
            note(&app, &user, &ip, &live, "delete", json!({ "path": c.path }));
        }
        _ => return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't something to do to a file.")),
    }
    Ok(Json(json!({ "ok": true })))
}

/// A path with nothing above it: `/`, or a drive's top (`/C:/`, `C:\\`).
fn is_top(path: &str) -> bool {
    let p = path.trim_end_matches(['/', '\\']);
    p.is_empty() || (p.len() == 2 && p.as_bytes()[1] == b':') || (p.len() == 3 && p.starts_with('/') && p.as_bytes()[2] == b':')
}

// Power ----------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Action {
    Sleep,
    Restart,
    Shutdown,
}

impl Action {
    fn parse(s: &str) -> Option<Self> {
        match s {
            "sleep" => Some(Self::Sleep),
            "restart" => Some(Self::Restart),
            "shutdown" => Some(Self::Shutdown),
            _ => None,
        }
    }
    fn name(self) -> &'static str {
        match self {
            Self::Sleep => "sleep",
            Self::Restart => "restart",
            Self::Shutdown => "shutdown",
        }
    }
}

/// The power actions that make sense for a machine running [os]: routers only
/// restart, NAS boxes restart or shut down, network gear with its own command
/// line none (as the app's power menu has it).
pub fn actions_for(os: Option<&str>) -> Vec<&'static str> {
    const ROUTERS: [&str; 9] = ["asus", "ddwrt", "openwrt", "turrisos", "ubiquiti", "edgeos", "pfsense", "opnsense", "firewalla"];
    const NAS: [&str; 2] = ["synology", "qnap"];
    const NO_SHELL: [&str; 4] = ["mikrotik", "cisco", "huawei", "fortinet"];
    match os {
        Some(o) if NO_SHELL.contains(&o) => vec![],
        Some(o) if ROUTERS.contains(&o) => vec!["restart"],
        Some(o) if NAS.contains(&o) => vec!["restart", "shutdown"],
        _ => vec!["sleep", "restart", "shutdown"],
    }
}

fn posix(action: Action) -> &'static [&'static str] {
    match action {
        Action::Sleep => &["systemctl suspend", "loginctl suspend", "pmset sleepnow", "pm-suspend", "zzz"],
        Action::Restart => &["systemctl reboot", "shutdown -r now", "reboot"],
        Action::Shutdown => &["systemctl poweroff", "shutdown -h now", "poweroff"],
    }
}

/// The exit status of [command] when every way needs a password.
const NEEDS_PASSWORD: u32 = 77;

/// Windows' sleep over SSH, as the app's windowsSleepCommand (power.dart):
/// SetSuspendState(sleep, not forced, wake events kept) through PowerShell,
/// which reads its arguments (rundll32's "0,1,0" was never read); the script
/// ([WINDOWS_SLEEP_SCRIPT]) encoded (UTF-16LE, base64) so neither `cmd` nor a
/// PowerShell default shell reads its quotes or `$`. Exits 1 when Windows
/// won't sleep.
const WINDOWS_SLEEP: &str = "powershell -NoProfile -NonInteractive -EncodedCommand QQBkAGQALQBUAHkAcABlACAALQBBAHMAcwBlAG0AYgBsAHkATgBhAG0AZQAgAFMAeQBzAHQAZQBtAC4AVwBpAG4AZABvAHcAcwAuAEYAbwByAG0AcwA7ACAAaQBmACAAKAAtAG4AbwB0ACAAWwBTAHkAcwB0AGUAbQAuAFcAaQBuAGQAbwB3AHMALgBGAG8AcgBtAHMALgBBAHAAcABsAGkAYwBhAHQAaQBvAG4AXQA6ADoAUwBlAHQAUwB1AHMAcABlAG4AZABTAHQAYQB0AGUAKAAnAFMAdQBzAHAAZQBuAGQAJwAsACAAJABmAGEAbABzAGUALAAgACQAZgBhAGwAcwBlACkAKQAgAHsAIABlAHgAaQB0ACAAMQAgAH0A";
#[cfg(test)]
const WINDOWS_SLEEP_SCRIPT: &str = "Add-Type -AssemblyName System.Windows.Forms; if (-not [System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false)) { exit 1 }";

/// A command that carries out [action] without asking for anything: each way
/// as the user and then with `sudo -n`. Exits 0 once one works, or
/// [NEEDS_PASSWORD] when they all need a password.
fn command(action: Action, os: Option<&str>) -> String {
    if os == Some("windows") {
        return match action {
            Action::Sleep => WINDOWS_SLEEP,
            Action::Restart => "shutdown /r /t 0",
            Action::Shutdown => "shutdown /s /t 0",
        }
        .to_owned();
    }
    let tries: Vec<String> = posix(action).iter().map(|c| format!("{c} >/dev/null 2>&1 && exit 0; $S {c} >/dev/null 2>&1 && exit 0")).collect();
    format!("PATH=\"$PATH:{SBIN}\"; export PATH; if [ \"$(id -u)\" = 0 ]; then S=; else S=\"sudo -n\"; fi; {}; exit {NEEDS_PASSWORD}", tries.join("; "))
}

/// The same with `sudo`, reading the password from standard input.
fn command_with_password(action: Action) -> String {
    let tries: Vec<String> = posix(action).iter().map(|c| format!("{c} >/dev/null 2>&1")).collect();
    format!("PATH=\"$PATH:{SBIN}\"; export PATH; sudo -S -p '' sh -c '{}'", tries.join(" || "))
}

fn password_rejected(stderr: &str) -> bool {
    let s = stderr.to_lowercase();
    s.contains("incorrect password") || s.contains("sorry, try again") || s.contains("authentication failure")
}

#[derive(Debug, PartialEq)]
enum Outcome {
    Done,
    NeedsPassword,
    WrongPassword,
    Failed,
}

/// What [cmd] prints over [handle]'s connection, given up on after 5 s
/// (None then, or on any trouble: what it's for is a convenience).
pub(crate) async fn output(handle: &Handle<Client>, cmd: &str) -> Option<String> {
    let mut channel = handle.channel_open_session().await.ok()?;
    channel.exec(true, cmd).await.ok()?;
    let _ = channel.eof().await;
    let mut out = Vec::new();
    // Done once the command said so (the end of its output, or how it
    // exited); the channel ending before that is the connection gone, and
    // what came only part of it.
    let read = async {
        let mut finished = false;
        loop {
            match channel.wait().await {
                Some(ChannelMsg::Data { data }) if out.len() < 256 * 1024 => out.extend_from_slice(&data),
                Some(ChannelMsg::Eof | ChannelMsg::ExitStatus { .. }) => finished = true,
                Some(ChannelMsg::Close) | None => return finished,
                _ => {}
            }
        }
    };
    if !tokio::time::timeout(Duration::from_secs(5), read).await.ok()? {
        return None;
    }
    Some(String::from_utf8_lossy(&out).into_owned())
}

/// Runs [cmd] on the host and reads how it went. The connection dropping, or
/// the command still running after ten seconds, is the machine going down.
async fn execute(live: &Live, cmd: &str, password: Option<&str>) -> (Outcome, String) {
    let Ok(mut channel) = live.handle.channel_open_session().await else { return (Outcome::Failed, "The connection to the host is gone.".into()) };
    if channel.exec(true, cmd).await.is_err() {
        return (Outcome::Failed, "The host wouldn't run that.".into());
    }
    if let Some(p) = password {
        let _ = channel.data(format!("{p}\n").as_bytes()).await;
    }
    let _ = channel.eof().await;
    let mut err = String::new();
    let mut status: Option<u32> = None;
    let read = async {
        loop {
            match channel.wait().await {
                Some(ChannelMsg::ExtendedData { data, .. }) => err.push_str(&String::from_utf8_lossy(&data)),
                Some(ChannelMsg::ExitStatus { exit_status }) => status = Some(exit_status),
                Some(ChannelMsg::Close) | None => break,
                _ => {}
            }
        }
    };
    if tokio::time::timeout(Duration::from_secs(10), read).await.is_err() {
        return (Outcome::Done, String::new());
    }
    // What sudo says last is the reason, not the lecture before it.
    let err = if password.is_some() && !password_rejected(&err) { err.lines().map(str::trim).rfind(|l| !l.is_empty()).unwrap_or_default().to_owned() } else { err.trim().to_owned() };
    let outcome = match status {
        Some(0) | None => Outcome::Done,
        Some(NEEDS_PASSWORD) if password.is_none() => Outcome::NeedsPassword,
        _ if password.is_some() && password_rejected(&err) => Outcome::WrongPassword,
        _ => Outcome::Failed,
    };
    (outcome, err)
}

#[derive(Deserialize)]
pub struct Power {
    action: String,
    #[serde(default)]
    password: String,
}

/// Where the session's shell is, for Browse Files there when the shell
/// doesn't say (as the app's shellFolder): null when it can't be told.
pub async fn folder(State(app): State<Arc<App>>, user: User, Path(token): Path<String>) -> ApiResult<Json<Value>> {
    let live = live(&app, &user, &token)?;
    let found = output(&live.handle, crate::host_probe::FOLDER_COMMAND).await.as_deref().and_then(crate::host_probe::parse_folder);
    Ok(Json(json!({ "folder": found })))
}

/// Sleeps, restarts or shuts down the machine, over the session's SSH
/// connection. `done` once the machine accepted it; `password` when it needs
/// the account's password for `sudo` (the page asks, and sends it again).
pub async fn power(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(token): Path<String>, Json(p): Json<Power>) -> ApiResult<Json<Value>> {
    let live = live(&app, &user, &token)?;
    let action = Action::parse(&p.action).ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "Sleep, restart or shut down."))?;
    let os = live.os();
    if !actions_for(os.as_deref()).contains(&action.name()) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't something this machine can be asked to do."));
    }
    let (mut outcome, mut detail) = if p.password.is_empty() { execute(&live, &command(action, os.as_deref()), None).await } else { execute(&live, &command_with_password(action), Some(&p.password)).await };
    // The login's own password is usually the one sudo wants too.
    if outcome == Outcome::NeedsPassword
        && let Some(saved) = live.password.as_deref().filter(|s| !s.is_empty())
    {
        (outcome, detail) = execute(&live, &command_with_password(action), Some(saved)).await;
        if outcome == Outcome::WrongPassword {
            outcome = Outcome::NeedsPassword;
        }
    }
    let result = match outcome {
        Outcome::Done => "done",
        Outcome::NeedsPassword => "password",
        Outcome::WrongPassword => "wrong_password",
        Outcome::Failed => "failed",
    };
    if outcome == Outcome::Done {
        activity::record(&app.db.lock().unwrap(), Actor::User(&user), "host_power", None, json!({ "host": live.label, "action": action.name() }), &ip);
    }
    Ok(Json(json!({ "result": result, "message": detail })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_a_machine_can_be_asked_to_do() {
        assert_eq!(actions_for(None), vec!["sleep", "restart", "shutdown"]);
        assert_eq!(actions_for(Some("openwrt")), vec!["restart"]);
        assert_eq!(actions_for(Some("synology")), vec!["restart", "shutdown"]);
        assert!(actions_for(Some("mikrotik")).is_empty());
        assert_eq!(actions_for(Some("windows")), vec!["sleep", "restart", "shutdown"]);
    }

    #[test]
    fn the_commands_are_the_apps() {
        let c = command(Action::Restart, Some("arch"));
        assert!(c.contains("systemctl reboot >/dev/null 2>&1 && exit 0; $S systemctl reboot"));
        assert!(c.ends_with("exit 77"));
        assert_eq!(command(Action::Shutdown, Some("windows")), "shutdown /s /t 0");
        // Sleep: Windows' own call with its arguments read, never rundll32,
        // encoded so no shell reads its quotes (the app's power_test.dart).
        assert_eq!(command(Action::Sleep, Some("windows")), "powershell -NoProfile -NonInteractive -EncodedCommand QQBkAGQALQBUAHkAcABlACAALQBBAHMAcwBlAG0AYgBsAHkATgBhAG0AZQAgAFMAeQBzAHQAZQBtAC4AVwBpAG4AZABvAHcAcwAuAEYAbwByAG0AcwA7ACAAaQBmACAAKAAtAG4AbwB0ACAAWwBTAHkAcwB0AGUAbQAuAFcAaQBuAGQAbwB3AHMALgBGAG8AcgBtAHMALgBBAHAAcABsAGkAYwBhAHQAaQBvAG4AXQA6ADoAUwBlAHQAUwB1AHMAcABlAG4AZABTAHQAYQB0AGUAKAAnAFMAdQBzAHAAZQBuAGQAJwAsACAAJABmAGEAbABzAGUALAAgACQAZgBhAGwAcwBlACkAKQAgAHsAIABlAHgAaQB0ACAAMQAgAH0A");
        let encoded = command(Action::Sleep, Some("windows")).rsplit(' ').next().unwrap().to_owned();
        let bytes = base64::Engine::decode(&base64::engine::general_purpose::STANDARD, encoded).unwrap();
        let units: Vec<u16> = bytes.chunks(2).map(|b| u16::from_le_bytes([b[0], b[1]])).collect();
        assert_eq!(String::from_utf16(&units).unwrap(), WINDOWS_SLEEP_SCRIPT);
        for c in ['$', '"', '\''] {
            assert!(!command(Action::Sleep, Some("windows")).contains(c));
        }
        let w = command_with_password(Action::Sleep);
        assert!(w.starts_with("PATH=\"$PATH:/usr/sbin:/sbin:/usr/local/sbin\"; export PATH; sudo -S -p '' sh -c 'systemctl suspend"));
        assert!(password_rejected("Sorry, try again."));
        assert!(!password_rejected("permission denied"));
    }

    #[test]
    fn a_disks_top_is_told_however_it_is_spelled() {
        for top in ["/", "//", "/C:", "/C:/", "C:\\", "C:", "d:/"] {
            assert!(is_top(top), "{top}");
        }
        for not in ["/home", "/C:/Users", "C:\\Users", "/a/b"] {
            assert!(!is_top(not), "{not}");
        }
    }

    #[test]
    fn an_upload_is_written_under_the_agents_part_name() {
        assert_eq!(part_path("/home/jo/report.pdf", "0a1b2c3d"), "/home/jo/.report.pdf.0a1b2c3d.periscope-part");
        assert_eq!(part_path("report.pdf", "0a1b2c3d"), ".report.pdf.0a1b2c3d.periscope-part");
        assert!(periscope_stream::host_files::is_part(name_of(&part_path("/a/b.txt", &part_tag()))));
        // Each upload its own: two at once to one place don't share one.
        assert_ne!(part_path("/a/b.txt", &part_tag()), part_path("/a/b.txt", &part_tag()));
    }

    #[test]
    fn a_linked_folder_says_it_is_a_link() {
        let linked = entry_json("projects", true, true, 4096, Some(7));
        assert_eq!(linked, json!({ "name": "projects", "dir": true, "link": true, "size": null, "modified": 7 }));
        let file = entry_json("notes.txt", false, false, 3, None);
        assert_eq!(file, json!({ "name": "notes.txt", "dir": false, "link": false, "size": 3, "modified": null }));
    }

    #[test]
    fn names_come_off_the_end_of_a_path() {
        assert_eq!(name_of("/home/jay/notes.txt"), "notes.txt");
        assert_eq!(name_of("/home/jay/"), "jay");
        assert_eq!(urlencode("a b&é"), "a%20b%26%C3%A9");
    }
}

#[cfg(test)]
mod slot_tests {
    use super::*;

    #[test]
    fn opening_and_open_count_together_in_one_step() {
        // Ten open, ten opening: a twenty-first is refused whichever way
        // the ten opening go.
        let mut c = Counts::default();
        for _ in 0..MOST_PER_PERSON {
            assert!(c.take(1));
        }
        for _ in 0..10 {
            c.admitted(1);
        }
        assert!(!c.take(1));
        c.gave_up(1);
        assert!(c.take(1), "one that gave up makes room");
        assert!(!c.take(1));
        c.closed(1);
        assert!(c.take(1), "one that closed makes room");
        // Many at once from many threads never pass the limit.
        let shared = std::sync::Arc::new(Mutex::new(Counts::default()));
        let taken: usize = (0..64)
            .map(|_| {
                let shared = shared.clone();
                std::thread::spawn(move || {
                    let ok = shared.lock().unwrap().take(9);
                    if ok {
                        shared.lock().unwrap().admitted(9);
                    }
                    usize::from(ok)
                })
            })
            .collect::<Vec<_>>()
            .into_iter()
            .map(|t| t.join().unwrap())
            .sum();
        assert_eq!(taken, MOST_PER_PERSON);
    }

    #[test]
    fn one_person_has_twenty_at_most_and_others_are_not_held() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-slots-{}", std::process::id())));
        let held: Vec<Slot> = (0..MOST_PER_PERSON).map(|_| slot(&app, 7).expect("a place")).collect();
        assert!(slot(&app, 7).is_none(), "a twenty-first");
        // Someone else isn't held by it.
        assert!(slot(&app, 8).is_some());
        drop(held);
        assert!(slot(&app, 7).is_some(), "given back once closed");
    }
}
