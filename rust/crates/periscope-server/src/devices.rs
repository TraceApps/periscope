//! Computers: adding them with one-time install links, and listing them.
//!
//! Adding one: someone signed in makes a link (`/join/<token>`), good for
//! one computer for a day. Opened on the computer, the page offers the
//! agent and a one-line install; the agent then enrolls with the token and
//! its own identity (its certificate's fingerprint), and gets a secret it
//! keeps, with which it connects to the server from then on (agents.rs).

use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User, now, token};
use crate::server_log::WakeTrace;

/// How long an install link works, and a help link.
const LINK_HOURS: i64 = 24;
pub(crate) const HELP_HOURS: i64 = 1;

/// How long a help session's computer stays listed once its agent is gone
/// (network trouble, or a laptop's lid closed for a few minutes, shouldn't
/// end it; the server notices it's gone within a minute).
const HELP_GRACE: i64 = 600;

/// A link's token: ten letters and digits in two fives, easy to read out,
/// with none that look alike (Crockford's base 32).
pub(crate) fn link_token() -> String {
    readable_token(2)
}

/// [groups] fives of letters and digits, none alike: a deploy key is four
/// (100 bits), since it works many times and for long.
pub fn readable_token(groups: usize) -> String {
    const ALPHABET: &[u8] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    let mut bytes = vec![0u8; groups * 5];
    getrandom::getrandom(&mut bytes).expect("the system has no randomness");
    let chars: Vec<char> = bytes.iter().map(|b| ALPHABET[(b & 31) as usize] as char).collect();
    chars.chunks(5).map(|c| c.iter().collect::<String>()).collect::<Vec<_>>().join("-")
}

pub fn secret_hash(secret: &str) -> String {
    Sha256::digest(secret.as_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

/// How people reach this server: its configured address, else the one the
/// request came to (through a proxy's forwarded headers when there is one).
pub fn base_url(app: &App, headers: &HeaderMap) -> String {
    if let Some(url) = &app.public_url {
        return url.trim_end_matches('/').to_owned();
    }
    let get = |name: &str| headers.get(name).and_then(|v| v.to_str().ok());
    let host = get("x-forwarded-host").or(get("host")).unwrap_or("localhost");
    let scheme = get("x-forwarded-proto").unwrap_or("http");
    format!("{scheme}://{host}")
}

/// Where a link in an email points: the configured address, else the one an
/// admin last opened this server's settings at. Never the address of the
/// request that asked for the email: Forgot Password takes no sign-in, so
/// anyone could name their own site there and be mailed someone's reset link.
pub fn mail_base(public: Option<&str>, db: &rusqlite::Connection) -> Option<String> {
    if let Some(url) = public {
        return Some(url.trim_end_matches('/').to_owned());
    }
    db.query_row("SELECT value FROM settings WHERE key = 'admin_address'", [], |r| r.get::<_, String>(0))
        .optional()
        .ok()
        .flatten()
        .filter(|v| !v.is_empty())
}

/// Remembers the address an admin reached this server at (see [mail_base]).
pub fn remember_admin_address(db: &rusqlite::Connection, base: &str) {
    let _ = db.execute(
        "INSERT INTO settings (key, value) VALUES ('admin_address', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
        params![base],
    );
}

fn access_ok(access: &str) -> ApiResult<()> {
    if access == "unattended" || access == "ask" {
        Ok(())
    } else {
        Err(ApiError::new(StatusCode::BAD_REQUEST, "Access must be Connect Right Away or Ask Every Time."))
    }
}

#[derive(Deserialize)]
pub struct NewLink {
    #[serde(default)]
    group: String,
    #[serde(default)]
    access: String,
    /// A help link: someone being helped, for one session (help.rs's page).
    #[serde(default)]
    help: bool,
}

/// A new install link, for the person asking.
pub async fn new_link(
    State(app): State<Arc<App>>,
    user: User,
    headers: HeaderMap,
    ip: ClientIp,
    Json(l): Json<NewLink>,
) -> ApiResult<Json<Value>> {
    // Someone being helped is always asked before anyone sees their screen.
    let (group, access, hours) = if l.help {
        ("Help", "ask", HELP_HOURS)
    } else {
        access_ok(&l.access)?;
        (if l.group.trim().is_empty() { "Home" } else { l.group.trim() }, l.access.as_str(), LINK_HOURS)
    };
    let token = link_token();
    let expires = now() + hours * 3600;
    let code;
    {
        let db = app.db.lock().unwrap();
        // A help link's code, none alike among the ones still out.
        code = if l.help {
            let mut code = help_code();
            while db.query_row(
                "SELECT COUNT(*) FROM join_links WHERE code = ?1 AND device_id IS NULL AND expires > ?2",
                params![code, now()],
                |r| r.get::<_, i64>(0),
            )? > 0
            {
                code = help_code();
            }
            Some(code)
        } else {
            None
        };
        db.execute(
            "INSERT INTO join_links (token, owner_id, grp, access, expires, help, code) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![token, user.id, group, access, expires, l.help, code],
        )?;
        let kind = if l.help { "help_link_made" } else { "install_link_made" };
        activity::record(&db, Actor::User(&user), kind, None, json!({ "group": group }), &ip);
    }
    let base = base_url(&app, &headers);
    let page = if l.help { "help" } else { "join" };
    let script = if l.help { "run.sh" } else { "install.sh" };
    let url = format!("{base}/{page}/{token}");
    let qr = l.help.then(|| link_qr(&url)).flatten();
    Ok(Json(json!({
        "token": token,
        "url": url,
        "qr": qr,
        "command": format!("curl -fsSL {base}/{page}/{token}/{script} | sh"),
        // Windows: the service for the whole computer, or this person's
        // own install when no administrator approves (see windows_script).
        "windows_command": (!l.help).then(|| format!("irm {base}/join/{token}/install.ps1 | iex")),
        "expires": expires,
        // For a help link: the code to read out, and where it's typed.
        "code": code,
        "code_page": format!("{base}/help"),
    })))
}

/// Nine digits, for someone to type at /help: a billion, each out for an
/// hour at most and used once, with every try counted from where it comes
/// and across the server (guard.rs), so none is guessed in its hour.
fn help_code() -> String {
    let mut b = [0u8; 8];
    getrandom::getrandom(&mut b).expect("the system has no randomness");
    format!("{:09}", u64::from_le_bytes(b) % 1_000_000_000)
}

/// The help link a code is for, typed at /help by the person being helped.
/// Every try counts against where it comes from (see guard.rs), right or
/// wrong.
#[derive(Deserialize)]
pub struct HelpCode {
    code: String,
}

pub async fn help_code_link(State(app): State<Arc<App>>, ip: ClientIp, Json(c): Json<HelpCode>) -> ApiResult<Json<Value>> {
    app.limits.try_help_code(&ip)?;
    let code: String = c.code.chars().filter(char::is_ascii_digit).collect();
    let token: Option<String> = if code.len() == 9 {
        app.db
            .lock()
            .unwrap()
            .query_row(
                "SELECT token FROM join_links WHERE code = ?1 AND help = 1 AND device_id IS NULL AND expires > ?2",
                params![code, now()],
                |r| r.get(0),
            )
            .optional()?
    } else {
        None
    };
    let Some(token) = token else {
        return Err(ApiError::new(
            StatusCode::NOT_FOUND,
            "That code isn't right, or it has run out. Check it with the person helping you.",
        ));
    };
    Ok(Json(json!({ "token": token })))
}

/// Whether a link has been used yet, and by which computer: the Add a
/// Device dialog watches this.
pub async fn link_status(
    State(app): State<Arc<App>>,
    user: User,
    Path(token): Path<String>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let found: Option<(i64, Option<i64>, Option<i64>, i64)> = db
        .query_row(
            "SELECT owner_id, device_id, opened, expires FROM join_links WHERE token = ?1",
            params![token],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .optional()?;
    let Some((_, device, opened, expires)) = found.filter(|(owner, _, _, _)| *owner == user.id || user.admin()) else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That link isn't there."));
    };
    let name: Option<String> = match device {
        Some(id) => db
            .query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))
            .optional()?,
        None => None,
    };
    let online = device.is_some_and(|id| app.agents.lock().unwrap().contains_key(&id));
    let usable = link_usable(device, expires, now());
    Ok(Json(json!({ "joined": name, "device": device, "online": online, "opened": opened.is_some(), "usable": usable, "expires": expires })))
}

/// Cancel Code: a link (a help code) taken back by whoever made it (or an
/// admin) before anyone used it: it stops working at once, the page it
/// opens says it has run out, and its code is free again.
pub async fn cancel_link(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(token): Path<String>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    let found: Option<(i64, Option<i64>, bool)> = db
        .query_row(
            "SELECT owner_id, device_id, help FROM join_links WHERE token = ?1",
            params![token],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?;
    let Some((_, device, help)) = found.filter(|(owner, _, _)| *owner == user.id || user.admin()) else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That link isn't there."));
    };
    // Used already: there's nothing to take back (its computer is what's
    // left, removed as a computer), and the dialog says so.
    if device.is_some() {
        return Err(ApiError::new(StatusCode::CONFLICT, "They've joined already."));
    }
    // Out of time, as its hour running out would leave it (0 means used,
    // its computer gone since: the page would say "already used").
    db.execute("UPDATE join_links SET expires = MIN(expires, ?2) WHERE token = ?1 AND device_id IS NULL", params![token, now() - 1])?;
    if help {
        activity::record(&db, Actor::User(&user), "help_link_canceled", None, json!({}), &ip);
    }
    Ok(Json(json!({ "canceled": true })))
}

/// Whether a link can still add a computer: unused and in time. A removed
/// computer's link is used up (expires 0), though its device is gone.
fn link_usable(device: Option<i64>, expires: i64, now: i64) -> bool {
    device.is_none() && expires > now
}

/// What the install page shows about its link (anyone with the link).
pub async fn link_info(State(app): State<Arc<App>>, ip: ClientIp, Path(token): Path<String>) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let found: Option<(String, i64, Option<i64>, bool)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name, l.expires, l.device_id, l.help FROM join_links l JOIN users u ON u.id = l.owner_id
             WHERE l.token = ?1",
            params![token.trim().to_uppercase()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .optional()?;
    if let Some((inviter, expires, device, help)) = found {
        // Opened by the person being helped: their helper sees they're on it.
        if help {
            let _ = app.db.lock().unwrap().execute(
                "UPDATE join_links SET opened = ?1 WHERE token = ?2 AND opened IS NULL",
                params![now(), token.trim().to_uppercase()],
            );
        }
        return Ok(Json(json!({
            "inviter": inviter,
            "expires": expires,
            "usable": device.is_none() && expires > now(),
            // Its computer added, or added and gone since (expires 0).
            "used": device.is_some() || expires == 0,
            "many": false,
            "help": help,
            // The help page's Get Periscope downloads the app from here,
            // and on Windows, Periscope Help (help_exe).
            "android_app": help && app.agents_dir.join(crate::deploy::ANDROID_FILE).is_file(),
            "windows_app": help && app.agents_dir.join(crate::deploy::WINDOWS_FILE).is_file(),
            // Who joined with it, and whether it's on: the help page hands
            // the helper over to it (a browser sharing its screen, then
            // Periscope Help for control).
            "device": device.filter(|_| help),
            "online": help && device.is_some_and(|d| app.agents.lock().unwrap().contains_key(&d)),
        })));
    }
    // A deploy key: for any number of computers, or up to its limit.
    let key: Option<(String, Option<i64>, Option<i64>, i64, Option<i64>)> = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name, k.expires, k.max_uses, k.uses, k.revoked FROM deploy_keys k
             JOIN users u ON u.id = k.owner_id WHERE k.token = ?1",
            params![token.trim().to_uppercase()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
        )
        .optional()?;
    let Some((inviter, expires, max_uses, uses, revoked)) = key else {
        app.limits.failed(&ip, crate::guard::Guess::Code);
        return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
    };
    Ok(Json(json!({
        "inviter": inviter,
        "expires": expires,
        "usable": revoked.is_none() && expires.is_none_or(|t| t > now()) && max_uses.is_none_or(|m| uses < m),
        "used": false,
        "many": true,
        "left": max_uses.map(|m| (m - uses).max(0)),
    })))
}

#[derive(Deserialize)]
pub struct Enroll {
    token: String,
    fingerprint: String,
    name: String,
    #[serde(default)]
    about: Value,
    /// That the agent holds its identity's key: what joining again as a
    /// computer that's here already takes (see [proves_identity]). None
    /// from an agent before it could say.
    #[serde(default)]
    proof: Option<Proof>,
}

/// An agent's proof that the identity it names is its own: its certificate
/// (the one the fingerprint is of), when it signed, and
/// [periscope_stream::identity::rejoin_message] for its link and that time,
/// signed with the certificate's key. The certificate and the signature in
/// base64.
#[derive(Deserialize)]
struct Proof {
    certificate: String,
    at: i64,
    signature: String,
}

/// How far an agent's clock may be from the server's when it proves who it
/// is: a link's own day.
const PROOF_WITHIN: i64 = LINK_HOURS * 3600;

/// Said to whatever joins as a computer that's here already without proving
/// it is that computer: an agent from before it could, or someone with a
/// link and the computer's fingerprint.
const ALREADY_HERE: &str = "This computer is on this server already, and this Periscope Agent can't show it's the same computer. Update Periscope Agent and run the install command again, or remove the computer from Computers first.";

const CLOCK_OFF: &str = "This computer's clock is more than a day off, so it can't join again as the computer it is here. Set its clock and run the install command again.";

/// Whether the agent joining holds the key of the identity it names, so it
/// is the computer that joined with that identity before and not someone
/// who knows its fingerprint (which every connection to it shows, and the
/// Computers list gives everyone it's shared with). Err with what to say.
fn proves_identity(e: &Enroll, now: i64) -> Result<(), &'static str> {
    use base64::Engine as _;
    use periscope_stream::identity::{fingerprint_of, proved, rejoin_message};
    let b64 = base64::engine::general_purpose::STANDARD;
    let Some(p) = &e.proof else { return Err(ALREADY_HERE) };
    let (Ok(certificate), Ok(signature)) = (b64.decode(&p.certificate), b64.decode(&p.signature)) else {
        return Err(ALREADY_HERE);
    };
    // The certificate the computer is known by here, and no other; signed
    // for this link, so a proof read off one join is no use with another.
    if fingerprint_of(&certificate) != e.fingerprint || !proved(&certificate, &rejoin_message(&e.token, p.at), &signature) {
        return Err(ALREADY_HERE);
    }
    if (now - p.at).abs() > PROOF_WITHIN {
        return Err(CLOCK_OFF);
    }
    Ok(())
}

/// An agent joining with a link: the computer is added, and gets the
/// secret it signs in with from now on.
pub async fn enroll(State(app): State<Arc<App>>, ip: ClientIp, Json(e): Json<Enroll>) -> ApiResult<Json<Value>> {
    app.limits.check(&ip, crate::guard::Guess::Code)?;
    let secret = token(32);
    let name = e.name.trim().chars().take(80).collect::<String>();
    if name.is_empty() || e.fingerprint.len() < 32 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name and a fingerprint, please."));
    }
    let db = app.db.lock().unwrap();
    let tx = db.unchecked_transaction()?;
    let link: Option<(i64, String, String, i64, Option<i64>, bool, Option<i64>)> = tx
        .query_row(
            "SELECT owner_id, grp, access, expires, device_id, help, from_device FROM join_links WHERE token = ?1",
            params![e.token.trim().to_uppercase()],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?)),
        )
        .optional()?;
    let help = link.as_ref().is_some_and(|l| l.5);
    // Kept after a help session (agents.rs keep), not added by its owner:
    // Activity says so.
    let kept = link.as_ref().is_some_and(|l| !l.5 && l.6.is_some());
    // Or a deploy key (deploy.rs), by its name.
    let (owner, group, access, key) = match link {
        Some((owner, group, access, expires, used, _, _)) => {
            if used.is_some() {
                return Err(ApiError::new(StatusCode::GONE, "This link has added a computer already. Make a new one."));
            }
            if expires <= now() {
                return Err(ApiError::new(StatusCode::GONE, "This link has run out. Make a new one."));
            }
            (owner, group, access, None)
        }
        None => {
            let key: Option<(i64, String, String, String, Option<i64>, Option<i64>, i64, Option<i64>)> = tx
                .query_row(
                    "SELECT owner_id, grp, access, name, expires, max_uses, uses, revoked FROM deploy_keys
                     WHERE token = ?1",
                    params![e.token.trim().to_uppercase()],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?, r.get(6)?, r.get(7)?)),
                )
                .optional()?;
            let Some((owner, group, access, key_name, expires, max_uses, uses, revoked)) = key else {
                app.limits.failed(&ip, crate::guard::Guess::Code);
                return Err(ApiError::new(StatusCode::NOT_FOUND, "This link isn't one this server made."));
            };
            if revoked.is_some() {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has been turned off."));
            }
            if expires.is_some_and(|t| t <= now()) {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has run out."));
            }
            if max_uses.is_some_and(|m| uses >= m) {
                return Err(ApiError::new(StatusCode::GONE, "This deploy key has added all the computers it may."));
            }
            (owner, group, access, Some(key_name))
        }
    };
    let t = now();
    // A computer joining again (reinstalled, say) is the same computer: its
    // entry is updated rather than a second one added, and the secret it
    // had stops working. Only within one person's devices: a link can't
    // take over someone else's. And only for an agent that proves the
    // identity is its own: a link (or a deploy key, which sits in a script
    // on every computer it added) and a fingerprint are not the computer,
    // and would otherwise put whoever has them in its place, its own agent
    // turned away for good.
    let again: Option<i64> = tx
        .query_row(
            "SELECT id FROM devices WHERE fingerprint = ?1 AND owner_id = ?2",
            params![e.fingerprint, owner],
            |r| r.get(0),
        )
        .optional()?;
    let (mut name, mut group) = (name, group);
    let id = match again {
        Some(id) => {
            if let Err(why) = proves_identity(&e, t) {
                crate::log_line!("device #{id}: a join as it, without proof it is that computer, was refused");
                return Err(ApiError::new(StatusCode::CONFLICT, why));
            }
            (name, group) = rejoin(&tx, id, Joined { name: &name, group: &group, access: &access, secret: &secret_hash(&secret), about: &e.about.to_string(), at: t }, kept)?;
            id
        }
        None => {
            let id = next_device_id(&tx)?;
            tx.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, about, created, last_seen, temporary)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?9, ?10)",
                params![id, name, owner, group, access, e.fingerprint, secret_hash(&secret), e.about.to_string(), t, help],
            )?;
            id
        }
    };
    if key.is_some() {
        tx.execute(
            "UPDATE deploy_keys SET uses = uses + 1 WHERE token = ?1",
            params![e.token.trim().to_uppercase()],
        )?;
    } else {
        tx.execute(
            "UPDATE join_links SET device_id = ?1 WHERE token = ?2",
            params![id, e.token.trim().to_uppercase()],
        )?;
    }
    // In the log as the one who made the link: it's theirs, joined.
    let owner_name: String = tx.query_row("SELECT name FROM users WHERE id = ?1", params![owner], |r| r.get(0))?;
    // A help session's report, from its start (help_report.rs).
    if help {
        crate::help_report::open(&tx, id, &name, owner, &owner_name, &secret_hash(&secret), &e.about, t);
    }
    activity::record(
        &tx,
        Actor::Named(owner, &owner_name),
        if help {
            "help_started"
        } else if kept {
            "device_kept"
        } else if again.is_some() {
            "device_rejoined"
        } else {
            "device_added"
        },
        Some((id, &name)),
        json!({ "system": e.about.get("name"), "group": group, "key": key }),
        &ip,
    );
    tx.commit()?;
    crate::log_line!("device {}: {name} (#{id})", if again.is_some() { "joined again" } else { "joined" });
    // Who made the link: for a help session, who's helping.
    Ok(Json(json!({ "device": id, "secret": secret, "owner": owner_name })))
}

/// A number no computer has had: SQLite hands out a removed computer's
/// again, and the app (its previews, say) and the activity log know
/// computers by number.
fn next_device_id(db: &rusqlite::Connection) -> rusqlite::Result<i64> {
    let id: i64 = db.query_row(
        // The activity log remembers computers from before this was kept.
        "SELECT MAX(
            COALESCE((SELECT CAST(value AS INTEGER) FROM settings WHERE key = 'last_device_id'), 0),
            COALESCE((SELECT MAX(id) FROM devices), 0),
            COALESCE((SELECT MAX(device_id) FROM events), 0)) + 1",
        [],
        |r| r.get(0),
    )?;
    db.execute(
        "INSERT INTO settings (key, value) VALUES ('last_device_id', ?1)
         ON CONFLICT (key) DO UPDATE SET value = excluded.value",
        params![id.to_string()],
    )?;
    Ok(id)
}

/// A computer as the Devices page lists it.
#[derive(Serialize)]
struct Listed {
    id: i64,
    name: String,
    owner: String,
    owner_id: i64,
    group: String,
    /// Words it's tagged with, for finding and acting on computers together.
    tags: Vec<String>,
    access: String,
    /// Where an update it was told to make has got to (see agents.rs).
    update: Option<Value>,
    /// Where installing controller support has got to (see agents.rs).
    controller_support: Option<Value>,
    /// Where installing the virtual display driver has got to.
    display_support: Option<Value>,
    /// Where an upgrade to full access has got to, while it's under way or
    /// after it failed (see [upgrade]).
    upgrade: Option<Value>,
    /// An alert goes out when it's been offline a while (see alerts.rs).
    watch: bool,
    /// When its latest picture was made (see pictures.rs), if it has one.
    picture: Option<i64>,
    about: Value,
    /// Its certificate's, which the app checks the computer answering by.
    fingerprint: String,
    /// Yours, or shared with you by its owner.
    mine: bool,
    /// Yours to share, change and remove (the owner's, or an admin's).
    manage: bool,
    /// How many people it's shared with.
    shared_with: i64,
    /// When the person asking last connected to it (Unix seconds), from the
    /// activity log (90 days of it), for the command bar's Recent.
    last_used: Option<i64>,
    /// A help session's, gone when it ends.
    temporary: bool,
    /// Its agent against the server's build (see deploy.rs): "current",
    /// "behind", "unknown" or "no-build"; none for a help session's, which
    /// runs once and goes.
    agent: Option<&'static str>,
    /// The agent's version, as it says.
    agent_version: Option<String>,
    /// How its agent runs: "service", "person" (installed for whoever is
    /// signed in: no sign-in screen, lock screen or admin prompts) or
    /// "help"; none from an agent before it said.
    runs_as: Option<String>,
    /// Its agent takes Power (Sleep, Restart, Shut Down): false from one
    /// too old to know the request, and for a help session.
    power: bool,
    /// Which start of the computer its agent last said it was on (none
    /// from an agent before boot ids): Restart and Reconnect knows a new
    /// start by it.
    boot: Option<String>,
    /// Online, and started in Safe Mode (Windows): its sessions say so, and
    /// Power offers Restart Normally.
    safe_mode: bool,
    /// Its agent takes Restart in Safe Mode (Windows, as the service).
    safe_boot: bool,
    /// Restarted through Power, until it's back (restart.rs): where it has
    /// got to, for every viewer that was on it and its card and page.
    restart: Option<Value>,
    /// Run Command, for whoever may run one here (whoever manages it, never
    /// a help session's, while the server has it on): "ok", "off" (Allow
    /// Run Command is off at the computer) or "update" (its agent is from
    /// before it); none for everyone else (commands.rs).
    commands: Option<&'static str>,
    online: bool,
    viewer: Option<String>,
    /// Everyone on it (Together), whoever's in control marked: In Use's
    /// Join shows who.
    people: Vec<Value>,
    last_seen: i64,
    /// It's off, but has told this server a wired or Wi-Fi network address
    /// to wake it by (see [wake]).
    can_wake: bool,
    /// Its wired and Wi-Fi addresses and MACs (as its agent last said), so an
    /// app can tell which of its own saved hosts is the same machine.
    lan: Vec<String>,
    macs: Vec<String>,
    /// The SSH host this person wakes it through (Wake Through), by the id
    /// the app keeps for it; none for the automatic choice (see [wake]).
    wake_via: Option<String>,
    /// For Periscope Help (or the Linux command) joined by a hand-off: the
    /// help device it was handed over from. A viewer offers Connect to it
    /// only from that one.
    handed_from: Option<i64>,
}

