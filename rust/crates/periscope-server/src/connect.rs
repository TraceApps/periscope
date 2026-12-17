//! Connecting to a computer from anywhere: the viewer (a browser, or the
//! app) sends its WebRTC offer here; the server hands it to the computer's
//! agent over the agent's own connection (agents.rs), with who's asking
//! and the relay to use, and hands the agent's answer back, with the relay
//! added as a last resort (relay.rs).
//!
//! The server vouches for whoever it sends: the agent lets them in as the
//! device's access says (right away, or asking at the computer).

use std::net::SocketAddr;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{Html, IntoResponse, Redirect, Response};
use rusqlite::{OptionalExtension, params};
use serde_json::json;
use tokio::sync::oneshot;

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::{ApiError, ApiResult, User};
use crate::devices::base_url;
use crate::relay;

/// The viewer the agent serves on its own network, served here too, told
/// to connect through the server.
const VIEWER: &str = include_str!("../../periscope-agent/src/viewer.html");

/// How long the agent has to answer.
const ANSWER_WITHIN: Duration = Duration::from_secs(20);

pub(crate) static SESSIONS: AtomicU64 = AtomicU64::new(1);

/// The device [id], if [user] may reach it (an admin, its owner, or
/// someone it's shared with): its name and access.
pub(crate) fn reachable(app: &App, user: &User, id: i64) -> ApiResult<(String, String, i64)> {
    // Its name, how it's reached, and what this person may do on it: all of
    // it for an admin or its owner, what it was shared with them for
    // otherwise (devices.rs). Blocking its keyboard and mouse (8) and
    // Privacy Mode (16) only for an admin or its owner, never on a computer
    // someone is being helped on (temporary), and not once an admin has
    // turned that off (32 says Privacy Mode is, so the viewer is told why).
    // An admin or its owner manages who's on it too (64, Together): takes
    // control without asking and removes anyone. And may forward ports
    // through it (128, Port Forwarding), never on a computer someone is
    // being helped on; whether its agent carries them is its own setting.
    reach(&app.db.lock().unwrap(), user.admin(), user.id, id)?.ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))
}

/// As [reachable], from the database: None when the person can't reach it.
fn reach(db: &rusqlite::Connection, admin: bool, user: i64, id: i64) -> rusqlite::Result<Option<(String, String, i64)>> {
    let block = crate::settings::block_input(db);
    let privacy = crate::settings::privacy_mode(db);
    db.query_row(
        &format!(
            "SELECT name, access,
                CASE WHEN ?1 OR d.owner_id = ?2 THEN 7 + 64 + (CASE WHEN ?4 AND d.temporary = 0 THEN 8 ELSE 0 END)
                         + (CASE WHEN d.temporary = 0 THEN (CASE WHEN ?5 THEN 16 ELSE 32 END) ELSE 0 END)
                         + (CASE WHEN d.temporary = 0 THEN 128 ELSE 0 END)
                     ELSE COALESCE((SELECT s.rights & 7 FROM device_shares s WHERE s.device_id = d.id AND s.user_id = ?2), 7) END
             FROM devices d WHERE id = ?3 AND {}",
            crate::devices::REACHABLE
        ),
        params![admin, user, id, block, privacy],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
    )
    .optional()
}

/// The host part of a URL: "https://remote.example.com:8443/x" is
/// "remote.example.com", "http://[::1]:8080" is "::1".
fn host_of(url: &str) -> &str {
    let rest = url.split_once("://").map_or(url, |(_, r)| r);
    let authority = rest.split('/').next().unwrap_or(rest);
    if let Some(v6) = authority.strip_prefix('[') {
        return v6.split(']').next().unwrap_or(v6);
    }
    match authority.rsplit_once(':') {
        Some((host, port)) if port.chars().all(|c| c.is_ascii_digit()) => host,
        _ => authority,
    }
}

