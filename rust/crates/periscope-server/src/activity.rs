//! What happened on the server, for admins: sign-ins (and failed ones),
//! connections and when computers were in use, computers added, shared and
//! removed, people invited, joining and leaving, roles and passwords
//! changed. Kept for [KEEP_DAYS].
//!
//! Each entry keeps the names as they were, so it still reads right after
//! a person or a computer is gone.

use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;

use axum::Json;
use axum::extract::{ConnectInfo, FromRequestParts, Query, State};
use axum::http::request::Parts;
use rusqlite::{Connection, OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::App;
use crate::auth::{ApiError, ApiResult, User, now};

const KEEP_DAYS: i64 = 90;
const PAGE: i64 = 50;

/// Where a request came from: the address it came from, or the one a proxy
/// on this machine or network says it forwarded (never a forwarded address
/// from the internet at large, which anyone could make up).
#[derive(Clone, Debug, Default)]
pub struct ClientIp(pub Option<String>);

/// How many proxies stand in front of this server (PERISCOPE_TRUSTED_PROXIES):
/// unset, the nearest one is believed; 0, none is (X-Forwarded-For is ignored).
fn trusted_proxies() -> Option<usize> {
    static SAID: std::sync::OnceLock<Option<usize>> = std::sync::OnceLock::new();
    *SAID.get_or_init(|| std::env::var("PERISCOPE_TRUSTED_PROXIES").ok().and_then(|v| v.trim().parse().ok()))
}

/// The caller's address, from the peer and what X-Forwarded-For says. A
/// proxy adds the address it heard from at the END of the list, after
/// whatever the caller sent, so only the end can be believed: the first
/// entry is whatever the caller typed, and believing it let anyone pick
/// their own address for the sign-in limits and for Activity.
///
/// With [proxies] unset, the last entry is the caller (a proxy on this same
/// machine that heard from another proxy there adds a loopback address:
/// those are skipped). With a count, that many entries from the end are
/// proxies' own. Nothing left of an entry that isn't an address is read.
pub(crate) fn client_address(peer: Option<IpAddr>, forwarded: Option<&str>, proxies: Option<usize>) -> Option<String> {
    let local = |ip: &IpAddr| match ip.to_canonical() {
        IpAddr::V4(v4) => v4.is_loopback() || v4.is_private(),
        IpAddr::V6(v6) => v6.is_loopback() || v6.is_unique_local(),
    };
    let own = |ip: IpAddr| Some(ip.to_canonical().to_string());
    let Some(peer) = peer else {
        // No peer address (a test, a socket without one): nothing to weigh.
        return forwarded.and_then(|v| v.rsplit(',').next()).and_then(|p| p.trim().parse::<IpAddr>().ok()).and_then(own);
    };
    // Only a proxy on this machine or network is believed at all.
    if !local(&peer) || proxies == Some(0) {
        return own(peer);
    }
    // From the end, as far as the entries are addresses.
    let said: Vec<IpAddr> = forwarded
        .map(|v| v.rsplit(',').map_while(|p| p.trim().parse::<IpAddr>().ok()).collect())
        .unwrap_or_default();
    let found = match proxies {
        Some(n) => said.get(n - 1).copied(),
        None => said.iter().find(|ip| !ip.to_canonical().is_loopback()).or(said.first()).copied(),
    };
    found.and_then(own).or(own(peer))
}

impl<S: Send + Sync> FromRequestParts<S> for ClientIp {
    type Rejection = std::convert::Infallible;

    async fn from_request_parts(parts: &mut Parts, _: &S) -> Result<Self, Self::Rejection> {
        let peer = parts.extensions.get::<ConnectInfo<SocketAddr>>().map(|c| c.0.ip());
        let forwarded = parts.headers.get("x-forwarded-for").and_then(|v| v.to_str().ok());
        Ok(Self(client_address(peer, forwarded, trusted_proxies())))
    }
}

/// Who did it, as they were then.
#[derive(Clone, Copy)]
pub enum Actor<'a> {
    User(&'a User),
    /// Someone by id and name (the owner of an install link, say).
    Named(i64, &'a str),
    /// Not signed in (a failed sign-in).
    Nobody,
}

/// Notes [kind] in the log. Never fails what's being done: a note that
/// can't be written is only reported.
/// Every kind of entry the server records. The app and the web console each
/// have words for every one (test/event_kinds_test.dart reads this list),
/// and recording a kind that isn't here fails in debug builds and tests, so
/// a new kind can't show as its raw name.
pub const KINDS: &[&str] = &[
    "agent_update",
    "agent_update_failed",
    "agent_updated",
    "alert_sent",
    "alert_settings_changed",
    "alert_test_sent",
    "backup_deleted",
    "backup_downloaded",
    "backup_made",
    "backup_pulled",
    "backup_restored",
    "backup_schedule",
    "backup_token_made",
    "backup_token_off",
    "change_undone",
    "command_run",
    "connect",
    "connect_failed",
    "connection_notices",
    "computer_locked",
    "controller_support",
    "controller_support_done",
    "controller_support_failed",
    "deploy_key_made",
    "deploy_key_revoked",
    "device_added",
    "device_changed",
    "device_left",
    "device_rejoined",
    "device_kept",
    "device_removed",
    "device_shared",
    "device_signed_out",
    "devices_signed_out",
    "diagnostics_off",
    "diagnostics_on",
    "display_support",
    "display_support_done",
    "display_support_failed",
    "email_settings_changed",
    "email_test_sent",
    "file_deleted",
    "file_downloaded",
    "file_renamed",
    "file_uploaded",
    "files_opened",
    "folder_made",
    "help_ended",
    "help_link_canceled",
    "help_link_made",
    "help_started",
    "host_power",
    "host_wake_sent",
    "install_link_made",
    "invite_canceled",
    "invite_made",
    "lock_on_disconnect",
    "note_left",
    "note_read",
    "logs_fetched",
    "password_changed",
    "password_set",
    "password_login_off",
    "password_login_on",
    "password_policy",
    "password_reset",
    "person_joined",
    "person_removed",
    "pictures_off",
    "pictures_on",
    "recovery_codes",
    "remote_desktop_opened",
    "renamed",
    "reset_link_emailed",
    "reset_link_made",
    "role_changed",
    "server_renamed",
    "session_end",
    "session_ended",
    "session_start",
    "session_joined",
    "control_asked",
    "control_given",
    "control_taken",
    "control_released",
    "viewer_removed",
    "helper_invited",
    "helper_invite_used",
    "handed_over",
    "setup",
    "share_link_made",
    "share_link_revoked",
    "sign_in",
    "sign_in_failed",
    "sign_out",
    "sso_linked",
    "email_changed",
    "sso_provider_added",
    "sso_provider_changed",
    "sso_provider_removed",
    "sso_unlinked",
    "sync_deleted",
    "terminal_opened",
    "two_step_off",
    "two_step_on",
    "two_step_reset",
    "restart_asked",
    "computer_power",
    "computer_power_failed",
    "upgrade_asked",
    "upgrade_done",
    "upgrade_failed",
    "wake_sent",
    "web_terminal_off",
    "web_terminal_on",
    "block_input_off",
    "block_input_on",
    "input_blocked",
    "input_unblocked",
    "privacy_mode_off",
    "privacy_mode_on",
    "run_command_off",
    "run_command_on",
    "privacy_started",
    "privacy_ended",
    "forward_started",
    "forward_stopped",
    "recording_on",
    "recording_off",
    "recordings_kept",
    "recordings_pruned",
    "recording_saved",
    "recording_viewed",
    "recording_downloaded",
    "recording_deleted",
    "recording_missed",
    "printed",
];

pub fn record(
    db: &Connection,
    actor: Actor,
    kind: &str,
    device: Option<(i64, &str)>,
    detail: Value,
    ip: &ClientIp,
) {
    debug_assert!(KINDS.contains(&kind), "activity kind {kind:?} isn't in activity::KINDS");
    let (actor_id, actor_name) = match actor {
        Actor::User(u) => (Some(u.id), Some(u.name.as_str())),
        Actor::Named(id, name) => (Some(id), Some(name)),
        Actor::Nobody => (None, None),
    };
    if let Err(e) = db.execute(
        "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail, ip)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
        params![
            now(),
            actor_id,
            actor_name,
            kind,
            device.map(|d| d.0),
            device.map(|d| d.1),
            detail.to_string(),
            ip.0
        ],
    ) {
        crate::log_line!("activity not recorded ({kind}): {e}");
    }
}

/// Clears out entries older than [KEEP_DAYS], now and once a day.
pub fn start_pruning(app: Arc<App>) {
    tokio::spawn(async move {
        let mut every = tokio::time::interval(Duration::from_secs(86_400));
        loop {
            every.tick().await;
            let cutoff = now() - KEEP_DAYS * 86_400;
            if let Err(e) = app
                .db
                .lock()
                .unwrap()
                .execute_batch(&format!(
                    "DELETE FROM events WHERE at < {cutoff}; DELETE FROM uninstalls WHERE created < {cutoff};"
                ))
            {
                crate::log_line!("activity not pruned: {e}");
            }
            crate::help_report::prune(&app.db.lock().unwrap(), now());
            crate::recordings::prune(&app, now());
        }
    });
}

/// What a computer's page shows as its History, to whoever manages it (its
/// owner too, not only admins): connections, updates, sharing and changes.
/// A member's export of their computer's Activity is these and no more.
pub const HISTORY_KINDS: &[&str] = &[
    "connect",
    "connect_failed",
    "session_start",
    "session_end",
    "agent_update",
    "agent_updated",
    "agent_update_failed",
    "device_shared",
    "device_added",
    "device_rejoined",
    "device_changed",
    "diagnostics_on",
    "diagnostics_off",
    "logs_fetched",
    "command_run",
    "note_left",
    "note_read",
    "forward_started",
    "forward_stopped",
    "recording_saved",
    "recording_viewed",
    "recording_downloaded",
    "recording_deleted",
    "recording_missed",
    "printed",
];

/// The most a page can hold when asked for more than [PAGE] (an export
/// going through everything).
const MAX_PAGE: i64 = 1000;

#[derive(Deserialize, Default)]
pub struct Filter {
    /// Entries before this one, for the next page.
    before: Option<i64>,
    /// Only these kinds, comma-separated.
    kinds: Option<String>,
    /// Only entries naming this: a person, a computer, an address.
    q: Option<String>,
    /// Only what this person did (their page's Recent Activity), since they
    /// joined: an id freed by someone removed can be given to someone new.
    person: Option<i64>,
    /// Only what happened with this computer (its page's History). A member
    /// may ask for one they own, and gets what its History shows them.
    device: Option<i64>,
    /// Only entries from this time on (unix seconds): an export's range.
    since: Option<i64>,
    /// How many to a page, up to [MAX_PAGE] (an export); [PAGE] when unset.
    limit: Option<i64>,
}

/// The newest entries first, a page at a time: admins, everything; whoever
/// owns a computer, its History (with `device`) and nothing more.
pub async fn list(State(app): State<Arc<App>>, user: User, Query(f): Query<Filter>) -> ApiResult<Json<Value>> {
    let forbidden = || ApiError::new(axum::http::StatusCode::FORBIDDEN, "Only an admin can do that.");
    let mut kinds: Vec<String> = f
        .kinds
        .as_deref()
        .unwrap_or("")
        .split(',')
        .map(str::trim)
        .filter(|k| !k.is_empty())
        .map(str::to_owned)
        .collect();
    let db = app.db.lock().unwrap();
    // Not an admin: only a computer of their own, only its History's kinds,
    // and not where each came from (its page doesn't show that either).
    let member = !user.admin();
    if member {
        let Some(device) = f.device else { return Err(forbidden()) };
        let owner: Option<i64> = db.query_row("SELECT owner_id FROM devices WHERE id = ?1", params![device], |r| r.get(0)).optional()?;
        if owner != Some(user.id) || f.person.is_some() {
            return Err(forbidden());
        }
        kinds = if kinds.is_empty() {
            HISTORY_KINDS.iter().map(|k| (*k).to_owned()).collect()
        } else {
            kinds.into_iter().filter(|k| HISTORY_KINDS.contains(&k.as_str())).collect()
        };
        if kinds.is_empty() {
            return Ok(Json(json!({ "events": [], "more": false, "person": null, "device": device })));
        }
    }
    // (A member's search doesn't look at addresses: they never see them.)
    let q = f.q.as_deref().map(str::trim).filter(|q| !q.is_empty()).map(|q| format!("%{q}%"));
    let page = f.limit.unwrap_or(PAGE).clamp(1, MAX_PAGE);
    // The kinds as a JSON list, matched with json_each: any number, no
    // text pasted into the query.
    let kinds_json = serde_json::to_string(&kinds).unwrap_or_else(|_| "[]".into());
    let mut stmt = db.prepare(
        "SELECT id, at, actor_name, kind, device_id, device_name, detail, ip FROM events
         WHERE (?1 IS NULL OR id < ?1)
           AND (?2 = '[]' OR kind IN (SELECT value FROM json_each(?2)))
           AND (?3 IS NULL OR actor_name LIKE ?3 OR device_name LIKE ?3 OR (?8 = 0 AND ip LIKE ?3) OR detail LIKE ?3)
           AND (?5 IS NULL OR (actor_id = ?5 AND at >= (SELECT created FROM users WHERE id = ?5)))
           AND (?6 IS NULL OR device_id = ?6)
           AND (?7 IS NULL OR at >= ?7)
         ORDER BY id DESC LIMIT ?4",
    )?;
    let events = stmt
        .query_map(params![f.before, kinds_json, q, page + 1, f.person, f.device, f.since, member], |r| {
            Ok(json!({
                "id": r.get::<_, i64>(0)?,
                "at": r.get::<_, i64>(1)?,
                "actor": r.get::<_, Option<String>>(2)?,
                "kind": r.get::<_, String>(3)?,
                "device_id": r.get::<_, Option<i64>>(4)?,
                "device": r.get::<_, Option<String>>(5)?,
                "detail": serde_json::from_str::<Value>(&r.get::<_, String>(6)?).unwrap_or(Value::Null),
                "ip": if member { None } else { r.get::<_, Option<String>>(7)? },
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    // Which of these an admin can still undo: they kept what they changed
    // from, and haven't been undone. What's been undone, read once (not
    // once an entry: an export's thousand-entry pages read it a thousand
    // times otherwise).
    let undone_ids: std::collections::HashSet<i64> = db
        .prepare("SELECT json_extract(detail, '$.of') FROM events WHERE kind = 'change_undone'")?
        .query_map([], |r| r.get::<_, Option<i64>>(0))?
        .filter_map(|r| r.ok().flatten())
        .collect();
    let mut events = events;
    for e in &mut events {
        let id = e["id"].as_i64().unwrap_or(0);
        let kind = e["kind"].as_str().unwrap_or("");
        let reversible = matches!(kind, "device_changed" | "role_changed" | "server_renamed" | "password_policy")
            && e["detail"]["from"].is_object()
            || (matches!(kind, "role_changed" | "server_renamed" | "password_policy") && !e["detail"]["from"].is_null());
        let undone = undone_ids.contains(&id);
        let help = matches!(kind, "help_started" | "help_ended");
        let saved = kind == "recording_saved";
        e["undoable"] = json!(reversible && !undone && !member);
        e["undone"] = json!(undone);
        // A help session's start and end: whether it has a Session Report
        // this reader may open (none from before reports, nor one they
        // weren't in), for View Report.
        if help {
            if let Some(device) = e["device_id"].as_i64() {
                e["report"] = json!(crate::help_report::may_see(&db, &user, device)?);
            }
        }
        // A recording kept: whether it's still there for this reader to
        // play (Play Recording).
        if saved
            && let Some(rec) = e["detail"]["recording"].as_i64()
        {
            let there: bool = db.query_row("SELECT EXISTS (SELECT 1 FROM recordings WHERE id = ?1 AND done IS NOT NULL AND size > 0)", params![rec], |r| r.get(0))?;
            e["recording"] = json!(there && crate::recordings::may_see(&db, &user, rec)?);
        }
    }
    let more = events.len() as i64 > page;
    let events: Vec<Value> = events.into_iter().take(page as usize).collect();
    // Says whose it is, when asked for one person's or one computer's: a
    // page can tell this from an older server, which would answer with
    // everyone's.
    Ok(Json(json!({ "events": events, "more": more, "person": f.person, "device": f.device })))
}

/// Puts a change back as it was: a computer's name, group, access, tags or
/// watch, someone's role, the server's name or the password policy. Only
/// while the thing still has the value the change gave it, so undoing an old
/// change never overwrites a newer one.
pub async fn undo(
    State(app): State<Arc<App>>,
    user: User,
    ip: ClientIp,
    axum::extract::Path(id): axum::extract::Path<i64>,
) -> ApiResult<Json<Value>> {
    use axum::http::StatusCode;
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let db = app.db.lock().unwrap();
    let found: Option<(String, Option<i64>, String)> = db
        .query_row("SELECT kind, device_id, detail FROM events WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .optional()?;
    let Some((kind, device_id, detail)) = found else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, "That entry isn't there."));
    };
    let detail: Value = serde_json::from_str(&detail).unwrap_or(Value::Null);
    let already: bool = db.query_row(
        "SELECT COUNT(*) > 0 FROM events WHERE kind = 'change_undone' AND json_extract(detail, '$.of') = ?1",
        params![id],
        |r| r.get(0),
    )?;
    if already {
        return Err(ApiError::new(StatusCode::CONFLICT, "That was undone already."));
    }
    let again = || ApiError::new(StatusCode::CONFLICT, "It has been changed again since, so this can't be undone safely.");
    let mut device: Option<(i64, String)> = None;
    match kind.as_str() {
        "device_changed" => {
            let Some(did) = device_id else { return Err(ApiError::new(StatusCode::CONFLICT, "That computer is gone.")) };
            let from = detail["from"].as_object().ok_or_else(|| ApiError::new(StatusCode::CONFLICT, "That change didn't keep what it was."))?;
            let row: Option<(String, String, String, String, bool)> = db
                .query_row("SELECT name, grp, access, tags, watch FROM devices WHERE id = ?1", params![did], |r| {
                    Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
                })
                .optional()?;
            let Some(now_row) = row else { return Err(ApiError::new(StatusCode::CONFLICT, "That computer is gone.")) };
            let tags_now: Vec<String> = now_row.3.split(',').filter(|t| !t.is_empty()).map(str::to_owned).collect();
            // Each changed field must still be what the change made it.
            for key in from.keys() {
                let same = match key.as_str() {
                    "name" => detail["name"].as_str() == Some(now_row.0.as_str()),
                    "group" => detail["group"].as_str() == Some(now_row.1.as_str()),
                    "access" => detail["access"].as_str() == Some(now_row.2.as_str()),
                    "tags" => detail["tags"] == json!(tags_now),
                    "watch" => detail["watch"].as_bool() == Some(now_row.4),
                    _ => false,
                };
                if !same {
                    return Err(again());
                }
            }
            for (key, old) in from {
                match key.as_str() {
                    "name" => db.execute("UPDATE devices SET name = ?1 WHERE id = ?2", params![old.as_str().unwrap_or(""), did])?,
                    "group" => db.execute("UPDATE devices SET grp = ?1 WHERE id = ?2", params![old.as_str().unwrap_or(""), did])?,
                    "access" => db.execute("UPDATE devices SET access = ?1 WHERE id = ?2", params![old.as_str().unwrap_or("unattended"), did])?,
                    "tags" => {
                        let tags: Vec<String> = old.as_array().map(|a| a.iter().filter_map(|t| t.as_str().map(str::to_owned)).collect()).unwrap_or_default();
                        db.execute("UPDATE devices SET tags = ?1 WHERE id = ?2", params![tags.join(","), did])?
                    }
                    "watch" => db.execute("UPDATE devices SET watch = ?1 WHERE id = ?2", params![old.as_bool().unwrap_or(false), did])?,
                    _ => 0,
                };
            }
            device = Some((did, now_row.0));
        }
        "role_changed" => {
            let (Some(pid), Some(from), Some(to)) = (detail["person_id"].as_i64(), detail["from"].as_str(), detail["role"].as_str()) else {
                return Err(ApiError::new(StatusCode::CONFLICT, "That change didn't keep what it was."));
            };
            let current: Option<String> = db.query_row("SELECT role FROM users WHERE id = ?1", params![pid], |r| r.get(0)).optional()?;
            let Some(current) = current else { return Err(ApiError::new(StatusCode::CONFLICT, "That person is gone.")) };
            if current != to {
                return Err(again());
            }
            let admins: i64 = db.query_row("SELECT COUNT(*) FROM users WHERE role = 'admin'", [], |r| r.get(0))?;
            if current == "admin" && from != "admin" && admins <= 1 {
                return Err(ApiError::new(StatusCode::CONFLICT, "There has to be an admin. Make someone else one first."));
            }
            db.execute("UPDATE users SET role = ?1 WHERE id = ?2", params![from, pid])?;
        }
        "server_renamed" => {
            let from = detail["from"].as_str().unwrap_or("");
            let current = crate::settings::name(&db).unwrap_or_default();
            if detail["to"].as_str().unwrap_or("") != current {
                return Err(again());
            }
            if from.is_empty() {
                db.execute("DELETE FROM settings WHERE key = 'name'", [])?;
            } else {
                db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES ('name', ?1)", params![from])?;
            }
        }
        "password_policy" => {
            let from = detail["from"].as_str().unwrap_or("standard");
            let current = if crate::settings::strong_passwords(&db) { "strong" } else { "standard" };
            if detail["policy"].as_str() != Some(current) {
                return Err(again());
            }
            db.execute("INSERT OR REPLACE INTO settings (key, value) VALUES ('password_policy', ?1)", params![from])?;
        }
        _ => return Err(ApiError::new(StatusCode::CONFLICT, "That can't be undone.")),
    }
    let dev = device.as_ref().map(|(i, n)| (*i, n.as_str()));
    record(&db, Actor::User(&user), "change_undone", dev, json!({ "of": id, "kind": kind }), &ip);
    Ok(Json(json!({ "ok": true })))
}

#[cfg(test)]
mod client_address_tests {
    use super::client_address;
    use std::net::IpAddr;

    fn ip(s: &str) -> Option<IpAddr> {
        Some(s.parse().unwrap())
    }

    #[test]
    fn a_caller_cannot_choose_the_address_it_is_counted_under() {
        let auto = |peer: &str, said: Option<&str>| client_address(ip(peer), said, None);
        // Behind a proxy, which appends who it heard from: what the caller
        // put first is not believed, from the internet or from the LAN.
        assert_eq!(auto("127.0.0.1", Some("192.0.2.99, 203.0.113.7")).as_deref(), Some("203.0.113.7"));
        assert_eq!(auto("127.0.0.1", Some("8.8.8.8, 192.168.1.20")).as_deref(), Some("192.168.1.20"));
        // A second proxy on the same machine adds a loopback address.
        assert_eq!(auto("127.0.0.1", Some("192.0.2.99, 203.0.113.7, 127.0.0.1")).as_deref(), Some("203.0.113.7"));
        // An honest caller, one proxy.
        assert_eq!(auto("172.18.0.2", Some("203.0.113.7")).as_deref(), Some("203.0.113.7"));
        // Nothing left of an entry that isn't an address is read.
        assert_eq!(auto("127.0.0.1", Some("192.0.2.99, 203.0.113.7:5000, 127.0.0.1")).as_deref(), Some("127.0.0.1"));
        // From the internet directly: the header is ignored whole.
        assert_eq!(auto("198.51.100.4", Some("203.0.113.7")).as_deref(), Some("198.51.100.4"));
        // No header, or rubbish in it.
        assert_eq!(auto("127.0.0.1", None).as_deref(), Some("127.0.0.1"));
        assert_eq!(auto("127.0.0.1", Some("not an address")).as_deref(), Some("127.0.0.1"));
        // A count of proxies: that many from the end are theirs.
        assert_eq!(client_address(ip("10.0.0.5"), Some("192.0.2.99, 203.0.113.7, 10.0.0.9"), Some(2)).as_deref(), Some("203.0.113.7"));
        // Fewer entries than proxies: it didn't come through them.
        assert_eq!(client_address(ip("10.0.0.5"), Some("203.0.113.7"), Some(2)).as_deref(), Some("10.0.0.5"));
        // None trusted: no proxy in front, so the header means nothing.
        assert_eq!(client_address(ip("192.168.1.20"), Some("8.8.8.8"), Some(0)).as_deref(), Some("192.168.1.20"));
    }
}

#[cfg(test)]
mod export_tests {
    use super::*;

    fn who(id: i64, role: &str) -> User {
        User { id, name: format!("p{id}"), username: String::new(), role: role.into(), two_step: false }
    }

    async fn page(app: &Arc<App>, user: User, f: Filter) -> Result<Value, (axum::http::StatusCode, String)> {
        list(State(app.clone()), user, Query(f)).await.map(|j| j.0).map_err(|e| (e.0, e.1))
    }

    /// An export goes through everything a page at a time: a bigger page,
    /// a range and one computer's; a member gets their own computer's
    /// History and nothing more, as its page shows them.
    #[tokio::test]
    async fn an_export_sees_what_activity_shows_and_a_member_no_more() {
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-activity-export-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Alex', 'alex', 'x', 'admin', 0), (2, 'Sam', 'sam', 'x', 'member', 0);
                 INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES
                   (7, 'SAMS-PC', 2, '', 'unattended', 'f', 's', 0, 0), (8, 'ALEX-PC', 1, '', 'unattended', 'f2', 's2', 0, 0);",
            )
            .unwrap();
            // 1,200 entries: Sam's computer gets connects (kept in its History)
            // and wakes (not), Alex's the rest.
            for i in 0..1200i64 {
                let (kind, device, name) = match i % 3 {
                    0 => ("connect", 7, "SAMS-PC"),
                    1 => ("wake_sent", 7, "SAMS-PC"),
                    _ => ("connect", 8, "ALEX-PC"),
                };
                db.execute(
                    "INSERT INTO events (at, actor_id, actor_name, kind, device_id, device_name, detail, ip) VALUES (?1, 1, 'Alex', ?2, ?3, ?4, '{}', '203.0.113.9')",
                    params![1_000_000 + i, kind, device, name],
                )
                .unwrap();
            }
        }
        let admin = || who(1, "admin");
        let sam = || who(2, "member");

        // The default page is still 50; an export's can be up to 1,000.
        let p = page(&app, admin(), Filter::default()).await.unwrap();
        assert_eq!((p["events"].as_array().unwrap().len(), p["more"].as_bool()), (50, Some(true)));
        let p = page(&app, admin(), Filter { limit: Some(5000), ..Default::default() }).await.unwrap();
        assert_eq!((p["events"].as_array().unwrap().len(), p["more"].as_bool()), (1000, Some(true)));
        let last = p["events"][999]["id"].as_i64().unwrap();
        let p = page(&app, admin(), Filter { limit: Some(1000), before: Some(last), ..Default::default() }).await.unwrap();
        assert_eq!((p["events"].as_array().unwrap().len(), p["more"].as_bool()), (200, Some(false)));

        // A range: from this time on, newest first.
        let p = page(&app, admin(), Filter { since: Some(1_000_000 + 1190), limit: Some(1000), ..Default::default() }).await.unwrap();
        assert_eq!(p["events"].as_array().unwrap().len(), 10);
        assert_eq!(p["events"][0]["at"].as_i64(), Some(1_000_000 + 1199));

        // One computer's, said back so a page can tell this from an older server.
        let p = page(&app, admin(), Filter { device: Some(7), limit: Some(1000), ..Default::default() }).await.unwrap();
        assert_eq!((p["events"].as_array().unwrap().len(), p["device"].as_i64()), (800, Some(7)));
        assert!(p["events"].as_array().unwrap().iter().all(|e| e["device_id"] == 7 && e["ip"] == "203.0.113.9"));

        // A member: everything, someone else's computer, or with a person's
        // filter, is refused.
        assert_eq!(page(&app, sam(), Filter::default()).await.unwrap_err().0, axum::http::StatusCode::FORBIDDEN);
        assert_eq!(page(&app, sam(), Filter { device: Some(8), ..Default::default() }).await.unwrap_err().0, axum::http::StatusCode::FORBIDDEN);
        assert_eq!(page(&app, sam(), Filter { device: Some(99), ..Default::default() }).await.unwrap_err().0, axum::http::StatusCode::FORBIDDEN);
        assert_eq!(page(&app, sam(), Filter { device: Some(7), person: Some(1), ..Default::default() }).await.unwrap_err().0, axum::http::StatusCode::FORBIDDEN);
        // Their own: only what its History shows (the connects, not the
        // wakes), without addresses, and nothing to undo.
        let p = page(&app, sam(), Filter { device: Some(7), limit: Some(1000), ..Default::default() }).await.unwrap();
        let got = p["events"].as_array().unwrap();
        assert_eq!(got.len(), 400);
        assert!(got.iter().all(|e| e["kind"] == "connect" && e["device_id"] == 7 && e["ip"].is_null() && e["undoable"] == false));
        // Asking for kinds its History doesn't show gets none of them.
        let p = page(&app, sam(), Filter { device: Some(7), kinds: Some("wake_sent".into()), ..Default::default() }).await.unwrap();
        assert!(p["events"].as_array().unwrap().is_empty());
        let p = page(&app, sam(), Filter { device: Some(7), kinds: Some("wake_sent,connect".into()), limit: Some(1000), ..Default::default() }).await.unwrap();
        assert_eq!(p["events"].as_array().unwrap().len(), 400);
        // A search by address finds nothing for a member (they never see
        // addresses); an admin's finds them.
        let p = page(&app, sam(), Filter { device: Some(7), q: Some("203.0.113".into()), ..Default::default() }).await.unwrap();
        assert!(p["events"].as_array().unwrap().is_empty());
        let p = page(&app, admin(), Filter { device: Some(7), q: Some("203.0.113".into()), ..Default::default() }).await.unwrap();
        assert_eq!(p["events"].as_array().unwrap().len(), 50);
        let _ = std::fs::remove_dir_all(std::env::temp_dir().join(format!("periscope-activity-export-{}", std::process::id())));
    }
}