/// Who may reach device `d`, in SQL: an admin, its owner, or someone
/// it's shared with. `?1` is whether they're an admin, `?2` who they are.
pub const REACHABLE: &str = "(?1 OR d.owner_id = ?2 OR EXISTS
    (SELECT 1 FROM device_shares s WHERE s.device_id = d.id AND s.user_id = ?2))";

/// The computers this person may see: an admin all of them, a member
/// their own and the ones shared with them.
pub async fn list(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    // With the public address services a session through this server asks
    // (none when they're off, or every connection is relayed): the app
    // follows the list, as the agent and the browser viewer do. An app that
    // gets none here (from a server before this) asks its defaults.
    Ok(Json(json!({ "devices": listed(&app, &user, None)?, "stun": app.connection_stun() })))
}

/// The computers [user] may see, or just computer [only].
fn listed(app: &App, user: &User, only: Option<i64>) -> ApiResult<Vec<Listed>> {
    listed_as(app, user, only, false)
}

/// Computer [id] as the devices list gives it, for someone a helper invited
/// to its help session (helper_invite.rs has checked the invite, and claims
/// it only with the offer). It isn't on their list, as it isn't theirs, but
/// the app needs its entry: its certificate's fingerprint above all, which
/// it checks the computer answering by. What's only for those it's theirs
/// (its networks, MACs, picture, wake and update states, its group and
/// tags, the owner's offline alert, driver installs) is left out.
pub(crate) fn invited_entry(app: &App, user: &User, id: i64, invited: bool) -> ApiResult<Option<Value>> {
    let Some(mut d) = listed_as(app, user, Some(id), invited)?.pop() else { return Ok(None) };
    if !invited {
        return serde_json::to_value(&d).map(Some).map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()));
    }
    d.lan = Vec::new();
    d.macs = Vec::new();
    d.can_wake = false;
    d.picture = None;
    d.wake_via = None;
    d.update = None;
    d.upgrade = None;
    d.shared_with = 0;
    // The owner's own: how they file it, their offline alert, installs.
    d.group = String::new();
    d.tags = Vec::new();
    d.watch = false;
    d.controller_support = None;
    d.display_support = None;
    serde_json::to_value(&d).map(Some).map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))
}

/// [listed], and with [invited], computer [only] even when [user] can't
/// reach it by their own access ([invited_entry]).
fn listed_as(app: &App, user: &User, only: Option<i64>, invited: bool) -> ApiResult<Vec<Listed>> {
    // The server's builds, to tell whose agent is behind.
    let builds: Builds = crate::deploy::ARCHES.iter().map(|a| (*a, app.builds.get(app, a))).collect();
    let db = app.db.lock().unwrap();
    let agents = app.agents.lock().unwrap();
    let upgrades = app.upgrades.lock().unwrap();
    let mut listed = listed_in(&db, &agents, &upgrades, &builds, user, only, invited)?;
    // Restarts: where each has got to, and forgotten once no use.
    let mut restarts = app.restarts.lock().unwrap();
    restarts.retain(|_, r| !r.gone(now()));
    for d in &mut listed {
        d.restart = restarts.get(&d.id).map(|r| r.view(d.online, now()));
    }
    Ok(listed)
}

/// The server's agent builds, by platform.
type Builds = std::collections::HashMap<&'static str, Option<crate::deploy::Build>>;