/// Where viewers reach the relay, best first: PERISCOPE_RELAY_ADDRESS
/// ("relay.example.com" or with its port, when it's forwarded to another);
/// else the public address the server is known by, unless the relay is off
/// for the outside (a Cloudflare Tunnel carries no UDP); then the address
/// this viewer reached the server at, and every network the server is on
/// itself (its home network, a Tailscale one), which need no forwarding.
/// Each is a way in; the two ends use whichever answers.
async fn relay_addrs(app: &App, headers: &HeaderMap) -> Vec<SocketAddr> {
    let Some(relay) = app.relay.as_ref() else { return Vec::new() };
    let mut out: Vec<SocketAddr> = Vec::new();
    if !relay_off(app) {
        let (host, port) = match &app.relay_address {
            Some(a) => match a.rsplit_once(':') {
                Some((h, p)) if !h.contains(':') && p.parse::<u16>().is_ok() => (h.to_owned(), p.parse().unwrap()),
                _ => (a.trim_matches(['[', ']']).to_owned(), relay.port),
            },
            None => (host_of(&base_url(app, headers)).to_owned(), relay.port),
        };
        if let Ok(found) = tokio::net::lookup_host((host.as_str(), port)).await {
            let found: Vec<SocketAddr> = found.collect();
            if let Some(a) = found.iter().find(|a| a.is_ipv4()).or(found.first()) {
                out.push(*a);
            }
        }
    }
    // The address this request came to (not the public URL's): at home, the
    // server's own.
    let asked = headers.get("host").and_then(|h| h.to_str().ok()).map(|h| host_of(&format!("http://{h}")).trim_matches(['[', ']']).to_owned());
    if let Some(ip) = asked.and_then(|h| h.parse::<std::net::IpAddr>().ok())
        && !ip.is_loopback()
    {
        out.push(SocketAddr::new(ip, relay.port));
    }
    for ip in own_addresses() {
        out.push(SocketAddr::new(std::net::IpAddr::V4(ip), relay.port));
    }
    let mut seen = Vec::new();
    out.retain(|a| {
        let new = !seen.contains(a);
        seen.push(*a);
        new
    });
    out
}

/// The relay address the agent on a computer is told: the server's own
/// address on the computer's network when they share one (an agent at home
/// reaches the server there, never through an internet address it can't loop
/// back to), else the first way in.
fn agent_relay(addrs: &[SocketAddr], theirs: &[std::net::Ipv4Addr]) -> Option<SocketAddr> {
    let v4 = |a: &SocketAddr| match a.ip() {
        std::net::IpAddr::V4(ip) => Some(ip),
        _ => None,
    };
    addrs
        .iter()
        .find(|a| v4(a).is_some_and(|me| theirs.iter().any(|t| t.octets()[..3] == me.octets()[..3])))
        .or_else(|| addrs.iter().find(|a| v4(a).is_some_and(|me| me.is_private())))
        .or(addrs.first())
        .copied()
}

/// The server's own IPv4 addresses on real networks: not loopback, link
/// local, or the bridges Docker and virtual machines make on its machine (a
/// Tailscale address is kept: viewers on the tailnet reach the relay there).
pub(crate) fn own_addresses() -> Vec<std::net::Ipv4Addr> {
    let mut out = Vec::new();
    #[cfg(unix)]
    // SAFETY: getifaddrs hands back a list, read while it's alive and freed
    // with freeifaddrs.
    unsafe {
        let mut list: *mut libc::ifaddrs = std::ptr::null_mut();
        if libc::getifaddrs(&mut list) != 0 {
            return out;
        }
        let mut at = list;
        while !at.is_null() {
            let a = &*at;
            at = a.ifa_next;
            if a.ifa_addr.is_null() || i32::from((*a.ifa_addr).sa_family) != libc::AF_INET {
                continue;
            }
            let name = std::ffi::CStr::from_ptr(a.ifa_name).to_string_lossy();
            if ["lo", "docker", "br-", "veth", "virbr", "vnet", "cni", "podman"].iter().any(|p| name.starts_with(p)) {
                continue;
            }
            let sin = &*(a.ifa_addr as *const libc::sockaddr_in);
            let ip = std::net::Ipv4Addr::from(u32::from_be(sin.sin_addr.s_addr));
            if !ip.is_loopback() && !ip.is_link_local() && !out.contains(&ip) {
                out.push(ip);
            }
        }
        libc::freeifaddrs(list);
    }
    out
}

