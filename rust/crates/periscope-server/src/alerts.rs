//! Alerts: a message when a computer you watch has been off the server for a
//! while, and another when it's back, by webhook (Discord, Slack, ntfy, or a
//! plain JSON POST) and/or by email to the admins.
//!
//! A computer is watched when its page says so (off by default: laptops and
//! desktops that are shut down at night would only be noise). It's alerted
//! about once it's been offline for the grace period (5 minutes by default,
//! so a restart or a network blip isn't one), and again when it returns.
//! Computers that change in the same look are one message ("5 computers went
//! offline: ..."). What was said is kept in the database, so a restart
//! neither repeats it nor loses a "back online"; just after a start no new
//! offline alert goes out while the agents reconnect, and times are counted
//! from when a computer was last heard from. Backups failing or overdue and
//! the disk running low are alerted once, and again when they recover.
//!
//! PERISCOPE_ALERT_WEBHOOK (with PERISCOPE_ALERT_FORMAT, PERISCOPE_ALERT_EMAIL
//! and PERISCOPE_ALERT_GRACE_MINUTES) set it from the environment, and
//! Settings shows it locked.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now};

pub(crate) const FORMATS: [&str; 6] = ["generic", "ntfy", "gotify", "apprise", "discord", "slack"];

#[derive(Clone)]
pub struct Config {
    pub webhook: String,
    pub format: String,
    /// Gotify's application token, or ntfy's access token.
    pub token: String,
    /// ntfy's topic, or the tag an Apprise API sends to.
    pub topic: String,
    /// Also email the admins that have an address.
    pub email: bool,
    pub grace_minutes: u64,
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().map(|v| v.trim().to_owned()).filter(|v| !v.is_empty())
}

/// Whether the environment sets the webhook (so Settings only shows it).
pub fn locked() -> bool {
    env("PERISCOPE_ALERT_WEBHOOK").is_some()
}

fn saved(app: &App, key: &str) -> Option<String> {
    app.db
        .lock()
        .unwrap()
        .query_row("SELECT value FROM settings WHERE key = ?1", params![key], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .filter(|v| !v.is_empty())
}

fn truthy(v: &str) -> bool {
    matches!(v.to_lowercase().as_str(), "1" | "true" | "yes" | "on")
}

pub fn config(app: &App) -> Config {
    let grace = |v: Option<String>| v.and_then(|g| g.parse::<u64>().ok()).filter(|g| (1..=1440).contains(g)).unwrap_or(5);
    if locked() {
        return Config {
            webhook: env("PERISCOPE_ALERT_WEBHOOK").unwrap_or_default(),
            format: env("PERISCOPE_ALERT_FORMAT").filter(|f| FORMATS.contains(&f.as_str())).unwrap_or_else(|| "generic".into()),
            token: env("PERISCOPE_ALERT_TOKEN")
                .or_else(|| env("PERISCOPE_ALERT_TOKEN_FILE").and_then(|f| std::fs::read_to_string(f).ok()).map(|t| t.trim().to_owned()))
                .unwrap_or_default(),
            topic: env("PERISCOPE_ALERT_TOPIC").unwrap_or_default(),
            email: env("PERISCOPE_ALERT_EMAIL").is_some_and(|v| truthy(&v)),
            grace_minutes: grace(env("PERISCOPE_ALERT_GRACE_MINUTES")),
        };
    }
    Config {
        webhook: saved(app, "alert_webhook").unwrap_or_default(),
        format: saved(app, "alert_format").filter(|f| FORMATS.contains(&f.as_str())).unwrap_or_else(|| "generic".into()),
        token: saved(app, "alert_token").unwrap_or_default(),
        topic: saved(app, "alert_topic").unwrap_or_default(),
        email: saved(app, "alert_email").is_some_and(|v| v == "1"),
        grace_minutes: grace(saved(app, "alert_grace")),
    }
}

/// Alerts can go somewhere.
pub(crate) fn active(app: &App, c: &Config) -> bool {
    !c.webhook.is_empty() || (c.email && crate::email::enabled(app))
}

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() { Ok(()) } else { Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that.")) }
}

/// The last few characters of a webhook address, enough to recognise it
/// (the rest is a secret, and never sent back out).
fn hint(webhook: &str) -> String {
    let tail: String = webhook.chars().rev().take(6).collect::<Vec<_>>().into_iter().rev().collect();
    format!("\u{2026}{tail}")
}

pub async fn get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let c = config(&app);
    Ok(Json(json!({
        "webhook_set": !c.webhook.is_empty(),
        "webhook_hint": if c.webhook.is_empty() { Value::Null } else { json!(hint(&c.webhook)) },
        "format": c.format,
        "token_set": !c.token.is_empty(),
        "topic": c.topic,
        "email": c.email,
        "grace_minutes": c.grace_minutes,
        "locked": locked(),
        "email_possible": crate::email::enabled(&app),
    })))
}

