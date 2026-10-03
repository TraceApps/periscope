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

use axum::extract::{Path, State};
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
    // otherwise (devices.rs).
    app.db
        .lock()
        .unwrap()
        .query_row(
            &format!(
                "SELECT name, access,
                    CASE WHEN ?1 OR d.owner_id = ?2 THEN 7
                         ELSE COALESCE((SELECT s.rights FROM device_shares s WHERE s.device_id = d.id AND s.user_id = ?2), 7) END
                 FROM devices d WHERE id = ?3 AND {}",
                crate::devices::REACHABLE
            ),
            params![user.admin(), user.id, id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "That computer isn't there."))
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

/// Where viewers and agents reach the relay: PERISCOPE_RELAY_ADDRESS
/// ("relay.example.com" or with its port, when it's forwarded to another),
/// or else the address people reach the server by, on the relay's port.
async fn relay_addr(app: &App, headers: &HeaderMap) -> Option<SocketAddr> {
    let relay = app.relay.as_ref()?;
    // Off: no UDP forwarded yet (a Cloudflare Tunnel carries none).
    if relay_off(app) {
        return None;
    }
    let configured = app.relay_address.clone();
    let (host, port) = match &configured {
        Some(a) => match a.rsplit_once(':') {
            Some((h, p)) if !h.contains(':') && p.parse::<u16>().is_ok() => (h.to_owned(), p.parse().unwrap()),
            _ => (a.trim_matches(['[', ']']).to_owned(), relay.port),
        },
        None => (host_of(&base_url(app, headers)).to_owned(), relay.port),
    };
    let addrs: Vec<SocketAddr> = tokio::net::lookup_host((host.as_str(), port)).await.ok()?.collect();
    addrs.iter().find(|a| a.is_ipv4()).or(addrs.first()).copied()
}

/// Whether PERISCOPE_RELAY_ADDRESS says the relay is off.
pub fn relay_off(app: &App) -> bool {
    app.relay_address.as_deref().is_some_and(|a| a.eq_ignore_ascii_case("off"))
}

/// A viewer's offer, for device [id]; the agent's answer back.
pub async fn connect(
    State(app): State<Arc<App>>,
    user: User,
    Path(id): Path<i64>,
    headers: HeaderMap,
    ip: ClientIp,
    offer: String,
) -> ApiResult<Response> {
    let (name, access, rights) = reachable(&app, &user, id)?;
    // Who's connecting, as the computer will show it: "Jay (Chrome on Linux)".
    let by = viewer_label(&headers, &user.name);
    open_session(&app, &headers, &ip, id, &name, Actor::User(&user), by, access == "ask", rights, offer, || {}).await
}

/// "Jay (Chrome on Linux)": [who], and the browser or app the viewer said it is.
pub(crate) fn viewer_label(headers: &HeaderMap, who: &str) -> String {
    match headers
        .get("x-periscope-viewer")
        .and_then(|v| v.to_str().ok())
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
    rights: i64,
    offer: String,
    in_: impl FnOnce(),
) -> ApiResult<Response> {
    let agent = app
        .agents
        .lock()
        .unwrap()
        .get(&id)
        .map(|a| a.tx.clone())
        .ok_or_else(|| ApiError::new(StatusCode::CONFLICT, format!("{name} is offline.")))?;
    let viewer_ufrag = relay::ice_ufrag(&offer)
        .ok_or_else(|| ApiError::new(StatusCode::BAD_REQUEST, "That isn't a WebRTC offer."))?;
    let addr = relay_addr(app, headers).await;
    let token = addr.map(|_| app.relay.as_ref().unwrap().open(&viewer_ufrag));

    let session = SESSIONS.fetch_add(1, Ordering::Relaxed);
    let (tx, rx) = oneshot::channel();
    app.waiting.lock().unwrap().insert(session, tx);
    let message = json!({
        "type": "connect",
        "id": session,
        "offer": offer,
        "by": by,
        "ask": ask,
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
    crate::log_line!("{by} connecting to {name}{}", if addr.is_some() { "" } else { " (no relay)" });
    note("connect", json!({ "from": by, "relay": addr.is_some() }));
    let sdp = match (addr, &token) {
        (Some(addr), Some(token)) => {
            if let Some(ufrag) = relay::ice_ufrag(&sdp) {
                app.relay.as_ref().unwrap().answered(token, &ufrag);
            }
            relay::with_relay(&sdp, addr, app.relay_only)
        }
        _ => sdp,
    };
    Ok(([(header::CONTENT_TYPE, "application/sdp")], sdp).into_response())
}

/// The viewer page for device [id], signed in; the sign-in page otherwise.
pub async fn page(State(app): State<Arc<App>>, user: Result<User, ApiError>, Path(id): Path<i64>) -> Response {
    let Ok(user) = user else {
        return Redirect::to("/").into_response();
    };
    let Ok((name, _, _)) = reachable(&app, &user, id) else {
        return Redirect::to("/devices").into_response();
    };
    viewer_page(&app, &format!("/api/devices/{id}/connect"), &name, picture_for(&app, id))
}

/// Where the computer's picture goes, when the server keeps them.
fn picture_for(app: &App, id: i64) -> String {
    if crate::pictures::enabled(&app.db.lock().unwrap()) { format!("/api/devices/{id}/picture") } else { String::new() }
}

/// The viewer page, told where to send its offer, the computer's name and
/// where its picture goes ("" for nowhere).
pub(crate) fn viewer_page(app: &App, offer: &str, name: &str, picture: String) -> Response {
    // Safe inside a <script>: JSON, with "</" kept from closing it.
    // The browser asks the same public address services, to go direct.
    let ice: Vec<String> = if app.relay_only { Vec::new() } else { app.stun.iter().map(|s| format!("stun:{s}")).collect() };
    let config = json!({
        "offer": offer,
        "name": name,
        "picture": picture,
        "iceServers": if ice.is_empty() { json!([]) } else { json!([{ "urls": ice }]) },
    })
        .to_string()
        .replace("</", "<\\/");
    // The page's own scripts run, by a nonce; nothing else would.
    let nonce = crate::auth::token(16);
    let page = VIEWER
        .replacen("<head>", &format!("<head>\n<script>window.PERISCOPE = {config};</script>"), 1)
        .replace("<script>", &format!("<script nonce=\"{nonce}\">"));
    let policy = format!(
        "default-src 'self'; script-src 'nonce-{nonce}'; style-src 'self' 'unsafe-inline'; \
         img-src 'self' data: blob:; media-src 'self' blob: mediastream:; connect-src 'self'; \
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

    #[test]
    fn hosts() {
        assert_eq!(host_of("https://remote.example.com"), "remote.example.com");
        assert_eq!(host_of("http://198.51.100.159:8090"), "198.51.100.159");
        assert_eq!(host_of("http://[::1]:8080/x"), "::1");
    }
}