/// Whether the relay is off for the outside (PERISCOPE_RELAY_ADDRESS "off",
/// or "false", "no", "none", "0", "disabled"): no internet address is offered
/// for it, but the server's own networks still are.
pub fn relay_off(app: &App) -> bool {
    app.relay_address.as_deref().is_some_and(|a| ["off", "false", "no", "none", "0", "disabled"].iter().any(|o| a.trim().eq_ignore_ascii_case(o)))
}

/// A viewer's offer, for device [id]; the agent's answer back.
pub async fn connect(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    Query(invited): Query<crate::helper_invite::Invited>,
    headers: HeaderMap,
    ip: ClientIp,
    offer: String,
) -> ApiResult<Response> {
    // Theirs to reach, or a help session they were invited to.
    let (name, ask, rights, join, invite) = crate::helper_invite::reach(&app, &user, id, &invited)?;
    // Who's connecting, as the computer will show it: "Jay (Chrome on Linux)".
    let by = viewer_label(&headers, &user.name);
    invite_claimed(&app, &user, id, &name, invite, &by, &ip)?;
    // Recorded (Record Sessions), or meant to be and its agent can't: said
    // to the viewer, the second only to whoever manages the computer (64).
    let recorded = crate::recordings::verdict(&app, id);
    let sdp = open_session(&app, &headers, &ip, id, &name, Actor::User(&user), by.clone(), ask, join, rights, offer, || {}).await?;
    let mut response = sdp_response(sdp);
    if recorded == Some("older") {
        crate::recordings::missed(&app, id, &name, &by, &ip);
    }
    if let Some(r) = recorded.filter(|r| *r == "on" || rights & 64 != 0) {
        response.headers_mut().insert("x-periscope-recording", header::HeaderValue::from_static(r));
    }
    Ok(response)
}

/// An invite to a help session, claimed as the offer goes to the computer
/// (in one step: two opening it at once can't both get in): it works no
/// more for anyone else, and Activity says who came through it. Refused
/// once another has it.
pub(crate) fn invite_claimed(app: &App, user: &User, id: i64, name: &str, invite: Option<String>, by: &str, ip: &ClientIp) -> ApiResult<()> {
    let Some(code) = invite else { return Ok(()) };
    let db = app.db.lock().unwrap();
    match crate::helper_invite::claim(&db, id, &code, user.id) {
        Some(true) => {
            activity::record(&db, Actor::User(user), "helper_invite_used", Some((id, name)), json!({ "viewer": by }), ip);
            Ok(())
        }
        Some(false) => Ok(()),
        None => Err(ApiError::new(StatusCode::GONE, crate::helper_invite::GONE)),
    }
}

/// An agent's answer, as the viewer takes it.
pub(crate) fn sdp_response(sdp: String) -> Response {
    ([(header::CONTENT_TYPE, "application/sdp")], sdp).into_response()
}

/// "Jay (Chrome on Linux)": [who], and the browser or app the viewer said it is.
pub(crate) fn viewer_label(headers: &HeaderMap, who: &str) -> String {
    label_with(headers.get("x-periscope-viewer").and_then(|v| v.to_str().ok()), who)
}

/// The same with the browser or app named as [viewer] (a WebSocket's first
/// message says it, where a header can't).
pub(crate) fn label_with(viewer: Option<&str>, who: &str) -> String {
    match viewer
        .map(|v| v.trim().chars().filter(|c| !c.is_control()).take(60).collect::<String>())
        .filter(|v| !v.is_empty())
    {
        Some(from) => format!("{who} ({from})"),
        None => who.to_owned(),
    }
}