/// [listed] from the database, the computers online now and the builds.
fn listed_in(
    db: &rusqlite::Connection,
    agents: &std::collections::HashMap<i64, crate::agents::Live>,
    upgrades: &std::collections::HashMap<i64, Value>,
    builds: &Builds,
    user: &User,
    only: Option<i64>,
    invited: bool,
) -> ApiResult<Vec<Listed>> {
    // Each computer's latest connection by this person, in one pass. Only
    // since both were made: an id is used again after a person or computer
    // is removed, and their old events stay (as activity.rs guards too).
    let used: std::collections::HashMap<i64, i64> = db
        .prepare(
            "SELECT e.device_id, MAX(e.at) FROM events e JOIN devices d ON d.id = e.device_id
             WHERE e.actor_id = ?1 AND e.kind = 'connect' AND e.at >= d.created
               AND e.at >= (SELECT created FROM users WHERE id = ?1)
             GROUP BY e.device_id",
        )?
        .query_map(params![user.id], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    let commands_on = crate::commands::enabled(db);
    let mut stmt = db.prepare(&format!(
        "SELECT d.id, d.name, u.name, d.grp, d.access, d.about, d.last_seen, d.fingerprint, d.owner_id,
            (SELECT COUNT(*) FROM device_shares s WHERE s.device_id = d.id), d.temporary, d.agent, d.tags, d.machine, d.watch,
            (SELECT p.at FROM device_pictures p WHERE p.device_id = d.id),
            (SELECT w.via FROM device_wake_via w WHERE w.device_id = d.id AND w.user_id = ?2),
            (SELECT l.from_device FROM join_links l WHERE l.device_id = d.id)
         FROM devices d JOIN users u ON u.id = d.owner_id WHERE ({REACHABLE} OR (?4 AND d.id = ?3)) AND (?3 IS NULL OR d.id = ?3)
         ORDER BY d.name COLLATE NOCASE"
    ))?;
    let devices = stmt
        .query_map(params![user.admin(), user.id, only, invited], |r| {
            let id: i64 = r.get(0)?;
            let live = agents.get(&id);
            let about: Value = serde_json::from_str(&r.get::<_, String>(5)?).unwrap_or(Value::Null);
            let agent: Value = serde_json::from_str(&r.get::<_, String>(11)?).unwrap_or(Value::Null);
            let temporary: bool = r.get(10)?;
            let build = builds.get(crate::deploy::platform(&about).as_str()).and_then(Option::as_ref);
            let commands = (commands_on && !temporary && (user.admin() || r.get::<_, i64>(8)? == user.id)).then(|| crate::commands::verdict(&about));
            let running = agent["build"].as_str().filter(|b| !b.is_empty());
            Ok(Listed {
                id,
                name: r.get(1)?,
                owner: r.get(2)?,
                group: r.get(3)?,
                tags: split_tags(&r.get::<_, String>(12)?),
                access: r.get(4)?,
                about,
                fingerprint: r.get(7)?,
                owner_id: r.get(8)?,
                mine: r.get::<_, i64>(8)? == user.id,
                manage: user.admin() || r.get::<_, i64>(8)? == user.id,
                shared_with: r.get(9)?,
                last_used: used.get(&id).copied(),
                temporary,
                agent: (!temporary).then(|| crate::deploy::agent_state(build, running)),
                agent_version: agent["version"].as_str().map(str::to_owned),
                runs_as: agent["runs_as"].as_str().map(str::to_owned),
                power: !temporary && agent["power"] == true,
                boot: agent["boot"].as_str().map(str::to_owned),
                safe_mode: live.is_some() && agent["safe_mode"] == true,
                safe_boot: !temporary && agent["safe_boot"] == true,
                restart: None,
                commands,
                online: live.is_some(),
                viewer: live.and_then(|a| a.viewer.clone()),
                people: live.map(|a| a.people.iter().map(|p| json!({ "name": p.name, "control": p.control })).collect()).unwrap_or_default(),
                last_seen: if live.is_some() { now() } else { r.get(6)? },
                can_wake: live.is_none() && wake_nets(&r.get::<_, String>(13)?).iter().any(|n| n.mac.is_some()),
                lan: networks(&r.get::<_, String>(13)?).iter().filter_map(|n| n.v4.map(|a| a.to_string())).collect(),
                macs: wake_macs(&r.get::<_, String>(13)?),
                watch: r.get(14)?,
                picture: r.get(15)?,
                update: live.and_then(|a| a.update.clone()).filter(|_| crate::deploy::agent_state(build, running) == "behind"),
                controller_support: live.and_then(|a| a.controller_support.as_ref()).map(controller_status),
                display_support: live.and_then(|a| a.display_support.as_ref()).map(controller_status),
                upgrade: upgrades.get(&id).map(upgrade_status).filter(|s| s["state"] != "done"),
                wake_via: r.get(16)?,
                handed_from: if temporary { r.get(17)? } else { None },
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(devices)
}

/// A computer's page: what the list says, and its hardware, disks and
/// addresses (as its agent last said), where it connects from, its notes,
/// who it's shared with, and, for whoever manages it, what's happened
/// with it lately (connections, updates, sharing).
pub async fn detail(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let device = listed(&app, &user, Some(id))?
        .pop()
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))?;
    let db = app.db.lock().unwrap();
    let (machine, address, notes, diagnostics): (String, Option<String>, String, Option<i64>) = db.query_row(
        "SELECT machine, address, notes, diagnostics_until FROM devices WHERE id = ?1",
        params![id],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
    )?;
    let shared_with = db
        .prepare(
            "SELECT u.name FROM device_shares s JOIN users u ON u.id = s.user_id
             WHERE s.device_id = ?1 ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map(params![id], |r| r.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    let history = if device.manage {
        db.prepare(
            "SELECT at, actor_name, kind, detail FROM events WHERE device_id = ?1
             AND kind IN (SELECT value FROM json_each(?2))
             ORDER BY at DESC LIMIT 40",
        )?
        .query_map(params![id, serde_json::to_string(crate::activity::HISTORY_KINDS).unwrap_or_default()], |r| {
            Ok(json!({
                "at": r.get::<_, i64>(0)?,
                "who": r.get::<_, Option<String>>(1)?,
                "kind": r.get::<_, String>(2)?,
                "detail": serde_json::from_str::<Value>(&r.get::<_, String>(3)?).unwrap_or(Value::Null),
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?
    } else {
        Vec::new()
    };
    let mut out = serde_json::to_value(&device).map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    // What a wake goes to (the server's choice, remembered cards included),
    // for the app and the web to use rather than choose again from the
    // latest report; the remembered cards stay on the server.
    let (wake_at, wake_mac) = wake_address(&wake_nets(&machine));
    out["wake"] = json!({ "address": wake_at.map(|a| a.to_string()), "mac": wake_mac });
    let mut shown: Value = serde_json::from_str(&machine).unwrap_or(Value::Null);
    if let Some(m) = shown.as_object_mut() {
        m.remove("seen");
    }
    out["machine"] = shown;
    out["address"] = json!(address);
    // Its owner's notes (people keep door codes there) and who else it's
    // shared with are for those who manage it, not everyone it's shared with.
    out["notes"] = json!(if device.manage { notes } else { String::new() });
    let diagnostics = diagnostics.filter(|u| *u > now());
    out["diagnostics_until"] = json!(diagnostics);
    out["diagnostics_keep"] = json!(diagnostics == Some(DIAGNOSTICS_KEEP));
    out["shared_names"] = json!(if device.manage { shared_with } else { Vec::new() });
    out["history"] = json!(history);
    // Its latest runs (Run Command), for whoever may see them.
    if device.manage {
        out["recent_commands"] = json!(crate::commands::recent_for(&db, id, 5)?);
    }
    drop(db);
    // How quickly it's been answering the server, the last hour.
    if let Some(live) = app.agents.lock().unwrap().get(&id) {
        out["latency"] = json!(live.latency.iter().map(|(at, ms)| json!([at, ms])).collect::<Vec<_>>());
    }
    Ok(Json(out))
}

/// One at a time per computer (Ping, Check From the Network): held while
/// it runs, and let go however the request ends (a closed tab drops it).
struct Busy(&'static std::sync::Mutex<Vec<i64>>, i64);

impl Busy {
    fn take(set: &'static std::sync::Mutex<Vec<i64>>, id: i64) -> Option<Self> {
        let mut busy = set.lock().unwrap();
        if busy.contains(&id) {
            return None;
        }
        busy.push(id);
        Some(Self(set, id))
    }
}

impl Drop for Busy {
    fn drop(&mut self) {
        self.0.lock().unwrap().retain(|d| *d != self.1);
    }
}

/// Check From the Network, for a computer that's offline here: something on
/// its network pings its address, to tell asleep or off from on with its
/// agent not connected. For whoever may wake it, in a wake's order: their
/// Wake Through for it, the same machine saved as a host with one, one of
/// their own computers on its network whose agent can (only theirs, unlike
/// a wake's broadcast: a check runs a command on the computer, and its
/// answer is about someone's network), or their Wake Router for its network
/// (whose sign-in is typed each time, `ask` in the answer, as for a wake).
pub async fn probe(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, login: Option<Json<crate::gateway::WakeLogin>>) -> ApiResult<Json<Value>> {
    let (name, machine): (String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name, machine FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
    };
    if app.agents.lock().unwrap().contains_key(&id) {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is online.")));
    }
    static PROBING: std::sync::Mutex<Vec<i64>> = std::sync::Mutex::new(Vec::new());
    let Some(_busy) = Busy::take(&PROBING, id) else {
        return Err(ApiError::new(StatusCode::TOO_MANY_REQUESTS, format!("{name} is being checked already.")));
    };
    let nets = wake_nets(&machine);
    let Some(target) = wake_address(&nets).0 else {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, format!("{name} hasn't reported an address on its network. Connect to it once while it's on.")));
    };
    let login = login.map(|l| l.0).unwrap_or_default();
    // Bound first: the database isn't held over the checks below.
    let via = wake_via_of(&app.db.lock().unwrap(), user.id, id)?;
    if let Some(via) = via {
        let Some(relay) = crate::gateway::relay_host(&app, user.id, &via)? else {
            return Err(ApiError::new(
                StatusCode::CONFLICT,
                format!("The host {name} is woken through isn't there any more. Change Wake Through on its page."),
            ));
        };
        return probe_through_router(&app, relay, target, login).await;
    }
    let macs: Vec<String> = nets.iter().filter_map(|n| n.mac.clone()).collect();
    let saved = saved_host_wake_via(&app.db.lock().unwrap(), user.id, &macs)?;
    if let Some((_, via)) = saved
        && let Some(relay) = crate::gateway::relay_host(&app, user.id, &via)?
    {
        return probe_through_router(&app, relay, target, login).await;
    }
    // One of their own computers on the network it's woken on, whose agent
    // can, and not one only lent for a help session. The agents first, then
    // the database, one at a time (as listed() takes them the other way).
    let wake_nets = wake_networks(&nets, Some(target));
    let online: Vec<(i64, tokio::sync::mpsc::UnboundedSender<String>)> = app
        .agents
        .lock()
        .unwrap()
        .iter()
        .filter(|(aid, live)| **aid != id && live.probe)
        .map(|(aid, live)| (*aid, live.tx.clone()))
        .collect();
    let helper = {
        let db = app.db.lock().unwrap();
        online.into_iter().find_map(|(aid, tx)| {
            let (helper, m, owner, temporary): (String, String, i64, bool) = db
                .query_row("SELECT name, machine, owner_id, temporary FROM devices WHERE id = ?1", params![aid], |r| {
                    Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
                })
                .ok()?;
            (owner == user.id && !temporary && networks(&m).iter().any(|a| shares_lan(a, &wake_nets))).then_some((aid, helper, tx))
        })
    };
    if let Some((aid, helper, tx)) = helper {
        let answer = crate::agents::probe_through(aid, &tx, target)
            .await
            .ok_or_else(|| ApiError::new(StatusCode::GATEWAY_TIMEOUT, format!("{helper} didn't answer.")))?;
        if let Some(why) = answer["error"].as_str() {
            return Err(ApiError::new(StatusCode::BAD_GATEWAY, format!("{helper}: {why}")));
        }
        return Ok(Json(json!({ "via": helper, "through": "computer", "address": target.to_string(), "replies": answer["replies"] })));
    }
    let mut trace = crate::server_log::WakeTrace::new(&name);
    if let (Some(relay), _) = crate::gateway::wake_router_for(&app, user.id, None, Some(target), &mut trace)? {
        return probe_through_router(&app, relay, target, login).await;
    }
    Err(ApiError::new(
        StatusCode::CONFLICT,
        format!("Nothing on {name}'s network can check it: none of your computers there with an up-to-date agent is online, and no Wake Router of yours serves it."),
    ))
}

/// What a router or SSH host runs to ping [target] four times, a second
/// for each: Linux's and BusyBox's ping, or BSD's and macOS's (whose -W is
/// in milliseconds, so a whole wait instead). The app runs the same
/// (ping_output.dart routerPingCommand).
pub(crate) fn router_ping_command(target: std::net::Ipv4Addr) -> String {
    format!("case \"$(uname -s 2>/dev/null)\" in Darwin|*BSD) ping -c 4 -t 5 {target};; *) ping -c 4 -W 1 {target};; esac")
}

/// The same for a Windows host (OpenSSH's cmd), when the first wasn't
/// understood.
pub(crate) fn windows_ping_command(target: std::net::Ipv4Addr) -> String {
    format!("ping -n 4 -w 1000 {target}")
}

/// Whether ping ran and summed up (every ping, in every language, gives
/// the share lost as a percentage), rather than the command failing.
pub(crate) fn ping_ran(out: &str) -> bool {
    out.contains('%')
}

/// Pings [target] from [relay] over SSH (a router has ping, BusyBox's
/// included), signed in as [login] says, or asks for its sign-in.
async fn probe_through_router(app: &Arc<App>, relay: crate::gateway::Relay, target: std::net::Ipv4Addr, login: crate::gateway::WakeLogin) -> ApiResult<Json<Value>> {
    let session = match crate::gateway::sign_in_relay(app, &relay, login).await? {
        Ok(session) => session,
        Err(ask) => return Ok(Json(ask)),
    };
    let limit = std::time::Duration::from_secs(15);
    let mut ran = crate::wake_router::exec(&session, &router_ping_command(target), limit).await;
    if ran.as_ref().is_ok_and(|(_, out, _)| !ping_ran(out)) {
        ran = crate::wake_router::exec(&session, &windows_ping_command(target), limit).await;
    }
    let _ = session.disconnect(russh::Disconnect::ByApplication, "", "en").await;
    let (_, out, _) = ran.map_err(|why| ApiError::new(StatusCode::BAD_GATEWAY, format!("Couldn't check through {}: {why}.", relay.label)))?;
    if !ping_ran(&out) {
        return Err(ApiError::new(StatusCode::BAD_GATEWAY, format!("{} couldn't run ping.", relay.label)));
    }
    let replies = periscope_core::ping::replies(&out, 4);
    Ok(Json(json!({ "via": relay.label, "through": "router", "router": relay.client, "address": target.to_string(), "replies": replies })))
}

/// Ping on a computer's page: ten pings through its connection to the
/// server, each answer's time in milliseconds (null for one that didn't
/// come). For anyone who can see it (it touches nothing but its own
/// connection); one at a time per computer.
pub async fn ping(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    listed(&app, &user, Some(id))?
        .pop()
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))?;
    static PINGING: std::sync::Mutex<Vec<i64>> = std::sync::Mutex::new(Vec::new());
    let Some(_busy) = Busy::take(&PINGING, id) else {
        return Err(ApiError::new(StatusCode::TOO_MANY_REQUESTS, "It's being pinged already."));
    };
    let replies = crate::agents::ping_now(&app, id, 10).await;
    match replies {
        Some(replies) => Ok(Json(json!({ "replies": replies }))),
        None => Err(ApiError::new(StatusCode::CONFLICT, "It's offline.")),
    }
}

/// How long diagnostics stay on when turned on from a computer's page for
/// a while.
const DIAGNOSTICS_MINUTES: i64 = 60;

/// `diagnostics_until` when detailed logging is kept on until turned off:
/// the year 3000, so whatever reads it as a time still reads it as on.
pub(crate) const DIAGNOSTICS_KEEP: i64 = 32_503_680_000;

/// Until when detailed logging is on, turned on (for an hour, or kept on)
/// or off from a computer's page.
pub(crate) fn diagnostics_until(on: bool, keep: bool, now: i64) -> Option<i64> {
    match (on, keep) {
        (false, _) => None,
        (true, true) => Some(DIAGNOSTICS_KEEP),
        (true, false) => Some(now + DIAGNOSTICS_MINUTES * 60),
    }
}

/// What's said to a computer's agent of [until]: the minutes left (0:
/// off), and whether it's kept on (an agent from before Keep On reads the
/// minutes, a day at most).
pub(crate) fn diagnostics_message(until: Option<i64>, now: i64) -> Value {
    let (minutes, keep) = match until.filter(|u| *u > now) {
        Some(DIAGNOSTICS_KEEP) => (24 * 60, true),
        Some(u) => ((u - now + 59) / 60, false),
        None => (0, false),
    };
    json!({ "type": "diagnostics", "minutes": minutes, "keep": keep })
}

/// Until when detailed logging is on, as an agent says it is ([minutes]
/// left, kept on with [keep]); [was] is what it was. An agent from before
/// Keep On says no `keep`, and the minutes it was told: kept on stays so.
pub(crate) fn diagnostics_reported(minutes: i64, keep: Option<bool>, was: Option<i64>, now: i64) -> Option<i64> {
    if keep == Some(true) || (keep.is_none() && minutes > 0 && was == Some(DIAGNOSTICS_KEEP)) {
        Some(DIAGNOSTICS_KEEP)
    } else {
        (minutes > 0).then(|| now + minutes * 60)
    }
}

/// Detailed logging on a computer's agent, for an hour or kept on until
/// turned off, or off: from its page, by whoever manages it.
#[derive(Deserialize)]
pub struct Diagnostics {
    on: bool,
    #[serde(default)]
    keep: bool,
}

pub async fn diagnostics(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(d): Json<Diagnostics>,
) -> ApiResult<Json<Value>> {
    let until = diagnostics_until(d.on, d.keep, now());
    {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.execute("UPDATE devices SET diagnostics_until = ?1 WHERE id = ?2", params![until, id])?;
        let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
        let kind = if d.on { "diagnostics_on" } else { "diagnostics_off" };
        let detail = if d.on && d.keep { json!({ "keep": true }) } else { json!({}) };
        activity::record(&db, Actor::User(&user), kind, Some((id, &name)), detail, &ip);
    }
    // Now, if it's online; when it's next on, otherwise (agents.rs).
    match app.agents.lock().unwrap().get(&id) {
        Some(live) => {
            let _ = live.tx.send(diagnostics_message(until, now()).to_string());
        }
        None => {
            app.diagnostics_pending.lock().unwrap().insert(id);
        }
    }
    Ok(Json(json!({ "ok": true, "until": until, "keep": until == Some(DIAGNOSTICS_KEEP) })))
}

/// Who is connected to which computer right now, longest first: every one
/// for an admin, those on their own computers for anyone else.
pub async fn sessions(State(app): State<Arc<App>>, user: User) -> ApiResult<Json<Value>> {
    // One row per person on (Together: several on one computer), whoever's
    // in control marked.
    // Which is this person's own (the app and the web console show theirs
    // under Yours, not twice).
    let live: Vec<(i64, String, i64, bool, bool, bool)> = app
        .agents
        .lock()
        .unwrap()
        .iter()
        .flat_map(|(id, l)| {
            let you = |name: &str| crate::agents::user_of(&l.vouched, name) == Some(user.id);
            let people: Vec<_> = if l.people.is_empty() {
                l.viewer.iter().map(|v| (*id, v.clone(), l.since, true, l.together, you(v))).collect()
            } else {
                l.people.iter().map(|p| (*id, p.name.clone(), p.since, p.control, l.together, you(&p.name))).collect()
            };
            people
        })
        .collect();
    let db = app.db.lock().unwrap();
    let mut rows = Vec::new();
    for (id, viewer, since, control, together, you) in live {
        let found: Option<(String, String, String, i64)> = db
            .query_row(
                "SELECT d.name, d.about, u.name, d.owner_id FROM devices d JOIN users u ON u.id = d.owner_id WHERE d.id = ?1",
                params![id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .optional()?;
        let Some((device, about, owner, owner_id)) = found else { continue };
        if !user.admin() && owner_id != user.id {
            continue;
        }
        let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
        rows.push(json!({ "device_id": id, "device": device, "owner": owner, "viewer": viewer, "since": since, "os": about["id"], "control": control, "alone": !together, "you": you }));
    }
    rows.sort_by_key(|r| r["since"].as_i64().unwrap_or(0));
    Ok(Json(json!({ "sessions": rows })))
}

/// Whose session to end, of those on a computer (Together): everyone's when
/// not said.
#[derive(serde::Deserialize, Default)]
pub struct EndFor {
    who: Option<String>,
}

/// Ends the session on a computer: the viewer is let go, and can connect
/// again (this is not a ban). With `?who=`, that one person's alone, the
/// others staying on (an agent from before Together lets everyone go).
pub async fn disconnect(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    axum::extract::Query(end): axum::extract::Query<EndFor>,
) -> ApiResult<Json<Value>> {
    let name: String = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?
    };
    let viewer = {
        let agents = app.agents.lock().unwrap();
        let Some(live) = agents.get(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
        };
        match end.who {
            Some(who) => {
                if !live.everyone().contains(&who.as_str()) {
                    return Err(ApiError::new(StatusCode::CONFLICT, format!("{who} isn't connected to {name} any more.")));
                }
                live.end_for(&who);
                who
            }
            None => {
                let Some(viewer) = live.viewer.clone() else {
                    return Err(ApiError::new(StatusCode::CONFLICT, format!("Nobody is connected to {name}.")));
                };
                let _ = live.tx.send(json!({ "type": "disconnect" }).to_string());
                viewer
            }
        }
    };
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "session_ended", Some((id, &name)), json!({ "viewer": viewer }), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// Installs or updates controller support on computer [id] (the driver game
/// controllers need on Windows), for whoever manages it: its agent does it
/// when it says there's something to do, and reports how it goes.
pub async fn controller_support(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    let (name, about): (String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name, about FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
    };
    // A driver for the whole computer: an admin's call, as updating its
    // agent is.
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    let Some(action) = about["gamepad_driver_action"].as_str().map(str::to_owned) else {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} has controller support already, or its agent can't install it.")));
    };
    {
        let mut agents = app.agents.lock().unwrap();
        let Some(live) = agents.get_mut(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
        };
        if live.controller_support.as_ref().is_some_and(|s| !matches!(controller_status(s)["state"].as_str(), Some("done" | "failed"))) {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("Controller support is being installed on {name} already.")));
        }
        live.controller_support = Some(json!({ "state": "sent", "at": crate::auth::now() }));
        let _ = live.tx.send(json!({ "type": "controller_support", "by": user.name }).to_string());
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "controller_support", Some((id, &name)), json!({ "action": action }), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// Whether whoever's at computer [id] is told when someone connects and
/// leaves (its agent keeps it, and says it again in what it can do), for
/// whoever manages it.
#[derive(Deserialize)]
pub struct ConnectionNotices {
    on: bool,
}

pub async fn connection_notices(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(c): Json<ConnectionNotices>,
) -> ApiResult<Json<Value>> {
    let name: String = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        let (name, temporary): (String, bool) = db.query_row("SELECT name, temporary FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?;
        // Someone being helped is always told who's connected.
        if temporary {
            return Err(ApiError::new(StatusCode::CONFLICT, "A help session always says who's connected."));
        }
        name
    };
    {
        let agents = app.agents.lock().unwrap();
        let Some(live) = agents.get(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline. It can be changed when it's online.")));
        };
        let _ = live.tx.send(json!({ "type": "connection_notices", "on": c.on, "by": user.name }).to_string());
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "connection_notices", Some((id, &name)), json!({ "on": c.on }), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// Installs or updates the virtual display driver on computer [id]
/// (Windows: the Virtual Display Driver, which a viewer's display needs),
/// for an admin, as controller support is: its agent (the service, which
/// alone can) does it when it says there's something to do.
pub async fn display_support(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
) -> ApiResult<Json<Value>> {
    let (name, about): (String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name, about FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
    };
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    let Some(action) = about["display_driver_action"].as_str().map(str::to_owned) else {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} has virtual displays already, or its agent can't install them.")));
    };
    {
        let mut agents = app.agents.lock().unwrap();
        let Some(live) = agents.get_mut(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
        };
        if live.display_support.as_ref().is_some_and(|s| !matches!(controller_status(s)["state"].as_str(), Some("done" | "failed"))) {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("Virtual displays are being installed on {name} already.")));
        }
        live.display_support = Some(json!({ "state": "sent", "at": crate::auth::now() }));
        let _ = live.tx.send(json!({ "type": "display_support", "by": user.name }).to_string());
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "display_support", Some((id, &name)), json!({ "action": action }), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// Upgrade to Full Access: a Windows computer's agent, installed for the
/// person signed in, becomes the service for the whole computer (from
/// startup, at the sign-in and lock screens, through admin prompts),
/// keeping its identity, so it stays this computer. Windows asks for an
/// administrator's approval at the computer. An admin's call, as
/// installing controller support is. Done when the computer comes back as
/// the service (agents.rs).
/// Restart and Reconnect: asks the computer's agent to restart the machine.
/// The owner or an admin may; only an agent that runs as the service can do
/// it, and the computer must be online. The session comes back on its own.
pub async fn restart(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let (name, agent): (String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name, agent FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
    };
    let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
    if agent["runs_as"] != "service" {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            format!("{name} can only be restarted from here when its agent runs as the service."),
        ));
    }
    {
        let agents = app.agents.lock().unwrap();
        let Some(live) = agents.get(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
        };
        let _ = live.tx.send(json!({ "type": "restart", "by": user.name }).to_string());
    }
    watch_restart(&app, id, false, &user.name, &agent);
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "restart_asked", Some((id, &name)), json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// What Power can ask of a computer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum PowerAction {
    Sleep,
    Restart,
    /// Windows, from the service: Safe Mode with Networking, once.
    RestartSafe,
    ShutDown,
}

impl PowerAction {
    pub(crate) fn parse(word: &str) -> Option<Self> {
        match word {
            "sleep" => Some(Self::Sleep),
            "restart" => Some(Self::Restart),
            "restart_safe" => Some(Self::RestartSafe),
            "shutdown" => Some(Self::ShutDown),
            _ => None,
        }
    }

    /// The word for it, to the agent and in Activity (as `host_power`'s).
    pub(crate) fn word(self) -> &'static str {
        match self {
            Self::Sleep => "sleep",
            Self::Restart => "restart",
            Self::RestartSafe => "restart_safe",
            Self::ShutDown => "shutdown",
        }
    }

    /// "{name} wouldn't ...".
    fn verb(self) -> &'static str {
        match self {
            Self::Sleep => "go to sleep",
            Self::Restart => "restart",
            Self::RestartSafe => "restart in Safe Mode",
            Self::ShutDown => "shut down",
        }
    }
}

/// What to do about a Power request for [name], from what its agent says of
/// itself ([agent]: its hello's `power` and `runs_as`): ask it (the new
/// request, answered), ask it the old way (Restart, from a service agent
/// that predates Power: nothing comes back), or why not.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum PowerRoute {
    Ask,
    OldRestart,
}

pub(crate) fn power_route(name: &str, agent: &Value, action: PowerAction) -> Result<PowerRoute, String> {
    // Only a Windows computer whose agent runs as the service (and knows
    // the request) restarts in Safe Mode.
    if action == PowerAction::RestartSafe && agent["safe_boot"] != true {
        return Err(if agent["power"] == true {
            format!("{name} can't restart in Safe Mode from here: only a Windows computer with Periscope Agent installed as the service can.")
        } else {
            format!("{name}'s agent is too old for this. Update the agent, then try again.")
        });
    }
    if agent["power"] == true {
        return Ok(PowerRoute::Ask);
    }
    if action == PowerAction::Restart && agent["runs_as"] == "service" {
        return Ok(PowerRoute::OldRestart);
    }
    Err(format!("{name}'s agent is too old for this. Update the agent, then try again."))
}

/// The sentence for an agent's refusal ([why]: its word, with [detail] for
/// "failed").
pub(crate) fn power_refusal(name: &str, action: PowerAction, why: &str, detail: &str) -> String {
    let verb = action.verb();
    match why {
        "needs_service" => format!(
            "{name} wouldn't {verb}: its agent runs as the person signed in there, and the system didn't allow it (someone else may be signed in too, or it asks for a password). Install Periscope Agent as the service on it to do this from here."
        ),
        "not_allowed" => format!("{name} wouldn't {verb}: its system doesn't allow it."),
        "unsupported" => format!("{name} can't {verb}: its system says it has no way to."),
        _ if detail.trim().is_empty() => format!("{name} couldn't {verb}."),
        _ => format!("{name} couldn't {verb}: {}", detail.trim().trim_end_matches('.').to_owned() + "."),
    }
}

#[derive(Deserialize)]
pub struct PowerAsk {
    /// sleep, restart or shutdown.
    action: String,
}

/// How long an agent has to say what became of a Power request.
const POWER_ANSWER: std::time::Duration = std::time::Duration::from_secs(10);

/// The computer [id] as Power may ask it, for [user]: its name and what its
/// agent says of itself. Only whoever manages it (its owner or an admin;
/// someone it's shared with is told it isn't there, as every other
/// managing request), and never a help session's computer, which is only
/// lent.
pub(crate) fn power_target(db: &rusqlite::Connection, user: &User, id: i64) -> ApiResult<(String, Value)> {
    manageable(db, user, id)?;
    let (name, agent, temporary): (String, String, bool) = db.query_row("SELECT name, agent, temporary FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?;
    if temporary {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is only here for a help session.")));
    }
    Ok((name, serde_json::from_str(&agent).unwrap_or(Value::Null)))
}

/// What came of a Power request once asked.
#[derive(Debug, PartialEq)]
pub(crate) enum PowerHeard {
    /// The agent's answer.
    Answer(Value),
    /// No answer, and the computer is gone from the server: it may have gone
    /// down before its answer got out, or its network may have dropped.
    /// Neither is known, so it is said as asked, not done.
    Gone,
    /// No answer, and the computer is still connected.
    Silent,
}

/// Waits up to [wait] for the agent's answer on [answer]; without one,
/// whether it's still connected ([connected], asked then) tells
/// [PowerHeard::Gone] from [PowerHeard::Silent].
pub(crate) async fn power_heard(answer: tokio::sync::oneshot::Receiver<Result<String, String>>, wait: std::time::Duration, connected: impl Fn() -> bool) -> PowerHeard {
    match tokio::time::timeout(wait, answer).await {
        Ok(Ok(Ok(text))) => PowerHeard::Answer(serde_json::from_str(&text).unwrap_or_default()),
        _ if connected() => PowerHeard::Silent,
        _ => PowerHeard::Gone,
    }
}

/// Power: asks the computer's own agent to put it to sleep, restart it or
/// shut it down. For whoever manages the computer (power_target); the
/// computer must be online. An agent that is the service can; one that
/// runs as the person signed in asks the system as that person, and its
/// refusal comes back in words. An agent from before Power is told to
/// update (a service one still restarts, the old way). Answered `{ok}`
/// once the agent has accepted, or `{ok, answered: false}` when it went
/// offline without a word (asked; whether it's going isn't known), each
/// recorded in Activity.
pub async fn power(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>, Json(ask): Json<PowerAsk>) -> ApiResult<Json<Value>> {
    let action = PowerAction::parse(&ask.action).ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't something Power does."))?;
    let (name, agent) = power_target(&app.db.lock().unwrap(), &user, id)?;
    let tx = app.agents.lock().unwrap().get(&id).map(|a| a.tx.clone()).ok_or_else(|| ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")))?;
    let record = |app: &App, answered: bool| {
        let mut detail = json!({ "action": action.word() });
        if !answered {
            detail["answered"] = json!(false);
        }
        activity::record(&app.db.lock().unwrap(), Actor::User(&user), "computer_power", Some((id, &name)), detail, &ip)
    };
    match power_route(&name, &agent, action).map_err(|why| ApiError::new(StatusCode::CONFLICT, why))? {
        PowerRoute::OldRestart => {
            let _ = tx.send(json!({ "type": "restart", "by": user.name }).to_string());
            let restart = watch_restart(&app, id, false, &user.name, &agent);
            record(&app, true);
            return Ok(Json(json!({ "ok": true, "restart": restart })));
        }
        PowerRoute::Ask => {}
    }
    let asked = crate::connect::SESSIONS.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let (answer_tx, answer_rx) = tokio::sync::oneshot::channel();
    app.waiting.lock().unwrap().insert(asked, (id, answer_tx));
    let _ = tx.send(json!({ "type": "power", "id": asked, "action": action.word(), "by": user.name }).to_string());
    let heard = power_heard(answer_rx, POWER_ANSWER, || app.agents.lock().unwrap().contains_key(&id)).await;
    app.waiting.lock().unwrap().remove(&asked);
    let answer = match heard {
        PowerHeard::Answer(answer) => answer,
        PowerHeard::Gone => {
            record(&app, false);
            // Gone without a word: watched as a restart all the same (it
            // most likely is one; if not, the wait says it's late).
            let restart = matches!(action, PowerAction::Restart | PowerAction::RestartSafe).then(|| watch_restart(&app, id, action == PowerAction::RestartSafe, &user.name, &agent));
            return Ok(Json(json!({ "ok": true, "answered": false, "restart": restart })));
        }
        PowerHeard::Silent => return Err(ApiError::new(StatusCode::GATEWAY_TIMEOUT, format!("{name} didn't answer."))),
    };
    if answer["ok"] != true {
        return Err(ApiError::new(StatusCode::CONFLICT, power_refusal(&name, action, answer["why"].as_str().unwrap_or(""), answer["detail"].as_str().unwrap_or(""))));
    }
    record(&app, true);
    let restart = matches!(action, PowerAction::Restart | PowerAction::RestartSafe).then(|| watch_restart(&app, id, action == PowerAction::RestartSafe, &user.name, &agent));
    Ok(Json(json!({ "ok": true, "restart": restart })))
}

/// Watches computer [id], just asked to restart by [by] (in Safe Mode:
/// [safe]) from the start its [agent] last said, until it's back
/// (restart.rs); where it has got to, as its listing shows it.
fn watch_restart(app: &App, id: i64, safe: bool, by: &str, agent: &Value) -> Value {
    let r = crate::restart::Restart::new(now(), safe, by, agent["boot"].as_str());
    let online = app.agents.lock().unwrap().contains_key(&id);
    let view = r.view(online, now());
    app.restarts.lock().unwrap().insert(id, r);
    view
}

pub async fn upgrade(State(app): State<Arc<App>>, user: User, ip: ClientIp, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let (name, about, agent): (String, String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name, about, agent FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
    };
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let about: Value = serde_json::from_str(&about).unwrap_or(Value::Null);
    let agent: Value = serde_json::from_str(&agent).unwrap_or(Value::Null);
    if agent["runs_as"] != "person" {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name}'s agent can't be upgraded from here.")));
    }
    if about["id"] != "windows" {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            format!("On Linux, run {} in a terminal at {name}.", "periscope-agent install-service"),
        ));
    }
    // Agents before upgrades, as listing computers takes them.
    {
        let agents = app.agents.lock().unwrap();
        let Some(live) = agents.get(&id) else {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")));
        };
        let mut upgrades = app.upgrades.lock().unwrap();
        if upgrades.get(&id).is_some_and(|s| !matches!(upgrade_status(s)["state"].as_str(), Some("done" | "failed"))) {
            return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is being upgraded already.")));
        }
        upgrades.insert(id, json!({ "state": "sent", "at": crate::auth::now() }));
        let _ = live.tx.send(json!({ "type": "upgrade", "by": user.name }).to_string());
    }
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "upgrade_asked", Some((id, &name)), json!({}), &ip);
    Ok(Json(json!({ "ok": true })))
}

/// How long an upgrade can go without the computer coming back as the
/// service: its agent's wait for an approval gives up after 10 minutes.
const UPGRADE_GIVE_UP: i64 = 15 * 60;

/// Where an upgrade has got to; one with no word for too long, failed.
pub(crate) fn upgrade_status(s: &Value) -> Value {
    let under_way = !matches!(s["state"].as_str(), Some("done" | "failed"));
    if under_way && crate::auth::now() - s["at"].as_i64().unwrap_or(0) > UPGRADE_GIVE_UP {
        return json!({ "state": "failed", "detail": "the computer didn't come back as the service" });
    }
    s.clone()
}

/// How long an install can go without word from the agent before it's
/// taken as failed: an agent too old to take the ask never answers "sent",
/// and its own wait for an approval gives up after 10 minutes.
const CONTROLLER_SUPPORT_GIVE_UP: i64 = 15 * 60;

/// Where installing controller support has got to, as last said; one with
/// no word for too long, failed (so the page offers Try Again).
fn controller_status(s: &Value) -> Value {
    let under_way = !matches!(s["state"].as_str(), Some("done" | "failed"));
    if under_way && crate::auth::now() - s["at"].as_i64().unwrap_or(0) > CONTROLLER_SUPPORT_GIVE_UP {
        return json!({ "state": "failed", "detail": "the computer stopped answering about it" });
    }
    s.clone()
}

/// Which of their saved SSH hosts [user] wakes computer [id] through (its
/// Wake Through, by the id the app keeps for it), if they set one.
pub(crate) fn wake_via_of(db: &rusqlite::Connection, user: i64, id: i64) -> rusqlite::Result<Option<String>> {
    db.query_row("SELECT via FROM device_wake_via WHERE user_id = ?1 AND device_id = ?2", params![user, id], |r| r.get(0))
        .optional()
}

/// A computer's Wake Through: one of the person's own saved SSH hosts (by the
/// id the app keeps for it), or none for the automatic choice.
#[derive(Deserialize)]
pub struct WakeVia {
    via: Option<String>,
}

/// Sets the host [user] wakes computer [id] through, or with none clears it.
/// Each person's own: someone else who may wake it keeps their own choice.
fn put_wake_via(db: &rusqlite::Connection, user: &User, id: i64, via: Option<&str>) -> ApiResult<()> {
    manageable(db, user, id)?;
    match via.map(str::trim).filter(|v| !v.is_empty()) {
        None => {
            db.execute("DELETE FROM device_wake_via WHERE user_id = ?1 AND device_id = ?2", params![user.id, id])?;
        }
        Some(via) => {
            if crate::gateway::relay_in(db, user.id, via)?.is_none() {
                return Err(ApiError::new(StatusCode::BAD_REQUEST, "Wake Through has to be one of your own saved SSH hosts."));
            }
            db.execute(
                "INSERT INTO device_wake_via (user_id, device_id, via) VALUES (?1, ?2, ?3)
                 ON CONFLICT (user_id, device_id) DO UPDATE SET via = excluded.via",
                params![user.id, id, via],
            )?;
        }
    }
    Ok(())
}

/// Sets or clears a computer's Wake Through, for anyone who may wake it.
pub async fn set_wake_via(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>, Json(w): Json<WakeVia>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    put_wake_via(&db, &user, id, w.via.as_deref())?;
    Ok(Json(json!({ "ok": true, "wake_via": wake_via_of(&db, user.id, id)? })))
}

/// Wakes a sleeping computer with a Wake-on-LAN magic packet. Through the SSH
/// host the person set as its Wake Through when there is one (a router, say),
/// whose sign-in the page types. Otherwise through an online agent that shares
/// its network (the usual way, since the server rarely reaches that network),
/// and straight from the server too when the server is on the same network;
/// and when neither could send it, through the person's Wake Router for its
/// network (Account > Wake Routers), whose sign-in the page types too (the
/// same body as a saved host's wake). Needs a MAC address the computer
/// reported while it was on, and that it was left set to wake from the
/// network.
pub async fn wake(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    login: Option<Json<crate::gateway::WakeLogin>>,
) -> Response {
    let mut trace = WakeTrace::new(format!("computer #{id}"));
    let result = wake_device(&app, &user, &ip, id, login.map(|l| l.0).unwrap_or_default(), &mut trace).await;
    trace.answer(result)
}

/// The wake of computer [id] (see [wake]), each step written to [trace].
pub(crate) async fn wake_device(app: &Arc<App>, user: &User, ip: &ClientIp, id: i64, login: crate::gateway::WakeLogin, trace: &mut WakeTrace) -> ApiResult<Json<Value>> {
    // A resend while the page waits for it: not written to Activity again.
    let again = login.again;
    let (name, machine): (String, String) = {
        let db = app.db.lock().unwrap();
        manageable(&db, user, id)?;
        db.query_row("SELECT name, machine FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))?
    };
    trace.named(&name);
    trace.line(format!("asked by {} (computer #{id}{})", user.username, if again { ", resend" } else { "" }));
    if app.agents.lock().unwrap().contains_key(&id) {
        return Err(ApiError::new(StatusCode::CONFLICT, format!("{name} is already on.")));
    }
    trace.line(format!("networks it reported: {}", reported_networks(&machine)));
    let nets = wake_nets(&machine);
    if nets.iter().all(|n| n.mac.is_none()) {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            format!("{name} hasn't reported a network address to wake from. Connect to it once while it's on."),
        ));
    }
    let (target, wake_mac) = wake_address(&nets);
    // The host this person picked to wake it through comes first.
    let via = wake_via_of(&app.db.lock().unwrap(), user.id, id)?;
    if let Some(via) = via {
        let Some(relay) = crate::gateway::relay_host(app, user.id, &via)? else {
            trace.line(format!("its Wake Through ({via}) isn't one of {}'s SSH hosts any more", user.username));
            return Err(ApiError::new(
                StatusCode::CONFLICT,
                format!("The host {name} is woken through isn't there any more. Change Wake Through on its page."),
            ));
        };
        let mac = wake_mac.unwrap_or_default();
        trace.line(format!("MAC {mac} (from the agent's report), target {}", target.map(|t| t.to_string()).unwrap_or_else(|| "unknown".into())));
        trace.line(format!("route: through {} at {} (its Wake Through)", relay.label, relay.at()));
        let woken = crate::gateway::Woken { kind: "wake_sent", device: Some((id, &name)), detail: json!({}) };
        return crate::gateway::wake_through(app, user, ip, relay, &name, &mac, target, login, woken, trace).await;
    }
    let macs: Vec<String> = nets.iter().filter_map(|n| n.mac.clone()).collect();
    // The same machine saved as a host here, with a Wake Through (the app's
    // choice, kept with the host): through that, as the app wakes it.
    let saved = saved_host_wake_via(&app.db.lock().unwrap(), user.id, &macs)?;
    let relay = match &saved {
        Some((_, via)) => crate::gateway::relay_host(app, user.id, via)?,
        None => None,
    };
    if let (Some((host, _)), Some(relay)) = (saved, relay) {
        let mac = wake_mac.unwrap_or_default();
        trace.line(format!("MAC {mac} (from the agent's report), target {}", target.map(|t| t.to_string()).unwrap_or_else(|| "unknown".into())));
        trace.line(format!("route: through {} at {} (the Wake Through of {host}, the same machine saved as a host)", relay.label, relay.at()));
        let woken = crate::gateway::Woken { kind: "wake_sent", device: Some((id, &name)), detail: json!({}) };
        return crate::gateway::wake_through(app, user, ip, relay, &name, &mac, target, login, woken, trace).await;
    }
    trace.line(format!("MACs {} (from the agent's report), target {}", macs.join(", "), target.map(|t| t.to_string()).unwrap_or_else(|| "unknown".into())));
    // Sent on every network it shares with the server or an agent, as
    // before, but only the network of the address it wakes at (its wired
    // one, first) counts: a computer on Wi-Fi beside the server and wired
    // elsewhere wakes on the wired network, which a broadcast here never
    // reaches, so a Wake Router or the send across goes too.
    let wake_nets = wake_networks(&nets, target);
    let (from, server_on_target) = server_here(&nets, target, address_toward);
    let report = pass_wake(
        app,
        &macs,
        target,
        None,
        from,
        server_on_target,
        trace,
        |agent_nets| agent_nets.iter().any(|a| shares_lan(a, &nets)),
        |agent_nets| agent_nets.iter().any(|a| shares_lan(a, &wake_nets)),
    );
    let detail = json!({ "asked": report.asked, "skipped": report.skipped, "direct": report.direct, "server": report.server.map(|s| s.to_string()) });
    if !report.reached {
        let (router, has_routers) = crate::gateway::wake_router_for(app, user.id, None, target, trace)?;
        if let (Some(relay), Some(mac)) = (router, wake_mac.clone()) {
            let woken = crate::gateway::Woken { kind: "wake_sent", device: Some((id, &name)), detail };
            return crate::gateway::wake_through(app, user, ip, relay, &name, &mac, target, login, woken, trace).await;
        }
        // No way onto its network: to its network's broadcast address and
        // straight to its address, as the app sends it too.
        if let (Some(to), Some(mac)) = (target, wake_mac)
            && send_across(&mac, to, trace)
        {
            let network = network_broadcast(to).map(|n| n.to_string());
            if !again {
                let mut detail = detail;
                detail["unicast"] = json!(to.to_string());
                detail["network"] = json!(network);
                activity::record(&app.db.lock().unwrap(), Actor::User(user), "wake_sent", Some((id, &name)), detail, ip);
            }
            return Ok(Json(json!({ "ok": true, "unicast": true, "to": to.to_string(), "network": network })));
        }
        if !again {
            activity::record(&app.db.lock().unwrap(), Actor::User(user), "wake_sent", Some((id, &name)), detail, ip);
        }
        return Err(ApiError::new(StatusCode::CONFLICT, format!("Couldn't wake {name}. {}", report.why_not(target, false, has_routers))));
    }
    if !again {
        activity::record(&app.db.lock().unwrap(), Actor::User(user), "wake_sent", Some((id, &name)), detail, ip);
    }
    Ok(Json(json!({ "ok": true, "relayed": !report.asked.is_empty(), "direct": report.direct, "through": report.asked })))
}

/// Every network a machine report lists, for the server's log: name,
/// address, MAC and kind, with those a wake can't use (VPNs, virtual
/// adapters) marked.
fn reported_networks(machine: &str) -> String {
    let parsed: Value = serde_json::from_str(machine).unwrap_or_default();
    let list: Vec<String> = parsed["addresses"]
        .as_array()
        .map(|a| {
            a.iter()
                .map(|n| {
                    let kind = n["kind"].as_str().unwrap_or("?");
                    format!(
                        "{} {} {} {kind}{}",
                        n["network"].as_str().unwrap_or("?"),
                        n["address"].as_str().unwrap_or("-"),
                        n["mac"].as_str().unwrap_or("no MAC"),
                        if matches!(kind, "wired" | "wifi") { "" } else { " (not used)" }
                    )
                })
                .collect()
        })
        .unwrap_or_default();
    let now = if list.is_empty() { "none".to_owned() } else { list.join("; ") };
    // Cards it reported before and not now (see [with_remembered]), which a
    // wake still goes to.
    let same = |a: &str, b: &str| a.replace('-', ":").eq_ignore_ascii_case(&b.replace('-', ":"));
    let reported: Vec<&str> = parsed["addresses"].as_array().into_iter().flatten().filter_map(|n| n["mac"].as_str()).collect();
    let earlier: Vec<String> = parsed["seen"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|e| e["mac"].as_str().is_some_and(|m| !reported.iter().any(|r| same(r, m))))
        .map(|e| {
            format!(
                "{} {} {} {}",
                e["network"].as_str().unwrap_or("?"),
                e["address"].as_str().unwrap_or("-"),
                e["mac"].as_str().unwrap_or("?"),
                e["kind"].as_str().unwrap_or("?")
            )
        })
        .collect();
    if earlier.is_empty() { now } else { format!("{now}; and before, so still woken: {}", earlier.join("; ")) }
}

/// [name] and what it resolved to, for the server's log.
pub(crate) fn address_text(name: &str, resolved: Option<std::net::Ipv4Addr>) -> String {
    match resolved {
        Some(ip) if ip.to_string() == name => name.to_owned(),
        Some(ip) => format!("{name} = {ip}"),
        None if name.is_empty() => "none".to_owned(),
        None => format!("{name} (not resolved to IPv4)"),
    }
}

/// Where a computer wakes: its wired IPv4 address (the network a sleeping
/// computer wakes on, most often), else its Wi-Fi one, whatever order it
/// listed them in, and the MAC of the network that address is on (else its
/// first MAC).
fn wake_address(nets: &[Net]) -> (Option<std::net::Ipv4Addr>, Option<String>) {
    let target = nets.iter().filter(|n| n.wired).find_map(|n| n.v4).or_else(|| nets.iter().find_map(|n| n.v4));
    // The MAC: the target's when it's wired; else a wired card's (the one
    // that wakes it, often on the same network as its Wi-Fi), else the
    // target's, else any.
    let on_target = nets.iter().find(|n| target.is_some() && n.v4 == target);
    let mac = on_target
        .filter(|n| n.wired)
        .and_then(|n| n.mac.clone())
        .or_else(|| nets.iter().filter(|n| n.wired).find_map(|n| n.mac.clone()))
        .or_else(|| on_target.and_then(|n| n.mac.clone()))
        .or_else(|| nets.iter().find_map(|n| n.mac.clone()));
    (target, mac)
}

/// What a wake did, for saying exactly why it did or didn't reach the computer.
pub(crate) struct WakeReport {
    /// Online agents that were asked to send it (by name), once per packet.
    pub asked: Vec<String>,
    /// Online agents that weren't, as they're not on the computer's network,
    /// with the addresses they report.
    pub skipped: Vec<String>,
    /// Whether the server sent it itself (it is on the computer's network).
    pub direct: bool,
    /// Whether it went out on the network the computer wakes on (the server
    /// or an agent there sent it), rather than only on another of its
    /// networks.
    pub reached: bool,
    /// The address the server reaches networks from.
    pub server: Option<std::net::Ipv4Addr>,
}

impl WakeReport {
    pub fn sent(&self) -> bool {
        !self.asked.is_empty() || self.direct
    }

    /// Why nothing was sent, in words: who was online and where, and where the
    /// server is, against where the computer is.
    /// [host]: a saved host's (which can have a Wake Through of its own);
    /// [has_routers]: the person has Wake Routers, none of which serves it.
    pub fn why_not(&self, target: Option<std::net::Ipv4Addr>, host: bool, has_routers: bool) -> String {
        let mut out = String::new();
        match target {
            Some(t) => out += &format!("The computer is at {t}. "),
            None => out += "The computer's address couldn't be worked out. ",
        }
        out += &match self.server {
            Some(s) => format!("This server is at {s}, which isn't on that network{}. ", if std::path::Path::new("/.dockerenv").exists() { " (Docker gives it a network of its own)" } else { "" }),
            None => "This server's own network couldn't be told. ".to_owned(),
        };
        out += &if self.skipped.is_empty() {
            "None of your computers with the Periscope agent is online. ".to_owned()
        } else {
            format!("Online, but on other networks: {}. ", self.skipped.join(", "))
        };
        if has_routers {
            out += "None of your Wake Routers serves that network. ";
        }
        out += if host {
            "Add a Wake Router on its network (Account > Wake Routers), set Wake Through on the host to a router or another SSH host there, or leave a computer with the agent on there."
        } else {
            "Add a Wake Router on its network (Account > Wake Routers), or leave a computer with the agent on there."
        };
        if std::path::Path::new("/.dockerenv").exists() {
            out += " Or run the server on the host network instead of Docker's own network.";
        }
        out
    }
}

/// Sends a wake packet for each of [macs]: through every online agent whose
/// networks [on_lan] accepts (they send it from inside that network), and
/// straight from the server too, for a computer on the server's own network.
/// [only_owner] limits the agents asked to one person's.
/// [on_target] and [server_on_target]: whether an agent, and the server, are
/// on the network the computer wakes on in particular (the report says it
/// reached that network only then). [target]: the address it's woken at,
/// which the server and the agents there also send to, as the app does.
/// [from]: the server's own address on one of the computer's networks
/// ([server_here]), which it broadcasts from, or none.
#[allow(clippy::too_many_arguments)]
pub(crate) fn pass_wake(
    app: &App,
    macs: &[String],
    target: Option<std::net::Ipv4Addr>,
    only_owner: Option<i64>,
    from: Option<std::net::Ipv4Addr>,
    server_on_target: bool,
    trace: &mut WakeTrace,
    on_lan: impl Fn(&[Net]) -> bool,
    on_target: impl Fn(&[Net]) -> bool,
) -> WakeReport {
    // The agents first, then the database, one at a time: listed() takes
    // them the other way round, and holding both at once could deadlock.
    let agents: Vec<(i64, tokio::sync::mpsc::UnboundedSender<String>)> =
        app.agents.lock().unwrap().iter().map(|(aid, live)| (*aid, live.tx.clone())).collect();
    let online: Vec<(String, Vec<Net>, tokio::sync::mpsc::UnboundedSender<String>)> = {
        let db = app.db.lock().unwrap();
        agents
            .into_iter()
            .filter_map(|(aid, tx)| {
                let (name, m, owner): (String, String, i64) = db.query_row("SELECT name, machine, owner_id FROM devices WHERE id = ?1", params![aid], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))).ok()?;
                if only_owner.is_some_and(|o| o != owner) {
                    return None;
                }
                Some((name, networks(&m), tx))
            })
            .collect()
    };
    let mut asked = Vec::new();
    let mut asked_at = Vec::new();
    let mut skipped = Vec::new();
    let mut asked_on_target = false;
    for (name, agent_nets, tx) in &online {
        let at: Vec<String> = agent_nets.iter().filter_map(|n| n.v4).map(|a| a.to_string()).collect();
        let at = if at.is_empty() { "no address reported".to_owned() } else { at.join(", ") };
        if !on_lan(agent_nets) {
            skipped.push(format!("{name} ({at})"));
            continue;
        }
        // Only an agent on the network it wakes on is told where it is: one
        // elsewhere broadcasts on its own network, as before.
        let there = on_target(agent_nets);
        for mac in macs {
            if tx.send(wake_message(mac, target.filter(|_| there))).is_ok() && !asked.contains(name) {
                asked.push(name.clone());
                asked_at.push(format!("{name} ({at})"));
                asked_on_target |= there;
            }
        }
    }
    let server_on_lan = from.is_some();
    let server = from.or_else(server_ip);
    trace.line(format!(
        "server at {}, {}",
        server.map(|s| s.to_string()).unwrap_or_else(|| "an unknown address".into()),
        match (server_on_lan, server_on_target) {
            (true, true) => "on its network (same /24)",
            (true, false) => "on one of its networks (same /24), not the one it wakes on: broadcasts here too, and goes on",
            _ => "not on its network, so it doesn't broadcast itself",
        }
    ));
    trace.line(match (asked_at.is_empty(), skipped.is_empty()) {
        (true, true) => "agents: none of the owner's computers with the agent is online".to_owned(),
        (true, false) => format!("agents: none on its network; skipped {}", skipped.join(", ")),
        (false, true) => format!("agents: asked {} to send it", asked_at.join(", ")),
        (false, false) => format!("agents: asked {} to send it; skipped (other networks) {}", asked_at.join(", "), skipped.join(", ")),
    });
    // From the server itself only counts where the server is on that network: a
    // broadcast from a Docker container's own bridge never leaves the machine,
    // however well it "sends".
    let broadcast = from.is_some_and(|from| macs.iter().filter(|mac| send_magic(mac, from)).count() > 0);
    if let Some(from) = from {
        trace.line(format!("from the server: broadcast to 255.255.255.255 ports 9/7 from {from} {}", if broadcast { "sent" } else { "failed" }));
    }
    // On the network it wakes on, to that network's broadcast address and
    // straight to it as well, as the app sends them.
    let mut here = false;
    if server_on_target && let Some(to) = target {
        for mac in macs {
            here |= send_here(mac, to, trace);
        }
    }
    let direct = broadcast || here;
    let reached = (direct && server_on_target) || asked_on_target;
    WakeReport { asked, skipped, direct, reached, server }
}

