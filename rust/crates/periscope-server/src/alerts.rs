//! Alerts: a message when a computer you watch has been off the server for a
//! while, and another when it's back, by webhook (Discord, Slack, ntfy, or a
//! plain JSON POST) and/or by email to the admins.
//!
//! A computer is watched when its page says so (off by default: laptops and
//! desktops that are shut down at night would only be noise). It's alerted
//! about once it's been offline for the grace period (5 minutes by default,
//! so a restart or a network blip isn't one), and again when it returns.
//! After the server itself restarts the clock starts again, since the
//! agents take a moment to reconnect.
//!
//! PERISCOPE_ALERT_WEBHOOK (with PERISCOPE_ALERT_FORMAT, PERISCOPE_ALERT_EMAIL
//! and PERISCOPE_ALERT_GRACE_MINUTES) set it from the environment, and
//! Settings shows it locked.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::{Duration, Instant};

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
        email_admins(&app, &format!("Test alert from {server}"), &format!("This is a test alert from {server}. Alerts will look like this."));
        results.insert("email".into(), json!("sent"));
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "alert_test_sent", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true, "results": results })))
}

/// One alert to the webhook, in the format chosen. Err is a sentence for the
/// log or the test result.
async fn post_webhook(c: &Config, event: &str, title: &str, text: &str, computer: &str) -> Result<(), String> {
    let client = openidconnect::reqwest::ClientBuilder::new()
        .redirect(openidconnect::reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(10))
        .build()
        .map_err(|e| e.to_string())?;
    let base = c.webhook.trim_end_matches('/');
    let level = if event == "offline" { "warning" } else if event == "online" { "success" } else { "info" };
    let request = match c.format.as_str() {
        "discord" => client.post(&c.webhook).header("Content-Type", "application/json").body(json!({ "content": text }).to_string()),
        "slack" => client.post(&c.webhook).header("Content-Type", "application/json").body(json!({ "text": text }).to_string()),
        "ntfy" => {
            // The server's address and a topic, as ntfy's own apps ask; or the
            // whole address when it has the topic in it already.
            let url = if c.topic.is_empty() { base.to_owned() } else { format!("{base}/{}", c.topic.trim_matches('/')) };
            let priority = if event == "offline" { "high" } else { "default" };
            let tag = if event == "offline" { "warning" } else { "white_check_mark" };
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
                .body(json!({ "title": title, "message": text, "priority": if event == "offline" { 8 } else { 5 } }).to_string())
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
        Err(e) => Err(format!("it couldn't be reached: {e}")),
    }
}

fn email_admins(app: &App, subject: &str, text: &str) {
    let to: Vec<String> = {
        let db = app.db.lock().unwrap();
        let Ok(mut stmt) = db.prepare("SELECT email FROM users WHERE role = 'admin' AND email IS NOT NULL AND email != ''") else { return };
        stmt.query_map([], |r| r.get::<_, String>(0)).map(|rows| rows.flatten().collect()).unwrap_or_default()
    };
    for address in to {
        let html = format!("<p>{}</p>", text.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;"));
        crate::email::send(app, &address, subject, text.to_owned(), html);
    }
}

/// Tells whoever's set to hear it, and notes it in Activity.
async fn announce(app: &Arc<App>, event: &str, id: i64, computer: &str, text: String) {
    let c = config(app);
    crate::log_line!("alerts: {text}");
    if !active(app, &c) {
        return;
    }
    let server = crate::email::server_name(app);
    let title = format!("{server}: {computer}");
    if !c.webhook.is_empty()
        && let Err(e) = post_webhook(&c, event, &title, &text, computer).await
    {
        crate::log_line!("alerts: the webhook failed: {e}");
    }
    if c.email && crate::email::enabled(app) {
        email_admins(app, &format!("{title}: {}", if event == "offline" { "offline" } else { "back online" }), &text);
    }
    activity::record(&app.db.lock().unwrap(), Actor::Nobody, "alert_sent", Some((id, computer)), json!({ "event": event }), &ClientIp::default());
}

fn since_text(seconds: u64) -> String {
    match seconds {
        s if s < 90 => format!("{s} seconds"),
        s if s < 5400 => format!("{} minutes", (s + 30) / 60),
        s => format!("{} hours", (s + 1800) / 3600),
    }
}

/// Watches the computers marked to be watched, for as long as the server runs.
pub fn start(app: Arc<App>) {
    tokio::spawn(async move {
        // When each watched computer was first seen offline, and which
        // have been alerted about.
        let mut offline: HashMap<i64, Instant> = HashMap::new();
        let mut alerted: HashSet<i64> = HashSet::new();
        // A restart leaves time for the agents to reconnect.
        let started = Instant::now();
        loop {
            tokio::time::sleep(Duration::from_secs(20)).await;
            let grace = Duration::from_secs(config(&app).grace_minutes * 60);
            let watched: Vec<(i64, String)> = {
                let db = app.db.lock().unwrap();
                let Ok(mut stmt) = db.prepare("SELECT id, name FROM devices WHERE watch = 1 AND temporary = 0") else { continue };
                stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?))).map(|rows| rows.flatten().collect()).unwrap_or_default()
            };
            let ids: HashSet<i64> = watched.iter().map(|(id, _)| *id).collect();
            offline.retain(|id, _| ids.contains(id));
            alerted.retain(|id| ids.contains(id));
            for (id, name) in watched {
                let online = app.agents.lock().unwrap().contains_key(&id);
                if online {
                    let was = offline.remove(&id);
                    if alerted.remove(&id) {
                        let away = was.map_or(0, |t| t.elapsed().as_secs());
                        announce(&app, "online", id, &name, format!("{name} is back online{}.", if away > 0 { format!(" after {}", since_text(away)) } else { String::new() })).await;
                    }
                    continue;
                }
                let first = *offline.entry(id).or_insert_with(|| started.max(Instant::now()));
                if !alerted.contains(&id) && first.elapsed() >= grace {
                    alerted.insert(id);
                    announce(&app, "offline", id, &name, format!("{name} has been offline for {}.", since_text(first.elapsed().as_secs()))).await;
                }
            }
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
    }

    #[test]
    fn a_webhook_shows_only_its_end() {
        assert_eq!(hint("https://discord.com/api/webhooks/123/abcdefghij"), "\u{2026}efghij");
    }
}