#[derive(Deserialize)]
pub struct Set {
    /// Absent keeps what's saved; "" turns the webhook off.
    #[serde(default)]
    webhook: Option<String>,
    #[serde(default)]
    format: Option<String>,
    /// Absent keeps what's saved; "" clears it.
    #[serde(default)]
    token: Option<String>,
    #[serde(default)]
    topic: Option<String>,
    #[serde(default)]
    email: Option<bool>,
    #[serde(default)]
    grace_minutes: Option<u64>,
}

pub async fn set(State(app): State<Arc<App>>, user: User, ip: ClientIp, Json(s): Json<Set>) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    if locked() {
        return Err(ApiError::new(StatusCode::CONFLICT, "The server's environment sets these (PERISCOPE_ALERT_...), so they can't be changed here."));
    }
    if let Some(w) = s.webhook.as_deref().map(str::trim)
        && !w.is_empty()
        && (!(w.starts_with("http://") || w.starts_with("https://")) || w.chars().count() > 500)
    {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "The webhook is an address starting with https:// (or http://)."));
    }
    if let Some(f) = s.format.as_deref()
        && !FORMATS.contains(&f)
    {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Format must be ntfy, Gotify, Apprise, Discord, Slack or JSON."));
    }
    if let Some(g) = s.grace_minutes
        && !(1..=1440).contains(&g)
    {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "The wait is 1 to 1440 minutes."));
    }
    let db = app.db.lock().unwrap();
    let put = |key: &str, value: &str| -> rusqlite::Result<usize> {
        if value.is_empty() {
            db.execute("DELETE FROM settings WHERE key = ?1", params![key])
        } else {
            db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES (?1, ?2)", params![key, value])
        }
    };
    if let Some(w) = s.webhook.as_deref() {
        put("alert_webhook", w.trim())?;
    }
    if let Some(f) = s.format.as_deref() {
        put("alert_format", f)?;
    }
    if let Some(t) = s.token.as_deref() {
        put("alert_token", t.trim())?;
    }
    if let Some(t) = s.topic.as_deref() {
        put("alert_topic", t.trim())?;
    }
    if let Some(e) = s.email {
        put("alert_email", if e { "1" } else { "" })?;
    }
    if let Some(g) = s.grace_minutes {
        put("alert_grace", &g.to_string())?;
    }
    activity::record(&db, Actor::User(&user), "alert_settings_changed", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// Sends a test through what's saved, and says how each way went.
pub async fn test(State(app): State<Arc<App>>, user: User, ip: ClientIp) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let c = config(&app);
    if !active(&app, &c) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Set a webhook, or turn on email (Settings > Notifications), first."));
    }
    let server = crate::email::server_name(&app);
    let mut results = serde_json::Map::new();
    if !c.webhook.is_empty() {
        let r = post_webhook(&c, "test", "Periscope", &format!("This is a test alert from {server}. Alerts will look like this."), "").await;
        results.insert("webhook".into(), json!(r.err().map_or("ok".to_owned(), |e| e)));
    }
    if c.email && crate::email::enabled(&app) {
        // Sent now, as Email's own Send Test is, so a broken mail server is
        // said here rather than only in the log.
        let r = crate::email::send_to_admins_now(&app, &format!("Test alert from {server}"), &format!("This is a test alert from {server}. Alerts will look like this.")).await;
        results.insert("email".into(), json!(r.err().map_or("sent".to_owned(), |e| e)));
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "alert_test_sent", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true, "results": results })))
}

