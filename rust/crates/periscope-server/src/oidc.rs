//! Signing in with a single sign-on provider (OpenID Connect): Authentik,
//! Authelia, Keycloak, Pocket ID, Google, Auth0, or any other that speaks
//! it. An admin adds providers (Settings), people see a button for each on
//! the sign-in page, and the apps use the same flow through the system
//! browser (periscope://oidc-callback/).
//!
//! How someone is found when they come back from the provider (a provider
//! being asked for who they are, never trusted for what they may do):
//!
//! 1. The provider's account was linked to a person before (from Account,
//!    or the first time through): that person.
//! 2. The provider says the address is verified, the provider is set to
//!    link by email, and exactly one person here has that address: they're
//!    linked, and in.
//! 3. The provider is set to add new people (off unless it's asked for):
//!    a new member (or an admin, see below) with no password, signing in
//!    by this provider only.
//!
//! Otherwise nobody gets in. A provider can promote to admin by a claim
//! (groups contains periscope-admins, say) but never demotes: the last
//! admin can't be locked out by the provider changing its mind.
//!
//! Two-step verification here is for passwords; with a provider, it's the
//! provider's to ask for. Password sign-in can be turned off once a
//! provider is working (PERISCOPE_PASSWORD_LOGIN=on turns it back on, for
//! when the provider is the thing that's broken).

use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use axum::Json;
use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Redirect, Response};
use openidconnect::core::{CoreAuthPrompt, CoreClient, CoreProviderMetadata, CoreResponseType};
use openidconnect::{
    AuthenticationFlow, AuthorizationCode, ClientId, ClientSecret, CsrfToken, IssuerUrl, Nonce,
    PkceCodeChallenge, PkceCodeVerifier, RedirectUrl, Scope, TokenResponse,
};
use rusqlite::{OptionalExtension, Row, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, SESSION_DAYS, User, now, session_cookie, start_session, token as random_token};
use base64::Engine;
use openidconnect::OAuth2TokenResponse;
use sha2::{Digest, Sha256};
use crate::devices::base_url;
use crate::guard::Guess;

/// Where the apps are sent back to, with the session's token.
const APP_RETURN: &str = "periscope://oidc-callback/";

/// How long someone has at the provider to sign in.
const PENDING_FOR: Duration = Duration::from_secs(600);

/// A provider an admin added.
#[derive(Clone)]
struct Provider {
    id: i64,
    name: String,
    issuer: String,
    client_id: String,
    client_secret: String,
    scopes: String,
    link_by_email: bool,
    auto_register: bool,
    admin_claim: String,
    admin_value: String,
    enabled: bool,
    /// Described by the environment, so Settings only shows it.
    from_env: bool,
}

const COLS: &str =
    "id, name, issuer, client_id, client_secret, scopes, link_by_email, auto_register, admin_claim, admin_value, enabled, from_env";

fn read(r: &Row) -> rusqlite::Result<Provider> {
    Ok(Provider {
        id: r.get(0)?,
        name: r.get(1)?,
        issuer: r.get(2)?,
        client_id: r.get(3)?,
        client_secret: r.get(4)?,
        scopes: r.get(5)?,
        link_by_email: r.get(6)?,
        auto_register: r.get(7)?,
        admin_claim: r.get(8)?,
        admin_value: r.get(9)?,
        enabled: r.get(10)?,
        from_env: r.get(11)?,
    })
}

fn load(app: &App, id: i64) -> Option<Provider> {
    app.db
        .lock()
        .unwrap()
        .query_row(&format!("SELECT {COLS} FROM oidc_providers WHERE id = ?1"), params![id], read)
        .optional()
        .ok()
        .flatten()
}

/// A sign-in under way at a provider: who it's for, and what the callback
/// must prove (the PKCE verifier and the nonce are secrets; only this
/// server knows them).
struct Pending {
    provider: i64,
    verifier: String,
    nonce: String,
    /// For an app, back to its own address with a one-time code: its
    /// periscope:// link, or a port on this computer's own loopback (a
    /// desktop app listening for it). Nowhere else.
    app: bool,
    ret: Option<String>,
    /// The app's SHA-256 (base64url) of a secret only it holds: the session
    /// comes back as a one-time code that only the secret redeems (see
    /// [redeem]), never as the session itself (any app can claim the
    /// periscope:// link). An app sign-in without one is refused.
    challenge: Option<String>,
    /// Adding this provider to someone already signed in.
    link: Option<i64>,
    /// Signing in again as someone already signed in, to prove it's them
    /// (Set a Password): the person, and the stored hash of the session
    /// that's then [fresh].
    reauth: Option<(i64, String)>,
    /// Where a browser goes once signed in: Account ("/account"), the page
    /// it was on (an invite it opened signed out; [crate::auth::local_path]),
    /// or the start page (None).
    to: Option<String>,
    /// For a browser: the value of the [BROWSER_COOKIE] set when it started.
    /// The callback only counts in the browser that started it, so a start
    /// link sent to someone else (whose browser, signed in at the provider,
    /// comes straight back) signs nobody in, adds nothing and makes no
    /// session fresh.
    browser: Option<String>,
    at: Instant,
}

/// The cookie that ties a browser's sign-in at a provider to that browser
/// (see [Pending::browser]). Lax, so it comes back with the provider's
/// redirect (the session's own cookie is Strict and doesn't).
const BROWSER_COOKIE: &str = "periscope_sso";

fn browser_cookie(app: &App, value: &str, max_age: u64) -> axum::http::HeaderValue {
    let secure = if app.secure { "; Secure" } else { "" };
    axum::http::HeaderValue::from_str(&format!("{BROWSER_COOKIE}={value}; Path=/auth/oidc; HttpOnly; SameSite=Lax; Max-Age={max_age}{secure}"))
        .expect("a valid cookie")
}

fn browser_of(headers: &HeaderMap) -> Option<String> {
    headers
        .get_all(header::COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(';'))
        .find_map(|c| c.trim().strip_prefix(&format!("{BROWSER_COOKIE}=")).map(str::to_owned))
}

/// How long after signing in (or in again) a session may do what needs a
/// fresh sign-in: setting a password on an account that has none.
pub(crate) const FRESH_FOR: Duration = Duration::from_secs(600);

/// Sessions whose person signed in again at their provider, and when.
fn confirmed() -> &'static Mutex<HashMap<String, Instant>> {
    static CONFIRMED: OnceLock<Mutex<HashMap<String, Instant>>> = OnceLock::new();
    CONFIRMED.get_or_init(Mutex::default)
}

/// Whether the session [stored] (its hash) signed in, or in again at its
/// provider, in the last [FRESH_FOR].
pub(crate) fn fresh(db: &rusqlite::Connection, stored: &str) -> bool {
    let mut all = confirmed().lock().unwrap();
    all.retain(|_, at| at.elapsed() < FRESH_FOR);
    if all.contains_key(stored) {
        return true;
    }
    db.query_row("SELECT created FROM sessions WHERE token = ?1", params![stored], |r| r.get::<_, Option<i64>>(0))
        .ok()
        .flatten()
        .is_some_and(|created| now() - created < FRESH_FOR.as_secs() as i64)
}

fn pending() -> &'static Mutex<HashMap<String, Pending>> {
    static PENDING: OnceLock<Mutex<HashMap<String, Pending>>> = OnceLock::new();
    PENDING.get_or_init(Mutex::default)
}

/// A signed-in app can't hand its session to the browser, so it asks for a
/// ticket: good once, for two minutes, for adding a sign-in method to that
/// one person (/auth/oidc/{id}/start?link=1&ticket=...).
/// -> (the person, the stored hash of the session that asked, when).
type Tickets = Mutex<HashMap<String, (i64, String, Instant)>>;

fn tickets() -> &'static Tickets {
    static TICKETS: OnceLock<Tickets> = OnceLock::new();
    TICKETS.get_or_init(Mutex::default)
}

/// What an app's one-time code stands for.
#[derive(Clone, Debug, PartialEq)]
enum Handoff {
    /// A new session (its token), from signing in.
    Session(String),
    /// Signing in again (Sign In Again with): the stored hash of the app's
    /// session, made [fresh] when the app redeems the code.
    Fresh(String),
}

/// Sign-ins waiting for the app that started them to collect them:
/// one-time code -> (what it stands for, the app's challenge, when).
type Handoffs = Mutex<HashMap<String, (Handoff, String, Instant)>>;

fn handoffs() -> &'static Handoffs {
    static HANDOFFS: OnceLock<Handoffs> = OnceLock::new();
    HANDOFFS.get_or_init(Mutex::default)
}

const HANDOFF_FOR: Duration = Duration::from_secs(120);

/// A challenge an app may send: base64url of a SHA-256, unpadded.
fn challenge_ok(c: &str) -> bool {
    c.len() == 43 && c.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn challenge_of(verifier: &str) -> String {
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()))
}

#[derive(Deserialize)]
pub struct Redeem {
    code: String,
    verifier: String,
}

/// The app swaps the one-time code from its link, and the secret whose
/// SHA-256 it sent when it started, for its session. The link can reach
/// another app on the phone (anything can claim periscope://); the secret
/// can't.
/// The same for signing in again: the code makes the app's session fresh,
/// only for the app holding the secret (a reauth start link sent to
/// someone else comes back to their device, without it).
pub async fn redeem(State(app): State<Arc<App>>, headers: HeaderMap, ip: ClientIp, Json(r): Json<Redeem>) -> ApiResult<Json<Value>> {
    match redeemed(&r)? {
        Handoff::Session(token) => {
            // Made in the system browser, the app's from here: Signed-In
            // Devices names the app, not the browser it went through.
            crate::signed_in::taken_by(&app, &token, &crate::signed_in::From::of(&headers, &ip));
            Ok(Json(json!({ "token": token })))
        }
        Handoff::Fresh(session) => {
            confirmed().lock().unwrap().insert(session, Instant::now());
            Ok(Json(json!({ "confirmed": true })))
        }
    }
}

/// What a one-time code stands for, given to whoever holds the secret it
/// was started with; the code is used up either way.
fn redeemed(r: &Redeem) -> ApiResult<Handoff> {
    let found = {
        let mut all = handoffs().lock().unwrap();
        all.retain(|_, (_, _, at)| at.elapsed() < HANDOFF_FOR);
        all.remove(&r.code)
    };
    match found {
        Some((handoff, challenge, _)) if challenge_of(&r.verifier) == challenge => Ok(handoff),
        _ => Err(ApiError::new(StatusCode::BAD_REQUEST, "That sign-in ran out. Try again.")),
    }
}

pub async fn link_ticket(user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    let ticket = crate::auth::token(24);
    let session = crate::auth::cookie_token(&headers).map(|t| crate::auth::stored(&t)).unwrap_or_default();
    let mut all = tickets().lock().unwrap();
    all.retain(|_, (_, _, at)| at.elapsed() < Duration::from_secs(120));
    all.insert(ticket.clone(), (user.id, session, Instant::now()));
    Ok(Json(json!({ "ticket": ticket })))
}

fn http() -> anyhow::Result<openidconnect::reqwest::Client> {
    Ok(openidconnect::reqwest::ClientBuilder::new()
        // A provider that redirects its token endpoint is an attack, not a setup.
        .redirect(openidconnect::reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(15))
        .build()?)
}