/// What an agent is asked to send: a wake for [mac], with "to", where it's
/// woken at, for its network's broadcast address and a straight send beside
/// the broadcast (an older agent broadcasts only).
fn wake_message(mac: &str, target: Option<std::net::Ipv4Addr>) -> String {
    let mut wake = json!({ "type": "wake", "mac": mac });
    if let Some(to) = target {
        wake["to"] = json!(to.to_string());
    }
    wake.to_string()
}

/// A network a computer is on: its IPv4 (for matching a LAN) and MAC (to
/// wake it).
pub(crate) struct Net {
    pub(crate) v4: Option<std::net::Ipv4Addr>,
    mac: Option<String>,
    /// A wired network (the one a sleeping computer wakes on, most often).
    wired: bool,
}

/// The networks from a machine report, wired and Wi-Fi only (not VPNs,
/// which can't carry a wake packet).
fn networks(machine: &str) -> Vec<Net> {
    let parsed: Value = serde_json::from_str(machine).unwrap_or_default();
    parsed["addresses"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter(|n| matches!(n["kind"].as_str(), Some("wired" | "wifi")))
                .map(|n| Net {
                    v4: n["address"].as_str().and_then(|s| s.parse().ok()),
                    mac: n["mac"].as_str().map(str::to_owned),
                    wired: n["kind"].as_str() == Some("wired"),
                })
                .collect()
        })
        .unwrap_or_default()
}

/// How long a card the computer stopped reporting is still woken: a desktop
/// asleep for weeks still has its wired card.
const REMEMBER_FOR: i64 = 180 * 24 * 3600;

/// How many cards are remembered at most, the newest kept.
const REMEMBER_CARDS: usize = 8;

/// How long a remembered card's address is still where it's woken: an
/// address from longer ago may be another machine's by now (DHCP), or the
/// computer may have moved.
const ADDRESS_FOR: i64 = 30 * 24 * 3600;

/// The [machine] report about to be kept for computer [id], with its wired
/// and Wi-Fi cards remembered under "seen": every card it's reported (by
/// MAC), with the last IPv4 it had there, kept after the computer stops
/// reporting it. Just after waking, a computer can report its Wi-Fi alone
/// (its wired link not up yet), and a wake must still go to the wired card,
/// the one that wakes it, at the address it had (2026-11-14: woken on Wi-Fi
/// only, which can't wake it, for days).
pub(crate) fn with_remembered(db: &rusqlite::Connection, id: i64, machine: &str, now: i64) -> String {
    let old: String = db
        .query_row("SELECT machine FROM devices WHERE id = ?1", params![id], |r| r.get(0))
        .unwrap_or_default();
    remember(&old, machine, now)
}

fn remember(old: &str, new: &str, now: i64) -> String {
    let old: Value = serde_json::from_str(old).unwrap_or_default();
    let mut new: Value = serde_json::from_str(new).unwrap_or_default();
    if !new.is_object() {
        return new.to_string();
    }
    let mut seen: Vec<Value> = old["seen"].as_array().cloned().unwrap_or_default();
    let mut note = |network: &str, kind: &str, mac: &str, v4: Option<&str>| {
        let mac = mac.to_ascii_lowercase().replace('-', ":");
        if let Some(e) = seen.iter_mut().find(|e| e["mac"].as_str() == Some(&mac)) {
            e["network"] = json!(network);
            e["kind"] = json!(kind);
            e["at"] = json!(now);
            if let Some(v4) = v4 {
                e["address"] = json!(v4);
                e["address_at"] = json!(now);
            }
        } else {
            seen.push(json!({ "network": network, "kind": kind, "mac": mac, "address": v4, "address_at": v4.map(|_| now), "at": now }));
        }
    };
    let entries = new["addresses"].as_array().into_iter().flatten().chain(new["cards"].as_array().into_iter().flatten());
    for e in entries {
        let (Some(kind @ ("wired" | "wifi")), Some(mac)) = (e["kind"].as_str(), e["mac"].as_str()) else { continue };
        let v4 = e["address"].as_str().filter(|a| a.parse::<std::net::Ipv4Addr>().is_ok());
        note(e["network"].as_str().unwrap_or(""), kind, mac, v4);
    }
    seen.retain(|e| e["at"].as_i64().is_some_and(|at| now - at < REMEMBER_FOR));
    // A few: wired cards (the ones that wake it) first, then the newest. A
    // Wi-Fi card whose MAC is made up again for each network (Linux,
    // Android, Windows can) would otherwise pile up.
    seen.sort_by_key(|e| (e["kind"].as_str() != Some("wired"), std::cmp::Reverse(e["at"].as_i64().unwrap_or(0))));
    seen.truncate(REMEMBER_CARDS);
    new["seen"] = Value::Array(seen);
    new.to_string()
}

/// The networks a wake goes by: what [machine] reports now, then every card
/// it's reported before ("seen", see [with_remembered]) at the address it
/// last had there, so a computer that just reported its Wi-Fi alone is
/// still woken on its wired card. One per MAC; what's reported now wins.
fn wake_nets(machine: &str) -> Vec<Net> {
    wake_nets_at(machine, crate::auth::now())
}

/// [wake_nets] at [now]: a remembered address only while it's recent
/// ([ADDRESS_FOR]); an older one, the card alone.
fn wake_nets_at(machine: &str, now: i64) -> Vec<Net> {
    let mut nets = networks(machine);
    let parsed: Value = serde_json::from_str(machine).unwrap_or_default();
    let same = |a: &str, b: &str| a.replace('-', ":").eq_ignore_ascii_case(&b.replace('-', ":"));
    for e in parsed["seen"].as_array().into_iter().flatten() {
        let Some(mac) = e["mac"].as_str() else { continue };
        let recent = e["address_at"].as_i64().is_some_and(|at| now - at < ADDRESS_FOR);
        let v4 = e["address"].as_str().filter(|_| recent).and_then(|s| s.parse().ok());
        let wired = e["kind"].as_str() == Some("wired");
        match nets.iter_mut().find(|n| n.mac.as_deref().is_some_and(|m| same(m, mac))) {
            // Reported now without an address (its link not up): where it was.
            Some(n) => {
                if n.v4.is_none() {
                    n.v4 = v4;
                }
            }
            None => nets.push(Net { v4, mac: Some(mac.to_owned()), wired }),
        }
    }
    nets
}

/// The MACs a computer is woken by, the one a wake goes to first (its
/// wired card's, see [wake_address]), so a page showing one shows that.
fn wake_macs(machine: &str) -> Vec<String> {
    let nets = wake_nets(machine);
    let first = wake_address(&nets).1;
    let mut macs: Vec<String> = first.iter().cloned().collect();
    macs.extend(nets.iter().filter_map(|n| n.mac.clone()).filter(|m| Some(m) != first.as_ref()));
    macs
}

/// The IPv4 addresses a computer reported on its wired and Wi-Fi networks.
pub(crate) fn lan_addresses(machine: &str) -> Vec<std::net::Ipv4Addr> {
    networks(machine).iter().filter_map(|n| n.v4).collect()
}

/// The networks a wake goes to: the one with the address it's woken at
/// ([target]), or all of them when there's none.
fn wake_networks(nets: &[Net], target: Option<std::net::Ipv4Addr>) -> Vec<Net> {
    nets.iter()
        .filter(|n| target.is_none() || n.v4 == target)
        .map(|n| Net { v4: n.v4, mac: n.mac.clone(), wired: n.wired })
        .collect()
}

/// One of [user]'s saved hosts for the same machine (by any of [macs]) that
/// has a Wake Through: its name, and the host it's woken through.
fn saved_host_wake_via(db: &rusqlite::Connection, user: i64, macs: &[String]) -> rusqlite::Result<Option<(String, String)>> {
    let same = |a: &str, b: &str| a.replace('-', ":").eq_ignore_ascii_case(&b.replace('-', ":"));
    let mut stmt = db.prepare("SELECT label, options FROM saved_hosts WHERE user_id = ?1")?;
    let rows = stmt.query_map(params![user], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?;
    for row in rows {
        let (label, options) = row?;
        let options: Value = serde_json::from_str(&options).unwrap_or_default();
        let (Some(mac), Some(via)) = (options["mac"].as_str(), options["wake_via"].as_str().filter(|v| !v.is_empty())) else { continue };
        if macs.iter().any(|m| same(m, mac)) {
            return Ok(Some((label, via.to_owned())));
        }
    }
    Ok(None)
}

/// Whether network [a] is on the same LAN as any of [nets]: same IPv4 /24,
/// the common home and office case.
fn shares_lan(a: &Net, nets: &[Net]) -> bool {
    let Some(a4) = a.v4 else { return false };
    nets.iter().filter_map(|n| n.v4).any(|b| a4.octets()[..3] == b.octets()[..3])
}

/// Where the server wakes a computer from itself: its own address on the
/// network of the address it's woken at ([target]), else on another of its
/// [nets] (the same /24), as [toward] finds the address it would send to
/// one by; and whether that's [target]'s network. Asked toward each address,
/// not by the default route: a server with a card on the computer's network
/// is on it whichever card the default route uses, and a Docker bridge's
/// address never is.
pub(crate) fn server_here(nets: &[Net], target: Option<std::net::Ipv4Addr>, toward: impl Fn(std::net::Ipv4Addr) -> Option<std::net::Ipv4Addr>) -> (Option<std::net::Ipv4Addr>, bool) {
    let on = |to: std::net::Ipv4Addr| toward(to).filter(|me| me.octets()[..3] == to.octets()[..3]);
    if let Some(me) = target.and_then(on) {
        return (Some(me), true);
    }
    (nets.iter().filter_map(|n| n.v4).find_map(on), false)
}

/// The address the system sends to [to] from (nothing is sent: a UDP
/// socket's connect only picks the route).
pub(crate) fn address_toward(to: std::net::Ipv4Addr) -> Option<std::net::Ipv4Addr> {
    let probe = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    probe.connect((to, 9)).ok()?;
    match probe.local_addr().ok()?.ip() {
        std::net::IpAddr::V4(v4) if !v4.is_unspecified() => Some(v4),
        _ => None,
    }
}

/// The address this server reaches the network from (a Docker container's own
/// bridge address when it runs with Docker's usual networking).
pub(crate) fn server_ip() -> Option<std::net::Ipv4Addr> {
    let probe = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    probe.connect("10.255.255.255:9").ok()?;
    match probe.local_addr().ok()?.ip() {
        std::net::IpAddr::V4(v4) => Some(v4),
        _ => None,
    }
}

/// Broadcasts a magic packet for [mac] from the server's address [from] (for
/// a computer on the server's own network): sent from that address, it
/// leaves by that address's card, where an unbound one leaves by the card
/// the default route uses.
fn send_magic(mac: &str, from: std::net::Ipv4Addr) -> bool {
    use std::net::{Ipv4Addr, SocketAddr, UdpSocket};
    let Ok(bytes) = parse_mac(mac) else { return false };
    let mut packet = [0xffu8; 102];
    for i in 0..16 {
        packet[6 + i * 6..6 + i * 6 + 6].copy_from_slice(&bytes);
    }
    let Ok(socket) = UdpSocket::bind((from, 0)).or_else(|_| UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))) else { return false };
    let _ = socket.set_broadcast(true);
    // Both ports, whichever goes: any() would stop at the first.
    [9u16, 7].iter().filter(|port| socket.send_to(&packet, SocketAddr::from((Ipv4Addr::BROADCAST, **port))).is_ok()).count() > 0
}