/// One alert to the webhook, in the format chosen. Err is a sentence for the
/// log or the test result, never with the address in it (it is the secret).
async fn post_webhook(c: &Config, event: &str, title: &str, text: &str, computer: &str) -> Result<(), String> {
    let client = openidconnect::reqwest::ClientBuilder::new()
        .redirect(openidconnect::reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.without_url().to_string())?;
    let base = c.webhook.trim_end_matches('/');
    let bad = event == "offline" || event == "backups_failing" || event == "disk_low";
    let level = if bad { "warning" } else if event == "test" { "info" } else { "success" };
    let request = match c.format.as_str() {
        "discord" => client.post(&c.webhook).header("Content-Type", "application/json").body(json!({ "content": text }).to_string()),
        "slack" => client.post(&c.webhook).header("Content-Type", "application/json").body(json!({ "text": text }).to_string()),
        "ntfy" => {
            // The server's address and a topic, as ntfy's own apps ask; or the
            // whole address when it has the topic in it already.
            let url = if c.topic.is_empty() { base.to_owned() } else { format!("{base}/{}", c.topic.trim_matches('/')) };
            let priority = if bad { "high" } else { "default" };
            let tag = if bad { "warning" } else { "white_check_mark" };
            let mut r = client
                .post(url)
                .header("Title", title)
                .header("Priority", priority)
                .header("Tags", tag)
                .header("Content-Type", "text/plain; charset=utf-8");
            if !c.token.is_empty() {
                r = r.header("Authorization", format!("Bearer {}", c.token));
            }
            r.body(text.to_owned())
        }
        "gotify" => {
            if c.token.is_empty() {
                return Err("Gotify needs its application token".to_owned());
            }
            let url = if base.contains("/message") { base.to_owned() } else { format!("{base}/message") };
            client
                .post(url)
                .header("X-Gotify-Key", &c.token)
                .header("Content-Type", "application/json")
                .body(json!({ "title": title, "message": text, "priority": if bad { 8 } else { 5 } }).to_string())
        }
        "apprise" => {
            // The Apprise API's address (the /notify is added), and an optional tag.
            let url = if base.contains("/notify") { base.to_owned() } else { format!("{base}/notify") };
            let mut body = json!({ "title": title, "body": text, "type": level });
            if !c.topic.is_empty() {
                body["tag"] = json!(c.topic);
            }
            client.post(url).header("Content-Type", "application/json").body(body.to_string())
        }
        _ => client.post(&c.webhook).header("Content-Type", "application/json").body(
            json!({ "event": event, "computer": computer, "title": title, "text": text, "time": now() }).to_string(),
        ),
    };
    match request.send().await {
        Ok(r) if r.status().is_success() => Ok(()),
        Ok(r) => Err(format!("it answered {}", r.status())),
        Err(e) => Err(unreachable_words(&e)),
    }
}

/// Why a webhook couldn't be reached, without its address (reqwest puts the
/// URL, secret and all, in its errors).
fn unreachable_words(e: &openidconnect::reqwest::Error) -> String {
    if e.is_timeout() {
        "it didn't answer within 10 seconds".to_owned()
    } else if e.is_connect() {
        "it couldn't be reached (no connection)".to_owned()
    } else {
        let mut said = e.to_string();
        if let Some(url) = e.url() {
            said = said.replace(url.as_str(), "the webhook");
        }
        format!("it couldn't be reached: {}", strip_urls(&said))
    }
}

/// [text] with anything that looks like an address cut out.
fn strip_urls(text: &str) -> String {
    text.split(' ')
        .map(|w| if w.contains("://") { "(address)" } else { w })
        .collect::<Vec<_>>()
        .join(" ")
}

/// One message waiting to be delivered, kept in the database until it has
/// been, so a server that stops (an update, a restore's restart) right after
/// deciding to alert still sends it when it starts again.
#[derive(Clone, Debug, PartialEq, serde::Serialize, Deserialize)]
pub(crate) struct Unsent {
    id: String,
    event: String,
    title: String,
    subject: String,
    text: String,
    computer: String,
    /// When it was decided (Unix seconds), and how many tries have failed.
    at: i64,
    #[serde(default)]
    tries: u32,
}