/// A provider's details, found by asking it (discovery). The issuer it
/// names must match the address exactly, trailing slash and all: Authentik
/// (https://host/application/o/<slug>/) and Auth0 (https://tenant/) end in
/// one, most others don't. Asked as typed first, then with the slash the
/// other way, so either form works (and addresses saved before this, with
/// the slash taken off, keep working).
async fn discover(issuer: &str, http: &openidconnect::reqwest::Client) -> anyhow::Result<CoreProviderMetadata> {
    match CoreProviderMetadata::discover_async(IssuerUrl::new(issuer.to_owned())?, http).await {
        Ok(found) => Ok(found),
        Err(first) => {
            let other = match issuer.strip_suffix('/') {
                Some(bare) => bare.to_owned(),
                None => format!("{issuer}/"),
            };
            match CoreProviderMetadata::discover_async(IssuerUrl::new(other)?, http).await {
                Ok(found) => Ok(found),
                Err(_) => Err(first.into()),
            }
        }
    }
}

/// The client for [provider]: its details found by asking it (discovery).
macro_rules! client {
    ($p:expr, $redirect:expr, $http:expr) => {{
        let metadata = discover(&$p.issuer, $http).await?;
        CoreClient::from_provider_metadata(
            metadata,
            ClientId::new($p.client_id.clone()),
            Some(ClientSecret::new($p.client_secret.clone())),
        )
        .set_redirect_uri(RedirectUrl::new($redirect.clone())?)
    }};
}

fn admin_only(user: &User) -> ApiResult<()> {
    if user.admin() {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."))
    }
}

/// What PERISCOPE_PASSWORD_LOGIN says: Some(true) for on, Some(false) for
/// off, None when it doesn't.
pub(crate) fn password_env() -> Option<bool> {
    match std::env::var("PERISCOPE_PASSWORD_LOGIN").ok()?.trim().to_lowercase().as_str() {
        "on" | "true" | "1" | "yes" => Some(true),
        "off" | "false" | "0" | "no" => Some(false),
        _ => None,
    }
}

/// Whether passwords may be used to sign in: on unless an admin turned
/// them off, or PERISCOPE_PASSWORD_LOGIN says. The environment wins, but
/// "off" only counts once an admin has linked a provider to sign in by: it
/// can't lock everyone out.
pub fn password_login(app: &App) -> bool {
    password_login_in(&app.db.lock().unwrap())
}

/// [password_login], with the database at hand.
pub(crate) fn password_login_in(db: &rusqlite::Connection) -> bool {
    let providers: i64 = db
        .query_row("SELECT COUNT(*) FROM oidc_providers WHERE enabled = 1", [], |r| r.get(0))
        .unwrap_or(0);
    // An admin who can get in by a provider: without one, turning
    // passwords off would lock everyone out.
    let admin_linked: i64 = db
        .query_row(
            "SELECT COUNT(*) FROM oidc_links l JOIN users u ON u.id = l.user_id JOIN oidc_providers p ON p.id = l.provider_id
             WHERE u.role = 'admin' AND p.enabled = 1",
            [],
            |r| r.get(0),
        )
        .unwrap_or(0);
    match password_env() {
        Some(true) => return true,
        Some(false) => return providers == 0 || admin_linked == 0,
        None => {}
    }
    // Turned off in Settings: the same rule as the environment's "off", so
    // disabling the provider an admin signs in by can't leave nobody a way in.
    let off = db
        .query_row("SELECT value FROM settings WHERE key = 'password_login'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .is_some_and(|v| v == "off");
    !off || providers == 0 || admin_linked == 0
}

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().map(|v| v.trim().to_owned()).filter(|v| !v.is_empty())
}

fn env_flag(name: &str, default: bool) -> bool {
    match env(name).map(|v| v.to_lowercase()).as_deref() {
        Some("1" | "true" | "yes" | "on") => true,
        Some("0" | "false" | "no" | "off") => false,
        _ => default,
    }
}

/// The provider the environment describes: PERISCOPE_OIDC_ISSUER,
/// _CLIENT_ID and _CLIENT_SECRET (or _CLIENT_SECRET_FILE, for a Docker
/// secret) are all it needs; _NAME, _SCOPES, _LINK_BY_EMAIL (on),
/// _AUTO_REGISTER (off), _ADMIN_CLAIM and _ADMIN_VALUE are optional.
fn env_provider() -> Option<Provider> {
    let secret = env("PERISCOPE_OIDC_CLIENT_SECRET").or_else(|| {
        env("PERISCOPE_OIDC_CLIENT_SECRET_FILE").and_then(|f| std::fs::read_to_string(f).ok()).map(|s| s.trim().to_owned())
    })?;
    Some(Provider {
        id: 0,
        name: env("PERISCOPE_OIDC_NAME").unwrap_or_else(|| "Single Sign-On".to_owned()).chars().take(40).collect(),
        issuer: env("PERISCOPE_OIDC_ISSUER")?,
        client_id: env("PERISCOPE_OIDC_CLIENT_ID")?,
        client_secret: secret,
        scopes: env("PERISCOPE_OIDC_SCOPES").unwrap_or_else(default_scopes),
        link_by_email: env_flag("PERISCOPE_OIDC_LINK_BY_EMAIL", true),
        auto_register: env_flag("PERISCOPE_OIDC_AUTO_REGISTER", false),
        admin_claim: env("PERISCOPE_OIDC_ADMIN_CLAIM").unwrap_or_default(),
        admin_value: env("PERISCOPE_OIDC_ADMIN_VALUE").unwrap_or_default(),
        enabled: true,
        from_env: true,
    })
}

/// On every start: the environment's provider is written as it describes
/// (people already linked to it stay linked). With the variables gone, it
/// stays as an ordinary provider an admin can change.
pub fn seed_from_env(db: &rusqlite::Connection) {
    let Some(p) = env_provider() else {
        let _ = db.execute("UPDATE oidc_providers SET from_env = 0 WHERE from_env = 1", []);
        return;
    };
    let existing: Option<i64> =
        db.query_row("SELECT id FROM oidc_providers WHERE from_env = 1", [], |r| r.get(0)).optional().ok().flatten();
    let done = match existing {
        Some(id) => db.execute(
            "UPDATE oidc_providers SET name = ?1, issuer = ?2, client_id = ?3, client_secret = ?4, scopes = ?5, link_by_email = ?6,
                 auto_register = ?7, admin_claim = ?8, admin_value = ?9, enabled = 1 WHERE id = ?10",
            params![p.name, p.issuer, p.client_id, p.client_secret, p.scopes, p.link_by_email, p.auto_register, p.admin_claim, p.admin_value, id],
        ),
        None => db.execute(
            "INSERT INTO oidc_providers (name, issuer, client_id, client_secret, scopes, link_by_email, auto_register, admin_claim, admin_value, enabled, from_env, created)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 1, 1, ?10)",
            params![p.name, p.issuer, p.client_id, p.client_secret, p.scopes, p.link_by_email, p.auto_register, p.admin_claim, p.admin_value, now()],
        ),
    };
    match done {
        Ok(_) => crate::log_line!("Single sign-on: {} ({}), from the environment", p.name, p.issuer),
        Err(e) => crate::log_line!("Single sign-on from the environment didn't save: {e}"),
    }
}

/// Which bundled logo (web/public/sso, the app's assets/sso) a provider gets,
/// from its name and address; none for one that isn't known.
pub fn logo_for(name: &str, issuer: &str) -> Option<&'static str> {
    let text = format!("{name} {issuer}").to_lowercase();
    [
        ("authentik", "authentik"),
        ("authelia", "authelia"),
        ("keycloak", "keycloak"),
        ("pocket", "pocket-id"),
        ("auth0", "auth0"),
        ("google", "google"),
    ]
    .iter()
    .find(|(key, _)| text.contains(key))
    .map(|(_, logo)| *logo)
}

/// What the sign-in page needs, before anyone is signed in: the buttons,
/// and whether the password form shows.
pub async fn providers_public(State(app): State<Arc<App>>) -> ApiResult<Json<Value>> {
    let list: Vec<Value> = {
        let db = app.db.lock().unwrap();
        db.prepare("SELECT id, name, issuer FROM oidc_providers WHERE enabled = 1 ORDER BY name COLLATE NOCASE")?
            .query_map([], |r| {
                let name: String = r.get(1)?;
                let issuer: String = r.get(2)?;
                Ok(json!({ "id": r.get::<_, i64>(0)?, "name": name, "logo": logo_for(&name, &issuer) }))
            })?
            .collect::<Result<Vec<_>, _>>()?
    };
    Ok(Json(json!({
        "providers": list,
        "password_login": password_login(&app),
        // Email is set up, so "Forgot password?" can send a link.
        "can_reset": crate::email::enabled(&app),
    })))
}

fn redirect_url(app: &App, headers: &HeaderMap) -> String {
    format!("{}/auth/oidc/callback", base_url(app, headers))
}

/// Back to the sign-in page (or the app) saying what went wrong.
fn failed(app: bool, ret: Option<&str>, message: &str) -> Response {
    let to = if app {
        format!("{}{}error={}", ret.unwrap_or(APP_RETURN), if ret.is_some_and(|r| r.contains('?')) { "&" } else { "?" }, encode(message))
    } else {
        format!("/?sso_error={}", encode(message))
    };
    Redirect::to(&to).into_response()
}

/// Percent-encoded, for a query.
pub(crate) fn encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

#[derive(Deserialize)]
pub struct StartQuery {
    #[serde(default)]
    app: Option<String>,
    /// Where an app asks to be sent back (see [return_ok]).
    #[serde(default, rename = "return")]
    ret: Option<String>,
    #[serde(default)]
    link: Option<String>,
    /// From [link_ticket]: who is adding it, when the browser has no session.
    #[serde(default)]
    ticket: Option<String>,
    /// See [Pending::challenge].
    #[serde(default)]
    challenge: Option<String>,
    /// "1": sign in again, to prove it's you (see [Pending::reauth]).
    #[serde(default)]
    reauth: Option<String>,
    /// "account": a browser comes back to Account; a path on this server
    /// ("/connect/7?invite=..."): back to it (see [crate::auth::local_path]).
    #[serde(default)]
    next: Option<String>,
}