/// Sends a magic packet for [mac] across to another network, as the app does
/// alongside its broadcast: to that network's broadcast address ([to]'s /24,
/// .255), which its router passes on where it's let to (a sleeping computer
/// can't answer for its address, so this is the one that wakes it), and
/// straight to [to], which arrives while the router still remembers it.
pub(crate) fn send_across(mac: &str, to: std::net::Ipv4Addr, trace: &mut WakeTrace) -> bool {
    let to_network = match network_broadcast(to) {
        Some(network) => {
            let sent = unicast(mac, network);
            trace.line(format!("its network: MAC {mac} to {network} ports 9/7 {}", if sent { "sent (arrives only where its router passes it on)" } else { "not sent" }));
            sent
        }
        None => false,
    };
    let straight = unicast(mac, to);
    trace.line(format!("unicast: MAC {mac} straight to {to} ports 9/7 {}", if straight { "sent (arrives only while its router remembers it)" } else { "not sent" }));
    to_network || straight
}

/// Sends a magic packet for [mac] on the server's own network, beside its
/// broadcast: to that network's broadcast address ([to]'s /24, .255), which
/// goes out by the network card on that network, and straight to [to],
/// which arrives while the server still has its hardware address cached (or
/// its card answers for it asleep).
fn send_here(mac: &str, to: std::net::Ipv4Addr, trace: &mut WakeTrace) -> bool {
    let to_network = match network_broadcast(to) {
        Some(network) => {
            let sent = unicast(mac, network);
            trace.line(format!("from the server: MAC {mac} to its network's {network} ports 9/7 {}", if sent { "sent" } else { "failed" }));
            sent
        }
        None => false,
    };
    let straight = unicast(mac, to);
    trace.line(format!("from the server: MAC {mac} straight to {to} ports 9/7 {}", if straight { "sent (arrives while the server still knows its hardware address)" } else { "failed" }));
    to_network || straight
}

/// The broadcast address of [to]'s network, taken to be a /24 (the home and
/// office case, as the app takes it too), for private addresses only: a
/// public or Tailscale address's .255 is someone else's machine.
pub(crate) fn network_broadcast(to: std::net::Ipv4Addr) -> Option<std::net::Ipv4Addr> {
    let [a, b, c, _] = to.octets();
    to.is_private().then(|| std::net::Ipv4Addr::new(a, b, c, 255))
}

fn unicast(mac: &str, to: std::net::Ipv4Addr) -> bool {
    use std::net::{Ipv4Addr, SocketAddr, UdpSocket};
    let Ok(bytes) = parse_mac(mac) else { return false };
    let mut packet = [0xffu8; 102];
    for i in 0..16 {
        packet[6 + i * 6..6 + i * 6 + 6].copy_from_slice(&bytes);
    }
    let Ok(socket) = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)) else { return false };
    // A network's broadcast address is refused without it.
    let _ = socket.set_broadcast(true);
    [9u16, 7].iter().filter(|port| socket.send_to(&packet, SocketAddr::from((to, **port))).is_ok()).count() > 0
}

/// A MAC address's six bytes.
pub(crate) fn parse_mac(mac: &str) -> Result<[u8; 6], ()> {
    let parts: Vec<&str> = mac.split([':', '-']).collect();
    if parts.len() != 6 {
        return Err(());
    }
    let mut bytes = [0u8; 6];
    for (i, p) in parts.iter().enumerate() {
        bytes[i] = u8::from_str_radix(p, 16).map_err(|_| ())?;
    }
    Ok(bytes)
}

/// Which of a computer's logs: the list (`?list=true`), one of them by
/// its id (`?log=`), or with neither the newest (what an older app asks).
#[derive(Deserialize, Default)]
pub struct LogAsk {
    list: Option<bool>,
    log: Option<String>,
}

/// A computer's agent's logs, fetched from it while it's online, by
/// whoever manages it: the list (a session, or a run of the agent, each),
/// or one of them, which is noted in Activity, since it names people and
/// addresses. An agent from before keeps one log: listed as "newest".
pub async fn logs(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    axum::extract::Query(ask): axum::extract::Query<LogAsk>,
) -> ApiResult<Response> {
    let name: String = {
        let db = app.db.lock().unwrap();
        manageable(&db, &user, id)?;
        db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?
    };
    let agent = app
        .agents
        .lock()
        .unwrap()
        .get(&id)
        .map(|a| a.tx.clone())
        .ok_or_else(|| ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")))?;
    let list = ask.list == Some(true);
    let log = ask.log.filter(|l| !l.is_empty() && l != "newest");
    if log.as_ref().is_some_and(|l| l.len() > 64 || !l.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')) {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't a log's name."));
    }
    let asked = crate::connect::SESSIONS.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let (tx, rx) = tokio::sync::oneshot::channel();
    app.waiting.lock().unwrap().insert(asked, (id, tx));
    let mut message = json!({ "type": "logs", "id": asked });
    if list {
        message["list"] = json!(true);
    } else if let Some(log) = &log {
        message["log"] = json!(log);
    }
    let _ = agent.send(message.to_string());
    let answer = tokio::time::timeout(std::time::Duration::from_secs(20), rx).await;
    app.waiting.lock().unwrap().remove(&asked);
    let answer: Value = match answer {
        Ok(Ok(Ok(text))) => serde_json::from_str(&text).unwrap_or_default(),
        _ => return Err(ApiError::new(StatusCode::GATEWAY_TIMEOUT, format!("{name} didn't send its log."))),
    };
    if let Some(error) = answer["error"].as_str() {
        return Err(ApiError::new(StatusCode::NOT_FOUND, error.to_owned()));
    }
    if list {
        let logs = match answer["logs"].as_array() {
            Some(logs) => logs.clone(),
            // An agent from before answers with its one log.
            None => {
                let bytes = answer["text"].as_str().map_or(0, str::len).min(LOG_MOST);
                vec![json!({ "id": "newest", "kind": "older", "started": null, "ended": null, "viewers": [], "bytes": bytes })]
            }
        };
        return Ok(Json(json!({ "logs": logs })).into_response());
    }
    let Some(text) = answer["text"].as_str() else {
        return Err(ApiError::new(StatusCode::GATEWAY_TIMEOUT, format!("{name} didn't send its log.")));
    };
    activity::record(&app.db.lock().unwrap(), Actor::User(&user), "logs_fetched", Some((id, &name)), json!({ "log": log }), &ip);
    let file: String = name.chars().map(|c| if c.is_ascii_alphanumeric() || c == '-' { c } else { '_' }).collect();
    let which = log.as_deref().unwrap_or("periscope-agent");
    Ok((
        [
            (header::CONTENT_TYPE, "text/plain; charset=utf-8".to_owned()),
            (header::CONTENT_DISPOSITION, format!("attachment; filename=\"{file}-{which}.log\"")),
            (header::CACHE_CONTROL, "no-store".to_owned()),
        ],
        cap_log(text).into_owned(),
    )
        .into_response())
}

/// One log at most, as the agent keeps them: small enough to read whole.
const LOG_MOST: usize = 256 << 10;

/// [text] cut to [LOG_MOST] bytes, its start and its end kept, for an agent
/// from before (whose one log could be 2 MB) or one that sent more.
fn cap_log(text: &str) -> std::borrow::Cow<'_, str> {
    if text.len() <= LOG_MOST {
        return text.into();
    }
    let boundary = |mut i: usize| {
        while !text.is_char_boundary(i) {
            i += 1;
        }
        i
    };
    let head_end = boundary(LOG_MOST / 4);
    let head_end = text[..head_end].rfind('\n').map_or(head_end, |i| i + 1);
    let tail_start = boundary(text.len() - (LOG_MOST - head_end - 160));
    let tail_start = text[tail_start..].find('\n').map_or(tail_start, |i| tail_start + i + 1);
    let dropped = text[head_end..tail_start].lines().count();
    format!(
        "{}... {dropped} line{} dropped here, to keep this log under {} KB ...\n{}",
        &text[..head_end],
        if dropped == 1 { "" } else { "s" },
        LOG_MOST >> 10,
        &text[tail_start..]
    )
    .into()
}

/// Changes to a computer from its page: its name, group, notes, and
/// whether someone at it is asked first.
#[derive(Deserialize)]
pub struct Change {
    name: Option<String>,
    group: Option<String>,
    notes: Option<String>,
    access: Option<String>,
    /// All of its tags, replacing what it has.
    tags: Option<Vec<String>>,
    /// Alert when it's been offline a while.
    watch: Option<bool>,
}

/// How many tags a computer or a saved host can have.
pub(crate) const MAX_TAGS: usize = 20;
/// How long a tag can be, in characters (code points).
pub(crate) const TAG_LEN: usize = 40;

/// Whether [c] stays in a tag as it is: a letter, a combining mark (which
/// Devanagari and Thai write vowels and tones with, so "हिन्दी" keeps its
/// marks rather than becoming dashes), a digit, a dash or a dot. By Unicode
/// category, as the app's and the web's `[\p{L}\p{M}\p{N}]` (not Rust's
/// alphanumeric, which also takes symbols such as Ⓐ).
fn tag_char(c: char) -> bool {
    static KEPT: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| regex::Regex::new(r"^[\p{L}\p{M}\p{N}]$").unwrap());
    c == '-' || c == '.' || KEPT.is_match(c.encode_utf8(&mut [0; 4]))
}

/// The one rule for a tag, a computer's and a saved host's alike, wherever
/// it's typed (the app's cleanTag and the web's, which hold the same cases):
/// lowercase letters with their marks, digits, dashes and dots, up to
/// [TAG_LEN] characters, no "#" in front, no dash at either end. [tags] as
/// that rule keeps them, each once, sorted; however many there are (see
/// [clean_tags]).
pub(crate) fn clean_tags_all(tags: &[String]) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for t in tags {
        let t: String = t.trim().trim_start_matches('#').to_lowercase().chars().map(|c| if tag_char(c) { c } else { '-' }).take(TAG_LEN).collect();
        let t = t.trim_matches('-').to_owned();
        if !t.is_empty() && !out.contains(&t) {
            out.push(t);
        }
    }
    out.sort();
    out
}

/// Tags as stored: [clean_tags_all], at most [MAX_TAGS]; the rest dropped
/// (what asks on a person's behalf refuses first, see [change], the bulk
/// actions and a saved host's save, so nothing typed is dropped without a
/// word; only an older app's sync or tags from before the one rule are cut).
pub(crate) fn clean_tags(tags: &[String]) -> Vec<String> {
    let mut out = clean_tags_all(tags);
    out.truncate(MAX_TAGS);
    out
}

/// What a bulk Add Tag or Remove Tag did to one thing that had [tags]
/// (clean already): its tags afterwards and the sentence, with whether
/// anything changed; or why it couldn't. Never "added" or "removed" of
/// something that wasn't.
pub(crate) fn retag(tags: &[String], tag: &str, add: bool) -> Result<(Vec<String>, String, bool), String> {
    let had = tags.iter().any(|t| t == tag);
    match (add, had) {
        (true, true) => Ok((tags.to_vec(), format!("Already tagged {tag}."), false)),
        (false, false) => Ok((tags.to_vec(), format!("Didn't have the tag {tag}."), false)),
        (true, false) if tags.len() >= MAX_TAGS => Err(format!("It has {MAX_TAGS} tags already, as many as it can have.")),
        (true, false) => {
            let mut next = tags.to_vec();
            next.push(tag.to_owned());
            next.sort();
            Ok((next, format!("Tag {tag} added."), true))
        }
        (false, true) => Ok((tags.iter().filter(|t| *t != tag).cloned().collect(), format!("Tag {tag} removed."), true)),
    }
}

fn split_tags(stored: &str) -> Vec<String> {
    stored.split(',').filter(|t| !t.is_empty()).map(str::to_owned).collect()
}

pub async fn change(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(c): Json<Change>,
) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    manageable(&db, &user, id)?;
    let tx = db.unchecked_transaction()?;
    let mut changed = serde_json::Map::new();
    // What it was, kept with the change, so Activity can show the difference
    // and an admin can undo it.
    let before: (String, String, String, String, bool) = tx.query_row(
        "SELECT name, grp, access, tags, watch FROM devices WHERE id = ?1",
        params![id],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
    )?;
    let mut from = serde_json::Map::new();
    if let Some(name) = c.name.as_deref().map(str::trim) {
        if name.is_empty() || name.chars().count() > 64 {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "A name is 1 to 64 characters."));
        }
        tx.execute("UPDATE devices SET name = ?1 WHERE id = ?2", params![name, id])?;
        changed.insert("name".into(), json!(name));
        from.insert("name".into(), json!(before.0));
    }
    if let Some(group) = c.group.as_deref().map(str::trim) {
        if group.is_empty() || group.chars().count() > 40 {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "A group is 1 to 40 characters."));
        }
        tx.execute("UPDATE devices SET grp = ?1 WHERE id = ?2", params![group, id])?;
        changed.insert("group".into(), json!(group));
        from.insert("group".into(), json!(before.1));
    }
    if let Some(access) = c.access.as_deref() {
        if !matches!(access, "unattended" | "ask") {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "Access must be Connect Right Away or Ask Every Time."));
        }
        tx.execute("UPDATE devices SET access = ?1 WHERE id = ?2", params![access, id])?;
        changed.insert("access".into(), json!(access));
        from.insert("access".into(), json!(before.2));
    }
    if let Some(tags) = &c.tags {
        // More than it can have: refused, not cut short without a word.
        if clean_tags_all(tags).len() > MAX_TAGS {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, format!("A computer can have up to {MAX_TAGS} tags.")));
        }
        let tags = clean_tags(tags);
        tx.execute("UPDATE devices SET tags = ?1 WHERE id = ?2", params![tags.join(","), id])?;
        changed.insert("tags".into(), json!(tags));
        from.insert("tags".into(), json!(split_tags(&before.3)));
    }
    if let Some(watch) = c.watch {
        tx.execute("UPDATE devices SET watch = ?1 WHERE id = ?2", params![watch, id])?;
        changed.insert("watch".into(), json!(watch));
        from.insert("watch".into(), json!(before.4));
    }
    if let Some(notes) = c.notes.as_deref() {
        if notes.chars().count() > 4000 {
            return Err(ApiError::new(StatusCode::BAD_REQUEST, "Notes are up to 4,000 characters."));
        }
        tx.execute("UPDATE devices SET notes = ?1 WHERE id = ?2", params![notes, id])?;
        // What the notes say stays on the page, not in the log.
        changed.insert("notes".into(), json!(true));
    }
    let name: String = tx.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
    if !changed.is_empty() {
        if !from.is_empty() {
            changed.insert("from".into(), Value::Object(from));
        }
        activity::record(&tx, Actor::User(&user), "device_changed", Some((id, &name)), Value::Object(changed), &ip);
    }
    tx.commit()?;
    Ok(Json(json!({ "ok": true })))
}

/// Removes a computer: it's gone from the list, and its agent, signed out,
/// stops connecting (a 401 tells it so). Its install link stays used up,
/// rather than working again.
#[derive(Deserialize)]
pub struct Removal {
    /// Uninstall its agent too: now if it's online, else when it next is.
    #[serde(default)]
    uninstall: bool,
}

pub async fn remove(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    axum::extract::Query(how): axum::extract::Query<Removal>,
) -> ApiResult<Json<Value>> {
    {
        let db = app.db.lock().unwrap();
        let tx = db.unchecked_transaction()?;
        let found: Option<(String, String)> = tx
            .query_row("SELECT name, secret FROM devices WHERE id = ?1", params![id], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .optional()?;
        let name = found.as_ref().map(|(n, _)| n.clone());
        // A help session a helper (or an admin) ended: its report says so.
        let help: Option<i64> = tx
            .query_row("SELECT created FROM devices WHERE id = ?1 AND temporary AND (?2 OR owner_id = ?3)", params![id, user.admin(), user.id], |r| r.get(0))
            .optional()?;
        if help.is_some() {
            crate::help_report::finish(&tx, id, "helper", Some(&user.name));
        }
        // Its link, used up for good (expires 0) rather than free again
        // once the computer is gone.
        tx.execute("UPDATE join_links SET expires = 0 WHERE device_id = ?1", params![id])?;
        let removed = tx.execute(
            "DELETE FROM devices WHERE id = ?1 AND (?2 OR owner_id = ?3)",
            params![id, user.admin(), user.id],
        )?;
        if removed == 0 {
            return Err(ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."));
        }
        if how.uninstall
            && let Some((_, secret)) = &found
        {
            // Told now if it's online (below); kept for when it next comes
            // either way, in case it's gone before it hears.
            tx.execute(
                "INSERT INTO uninstalls (device_id, secret, created) VALUES (?1, ?2, ?3)",
                params![id, secret, crate::auth::now()],
            )?;
        }
        // A help session a helper ended is that, in Activity (with its
        // View Report), not a computer removed.
        match help {
            Some(created) => activity::record(
                &tx,
                Actor::User(&user),
                "help_ended",
                Some((id, name.as_deref().unwrap_or(""))),
                json!({ "seconds": crate::auth::now() - created, "by": user.name }),
                &ip,
            ),
            None => activity::record(
                &tx,
                Actor::User(&user),
                "device_removed",
                Some((id, name.as_deref().unwrap_or(""))),
                if how.uninstall { json!({ "uninstall": true }) } else { json!({}) },
                &ip,
            ),
        }
        tx.commit()?;
    }
    if how.uninstall
        && let Some(live) = app.agents.lock().unwrap().get(&id)
    {
        let _ = live.tx.send(json!({ "type": "uninstall" }).to_string());
    }
    // Its connection ends with the sender it's read from.
    app.agents.lock().unwrap().remove(&id);
    crate::log_line!("device #{id} removed by {}", user.username);
    Ok(Json(json!({ "ok": true })))
}

/// Whether [user] may manage device [id] (share, remove): its owner or an
/// admin. Not found otherwise, as for a computer they can't see.
pub(crate) fn manageable(db: &rusqlite::Connection, user: &User, id: i64) -> ApiResult<i64> {
    db.query_row(
        "SELECT owner_id FROM devices WHERE id = ?1 AND (?2 OR owner_id = ?3)",
        params![id, user.admin(), user.id],
        |r| r.get(0),
    )
    .optional()?
    .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))
}

/// One action on several computers at once: each is tried on its own, and
/// the answer says which worked and which didn't (and why), so nothing
/// half-fails without a word.
#[derive(Deserialize)]
pub struct Bulk {
    ids: Vec<i64>,
    /// wake, move, tag_add, tag_remove, update or remove.
    action: String,
    /// For move: the group.
    #[serde(default)]
    group: String,
    /// For tag_add and tag_remove: the tag.
    #[serde(default)]
    tag: String,
    /// For remove: uninstall the agent too.
    #[serde(default)]
    uninstall: bool,
}

/// One computer's wake in a bulk wake, written to the server's log as any wake is.
async fn bulk_wake(app: &Arc<App>, user: &User, ip: &ClientIp, id: i64, name: &str) -> ApiResult<Json<Value>> {
    let mut trace = WakeTrace::new(name);
    trace.line("bulk wake");
    let result = wake_device(app, user, ip, id, crate::gateway::WakeLogin::default(), &mut trace).await;
    trace.finish(&result);
    result
}

pub async fn bulk(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Json(b): Json<Bulk>,
) -> ApiResult<Json<Value>> {
    if b.ids.is_empty() || b.ids.len() > 500 {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "Select between 1 and 500 computers."));
    }
    if !matches!(b.action.as_str(), "wake" | "move" | "tag_add" | "tag_remove" | "update" | "remove") {
        return Err(ApiError::new(StatusCode::BAD_REQUEST, "That isn't something to do to computers."));
    }
    let mut results = Vec::new();
    for id in b.ids {
        // Names for the answer, from what this person may see.
        let name: Option<String> = app
            .db
            .lock()
            .unwrap()
            .query_row(
                &format!("SELECT d.name FROM devices d WHERE d.id = ?3 AND {REACHABLE}"),
                params![user.admin(), user.id, id],
                |r| r.get(0),
            )
            .optional()?;
        let Some(name) = name else {
            results.push(json!({ "id": id, "name": "", "ok": false, "message": "That computer isn't there." }));
            continue;
        };
        // Asked for what it already was (a tag it had, or didn't): fine,
        // and said so, but not counted as changed.
        let mut unchanged = false;
        let outcome: ApiResult<String> = match b.action.as_str() {
            "wake" => bulk_wake(&app, &user, &ip, id, &name).await.and_then(|j| {
                if let Some(via) = j.0["ask"].as_str().and(j.0["via"].as_str()) {
                    // Its Wake Through's or Wake Router's sign-in is typed for one computer at a time.
                    Err(ApiError::new(StatusCode::CONFLICT, format!("It wakes through {via}, which needs its sign-in. Wake it on its own.")))
                } else if j.0["via"].is_string() {
                    Ok(format!("Wake sent through {}.", j.0["via"].as_str().unwrap_or_default()))
                } else if j.0["relayed"].as_bool().unwrap_or(false) {
                    Ok("Wake sent over its network.".to_owned())
                } else {
                    Ok("Wake sent from the server.".to_owned())
                }
            }),
            "move" => {
                let group = b.group.clone();
                change(
                    State(app.clone()),
                    user.clone(),
                    ip.clone(),
                    Path(id),
                    Json(Change { name: None, group: Some(group.clone()), notes: None, access: None, tags: None, watch: None }),
                )
                .await
                .map(|_| format!("Moved to {}.", group.trim()))
            }
            "tag_add" | "tag_remove" => {
                let current: String = {
                    let db = app.db.lock().unwrap();
                    manageable(&db, &user, id).and_then(|_| {
                        Ok(db.query_row("SELECT tags FROM devices WHERE id = ?1", params![id], |r| r.get(0))?)
                    })?
                };
                let tags = split_tags(&current);
                let tag = clean_tags(&[b.tag.clone()]).pop();
                match tag {
                    None => Err(ApiError::new(StatusCode::BAD_REQUEST, "That tag has no letters or digits.")),
                    Some(tag) => match retag(&tags, &tag, b.action == "tag_add") {
                        Err(why) => Err(ApiError::new(StatusCode::CONFLICT, why)),
                        // Nothing to change: said, and not written.
                        Ok((_, message, false)) => {
                            unchanged = true;
                            Ok(message)
                        }
                        Ok((next, message, true)) => change(
                            State(app.clone()),
                            user.clone(),
                            ip.clone(),
                            Path(id),
                            Json(Change { name: None, group: None, notes: None, access: None, tags: Some(next), watch: None }),
                        )
                        .await
                        .map(|_| message),
                    },
                }
            }
            "update" => crate::deploy::update_one(&app, &user, &ip, id).await,
            _ => remove(
                State(app.clone()),
                user.clone(),
                ip.clone(),
                Path(id),
                axum::extract::Query(Removal { uninstall: b.uninstall }),
            )
            .await
            .map(|_| "Removed.".to_owned()),
        };
        results.push(match outcome {
            Ok(message) => json!({ "id": id, "name": name, "ok": true, "changed": !unchanged, "message": message }),
            Err(ApiError(_, message)) => json!({ "id": id, "name": name, "ok": false, "message": message }),
        });
    }
    let ok = results.iter().filter(|r| r["ok"].as_bool().unwrap_or(false)).count();
    let changed = results.iter().filter(|r| r["ok"] == true && r["changed"] != false).count();
    Ok(Json(json!({ "results": results, "ok": ok, "changed": changed, "failed": results.len() - ok })))
}

/// Who a computer is shared with.
pub async fn shares(State(app): State<Arc<App>>, user: User, Path(id): Path<i64>) -> ApiResult<Json<Value>> {
    let db = app.db.lock().unwrap();
    manageable(&db, &user, id)?;
    let rows = db
        .prepare("SELECT user_id, rights FROM device_shares WHERE device_id = ?1")?
        .query_map(params![id], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)))?
        .collect::<Result<Vec<_>, _>>()?;
    let people: Vec<i64> = rows.iter().map(|(p, _)| *p).collect();
    let rights: serde_json::Map<String, Value> = rows.iter().map(|(p, r)| (p.to_string(), json!(r))).collect();
    Ok(Json(json!({ "people": people, "rights": rights })))
}

#[derive(Deserialize)]
pub struct Shares {
    people: Vec<i64>,
    /// What each may do, by person (see db migration 15); everything where
    /// it isn't said.
    #[serde(default)]
    rights: std::collections::HashMap<String, i64>,
}