const UNSENT_KEY: &str = "alerts_unsent";
/// Tries before a message is given up on, and how old one may be.
const UNSENT_TRIES: u32 = 3;
const UNSENT_MAX_AGE: i64 = 86_400;

/// Changes the waiting list in one go (read and written under the database lock).
fn with_unsent<T>(app: &App, f: impl FnOnce(&mut Vec<Unsent>) -> T) -> T {
    let db = app.db.lock().unwrap();
    let mut list: Vec<Unsent> = db
        .query_row("SELECT value FROM settings WHERE key = ?1", params![UNSENT_KEY], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .and_then(|v| serde_json::from_str(&v).ok())
        .unwrap_or_default();
    let out = f(&mut list);
    let _ = if list.is_empty() {
        db.execute("DELETE FROM settings WHERE key = ?1", params![UNSENT_KEY])
    } else {
        db.execute(
            "INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![UNSENT_KEY, serde_json::to_string(&list).unwrap_or_default()],
        )
    };
    out
}

/// After a try: gone when it went (or has been tried enough, or is too old
/// to matter), else counted.
pub(crate) fn settle_unsent(list: &mut Vec<Unsent>, id: &str, sent: bool, at: i64) {
    if let Some(i) = list.iter().position(|u| u.id == id) {
        list[i].tries += 1;
        if sent || list[i].tries >= UNSENT_TRIES || at - list[i].at > UNSENT_MAX_AGE {
            list.remove(i);
        }
    }
}

/// Sends one waiting message by the webhook and to the admins' email, as set
/// now, and settles it in the waiting list.
async fn deliver(app: Arc<App>, u: Unsent) {
    let c = config(&app);
    let mut sent = true;
    if !c.webhook.is_empty() {
        let event: &'static str = match u.event.as_str() {
            "offline" => "offline",
            "backups_failing" => "backups_failing",
            "disk_low" => "disk_low",
            "test" => "test",
            _ => "online",
        };
        if let Err(e) = post_webhook(&c, event, &u.title, &u.text, &u.computer).await {
            crate::log_line!("alerts: the webhook failed: {e}");
            sent = false;
        }
    }
    if c.email && crate::email::enabled(&app) {
        match crate::email::send_to_admins_now(&app, &u.subject, &u.text).await {
            Ok(()) => {}
            // Nobody to send to isn't worth trying again.
            Err(e) if e.contains("no admin") => {}
            Err(e) => {
                crate::log_line!("alerts: email: {e}");
                sent = false;
            }
        }
    }
    with_unsent(&app, |list| settle_unsent(list, &u.id, sent, now()));
}

/// One message for whoever's set to hear it: kept as waiting, then sent in the
/// background (the webhook gives up after 10 seconds), so a slow webhook
/// never holds up the watching and a stop meanwhile doesn't lose it.
fn announce(app: &Arc<App>, event: &'static str, title: String, subject: String, text: String, computer: String) {
    let c = config(app);
    crate::log_line!("alerts: {text}");
    if !active(app, &c) {
        return;
    }
    let u = Unsent { id: crate::auth::token(6), event: event.to_owned(), title, subject, text, computer, at: now(), tries: 0 };
    with_unsent(app, |list| list.push(u.clone()));
    tokio::spawn(deliver(app.clone(), u));
}

/// At start: what was decided but not yet delivered when the server stopped.
fn resend_unsent(app: &Arc<App>) {
    let waiting = with_unsent(app, |list| list.clone());
    for u in waiting {
        tokio::spawn(deliver(app.clone(), u));
    }
}

fn since_text(seconds: u64) -> String {
    match seconds {
        s if s < 90 => format!("{s} seconds"),
        s if s < 5400 => format!("{} minutes", (s + 30) / 60),
        s if s < 172_800 => format!("{} hours", (s + 1800) / 3600),
        s => format!("{} days", (s + 43_200) / 86_400),
    }
}

