//! Email, which is optional: with an SMTP server set up (Settings > Email),
//! people can reset a forgotten password themselves, and an invite can go
//! straight to someone's inbox. Without one, both fall back to links an
//! admin hands over, as they always have.
//!
//! Sending never holds anything up or fails what it's part of: it's tried
//! in the background, and a failure is only noted in the server's log.
//!
//! Set PERISCOPE_SMTP_HOST, _PORT, _SECURE, _USER, _PASS (or _PASS_FILE,
//! for a Docker secret) and _FROM in the environment, and Settings shows
//! them locked: the environment wins over anything saved.

use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use lettre::message::{Mailbox, MultiPart};
use lettre::transport::smtp::authentication::Credentials;
use lettre::transport::smtp::client::{Tls, TlsParameters};
use lettre::{Message, SmtpTransport, Transport};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now, token};
use crate::guard::Guess;

/// What the settings form shows in place of a saved password: the real one
/// is never sent back out.
const REDACTED: &str = "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}";

/// How long a reset link made by someone asking for one works.
const RESET_HOURS: i64 = 1;

#[derive(Clone, Default)]
pub struct Config {
    pub host: String,
    pub port: u16,
    /// Implicit TLS (port 465); off is STARTTLS where the server offers it.
    pub secure: bool,
    pub user: String,
    pub pass: String,
    pub from: String,
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().map(|v| v.trim().to_owned()).filter(|v| !v.is_empty())
}