/// A computer shared with exactly these people (its owner has it anyway).
pub async fn set_shares(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    Path(id): Path<i64>,
    Json(sh): Json<Shares>,
) -> ApiResult<Json<Value>> {
    let lost = {
    let db = app.db.lock().unwrap();
    let owner = manageable(&db, &user, id)?;
    let tx = db.unchecked_transaction()?;
    let shares_of = |tx: &rusqlite::Connection| -> rusqlite::Result<Vec<(i64, i64, String)>> {
        tx.prepare("SELECT s.user_id, s.rights, u.name FROM device_shares s JOIN users u ON u.id = s.user_id WHERE s.device_id = ?1 AND u.role != 'admin'")?
            .query_map(params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
            .collect()
    };
    let before = shares_of(&tx)?;
    tx.execute("DELETE FROM device_shares WHERE device_id = ?1", params![id])?;
    for person in sh.people.iter().filter(|p| **p != owner) {
        let rights = sh.rights.get(&person.to_string()).copied().unwrap_or(7) & 7;
        tx.execute(
            "INSERT OR IGNORE INTO device_shares (device_id, user_id, rights)
             SELECT ?1, id, ?3 FROM users WHERE id = ?2",
            params![id, person, rights],
        )?;
    }
    let device: String = tx.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))?;
    let with = tx
        .prepare(
            "SELECT u.name FROM device_shares s JOIN users u ON u.id = s.user_id
             WHERE s.device_id = ?1 ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map(params![id], |r| r.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    // Anyone given less than everything, said in the log.
    let limited = tx
        .prepare(
            "SELECT u.name FROM device_shares s JOIN users u ON u.id = s.user_id
             WHERE s.device_id = ?1 AND s.rights != 7 ORDER BY u.name COLLATE NOCASE",
        )?
        .query_map(params![id], |r| r.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    activity::record(&tx, Actor::User(&user), "device_shared", Some((id, &device)), json!({ "with": with, "limited": limited }), &ip);
    // Whoever was unshared, or may do less now: a session of theirs still
    // has what it started with, so it ends (they can come back with what
    // they have now).
    let after = shares_of(&tx)?;
    let lost: Vec<(i64, String)> = before
        .iter()
        .filter(|(person, rights, _)| after.iter().find(|(p, _, _)| p == person).is_none_or(|(_, now, _)| now & rights != *rights))
        .map(|(person, _, name)| (*person, name.clone()))
        .collect();
    tx.commit()?;
    lost
    };
    for (person, name) in lost {
        crate::agents::end_sessions_of(&app, person, &name, |device| device == id);
    }
    Ok(Json(json!({ "ok": true })))
}

/// The one-line install: fetches the agent for this computer, joins it to
/// the server with the link, and runs it as the person's service.
pub async fn install_script(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    let base = base_url(&app, &headers);
    let script = format!(
        r#"#!/bin/sh
# Periscope Agent: download it, join {base}, and run it with your desktop.
set -eu
if [ "$(id -u)" = 0 ]; then
  echo "Run this as yourself, not as root: the agent shares your desktop." >&2
  exit 1
fi
arch=$(uname -m)
case "$arch" in
  x86_64|aarch64) ;;
  *) echo "Periscope Agent runs on x86_64 and aarch64 Linux; this computer is $arch." >&2; exit 1 ;;
esac
dir="${{XDG_CACHE_HOME:-$HOME/.cache}}/periscope-agent"
mkdir -p "$dir"
echo "[1/3] Downloading Periscope Agent..."
curl -fSL --progress-bar "{base}/downloads/periscope-agent-linux-$arch?t=$(date +%s)" -o "$dir/periscope-agent"
chmod +x "$dir/periscope-agent"
echo "[2/3] Joining {base}..."
"$dir/periscope-agent" join "{base}/join/{token}"
echo "[3/3] Installing, to run with your desktop..."
"$dir/periscope-agent" install
echo "Done. This computer should show as online on {base} in a moment."
"#
    );
    ([(header::CONTENT_TYPE, "text/x-shellscript; charset=utf-8")], script).into_response()
}

/// The one-line Windows install (PowerShell): fetches the agent, joins it
/// to the server with the link, and sets it to run at sign-in.
pub async fn install_ps1(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    windows_script(&app, &headers, &token, WindowsInstall::Computer)
}

/// Windows, for the signed-in person only (Add a Computer's Just Me): no
/// administrator, but no sign-in screen, lock screen or admin prompts.
pub async fn install_user_ps1(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    windows_script(&app, &headers, &token, WindowsInstall::Person)
}

/// Linux, for the whole computer (Add a Computer's Whole Computer): the
/// system service, through sudo (see the agent's hostd.rs).
pub async fn install_service_sh(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    let script = linux_service_script_text(&base_url(&app, &headers), &token);
    ([(header::CONTENT_TYPE, "text/x-shellscript; charset=utf-8")], script).into_response()
}

/// The Linux system service's install script.
fn linux_service_script_text(base: &str, token: &str) -> String {
    format!(
        r#"#!/bin/sh
# Periscope Agent for the whole computer: download it, then install it as the
# system service and join {base} (sudo asks for your password).
set -eu
arch=$(uname -m)
case "$arch" in
  x86_64|aarch64) ;;
  *) echo "Periscope Agent runs on x86_64 and aarch64 Linux; this computer is $arch." >&2; exit 1 ;;
esac
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
trap 'exit 130' INT TERM HUP
echo "[1/2] Downloading Periscope Agent..."
curl -fSL --progress-bar "{base}/downloads/periscope-agent-linux-$arch?t=$(date +%s)" -o "$dir/periscope-agent"
chmod +x "$dir/periscope-agent"
echo "[2/2] Installing it for the whole computer and joining {base}..."
"$dir/periscope-agent" install-service --join "{base}/join/{token}"
echo "Done. This computer should show as online on {base} in a moment."
"#
    )
}

/// The same, as a Windows service for the whole computer: it runs before
/// anyone signs in, at the sign-in screen and through UAC. Asks for an
/// administrator's approval, once.
pub async fn install_service_ps1(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    Path(token): Path<String>,
) -> Response {
    windows_script(&app, &headers, &token, WindowsInstall::Service)
}

/// Which Windows install a script does.
#[derive(Clone, Copy, PartialEq)]
enum WindowsInstall {
    /// The service, or this person's own when no administrator approves.
    Computer,
    /// The service only (install-service.ps1, kept for links made before).
    Service,
    /// This person's own only.
    Person,
}

fn windows_script(app: &App, headers: &HeaderMap, token: &str, kind: WindowsInstall) -> Response {
    let script = windows_script_text(&base_url(app, headers), token, kind);
    ([(header::CONTENT_TYPE, "text/plain; charset=utf-8")], script).into_response()
}

/// The Windows install script, as [kind] says.
fn windows_script_text(base: &str, token: &str, kind: WindowsInstall) -> String {
    let win = crate::deploy::WINDOWS_FILE;
    if kind == WindowsInstall::Person {
        return format!(
            r#"# Periscope Agent for you only: download it, join {base}, and run it while you're signed in
# (no sign-in screen, lock screen or admin prompts; upgrade it from its page on {base}).
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:TEMP 'periscope-agent-setup'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$exe = Join-Path $dir 'periscope-agent.exe'
Write-Host '[1/3] Downloading Periscope Agent...'
Invoke-WebRequest -UseBasicParsing "{base}/downloads/{win}?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())" -OutFile $exe
$ErrorActionPreference = 'Continue'
Write-Host '[2/3] Joining {base}...'
& $exe join "{base}/join/{token}"
if ($LASTEXITCODE -ne 0) {{ Write-Host "Couldn't join {base}; see above."; exit 1 }}
Write-Host '[3/3] Installing, to run when you sign in...'
& $exe install
if ($LASTEXITCODE -ne 0) {{ Write-Host "Couldn't install; see above."; exit 1 }}
Write-Host 'Done. This computer should show as online on {base} in a moment.'
"#
        );
    }
    if kind == WindowsInstall::Service {
        let script = format!(
            r#"# Periscope Agent as a service: download it, join {base}, and run it for the whole computer.
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:TEMP 'periscope-agent-setup'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$exe = Join-Path $dir 'periscope-agent.exe'
Write-Host '[1/2] Downloading Periscope Agent...'
Invoke-WebRequest -UseBasicParsing "{base}/downloads/{win}?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())" -OutFile $exe
Write-Host '[2/2] Installing the service and joining {base} (Windows asks for an administrator once)...'
& $exe install-service --join "{base}/join/{token}"
Write-Host 'Done. This computer should show as online on {base} in a moment.'
"#
        );
        return script;
    }
    // The service by default, as remote access tools install for the
    // computers people reach: from startup, at the sign-in and lock screens
    // and through admin prompts. Declined (exit 1223, the agent's DECLINED),
    // this person's own install instead (limited; upgraded later from the
    // computer's page or the agent's settings page); any other failure is
    // said, and nothing else is tried (the link may be used already). The
    // agent's own errors don't stop the script: their exit codes decide.
    let script = format!(
        r#"# Periscope Agent: download it, join {base}, and run it for the whole computer
# (or, without an administrator's approval, for you only).
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:TEMP 'periscope-agent-setup'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$exe = Join-Path $dir 'periscope-agent.exe'
Write-Host '[1/2] Downloading Periscope Agent...'
Invoke-WebRequest -UseBasicParsing "{base}/downloads/{win}?t=$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())" -OutFile $exe
$ErrorActionPreference = 'Continue'
Write-Host '[2/2] Installing for the whole computer and joining {base} (Windows asks for an administrator once)...'
& $exe install-service --join "{base}/join/{token}"
if ($LASTEXITCODE -eq 1223) {{
    Write-Host 'No administrator approval, so it installs for you only: it runs while you are signed in, without the sign-in screen, lock screen or admin prompts. Upgrade it to full access any time from its page on {base}.'
    & $exe join "{base}/join/{token}"
    if ($LASTEXITCODE -ne 0) {{ Write-Host "Couldn't join {base}; see above."; exit 1 }}
    & $exe install
    if ($LASTEXITCODE -ne 0) {{ Write-Host "Couldn't install; see above."; exit 1 }}
}} elseif ($LASTEXITCODE -ne 0) {{
    Write-Host "Couldn't install; see above. If this link was used, make a new one on {base}."
    exit 1
}}
Write-Host 'Done. This computer should show as online on {base} in a moment.'
"#
    );
    script
}

/// What comes before the help link appended to Periscope Help (the agent's
/// help_link.rs reads the same), and a newline after it.
pub(crate) const HELP_LINK_MARK: &str = "\nPERISCOPE-HELP-LINK:";

/// What's appended to the Windows agent for a help link: opened, it helps
/// with that link and nothing else (the agent's help_link.rs).
fn help_link_tail(base: &str, token: &str) -> String {
    format!("{HELP_LINK_MARK}{base}/join/{token}\n")
}

/// Periscope Help for Windows: the agent with this help link appended, so
/// opening it is all the person does. Nothing is installed; it helps once,
/// asks first, and ends when they close it. Only for a help link still
/// unused and in time.
pub async fn help_exe(State(app): State<Arc<App>>, headers: HeaderMap, Path(token): Path<String>) -> Response {
    let token = token.trim().to_uppercase();
    let found: Option<(i64, Option<i64>)> = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT expires, device_id FROM join_links WHERE token = ?1 AND help", params![token], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()
        .ok()
        .flatten();
    let Some((expires, device)) = found else {
        return (StatusCode::NOT_FOUND, "This link isn't one this server made.").into_response();
    };
    if !link_usable(device, expires, now()) {
        return (StatusCode::GONE, "This link has been used or has run out. Ask your helper for a new one.").into_response();
    }
    let Ok(f) = tokio::fs::File::open(app.agents_dir.join(crate::deploy::WINDOWS_FILE)).await else {
        return (StatusCode::NOT_FOUND, "This server doesn't have Periscope for Windows.").into_response();
    };
    let Some(len) = f.metadata().await.ok().map(|m| m.len()) else {
        return (StatusCode::NOT_FOUND, "This server doesn't have Periscope for Windows.").into_response();
    };
    use futures_util::StreamExt as _;
    let tail = axum::body::Bytes::from(help_link_tail(&base_url(&app, &headers), &token));
    let total = len + tail.len() as u64;
    let body = crate::drive::tokio_util_stream(f).chain(futures_util::stream::once(async move { Ok(tail) }));
    Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CONTENT_LENGTH, total)
        .header(header::CONTENT_DISPOSITION, "attachment; filename=\"Periscope-Help.exe\"")
        .header(header::CACHE_CONTROL, "no-store")
        .body(axum::body::Body::from_stream(body))
        .unwrap_or_else(|_| (StatusCode::INTERNAL_SERVER_ERROR, "Couldn't start the download.").into_response())
}

/// What a computer joining says of itself, and what its link gives it.
struct Joined<'a> {
    name: &'a str,
    group: &'a str,
    access: &'a str,
    secret: &'a str,
    about: &'a str,
    at: i64,
}

/// Computer [id] joining again: its new secret and details. Through an
/// install link or deploy key, the link's name, group and access too (its
/// owner chose them); kept after a help session ([kept]), the name and
/// group its owner gave it stay, and access is the link's (Ask Every Time,
/// as the help page promises the person). Its name and group as they are
/// now.
fn rejoin(db: &rusqlite::Connection, id: i64, j: Joined, kept: bool) -> rusqlite::Result<(String, String)> {
    if kept {
        db.execute(
            "UPDATE devices SET access = ?1, secret = ?2, about = ?3, last_seen = ?4 WHERE id = ?5",
            params![j.access, j.secret, j.about, j.at, id],
        )?;
    } else {
        db.execute(
            "UPDATE devices SET name = ?1, grp = ?2, access = ?3, secret = ?4, about = ?5, last_seen = ?6 WHERE id = ?7",
            params![j.name, j.group, j.access, j.secret, j.about, j.at, id],
        )?;
    }
    db.query_row("SELECT name, grp FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))
}

/// A help link as a QR code (SVG), for a phone's camera to open: no address
/// or code typed. The server draws it so the app and the web console show
/// the same one.
pub(crate) fn link_qr(url: &str) -> Option<String> {
    let q = qrcode::QrCode::new(url.as_bytes()).ok()?;
    Some(q.render::<qrcode::render::svg::Color>().min_dimensions(200, 200).quiet_zone(true).build())
}

/// Being helped, from a help link: the agent, fetched into a folder of its
/// own that goes when it does, run for this session only. Nothing is
/// installed, and nothing kept.
pub async fn help_script(State(app): State<Arc<App>>, headers: HeaderMap, Path(token): Path<String>) -> Response {
    let base = base_url(&app, &headers);
    let helper: String = app
        .db
        .lock()
        .unwrap()
        .query_row(
            "SELECT u.name FROM join_links l JOIN users u ON u.id = l.owner_id WHERE l.token = ?1 AND l.help",
            params![token.trim().to_uppercase()],
            |r| r.get(0),
        )
        .unwrap_or_else(|_| "Your helper".to_owned());
    // Kept to letters, digits and spaces: it goes in a shell comment and echo.
    let helper: String = helper.chars().filter(|c| c.is_alphanumeric() || *c == ' ').collect();
    let script = linux_help_script_text(&base, &token, &helper);
    ([(header::CONTENT_TYPE, "text/x-shellscript; charset=utf-8")], script).into_response()
}

/// The one command for being helped on Linux. The download goes however it
/// ends: sh on Debian, Ubuntu and Mint (dash) doesn't run an EXIT trap when
/// Ctrl+C or a closed terminal kills it, so those are trapped by name. Only
/// a run that failed keeps its folder, for the log it points to.
fn linux_help_script_text(base: &str, token: &str, helper: &str) -> String {
    format!(
        r#"#!/bin/sh
# Periscope: let {helper} help with this computer, for now only.
set -eu
if [ "$(id -u)" = 0 ]; then
  echo "Run this as yourself, not as root: it shares your desktop." >&2
  exit 1
fi
arch=$(uname -m)
case "$arch" in
  x86_64|aarch64) ;;
  *) echo "Periscope runs on x86_64 and aarch64 Linux; this computer is $arch." >&2; exit 1 ;;
esac
dir=$(mktemp -d)
gone() {{
  rm -rf "$dir"
  echo "Nothing was installed, and the download has been removed." || true
}}
trap 'rm -f "$dir/periscope-agent"; rmdir "$dir" 2>/dev/null || true' EXIT
trap 'gone; exit 130' INT TERM HUP
echo "Getting Periscope, for {helper} to help. Nothing is installed: it runs here until you press Ctrl+C or close this terminal."
curl -fsSL "{base}/downloads/periscope-agent-linux-$arch" -o "$dir/periscope-agent"
chmod +x "$dir/periscope-agent"
if ! "$dir/periscope-agent" get-help "{base}/join/{token}" 2>"$dir/log"; then
  echo "Periscope stopped:" >&2
  tail -n 3 "$dir/log" >&2
  echo "The whole log is kept in $dir/log" >&2
  exit 1
fi
gone
"#
    )
}

/// Help sessions whose agent has gone (closed, or not come back after a
/// moment's trouble) end: their computer leaves the list.
pub fn start_help_sweep(app: Arc<App>) {
    tokio::spawn(async move {
        let mut every = tokio::time::interval(std::time::Duration::from_secs(30));
        loop {
            every.tick().await;
            let live: Vec<i64> = app.agents.lock().unwrap().keys().copied().collect();
            let db = app.db.lock().unwrap();
            let ended: Vec<(i64, String, i64, String, i64)> = match db
                .prepare(
                    "SELECT d.id, d.name, d.owner_id, u.name, d.created FROM devices d
                     JOIN users u ON u.id = d.owner_id WHERE d.temporary AND d.last_seen < ?1",
                )
                .and_then(|mut s| {
                    s.query_map(params![now() - HELP_GRACE], |r| {
                        Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
                    })?
                    .collect::<Result<Vec<_>, _>>()
                }) {
                Ok(rows) => rows,
                Err(e) => {
                    crate::log_line!("help sweep: {e}");
                    continue;
                }
            };
            for (id, name, owner, owner_name, created) in ended.into_iter().filter(|d| !live.contains(&d.0)) {
                crate::help_report::finish(&db, id, "lost", None);
                let _ = db.execute("UPDATE join_links SET expires = 0 WHERE device_id = ?1", params![id]);
                let _ = db.execute("DELETE FROM devices WHERE id = ?1", params![id]);
                activity::record(
                    &db,
                    Actor::Named(owner, &owner_name),
                    "help_ended",
                    Some((id, &name)),
                    json!({ "seconds": now() - created }),
                    &ClientIp::default(),
                );
                crate::log_line!("help session over: {name} (#{id})");
            }
        }
    });
}

/// The agent's builds, from the folder they're kept in (PERISCOPE_AGENTS).
/// Which files in the agents folder anyone may download, and as what: the
/// agents' builds, and the Android app (as an APK, so a phone's browser
/// offers to install it). Nothing else there.
fn downloadable(file: &str) -> Option<&'static str> {
    use crate::deploy::{ANDROID_FILE, ARCHES, build_file};
    if file == ANDROID_FILE {
        Some("application/vnd.android.package-archive")
    } else if ARCHES.iter().any(|a| build_file(a) == file) {
        Some("application/octet-stream")
    } else {
        None
    }
}

