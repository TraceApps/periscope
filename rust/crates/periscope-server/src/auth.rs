//! Signing in. The first person to open a new server makes the admin
//! account; everyone signs in with a username and password after that,
//! which gets them a session cookie.
//!
//! The cookie is HttpOnly (no script reads it) and SameSite=Strict (no other
//! site's page sends it), and every change the API takes is JSON, which a
//! page on another site can't send here without asking first: together, no
//! other site can act as a signed-in person.

use std::sync::Arc;
use std::time::{Duration, Instant};

use argon2::password_hash::rand_core::OsRng;
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use axum::Json;
use axum::extract::{FromRequestParts, State};
use axum::http::request::Parts;
use axum::http::{HeaderMap, HeaderValue, StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::guard::Guess;

const COOKIE: &str = "periscope_session";
/// How long a sign-in lasts without being used.
pub(crate) const SESSION_DAYS: i64 = 30;
/// Wrong passwords for a username from one address before that address is
/// held off it for a minute.
const TRIES: u32 = 5;
/// Wrong passwords for a username from everywhere together before it's held
/// off for everyone for a minute: high enough that someone can't keep a
/// person out of their own account with a handful of wrong tries a minute
/// (which five, counted by username alone, allowed), low enough to slow a
/// guesser who comes from many addresses.
const TRIES_ALL: u32 = 30;

/// The keys a sign-in's wrong tries are counted under: the username from
/// this address, and the username from anywhere.
fn hold_keys(username: &str, ip: &ClientIp) -> (String, String) {
    let user = username.trim().to_lowercase();
    (format!("{user}\n{}", ip.0.as_deref().unwrap_or("")), user)
}

/// Whether a count of wrong tries, as kept, still holds: [most] or more
/// within the last minute.
fn holds(kept: Option<&(u32, Instant)>, most: u32) -> bool {
    kept.is_some_and(|(n, at)| *n >= most && at.elapsed() < Duration::from_secs(60))
}

/// An error as the API answers it: a status and a sentence for a person.
#[derive(Debug)]
pub struct ApiError(pub StatusCode, pub String);

impl ApiError {
    pub fn new(status: StatusCode, message: impl Into<String>) -> Self {
        Self(status, message.into())
    }
}

impl<E: Into<anyhow::Error>> From<E> for ApiError {
    fn from(e: E) -> Self {
        let e = e.into();
        crate::log_line!("error: {e:#}");
        Self(StatusCode::INTERNAL_SERVER_ERROR, "Something went wrong on the server.".into())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

pub type ApiResult<T> = Result<T, ApiError>;

/// Someone signed in.
#[derive(Debug, Clone, Serialize)]
pub struct User {
    pub id: i64,
    pub name: String,
    pub username: String,
    pub role: String,
    /// Two-step verification is on for them.
    pub two_step: bool,
}

impl User {
    pub fn admin(&self) -> bool {
        self.role == "admin"
    }
}

pub fn now() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// [path] if it's a page on this server to go back to after signing in
/// ("/connect/7?invite=..."): a path from its root, never another site
/// ("//elsewhere", "/\\elsewhere", "https:..."), with nothing a header could
/// be split on. design/return-path-cases.json; the web console's
/// return-path.js is the same.
pub fn local_path(path: &str) -> Option<String> {
    let ok = path.starts_with('/')
        && !path.starts_with("//")
        && path.len() <= 1024
        && !path.chars().any(|c| c == '\\' || c.is_control());
    ok.then(|| path.to_owned())
}

/// Random letters and digits, for tokens.
pub fn token(bytes: usize) -> String {
    let mut b = vec![0u8; bytes];
    getrandom::getrandom(&mut b).expect("the system has no randomness");
    b.iter().map(|x| format!("{x:02x}")).collect()
}

pub(crate) fn hash(password: &str) -> anyhow::Result<String> {
    let salt = SaltString::generate(&mut OsRng);
    Ok(argon2::Argon2::default()
        .hash_password(password.as_bytes(), &salt)
        .map_err(|e| anyhow::anyhow!("{e}"))?
        .to_string())
}

/// A hash to check against when there's no such user.
fn dummy_hash() -> &'static str {
    static HASH: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    HASH.get_or_init(|| hash("no such user, no such password").unwrap_or_default())
}

pub(crate) fn matches(password: &str, stored: &str) -> bool {
    PasswordHash::new(stored)
        .map(|h| argon2::Argon2::default().verify_password(password.as_bytes(), &h).is_ok())
        .unwrap_or(false)
}

pub(crate) fn session_cookie(app: &App, token: &str, max_age: i64) -> HeaderValue {
    let secure = if app.secure { "; Secure" } else { "" };
    HeaderValue::from_str(&format!(
        "{COOKIE}={token}; Path=/; HttpOnly; SameSite=Strict; Max-Age={max_age}{secure}"
    ))
    .expect("a valid cookie")
}

/// The session a request carries: the browser's cookie, or the app's
/// `Authorization: Bearer` token.
pub(crate) fn cookie_token(headers: &HeaderMap) -> Option<String> {
    if let Some(bearer) = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
    {
        return Some(bearer.trim().to_owned());
    }
    headers
        .get_all(header::COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(';'))
        .find_map(|c| c.trim().strip_prefix(&format!("{COOKIE}=")).map(str::to_owned))
}

/// How a session is kept: its token's hash, so the database alone signs
/// nobody in.
pub(crate) fn stored(token: &str) -> String {
    crate::devices::secret_hash(token)
}

/// A new session for [user], made from [from] (signed_in.rs): its token.
pub(crate) fn start_session(app: &App, user: i64, from: &crate::signed_in::From) -> anyhow::Result<String> {
    let token = token(32);
    app.db.lock().unwrap().execute(
        "INSERT INTO sessions (token, user_id, expires, created, used, address, client, system, app)
         VALUES (?1, ?2, ?3, ?4, ?4, ?5, ?6, ?7, ?8)",
        params![stored(&token), user, now() + SESSION_DAYS * 86_400, now(), from.address, from.client, from.system, from.app],
    )?;
    Ok(token)
}

impl FromRequestParts<Arc<App>> for User {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, app: &Arc<App>) -> Result<Self, Self::Rejection> {
        let signed_out = || ApiError::new(StatusCode::UNAUTHORIZED, "Sign in first.");
        let token = stored(&cookie_token(&parts.headers).ok_or_else(signed_out)?);
        let Ok(ip) = ClientIp::from_request_parts(parts, app).await;
        let db = app.db.lock().unwrap();
        let user = db
            .query_row(
                "SELECT u.id, u.name, u.username, u.role, u.totp_secret IS NOT NULL FROM sessions s
                 JOIN users u ON u.id = s.user_id WHERE s.token = ?1 AND s.expires > ?2",
                params![token, now()],
                |r| {
                    Ok(User {
                        id: r.get(0)?,
                        name: r.get(1)?,
                        username: r.get(2)?,
                        role: r.get(3)?,
                        two_step: r.get(4)?,
                    })
                },
            )
            .optional()?
            .ok_or_else(signed_out)?;
        // Used: good for another stretch from now, and when and where from
        // is kept for Signed-In Devices.
        db.execute(
            "UPDATE sessions SET expires = ?1, used = ?3, address = COALESCE(?4, address) WHERE token = ?2",
            params![now() + SESSION_DAYS * 86_400, token, now(), ip.0],
        )?;
        db.execute("UPDATE users SET last_active = ?1 WHERE id = ?2", params![now(), user.id])?;
        Ok(user)
    }
}

/// Whether the server still needs its first account.
pub async fn setup_needed(State(app): State<Arc<App>>) -> ApiResult<Json<serde_json::Value>> {
    let db = app.db.lock().unwrap();
    let users: i64 = db.query_row("SELECT COUNT(*) FROM users", [], |r| r.get(0))?;
    // The server's name, for the sign-in page (and the app), and how strong
    // a new password must be, for the pages that set one.
    Ok(Json(json!({
        "needed": users == 0,
        "name": crate::settings::name(&db),
        "strong_passwords": crate::settings::strong_passwords(&db),
    })))
}

#[derive(Deserialize)]
pub struct Setup {
    name: String,
    username: String,
    password: String,
    /// The code in the server's log (see App::setup_code).
    #[serde(default)]
    code: String,
    /// From the Periscope app: the session comes back as a token.
    #[serde(default)]
    app: bool,
}

/// The strength a Strong policy asks for: zxcvbn's 3, "safely unguessable"
/// (the web page's meter says Strong), as NoteTrace has it.
pub(crate) const STRONG_SCORE: u8 = 3;

pub(crate) fn check_new(name: &str, username: &str, password: &str, strong: bool) -> ApiResult<()> {
    if name.trim().is_empty() || username.trim().is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name and a username, please."));
    }
    if name.trim().chars().count() > 80 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That name is too long."));
    }
    let username = username.trim();
    if username.chars().count() > 40 || username.chars().any(char::is_whitespace) {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "A username is one word, up to 40 characters.",
        ));
    }
    check_password(password, &[name.trim(), username], strong)
}