/// Whether the environment sets the SMTP server (so Settings only shows it).
pub fn locked() -> bool {
    env("PERISCOPE_SMTP_HOST").is_some()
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

/// The SMTP settings in use: the environment's, or what Settings saved.
pub fn config(app: &App) -> Config {
    if locked() {
        let pass = env("PERISCOPE_SMTP_PASS").or_else(|| {
            env("PERISCOPE_SMTP_PASS_FILE").and_then(|f| std::fs::read_to_string(f).ok()).map(|p| p.trim().to_owned())
        });
        return Config {
            host: env("PERISCOPE_SMTP_HOST").unwrap_or_default(),
            port: env("PERISCOPE_SMTP_PORT").and_then(|p| p.parse().ok()).unwrap_or(587),
            secure: env("PERISCOPE_SMTP_SECURE").is_some_and(|v| matches!(v.to_lowercase().as_str(), "1" | "true" | "yes" | "on")),
            user: env("PERISCOPE_SMTP_USER").unwrap_or_default(),
            pass: pass.unwrap_or_default(),
            from: env("PERISCOPE_SMTP_FROM").unwrap_or_default(),
        };
    }
    Config {
        host: saved(app, "smtp_host").unwrap_or_default(),
        port: saved(app, "smtp_port").and_then(|p| p.parse().ok()).unwrap_or(587),
        secure: saved(app, "smtp_secure").is_some_and(|v| v == "1"),
        user: saved(app, "smtp_user").unwrap_or_default(),
        pass: saved(app, "smtp_pass").unwrap_or_default(),
        from: saved(app, "smtp_from").unwrap_or_default(),
    }
}

/// Whether there's enough set up to send.
pub fn enabled(app: &App) -> bool {
    let c = config(app);
    !c.host.is_empty() && !c.from.is_empty()
}

fn transport(c: &Config) -> anyhow::Result<SmtpTransport> {
    let tls = TlsParameters::new(c.host.clone())?;
    let mut builder = SmtpTransport::builder_dangerous(&c.host)
        .port(c.port)
        // Wrapped from the start (465), or upgraded where the server offers
        // it (587): a local relay with no TLS at all still works.
        .tls(if c.secure { Tls::Wrapper(tls) } else { Tls::Opportunistic(tls) })
        .timeout(Some(Duration::from_secs(15)));
    if !c.user.is_empty() {
        builder = builder.credentials(Credentials::new(c.user.clone(), c.pass.clone()));
    }
    Ok(builder.build())
}

/// One message, sent now (the test; everything else goes through [send]).
fn send_now(c: &Config, to: &str, subject: &str, text: &str, html: &str) -> anyhow::Result<()> {
    let from: Mailbox = c.from.parse().map_err(|_| anyhow::anyhow!("the From address isn't one"))?;
    let to: Mailbox = to.parse().map_err(|_| anyhow::anyhow!("that isn't an email address"))?;
    let message = Message::builder()
        .from(from)
        .to(to)
        .subject(subject)
        .multipart(MultiPart::alternative_plain_html(text.to_owned(), html.to_owned()))?;
    transport(c)?.send(&message)?;
    Ok(())
}

/// Sends [subject] to every admin with an address, now, and says the first
/// failure in words (the alert test: a broken mail server is said there, not
/// only in the log). Nothing to send to is a failure too.
pub async fn send_to_admins_now(app: &App, subject: &str, text: &str) -> Result<(), String> {
    let c = config(app);
    let to: Vec<String> = {
        let db = app.db.lock().unwrap();
        let mut stmt = db.prepare("SELECT email FROM users WHERE role = 'admin' AND email IS NOT NULL AND email != ''").map_err(|e| e.to_string())?;
        stmt.query_map([], |r| r.get::<_, String>(0)).map(|rows| rows.flatten().collect()).unwrap_or_default()
    };
    if to.is_empty() {
        return Err("no admin has an email address".to_owned());
    }
    let (subject, text) = (subject.to_owned(), text.to_owned());
    let html = format!("<p>{}</p>", escape(&text));
    tokio::task::spawn_blocking(move || {
        for address in to {
            send_now(&c, &address, &subject, &text, &html).map_err(|e| format!("it couldn't be sent: {e:#}"))?;
        }
        Ok(())
    })
    .await
    .map_err(|e| e.to_string())?
}

/// Sends in the background; best effort. Nothing waits on it, and a failure
/// only reaches the log.
pub fn send(app: &App, to: &str, subject: &str, text: String, html: String) {
    let c = config(app);
    if c.host.is_empty() || c.from.is_empty() {
        return;
    }
    let (to, subject) = (to.to_owned(), subject.to_owned());
    std::thread::spawn(move || {
        if let Err(e) = send_now(&c, &to, &subject, &text, &html) {
            crate::log_line!("email: couldn't send \"{subject}\": {e:#}");
        }
    });
}

fn escape(s: &str) -> String {
    s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;")
}

/// A message in the server's own plain style: its name on top, a heading, a
/// paragraph and (usually) a button, and a line saying why it came.
fn message(server: &str, heading: &str, body: &str, button: Option<(&str, &str)>, why: &str) -> (String, String) {
    let mut text = format!("{heading}\n\n{body}\n");
    let mut action = String::new();
    if let Some((label, url)) = button {
        text.push_str(&format!("\n{label}: {url}\n"));
        action = format!(
            "<p style=\"margin:28px 0\"><a href=\"{}\" style=\"background:#d9a63e;color:#16181c;padding:12px 22px;border-radius:9px;\
             text-decoration:none;font-weight:600;display:inline-block\">{}</a></p>\
             <p style=\"color:#6b7685;font-size:13px\">Or open this address: <br><span style=\"word-break:break-all\">{}</span></p>",
            escape(url),
            escape(label),
            escape(url)
        );
    }
    text.push_str(&format!("\n{why}\n"));
    let html = format!(
        "<!doctype html><html><body style=\"margin:0;padding:24px;background:#f4f6f8;font-family:-apple-system,Segoe UI,Roboto,sans-serif\">\
         <div style=\"max-width:520px;margin:0 auto;background:#fff;border-radius:14px;padding:32px;color:#1b2430\">\
         <p style=\"margin:0 0 20px;font-weight:700;font-size:18px;color:#16857a\">{}</p>\
         <h1 style=\"margin:0 0 12px;font-size:21px\">{}</h1>\
         <p style=\"margin:0;line-height:1.55;color:#3b4654\">{}</p>{action}\
         <p style=\"margin:28px 0 0;color:#8a94a3;font-size:12.5px\">{}</p></div></body></html>",
        escape(server),
        escape(heading),
        escape(body),
        escape(why)
    );
    (text, html)
}

pub fn server_name(app: &App) -> String {
    crate::settings::name(&app.db.lock().unwrap()).unwrap_or_else(|| "Periscope".to_owned())
}

/// An invite, to its address.
pub fn invite(app: &App, to: &str, inviter: &str, role: &str, url: &str) {
    let server = server_name(app);
    let heading = format!("{inviter} invited you to {server}");
    let body = format!(
        "You can sign in to reach computers from anywhere{}. The link works for a few days.",
        if role == "admin" { ", and help run the server" } else { "" }
    );
    let (text, html) = message(&server, &heading, &body, Some(("Accept the Invite", url)), "You got this because someone here entered your email address.");
    send(app, to, &heading, text, html);
}

/// A reset link, to the person it's for: asked for with Forgot Password
/// (`by` is None, the link lasts [RESET_HOURS]), or made by an admin from
/// their page in People (`by` names the admin, and the link lasts as long as
/// theirs do).
pub fn reset(app: &App, to: &str, url: &str, by: Option<(&str, i64)>) {
    let server = server_name(app);
    let (body, why) = reset_words(&server, by);
    let heading = "Reset your password";
    let (text, html) = message(&server, heading, &body, Some(("Choose a New Password", url)), &why);
    send(app, to, heading, text, html);
}

/// What a reset email says: the paragraph and the line saying why it came.
fn reset_words(server: &str, by: Option<(&str, i64)>) -> (String, String) {
    match by {
        None => (
            format!("Someone (we hope you) asked to reset the password for your account on {server}. The link works for an hour, and signs you out everywhere else."),
            "If you didn't ask for this, ignore it: nothing changes until the link is used.".to_owned(),
        ),
        Some((admin, hours)) => (
            format!(
                "{admin}, an admin on {server}, sent you a link to choose a new password for your account. The link works for {}, and signs you out everywhere else.",
                if hours == 1 { "an hour".to_owned() } else { format!("{hours} hours") }
            ),
            format!("If you didn't expect this, ask {admin} about it: nothing changes until the link is used."),
        ),
    }
}

// What an admin sets up, in Settings.

pub async fn get(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let c = config(&app);
    Ok(Json(json!({
        "host": c.host,
        "port": c.port,
        "secure": c.secure,
        "user": c.user,
        "pass": if c.pass.is_empty() { String::new() } else { REDACTED.to_owned() },
        "from": c.from,
        "locked": locked(),
        "enabled": !c.host.is_empty() && !c.from.is_empty(),
    })))
}

#[derive(Deserialize)]
pub struct Set {
    host: String,
    #[serde(default)]
    port: Option<u16>,
    #[serde(default)]
    secure: bool,
    #[serde(default)]
    user: String,
    /// The redacted placeholder (or nothing) keeps the saved one.
    #[serde(default)]
    pass: Option<String>,
    from: String,
}

/// A saved password only goes to the server it was saved for, as it was
/// saved: a form that keeps it ([Set::pass] empty or the placeholder) while
/// naming another server, port or username, or changing whether TLS starts
/// at once, is refused, or one admin could have another's saved password
/// sent to a server of their own (another port on the same host is another
/// server; TLS turned off could send it in the clear).
fn keeps_password_elsewhere(saved: &Config, s: &Set) -> bool {
    let keeping = s.pass.as_deref().is_none_or(|p| p == REDACTED);
    keeping
        && !saved.pass.is_empty()
        && (!s.host.trim().eq_ignore_ascii_case(saved.host.trim())
            || s.port.unwrap_or(587) != saved.port
            || s.secure != saved.secure
            || s.user.trim() != saved.user.trim())
}

fn password_again() -> ApiError {
    ApiError::new(
        StatusCode::BAD_REQUEST,
        "The server, port, TLS or username changed, so type its password: a saved password only goes to the server it was saved for.",
    )
}

pub async fn set(State(app): State<Arc<App>>, user: User, ip: ClientIp, headers: axum::http::HeaderMap, Json(s): Json<Set>) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    // Where the admin setting email up reaches this server is where its
    // emailed links point, when no public address is configured.
    if app.public_url.is_none() {
        let base = crate::devices::base_url(&app, &headers);
        crate::devices::remember_admin_address(&app.db.lock().unwrap(), &base);
        crate::server_log::push(format!("emailed links point at {base}"));
    }
    if locked() {
        return Err(ApiError::new(StatusCode::CONFLICT, "The server's environment sets these (PERISCOPE_SMTP_...), so they can't be changed here."));
    }
    if keeps_password_elsewhere(&config(&app), &s) {
        return Err(password_again());
    }
    let from = s.from.trim();
    if !from.is_empty() && from.parse::<Mailbox>().is_err() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "The From address should look like noreply@example.com, or Name <noreply@example.com>."));
    }
    let db = app.db.lock().unwrap();
    let put = |key: &str, value: &str| -> rusqlite::Result<usize> {
        if value.is_empty() {
            db.execute("DELETE FROM settings WHERE key = ?1", params![key])
        } else {
            db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES (?1, ?2)", params![key, value])
        }
    };
    put("smtp_host", s.host.trim())?;
    put("smtp_port", &s.port.map(|p| p.to_string()).unwrap_or_default())?;
    put("smtp_secure", if s.secure { "1" } else { "" })?;
    put("smtp_user", s.user.trim())?;
    put("smtp_from", from)?;
    if let Some(pass) = s.pass.as_deref().filter(|p| *p != REDACTED) {
        put("smtp_pass", pass)?;
    }
    activity::record(&db, Actor::User(&user), "email_settings_changed", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[derive(Deserialize)]
pub struct Test {
    to: String,
    /// The form as typed, tried without saving it.
    #[serde(flatten)]
    form: Option<Set>,
}

pub async fn test(State(app): State<Arc<App>>, user: User, ip: ClientIp, Json(t): Json<Test>) -> ApiResult<Json<Value>> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let mut c = config(&app);
    if !locked()
        && let Some(f) = t.form
    {
        if keeps_password_elsewhere(&c, &f) {
            return Err(password_again());
        }
        c.host = f.host.trim().to_owned();
        c.port = f.port.unwrap_or(587);
        c.secure = f.secure;
        c.user = f.user.trim().to_owned();
        c.from = f.from.trim().to_owned();
        if let Some(pass) = f.pass.filter(|p| p != REDACTED) {
            c.pass = pass;
        }
    }
    if c.host.is_empty() || c.from.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Fill in the server and the From address first."));
    }
    let server = server_name(&app);
    let (text, html) = message(
        &server,
        "It works",
        "This is a test from your Periscope server. If you're reading it, email is set up: people can reset their own passwords, and invites can go to their inbox.",
        None,
        "You got this because an admin pressed Send Test.",
    );
    let to = t.to.trim().to_owned();
    // On a thread of its own: it waits on the network, up to its timeout.
    let sent = tokio::task::spawn_blocking(move || send_now(&c, &to, "Periscope test email", &text, &html))
        .await
        .map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    match sent {
        Ok(()) => {
            activity::record(&app.db.lock().unwrap(), Actor::User(&user), "email_test_sent", None, json!({}), &ip);
            Ok(Json(json!({ "ok": true })))
        }
        Err(e) => Err(ApiError::new(
            StatusCode::BAD_GATEWAY,
            format!("The test failed: {e:#}. Check the server, port and whether TLS should be on (on for port 465)."),
        )),
    }
}