pub async fn download(State(app): State<Arc<App>>, Path(file): Path<String>) -> Response {
    let missing = || (StatusCode::NOT_FOUND, "This server doesn't have that download.").into_response();
    let Some(kind) = downloadable(&file) else { return missing() };
    // In pieces, as it's sent: the app is tens of megabytes, and several
    // computers may update at once.
    let path = app.agents_dir.join(&file);
    let Ok(f) = tokio::fs::File::open(&path).await else { return missing() };
    let Some(len) = f.metadata().await.ok().filter(|m| m.is_file()).map(|m| m.len()) else { return missing() };
    Response::builder()
        .header(header::CONTENT_TYPE, kind)
        .header(header::CONTENT_LENGTH, len)
        // Saved on a phone by the app's own name.
        .header(header::CONTENT_DISPOSITION, format!("attachment; filename=\"{}\"", if file == crate::deploy::ANDROID_FILE { "Periscope.apk" } else { &file }))
        // Never kept by a cache on the way (Cloudflare keeps .exe files
        // for hours by default): an agent checks what it fetched against
        // the build the server names, and an old copy fails it.
        .header(header::CACHE_CONTROL, "no-store")
        .body(axum::body::Body::from_stream(crate::drive::tokio_util_stream(f)))
        .unwrap_or_else(|_| missing())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_person_sees_when_they_last_connected_to_each_computer() {
        let dir = std::env::temp_dir().join(format!("periscope-last-used-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        // Alice since 50; Carol (3) took a removed person's id at 1000.
        for (id, name, created) in [(1, "alice", 50), (2, "bob", 0), (3, "carol", 1000)] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', 'admin', ?3)", params![id, name, created]).unwrap();
        }
        // The Shed took a removed computer's id at 700.
        for (id, name, created) in [(10, "Desk", 0), (11, "Laptop", 0), (12, "Shed", 700)] {
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen)
                 VALUES (?1, ?2, 1, '', 'unattended', ?2, 's', ?3, 0)",
                params![id, name, created],
            )
            .unwrap();
        }
        for (actor, kind, device, at) in [
            (1, "connect", 10, 100), (1, "connect", 10, 300), (2, "connect", 11, 500), (1, "connect_failed", 11, 900),
            // The old computer under the Shed's id, and the old person under Carol's.
            (1, "connect", 12, 600), (3, "connect", 10, 400),
        ] {
            db.execute("INSERT INTO events (at, actor_id, kind, device_id, detail) VALUES (?1, ?2, ?3, ?4, '{}')", params![at, actor, kind, device]).unwrap();
        }
        let alice = User { id: 1, name: "alice".into(), username: "alice".into(), role: "admin".into(), two_step: false };
        let listed = listed_in(&db, &Default::default(), &Default::default(), &Default::default(), &alice, None, false).ok().unwrap();
        let used = |name: &str| listed.iter().find(|d| d.name == name).unwrap().last_used;
        // Her latest connection; a failed one, or someone else's, doesn't count.
        assert_eq!(used("Desk"), Some(300));
        assert_eq!(used("Laptop"), None);
        // Before the Shed was the Shed: not its.
        assert_eq!(used("Shed"), None);
        // Carol doesn't inherit whoever had her id before.
        let carol = User { id: 3, name: "carol".into(), username: "carol".into(), role: "admin".into(), two_step: false };
        let hers = listed_in(&db, &Default::default(), &Default::default(), &Default::default(), &carol, None, false).ok().unwrap();
        assert!(hers.iter().all(|d| d.last_used.is_none()));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_link_is_usable_unused_and_in_time() {
        let now = 1_790_000_000;
        assert!(link_usable(None, now + 60, now));
        assert!(!link_usable(Some(4), now + 60, now));
        assert!(!link_usable(None, now - 1, now));
        // Its computer removed: the device is gone, the link used up.
        assert!(!link_usable(None, 0, now));
    }

    #[test]
    fn an_upgrade_with_no_word_for_too_long_has_failed() {
        let now = crate::auth::now();
        let fresh = json!({ "state": "asking", "at": now });
        assert_eq!(upgrade_status(&fresh)["state"], "asking");
        let stale = json!({ "state": "sent", "at": now - UPGRADE_GIVE_UP - 1 });
        assert_eq!(upgrade_status(&stale)["state"], "failed");
        // Ended ones stay as they ended.
        let failed = json!({ "state": "failed", "detail": "declined", "at": 0 });
        assert_eq!(upgrade_status(&failed)["detail"], "declined");
    }

    #[test]
    fn windows_installs_the_service_and_falls_back_to_this_person() {
        let script = windows_script_text("https://p.example", "ABC123", WindowsInstall::Computer);
        let service = script.find("install-service --join \"https://p.example/join/ABC123\"").unwrap();
        let fallback = script.find("if ($LASTEXITCODE -eq 1223) {").unwrap();
        let join = script.find("& $exe join \"https://p.example/join/ABC123\"").unwrap();
        assert!(service < fallback && fallback < join && script.contains("& $exe install\n"));
        // Any other failure stops, rather than joining with a used link.
        assert!(script.contains("} elseif ($LASTEXITCODE -ne 0) {"));
        // Braces as PowerShell needs them, not format!'s.
        assert!(!script.contains("{{") && !script.contains("}}"));
        let only = windows_script_text("https://p.example", "ABC123", WindowsInstall::Service);
        assert!(only.contains("install-service --join") && !only.contains("$LASTEXITCODE"));
        // Just Me: joins and installs for the person, never the service.
        let me = windows_script_text("https://p.example", "ABC123", WindowsInstall::Person);
        assert!(me.contains("& $exe join \"https://p.example/join/ABC123\"") && me.contains("& $exe install\n") && !me.contains("install-service"));
        assert!(!me.contains("{{") && !me.contains("}}"));
        // Linux's whole computer: the system service, joined.
        let linux = linux_service_script_text("https://p.example", "ABC123");
        assert!(linux.contains("install-service --join \"https://p.example/join/ABC123\"") && linux.starts_with("#!/bin/sh"));
        // Ctrl+C and a closed terminal are trapped by name: dash runs no EXIT
        // trap when a signal ends it, and the download would stay behind.
        assert!(linux.contains("trap 'exit 130' INT TERM HUP"));
        let help = linux_help_script_text("https://p.example", "ABC123", "Sam");
        assert!(help.starts_with("#!/bin/sh") && help.contains("get-help \"https://p.example/join/ABC123\""));
        assert!(help.contains("trap 'gone; exit 130' INT TERM HUP") && help.contains("gone() {\n  rm -rf \"$dir\""));
        assert!(help.contains("for Sam to help. Nothing is installed") && !help.contains("{{") && !help.contains("}}"));
    }

    #[test]
    fn a_long_log_is_cut_to_its_start_and_end() {
        let text: String = (0..60_000).map(|i| format!("line {i}\n")).collect();
        let cut = cap_log(&text);
        assert!(cut.len() <= LOG_MOST);
        assert!(cut.starts_with("line 0\n") && cut.ends_with("line 59999\n"));
        let dropped: usize = cut.split("... ").nth(1).unwrap().split(' ').next().unwrap().parse().unwrap();
        assert_eq!(cut.lines().count() - 1 + dropped, 60_000);
        assert_eq!(cap_log("short\n"), "short\n");
    }

    #[test]
    fn detailed_logging_for_an_hour_or_kept_on_until_turned_off() {
        let now = 1_790_000_000;
        assert_eq!(diagnostics_until(false, true, now), None);
        assert_eq!(diagnostics_until(true, false, now), Some(now + 3600));
        assert_eq!(diagnostics_until(true, true, now), Some(DIAGNOSTICS_KEEP));
        // Kept on reads as on to whatever reads it as a time.
        assert!(DIAGNOSTICS_KEEP > now + 100 * 365 * 86_400);

        // Said to the agent: minutes left, and kept on.
        let said = |until| diagnostics_message(until, now);
        assert_eq!(said(None), json!({ "type": "diagnostics", "minutes": 0, "keep": false }));
        assert_eq!(said(Some(now - 5)), json!({ "type": "diagnostics", "minutes": 0, "keep": false }));
        assert_eq!(said(Some(now + 30 * 60 + 1)), json!({ "type": "diagnostics", "minutes": 31, "keep": false }));
        assert_eq!(said(Some(DIAGNOSTICS_KEEP)), json!({ "type": "diagnostics", "minutes": 1440, "keep": true }));

        // Said by the agent.
        assert_eq!(diagnostics_reported(1440, Some(true), None, now), Some(DIAGNOSTICS_KEEP));
        assert_eq!(diagnostics_reported(20, Some(false), Some(DIAGNOSTICS_KEEP), now), Some(now + 1200));
        assert_eq!(diagnostics_reported(0, Some(false), Some(DIAGNOSTICS_KEEP), now), None);
        // An agent from before Keep On: kept on stays so while it's on.
        assert_eq!(diagnostics_reported(1440, None, Some(DIAGNOSTICS_KEEP), now), Some(DIAGNOSTICS_KEEP));
        assert_eq!(diagnostics_reported(0, None, Some(DIAGNOSTICS_KEEP), now), None);
        assert_eq!(diagnostics_reported(60, None, None, now), Some(now + 3600));
    }

    #[test]
    fn an_agent_is_told_where_a_computer_wakes_and_the_server_sends_there_too() {
        let mac = "00:00:5e:00:53:03";
        let to: std::net::Ipv4Addr = "192.0.2.106".parse().unwrap();
        let asked: Value = serde_json::from_str(&wake_message(mac, Some(to))).unwrap();
        assert_eq!(asked, json!({ "type": "wake", "mac": mac, "to": "192.0.2.106" }));
        // Unknown: as older servers asked.
        let asked: Value = serde_json::from_str(&wake_message(mac, None)).unwrap();
        assert_eq!(asked, json!({ "type": "wake", "mac": mac }));
        // The computer in the report: wired on the server's network.
        let machine = json!({ "addresses": [{ "network": "Ethernet", "address": "192.0.2.106", "mac": mac, "kind": "wired" }] }).to_string();
        let nets = networks(&machine);
        let (target, _) = wake_address(&nets);
        assert_eq!(target, Some(to));
        let ip = |s: &str| s.parse::<std::net::Ipv4Addr>().unwrap();
        // One card: it sends everything from its one address.
        assert_eq!(server_here(&nets, target, |_| Some(ip("192.0.2.4"))), (Some(ip("192.0.2.4")), true));
        // Two cards, the default route by the other: still on its network,
        // asked toward the computer rather than by the default route.
        let two_cards = |to: std::net::Ipv4Addr| Some(if to.octets()[..3] == [192, 0, 2] { ip("192.0.2.4") } else { ip("198.51.100.4") });
        assert_eq!(server_here(&nets, target, two_cards), (Some(ip("192.0.2.4")), true));
        // Docker's usual networking: its bridge is no one's network.
        assert_eq!(server_here(&nets, target, |_| Some(ip("172.17.0.2"))), (None, false));
        assert_eq!(server_here(&nets, target, |_| None), (None, false));
        // A saved host's address alone, as gateway.rs asks.
        assert_eq!(server_here(&[], target, two_cards), (Some(ip("192.0.2.4")), true));
        assert_eq!(server_here(&[], None, two_cards), (None, false));
    }

    #[test]
    fn a_router_wakes_a_computer_at_its_first_address_with_that_networks_mac() {
        let machine = r#"{"addresses":[{"kind":"vpn","address":"100.90.1.2"},{"kind":"wifi","mac":"02:00:00:00:00:01"},{"kind":"wired","address":"172.17.0.50","mac":"02:00:00:00:00:51"}]}"#;
        let (target, mac) = wake_address(&networks(machine));
        assert_eq!(target.map(|t| t.to_string()).as_deref(), Some("172.17.0.50"));
        assert_eq!(mac.as_deref(), Some("02:00:00:00:00:51"));
        // No address: its first MAC, the router's every LAN side.
        let (target, mac) = wake_address(&networks(r#"{"addresses":[{"kind":"wired","mac":"02:00:00:00:00:01"}]}"#));
        assert_eq!((target, mac.as_deref()), (None, Some("02:00:00:00:00:01")));
    }

    /// A database with alice (a member) and carol (an admin), alice's
    /// computer #1, and saved hosts by the app's ids: alice's SSH router
    /// (r1), her RDP desktop (d1) and a Quick Connect SSH host (t1); carol's
    /// SSH host (c1).
    fn wake_via_db(name: &str) -> (std::path::PathBuf, rusqlite::Connection, User, User) {
        let dir = std::env::temp_dir().join(format!("periscope-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, user, role) in [(1, "alice", "member"), (2, "carol", "admin"), (3, "bob", "member")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', ?3, 0)", params![id, user, role]).unwrap();
        }
        db.execute(
            "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, machine)
             VALUES (1, 'pc', 1, 'Home', 'ask', 'f', 's', 0, 0, ?1)",
            params![r#"{"addresses":[{"kind":"wired","address":"172.17.0.50","mac":"02-00-00-00-00-51"}]}"#],
        )
        .unwrap();
        for (user, client, protocol, temp) in [(1, "r1", "ssh", 0), (1, "d1", "rdp", 0), (1, "t1", "ssh", 1), (2, "c1", "ssh", 0)] {
            db.execute(
                "INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, client_id, temp) VALUES (?1, ?2, ?3, 'h', 22, '', '', 0, ?2, ?4)",
                params![user, client, protocol, temp],
            )
            .unwrap();
        }
        let user = |id: i64, name: &str, role: &str| User { id, name: name.into(), username: name.into(), role: role.into(), two_step: false };
        (dir, db, user(1, "alice", "member"), user(2, "carol", "admin"))
    }

    #[test]
    fn a_computer_that_last_reported_its_wifi_alone_still_wakes_on_its_wired_card() {
        // 2026-11-14: the desktop woke for a moment with only its Wi-Fi up,
        // said so, and every wake after went to its Wi-Fi card (which can't
        // wake it), and no longer found it saved as a host with a Wake
        // Through, since that host has the wired card's MAC.
        let (dir, db, alice, _) = wake_via_db("wake-remembered");
        db.execute(
            "INSERT INTO saved_hosts (user_id, label, protocol, address, port, username, grp, created, client_id, options) VALUES (1, 'Desk', 'rdp', '172.17.0.50', 3389, '', '', 0, 'desk', ?1)",
            params![r#"{"mac":"02:00:00:00:00:51","wake_via":"r1"}"#],
        )
        .unwrap();
        let store = |machine: &str, at: i64| {
            let kept = with_remembered(&db, 1, machine, at);
            db.execute("UPDATE devices SET machine = ?1 WHERE id = 1", params![kept]).unwrap();
            kept
        };
        // Reported wired as usual, then Wi-Fi alone, its wired card's link
        // not up yet: listed without an address (an agent from before
        // didn't list it at all).
        store(r#"{"addresses":[{"network":"enp37s0","kind":"wired","address":"172.17.0.50","mac":"02-00-00-00-00-51"}]}"#, 1_000);
        for wifi_only in [
            r#"{"addresses":[{"network":"wlan0","kind":"wifi","address":"198.51.100.202","mac":"02:00:00:00:00:77"}],"cards":[{"network":"enp37s0","kind":"wired","mac":"02:00:00:00:00:51"},{"network":"wlan0","kind":"wifi","mac":"02:00:00:00:00:77"}]}"#,
            r#"{"addresses":[{"network":"wlan0","kind":"wifi","address":"198.51.100.202","mac":"02:00:00:00:00:77"}]}"#,
        ] {
            let machine = store(wifi_only, 2_000);
            // Before, only what it reported now counted: the Wi-Fi card.
            let now_only = networks(&machine);
            assert_eq!(wake_address(&now_only), (Some("198.51.100.202".parse().unwrap()), Some("02:00:00:00:00:77".into())));
            // Now its wired card, where it last was, comes first.
            let nets = wake_nets_at(&machine, 2_000);
            assert_eq!(wake_address(&nets), (Some("172.17.0.50".parse().unwrap()), Some("02:00:00:00:00:51".into())));
            let macs: Vec<String> = nets.iter().filter_map(|n| n.mac.clone()).collect();
            assert_eq!(saved_host_wake_via(&db, alice.id, &macs).unwrap(), Some(("Desk".into(), "r1".into())));
            assert!(reported_networks(&machine).contains("and before, so still woken: enp37s0 172.17.0.50 02:00:00:00:00:51 wired"));
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_card_is_remembered_for_half_a_year() {
        let wired = r#"{"addresses":[{"network":"eth0","kind":"wired","address":"192.0.2.10","mac":"02:00:00:00:00:10"}]}"#;
        let vpn_only = r#"{"addresses":[{"network":"tailscale0","kind":"vpn","address":"100.64.0.1"}]}"#;
        let kept = remember("{}", wired, 0);
        let later = remember(&kept, vpn_only, REMEMBER_FOR - 1);
        assert_eq!(wake_nets_at(&later, REMEMBER_FOR - 1).iter().filter_map(|n| n.mac.clone()).collect::<Vec<_>>(), vec!["02:00:00:00:00:10"]);
        // Not reported for longer: forgotten.
        let much_later = remember(&later, vpn_only, REMEMBER_FOR + 1);
        assert!(wake_nets_at(&much_later, REMEMBER_FOR + 1).iter().all(|n| n.mac.is_none()));
        // Wi-Fi with a new made-up MAC every time: the wired card stays.
        let mut kept = remember("{}", wired, 0);
        for i in 0..20 {
            let wifi = format!(r#"{{"addresses":[{{"network":"wlan0","kind":"wifi","address":"192.0.2.20","mac":"02:00:00:00:01:{i:02x}"}}]}}"#);
            kept = remember(&kept, &wifi, 100 + i);
        }
        let seen = serde_json::from_str::<Value>(&kept).unwrap()["seen"].as_array().unwrap().len();
        assert_eq!(seen, REMEMBER_CARDS);
        assert_eq!(wake_address(&wake_nets_at(&kept, 200)), (Some("192.0.2.10".parse().unwrap()), Some("02:00:00:00:00:10".into())));
        // A remembered address goes stale: past a month the card's still
        // woken, at no address of its own (no probe of what may be another
        // machine's address now).
        let wired_then_wifi = remember(&remember("{}", wired, 0), r#"{"addresses":[{"network":"wlan0","kind":"wifi","address":"198.51.100.5","mac":"02:00:00:00:02:01"}]}"#, 10);
        assert_eq!(wake_address(&wake_nets_at(&wired_then_wifi, ADDRESS_FOR - 1)).0, Some("192.0.2.10".parse().unwrap()));
        let stale = wake_nets_at(&wired_then_wifi, ADDRESS_FOR + 1);
        // Sent where it's on now, still for the wired card that wakes it.
        assert_eq!(wake_address(&stale), (Some("198.51.100.5".parse().unwrap()), Some("02:00:00:00:00:10".into())));
        assert!(stale.iter().any(|n| n.mac.as_deref() == Some("02:00:00:00:00:10") && n.v4.is_none()));
        // A report that isn't a machine's is kept as it came.
        assert_eq!(remember(&kept, "null", 5), "null");
    }

    #[test]
    fn a_computer_wakes_through_only_its_waker_s_own_ssh_host() {
        let (dir, db, alice, _) = wake_via_db("wake-via-own");
        let refused = |via: &str| put_wake_via(&db, &alice, 1, Some(via)).err().map(|e| e.0);
        // Not an SSH host, opened once, someone else's, or not there at all.
        for via in ["d1", "t1", "c1", "gone"] {
            assert_eq!(refused(via), Some(StatusCode::BAD_REQUEST), "{via}");
        }
        assert_eq!(wake_via_of(&db, 1, 1).unwrap(), None);
        assert!(put_wake_via(&db, &alice, 1, Some("r1")).is_ok());
        assert_eq!(wake_via_of(&db, 1, 1).unwrap().as_deref(), Some("r1"));
        // None, or nothing typed, is the automatic choice again.
        assert!(put_wake_via(&db, &alice, 1, None).is_ok());
        assert_eq!(wake_via_of(&db, 1, 1).unwrap(), None);
        assert!(put_wake_via(&db, &alice, 1, Some("r1")).is_ok());
        assert!(put_wake_via(&db, &alice, 1, Some(" ")).is_ok());
        assert_eq!(wake_via_of(&db, 1, 1).unwrap(), None);
        // Someone who can't wake it can't set it.
        let bob = User { id: 3, name: "bob".into(), username: "bob".into(), role: "member".into(), two_step: false };
        assert_eq!(put_wake_via(&db, &bob, 1, None).err().map(|e| e.0), Some(StatusCode::NOT_FOUND));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn each_person_keeps_their_own_wake_through_and_it_is_on_their_device_json() {
        let (dir, db, alice, carol) = wake_via_db("wake-via-people");
        assert!(put_wake_via(&db, &alice, 1, Some("r1")).is_ok());
        assert!(put_wake_via(&db, &carol, 1, Some("c1")).is_ok());
        let json = |u: &User| serde_json::to_value(listed_in(&db, &Default::default(), &Default::default(), &Default::default(), u, Some(1), false).ok().unwrap()).unwrap()[0]["wake_via"].clone();
        assert_eq!(json(&alice), json!("r1"));
        assert_eq!(json(&carol), json!("c1"));
        // Clearing one's leaves the other's.
        assert!(put_wake_via(&db, &carol, 1, None).is_ok());
        assert_eq!(json(&carol), Value::Null);
        assert_eq!(json(&alice), json!("r1"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_removed_computer_takes_its_wake_through_with_it() {
        let (dir, db, alice, carol) = wake_via_db("wake-via-removed");
        assert!(put_wake_via(&db, &alice, 1, Some("r1")).is_ok());
        assert!(put_wake_via(&db, &carol, 1, Some("c1")).is_ok());
        db.execute("DELETE FROM devices WHERE id = 1", []).unwrap();
        let left: i64 = db.query_row("SELECT COUNT(*) FROM device_wake_via", [], |r| r.get(0)).unwrap();
        assert_eq!(left, 0);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_the_agents_and_the_android_app_are_downloads() {
        assert_eq!(downloadable("periscope-agent-linux-x86_64"), Some("application/octet-stream"));
        assert_eq!(downloadable("periscope-agent-windows-x64.exe"), Some("application/octet-stream"));
        assert_eq!(downloadable("periscope-android.apk"), Some("application/vnd.android.package-archive"));
        for other in ["../periscope.db", "periscope-agent-linux-riscv64", "notes.txt", ""] {
            assert_eq!(downloadable(other), None, "{other}");
        }
        // The app is listed beside the builds, but no computer is given it.
        assert!(!crate::deploy::ARCHES.contains(&crate::deploy::ANDROID));
        assert_eq!(crate::deploy::platform_label(crate::deploy::ANDROID), "Android App");
    }

    #[test]
    fn a_computer_kept_again_keeps_what_its_owner_gave_it() {
        let (dir, db, _, _) = wake_via_db("rejoin");
        db.execute("UPDATE devices SET name = 'Mum''s PC', grp = 'Family', access = 'unattended' WHERE id = 1", []).unwrap();
        let joined = |name| Joined { name, group: "Home", access: "ask", secret: "new", about: "{}", at: 5 };
        let read = || db.query_row("SELECT name, grp, access, secret FROM devices WHERE id = 1", [], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?, r.get::<_, String>(2)?, r.get::<_, String>(3)?))).unwrap();
        // Kept after a help session again: still Mum's, in Family, and
        // asking every time, as the help page told the person.
        assert_eq!(rejoin(&db, 1, joined("DESKTOP-1"), true).unwrap(), ("Mum's PC".into(), "Family".into()));
        assert_eq!(read(), ("Mum's PC".into(), "Family".into(), "ask".into(), "new".into()));
        // The owner's own install link: what it says.
        assert_eq!(rejoin(&db, 1, joined("DESKTOP-1"), false).unwrap(), ("DESKTOP-1".into(), "Home".into()));
        assert_eq!(read(), ("DESKTOP-1".into(), "Home".into(), "ask".into(), "new".into()));
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A server with Sam's Desk on it (device 7, secret "desk-secret") and
    /// a join link and a deploy key of Sam's, both unused.
    fn joined_app(tag: &str, desk: &str) -> Arc<App> {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-rejoin-{tag}-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'admin', 0)", []).unwrap();
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'Desk', 1, 'Home', 'ask', ?1, ?2, 0, 0)",
                params![desk, secret_hash("desk-secret")],
            ).unwrap();
            db.execute("INSERT INTO join_links (token, owner_id, grp, access, expires) VALUES ('ABCDE-12345', 1, 'Away', 'unattended', ?1)", params![now() + 3600]).unwrap();
            db.execute("INSERT INTO deploy_keys (token, name, owner_id, grp, access, created) VALUES ('AAAAA-BBBBB-CCCCC-DDDDD', 'Fleet', 1, 'Away', 'unattended', 0)", []).unwrap();
        }
        app
    }

    fn desk_now(app: &App) -> (String, String, String, String) {
        app.db.lock().unwrap().query_row("SELECT name, grp, access, secret FROM devices WHERE id = 7", [], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))).unwrap()
    }

    /// The takeover: whoever holds any join link or deploy key of Sam's, and
    /// knows the Desk's fingerprint (every connection to it shows it), joins
    /// "as" the Desk. Its secret must stay the Desk's, with its name, group
    /// and access, and the link stays unused.
    #[tokio::test]
    async fn a_link_and_a_fingerprint_alone_never_take_a_computer_over() {
        let desk = periscope_stream::identity::Identity::generate().unwrap().fingerprint();
        let app = joined_app("takeover", &desk);
        for token in ["ABCDE-12345", "AAAAA-BBBBB-CCCCC-DDDDD"] {
            let body = json!({ "token": token, "fingerprint": desk, "name": "Mine Now", "about": {} });
            let answer = enroll(State(app.clone()), ClientIp::default(), Json(serde_json::from_value(body).unwrap())).await;
            let Err(ApiError(status, said)) = answer else { panic!("{token} took the Desk over") };
            assert_eq!(status, StatusCode::CONFLICT, "{said}");
            assert!(said.contains("already"), "{said}");
            assert_eq!(desk_now(&app), ("Desk".into(), "Home".into(), "ask".into(), secret_hash("desk-secret")));
        }
        let db = app.db.lock().unwrap();
        assert_eq!(db.query_row("SELECT device_id FROM join_links WHERE token = 'ABCDE-12345'", [], |r| r.get::<_, Option<i64>>(0)).unwrap(), None);
        assert_eq!(db.query_row("SELECT uses FROM deploy_keys", [], |r| r.get::<_, i64>(0)).unwrap(), 0);
        assert_eq!(db.query_row("SELECT COUNT(*) FROM devices", [], |r| r.get::<_, i64>(0)).unwrap(), 1);
    }

    /// What an agent that can prove its identity sends with a link.
    fn proving(identity: &periscope_stream::identity::Identity, token: &str, signed_for: &str, at: i64) -> Enroll {
        serde_json::from_value(json!({
            "token": token, "fingerprint": identity.fingerprint(), "name": "DESKTOP-1", "about": {},
            "proof": identity.rejoin_proof(signed_for, at),
        }))
        .unwrap()
    }

    /// The reinstall: the Desk's own agent, holding its key, joins again
    /// with a new link or a deploy key and stays the one computer, with a
    /// new secret (the old one stops working) and the link's group and
    /// access.
    #[tokio::test]
    async fn a_computer_that_proves_its_identity_joins_again_as_itself() {
        let identity = periscope_stream::identity::Identity::generate().unwrap();
        let app = joined_app("proved", &identity.fingerprint());
        for (token, as_sent) in [("ABCDE-12345", " abcde-12345 "), ("AAAAA-BBBBB-CCCCC-DDDDD", "AAAAA-BBBBB-CCCCC-DDDDD")] {
            let before = desk_now(&app).3;
            let answer = enroll(State(app.clone()), ClientIp::default(), Json(proving(&identity, as_sent, token, now()))).await.ok().unwrap().0;
            assert_eq!(answer["device"], 7, "{token}");
            let (name, group, access, secret) = desk_now(&app);
            assert_eq!((name.as_str(), group.as_str(), access.as_str()), ("DESKTOP-1", "Away", "unattended"));
            assert_eq!(secret, secret_hash(answer["secret"].as_str().unwrap()));
            assert_ne!(secret, before);
        }
        let db = app.db.lock().unwrap();
        assert_eq!(db.query_row("SELECT COUNT(*) FROM devices", [], |r| r.get::<_, i64>(0)).unwrap(), 1);
        assert_eq!(db.query_row("SELECT COUNT(*) FROM events WHERE kind = 'device_rejoined'", [], |r| r.get::<_, i64>(0)).unwrap(), 2);
    }

    /// Every proof that isn't the Desk's own for this link, now: another
    /// key's, one signed for another link, a certificate that isn't the
    /// fingerprint's, junk, and one from a clock a week off (said as that).
    #[tokio::test]
    async fn a_proof_is_the_computers_own_for_this_link_and_now() {
        let identity = periscope_stream::identity::Identity::generate().unwrap();
        let other = periscope_stream::identity::Identity::generate().unwrap();
        let app = joined_app("proofs", &identity.fingerprint());
        let with = |change: &dyn Fn(&mut Enroll)| {
            let mut e = proving(&identity, "ABCDE-12345", "ABCDE-12345", now());
            change(&mut e);
            e
        };
        let tries: Vec<(&str, Enroll, &str)> = vec![
            ("another key's signature", with(&|e| e.proof.as_mut().unwrap().signature = proving(&other, "ABCDE-12345", "ABCDE-12345", now()).proof.unwrap().signature), ALREADY_HERE),
            ("another key and its certificate", with(&|e| e.proof = proving(&other, "ABCDE-12345", "ABCDE-12345", now()).proof), ALREADY_HERE),
            ("signed for another link", proving(&identity, "ABCDE-12345", "AAAAA-BBBBB-CCCCC-DDDDD", now()), ALREADY_HERE),
            ("signed for another time", with(&|e| e.proof.as_mut().unwrap().at -= 1), ALREADY_HERE),
            ("not base64", with(&|e| e.proof.as_mut().unwrap().signature = "***".into()), ALREADY_HERE),
            ("a clock a week behind", proving(&identity, "ABCDE-12345", "ABCDE-12345", now() - 7 * 86_400), CLOCK_OFF),
            ("a clock a week ahead", proving(&identity, "ABCDE-12345", "ABCDE-12345", now() + 7 * 86_400), CLOCK_OFF),
        ];
        for (what, e, says) in tries {
            let Err(ApiError(status, said)) = enroll(State(app.clone()), ClientIp::default(), Json(e)).await else { panic!("{what} joined as the Desk") };
            assert_eq!((status, said.as_str()), (StatusCode::CONFLICT, says), "{what}");
            assert_eq!(desk_now(&app), ("Desk".into(), "Home".into(), "ask".into(), secret_hash("desk-secret")), "{what}");
        }
    }

    /// A computer that isn't here yet joins as it always did, whatever its
    /// agent's age: with no proof, and with one.
    #[tokio::test]
    async fn a_new_computer_joins_with_or_without_proof() {
        let desk = periscope_stream::identity::Identity::generate().unwrap();
        let app = joined_app("new", &desk.fingerprint());
        let old_agent = periscope_stream::identity::Identity::generate().unwrap();
        let body = json!({ "token": "ABCDE-12345", "fingerprint": old_agent.fingerprint(), "name": "Laptop", "about": {} });
        let first = enroll(State(app.clone()), ClientIp::default(), Json(serde_json::from_value(body).unwrap())).await.ok().unwrap().0;
        let new_agent = periscope_stream::identity::Identity::generate().unwrap();
        let second = enroll(State(app.clone()), ClientIp::default(), Json(proving(&new_agent, "AAAAA-BBBBB-CCCCC-DDDDD", "AAAAA-BBBBB-CCCCC-DDDDD", now()))).await.ok().unwrap().0;
        assert_ne!(first["device"], 7);
        assert_ne!(second["device"], 7);
        assert_ne!(first["device"], second["device"]);
        let db = app.db.lock().unwrap();
        assert_eq!(db.query_row("SELECT COUNT(*) FROM devices", [], |r| r.get::<_, i64>(0)).unwrap(), 3);
        assert_eq!(db.query_row("SELECT COUNT(*) FROM events WHERE kind = 'device_added'", [], |r| r.get::<_, i64>(0)).unwrap(), 2);
    }

    #[test]
    fn periscope_help_carries_its_link_at_its_end() {
        // The agent's help_link.rs looks for exactly this.
        assert_eq!(
            help_link_tail("https://periscope.example.com", "ABCDE-FGHIJ"),
            "\nPERISCOPE-HELP-LINK:https://periscope.example.com/join/ABCDE-FGHIJ\n"
        );
    }

    #[test]
    fn a_help_link_is_drawn_as_a_qr_code_a_camera_reads() {
        let svg = link_qr("https://periscope.example.com/help/abcde-fghij").unwrap();
        assert!(svg.starts_with("<?xml") && svg.contains("<svg"), "{svg}");
        // The same link draws the same code, on whichever side shows it.
        assert_eq!(Some(svg), link_qr("https://periscope.example.com/help/abcde-fghij"));
    }

    #[test]
    fn link_tokens_are_two_readable_fives() {
        let t = link_token();
        assert_eq!(t.len(), 11);
        assert_eq!(&t[5..6], "-");
        assert!(t.chars().all(|c| c == '-' || c.is_ascii_digit() || c.is_ascii_uppercase()));
        assert!(!t.contains(['I', 'L', 'O', 'U']));
        // (And a deploy key's: four fives, below.)
        let k = readable_token(4);
        assert_eq!(k.len(), 23);
        assert_eq!(k.matches('-').count(), 3);
    }

    #[test]
    fn a_removed_computer_s_number_is_never_given_again() {
        let dir = std::env::temp_dir().join(format!("periscope-ids-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute(
            "INSERT INTO users (name, username, password, role, created) VALUES ('A', 'a', 'x', 'admin', 0)",
            [],
        )
        .unwrap();
        let add = |db: &rusqlite::Connection| {
            let id = next_device_id(db).unwrap();
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen)
                 VALUES (?1, 'pc', 1, 'Home', 'ask', 'f', 's', 0, 0)",
                params![id],
            )
            .unwrap();
            id
        };
        let first = add(&db);
        let second = add(&db);
        db.execute("DELETE FROM devices WHERE id = ?1", params![second]).unwrap();
        let third = add(&db);
        assert!(first < second && second < third, "{first} {second} {third}");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}

#[cfg(test)]
mod controller_support_tests {
    use super::*;

    #[test]
    fn an_install_without_word_for_long_is_taken_as_failed() {
        let now = crate::auth::now();
        let fresh = json!({ "state": "approval", "at": now - 60 });
        assert_eq!(controller_status(&fresh)["state"], "approval");
        let stale = json!({ "state": "sent", "at": now - CONTROLLER_SUPPORT_GIVE_UP - 1 });
        assert_eq!(controller_status(&stale)["state"], "failed");
        // Done stays done, however long ago.
        let done = json!({ "state": "done", "detail": "", "at": now - 99_999 });
        assert_eq!(controller_status(&done)["state"], "done");
    }
}

#[cfg(test)]
mod wake_network_tests {
    use super::*;

    /// OFFICE-PC-LINUX as it reported itself: wired on 192.168.40.x (which wakes
    /// it), Wi-Fi on 192.168.41.x beside the server at 192.168.41.40.
    const REPORT: &str = r#"{"addresses":[
        {"network":"enp37s0","address":"192.168.40.10","mac":"00:00:5e:00:53:01","kind":"wired"},
        {"network":"wlan0","address":"192.168.41.80","mac":"00:00:5e:00:53:02","kind":"wifi"}]}"#;

    #[test]
    fn a_computer_wired_elsewhere_isnt_on_the_servers_network() {
        let nets = networks(REPORT);
        let (target, mac) = wake_address(&nets);
        assert_eq!(target, Some("192.168.40.10".parse().unwrap()));
        assert_eq!(mac.as_deref(), Some("00:00:5e:00:53:01"));
        let server: std::net::Ipv4Addr = "192.168.41.40".parse().unwrap();
        // One of its addresses is on the server's network (the Wi-Fi), but
        // not the one it's woken at, so the server broadcasts there without
        // calling it sent.
        assert_eq!(server_here(&nets, target, |_| Some(server)), (Some(server), false));
        // An agent beside it on the wired network can send it; one on the
        // Wi-Fi network can't.
        let wired_agent = Net { v4: Some("192.168.40.20".parse().unwrap()), mac: None, wired: true };
        let wifi_agent = Net { v4: Some("192.168.41.30".parse().unwrap()), mac: None, wired: false };
        assert!(shares_lan(&wired_agent, &wake_networks(&nets, target)));
        assert!(!shares_lan(&wifi_agent, &wake_networks(&nets, target)));
    }

    #[test]
    fn the_wired_address_is_woken_whatever_order_it_came_in() {
        // Wi-Fi listed first (a dock's NIC comes after it).
        let nets = networks(r#"{"addresses":[
            {"network":"wlan0","address":"192.168.41.80","mac":"00:00:5e:00:53:02","kind":"wifi"},
            {"network":"enx00e04c","address":"192.168.40.10","mac":"00:00:5e:00:53:01","kind":"wired"}]}"#);
        let (target, mac) = wake_address(&nets);
        assert_eq!(target, Some("192.168.40.10".parse().unwrap()));
        assert_eq!(mac.as_deref(), Some("00:00:5e:00:53:01"));
        // Wi-Fi only: that's where it wakes.
        let nets = networks(r#"{"addresses":[{"network":"wlan0","address":"192.168.41.80","mac":"00:00:5e:00:53:02","kind":"wifi"}]}"#);
        assert_eq!(wake_address(&nets).0, Some("192.168.41.80".parse().unwrap()));
    }

    #[test]
    fn its_networks_broadcast_only_on_private_addresses() {
        assert_eq!(network_broadcast("192.168.40.10".parse().unwrap()), Some("192.168.40.255".parse().unwrap()));
        assert_eq!(network_broadcast("192.168.1.20".parse().unwrap()), Some("192.168.1.255".parse().unwrap()));
        // Tailscale, public: someone else's .255.
        assert_eq!(network_broadcast("100.101.102.103".parse().unwrap()), None);
        assert_eq!(network_broadcast("203.0.113.7".parse().unwrap()), None);
    }

    #[test]
    fn with_no_address_every_network_counts() {
        let nets = networks(r#"{"addresses":[{"network":"enp3s0","mac":"00:00:5e:00:53:01","kind":"wired"}]}"#);
        assert_eq!(wake_networks(&nets, None).len(), nets.len());
    }
}

#[cfg(test)]
mod check_tests {
    #[test]
    fn a_mailed_link_never_goes_where_the_asking_request_said() {
        let dir = std::env::temp_dir().join(format!("periscope-mail-base-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        // Nothing configured, no admin seen yet: no address, so no link.
        assert_eq!(super::mail_base(None, &db), None);
        // An admin opened Server at this address: links go there.
        super::remember_admin_address(&db, "https://remote.example.com");
        assert_eq!(super::mail_base(None, &db).as_deref(), Some("https://remote.example.com"));
        // The configured address wins.
        assert_eq!(super::mail_base(Some("https://periscope.example.org/"), &db).as_deref(), Some("https://periscope.example.org"));
        drop(db);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    use super::*;

    #[test]
    fn one_check_at_a_time_and_let_go_however_it_ends() {
        static SET: std::sync::Mutex<Vec<i64>> = std::sync::Mutex::new(Vec::new());
        let first = Busy::take(&SET, 7).expect("free");
        assert!(Busy::take(&SET, 7).is_none(), "a second at once is refused");
        assert!(Busy::take(&SET, 8).is_some(), "another computer isn't held up");
        drop(first);
        assert!(Busy::take(&SET, 7).is_some(), "free again once the first is dropped");
    }

    #[test]
    fn a_routers_ping_command_and_whether_it_ran() {
        let ip: std::net::Ipv4Addr = "192.0.2.7".parse().unwrap();
        assert_eq!(router_ping_command(ip), "case \"$(uname -s 2>/dev/null)\" in Darwin|*BSD) ping -c 4 -t 5 192.0.2.7;; *) ping -c 4 -W 1 192.0.2.7;; esac");
        assert_eq!(windows_ping_command(ip), "ping -n 4 -w 1000 192.0.2.7");
        assert!(ping_ran("4 packets transmitted, 0 received, 100% packet loss"));
        assert!(ping_ran("Pakete: Gesendet = 4, Empfangen = 0, Verloren = 4 (100% Verlust)"));
        assert!(!ping_ran("'case' is not recognized as an internal or external command"));
    }
}

#[cfg(test)]
mod power_tests {
    use super::*;

    #[test]
    fn an_agent_that_knows_power_is_asked_whatever_it_runs_as() {
        for action in [PowerAction::Sleep, PowerAction::Restart, PowerAction::ShutDown] {
            assert_eq!(power_route("Desk", &json!({ "power": true, "runs_as": "service" }), action), Ok(PowerRoute::Ask));
            assert_eq!(power_route("Desk", &json!({ "power": true, "runs_as": "person" }), action), Ok(PowerRoute::Ask));
        }
    }

    #[test]
    fn safe_mode_only_from_an_agent_that_says_it_can() {
        let windows_service = json!({ "power": true, "runs_as": "service", "safe_boot": true });
        assert_eq!(power_route("Desk", &windows_service, PowerAction::RestartSafe), Ok(PowerRoute::Ask));
        // Linux, or Windows with the agent for the person signed in.
        let no = "Desk can't restart in Safe Mode from here: only a Windows computer with Periscope Agent installed as the service can.";
        assert_eq!(power_route("Desk", &json!({ "power": true, "runs_as": "service", "safe_boot": false }), PowerAction::RestartSafe), Err(no.to_owned()));
        assert_eq!(power_route("Desk", &json!({ "power": true, "runs_as": "person" }), PowerAction::RestartSafe), Err(no.to_owned()));
        // Before Safe Mode: never the old restart in its place.
        let told = "Desk's agent is too old for this. Update the agent, then try again.";
        assert_eq!(power_route("Desk", &json!({ "runs_as": "service" }), PowerAction::RestartSafe), Err(told.to_owned()));
        assert_eq!(PowerAction::parse("restart_safe"), Some(PowerAction::RestartSafe));
        assert_eq!(PowerAction::RestartSafe.word(), "restart_safe");
        assert_eq!(power_refusal("Desk", PowerAction::RestartSafe, "needs_service", "").split(':').next(), Some("Desk wouldn't restart in Safe Mode"));
        assert_eq!(power_refusal("Desk", PowerAction::RestartSafe, "failed", "bcdedit couldn't set Safe Mode for the next start: Access is denied."), "Desk couldn't restart in Safe Mode: bcdedit couldn't set Safe Mode for the next start: Access is denied.");
    }

    #[test]
    fn an_agent_too_old_is_told_to_update_but_a_service_one_still_restarts() {
        let old_service = json!({ "runs_as": "service", "version": "1.0.0-dev15" });
        assert_eq!(power_route("Desk", &old_service, PowerAction::Restart), Ok(PowerRoute::OldRestart));
        let told = "Desk's agent is too old for this. Update the agent, then try again.";
        assert_eq!(power_route("Desk", &old_service, PowerAction::Sleep), Err(told.to_owned()));
        assert_eq!(power_route("Desk", &old_service, PowerAction::ShutDown), Err(told.to_owned()));
        for action in [PowerAction::Sleep, PowerAction::Restart, PowerAction::ShutDown] {
            assert_eq!(power_route("Desk", &json!({ "runs_as": "person" }), action), Err(told.to_owned()));
            assert_eq!(power_route("Desk", &Value::Null, action), Err(told.to_owned()));
        }
    }

    #[test]
    fn a_refusal_says_why_in_words() {
        let said = power_refusal("Desk", PowerAction::ShutDown, "needs_service", "");
        assert!(said.starts_with("Desk wouldn't shut down: its agent runs as the person signed in there"), "{said}");
        assert!(said.contains("as the service"), "{said}");
        assert_eq!(power_refusal("Desk", PowerAction::Sleep, "unsupported", ""), "Desk can't go to sleep: its system says it has no way to.");
        assert_eq!(power_refusal("Desk", PowerAction::Restart, "not_allowed", ""), "Desk wouldn't restart: its system doesn't allow it.");
        assert_eq!(power_refusal("Desk", PowerAction::Restart, "failed", "Access is denied.(5)"), "Desk couldn't restart: Access is denied.(5).");
        assert_eq!(power_refusal("Desk", PowerAction::Restart, "failed", "Interactive authentication required."), "Desk couldn't restart: Interactive authentication required.");
        assert_eq!(power_refusal("Desk", PowerAction::Sleep, "failed", " "), "Desk couldn't go to sleep.");
    }

    fn power_db(name: &str) -> (std::path::PathBuf, rusqlite::Connection) {
        let dir = std::env::temp_dir().join(format!("periscope-power-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, role) in [(1, "admin"), (2, "member"), (3, "member")] {
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', ?3, 0)", params![id, format!("u{id}"), role]).unwrap();
        }
        // 1: Vic's own; 2: a help session's, lent to Vic.
        for (id, temporary) in [(1, 0), (2, 1)] {
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary, agent) VALUES (?1, 'Desk', 2, '', 'ask', ?3, 's', 0, 0, ?2, '{\"power\":true,\"runs_as\":\"service\"}')",
                params![id, temporary, format!("f{id}")],
            )
            .unwrap();
        }
        // Desk is shared with Wes.
        db.execute("INSERT INTO device_shares (device_id, user_id) VALUES (1, 3)", []).unwrap();
        (dir, db)
    }

    fn person(id: i64, role: &str) -> User {
        User { id, name: format!("u{id}"), username: format!("u{id}"), role: role.into(), two_step: false }
    }

    #[test]
    fn a_restart_shows_on_the_listing_until_a_new_start_says_hello() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-restart-listing-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Vic', 'vic', 'x', 'admin', 0)", []).unwrap();
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary, agent) VALUES (1, 'Desk', 1, '', 'ask', 'f1', 's', 0, 0, 0, '{\"power\":true,\"runs_as\":\"service\",\"boot\":\"b1\",\"safe_boot\":true}')",
                [],
            )
            .unwrap();
        }
        let vic = person(1, "admin");
        let desk = |app: &App| serde_json::to_value(listed(app, &vic, Some(1)).ok().unwrap()).unwrap()[0].clone();
        // Nothing restarting: no restart, the start it's on, Safe Mode offered.
        let d = desk(&app);
        assert_eq!((d["restart"].clone(), d["boot"].clone(), d["safe_boot"].clone(), d["safe_mode"].clone()), (Value::Null, json!("b1"), json!(true), json!(false)));
        // Asked to restart in Safe Mode; it's offline (gone down).
        let agent: Value = serde_json::from_str(r#"{"boot":"b1"}"#).unwrap();
        let view = watch_restart(&app, 1, true, "Vic", &agent);
        assert_eq!((view["phase"].clone(), view["safe"].clone(), view["by"].clone()), (json!("starting"), json!(true), json!("Vic")));
        assert_eq!(desk(&app)["restart"]["phase"], "starting");
        // The old start saying hello again isn't back.
        crate::agents::handle(&app, 1, r#"{"type":"hello","about":{},"agent":{"power":true,"runs_as":"service","boot":"b1"}}"#);
        assert_eq!(desk(&app)["restart"]["phase"], "starting");
        // A new start is.
        crate::agents::handle(&app, 1, r#"{"type":"hello","about":{},"agent":{"power":true,"runs_as":"service","boot":"b2","safe_mode":true,"safe_boot":true}}"#);
        let d = desk(&app);
        assert_eq!((d["restart"]["phase"].clone(), d["boot"].clone()), (json!("back"), json!("b2")));
        // Safe Mode is said only while it's online (it isn't connected here).
        assert_eq!(d["safe_mode"], false);
    }

    #[test]
    fn power_is_only_for_whoever_manages_it_and_never_a_help_sessions_computer() {
        let (dir, db) = power_db("who");
        // Its owner and an admin may.
        let (name, agent) = power_target(&db, &person(2, "member"), 1).unwrap();
        assert_eq!((name.as_str(), agent["power"].clone()), ("Desk", json!(true)));
        assert!(power_target(&db, &person(1, "admin"), 1).is_ok());
        // Someone it's shared with is told it isn't there, as anyone else.
        assert_eq!(power_target(&db, &person(3, "member"), 1).unwrap_err().0, StatusCode::NOT_FOUND);
        // A help session's computer: refused, even to its helper and an admin.
        for who in [person(2, "member"), person(1, "admin")] {
            let no = power_target(&db, &who, 2).unwrap_err();
            assert_eq!(no.0, StatusCode::CONFLICT);
        }
        assert_eq!(power_target(&db, &person(1, "admin"), 99).unwrap_err().0, StatusCode::NOT_FOUND);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn an_answer_is_heard_as_it_came() {
        let (tx, rx) = tokio::sync::oneshot::channel();
        tx.send(Ok(r#"{"type":"power","ok":false,"why":"not_allowed"}"#.to_owned())).unwrap();
        let heard = power_heard(rx, std::time::Duration::from_secs(10), || true).await;
        assert_eq!(heard, PowerHeard::Answer(json!({ "type": "power", "ok": false, "why": "not_allowed" })));
    }

    #[tokio::test(start_paused = true)]
    async fn no_answer_in_ten_seconds_from_a_computer_still_on_is_said_so() {
        let (_tx, rx) = tokio::sync::oneshot::channel::<Result<String, String>>();
        let started = tokio::time::Instant::now();
        assert_eq!(power_heard(rx, POWER_ANSWER, || true).await, PowerHeard::Silent);
        assert!(started.elapsed() >= POWER_ANSWER);
    }

    #[tokio::test(start_paused = true)]
    async fn gone_without_a_word_is_asked_not_done() {
        // Its connection went (asleep, off, or its network dropped): not an
        // answer either way.
        let (_tx, rx) = tokio::sync::oneshot::channel::<Result<String, String>>();
        assert_eq!(power_heard(rx, POWER_ANSWER, || false).await, PowerHeard::Gone);
        let (tx, rx) = tokio::sync::oneshot::channel::<Result<String, String>>();
        drop(tx);
        assert_eq!(power_heard(rx, POWER_ANSWER, || false).await, PowerHeard::Gone);
        // An answer that did get out counts, whatever came after.
        let (tx, rx) = tokio::sync::oneshot::channel();
        tx.send(Ok(r#"{"ok":true}"#.to_owned())).unwrap();
        assert_eq!(power_heard(rx, POWER_ANSWER, || false).await, PowerHeard::Answer(json!({ "ok": true })));
    }

    #[test]
    fn the_words_are_the_agents() {
        for (word, action) in [("sleep", PowerAction::Sleep), ("restart", PowerAction::Restart), ("shutdown", PowerAction::ShutDown)] {
            assert_eq!(PowerAction::parse(word), Some(action));
            assert_eq!(action.word(), word);
        }
        assert_eq!(PowerAction::parse("hibernate"), None);
    }

    /// The list of computers carries the public address services a session
    /// through this server asks, for the app to follow: the server's own,
    /// and none when they're off or every connection is relayed.
    #[tokio::test]
    async fn the_list_names_the_public_address_services_to_ask() {
        let mut app = crate::test_app(&std::env::temp_dir().join(format!("periscope-list-stun-{}", std::process::id())));
        app.db.lock().unwrap().execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Ada', 'ada', 'x', 'admin', 0)", []).unwrap();
        let ada = || User { id: 1, name: "Ada".into(), username: "ada".into(), role: "admin".into(), two_step: false };
        // PERISCOPE_STUN=off: an empty list (said, not left out).
        let off = list(State(app.clone()), ada()).await.ok().unwrap().0;
        assert_eq!(off["stun"], json!([]));
        assert_eq!(off["devices"], json!([]));
        // Its own services: exactly those.
        Arc::get_mut(&mut app).unwrap().stun = vec!["192.0.2.53:3478".into(), "stun.example.com:3478".into()];
        let own = list(State(app.clone()), ada()).await.ok().unwrap().0;
        assert_eq!(own["stun"], json!(["192.0.2.53:3478", "stun.example.com:3478"]));
        // Every connection relayed: none, whatever the list.
        Arc::get_mut(&mut app).unwrap().relay_only = true;
        let relayed = list(State(app.clone()), ada()).await.ok().unwrap().0;
        assert_eq!(relayed["stun"], json!([]));
        let _ = std::fs::remove_dir_all(&app.data_dir);
    }
}