/// Sends the browser to the provider to sign in (or, with ?link=1 and a
/// signed-in person, to add it to them).
pub async fn start(
    State(app): State<Arc<App>>,
    Path(id): Path<i64>,
    Query(q): Query<StartQuery>,
    user: Result<User, ApiError>,
    headers: HeaderMap,
    ip: ClientIp,
) -> Response {
    let for_app = q.app.as_deref() == Some("1");
    // Where an app is sent back to, worked out first, so every error below
    // reaches it too (a desktop app waits on its own loopback port, not on
    // the periscope:// link).
    let ret = q.ret.clone().filter(|r| for_app && return_ok(r));
    if for_app && q.ret.is_some() && ret.is_none() {
        return failed(for_app, None, "That isn't somewhere the app can be sent back to.");
    }
    if app.limits.check(&ip, Guess::SignIn).is_err() {
        return failed(for_app, ret.as_deref(), "Too many tries. Wait a minute, then try again.");
    }
    let Some(p) = load(&app, id).filter(|p| p.enabled) else {
        return failed(for_app, ret.as_deref(), "That sign-in isn't set up.");
    };
    let reauth = q.reauth.as_deref() == Some("1");
    let (link, again) = if q.link.as_deref() == Some("1") || reauth {
        // A ticket, when there is one, decides who it's for: never fall back
        // to whoever this browser happens to be signed in as.
        let who = match &q.ticket {
            Some(t) => match tickets().lock().unwrap().remove(t).filter(|(_, _, at)| at.elapsed() < Duration::from_secs(120)) {
                Some((uid, session, _)) => (uid, session),
                None => return failed(for_app, ret.as_deref(), "That ran out. Try adding it again."),
            },
            None => match &user {
                Ok(u) => (u.id, crate::auth::cookie_token(&headers).map(|t| crate::auth::stored(&t)).unwrap_or_default()),
                Err(_) => return failed(for_app, ret.as_deref(), "Sign in first, to add another way to."),
            },
        };
        if reauth { (None, Some(who)) } else { (Some(who.0), None) }
    } else {
        (None, None)
    };
    let to = match q.next.as_deref() {
        Some("account") => Some("/account".to_owned()),
        Some(path) => crate::auth::local_path(path),
        None => None,
    };
    let challenge = q.challenge.clone().filter(|c| for_app && challenge_ok(c));
    // The app's sign-in, and its signing in again, come back as a code only
    // its secret redeems; without one the session would go back in the link
    // itself, or a session be made fresh by whoever's device the link
    // reached. (Adding a method has a challenge too: [ask_link] wants it.)
    if for_app && link.is_none() && challenge.is_none() {
        return failed(for_app, ret.as_deref(), "Update the Periscope app to sign in this way.");
    }
    // A browser's is tied to that browser.
    let browser = (!for_app).then(|| random_token(24));
    let redirect = redirect_url(&app, &headers);
    match begin(&p, &redirect, for_app, ret.clone(), challenge, link, again, to, browser.clone()).await {
        Ok(url) => {
            let mut response = Redirect::to(&url).into_response();
            if let Some(b) = &browser {
                response.headers_mut().append(header::SET_COOKIE, browser_cookie(&app, b, PENDING_FOR.as_secs()));
            }
            response
        }
        Err(e) => {
            crate::log_line!("sso: couldn't start {}: {e:#}", p.name);
            failed(for_app, ret.as_deref(), &format!("{} didn't answer. An admin can check its address in Server > Sign-In.", p.name))
        }
    }
}

/// Where an app may be sent back to: its own link, or a loopback address
/// (this computer's own, so a code can't be sent anywhere else).
fn return_ok(ret: &str) -> bool {
    if ret.starts_with(APP_RETURN) {
        return true;
    }
    let Some(rest) = ret.strip_prefix("http://") else { return false };
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    let (name, port) = match host.rsplit_once(':') {
        Some((n, p)) => (n, p),
        None => return false,
    };
    matches!(name, "127.0.0.1" | "localhost" | "[::1]") && port.parse::<u16>().is_ok_and(|p| p >= 1024)
}

async fn begin(
    p: &Provider,
    redirect: &String,
    app: bool,
    ret: Option<String>,
    app_challenge: Option<String>,
    link: Option<i64>,
    reauth: Option<(i64, String)>,
    to: Option<String>,
    browser: Option<String>,
) -> anyhow::Result<String> {
    let http = http()?;
    let client = client!(p, redirect, &http);
    let (challenge, verifier) = PkceCodeChallenge::new_random_sha256();
    let mut request = client
        .authorize_url(AuthenticationFlow::<CoreResponseType>::AuthorizationCode, CsrfToken::new_random, Nonce::new_random)
        .set_pkce_challenge(challenge);
    for scope in p.scopes.split_whitespace().filter(|s| *s != "openid") {
        request = request.add_scope(Scope::new(scope.to_owned()));
    }
    // Signing in again means signing in, not the provider waving its own
    // session through.
    if reauth.is_some() {
        request = request.add_prompt(CoreAuthPrompt::Login);
    }
    let (url, state, nonce) = request.url();
    let mut waiting = pending().lock().unwrap();
    // The ones nobody came back from, gone.
    waiting.retain(|_, w| w.at.elapsed() < PENDING_FOR);
    waiting.insert(
        state.secret().clone(),
        Pending {
            provider: p.id,
            verifier: verifier.secret().clone(),
            nonce: nonce.secret().clone(),
            app,
            ret,
            challenge: app_challenge,
            link,
            reauth,
            to,
            browser,
            at: Instant::now(),
        },
    );
    Ok(url.to_string())
}

#[derive(Deserialize)]
pub struct CallbackQuery {
    #[serde(default)]
    code: Option<String>,
    #[serde(default)]
    state: Option<String>,
    #[serde(default)]
    error: Option<String>,
    #[serde(default)]
    error_description: Option<String>,
}

/// What the provider said about whoever signed in there.
struct Who {
    subject: String,
    email: Option<String>,
    email_verified: bool,
    name: Option<String>,
    username: Option<String>,
    /// The ID token's claims as sent, for the admin claim (it's been
    /// verified by then).
    claims: Value,
}

pub async fn callback(
    State(app): State<Arc<App>>,
    Query(q): Query<CallbackQuery>,
    headers: HeaderMap,
    ip: ClientIp,
) -> Response {
    let mut response = came_back(&app, q, &headers, &ip).await;
    // The browser's tie to this sign-in is used up, whatever happened.
    if browser_of(&headers).is_some() {
        response.headers_mut().append(header::SET_COOKIE, browser_cookie(&app, "", 0));
    }
    response
}

async fn came_back(app: &Arc<App>, q: CallbackQuery, headers: &HeaderMap, ip: &ClientIp) -> Response {
    let (app, headers, ip) = (app.as_ref(), headers, ip);
    let Some(state) = q.state.clone() else {
        return failed(false, None, "That sign-in didn't come from here.");
    };
    // Used once, whatever happens.
    let Some(wait) = pending().lock().unwrap().remove(&state).filter(|w| w.at.elapsed() < PENDING_FOR) else {
        return failed(false, None, "That sign-in ran out. Try again.");
    };
    let for_app = wait.app;
    let ret = wait.ret.as_deref();
    // A browser's must come back to the browser it started in.
    if let Some(started) = &wait.browser
        && browser_of(headers).as_deref() != Some(started.as_str())
    {
        crate::log_line!("sso: a sign-in came back to a browser that didn't start it");
        let message = "That sign-in was started in another browser. Start it again here.";
        return if wait.reauth.is_some() || wait.link.is_some() {
            Redirect::to(&format!("/account?sso_error={}", encode(message))).into_response()
        } else {
            failed(false, None, message)
        };
    }
    if app.limits.check(&ip, Guess::SignIn).is_err() {
        return failed(for_app, ret, "Too many tries. Wait a minute, then try again.");
    }
    if let Some(error) = &q.error {
        let why = q.error_description.clone().unwrap_or_else(|| error.clone());
        return failed(for_app, ret, &format!("The provider said no: {why}"));
    }
    let (Some(code), Some(p)) = (q.code.clone(), load(&app, wait.provider).filter(|p| p.enabled)) else {
        return failed(for_app, ret, "That sign-in isn't set up.");
    };
    let redirect = redirect_url(&app, &headers);
    let who = match exchange(&p, &redirect, code, &wait).await {
        Ok(w) => w,
        Err(e) => {
            crate::log_line!("sso: {} sign-in failed: {e:#}", p.name);
            app.limits.failed(&ip, Guess::SignIn);
            return failed(for_app, ret, &format!("{} sign-in didn't check out.", p.name));
        }
    };

    // Signing in again, to prove it's them: the provider's account must be
    // theirs here; their session is then fresh for a while.
    if let Some((uid, session)) = &wait.reauth {
        let back = for_app.then(|| ret.unwrap_or(APP_RETURN));
        if !signs_in_as(&app.db.lock().unwrap(), p.id, &who.subject, *uid) {
            let message = format!("That {} account isn't the one you sign in with here.", p.name);
            return match back {
                Some(back) => back_with(back, &format!("error={}", encode(&message))),
                None => Redirect::to(&format!("/account?sso_error={}", encode(&message))).into_response(),
            };
        }
        return match (back, &wait.challenge) {
            // The app's: fresh only once it redeems the code with its
            // secret (start refuses an app's without a challenge).
            (Some(back), Some(challenge)) => {
                let code = random_token(32);
                handoffs().lock().unwrap().insert(code.clone(), (Handoff::Fresh(session.clone()), challenge.clone(), Instant::now()));
                back_with(back, &format!("code={code}"))
            }
            (Some(back), None) => back_with(back, &format!("error={}", encode("Update the Periscope app to sign in this way."))),
            // A browser's came back to the browser that started it (checked
            // above), the one with this session.
            (None, _) => {
                confirmed().lock().unwrap().insert(session.clone(), Instant::now());
                Redirect::to("/account?confirmed=1").into_response()
            }
        };
    }
    // Adding it to someone signed in already: asked first, by them.
    if let Some(uid) = wait.link {
        return ask_link(app, &p, uid, &who, for_app.then(|| ret.unwrap_or(APP_RETURN)), wait.challenge.clone());
    }
    let (uid, name, how) = match resolve(app, &p, &who, ip) {
        Ok(found) => found,
        Err(message) => {
            activity::record(
                &app.db.lock().unwrap(),
                Actor::Nobody,
                "sign_in_failed",
                None,
                json!({ "sso": p.name, "username": who.username.clone().or(who.email.clone()).unwrap_or_default().chars().take(60).collect::<String>() }),
                &ip,
            );
            return failed(for_app, ret, &message);
        }
    };
    // Only with the app's challenge (start refuses one without): never a
    // session in the link itself.
    if for_app && wait.challenge.is_none() {
        return failed(for_app, ret, "Update the Periscope app to sign in this way.");
    }
    let token = match start_session(app, uid, &crate::signed_in::From::of(headers, ip)) {
        Ok(t) => t,
        Err(e) => {
            crate::log_line!("sso: no session: {e:#}");
            return failed(for_app, ret, "Couldn't sign you in.");
        }
    };
    activity::record(
        &app.db.lock().unwrap(),
        Actor::Named(uid, &name),
        "sign_in",
        None,
        json!({ "app": for_app, "sso": p.name, "how": how }),
        &ip,
    );
    if for_app {
        let back = ret.unwrap_or(APP_RETURN);
        let join = if back.contains('?') { '&' } else { '?' };
        let Some(challenge) = wait.challenge.clone() else {
            return failed(for_app, ret, "Update the Periscope app to sign in this way.");
        };
        let code = random_token(32);
        handoffs().lock().unwrap().insert(code.clone(), (Handoff::Session(token), challenge, Instant::now()));
        return Redirect::to(&format!("{back}{join}code={code}")).into_response();
    }
    let mut response = Redirect::to(wait.to.as_deref().unwrap_or("/")).into_response();
    response
        .headers_mut()
        .insert(header::SET_COOKIE, session_cookie(app, &token, SESSION_DAYS * 86_400));
    response
}