// What someone does when they've forgotten their password.

#[derive(Deserialize)]
pub struct Forgot {
    /// Their username or their email address.
    who: String,
}

/// Asks for a reset link by email. The answer is the same whoever is asked
/// about, whether or not there's an account, an address or an SMTP server,
/// so it says nothing about who has an account here.
pub async fn forgot(
    State(app): State<Arc<App>>,
    ip: ClientIp,
    Json(f): Json<Forgot>,
) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, Guess::SignIn)?;
    let said = Json(json!({ "ok": true, "message": "If there's an account with an email address, a link is on its way." }));
    let who = f.who.trim().to_owned();
    // No link either while passwords are off: it would set one and sign in
    // past the provider.
    if who.is_empty() || who.chars().count() > 120 || !enabled(&app) || !crate::oidc::password_login(&app) {
        return Ok(said);
    }
    // Counted like a wrong password, so it can't be used to flood inboxes.
    app.limits.failed(&ip, Guess::SignIn);
    let found: Option<(i64, String, String)> = {
        let db = app.db.lock().unwrap();
        db.query_row(
            "SELECT id, name, email FROM users WHERE (username = ?1 COLLATE NOCASE OR email = ?1 COLLATE NOCASE)
               AND email IS NOT NULL AND email != '' AND password != ''",
            params![who],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?
    };
    let Some((id, name, email)) = found else { return Ok(said) };
    // The link goes to this server's own address, never to the one this
    // request named (see devices::mail_base).
    let Some(base) = crate::devices::mail_base(app.public_url.as_deref(), &app.db.lock().unwrap()) else {
        crate::server_log::push("no reset link mailed: set PERISCOPE_PUBLIC_URL, or open Server as an admin once, so the link has an address");
        return Ok(said);
    };
    let t = token(16);
    {
        let db = app.db.lock().unwrap();
        // One link at a time: an older one stops working.
        db.execute("DELETE FROM invites WHERE kind = 'reset' AND user_id = ?1", params![id])?;
        db.execute(
            "INSERT INTO invites (token, kind, user_id, created_by, created, expires) VALUES (?1, 'reset', ?2, ?2, ?3, ?4)",
            params![t, id, now(), now() + RESET_HOURS * 3600],
        )?;
        activity::record(&db, Actor::Named(id, &name), "reset_link_emailed", None, json!({}), &ip);
    }
    reset(&app, &email, &format!("{base}/reset/{t}"), None);
    Ok(said)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_saved_password_only_goes_to_the_server_it_was_saved_for() {
        let saved = Config { host: "smtp.example.com".into(), port: 587, secure: false, user: "mailer".into(), pass: "secret".into(), from: "noreply@example.com".into() };
        let form = |host: &str, user: &str, pass: Option<&str>| Set { host: host.into(), port: Some(587), secure: false, user: user.into(), pass: pass.map(str::to_owned), from: "noreply@example.com".into() };
        // Kept, to the same server and username (case and spaces aside): fine.
        assert!(!keeps_password_elsewhere(&saved, &form("smtp.example.com", "mailer", Some(REDACTED))));
        assert!(!keeps_password_elsewhere(&saved, &form(" SMTP.example.com ", "mailer", None)));
        // Kept, to another server or as another username: refused.
        assert!(keeps_password_elsewhere(&saved, &form("mail.attacker.example", "mailer", Some(REDACTED))));
        assert!(keeps_password_elsewhere(&saved, &form("smtp.example.com", "someone-else", None)));
        // Another port, or TLS changed: asked again too.
        assert!(keeps_password_elsewhere(&saved, &Set { port: Some(25), ..form("smtp.example.com", "mailer", None) }));
        assert!(keeps_password_elsewhere(&saved, &Set { secure: true, ..form("smtp.example.com", "mailer", Some(REDACTED)) }));
        assert!(!keeps_password_elsewhere(&saved, &Set { port: None, ..form("smtp.example.com", "mailer", None) }), "no port is 587");
        // Typed again: it's theirs to send.
        assert!(!keeps_password_elsewhere(&saved, &form("mail.attacker.example", "mailer", Some("typed"))));
        // Nothing saved: nothing to leak.
        let none = Config { pass: String::new(), ..saved };
        assert!(!keeps_password_elsewhere(&none, &form("mail.attacker.example", "x", None)));
    }

    #[test]
    fn a_message_has_both_forms_and_escapes_what_it_was_given() {
        let (text, html) = message("My <Server>", "Hi", "Body & more", Some(("Go", "https://x.test/a?b=1&c=2")), "Why");
        assert!(text.contains("Go: https://x.test/a?b=1&c=2"));
        assert!(html.contains("My &lt;Server&gt;"));
        assert!(html.contains("href=\"https://x.test/a?b=1&amp;c=2\""));
        assert!(!html.contains("<Server>"));
    }

    #[test]
    fn a_reset_email_says_who_sent_it_and_for_how_long() {
        // Forgot Password: their own ask, an hour (RESET_HOURS here).
        assert_eq!(RESET_HOURS, 1);
        let (body, why) = reset_words("Home", None);
        assert!(body.starts_with("Someone (we hope you) asked"), "{body}");
        assert!(body.contains("works for an hour"), "{body}");
        assert!(why.contains("If you didn't ask for this"), "{why}");
        // An admin's link from People: names the admin and lasts its own hours.
        let (body, why) = reset_words("Home", Some(("Ada", 24)));
        assert!(body.starts_with("Ada, an admin on Home, sent you a link"), "{body}");
        assert!(body.contains("works for 24 hours"), "{body}");
        assert!(!body.contains("we hope you") && !body.contains("an hour"), "{body}");
        assert!(why.contains("ask Ada"), "{why}");
    }

    #[test]
    fn the_from_address_may_have_a_name() {
        assert!("Periscope <noreply@example.com>".parse::<Mailbox>().is_ok());
        assert!("noreply@example.com".parse::<Mailbox>().is_ok());
        assert!("noreply".parse::<Mailbox>().is_err());
    }
}