/// What the watching knows, kept in the database so a restart neither alerts
/// again about a computer that was already said to be offline (with the time
/// counted from the restart) nor loses its "back online".
#[derive(Default, Debug, PartialEq, serde::Serialize, Deserialize)]
pub(crate) struct Watch {
    /// Watched computers seen offline, and since when (Unix seconds).
    #[serde(default)]
    offline: HashMap<i64, i64>,
    /// Those already alerted about.
    #[serde(default)]
    alerted: HashSet<i64>,
    /// The last look: a computer online then was online until at least it.
    #[serde(default)]
    last_tick: i64,
    /// Backups failing or overdue, and the disk low, as last said.
    #[serde(default)]
    backups_bad: bool,
    #[serde(default)]
    disk_low: bool,
}

const WATCH_KEY: &str = "alerts_state";

fn load_watch(app: &App) -> Watch {
    saved(app, WATCH_KEY).and_then(|v| serde_json::from_str(&v).ok()).unwrap_or_default()
}

fn save_watch(app: &App, w: &Watch) {
    let _ = app.db.lock().unwrap().execute(
        "INSERT INTO settings (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
        params![WATCH_KEY, serde_json::to_string(w).unwrap_or_default()],
    );
}

/// A watched computer as one look finds it.
pub(crate) struct Seen {
    id: i64,
    name: String,
    online: bool,
    /// When the server last heard from it (Unix seconds).
    last_seen: i64,
}

/// What changed in one look: computers that went offline (past the grace)
/// and came back, with how long.
#[derive(Debug, Default, PartialEq)]
pub(crate) struct Changes {
    offline: Vec<(i64, String, i64)>,
    online: Vec<(i64, String, i64)>,
}

/// One look at the watched computers. [quiet] holds back new offline alerts
/// (the first minutes after the server starts, while the agents reconnect);
/// what is already known still counts, from its real time.
pub(crate) fn look(w: &mut Watch, seen: &[Seen], at: i64, grace: i64, quiet: bool) -> Changes {
    let ids: HashSet<i64> = seen.iter().map(|s| s.id).collect();
    w.offline.retain(|id, _| ids.contains(id));
    w.alerted.retain(|id| ids.contains(id));
    let mut out = Changes::default();
    for s in seen {
        if s.online {
            let since = w.offline.remove(&s.id);
            if w.alerted.remove(&s.id) {
                out.online.push((s.id, s.name.clone(), since.map_or(0, |t| (at - t).max(0))));
            }
            continue;
        }
        // Gone since it was last heard from, or since the last look found it
        // online (a server stopped meanwhile doesn't make it newer).
        let first = *w.offline.entry(s.id).or_insert_with(|| s.last_seen.max(w.last_tick.min(at)).min(at));
        if !quiet && !w.alerted.contains(&s.id) && at - first >= grace {
            w.alerted.insert(s.id);
            out.offline.push((s.id, s.name.clone(), at - first));
        }
    }
    w.last_tick = at;
    out
}

/// "A, B and 3 more".
fn names(list: &[(i64, String, i64)]) -> String {
    let shown: Vec<&str> = list.iter().take(3).map(|(_, n, _)| n.as_str()).collect();
    let more = list.len().saturating_sub(shown.len());
    match (shown.len(), more) {
        (1, _) => shown[0].to_owned(),
        (n, 0) => format!("{} and {}", shown[..n - 1].join(", "), shown[n - 1]),
        (_, m) => format!("{} and {m} more", shown.join(", ")),
    }
}

/// The words of one look's alerts, one message per direction: (event, subject
/// end, text, computer). A power cut is one message, not one per computer.
pub(crate) fn messages(c: &Changes) -> Vec<(&'static str, String, String, String)> {
    let mut out = Vec::new();
    match c.offline.as_slice() {
        [] => {}
        [(_, name, away)] => out.push(("offline", "offline".to_owned(), format!("{name} has been offline for {}.", since_text(*away as u64)), name.clone())),
        list => out.push(("offline", format!("{} computers offline", list.len()), format!("{} computers went offline: {}.", list.len(), names(list)), String::new())),
    }
    match c.online.as_slice() {
        [] => {}
        [(_, name, away)] => out.push((
            "online",
            "back online".to_owned(),
            format!("{name} is back online{}.", if *away > 0 { format!(" after {}", since_text(*away as u64)) } else { String::new() }),
            name.clone(),
        )),
        list => out.push(("online", format!("{} computers back online", list.len()), format!("{} computers are back online: {}.", list.len(), names(list)), String::new())),
    }
    out
}