/// Whether [subject] at [provider] is how [uid] signs in here (signing in
/// again must be as the same person, not any account at the provider).
fn signs_in_as(db: &rusqlite::Connection, provider: i64, subject: &str, uid: i64) -> bool {
    db.query_row("SELECT user_id FROM oidc_links WHERE provider_id = ?1 AND subject = ?2", params![provider, subject], |r| r.get::<_, i64>(0))
        .optional()
        .ok()
        .flatten()
        == Some(uid)
}

/// The code traded for a signed ID token, which the library checks (its
/// signature against the provider's keys, who it's for, that it's not
/// expired, and the nonce this server made).
async fn exchange(p: &Provider, redirect: &String, code: String, wait: &Pending) -> anyhow::Result<Who> {
    let http = http()?;
    let client = client!(p, redirect, &http);
    let tokens = client
        .exchange_code(AuthorizationCode::new(code))?
        .set_pkce_verifier(PkceCodeVerifier::new(wait.verifier.clone()))
        .request_async(&http)
        .await?;
    let id_token = tokens.id_token().ok_or_else(|| anyhow::anyhow!("no ID token"))?;
    let nonce = Nonce::new(wait.nonce.clone());
    let claims = id_token.claims(&client.id_token_verifier(), &nonce)?;
    let mut who = Who {
        subject: claims.subject().as_str().to_owned(),
        email: claims.email().map(|e| e.as_str().to_owned()).filter(|e| !e.is_empty()),
        email_verified: claims.email_verified().unwrap_or(false),
        name: claims.name().and_then(|n| n.get(None)).map(|n| n.as_str().to_owned()),
        username: claims.preferred_username().map(|u| u.as_str().to_owned()),
        claims: payload(&id_token.to_string()),
    };
    // Some providers keep email, names and groups out of the ID token and
    // only give them from userinfo (Authelia 4.39 and later, by default).
    // Fill in what the ID token lacks; it wins where both say something,
    // and userinfo only counts when it's about the same person.
    let had_verified = claims.email_verified().is_some();
    if let Ok(info) = userinfo(p, &http, tokens.access_token().secret()).await
        && info["sub"].as_str() == Some(who.subject.as_str())
    {
        let text = |k: &str| info[k].as_str().map(str::to_owned).filter(|v| !v.is_empty());
        if who.email.is_none() {
            who.email = text("email");
        }
        if !had_verified {
            who.email_verified = info["email_verified"].as_bool().unwrap_or(false);
        }
        if who.name.is_none() {
            who.name = text("name");
        }
        if who.username.is_none() {
            who.username = text("preferred_username");
        }
        if let (Value::Object(have), Value::Object(more)) = (&mut who.claims, info) {
            for (k, v) in more {
                have.entry(k).or_insert(v);
            }
        }
    }
    Ok(who)
}

/// The provider's userinfo for [access_token], as JSON (nothing if it has
/// no such endpoint, or answers with something else).
async fn userinfo(p: &Provider, http: &openidconnect::reqwest::Client, access_token: &str) -> anyhow::Result<Value> {
    let metadata = discover(&p.issuer, http).await?;
    let url = metadata.userinfo_endpoint().ok_or_else(|| anyhow::anyhow!("no userinfo endpoint"))?;
    let body = http.get(url.url().as_str()).bearer_auth(access_token).send().await?.error_for_status()?.bytes().await?;
    Ok(serde_json::from_slice(&body)?)
}

/// A JWT's claims, read (not checked: the library already did).
fn payload(jwt: &str) -> Value {
    jwt.split('.')
        .nth(1)
        .and_then(b64url)
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or(Value::Null)
}

fn b64url(s: &str) -> Option<Vec<u8>> {
    let (mut out, mut acc, mut bits) = (Vec::new(), 0u32, 0u32);
    for c in s.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'-' | b'+' => 62,
            b'_' | b'/' => 63,
            b'=' => continue,
            _ => return None,
        };
        acc = (acc << 6) | u32::from(v);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
            acc &= (1 << bits) - 1;
        }
    }
    Some(out)
}

/// Whether claim [name] is [want], or a list with it in.
fn has_claim(claims: &Value, name: &str, want: &str) -> bool {
    match &claims[name] {
        Value::String(s) => s == want,
        Value::Array(list) => list.iter().any(|v| v.as_str() == Some(want)),
        _ => false,
    }
}

/// A username from what the provider gave: letters, digits, dots, dashes
/// and underscores, lowercase.
fn username_from(who: &Who) -> String {
    let raw = who
        .username
        .clone()
        .or_else(|| who.email.as_ref().map(|e| e.split('@').next().unwrap_or(e).to_owned()))
        .unwrap_or_else(|| format!("user-{}", who.subject.chars().take(8).collect::<String>()));
    let clean: String = raw
        .to_lowercase()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') { c } else { '-' })
        .take(32)
        .collect();
    if clean.trim_matches('-').is_empty() { "user".to_owned() } else { clean }
}

/// Who signed in here: the person, their name, and how they were found.
fn resolve(app: &App, p: &Provider, who: &Who, ip: &ClientIp) -> Result<(i64, String, &'static str), String> {
    resolve_in(&app.db.lock().unwrap(), p, who, ip)
}

fn resolve_in(db: &rusqlite::Connection, p: &Provider, who: &Who, ip: &ClientIp) -> Result<(i64, String, &'static str), String> {
    let sql_err = |e: rusqlite::Error| {
        crate::log_line!("sso: {e}");
        "Couldn't sign you in.".to_owned()
    };
    // Promote by a claim, never demote.
    // Someone becoming an admin on a provider's word is in Activity like
    // any other change of role, naming the provider.
    let promote = |id: i64, name: &str| {
        if !p.admin_claim.is_empty()
            && has_claim(&who.claims, &p.admin_claim, &p.admin_value)
            && db.execute("UPDATE users SET role = 'admin' WHERE id = ?1 AND role != 'admin'", params![id]).unwrap_or(0) > 0
        {
            activity::record(
                db,
                Actor::Named(id, name),
                "role_changed",
                None,
                json!({ "person": name, "person_id": id, "role": "admin", "from": "member", "sso": p.name }),
                ip,
            );
        }
    };
    // 1. Linked before.
    let linked: Option<(i64, String)> = db
        .query_row(
            "SELECT u.id, u.name FROM oidc_links l JOIN users u ON u.id = l.user_id WHERE l.provider_id = ?1 AND l.subject = ?2",
            params![p.id, who.subject],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()
        .map_err(sql_err)?;
    if let Some((id, name)) = linked {
        promote(id, &name);
        return Ok((id, name, "linked"));
    }
    // 2. A verified address that's one person's here, and proven theirs (a
    // provider vouched for it): an address someone only typed in Account
    // could be anybody's, and would hand its real owner's sign-in to them.
    if p.link_by_email
        && who.email_verified
        && let Some(email) = &who.email
    {
        let matching: Vec<(i64, String)> = db
            .prepare("SELECT id, name FROM users WHERE email = ?1 COLLATE NOCASE AND email_proven = 1")
            .map_err(sql_err)?
            .query_map(params![email], |r| Ok((r.get(0)?, r.get(1)?)))
            .map_err(sql_err)?
            .collect::<Result<_, _>>()
            .map_err(sql_err)?;
        if let [(id, name)] = matching.as_slice() {
            db.execute(
                "INSERT OR IGNORE INTO oidc_links (provider_id, subject, user_id, email) VALUES (?1, ?2, ?3, ?4)",
                params![p.id, who.subject, id, email],
            )
            .map_err(sql_err)?;
            promote(*id, name);
            return Ok((*id, name.clone(), "email"));
        }
    }
    // 3. A new person, if this provider is let add them: never the first
    // account, which is the admin's, made at setup with the code in the log
    // (or whoever the provider's door was open to would own the server).
    // An address someone here already has, that couldn't be linked to them
    // above (the provider didn't say it's verified, which is Authentik's
    // default since 2025.10, or linking by email is off): never a second
    // account with it. They add the provider from Account instead.
    if let Some(email) = &who.email {
        let taken: i64 = db
            .query_row("SELECT COUNT(*) FROM users WHERE email = ?1 COLLATE NOCASE", params![email], |r| r.get(0))
            .map_err(sql_err)?;
        if taken > 0 {
            return Err(format!(
                "Someone here already has the address your {} account uses. Sign in the usual way, then add {} from Account.",
                p.name, p.name
            ));
        }
    }
    if p.auto_register {
        let admins: i64 = db
            .query_row("SELECT COUNT(*) FROM users WHERE role = 'admin'", [], |r| r.get(0))
            .map_err(sql_err)?;
        if admins == 0 {
            return Err("This server isn't set up yet. Open it, and finish setup with the code in its log, before anyone signs in by a provider.".to_owned());
        }
        let name = who
            .name
            .clone()
            .or_else(|| who.username.clone())
            .or_else(|| who.email.clone())
            .unwrap_or_else(|| "New Person".to_owned())
            .chars()
            .take(60)
            .collect::<String>();
        let base = username_from(who);
        let mut username = base.clone();
        let mut n = 2;
        while db
            .query_row("SELECT COUNT(*) FROM users WHERE username = ?1", params![username], |r| r.get::<_, i64>(0))
            .map_err(sql_err)?
            > 0
        {
            username = format!("{base}-{n}");
            n += 1;
        }
        let admin = !p.admin_claim.is_empty() && has_claim(&who.claims, &p.admin_claim, &p.admin_value);
        // Only an address the provider vouches for, or a later sign-in by
        // another provider could be linked here on its say-so.
        let email = who.email.clone().filter(|_| who.email_verified);
        db.execute(
            "INSERT INTO users (name, username, password, role, created, email, email_proven) VALUES (?1, ?2, '', ?3, ?4, ?5, ?6)",
            params![name, username, if admin { "admin" } else { "member" }, now(), email, email.is_some()],
        )
        .map_err(sql_err)?;
        let id = db.last_insert_rowid();
        db.execute(
            "INSERT INTO oidc_links (provider_id, subject, user_id, email) VALUES (?1, ?2, ?3, ?4)",
            params![p.id, who.subject, id, who.email],
        )
        .map_err(sql_err)?;
        // A new person here, as one who took up an invite is.
        activity::record(
            db,
            Actor::Named(id, &name),
            "person_joined",
            None,
            json!({ "role": if admin { "admin" } else { "member" }, "sso": p.name }),
            ip,
        );
        return Ok((id, name, "new"));
    }
    Err(format!(
        "{} knows you, but nobody here is linked to that account. Ask an admin, or add it from Account after signing in another way.",
        p.name
    ))
}

/// A provider's account that came back for someone adding it, waiting for
/// them to say yes ([confirm_link]): nothing is linked on the way back
/// alone. A ticket's start link can be sent to someone else, whose browser,
/// signed in at the provider already, would come straight back; their
/// account must never end up on the sender's without a question, asked of
/// the person it's added to, in their own session (and, for the app, with
/// the secret it started with).
#[derive(Clone)]
struct LinkWait {
    uid: i64,
    provider: i64,
    subject: String,
    email: Option<String>,
    email_verified: bool,
    /// How the provider's account is named in the question: its email,
    /// username or name.
    account: String,
    /// The app's challenge (see [Pending::challenge]): the yes must come
    /// with its secret.
    challenge: Option<String>,
    at: Instant,
}

const LINK_WAIT_FOR: Duration = Duration::from_secs(300);

fn link_waits() -> &'static Mutex<HashMap<String, LinkWait>> {
    static WAITS: OnceLock<Mutex<HashMap<String, LinkWait>>> = OnceLock::new();
    WAITS.get_or_init(Mutex::default)
}