/// Asks the agent of device [id] to take [offer] from [by], and brings its
/// answer back. [rights] is what the viewer may do there, [ask] whether
/// someone at the computer must allow it; [in_] runs once it answered.
#[allow(clippy::too_many_arguments)]
pub(crate) async fn open_session(
    app: &Arc<App>,
    headers: &HeaderMap,
    ip: &ClientIp,
    id: i64,
    name: &str,
    actor: Actor<'_>,
    by: String,
    ask: bool,
    join: bool,
    rights: i64,
    offer: String,
    in_: impl FnOnce(),
) -> ApiResult<String> {
    let (agent, browser) = app
        .agents
        .lock()
        .unwrap()
        .get(&id)
        .map(|a| (a.tx.clone(), a.browser))
        .ok_or_else(|| ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")))?;
    let viewer_ufrag = relay::ice_ufrag(&offer)
        .ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a WebRTC offer."))?;
    let addrs = relay_addrs(app, headers).await;
    let machine: String = app.db.lock().unwrap().query_row("SELECT machine FROM devices WHERE id = ?1", rusqlite::params![id], |r| r.get(0)).unwrap_or_default();
    let addr = agent_relay(&addrs, &crate::devices::lan_addresses(&machine));
    // A browser being helped can't say hello to the relay: it's offered
    // the relay as the viewer's too, and the relay learns it from its
    // checks, signed with the offer's ICE password.
    let viewer_pwd = relay::ice_pwd(&offer).filter(|_| browser);
    let token = addr.map(|_| match &viewer_pwd {
        Some(pwd) => app.relay.as_ref().unwrap().open_for_browser(&viewer_ufrag, pwd),
        None => app.relay.as_ref().unwrap().open(&viewer_ufrag),
    });
    let offer = if viewer_pwd.is_some() && token.is_some() { relay::offer_with_relays(&offer, &addrs, app.relay_only) } else { offer };

    let session = SESSIONS.fetch_add(1, Ordering::Relaxed);
    let (tx, rx) = oneshot::channel();
    app.waiting.lock().unwrap().insert(session, (id, tx));
    let message = json!({
        "type": "connect",
        "id": session,
        "offer": offer,
        "by": by,
        "ask": ask,
        // In beside whoever's on, watching, without being asked to choose
        // (a helper invited to a help session, or one who said Join).
        "join": join,
        // What they may do there; the agent holds to it.
        "rights": rights,
        "relay": addr.map(|a| a.to_string()),
        "token": token,
        // Relay-only testing keeps the agent from going direct.
        "stun": if app.relay_only { Vec::new() } else { app.stun.clone() },
    });
    let _ = agent.send(message.to_string());
    let answer = tokio::time::timeout(ANSWER_WITHIN, rx).await;
    app.waiting.lock().unwrap().remove(&session);
    let note = |kind: &str, detail: serde_json::Value| {
        activity::record(&app.db.lock().unwrap(), actor, kind, Some((id, name)), detail, ip);
    };
    let failed = |status, message: String| {
        if let (Some(r), Some(t)) = (&app.relay, &token) {
            r.close(t);
        }
        note("connect_failed", json!({ "from": by, "reason": message }));
        Err(ApiError::new(status, message))
    };
    let sdp = match answer {
        Ok(Ok(Ok(sdp))) => sdp,
        Ok(Ok(Err(refused))) => return failed(StatusCode::BAD_GATEWAY, format!("{name} refused: {refused}")),
        Ok(Err(_)) => return failed(StatusCode::BAD_GATEWAY, format!("{name} went offline.")),
        Err(_) => return failed(StatusCode::GATEWAY_TIMEOUT, format!("{name} didn't answer.")),
    };
    in_();
    // Who this is, so the session can be ended if their access is taken away.
    crate::agents::note_arriving(app, id, &by);
    if let Actor::User(u) = actor {
        crate::agents::note_vouched(app, id, &by, u.id, &crate::signed_in::hash_of(headers));
    }
    crate::log_line!("{by} connecting to {name}{}", if addr.is_some() { "" } else { " (no relay)" });
    note("connect", json!({ "from": by, "relay": addr.is_some() }));
    let sdp = match (addr, &token) {
        (Some(addr), Some(token)) if !addrs.is_empty() => {
            if let Some(ufrag) = relay::ice_ufrag(&sdp) {
                app.relay.as_ref().unwrap().answered(token, &ufrag);
            }
            crate::log_line!("relay for {name}: agent told {addr}, viewer offered {}", addrs.iter().map(|a| a.to_string()).collect::<Vec<_>>().join(", "));
            // And over a WebSocket, at the address the viewer reached the
            // server at, for a viewer whose UDP doesn't get through.
            let base = crate::devices::base_url(app, headers);
            let tunnel = base.strip_prefix("https://").map(|h| format!("wss://{h}")).or_else(|| base.strip_prefix("http://").map(|h| format!("ws://{h}")));
            let sdp = relay::with_relays(&sdp, &addrs, app.relay_only);
            match tunnel {
                Some(t) => relay::with_tunnel(&sdp, &format!("{t}/api/relay")),
                None => sdp,
            }
        }
        _ => sdp,
    };
    Ok(sdp)
}

/// The viewer page for device [id], signed in; the sign-in page otherwise.
pub async fn page(State(app): State<Arc<App>>, user: Result<User, ApiError>, Path(id): Path<i64>, Query(invited): Query<crate::helper_invite::Invited>) -> Response {
    let Ok(user) = user else {
        // Signing in first, then back here (an invite keeps working
        // through it, by password or single sign-on).
        return Redirect::to(&sign_in_then(id, &invited)).into_response();
    };
    // A helper invited to a help session: the invite goes with the offer.
    match crate::helper_invite::reach(&app, &user, id, &invited) {
        Ok((name, _, _, _, Some(code))) => {
            viewer_page(&app, &format!("/api/devices/{id}/connect?invite={code}"), &name, String::new(), Some(id), serde_json::Value::Null)
        }
        Ok((name, ..)) => viewer_page(&app, &format!("/api/devices/{id}/connect"), &name, picture_for(&app, id), Some(id), serde_json::Value::Null),
        Err(ApiError(StatusCode::GONE, why)) if invited.invite.is_some() => invite_gone(&app, &why),
        Err(_) => Redirect::to("/devices").into_response(),
    }
}

/// The start page's sign-in, coming back to device [id]'s page (with its
/// invite) once signed in.
fn sign_in_then(id: i64, invited: &crate::helper_invite::Invited) -> String {
    let back = match invited.invite.as_deref().map(str::trim).filter(|c| !c.is_empty()) {
        Some(code) => format!("/connect/{id}?invite={}", crate::oidc::encode(code)),
        None => format!("/connect/{id}"),
    };
    format!("/?next={}", crate::oidc::encode(&back))
}

/// An invite that's been used or has run out: said on the viewer's own
/// page (its look, light or dark), as a share link that no longer works
/// is, in the app's words (helperInviteBadTitle).
fn invite_gone(app: &App, why: &str) -> Response {
    let mut gone = viewer_page(app, "", "Periscope", String::new(), None, json!({ "gone": why, "title": crate::helper_invite::BAD_TITLE, "signedIn": true }));
    *gone.status_mut() = StatusCode::GONE;
    gone
}

/// Where the computer's picture goes, when the server keeps them.
fn picture_for(app: &App, id: i64) -> String {
    if crate::pictures::enabled(&app.db.lock().unwrap()) { format!("/api/devices/{id}/picture") } else { String::new() }
}

/// The bridge beside an offer's address (".../connect" to ".../bridge"),
/// keeping its query.
pub(crate) fn bridge_url(offer: &str) -> Option<String> {
    let (path, query) = offer.split_once('?').map_or((offer, None), |(p, q)| (p, Some(q)));
    let base = path.strip_suffix("/connect")?;
    Some(match query {
        Some(q) => format!("{base}/bridge?{q}"),
        None => format!("{base}/bridge"),
    })
}

/// The viewer page, told where to send its offer, the computer's name,
/// where its picture goes ("" for nowhere) and, signed in, the computer's id,
/// so the web console's Sessions can list the tab under Yours. [guest]: for a
/// share link, who shared it and until when ({ by, expires }), or why it no
/// longer works ({ gone }); null otherwise.
pub(crate) fn viewer_page(app: &App, offer: &str, name: &str, picture: String, device: Option<i64>, guest: serde_json::Value) -> Response {
    // Safe inside a <script>: JSON, with "</" kept from closing it.
    // The browser asks the same public address services, to go direct.
    let ice: Vec<String> = if app.relay_only { Vec::new() } else { app.stun.iter().map(|s| format!("stun:{s}")).collect() };
    let config = json!({
        "offer": offer,
        // The picture over HTTPS beside it, where the browser's own
        // connection can't get through (bridge.rs); only when there's a relay
        // for the server to reach the computer through.
        // (A share link's carries its visit's key: see share::VISITS.)
        "bridge": (app.relay.is_some() && !relay_off(app)).then(|| bridge_url(offer)).flatten(),
        "name": name,
        "picture": picture,
        "device": device,
        "guest": guest,
        "iceServers": if ice.is_empty() { json!([]) } else { json!([{ "urls": ice }]) },
    })
        .to_string()
        .replace("</", "<\\/");
    // The page's own scripts run, by a nonce; nothing else would. Its
    // typeface is inside it (data:), so it reads the same served by the
    // agent on its own.
    let nonce = crate::auth::token(16);
    let page = VIEWER
        .replacen("<head>", &format!("<head>\n<script>window.PERISCOPE = {config};</script>"), 1)
        .replace("<script>", &format!("<script nonce=\"{nonce}\">"));
    let policy = format!(
        "default-src 'self'; script-src 'nonce-{nonce}'; style-src 'self' 'unsafe-inline'; \
         img-src 'self' data: blob:; media-src 'self' blob: mediastream:; connect-src 'self'; \
         font-src 'self' data:; \
         object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
    );
    (
        [(header::CACHE_CONTROL, "no-store".to_owned()), (header::CONTENT_SECURITY_POLICY, policy)],
        Html(page),
    )
        .into_response()
}

#[cfg(test)]
mod tests {
    use super::host_of;

    /// Blocking a computer's keyboard and mouse (8) is for its owner and
    /// admins alone, never on a computer someone's being helped on, and not
    /// once an admin turns it off; a share never gives it.
    #[test]
    fn only_owners_and_admins_may_block_input() {
        use rusqlite::params;
        let dir = std::env::temp_dir().join(format!("periscope-block-rights-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        for (id, role) in [(1, "admin"), (2, "member"), (3, "member")] {
            db.execute(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (?1, ?2, ?2, 'x', ?3, 0)",
                params![id, format!("u{id}"), role],
            )
            .unwrap();
        }
        for (id, temporary) in [(7, 0), (8, 1)] {
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (?1, 'pc', 2, 'g', 'ask', ?1, 's', 0, 0, ?2)",
                params![id, temporary],
            )
            .unwrap();
        }
        db.execute("INSERT INTO device_shares (device_id, user_id, rights) VALUES (7, 3, 15)", []).unwrap();
        let rights = |admin, user, device| super::reach(&db, admin, user, device).unwrap().map(|r| r.2);
        // Its owner and an admin; someone it's shared with, whatever the share says.
        // Privacy Mode (16) goes with them, managing who's on it (64), and
        // Port Forwarding (128).
        assert_eq!(rights(false, 2, 7), Some(223));
        assert_eq!(rights(true, 1, 7), Some(223));
        assert_eq!(rights(false, 3, 7).map(|r| r & (8 | 16 | 32 | 64 | 128)), Some(0));
        // A computer someone is being helped on: no Port Forwarding either.
        assert_eq!(rights(false, 2, 8), Some(71));
        assert_eq!(rights(true, 1, 8).map(|r| r & 128), Some(0));
        // Turned off by an admin.
        db.execute("INSERT INTO settings (key, value) VALUES ('block_input', 'off')", []).unwrap();
        assert_eq!(rights(false, 2, 7), Some(215));
        // Privacy Mode turned off: 32 says so, to word why.
        db.execute("INSERT INTO settings (key, value) VALUES ('privacy_mode', 'off')", []).unwrap();
        assert_eq!(rights(false, 2, 7), Some(231));
        assert_eq!(rights(false, 2, 8), Some(71));
        assert_eq!(rights(false, 3, 7).map(|r| r & (8 | 16 | 32 | 64 | 128)), Some(0));
        // Someone it isn't shared with: nothing at all.
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (4, 'u4', 'u4', 'x', 'member', 0)", []).unwrap();
        assert_eq!(rights(false, 4, 7), None);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Two helpers open one invite at once: the first offer claims it
    /// (Activity says so once), the second is refused, and the first may
    /// connect again. Signed in, an invite that's gone says so on the
    /// viewer's own page, in the app's words.
    #[tokio::test]
    async fn an_invite_lets_one_helper_in_however_many_try() {
        use crate::activity::ClientIp;
        use crate::auth::{ApiError, User};
        use axum::http::StatusCode;
        let app = crate::test_app(&std::env::temp_dir().join(format!("periscope-invite-twice-{}", std::process::id())));
        {
            let db = app.db.lock().unwrap();
            db.execute_batch(
                "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'member', 0), (2, 'Kim', 'kim', 'x', 'member', 0), (3, 'Pat', 'pat', 'x', 'member', 0);
                 INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (7, 'Help', 1, 'g', 'ask', 'f7', 's', 0, 0, 1);",
            )
            .unwrap();
            db.execute(
                "INSERT INTO helper_invites (token, device_id, created_by, created, expires) VALUES ('code', 7, 1, ?1, ?2)",
                rusqlite::params![crate::auth::now(), crate::auth::now() + crate::helper_invite::LASTS],
            )
            .unwrap();
        }
        let who = |id: i64, name: &str| User { id, name: name.into(), username: name.to_lowercase(), role: "member".into(), two_step: false };
        let ip = ClientIp(Some("192.0.2.5".into()));
        let invited = crate::helper_invite::Invited { invite: Some("code".into()) };
        // Both had the page while it was unused.
        assert!(crate::helper_invite::reach(&app, &who(2, "Kim"), 7, &invited).is_ok());
        assert!(crate::helper_invite::reach(&app, &who(3, "Pat"), 7, &invited).is_ok());
        let kim = super::invite_claimed(&app, &who(2, "Kim"), 7, "Help", Some("code".into()), "Kim (Chrome on Linux)", &ip);
        let pat = super::invite_claimed(&app, &who(3, "Pat"), 7, "Help", Some("code".into()), "Pat (Firefox on Windows)", &ip);
        assert!(kim.is_ok());
        assert!(matches!(pat, Err(ApiError(StatusCode::GONE, ref why)) if why == crate::helper_invite::GONE));
        assert!(super::invite_claimed(&app, &who(2, "Kim"), 7, "Help", Some("code".into()), "Kim (Chrome on Linux)", &ip).is_ok());
        let used: i64 = app.db.lock().unwrap().query_row("SELECT COUNT(*) FROM events WHERE kind = 'helper_invite_used'", [], |r| r.get(0)).unwrap();
        assert_eq!(used, 1);
        // Pat's page now: the invite's gone, said on the viewer's page.
        let gone = match crate::helper_invite::reach(&app, &who(3, "Pat"), 7, &invited) {
            Err(ApiError(StatusCode::GONE, why)) => super::invite_gone(&app, &why),
            _ => panic!("still works for Pat"),
        };
        assert_eq!(gone.status(), StatusCode::GONE);
        let page = String::from_utf8(axum::body::to_bytes(gone.into_body(), 1 << 24).await.unwrap().to_vec()).unwrap();
        assert!(page.contains(r#""title":"This Invite Doesn't Work""#));
        assert!(page.contains(crate::helper_invite::GONE));
        assert!(page.contains("CONFIG.guest.title"));
        let _ = std::fs::remove_dir_all(&app.data_dir);
    }

    #[test]
    fn signed_out_an_invite_comes_back_through_sign_in() {
        use crate::helper_invite::Invited;
        assert_eq!(super::sign_in_then(7, &Invited { invite: Some("ab12".into()) }), "/?next=%2Fconnect%2F7%3Finvite%3Dab12");
        assert_eq!(super::sign_in_then(7, &Invited { invite: None }), "/?next=%2Fconnect%2F7");
        // Whatever's in the link stays inside the path it comes back to.
        assert_eq!(super::sign_in_then(7, &Invited { invite: Some("x&next=//evil.example".into()) }), "/?next=%2Fconnect%2F7%3Finvite%3Dx%2526next%253D%252F%252Fevil.example");
        // And the way back is a page here.
        assert_eq!(crate::auth::local_path("/connect/7?invite=ab12").as_deref(), Some("/connect/7?invite=ab12"));
    }

    #[test]
    fn hosts() {
        assert_eq!(host_of("https://remote.example.com"), "remote.example.com");
        assert_eq!(host_of("http://192.168.40.10:8090"), "192.168.40.10");
        assert_eq!(host_of("http://[::1]:8080/x"), "::1");
    }
}

#[cfg(test)]
mod relay_choice_tests {
    use super::*;

    fn a(s: &str) -> SocketAddr {
        s.parse().unwrap()
    }

    /// At home the agent is told the server's address on its own network,
    /// not the one on the internet it can't loop back to.
    #[test]
    fn the_agent_gets_the_server_on_its_own_network() {
        let addrs = [a("203.0.113.9:28740"), a("192.168.41.40:28740"), a("100.90.1.2:28740")];
        assert_eq!(agent_relay(&addrs, &["192.168.41.60".parse().unwrap()]), Some(a("192.168.41.40:28740")));
        // Away: the first way in.
        assert_eq!(agent_relay(&addrs, &["192.168.7.20".parse().unwrap()]), Some(a("192.168.41.40:28740")));
        assert_eq!(agent_relay(&[a("203.0.113.9:28740")], &[]), Some(a("203.0.113.9:28740")));
        assert_eq!(agent_relay(&[], &[]), None);
    }

    #[test]
    fn every_way_in_is_a_candidate_the_first_preferred() {
        let sdp = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=candidate:1 1 udp 2130706431 10.0.0.2 5000 typ host\r\na=end-of-candidates\r\n";
        let out = relay::with_relays(sdp, &[a("192.168.41.40:28740"), a("100.90.1.2:28740")], false);
        assert!(out.contains("a=candidate:psrelay 1 udp 2 192.168.41.40 28740 typ host"));
        assert!(out.contains("a=candidate:psrelay1 1 udp 1 100.90.1.2 28740 typ host"));
        assert!(out.contains("10.0.0.2 5000"));
    }

    #[test]
    fn the_servers_own_addresses_leave_out_loopback_and_bridges() {
        for ip in own_addresses() {
            assert!(!ip.is_loopback() && !ip.is_link_local());
        }
    }
}