/// Backups and the disk, judged as Overview judges them: a change either
/// way is one message. Returns (event, subject end, text) for each change.
pub(crate) fn server_changes(w: &mut Watch, backups_bad: Option<String>, disk: Option<(u64, u64, bool)>) -> Vec<(&'static str, String, String)> {
    let mut out = Vec::new();
    match (&backups_bad, w.backups_bad) {
        (Some(why), false) => out.push(("backups_failing", "backups failing".to_owned(), format!("Backups aren't being made: {why}. Open Server > Backups."))),
        (None, true) => out.push(("backups_ok", "backups working".to_owned(), "Backups are being made again.".to_owned())),
        _ => {}
    }
    w.backups_bad = backups_bad.is_some();
    if let Some((free, total, low)) = disk {
        if low && !w.disk_low {
            out.push(("disk_low", "disk nearly full".to_owned(), format!("The server's disk is nearly full: {} free of {}. Backups and the database need room to grow.", crate::health::human_bytes(free), crate::health::human_bytes(total))));
        } else if !low && w.disk_low {
            out.push(("disk_ok", "disk has room".to_owned(), format!("The server's disk has room again: {} free.", crate::health::human_bytes(free))));
        }
        w.disk_low = low;
    }
    out
}

/// Whether backups need an admin, in words: on a schedule and overdue, or the
/// last one failed.
fn backups_trouble(app: &App) -> Option<String> {
    let (schedule, _, overdue, error) = crate::backup::health(app);
    if schedule.schedule == "off" {
        return None;
    }
    match (error, overdue) {
        (Some(e), _) => Some(e),
        (None, true) => Some("the scheduled one is overdue".to_owned()),
        _ => None,
    }
}

/// How long after a start backups and the disk aren't judged (seconds).
const SERVER_QUIET: i64 = 300;