fn back_with(back: &str, query: &str) -> Response {
    Redirect::to(&format!("{back}{}{query}", if back.contains('?') { '&' } else { '?' })).into_response()
}

/// The provider came back for someone adding it: held for their yes.
/// [back] is where an app is sent (its own address), if it asked.
fn ask_link(app: &App, p: &Provider, uid: i64, who: &Who, back: Option<&str>, challenge: Option<String>) -> Response {
    let refuse = |message: &str| match back {
        Some(back) => back_with(back, &format!("error={}", encode(message))),
        None => Redirect::to(&format!("/account?sso_error={}", encode(message))).into_response(),
    };
    if linked_elsewhere(&app.db.lock().unwrap(), p.id, &who.subject, uid) {
        return refuse("That account is linked to someone else here.");
    }
    // An app from before the question can't answer it.
    if back.is_some() && challenge.is_none() {
        return refuse("Update the Periscope app to add a sign-in method.");
    }
    let account = [&who.email, &who.username, &who.name]
        .into_iter()
        .flatten()
        .find(|v| !v.trim().is_empty())
        .cloned()
        .unwrap_or_else(|| who.subject.chars().take(40).collect());
    let code = random_token(24);
    {
        let mut waits = link_waits().lock().unwrap();
        waits.retain(|_, w| w.at.elapsed() < LINK_WAIT_FOR);
        waits.insert(
            code.clone(),
            LinkWait {
                uid,
                provider: p.id,
                subject: who.subject.clone(),
                email: who.email.clone(),
                email_verified: who.email_verified,
                account: account.chars().take(120).collect(),
                challenge,
                at: Instant::now(),
            },
        );
    }
    match back {
        Some(back) => back_with(back, &format!("confirm={code}")),
        None => Redirect::to(&format!("/account?sso_confirm={code}")).into_response(),
    }
}

fn linked_elsewhere(db: &rusqlite::Connection, provider: i64, subject: &str, uid: i64) -> bool {
    db.query_row(
        "SELECT user_id FROM oidc_links WHERE provider_id = ?1 AND subject = ?2",
        params![provider, subject],
        |r| r.get::<_, i64>(0),
    )
    .optional()
    .ok()
    .flatten()
    .is_some_and(|o| o != uid)
}

/// The waiting account for [code], if it's [user]'s to answer: anyone
/// else, or a code that ran out, is told the same.
fn waiting_for(code: &str, user: &User, take: bool) -> ApiResult<LinkWait> {
    let gone = || ApiError::new(StatusCode::NOT_FOUND, "That ran out. Try adding it again.");
    let mut waits = link_waits().lock().unwrap();
    waits.retain(|_, w| w.at.elapsed() < LINK_WAIT_FOR);
    if waits.get(code).is_none_or(|w| w.uid != user.id) {
        return Err(gone());
    }
    let w = if take { waits.remove(code) } else { waits.get(code).cloned() };
    w.ok_or_else(gone)
}

/// What the question says: the provider, its account, and the Periscope
/// account it would be added to.
pub async fn link_question(State(app): State<Arc<App>>, user: User, Path(code): Path<String>) -> ApiResult<Json<Value>> {
    let w = waiting_for(&code, &user, false)?;
    let p = load(&app, w.provider).ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That sign-in isn't set up."))?;
    Ok(Json(json!({
        "provider": p.name,
        "logo": logo_for(&p.name, &p.issuer),
        "account": w.account,
        "name": user.name,
        "username": user.username,
    })))
}

#[derive(Deserialize, Default)]
pub struct LinkYes {
    #[serde(default)]
    verifier: Option<String>,
}

/// Yes: the provider's account is added to the person asking (the one it
/// was started for, in their own session; the app with its secret too).
pub async fn confirm_link(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(code): Path<String>,
    body: Option<Json<LinkYes>>,
) -> ApiResult<Json<Value>> {
    let w = waiting_for(&code, &user, true)?;
    if !answered_by(&w, body.as_ref().and_then(|b| b.verifier.as_deref())) {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That ran out. Try adding it again."));
    }
    let p = load(&app, w.provider).filter(|p| p.enabled).ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That sign-in isn't set up."))?;
    let db = app.db.lock().unwrap();
    link_now(&db, &p, &w, &ip).map_err(|m| ApiError::new(StatusCode::CONFLICT, m))?;
    Ok(Json(json!({ "ok": true, "provider": p.name })))
}

/// Whether a yes to [w] comes from where it was started: an app's carries
/// the secret it started with.
fn answered_by(w: &LinkWait, verifier: Option<&str>) -> bool {
    match &w.challenge {
        Some(challenge) => verifier.is_some_and(|v| &challenge_of(v) == challenge),
        None => true,
    }
}

/// No: nothing is added, and the code is gone.
pub async fn decline_link(user: User, Path(code): Path<String>) -> ApiResult<Json<Value>> {
    let _ = waiting_for(&code, &user, true);
    Ok(Json(json!({ "ok": true })))
}

/// The provider's account added to [w]'s person.
fn link_now(db: &rusqlite::Connection, p: &Provider, w: &LinkWait, ip: &ClientIp) -> Result<(), &'static str> {
    if linked_elsewhere(db, p.id, &w.subject, w.uid) {
        return Err("That account is linked to someone else here.");
    }
    db.execute(
        "INSERT OR REPLACE INTO oidc_links (provider_id, subject, user_id, email) VALUES (?1, ?2, ?3, ?4)",
        params![p.id, w.subject, w.uid, w.email],
    )
    .map_err(|e| {
        crate::log_line!("sso: link: {e}");
        "Couldn't add it."
    })?;
    // Added by the person themselves, signed in: an address this provider
    // vouches for that's the one on their account is now proven theirs.
    if w.email_verified && let Some(email) = &w.email {
        let _ = db.execute("UPDATE users SET email_proven = 1 WHERE id = ?1 AND email = ?2 COLLATE NOCASE", params![w.uid, email]);
    }
    let name: String = db.query_row("SELECT name FROM users WHERE id = ?1", params![w.uid], |r| r.get(0)).unwrap_or_default();
    activity::record(db, Actor::Named(w.uid, &name), "sso_linked", None, json!({ "sso": p.name }), ip);
    Ok(())
}

// What an admin sets up, in Settings.

fn shown(p: &Provider) -> Value {
    json!({
        "id": p.id,
        "name": p.name,
        "issuer": p.issuer,
        "logo": logo_for(&p.name, &p.issuer),
        "client_id": p.client_id,
        "secret_set": !p.client_secret.is_empty(),
        "scopes": p.scopes,
        "link_by_email": p.link_by_email,
        "auto_register": p.auto_register,
        "admin_claim": p.admin_claim,
        "admin_value": p.admin_value,
        "enabled": p.enabled,
        "locked": p.from_env,
    })
}

pub async fn list(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let providers: Vec<Value> = {
        let db = app.db.lock().unwrap();
        db.prepare(&format!("SELECT {COLS} FROM oidc_providers ORDER BY name COLLATE NOCASE"))?
            .query_map([], read)?
            .collect::<Result<Vec<_>, _>>()?
            .iter()
            .map(shown)
            .collect()
    };
    Ok(Json(json!({
        "providers": providers,
        // What each provider is told to send people back to.
        "redirect_url": redirect_url(&app, &headers),
        "password_login": password_login(&app),
        // The environment says, so the switch only shows it.
        "password_login_locked": password_env().is_some(),
    })))
}

#[derive(Deserialize)]
pub struct Edit {
    name: String,
    issuer: String,
    client_id: String,
    /// Empty on an edit: keep the one it has.
    #[serde(default)]
    client_secret: String,
    #[serde(default = "default_scopes")]
    scopes: String,
    #[serde(default = "yes")]
    link_by_email: bool,
    #[serde(default)]
    auto_register: bool,
    #[serde(default)]
    admin_claim: String,
    #[serde(default)]
    admin_value: String,
    #[serde(default = "yes")]
    enabled: bool,
}

fn default_scopes() -> String {
    "openid profile email".to_owned()
}

fn yes() -> bool {
    true
}

/// Checks and tidies what an admin typed, and that the provider answers.
async fn checked(app: &App, headers: &HeaderMap, e: &Edit, secret: &str, id: i64) -> ApiResult<Provider> {
    let bad = |m: &str| Err(ApiError::new(StatusCode::BAD_REQUEST, m));
    let name = e.name.trim().to_owned();
    let issuer = e.issuer.trim().to_owned();
    if name.is_empty() || name.chars().count() > 40 {
        return bad("The name on the button is 1 to 40 characters.");
    }
    if !(issuer.starts_with("https://") || issuer.starts_with("http://")) {
        return bad("The Issuer Address starts with https:// (or http:// on a private network).");
    }
    if e.client_id.trim().is_empty() || secret.is_empty() {
        return bad("A provider needs a Client ID and a Client Secret.");
    }
    if e.admin_claim.trim().is_empty() != e.admin_value.trim().is_empty() {
        return bad("Make Admins by Claim needs both the claim and When It Has, or neither.");
    }
    let p = Provider {
        id,
        name,
        issuer,
        client_id: e.client_id.trim().to_owned(),
        client_secret: secret.to_owned(),
        scopes: e.scopes.trim().to_owned(),
        link_by_email: e.link_by_email,
        auto_register: e.auto_register,
        admin_claim: e.admin_claim.trim().to_owned(),
        admin_value: e.admin_value.trim().to_owned(),
        enabled: e.enabled,
        from_env: false,
    };
    // It answers, and says what it should.
    let redirect = redirect_url(app, headers);
    let tried: anyhow::Result<()> = async {
        let http = http()?;
        let _ = client!(p, redirect, &http);
        Ok(())
    }
    .await;
    if let Err(err) = tried {
        crate::log_line!("sso: {} didn't check out: {err:#}", p.name);
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "The server couldn't reach that Issuer Address (it looks for /.well-known/openid-configuration there). Check the address, and that this server can reach it.",
        ));
    }
    Ok(p)
}

pub async fn add(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
    Json(e): Json<Edit>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let p = checked(&app, &headers, &e, e.client_secret.trim(), 0).await?;
    let db = app.db.lock().unwrap();
    db.execute(
        "INSERT INTO oidc_providers (name, issuer, client_id, client_secret, scopes, link_by_email, auto_register, admin_claim, admin_value, enabled, created)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
        params![p.name, p.issuer, p.client_id, p.client_secret, p.scopes, p.link_by_email, p.auto_register, p.admin_claim, p.admin_value, p.enabled, now()],
    )?;
    let id = db.last_insert_rowid();
    activity::record(&db, Actor::User(&user), "sso_provider_added", None, json!({ "sso": p.name }), &ip);
    Ok(Json(json!({ "ok": true, "id": id })))
}