/// At least 10 characters; with a Strong policy (settings.rs), hard to guess
/// too, and nothing like the person's own name or username ([mine]).
pub(crate) fn check_password(password: &str, mine: &[&str], strong: bool) -> ApiResult<()> {
    if password.chars().count() < 10 {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "A password needs at least 10 characters.",
        ));
    }
    if strong {
        let words = own_words(mine);
        let words: Vec<&str> = words.iter().map(String::as_str).collect();
        let entropy = zxcvbn::zxcvbn(password, &words);
        if u8::from(entropy.score()) < STRONG_SCORE {
            let why = entropy
                .feedback()
                .and_then(|f| f.warning())
                .map(|w| format!(" {}.", w.to_string().trim_end_matches('.')))
                .unwrap_or_default();
            return Err(ApiError::new(
                StatusCode::BAD_REQUEST,
                format!("That password is too easy to guess.{why} Try a longer one, or a few unrelated words."),
            ));
        }
    }
    Ok(())
}

/// Each word of a person's name or username on its own ("Jodie Rivera" is
/// "jodie" and "rivera"), as zxcvbn matches whole words.
fn own_words(mine: &[&str]) -> Vec<String> {
    mine.iter()
        .flat_map(|m| m.split(|c: char| !c.is_alphanumeric()))
        .filter(|w| w.chars().count() >= 3)
        .map(str::to_lowercase)
        .collect()
}