/// Watches the computers marked to be watched, backups and the disk, for as
/// long as the server runs.
pub fn start(app: Arc<App>) {
    tokio::spawn(async move {
        let mut w = load_watch(&app);
        resend_unsent(&app);
        // A restart leaves time for the agents to reconnect.
        let started = now();
        loop {
            tokio::time::sleep(Duration::from_secs(20)).await;
            let grace = (config(&app).grace_minutes * 60) as i64;
            let seen: Vec<Seen> = {
                let db = app.db.lock().unwrap();
                let Ok(mut stmt) = db.prepare("SELECT id, name, last_seen FROM devices WHERE watch = 1 AND temporary = 0") else { continue };
                let rows: Vec<(i64, String, i64)> = stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))).map(|rows| rows.flatten().collect()).unwrap_or_default();
                drop(stmt);
                drop(db);
                let agents = app.agents.lock().unwrap();
                rows.into_iter().map(|(id, name, last_seen)| Seen { online: agents.contains_key(&id), id, name, last_seen }).collect()
            };
            let at = now();
            let changes = look(&mut w, &seen, at, grace, at - started < grace.min(300));
            let server = crate::email::server_name(&app);
            for (event, subject, text, computer) in messages(&changes) {
                let title = if computer.is_empty() { server.clone() } else { format!("{server}: {computer}") };
                announce(&app, event, title.clone(), format!("{title}: {subject}"), text, computer);
            }
            {
                let db = app.db.lock().unwrap();
                for (event, list) in [("offline", &changes.offline), ("online", &changes.online)] {
                    for (id, name, _) in list.iter() {
                        activity::record(&db, Actor::Nobody, "alert_sent", Some((*id, name)), json!({ "event": event }), &ClientIp::default());
                    }
                }
            }
            // Backups and the disk only once the server has been up a few
            // minutes: its scheduler catches up on a missed backup first.
            let settled = at - started >= SERVER_QUIET;
            let server_said = if settled { server_changes(&mut w, backups_trouble(&app), crate::health::space(&app)) } else { Vec::new() };
            for (event, subject, text) in server_said {
                announce(&app, event, server.clone(), format!("{server}: {subject}"), text, String::new());
                activity::record(&app.db.lock().unwrap(), Actor::Nobody, "alert_sent", None, json!({ "event": event }), &ClientIp::default());
            }
            save_watch(&app, &w);
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_wait_is_said_in_the_nearest_words() {
        assert_eq!(since_text(60), "60 seconds");
        assert_eq!(since_text(300), "5 minutes");
        assert_eq!(since_text(7200), "2 hours");
        assert_eq!(since_text(7 * 86_400), "7 days");
    }

    #[test]
    fn a_webhook_shows_only_its_end() {
        assert_eq!(hint("https://discord.com/api/webhooks/123/abcdefghij"), "\u{2026}efghij");
    }

    fn pc(id: i64, online: bool, last_seen: i64) -> Seen {
        Seen { id, name: format!("PC{id}"), online, last_seen }
    }

    /// A restart neither says again that a computer down for a week is
    /// "offline for 5 minutes", nor loses its "back online"; a new outage is
    /// timed from when the computer was last heard from, not the restart.
    #[test]
    fn what_was_said_survives_a_restart_with_the_real_times() {
        let day = 86_400;
        let mut w = Watch::default();
        // Down for a week before the server started watching.
        let at = 10 * day;
        assert!(look(&mut w, &[pc(1, false, at - 7 * day)], at, 300, true).offline.is_empty());
        let c = look(&mut w, &[pc(1, false, at - 7 * day)], at + 400, 300, false);
        assert_eq!(c.offline, vec![(1, "PC1".to_owned(), 7 * day + 400)]);
        assert!(messages(&c)[0].2.contains("7 days"), "{:?}", messages(&c));
        // Kept and read back, as across a restart.
        let kept = serde_json::to_string(&w).unwrap();
        let mut w: Watch = serde_json::from_str(&kept).unwrap();
        assert!(look(&mut w, &[pc(1, false, at - 7 * day)], at + 2000, 300, false).offline.is_empty(), "not again");
        let back = look(&mut w, &[pc(1, true, at + 2500)], at + 2500, 300, true);
        assert_eq!(back.online, vec![(1, "PC1".to_owned(), 7 * day + 2500)]);
    }

    #[test]
    fn a_computer_online_at_the_last_look_is_timed_from_it() {
        let mut w = Watch { last_tick: 1000, ..Watch::default() };
        // Last heard from long ago (it connected then), but online at the last look.
        let c = look(&mut w, &[pc(2, false, 10)], 1400, 300, false);
        assert_eq!(c.offline, vec![(2, "PC2".to_owned(), 400)]);
    }

    #[test]
    fn an_outage_is_one_message_per_direction() {
        let mut w = Watch::default();
        let all: Vec<Seen> = (1..=6).map(|i| pc(i, false, 0)).collect();
        let c = look(&mut w, &all, 600, 300, false);
        let m = messages(&c);
        assert_eq!(m.len(), 1);
        assert_eq!(m[0].2, "6 computers went offline: PC1, PC2, PC3 and 3 more.", "{m:?}");
        let back: Vec<Seen> = (1..=6).map(|i| pc(i, i <= 2, 700)).collect();
        let m = messages(&look(&mut w, &back, 700, 300, false));
        assert_eq!(m.len(), 1);
        assert_eq!(m[0].2, "2 computers are back online: PC1 and PC2.");
        let more: Vec<Seen> = (1..=6).map(|i| pc(i, i <= 3, 800)).collect();
        let one = messages(&look(&mut w, &more, 800, 300, false));
        assert_eq!(one[0].2, "PC3 is back online after 13 minutes.");
    }

    #[test]
    fn failing_backups_and_a_full_disk_are_said_once_each_way() {
        let mut w = Watch::default();
        let gb = 1u64 << 30;
        let m = server_changes(&mut w, Some("couldn't write /backups".into()), Some((gb / 2, 100 * gb, true)));
        assert_eq!(m.iter().map(|x| x.0).collect::<Vec<_>>(), ["backups_failing", "disk_low"]);
        assert!(m[0].2.contains("couldn't write /backups") && m[1].2.contains("512 MB free of 100 GB"), "{m:?}");
        assert!(server_changes(&mut w, Some("still".into()), Some((gb / 2, 100 * gb, true))).is_empty());
        let m = server_changes(&mut w, None, Some((20 * gb, 100 * gb, false)));
        assert_eq!(m.iter().map(|x| x.0).collect::<Vec<_>>(), ["backups_ok", "disk_ok"]);
    }

    #[test]
    fn a_message_waits_until_it_went_or_was_tried_enough() {
        let u = |id: &str, at| Unsent { id: id.into(), event: "offline".into(), title: String::new(), subject: String::new(), text: String::new(), computer: String::new(), at, tries: 0 };
        let mut list = vec![u("a", 1000), u("b", 1000)];
        settle_unsent(&mut list, "a", true, 1010);
        assert_eq!(list.iter().map(|x| x.id.as_str()).collect::<Vec<_>>(), ["b"]);
        settle_unsent(&mut list, "b", false, 1010);
        settle_unsent(&mut list, "b", false, 1020);
        assert_eq!(list[0].tries, 2, "kept for the next start");
        settle_unsent(&mut list, "b", false, 1030);
        assert!(list.is_empty(), "given up after three tries");
        let mut old = vec![u("c", 0)];
        settle_unsent(&mut old, "c", false, 2 * 86_400);
        assert!(old.is_empty(), "too old to matter");
    }

    /// Decided but not delivered when the server stopped: sent at the next start.
    #[tokio::test]
    async fn an_alert_decided_before_a_stop_is_sent_after_it() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let sink = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = sink.local_addr().unwrap().port();
        let got = tokio::spawn(async move {
            let (mut s, _) = sink.accept().await.unwrap();
            let mut buf = vec![0u8; 8192];
            let mut seen = Vec::new();
            loop {
                let n = s.read(&mut buf).await.unwrap();
                seen.extend_from_slice(&buf[..n]);
                if n == 0 || String::from_utf8_lossy(&seen).contains("Desk has been offline") {
                    break;
                }
            }
            s.write_all(b"HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n").await.unwrap();
            String::from_utf8_lossy(&seen).into_owned()
        });
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-alerts-unsent-{}", std::process::id())));
        app.db.lock().unwrap().execute("INSERT INTO settings (key, value) VALUES ('alert_webhook', ?1)", params![format!("http://127.0.0.1:{port}/hook")]).unwrap();
        // As a server that stopped right after deciding left it.
        with_unsent(&app, |l| l.push(Unsent { id: "x".into(), event: "offline".into(), title: "S: Desk".into(), subject: "S: Desk: offline".into(), text: "Desk has been offline for 7 minutes.".into(), computer: "Desk".into(), at: now(), tries: 0 }));
        resend_unsent(&app);
        let seen = tokio::time::timeout(Duration::from_secs(10), got).await.unwrap().unwrap();
        assert!(seen.contains("Desk has been offline"), "{seen}");
        for _ in 0..50 {
            if with_unsent(&app, |l| l.is_empty()) {
                return;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        panic!("still waiting after it went");
    }

    #[test]
    fn a_webhooks_address_never_shows_in_what_is_said() {
        let said = strip_urls("error sending request for url (https://discord.com/api/webhooks/123/secret-token)");
        assert!(!said.contains("secret-token"), "{said}");
    }

    /// A webhook that can't be reached is said without its address, which is
    /// the secret (Discord's and Slack's carry the token in the path).
    #[tokio::test]
    async fn an_unreachable_webhook_is_said_without_its_address() {
        // A port nothing listens on, on this machine.
        let port = std::net::TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
        let c = Config { webhook: format!("http://127.0.0.1:{port}/api/webhooks/123/the-secret-part"), format: "discord".into(), token: String::new(), topic: String::new(), email: false, grace_minutes: 5 };
        let e = post_webhook(&c, "test", "t", "x", "").await.unwrap_err();
        assert!(!e.contains("the-secret-part") && !e.contains("127.0.0.1"), "{e}");
    }
}