pub async fn edit(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    headers: HeaderMap,
    Path(id): Path<i64>,
    Json(e): Json<Edit>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let current = load(&app, id).ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That provider isn't there."))?;
    if current.from_env {
        return Err(locked_error());
    }
    let secret = if e.client_secret.trim().is_empty() { current.client_secret.clone() } else { e.client_secret.trim().to_owned() };
    let p = checked(&app, &headers, &e, &secret, id).await?;
    let db = app.db.lock().unwrap();
    db.execute(
        "UPDATE oidc_providers SET name = ?1, issuer = ?2, client_id = ?3, client_secret = ?4, scopes = ?5, link_by_email = ?6,
             auto_register = ?7, admin_claim = ?8, admin_value = ?9, enabled = ?10 WHERE id = ?11",
        params![p.name, p.issuer, p.client_id, p.client_secret, p.scopes, p.link_by_email, p.auto_register, p.admin_claim, p.admin_value, p.enabled, id],
    )?;
    // Password sign-in can't stay off with no provider to use instead.
    drop(db);
    keep_a_way_in(&app);
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "sso_provider_changed", None, json!({ "sso": p.name }), &ip);
    Ok(Json(json!({ "ok": true })))
}

pub async fn remove(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    let found = load(&app, id).ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That provider isn't there."))?;
    if found.from_env {
        return Err(locked_error());
    }
    let name = found.name;
    app.db.lock().unwrap().execute("DELETE FROM oidc_providers WHERE id = ?1", params![id])?;
    keep_a_way_in(&app);
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "sso_provider_removed", None, json!({ "sso": name }), &ip);
    Ok(Json(json!({ "ok": true })))
}

fn locked_error() -> ApiError {
    ApiError::new(
        StatusCode::CONFLICT,
        "The server's environment sets this provider (PERISCOPE_OIDC_...), so it can't be changed here. Remove those variables to manage it here instead.",
    )
}

/// With no provider left to sign in by, passwords are back on.
fn keep_a_way_in(app: &App) {
    let db = app.db.lock().unwrap();
    let any: i64 = db.query_row("SELECT COUNT(*) FROM oidc_providers WHERE enabled = 1", [], |r| r.get(0)).unwrap_or(0);
    if any == 0 {
        let _ = db.execute("DELETE FROM settings WHERE key = 'password_login'", []);
    }
}

#[derive(Deserialize)]
pub struct PasswordLogin {
    on: bool,
}