#[derive(Deserialize)]
pub struct StrengthAsk {
    password: String,
    /// The name and username beside it, which a password shouldn't echo.
    #[serde(default)]
    mine: Vec<String>,
    /// A reset link's token: its person's name and username count too, as
    /// they do when the link is used.
    #[serde(default)]
    token: Option<String>,
}

/// How hard a password being typed is to guess, judged as the Strong policy
/// judges it ([check_password]), for the app's meter (the web console's
/// estimates in the browser with the same zxcvbn): the score (0 to 4), what
/// to do about it, and whether this server asks for Strong. Anyone may ask,
/// as setting up, accepting an invite and resetting come before signing in;
/// nothing is kept or logged, and the input is capped so it stays cheap.
pub async fn password_strength(
    State(app): State<Arc<App>>,
    ip: ClientIp,
    user: Result<User, ApiError>,
    Json(a): Json<StrengthAsk>,
) -> ApiResult<Json<Value>> {
    app.limits.spend(&ip, Guess::Strength)?;
    // zxcvbn reads only the first 100 characters anyway.
    let password: String = a.password.chars().take(128).collect();
    let mut mine: Vec<String> = a.mine.iter().take(6).map(|m| m.chars().take(80).collect()).collect();
    let required = {
        let db = app.db.lock().unwrap();
        // Signed in (changing one's own): one's own name and username, as
        // the server has them now.
        if let Ok(u) = &user {
            mine.push(u.name.clone());
            mine.push(u.username.clone());
        }
        // A reset link's person, as using the link checks.
        if let Some(t) = a.token.as_deref().filter(|t| !t.is_empty()) {
            let person: Option<(String, String)> = db
                .query_row(
                    "SELECT u.name, u.username FROM invites i JOIN users u ON u.id = i.user_id WHERE i.token = ?1",
                    params![t],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .optional()?;
            if let Some((name, username)) = person {
                mine.push(name);
                mine.push(username);
            }
        }
        // The first account has no policy over it yet (see setup).
        let any: bool = db.query_row("SELECT EXISTS (SELECT 1 FROM users)", [], |r| r.get(0))?;
        any && crate::settings::strong_passwords(&db)
    };
    // Off the async threads: a long, patterned password takes zxcvbn a few
    // milliseconds.
    let judged = tokio::task::spawn_blocking(move || {
        let mine: Vec<&str> = mine.iter().map(String::as_str).collect();
        strength(&password, &mine, required)
    })
    .await
    .map_err(|_| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, "Couldn't judge that password."))?;
    Ok(Json(judged))
}