pub async fn set_password_login(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(b): Json<PasswordLogin>,
) -> ApiResult<Json<Value>> {
    admin_only(&user)?;
    if password_env().is_some() {
        return Err(ApiError::new(StatusCode::CONFLICT, "The server's environment sets this (PERISCOPE_PASSWORD_LOGIN), so it can't be changed here."));
    }
    let db = app.db.lock().unwrap();
    if !b.on {
        let linked: i64 = db.query_row(
            "SELECT COUNT(*) FROM oidc_links l JOIN users u ON u.id = l.user_id JOIN oidc_providers p ON p.id = l.provider_id
             WHERE u.role = 'admin' AND p.enabled = 1",
            [],
            |r| r.get(0),
        )?;
        if linked == 0 {
            return Err(ApiError::new(
                StatusCode::CONFLICT,
                "An admin has to add a provider to their own account first (Account > Add, then the provider's name), so there's a way in with passwords off.",
            ));
        }
        db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES ('password_login', 'off')", [])?;
    } else {
        db.execute("DELETE FROM settings WHERE key = 'password_login'", [])?;
    }
    activity::record(&db, Actor::User(&user), if b.on { "password_login_on" } else { "password_login_off" }, None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

// What each person sees of it, in Account.

pub async fn mine(State(app): State<Arc<App>>, user: User, headers: HeaderMap) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let here = crate::auth::cookie_token(&headers).map(|t| crate::auth::stored(&t)).unwrap_or_default();
    let email: Option<String> = db.query_row("SELECT email FROM users WHERE id = ?1", params![user.id], |r| r.get(0))?;
    let has_password: bool = db.query_row("SELECT password != '' FROM users WHERE id = ?1", params![user.id], |r| r.get(0))?;
    let links: Vec<Value> = db
        .prepare(
            "SELECT p.id, p.name, l.email, p.issuer FROM oidc_links l JOIN oidc_providers p ON p.id = l.provider_id
             WHERE l.user_id = ?1 ORDER BY p.name COLLATE NOCASE",
        )?
        .query_map(params![user.id], |r| {
            let name: String = r.get(1)?;
            let issuer: String = r.get(3)?;
            Ok(json!({ "id": r.get::<_, i64>(0)?, "name": name, "email": r.get::<_, Option<String>>(2)?, "logo": logo_for(&name, &issuer) }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    let available: Vec<Value> = db
        .prepare("SELECT id, name, issuer FROM oidc_providers WHERE enabled = 1 ORDER BY name COLLATE NOCASE")?
        .query_map([], |r| {
            let name: String = r.get(1)?;
            let issuer: String = r.get(2)?;
            Ok(json!({ "id": r.get::<_, i64>(0)?, "name": name, "logo": logo_for(&name, &issuer) }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    // An account with no password may set one while its sign-in is fresh
    // (see [fresh]); otherwise it signs in again at its provider first.
    let fresh = !has_password && fresh(&db, &here);
    // Off, a password couldn't be used: Account says so instead of offering one.
    let password_login = password_login_in(&db);
    Ok(Json(json!({ "email": email, "has_password": has_password, "fresh": fresh, "password_login": password_login, "links": links, "available": available })))
}

#[derive(Deserialize)]
pub struct EmailBody {
    email: String,
    /// The account's password, which changing the address takes (see
    /// [set_email]); nothing from an account with none.
    #[serde(default)]
    password: String,
}

/// Said to an app or page from before the password was asked for.
const EMAIL_NEEDS_PASSWORD: &str = "Your password is needed to change your email address. If you weren't asked for it, update Periscope, or change the address in the web console.";

/// Your own email address, changed. Forgot Password mails a reset link to
/// it, so a sign-in alone can't move it (one left open somewhere, or stolen,
/// would become the whole account): it takes the account's password, or for
/// an account with none a fresh sign-in (see [fresh]), as its first password
/// does. A wrong password counts as a wrong sign-in from there, so a
/// borrowed session can't be used to guess it.
pub async fn set_email(State(app): State<Arc<App>>, user: User, headers: HeaderMap, ip: ClientIp, Json(b): Json<EmailBody>) -> ApiResult<Json<Value>> {
    let email = b.email.trim().to_owned();
    if !email.is_empty() && (!email.contains('@') || email.chars().count() > 120 || email.contains(char::is_whitespace)) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That doesn't look like an email address."));
    }
    app.limits.check(&ip, Guess::SignIn)?;
    let db = app.db.lock().unwrap();
    let (before, stored): (Option<String>, String) = db.query_row("SELECT email, password FROM users WHERE id = ?1", params![user.id], |r| Ok((r.get(0)?, r.get(1)?)))?;
    // Saved as it is: nothing changes, so nothing to prove.
    if before.as_deref().unwrap_or("").eq_ignore_ascii_case(&email) {
        return Ok(Json(json!({ "ok": true })));
    }
    if stored.is_empty() {
        let here = crate::auth::cookie_token(&headers).map(|t| crate::auth::stored(&t)).unwrap_or_default();
        if !fresh(&db, &here) {
            return Err(ApiError::new(
                StatusCode::FORBIDDEN,
                "Sign in again first: your email address can be changed for 10 minutes after signing in.",
            ));
        }
    } else if b.password.is_empty() {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, EMAIL_NEEDS_PASSWORD));
    } else if !crate::auth::matches(&b.password, &stored) {
        app.limits.failed(&ip, Guess::SignIn);
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Your password isn't right."));
    }
    if !email.is_empty() {
        let taken: i64 = db.query_row(
            "SELECT COUNT(*) FROM users WHERE email = ?1 COLLATE NOCASE AND id != ?2",
            params![email, user.id],
            |r| r.get(0),
        )?;
        if taken > 0 {
            return Err(ApiError::new(StatusCode::CONFLICT, "Somebody else here has that address."));
        }
    }
    // Typed, not proven: no provider links to it on its own say-so.
    db.execute(
        "UPDATE users SET email = ?1, email_proven = 0 WHERE id = ?2",
        params![if email.is_empty() { None } else { Some(email.clone()) }, user.id],
    )?;
    activity::record(&db, Actor::User(&user), "email_changed", None, json!({ "email": email, "from": before.unwrap_or_default() }), &ip);
    Ok(Json(json!({ "ok": true })))
}

pub async fn unlink(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(provider): Path<i64>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let has_password: bool = db.query_row("SELECT password != '' FROM users WHERE id = ?1", params![user.id], |r| r.get(0))?;
    let links: i64 = db.query_row("SELECT COUNT(*) FROM oidc_links WHERE user_id = ?1", params![user.id], |r| r.get(0))?;
    if !has_password && links <= 1 {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            "It's the only way you can sign in. Set a password first (Account > Password), or add another.",
        ));
    }
    db.execute("DELETE FROM oidc_links WHERE user_id = ?1 AND provider_id = ?2", params![user.id, provider])?;
    activity::record(&db, Actor::User(&user), "sso_unlinked", None, json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_typed_email_address_is_never_linked_to_on_a_providers_word() {
        let dir = std::env::temp_dir().join(format!("periscope-oidc-email-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        // The admin, with no address filled in, and a member who typed the
        // admin's work address as their own in Account.
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0)", []).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created, email) VALUES (2, 'Mallory', 'mallory', 'x', 'member', 0, 'alex@example.com')", []).unwrap();
        let p = Provider {
            id: 1, name: "Example ID".into(), issuer: String::new(), client_id: String::new(), client_secret: String::new(),
            scopes: String::new(), link_by_email: true, auto_register: false, admin_claim: "groups".into(), admin_value: "admins".into(),
            enabled: true, from_env: false,
        };
        db.execute("INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Example ID', 'https://id.example', 'c', 's', 0)", []).unwrap();
        let alex = Who {
            subject: "alex-at-idp".into(), email: Some("alex@example.com".into()), email_verified: true, name: None, username: None,
            claims: json!({ "groups": ["admins"] }),
        };
        // The real Alex signs in with the provider: not as Mallory, and
        // Mallory's account is not made an admin.
        assert!(resolve_in(&db, &p, &alex, &ClientIp::default()).is_err());
        let role: String = db.query_row("SELECT role FROM users WHERE id = 2", [], |r| r.get(0)).unwrap();
        assert_eq!(role, "member");
        assert_eq!(db.query_row("SELECT COUNT(*) FROM oidc_links", [], |r| r.get::<_, i64>(0)).unwrap(), 0);
        // An address a provider proved (as when that provider made the
        // account, or the person added it from Account) is linked to.
        db.execute("UPDATE users SET email = NULL WHERE id = 2", []).unwrap();
        db.execute("UPDATE users SET email = 'alex@example.com', email_proven = 1 WHERE id = 1", []).unwrap();
        assert_eq!(resolve_in(&db, &p, &alex, &ClientIp::default()).unwrap().0, 1);
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    /// A stolen session alone must not move the account's email address:
    /// Forgot Password would then mail the thief a reset link. It takes the
    /// password, and a wrong one counts as a wrong sign-in.
    #[tokio::test]
    async fn a_session_alone_never_changes_the_email_address() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-email-session-{}", std::process::id())));
        app.db.lock().unwrap().execute(
            "INSERT INTO users (id, name, username, password, role, created, email) VALUES (1, 'Sam', 'sam', ?1, 'admin', 0, 'sam@example.test')",
            params![crate::auth::hash("a long enough password").unwrap()],
        ).unwrap();
        let sam = || User { id: 1, name: "Sam".into(), username: "sam".into(), role: "admin".into(), two_step: false };
        let put = |body: Value| {
            let app = app.clone();
            async move { set_email(State(app), sam(), HeaderMap::new(), ClientIp(Some("192.0.2.7".into())), Json(serde_json::from_value(body).unwrap())).await }
        };
        let email = || -> String { app.db.lock().unwrap().query_row("SELECT email FROM users WHERE id = 1", [], |r| r.get(0)).unwrap() };
        // As an app from before this sends it, and as the thief would.
        let Err(ApiError(status, said)) = put(json!({ "email": "thief@example.test" })).await else { panic!("changed with no password") };
        assert_eq!((status, said.as_str()), (StatusCode::BAD_REQUEST, EMAIL_NEEDS_PASSWORD));
        let Err(ApiError(status, said)) = put(json!({ "email": "thief@example.test", "password": "a guess" })).await else { panic!("changed with a wrong password") };
        assert_eq!((status, said.as_str()), (StatusCode::BAD_REQUEST, "Your password isn't right."));
        assert_eq!(email(), "sam@example.test");
        assert_eq!(app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'email_changed'", [], |r| r.get::<_, i64>(0)).unwrap(), 0);
        // Saved as it is: nothing to prove, nothing changed.
        assert!(put(json!({ "email": "Sam@Example.test" })).await.is_ok());
        assert_eq!(email(), "sam@example.test");
        // With the password: changed, unproven, and in Activity.
        assert!(put(json!({ "email": "sam@example.org", "password": "a long enough password" })).await.is_ok());
        assert_eq!(email(), "sam@example.org");
        let (proven, events): (i64, i64) = app.db.lock().unwrap().query_row("SELECT (SELECT email_proven FROM users WHERE id = 1), (SELECT COUNT(*) FROM events WHERE kind = 'email_changed')", [], |r| Ok((r.get(0)?, r.get(1)?))).unwrap();
        assert_eq!((proven, events), (0, 1));
        // Wrong passwords from one place are counted as wrong sign-ins are:
        // it's shut out before long, right password or not.
        let mut shut = false;
        for _ in 0..40 {
            if let Err(ApiError(StatusCode::TOO_MANY_REQUESTS, _)) = put(json!({ "email": "thief@example.test", "password": "a guess" })).await {
                shut = true;
                break;
            }
        }
        assert!(shut, "guessing the password through the email form was never stopped");
        assert_eq!(email(), "sam@example.org");
    }

    /// An account a provider made has no password to ask for: its address
    /// changes only while its sign-in is fresh (just signed in, or in again
    /// at the provider), as its first password is set.
    #[tokio::test]
    async fn an_account_with_no_password_changes_its_email_only_freshly_signed_in() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-email-fresh-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute("INSERT INTO users (id, name, username, password, role, created, email) VALUES (1, 'Kim', 'kim', '', 'member', 0, 'kim@example.test')", []).unwrap();
            db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, 1, 9999999999, ?2)", params![crate::auth::stored("just-now"), now() - 60]).unwrap();
            db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES (?1, 1, 9999999999, ?2)", params![crate::auth::stored("left-open"), now() - 3600]).unwrap();
        }
        let kim = || User { id: 1, name: "Kim".into(), username: "kim".into(), role: "member".into(), two_step: false };
        let put = |session: &str, email: &str| {
            let app = app.clone();
            let mut headers = HeaderMap::new();
            headers.insert(header::AUTHORIZATION, format!("Bearer {session}").parse().unwrap());
            let body = json!({ "email": email });
            async move { set_email(State(app), kim(), headers, ClientIp::default(), Json(serde_json::from_value(body).unwrap())).await }
        };
        let email = || -> String { app.db.lock().unwrap().query_row("SELECT email FROM users WHERE id = 1", [], |r| r.get(0)).unwrap() };
        let Err(ApiError(status, said)) = put("left-open", "thief@example.test").await else { panic!("changed from a sign-in left open") };
        assert_eq!(status, StatusCode::FORBIDDEN);
        assert!(said.starts_with("Sign in again first"), "{said}");
        assert_eq!(email(), "kim@example.test");
        assert!(put("just-now", "kim@example.org").await.is_ok());
        assert_eq!(email(), "kim@example.org");
        // Signed in again at the provider: fresh, and it changes.
        confirmed().lock().unwrap().insert(crate::auth::stored("left-open"), Instant::now());
        assert!(put("left-open", "kim@example.net").await.is_ok());
        assert_eq!(email(), "kim@example.net");
    }

    #[test]
    fn a_session_is_fresh_just_after_signing_in_or_in_again() {
        let dir = std::env::temp_dir().join(format!("periscope-oidc-fresh-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Kim', 'kim', '', 'member', 0)", []).unwrap();
        db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES ('new', 1, 9999999999, ?1)", params![now() - 60]).unwrap();
        db.execute("INSERT INTO sessions (token, user_id, expires, created) VALUES ('old', 1, 9999999999, ?1)", params![now() - 3600]).unwrap();
        db.execute("INSERT INTO sessions (token, user_id, expires) VALUES ('before', 1, 9999999999)", []).unwrap();
        assert!(fresh(&db, "new"));
        assert!(!fresh(&db, "old"));
        assert!(!fresh(&db, "before"), "a sign-in from before the server kept when is never fresh");
        assert!(!fresh(&db, "made-up"));
        // Signed in again at the provider: fresh, for a while.
        confirmed().lock().unwrap().insert("old".into(), Instant::now());
        assert!(fresh(&db, "old"));
        confirmed().lock().unwrap().insert("old".into(), Instant::now() - FRESH_FOR);
        assert!(!fresh(&db, "old"));
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn an_added_account_waits_for_a_yes_from_the_one_it_is_for() {
        let dir = std::env::temp_dir().join(format!("periscope-oidc-confirm-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Bob', 'bob', 'x', 'member', 0)", []).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (2, 'Alice', 'alice', 'x', 'member', 0)", []).unwrap();
        db.execute("INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Example ID', 'https://id.example', 'c', 's', 0)", []).unwrap();
        let p = Provider {
            id: 1, name: "Example ID".into(), issuer: String::new(), client_id: String::new(), client_secret: String::new(),
            scopes: String::new(), link_by_email: true, auto_register: false, admin_claim: String::new(), admin_value: String::new(),
            enabled: true, from_env: false,
        };
        let person = |id: i64, name: &str| User { id, name: name.into(), username: name.to_lowercase(), role: "member".into(), two_step: false };
        let verifier = "the-apps-own-secret-the-apps-own-secret-abc";
        // Bob's ticket link, opened by Alice: her provider account came
        // back, held for Bob's yes.
        let w = LinkWait {
            uid: 1, provider: 1, subject: "alice-at-idp".into(), email: Some("alice@example.com".into()), email_verified: true,
            account: "alice@example.com".into(), challenge: Some(challenge_of(verifier)), at: Instant::now(),
        };
        link_waits().lock().unwrap().insert("code-1".into(), w.clone());
        // Nothing is linked yet, and Alice can't see or answer it.
        assert_eq!(db.query_row("SELECT COUNT(*) FROM oidc_links", [], |r| r.get::<_, i64>(0)).unwrap(), 0);
        assert!(waiting_for("code-1", &person(2, "Alice"), true).is_err());
        assert!(waiting_for("code-1", &person(1, "Bob"), false).is_ok(), "someone else's try leaves it be");
        assert!(waiting_for("made-up", &person(1, "Bob"), false).is_err());
        // Bob's app answers only with its secret.
        let taken = waiting_for("code-1", &person(1, "Bob"), true).unwrap();
        assert!(!answered_by(&taken, None));
        assert!(!answered_by(&taken, Some("not-the-secret")));
        assert!(answered_by(&taken, Some(verifier)));
        assert!(waiting_for("code-1", &person(1, "Bob"), true).is_err(), "used once");
        // A browser's own session (no app secret) answers by being Bob.
        assert!(answered_by(&LinkWait { challenge: None, ..w.clone() }, None));
        // Yes: linked, proven, recorded; a second person can't take it.
        link_now(&db, &p, &taken, &ClientIp::default()).unwrap();
        assert_eq!(db.query_row("SELECT user_id FROM oidc_links WHERE subject = 'alice-at-idp'", [], |r| r.get::<_, i64>(0)).unwrap(), 1);
        assert_eq!(db.query_row("SELECT COUNT(*) FROM events WHERE kind = 'sso_linked'", [], |r| r.get::<_, i64>(0)).unwrap(), 1);
        assert!(link_now(&db, &p, &LinkWait { uid: 2, ..w }, &ClientIp::default()).is_err());
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_provider_making_someone_an_admin_or_adding_them_is_in_activity() {
        let dir = std::env::temp_dir().join(format!("periscope-oidc-activity-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0)", []).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (2, 'Sam', 'sam', 'x', 'member', 0)", []).unwrap();
        db.execute("INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Example ID', 'https://id.example', 'c', 's', 0)", []).unwrap();
        db.execute("INSERT INTO oidc_links (provider_id, subject, user_id) VALUES (1, 'sam-at-idp', 2)", []).unwrap();
        let p = Provider {
            id: 1, name: "Example ID".into(), issuer: String::new(), client_id: String::new(), client_secret: String::new(),
            scopes: String::new(), link_by_email: true, auto_register: true, admin_claim: "groups".into(), admin_value: "admins".into(),
            enabled: true, from_env: false,
        };
        let events = |kind: &str| -> Vec<(String, String)> {
            db.prepare("SELECT actor_name, detail FROM events WHERE kind = ?1 ORDER BY id").unwrap()
                .query_map([kind], |r| Ok((r.get(0)?, r.get(1)?))).unwrap().collect::<Result<_, _>>().unwrap()
        };
        let sam = |groups: Value| Who { subject: "sam-at-idp".into(), email: None, email_verified: false, name: None, username: None, claims: json!({ "groups": groups }) };
        let ip = ClientIp(Some("203.0.113.7".into()));
        // No claim: no change, nothing recorded.
        resolve_in(&db, &p, &sam(json!([])), &ip).unwrap();
        assert!(events("role_changed").is_empty());
        // The claim makes Sam an admin: recorded once, with the provider.
        resolve_in(&db, &p, &sam(json!(["admins"])), &ip).unwrap();
        resolve_in(&db, &p, &sam(json!(["admins"])), &ip).unwrap();
        let changed = events("role_changed");
        assert_eq!(changed.len(), 1, "{changed:?}");
        let detail: Value = serde_json::from_str(&changed[0].1).unwrap();
        assert_eq!((changed[0].0.as_str(), &detail["person"], &detail["role"], &detail["from"], &detail["sso"]), ("Sam", &json!("Sam"), &json!("admin"), &json!("member"), &json!("Example ID")));
        assert_eq!(detail["person_id"], 2);
        // Someone the provider adds: joined, by the provider.
        let new = Who { subject: "kim-at-idp".into(), email: Some("kim@example.com".into()), email_verified: true, name: Some("Kim".into()), username: None, claims: json!({}) };
        assert_eq!(resolve_in(&db, &p, &new, &ip).unwrap().2, "new");
        let joined = events("person_joined");
        assert_eq!(joined.len(), 1);
        let detail: Value = serde_json::from_str(&joined[0].1).unwrap();
        assert_eq!((joined[0].0.as_str(), &detail["role"], &detail["sso"]), ("Kim", &json!("member"), &json!("Example ID")));
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn the_app_challenge_is_pkce_s256() {
        // RFC 7636, appendix B.
        assert_eq!(challenge_of("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
        assert!(challenge_ok("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"));
        assert!(!challenge_ok("short"));
        assert!(!challenge_ok(&"a".repeat(44)));
        assert!(!challenge_ok("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw+cM"));
    }

    #[tokio::test]
    async fn a_code_works_once_and_only_with_its_secret() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
        let put = |code: &str| {
            handoffs().lock().unwrap().insert(code.to_owned(), (Handoff::Session("session".to_owned()), challenge_of(verifier), Instant::now()));
        };
        let ask = |code: &str, v: &str| redeemed(&Redeem { code: code.to_owned(), verifier: v.to_owned() });
        put("c1");
        assert!(ask("c1", "not-the-secret-not-the-secret-not-the-secret").is_err());
        assert!(ask("c1", verifier).is_err(), "a wrong try uses the code up");
        put("c2");
        match ask("c2", verifier) {
            Ok(token) => assert_eq!(token, Handoff::Session("session".to_owned())),
            Err(_) => panic!("the right secret should redeem it"),
        }
        assert!(ask("c2", verifier).is_err(), "and so does a right one");
    }

    #[test]
    fn an_app_is_only_sent_back_to_itself() {
        assert!(return_ok("periscope://oidc-callback/"));
        assert!(return_ok("http://127.0.0.1:41234/cb"));
        assert!(return_ok("http://localhost:41234/"));
        assert!(return_ok("http://[::1]:41234/cb"));
        assert!(!return_ok("http://127.0.0.1/cb"));
        assert!(!return_ok("http://127.0.0.1:80/cb"));
        assert!(!return_ok("http://evil.example:41234/cb"));
        assert!(!return_ok("http://127.0.0.1.evil.example:41234/cb"));
        assert!(!return_ok("http://127.0.0.1@evil.example:41234/cb"));
        assert!(!return_ok("https://example.com/"));
        assert!(!return_ok("periscope://other/"));
    }

    #[test]
    fn known_providers_get_their_logo() {
        assert_eq!(logo_for("Authentik", "https://sso.example.com/application/o/periscope/"), Some("authentik"));
        assert_eq!(logo_for("Single Sign-On", "https://accounts.google.com"), Some("google"));
        assert_eq!(logo_for("Home", "https://id.example.com/realms/home/keycloak"), Some("keycloak"));
        assert_eq!(logo_for("Mine", "https://example.com"), None);
    }

    #[test]
    fn a_tokens_claims_are_read_from_its_middle() {
        // {"groups":["a","periscope-admins"],"sub":"x"}
        let body = "eyJncm91cHMiOlsiYSIsInBlcmlzY29wZS1hZG1pbnMiXSwic3ViIjoieCJ9";
        let claims = payload(&format!("h.{body}.s"));
        assert_eq!(claims["sub"], "x");
        assert!(has_claim(&claims, "groups", "periscope-admins"));
        assert!(!has_claim(&claims, "groups", "other"));
        assert!(!has_claim(&claims, "nothing", "x"));
        assert!(has_claim(&json!({ "role": "admin" }), "role", "admin"));
    }

    #[test]
    fn usernames_are_made_safe_and_never_empty() {
        let who = |username: Option<&str>, email: Option<&str>| Who {
            subject: "abcdef123456".into(),
            email: email.map(str::to_owned),
            email_verified: true,
            name: None,
            username: username.map(str::to_owned),
            claims: Value::Null,
        };
        assert_eq!(username_from(&who(Some("Jay Smith"), None)), "jay-smith");
        assert_eq!(username_from(&who(None, Some("Ann.Lee@example.com"))), "ann.lee");
        assert_eq!(username_from(&who(None, None)), "user-abcdef12");
        assert_eq!(username_from(&who(Some("***"), None)), "user");
    }

    #[test]
    fn messages_are_encoded_for_a_query() {
        assert_eq!(encode("a b&c"), "a%20b%26c");
        assert_eq!(encode("Fine-1.x"), "Fine-1.x");
    }

    fn pending_reauth(state: &str, app: bool, challenge: Option<String>, browser: Option<&str>, session: &str) {
        pending().lock().unwrap().insert(
            state.to_owned(),
            Pending {
                provider: 1,
                verifier: "v".into(),
                nonce: "n".into(),
                app,
                ret: None,
                challenge,
                link: None,
                reauth: Some((1, session.to_owned())),
                to: Some("/account".into()),
                browser: browser.map(str::to_owned),
                at: Instant::now(),
            },
        );
    }

    fn location(r: &Response) -> String {
        r.headers().get(header::LOCATION).and_then(|v| v.to_str().ok()).unwrap_or_default().to_owned()
    }

    fn with_cookie(c: &str) -> HeaderMap {
        let mut h = HeaderMap::new();
        h.insert(header::COOKIE, c.parse().unwrap());
        h
    }

    #[tokio::test]
    async fn signing_in_again_counts_only_in_the_browser_that_started_it() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-oidc-bound-{}", std::process::id())));
        let ip = ClientIp(Some("192.0.2.9".into()));
        // Started in browser A (its cookie "a-browser"), the provider's
        // page sent to someone else, whose browser B comes back with it.
        for (state, cookie) in [("st-none", None), ("st-other", Some("periscope_sso=b-browser")), ("st-session-only", Some("periscope_session=x"))] {
            pending_reauth(state, false, None, Some("a-browser"), "stolen-session");
            let q = CallbackQuery { code: Some("c".into()), state: Some(state.into()), error: None, error_description: None };
            let r = callback(State(app.clone()), Query(q), cookie.map(with_cookie).unwrap_or_default(), ip.clone()).await;
            assert!(location(&r).starts_with("/account?sso_error="), "{state}: {}", location(&r));
            assert!(!confirmed().lock().unwrap().contains_key("stolen-session"), "{state} made the session fresh");
            // Used up: the state can't be tried again from browser A.
            assert!(pending().lock().unwrap().get(state).is_none());
        }
        // An ordinary sign-in brought to another browser signs nobody in.
        pending().lock().unwrap().insert(
            "st-login".into(),
            Pending { provider: 1, verifier: "v".into(), nonce: "n".into(), app: false, ret: None, challenge: None, link: None, reauth: None, to: None, browser: Some("a-browser".into()), at: Instant::now() },
        );
        let q = CallbackQuery { code: Some("c".into()), state: Some("st-login".into()), error: None, error_description: None };
        let r = callback(State(app.clone()), Query(q), HeaderMap::new(), ip.clone()).await;
        assert!(location(&r).starts_with("/?sso_error="), "{}", location(&r));
        assert!(r.headers().get(header::SET_COOKIE).is_none(), "no session cookie");
    }

    #[tokio::test]
    async fn an_app_signs_in_or_in_again_only_with_its_challenge() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-oidc-challenge-{}", std::process::id())));
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Kim', 'kim', '', 'member', 0);
             INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Idp', 'http://192.0.2.7', 'c', 's', 0);",
        ).unwrap();
        let ip = ClientIp(Some("192.0.2.9".into()));
        let start_with = |q: &str| {
            let q: Query<StartQuery> = Query::try_from_uri(&format!("/s?{q}").parse().unwrap()).unwrap();
            start(State(app.clone()), Path(1), q, Err(ApiError::new(StatusCode::UNAUTHORIZED, "")), HeaderMap::new(), ip.clone())
        };
        let r = start_with("app=1").await;
        assert!(location(&r).starts_with("periscope://oidc-callback/?error=Update"), "{}", location(&r));
        tickets().lock().unwrap().insert("t1".into(), (1, "app-session".into(), Instant::now()));
        let r = start_with("app=1&reauth=1&ticket=t1").await;
        assert!(location(&r).starts_with("periscope://oidc-callback/?error=Update"), "{}", location(&r));
        // At the callback too, for one waiting from before (no challenge).
        pending_reauth("st-app", true, None, None, "app-session");
        let q = CallbackQuery { code: None, state: Some("st-app".into()), error: Some("access_denied".into()), error_description: None };
        let r = callback(State(app.clone()), Query(q), HeaderMap::new(), ip.clone()).await;
        assert!(location(&r).starts_with("periscope://oidc-callback/?error="));
        assert!(!confirmed().lock().unwrap().contains_key("app-session"));
    }

    #[test]
    fn an_apps_signing_in_again_is_fresh_only_once_redeemed_with_its_secret() {
        let verifier = "the-apps-own-secret-the-apps-own-secret-xyz";
        handoffs().lock().unwrap().insert("f1".into(), (Handoff::Fresh("app-fresh".into()), challenge_of(verifier), Instant::now()));
        assert!(redeemed(&Redeem { code: "f1".into(), verifier: "someone-elses-secret-someone-elses-secret-00".into() }).is_err());
        assert!(!confirmed().lock().unwrap().contains_key("app-fresh"));
        handoffs().lock().unwrap().insert("f2".into(), (Handoff::Fresh("app-fresh".into()), challenge_of(verifier), Instant::now()));
        assert_eq!(redeemed(&Redeem { code: "f2".into(), verifier: verifier.into() }).unwrap(), Handoff::Fresh("app-fresh".into()));
    }

    #[test]
    fn signing_in_again_must_be_as_the_same_person() {
        let dir = std::env::temp_dir().join(format!("periscope-oidc-same-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Kim', 'kim', '', 'member', 0), (2, 'Lee', 'lee', '', 'member', 0);
             INSERT INTO oidc_providers (id, name, issuer, client_id, client_secret, created) VALUES (1, 'Idp', 'http://192.0.2.7', 'c', 's', 0), (2, 'Other', 'http://192.0.2.8', 'c', 's', 0);
             INSERT INTO oidc_links (provider_id, subject, user_id) VALUES (1, 'kim-sub', 1), (1, 'lee-sub', 2);",
        ).unwrap();
        assert!(signs_in_as(&db, 1, "kim-sub", 1));
        assert!(!signs_in_as(&db, 1, "lee-sub", 1), "another person's account at the provider");
        assert!(!signs_in_as(&db, 1, "nobody", 1), "an account not linked here");
        assert!(!signs_in_as(&db, 2, "kim-sub", 1), "the same subject at another provider");
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