/// The meter's answer for [password]: zxcvbn's score and advice, and `ok`,
/// whether the server would take it ([check_password], length included).
fn strength(password: &str, mine: &[&str], required: bool) -> Value {
    let ok = check_password(password, mine, required).is_ok();
    if password.is_empty() {
        return json!({ "score": 0, "warning": "", "suggestions": [], "required": required, "strong": STRONG_SCORE, "ok": ok });
    }
    let words = own_words(mine);
    let words: Vec<&str> = words.iter().map(String::as_str).collect();
    let entropy = zxcvbn::zxcvbn(password, &words);
    let feedback = entropy.feedback();
    json!({
        "score": u8::from(entropy.score()),
        "warning": feedback.and_then(|f| f.warning()).map(|w| w.to_string()).unwrap_or_default(),
        "suggestions": feedback.map(|f| f.suggestions().iter().map(|s| s.to_string()).collect::<Vec<_>>()).unwrap_or_default(),
        "required": required,
        "strong": STRONG_SCORE,
        "ok": ok,
    })
}

/// The first account, an admin; refused once there is one.
pub async fn setup(State(app): State<Arc<App>>, ip: ClientIp, headers: HeaderMap, Json(s): Json<Setup>) -> ApiResult<Response> {
    app.limits.check(&ip, Guess::Code)?;
    {
        let code = app.setup_code.lock().unwrap();
        let typed = s.code.trim().to_uppercase();
        if code.as_deref().is_some_and(|c| c != typed) {
            app.limits.failed(&ip, Guess::Code);
            return Err(ApiError::new(
                StatusCode::FORBIDDEN,
                "That setup code isn't right. It's in the server's log.",
            ));
        }
    }
    // No policy yet: the admin chooses one once there's an admin.
    check_new(&s.name, &s.username, &s.password, false)?;
    let password = hash(&s.password)?;
    let id = {
        let db = app.db.lock().unwrap();
        let users: i64 = db.query_row("SELECT COUNT(*) FROM users", [], |r| r.get(0))?;
        if users > 0 {
            return Err(ApiError::new(StatusCode::CONFLICT, "This server is set up already."));
        }
        db.execute(
            "INSERT INTO users (name, username, password, role, created) VALUES (?1, ?2, ?3, 'admin', ?4)",
            params![s.name.trim(), s.username.trim(), password, now()],
        )?;
        let id = db.last_insert_rowid();
        activity::record(&db, Actor::Named(id, s.name.trim()), "setup", None, json!({}), &ip);
        id
    };
    // Set up: the code is done with.
    *app.setup_code.lock().unwrap() = None;
    let token = start_session(&app, id, &crate::signed_in::From::of(&headers, &ip))?;
    if s.app {
        return Ok(Json(json!({ "ok": true, "token": token })).into_response());
    }
    let cookie = session_cookie(&app, &token, SESSION_DAYS * 86_400);
    Ok(([(header::SET_COOKIE, cookie)], Json(json!({ "ok": true }))).into_response())
}

#[derive(Deserialize)]
pub struct Login {
    username: String,
    password: String,
    /// Signing in from the Periscope app: the session comes back as a
    /// token, which it sends as `Authorization: Bearer`, not as a cookie.
    #[serde(default)]
    app: bool,
    /// With two-step verification on: the authenticator's code, or a
    /// recovery code. Asked for once the password is right.
    #[serde(default)]
    code: Option<String>,
}

pub async fn login(State(app): State<Arc<App>>, ip: ClientIp, headers: HeaderMap, Json(l): Json<Login>) -> ApiResult<Response> {
    // An admin may have turned passwords off, once a provider is working.
    if !crate::oidc::password_login(&app) {
        return Err(ApiError::new(
            StatusCode::FORBIDDEN,
            "Passwords are turned off here. Sign in with one of the buttons.",
        ));
    }
    let (key, key_all) = hold_keys(&l.username, &ip);
    let held = {
        let failures = app.failures.lock().unwrap();
        holds(failures.get(&key), TRIES) || holds(failures.get(&key_all), TRIES_ALL)
    };
    app.limits.check(&ip, Guess::SignIn)?;
    if held {
        return Err(ApiError::new(
            StatusCode::TOO_MANY_REQUESTS,
            "Too many tries. Wait a minute, then try again.",
        ));
    }
    let found: Option<(i64, String, String)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT id, password, name FROM users WHERE username = ?1",
            params![l.username.trim()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?;
    // As long without the username as with it: how long an answer takes
    // says nothing about who has an account.
    let ok = match &found {
        Some((_, hashed, _)) => matches(&l.password, hashed),
        None => {
            let _ = matches(&l.password, dummy_hash());
            false
        }
    };
    // The password's right: the second step, when it's on.
    let second = match &found {
        Some((id, _, _)) if ok => Some(crate::two_step::sign_in(&app.db.lock().unwrap(), *id, l.code.as_deref())?),
        _ => None,
    };
    if matches!(second, Some(crate::two_step::Second::Needed)) {
        return Ok((
            StatusCode::UNAUTHORIZED,
            Json(json!({ "error": "Enter the code from your authenticator app.", "two_step": true })),
        )
            .into_response());
    }
    let wrong_code = matches!(second, Some(crate::two_step::Second::Wrong));
    let recovery = matches!(second, Some(crate::two_step::Second::Passed { recovery: true }));
    let Some((id, _, name)) = found.filter(|_| ok && !wrong_code) else {
        app.limits.failed(&ip, Guess::SignIn);
        activity::record(
            &app.db.lock().unwrap(),
            Actor::Nobody,
            "sign_in_failed",
            None,
            json!({
                "username": l.username.trim().chars().take(60).collect::<String>(),
                "code": wrong_code,
            }),
            &ip,
        );
        let mut failures = app.failures.lock().unwrap();
        for key in [key, key_all] {
            let entry = failures.entry(key).or_insert((0, Instant::now()));
            if entry.1.elapsed() > Duration::from_secs(60) {
                *entry = (0, Instant::now());
            }
            entry.0 += 1;
        }
        if wrong_code {
            return Ok((
                StatusCode::UNAUTHORIZED,
                Json(json!({ "error": "That code isn't right. Try the newest one.", "two_step": true })),
            )
                .into_response());
        }
        return Err(ApiError::new(
            StatusCode::UNAUTHORIZED,
            "That username and password don't match.",
        ));
    };
    // Their own slate is clean; the count across everyone runs out by itself
    // (or a right guess among wrong ones would wipe it for the guesser).
    app.failures.lock().unwrap().remove(&key);
    let token = start_session(&app, id, &crate::signed_in::From::of(&headers, &ip))?;
    activity::record(
        &app.db.lock().unwrap(),
        Actor::Named(id, &name),
        "sign_in",
        None,
        if recovery { json!({ "app": l.app, "recovery_code": true }) } else { json!({ "app": l.app }) },
        &ip,
    );
    if l.app {
        return Ok(Json(json!({ "ok": true, "token": token })).into_response());
    }
    let cookie = session_cookie(&app, &token, SESSION_DAYS * 86_400);
    Ok(([(header::SET_COOKIE, cookie)], Json(json!({ "ok": true }))).into_response())
}

pub async fn logout(
    State(app): State<Arc<App>>,
    user: Result<User, ApiError>,
    ip: ClientIp,
    headers: HeaderMap,
) -> ApiResult<Response> {
    if let Ok(u) = &user {
        activity::record(&app.db.lock().unwrap(), Actor::User(u), "sign_out", None, json!({}), &ip);
    }
    if let Some(token) = cookie_token(&headers) {
        app.db
            .lock()
            .unwrap()
            .execute("DELETE FROM sessions WHERE token = ?1", params![stored(&token)])?;
        crate::signed_in::gone(&app, &[stored(&token)]);
    }
    Ok(([(header::SET_COOKIE, session_cookie(&app, "", 0))], Json(json!({ "ok": true }))).into_response())
}

pub async fn me(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    let mut v = serde_json::to_value(&user)?;
    // For everyone's About (the web console is the server's, so its version too).
    v["server_version"] = json!(env!("CARGO_PKG_VERSION"));
    // When their own picture was set (pictures.rs), if they have one.
    v["picture"] = json!(crate::pictures::person_picture(&app.db.lock().unwrap(), user.id));
    if user.two_step {
        v["recovery_codes_left"] = json!(crate::two_step::codes_left(&app.db.lock().unwrap(), user.id));
    }
    Ok(Json(v))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_strong_policy_turns_away_guessable_passwords() {
        // Long enough, but a pattern and a word.
        assert!(check_password("password12345", &[], true).is_err());
        // Built from the person's own name: each of its words counts.
        assert!(check_password("riverajodie", &["Jodie Rivera", "jrivera"], true).is_err());
        // Unrelated words, long.
        assert!(check_password("velvet-harbor-cactus-lamp", &[], true).is_ok());
        // Standard: length only.
        assert!(check_password("password12345", &[], false).is_ok());
        assert!(check_password("short", &[], false).is_err());
    }

    #[test]
    fn a_password_is_kept_hashed_and_checked() {
        let h = hash("a good long password").unwrap();
        assert!(!h.contains("good"));
        assert!(matches("a good long password", &h));
        assert!(!matches("wrong", &h));
    }

    #[test]
    fn signing_in_goes_back_only_to_a_page_here() {
        let cases: serde_json::Value = serde_json::from_str(include_str!("../../../../design/return-path-cases.json")).unwrap();
        for c in cases["cases"].as_array().unwrap() {
            assert_eq!(local_path(c[0].as_str().unwrap()).as_deref(), c[1].as_str(), "{}", c[0]);
        }
    }

    #[test]
    fn the_session_is_read_from_its_cookie_among_others() {
        let mut h = HeaderMap::new();
        h.insert(header::COOKIE, HeaderValue::from_static("theme=dark; periscope_session=abc123; x=1"));
        assert_eq!(cookie_token(&h).as_deref(), Some("abc123"));
    }
}

#[cfg(test)]
mod strength_tests {
    #[test]
    fn wrong_tries_from_one_place_dont_keep_the_person_out_from_another() {
        let here = ClientIp(Some("203.0.113.7".to_owned()));
        let there = ClientIp(Some("198.51.100.4".to_owned()));
        let (mine, all) = hold_keys(" Alex ", &here);
        let (theirs, all_too) = hold_keys("alex", &there);
        // Counted apart by address, together by username.
        assert_ne!(mine, theirs);
        assert_eq!(all, all_too);
        let now = Instant::now();
        // Five wrong from there hold that address off the name...
        assert!(holds(Some(&(TRIES, now)), TRIES));
        // ...and nobody else: the count for everyone is far from its limit.
        assert!(!holds(Some(&(TRIES, now)), TRIES_ALL));
        assert!(!holds(None, TRIES));
        assert!(holds(Some(&(TRIES_ALL, now)), TRIES_ALL));
    }

    use super::*;

    #[test]
    fn the_meter_judges_as_the_policy_does() {
        let weak = strength("password123", &[], true);
        assert!(weak["score"].as_u64().unwrap() < u64::from(STRONG_SCORE));
        assert!(check_password("password123", &[], true).is_err());
        let good = strength("copper harbor lantern ninety", &[], true);
        assert!(good["score"].as_u64().unwrap() >= u64::from(STRONG_SCORE));
        assert!(check_password("copper harbor lantern ninety", &[], true).is_ok());
        assert_eq!(good["required"], true);
        // One's own name counts against it, as on the server.
        let mine = strength("quornbury12", &["Zaphkiel Quornbury", "zaph"], true);
        let other = strength("quornbury12", &[], true);
        assert!(mine["score"].as_u64().unwrap() < other["score"].as_u64().unwrap());
        assert_eq!(mine["ok"], false);
        assert_eq!(strength("", &[], false)["score"], 0);
        // ok is the server's whole check: a strong 9 characters is still short.
        let short = strength("Zq8#vLp2!", &[], false);
        assert_eq!(short["ok"], false);
        assert_eq!(strength("copper harbor lantern ninety", &[], true)["ok"], true);
    }
}
