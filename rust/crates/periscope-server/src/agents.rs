//! Agents connected to the server: each enrolled computer keeps a
//! WebSocket open to it (`/api/agent`), signed in with the secret it got
//! when it joined. Through it the agent says what it is and who's watching
//! it, and the server hands it connections (later).
//!
//! Messages are JSON, one per WebSocket message:
//! * agent → server: `{"type":"hello","about":{…},"agent":{…},
//!   "machine":{…}}` once, then `{"type":"status","viewer":"Pixel 11 Pro
//!   Fold","people":[{"name":"Pixel 11 Pro Fold","control":true},…]}` (or
//!   `null` and `[]`) as it changes (Together: "viewer" is whoever's in
//!   control, or the first on; agents before it send "viewer" alone),
//!   `{"type":"together","e":"given","who":"Sam","by":"Jay"}` as control
//!   is asked for, given, taken or let go, or someone's removed (Activity), `{"type":"machine",…}` every so
//!   often (its hardware, disks and addresses, for its page), and
//!   `{"type":"diagnostics","minutes":N,"keep":false}` when detailed
//!   logging goes on or off (`keep`: kept on until turned off);
//! * server → agent, for its page: `{"type":"diagnostics","minutes":N,
//!   "keep":false}` (0: off), also as soon as it says hello, and `{"type":"logs","id":N}`, which it answers with
//!   `{"type":"logs","id":N,"text":"…"}`;
//! * server → agent: `{"type":"connect","id":N,"offer":"…","by":"Jay",
//!   "ask":false,"relay":"203.0.113.1:28740","token":"…"}`, someone
//!   connecting (connect.rs), which the agent answers with
//!   `{"type":"answer","id":N,"sdp":"…"}` or
//!   `{"type":"refused","id":N,"error":"…"}`;
//! * server → agent, from its page: `{"type":"controller_support",
//!   "by":"Jay"}`, install or update the driver game controllers need,
//!   which it follows with `{"type":"controller_support_status",
//!   "state":"downloading","detail":"…"}` as it goes (`approval`,
//!   `installing`, then `done` or `failed`) and, once done or failed, a
//!   fresh `{"type":"about","about":{…}}`;
//! * server → agent, from its page: `{"type":"connection_notices","on":true,
//!   "by":"Jay"}`, whether whoever's at the computer is told who connects
//!   and leaves, answered with a fresh `{"type":"about",…}`;
//! * server → agent, from its page: `{"type":"lock_on_disconnect","on":true,
//!   "by":"Jay"}`, the computer's default for Lock on Disconnect (see
//!   lock_leave.rs), answered with a fresh `{"type":"about",…}`; agent →
//!   server `{"type":"locked","by":"Jay","how":"left"}` once it locked;
//! * server → agent: `{"type":"notes","notes":[{"id":N,"from":"Jay",
//!   "text":"…","at":T}]}`, every note still to be read there (Leave a
//!   Note, notes.rs), on hello and whenever one's left or deleted; agent →
//!   server `{"type":"note_status","id":N,"state":"delivered"|"read"}`;
//! * server → agent, from its page: `{"type":"display_support","by":"Jay"}`,
//!   install or update the virtual display driver (Windows), followed in
//!   the same way by `{"type":"display_support_status",…}` and `about`;
//! * server → agent: `{"type":"recording","on":true}`, whether to record
//!   its sessions (Record Sessions, recordings.rs), on hello and whenever
//!   it changes; an agent that records says `"record":true` in its hello.

use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use futures_util::{SinkExt, StreamExt};
use rusqlite::{OptionalExtension, params};
use serde_json::Value;
use tokio::sync::mpsc;

use crate::App;
use crate::activity::{self, Actor, ClientIp};
use crate::auth::now;
use crate::devices::secret_hash;

/// A connected agent.
pub struct Live {
    /// Which connection this is: a computer that reconnects replaces its
    /// old one, and the old one's ending mustn't take the new one with it.
    pub connection: u64,
    /// Who's watching it, as it last said, and since when: whoever's in
    /// control, or the first on (Together).
    pub viewer: Option<String>,
    /// Everyone on it (Together), as the agent names them, in the order
    /// they came: whether they're in control, and since when. One entry
    /// for an agent from before Together, from [viewer].
    pub people: Vec<OnIt>,
    /// Its agent says who's on (Together): one person's session ends alone
    /// ("disconnect" with "who"); an agent from before ends everyone's.
    pub together: bool,
    /// The people this server lately let in here, by the name the agent
    /// knows each under ("Alex (Chrome on Linux)") and who that is: how a
    /// session is found again when its person's access is taken away (see
    /// [end_sessions_of]). The newest few.
    pub vouched: Vec<(String, i64)>,
    /// The sign-ins (stored hashes) the server let in here, by the name the
    /// agent knows each under: how a session is found when its sign-in is
    /// ended (see [end_sessions_signed_in_as]). The newest few.
    pub signed_in: Vec<(String, String)>,
    /// Who the one watching is, worked out from [vouched] when the agent
    /// said they were in (so later entries can't push it out).
    pub viewer_user: Option<i64>,
    /// Who the server just let in, by the name the agent will know them
    /// under, until the agent says who's watching: a link turned off or
    /// access taken away in that moment still finds its session.
    pub arriving: Option<(String, std::time::Instant)>,
    pub since: i64,
    /// Where an update it was told to make has got to, as it last said:
    /// `{state, percent?, detail?}` (state: sent, downloading, waiting,
    /// installing, failed). Gone when it reconnects (the new build is up).
    pub update: Option<serde_json::Value>,
    /// Whether it says how an update is going (builds before the progress
    /// reports don't, so all anyone can know is that it was told).
    pub reports_update: bool,
    /// Where installing controller support has got to, as it last said:
    /// `{state, detail?}` (state: sent, downloading, approval, installing,
    /// done, failed).
    pub controller_support: Option<serde_json::Value>,
    /// The same for the virtual display driver: `{state, detail?}` (sent,
    /// downloading, installing, done, failed).
    pub display_support: Option<serde_json::Value>,
    /// Messages for it.
    pub tx: mpsc::UnboundedSender<String>,
    /// How long its answers to the server's pings took, the last hour of
    /// them: (when, milliseconds, or None for one never answered).
    pub latency: std::collections::VecDeque<(i64, Option<f64>)>,
    /// Pings sent on demand (Ping on its page), and who waits for each one's
    /// answer, by its number.
    pub pings: mpsc::UnboundedSender<u64>,
    pub waiting: Arc<std::sync::Mutex<std::collections::HashMap<u64, tokio::sync::oneshot::Sender<()>>>>,
    /// It can ping another computer on its network for the server (Check
    /// From the Network); agents before that can't.
    pub probe: bool,
    /// It's a browser being helped (the help page sharing its screen),
    /// which can't say hello to the relay: its sessions' relay learns it
    /// from its own checks instead (relay.rs).
    pub browser: bool,
    /// Its agent records its sessions when the server says to
    /// (recordings.rs); agents before that don't.
    pub records: bool,
}

/// Someone on a computer (Together).
#[derive(Debug, Clone, PartialEq)]
pub struct OnIt {
    pub name: String,
    pub control: bool,
    pub since: i64,
}

impl Live {
    /// Everyone on it, as the agent names them: or, in the moment before it
    /// has said, whoever the server just let in too.
    pub fn everyone(&self) -> Vec<&str> {
        let mut all: Vec<&str> = self.people.iter().map(|p| p.name.as_str()).collect();
        if all.is_empty()
            && let Some(v) = self.viewer.as_deref()
        {
            all.push(v);
        }
        if let Some((label, at)) = &self.arriving
            && at.elapsed() < std::time::Duration::from_secs(30)
            && !all.contains(&label.as_str())
        {
            all.push(label);
        }
        all
    }

    /// Ends [who]'s session: theirs alone where the agent can, everyone's
    /// otherwise (an agent from before Together has one person on).
    pub fn end_for(&self, who: &str) {
        let message = if self.together { serde_json::json!({ "type": "disconnect", "who": who }) } else { serde_json::json!({ "type": "disconnect" }) };
        let _ = self.tx.send(message.to_string());
    }
}

/// Checks asked of agents (Check From the Network), waiting for their
/// answers, by number, with the agent asked: only it may answer.
type Probes = std::collections::HashMap<u64, (i64, tokio::sync::oneshot::Sender<Value>)>;
static PROBES: std::sync::LazyLock<std::sync::Mutex<Probes>> = std::sync::LazyLock::new(Default::default);

/// A check's place in [PROBES], let go however its request ends (a closed
/// tab drops it, an agent that never answers times it out).
struct ProbeWait(u64);

impl Drop for ProbeWait {
    fn drop(&mut self) {
        PROBES.lock().unwrap().remove(&self.0);
    }
}

/// Asks agent [agent] (behind [tx]) to ping [address] on its network, and
/// waits (up to 15 s) for its answer: `{replies}` or `{error}`.
pub async fn probe_through(agent: i64, tx: &mpsc::UnboundedSender<String>, address: std::net::Ipv4Addr) -> Option<Value> {
    let n = PING_NUMBER.fetch_add(1, Ordering::Relaxed);
    let (done, answer) = tokio::sync::oneshot::channel();
    PROBES.lock().unwrap().insert(n, (agent, done));
    let _wait = ProbeWait(n);
    let asked = serde_json::json!({ "type": "probe", "id": n, "address": address.to_string() }).to_string();
    if tx.send(asked).is_err() {
        return None;
    }
    tokio::time::timeout(Duration::from_secs(15), answer).await.ok().and_then(Result::ok)
}

/// An hour of the server's pings, one every PING_EVERY.
const LATENCY_KEPT: usize = 240;

/// [d] in milliseconds, to a tenth.
fn tenths(d: Duration) -> f64 {
    (d.as_secs_f64() * 10_000.0).round() / 10.0
}

/// Each ping's number, carried in it and back in its answer.
static PING_NUMBER: AtomicU64 = AtomicU64::new(1);

/// Adds a timed ping to [id]'s last hour, if [connection] is still its.
fn timed(app: &App, id: i64, connection: u64, ms: Option<f64>) {
    if let Some(live) = app.agents.lock().unwrap().get_mut(&id).filter(|l| l.connection == connection) {
        live.latency.push_back((now(), ms));
        while live.latency.len() > LATENCY_KEPT {
            live.latency.pop_front();
        }
    }
}

/// Pings [id] [count] times a moment apart, through its connection to the
/// server, and says how long each answer took (None: none came within two
/// seconds). None when it isn't connected.
pub async fn ping_now(app: &App, id: i64, count: usize) -> Option<Vec<Option<f64>>> {
    let mut out = Vec::with_capacity(count);
    for i in 0..count {
        if i > 0 {
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
        let (pings, waiting) = {
            let agents = app.agents.lock().unwrap();
            let live = agents.get(&id)?;
            (live.pings.clone(), live.waiting.clone())
        };
        let n = PING_NUMBER.fetch_add(1, Ordering::Relaxed);
        let (tx, rx) = tokio::sync::oneshot::channel();
        waiting.lock().unwrap().insert(n, tx);
        // Gone from the waiting list however this ends (answered, timed out,
        // or the request dropped).
        struct Waiting<'a>(&'a std::sync::Mutex<std::collections::HashMap<u64, tokio::sync::oneshot::Sender<()>>>, u64);
        impl Drop for Waiting<'_> {
            fn drop(&mut self) {
                self.0.lock().unwrap().remove(&self.1);
            }
        }
        let _waiting = Waiting(&waiting, n);
        let sent = tokio::time::Instant::now();
        if pings.send(n).is_err() {
            return None;
        }
        match tokio::time::timeout(Duration::from_secs(2), rx).await {
            Ok(Ok(())) => out.push(Some(tenths(sent.elapsed()))),
            _ => out.push(None),
        }
    }
    Some(out)
}

/// Notes that someone was just let in to computer [id] as [label] (a
/// person, or a link's guest), until the agent says who's watching.
pub fn note_arriving(app: &App, id: i64, label: &str) {
    if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
        live.arriving = Some((label.to_owned(), std::time::Instant::now()));
    }
}


/// Notes that person [user] was let in to computer [id] as [label], from
/// the sign-in [session] (its stored hash).
pub fn note_vouched(app: &App, id: i64, label: &str, user: i64, session: &str) {
    if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
        if !session.is_empty() {
            live.signed_in.retain(|(l, s)| !(l == label && s == session));
            live.signed_in.push((label.to_owned(), session.to_owned()));
            let extra = live.signed_in.len().saturating_sub(16);
            live.signed_in.drain(..extra);
        }
        live.vouched.retain(|(l, u)| !(l == label && *u == user));
        live.vouched.push((label.to_owned(), user));
        let extra = live.vouched.len().saturating_sub(16);
        live.vouched.drain(..extra);
        // Back in under the name they're already watching as.
        if live.viewer.as_deref() == Some(label) {
            live.viewer_user = Some(user);
        }
    }
}

/// Who was last let in as [label].
pub(crate) fn user_of(vouched: &[(String, i64)], label: &str) -> Option<i64> {
    vouched.iter().rev().find(|(l, _)| l == label).map(|(_, u)| *u)
}

/// Whether the one watching ([viewer], as the agent names them; [known] if
/// the server worked out who that is) is [user], called [name]. Where the
/// server doesn't know (it restarted while they were connected), the name
/// decides: the server lets people in as "Name" or "Name (their browser or
/// app)". Two people of one name are both taken for it, which errs on the
/// side of ending a session.
fn is_session_of(viewer: Option<&str>, known: Option<i64>, user: i64, name: &str) -> bool {
    let Some(viewer) = viewer else { return false };
    match known {
        Some(who) => who == user,
        None => !name.is_empty() && (viewer == name || viewer.strip_prefix(name).is_some_and(|rest| rest.starts_with(" ("))),
    }
}

/// Ends the sessions [user] (called [name]) has open now, on the computers
/// [which] picks: for when their access is taken away (unshared, lowered,
/// demoted, removed). A session keeps the rights it started with, so
/// without this it would run on until they chose to leave. Returns how many
/// were ended.
pub fn end_sessions_of(app: &App, user: i64, name: &str, which: impl Fn(i64) -> bool) -> usize {
    let agents = app.agents.lock().unwrap();
    let mut ended = 0;
    for (id, live) in agents.iter() {
        if !which(*id) {
            continue;
        }
        for who in live.everyone() {
            // The one whose user the server worked out when they came in,
            // or whoever was last let in under that name.
            let known = if live.viewer.as_deref() == Some(who) { live.viewer_user } else { None }.or_else(|| user_of(&live.vouched, who));
            if is_session_of(Some(who), known, user, name) {
                live.end_for(who);
                ended += 1;
            }
        }
    }
    ended
}

/// A computer online for a handler's test: what's sent to it comes out of
/// the receiver.
#[cfg(test)]
pub(crate) fn test_live() -> (Live, mpsc::UnboundedReceiver<String>) {
    let (tx, rx) = mpsc::unbounded_channel();
    let live = Live {
        connection: 0,
        viewer: None,
        people: Vec::new(),
        together: false,
        vouched: Vec::new(),
        signed_in: Vec::new(),
        viewer_user: None,
        arriving: None,
        update: None,
        reports_update: false,
        controller_support: None,
        display_support: None,
        since: 0,
        tx,
        latency: Default::default(),
        pings: mpsc::unbounded_channel().0,
        waiting: Default::default(),
        probe: false,
        browser: false,
        records: false,
    };
    (live, rx)
}

/// Ends the sessions on computers made from the sign-ins [hashes] (ended
/// just now: see [crate::signed_in::gone]). Two sign-ins the agent knows
/// under the same name are both taken for it, erring on the side of
/// ending. Returns how many were ended.
pub fn end_sessions_signed_in_as(app: &App, hashes: &[String]) -> usize {
    let agents = app.agents.lock().unwrap();
    let mut ended = 0;
    for live in agents.values() {
        for who in live.everyone() {
            if from_sign_in(Some(who), &live.signed_in, hashes) {
                live.end_for(who);
                ended += 1;
            }
        }
    }
    ended
}

/// Whether the one watching ([viewer], as the agent names them) came in
/// from one of the sign-ins [hashes].
fn from_sign_in(viewer: Option<&str>, signed_in: &[(String, String)], hashes: &[String]) -> bool {
    let Some(viewer) = viewer else { return false };
    signed_in.iter().any(|(label, s)| label == viewer && hashes.contains(s))
}

#[cfg(test)]
mod access_tests {
    use super::{from_sign_in, is_session_of, user_of};

    #[test]
    fn a_session_is_found_by_the_sign_in_it_came_from() {
        let signed_in = vec![("Alex (Chrome on Linux)".to_owned(), "h-a".to_owned()), ("Alex (Periscope on Android)".to_owned(), "h-b".to_owned())];
        let ended = |h: &str| vec![h.to_owned()];
        assert!(from_sign_in(Some("Alex (Periscope on Android)"), &signed_in, &ended("h-b")));
        assert!(!from_sign_in(Some("Alex (Chrome on Linux)"), &signed_in, &ended("h-b")), "another sign-in of theirs stays");
        assert!(!from_sign_in(Some("Guest (link 3fK2)"), &signed_in, &ended("h-a")));
        assert!(!from_sign_in(None, &signed_in, &ended("h-a")));
    }

    #[test]
    fn a_session_is_found_by_who_was_let_in_under_that_name() {
        let vouched = vec![("Alex (Chrome on Linux)".to_owned(), 2), ("Sam (Periscope on Android)".to_owned(), 3)];
        assert_eq!(user_of(&vouched, "Alex (Chrome on Linux)"), Some(2));
        assert_eq!(user_of(&vouched, "Guest (link 3fK2)"), None);
        // Known: theirs and nobody else's, whatever they're called now.
        assert!(is_session_of(Some("Alex (Chrome on Linux)"), Some(2), 2, "Renamed"));
        assert!(!is_session_of(Some("Alex (Chrome on Linux)"), Some(2), 3, "Alex"));
        // Not known (the server restarted under the session): by name.
        assert!(is_session_of(Some("Alex (Chrome on Linux)"), None, 2, "Alex"));
        assert!(is_session_of(Some("Alex"), None, 2, "Alex"));
        assert!(!is_session_of(Some("Alexander (Chrome on Linux)"), None, 2, "Alex"));
        assert!(!is_session_of(Some("Guest (link 3fK2)"), None, 2, "Alex"));
        assert!(!is_session_of(None, None, 2, "Alex"));
    }
}

impl Live {
    /// It was just told to update. An agent too old to report progress is
    /// marked, so its page can say so instead of sitting on "sent".
    pub fn sent_update(&mut self) {
        self.update = Some(if self.reports_update {
            serde_json::json!({ "state": "sent" })
        } else {
            serde_json::json!({ "state": "sent", "silent": true })
        });
    }
}

static CONNECTIONS: AtomicU64 = AtomicU64::new(1);

/// The connection (or log request) [session] waits on, taken for its answer
/// only if it was asked of [device]: another computer (anyone enrolled with
/// a help link, say) can't answer for it, and a wrong one leaves it waiting.
fn take_waiting(app: &App, session: Option<u64>, device: i64) -> Option<Answering> {
    take_from(&mut app.waiting.lock().unwrap(), session?, device)
}

type Answering = tokio::sync::oneshot::Sender<Result<String, String>>;

fn take_from(waiting: &mut std::collections::HashMap<u64, (i64, Answering)>, session: u64, device: i64) -> Option<Answering> {
    if waiting.get(&session)?.0 != device {
        return None;
    }
    waiting.remove(&session).map(|(_, tx)| tx)
}

/// The WebSocket subprotocol a browser device asks for (and is answered
/// with), beside its credentials as `auth.<id>.<secret>`: a browser can't
/// send an Authorization header with a WebSocket.
pub const BROWSER_PROTOCOL: &str = "periscope-agent";

/// An agent's `<id>.<secret>`: its `Authorization: Bearer`, or from a
/// browser, the `auth.` entry among its subprotocols.
/// A computer's number and secret, as its agent signs in with them.
pub(crate) fn credentials_of(headers: &HeaderMap) -> Option<(i64, String)> {
    let (id, secret) = credentials(headers)?;
    Some((id.parse().ok()?, secret))
}

fn credentials(headers: &HeaderMap) -> Option<(String, String)> {
    let bearer = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|a| a.strip_prefix("Bearer "));
    let offered = || {
        headers
            .get(header::SEC_WEBSOCKET_PROTOCOL)?
            .to_str()
            .ok()?
            .split(',')
            .find_map(|p| p.trim().strip_prefix("auth."))
    };
    let (id, secret) = bearer.or_else(offered)?.split_once('.')?;
    Some((id.to_owned(), secret.to_owned()))
}

/// The device an agent's credentials name, if the secret is its own.
fn device_for(app: &App, headers: &HeaderMap) -> Option<i64> {
    let (id, secret) = credentials(headers)?;
    let secret = secret.as_str();
    let id: i64 = id.parse().ok()?;
    let stored: String = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT secret FROM devices WHERE id = ?1", params![id], |r| r.get(0))
        .optional()
        .ok()??;
    // Compared as hashes: equal length, and nothing learned from timing
    // about the secret itself.
    (stored == secret_hash(secret)).then_some(id)
}

/// Whether the computer signing in with [headers] was removed with its
/// agent to be uninstalled.
fn to_uninstall(app: &App, headers: &HeaderMap) -> bool {
    let Some((id, secret)) = credentials(headers) else {
        return false;
    };
    app.db
        .lock()
        .unwrap()
        .query_row(
            "SELECT COUNT(*) FROM uninstalls WHERE device_id = ?1 AND secret = ?2",
            params![id, secret_hash(&secret)],
            |r| r.get::<_, i64>(0),
        )
        .is_ok_and(|n| n > 0)
}

pub async fn connect(
    State(app): State<Arc<App>>,
    headers: HeaderMap,
    ip: ClientIp,
    ws: Result<WebSocketUpgrade, axum::extract::ws::rejection::WebSocketUpgradeRejection>,
) -> Response {
    let Some(id) = device_for(&app, &headers) else {
        if to_uninstall(&app, &headers) {
            return (StatusCode::GONE, "This computer was removed here, and its agent is to uninstall.").into_response();
        }
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    // Asked without a WebSocket (a browser being helped whose socket
    // dropped, which can't see why): it's still enrolled, so it reconnects.
    // A removed one got 401 above: its help session is over.
    let Ok(ws) = ws else { return (StatusCode::OK, "Enrolled.").into_response() };
    // Where it connects from, for its page.
    let _ = app.db.lock().unwrap().execute("UPDATE devices SET address = ?1 WHERE id = ?2", params![ip.0, id]);
    // A browser's subprotocol answered (never its credentials), or it
    // gives up on the socket.
    ws.protocols([BROWSER_PROTOCOL]).on_upgrade(move |socket| session(app, id, socket))
}

/// Someone being helped may keep Periscope Agent so their helper can help
/// again (the help page offers it when the session ends): an install link
/// of the helper's, for this computer, asking every time before anyone
/// connects. Only a help device may, one link at a time, two in all.
pub async fn keep(State(app): State<Arc<App>>, headers: HeaderMap) -> Response {
    let Some(id) = device_for(&app, &headers) else {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    let made = keep_link(&app.db.lock().unwrap(), id);
    match made {
        Ok(token) => {
            let base = crate::devices::base_url(&app, &headers);
            axum::Json(serde_json::json!({ "token": token, "url": format!("{base}/join/{token}") })).into_response()
        }
        Err(e) => e.into_response(),
    }
}

/// The install link help device [id] may keep Periscope Agent with: its
/// unused one, else a new one (see [keep]).
fn keep_link(db: &rusqlite::Connection, id: i64) -> Result<String, (StatusCode, &'static str)> {
    let Ok(owner) = db.query_row("SELECT owner_id FROM devices WHERE id = ?1 AND temporary", params![id], |r| r.get::<_, i64>(0)) else {
        return Err((StatusCode::FORBIDDEN, "Only someone being helped can ask for that."));
    };
    // Only the help session's own device (joined with the helper's link),
    // never one a hand-off joined: one help link, two keep links at most.
    let handed: i64 = db
        .query_row("SELECT COUNT(*) FROM join_links WHERE device_id = ?1 AND from_device IS NOT NULL", params![id], |r| r.get(0))
        .unwrap_or(1);
    if handed > 0 {
        return Err((StatusCode::FORBIDDEN, "This one was handed over to already."));
    }
    let unused: Option<String> = db
        .query_row(
            "SELECT token FROM join_links WHERE from_device = ?1 AND NOT help AND device_id IS NULL AND expires > ?2",
            params![id, now()],
            |r| r.get(0),
        )
        .optional()
        .unwrap_or(None);
    if let Some(t) = unused {
        return Ok(t);
    }
    let made: i64 = db
        .query_row("SELECT COUNT(*) FROM join_links WHERE from_device = ?1 AND NOT help", params![id], |r| r.get(0))
        .unwrap_or(KEEPS);
    if made >= KEEPS {
        return Err((StatusCode::TOO_MANY_REQUESTS, "Too many tries. Ask your helper for an install link."));
    }
    let token = crate::devices::link_token();
    // Offered as the session ends: an hour is plenty, and an unused one
    // runs out soon.
    let expires = now() + crate::devices::HELP_HOURS * 3600;
    db.execute(
        "INSERT INTO join_links (token, owner_id, grp, access, expires, help, code, from_device) VALUES (?1, ?2, 'Home', 'ask', ?3, 0, NULL, ?4)",
        params![token, owner, expires, id],
    )
    .map_err(|_| (StatusCode::INTERNAL_SERVER_ERROR, "Couldn't make the link."))?;
    Ok(token)
}

/// How many keep links one help device may make in all.
const KEEPS: i64 = 2;

/// How many hand-off links one help device may make in all.
const HANDOFFS: i64 = 3;

/// The hand-off link for help device [id] (see [handoff]): its unused one if
/// it has one, else a new one, within the limits.
fn handoff_link(db: &rusqlite::Connection, id: i64) -> Result<String, (StatusCode, &'static str)> {
    let Ok(owner) = db.query_row("SELECT owner_id FROM devices WHERE id = ?1 AND temporary", params![id], |r| r.get::<_, i64>(0)) else {
        return Err((StatusCode::FORBIDDEN, "Only someone being helped can ask for that."));
    };
    // What a hand-off joined can't hand over again: no chain of them.
    let handed: i64 = db
        .query_row("SELECT COUNT(*) FROM join_links WHERE device_id = ?1 AND from_device IS NOT NULL AND help", params![id], |r| r.get(0))
        .unwrap_or(1);
    if handed > 0 {
        return Err((StatusCode::FORBIDDEN, "This one was handed over to already."));
    }
    // One at a time (asked twice, the same link), and a few in all.
    let unused: Option<String> = db
        .query_row(
            "SELECT token FROM join_links WHERE from_device = ?1 AND help AND device_id IS NULL AND expires > ?2",
            params![id, now()],
            |r| r.get(0),
        )
        .optional()
        .unwrap_or(None);
    let token = match unused {
        Some(t) => t,
        None => {
            let made: i64 = db
                .query_row("SELECT COUNT(*) FROM join_links WHERE from_device = ?1 AND help", params![id], |r| r.get(0))
                .unwrap_or(HANDOFFS);
            if made >= HANDOFFS {
                return Err((StatusCode::TOO_MANY_REQUESTS, "Too many tries. Ask your helper for a new link."));
            }
            let token = crate::devices::link_token();
            let expires = now() + crate::devices::HELP_HOURS * 3600;
            if db
                .execute(
                    "INSERT INTO join_links (token, owner_id, grp, access, expires, help, code, from_device) VALUES (?1, ?2, 'Help', 'ask', ?3, 1, NULL, ?4)",
                    params![token, owner, expires, id],
                )
                .is_err()
            {
                return Err((StatusCode::INTERNAL_SERVER_ERROR, "Couldn't make the link."));
            }
            token
        }
    };
    Ok(token)
}

/// Someone being helped asks to give their helper control (the help page's
/// Let Them Control This Computer, while they share their screen): a new
/// help link of the same helper's, for Periscope Help or the Linux command
/// to join with, so no new code is needed. Only a help device may, and only
/// a few at a time.
pub async fn handoff(State(app): State<Arc<App>>, headers: HeaderMap) -> Response {
    let Some(id) = device_for(&app, &headers) else {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    let made = handoff_link(&app.db.lock().unwrap(), id);
    let token = match made {
        Ok(t) => t,
        Err(e) => return e.into_response(),
    };
    let base = crate::devices::base_url(&app, &headers);
    axum::Json(serde_json::json!({
        "token": token,
        "exe": format!("/help/{token}/Periscope-Help.exe"),
        "command": format!("curl -fsSL {base}/help/{token}/run.sh | sh"),
    }))
    .into_response()
}

/// The computer's agent uninstalled at the computer: it leaves the list.
pub async fn leave(State(app): State<Arc<App>>, headers: HeaderMap, ip: crate::activity::ClientIp) -> Response {
    let Some(id) = device_for(&app, &headers) else {
        return (StatusCode::UNAUTHORIZED, "This computer isn't enrolled here.").into_response();
    };
    let was_help = {
        let db = app.db.lock().unwrap();
        let name: String = db
            .query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))
            .unwrap_or_default();
        // Someone being helped who ended it: the help session is over
        // now, as the sweep would say ten minutes later.
        let helped: Option<(i64, String, i64)> = db
            .query_row(
                "SELECT d.owner_id, u.name, d.created FROM devices d JOIN users u ON u.id = d.owner_id WHERE d.id = ?1 AND d.temporary",
                params![id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .ok();
        if helped.is_some() {
            crate::help_report::finish(&db, id, "person", None);
        }
        let _ = db.execute("UPDATE join_links SET expires = 0 WHERE device_id = ?1", params![id]);
        let _ = db.execute("DELETE FROM devices WHERE id = ?1", params![id]);
        match &helped {
            Some((owner, owner_name, created)) => crate::activity::record(
                &db,
                crate::activity::Actor::Named(*owner, owner_name),
                "help_ended",
                Some((id, &name)),
                serde_json::json!({ "seconds": now() - created }),
                &ip,
            ),
            None => crate::activity::record(
                &db,
                crate::activity::Actor::Nobody,
                "device_left",
                Some((id, &name)),
                serde_json::json!({}),
                &ip,
            ),
        }
        helped.is_some()
    };
    app.agents.lock().unwrap().remove(&id);
    crate::log_line!("{}", if was_help { format!("help session over: ended at #{id}") } else { format!("device #{id} uninstalled its agent and left") });
    (StatusCode::OK, "Gone.").into_response()
}

/// Sends [m], or says it couldn't within SILENT_FOR (the link's buffers
/// full: a computer gone quiet, behind a proxy that holds on).
async fn send(sink: &mut futures_util::stream::SplitSink<WebSocket, Message>, m: Message) -> bool {
    matches!(tokio::time::timeout(SILENT_FOR, sink.send(m)).await, Ok(Ok(())))
}

/// How often the server pings each agent, and how long one may say nothing
/// at all before it counts as offline: three of its pings unanswered.
const PING_EVERY: Duration = Duration::from_secs(15);
const SILENT_FOR: Duration = Duration::from_secs(45);

async fn session(app: Arc<App>, id: i64, socket: WebSocket) {
    let (mut sink, mut stream) = socket.split();
    let (tx, mut rx) = mpsc::unbounded_channel::<String>();
    let (pings, mut asked) = mpsc::unbounded_channel::<u64>();
    let waiting = Arc::new(std::sync::Mutex::new(std::collections::HashMap::new()));
    let connection = CONNECTIONS.fetch_add(1, Ordering::Relaxed);
    // A browser being helped, as its last hello said (a connect can come
    // before this connection's own hello).
    let browser = app
        .db
        .lock()
        .unwrap()
        .query_row("SELECT agent FROM devices WHERE id = ?1", params![id], |r| r.get::<_, String>(0))
        .ok()
        .and_then(|a| serde_json::from_str::<Value>(&a).ok())
        .is_some_and(|a| a["browser"] == true);
    // A computer that reconnects still has its viewer: who that was let in
    // as is kept from the connection this one replaces.
    {
    let mut agents = app.agents.lock().unwrap();
    let vouched = agents.get(&id).map(|old| old.vouched.clone()).unwrap_or_default();
    let signed_in = agents.get(&id).map(|old| old.signed_in.clone()).unwrap_or_default();
    agents.insert(
        id,
        Live {
            connection,
            viewer: None,
            people: Vec::new(),
            together: false,
            vouched,
            signed_in,
            viewer_user: None,
            arriving: None,
            update: None,
            reports_update: false,
            controller_support: None,
            display_support: None,
            since: now(),
            tx,
            latency: std::collections::VecDeque::new(),
            pings,
            waiting: waiting.clone(),
            probe: false,
            browser,
            records: false,
        },
    );
    }
    crate::log_line!("device #{id} online");
    let mut ping = tokio::time::interval(PING_EVERY);
    // A turn held up (a slow send) doesn't fire the missed ones at once,
    // which would count pings just sent as lost.
    ping.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    // When anything last came from it: its messages, its own pings (every
    // 30 s) or its answers to ours. A computer that sleeps or loses its
    // network says nothing and closes nothing, and what's sent to it is
    // still taken (by the system, retrying for many minutes, or by a proxy
    // or tunnel in between, for as long as it likes), so silence is the only
    // sign: it's offline once it's been quiet for SILENT_FOR. A send that
    // can't get out in that time (the link's buffers full) ends it too.
    let mut heard = tokio::time::Instant::now();
    // The last regular ping, by number, and when it went: timed when its
    // answer comes, counted lost if the next goes first.
    let mut out: Option<(u64, tokio::time::Instant)> = None;
    // What came from it: false when it's the end.
    let arrived = |message: Message, out: &mut Option<(u64, tokio::time::Instant)>| -> bool {
        match message {
            Message::Pong(payload) => {
                let n = <[u8; 8]>::try_from(payload.as_ref()).map(u64::from_be_bytes).unwrap_or(0);
                if let Some((_, sent)) = out.filter(|(sent_n, _)| *sent_n == n) {
                    timed(&app, id, connection, Some(tenths(sent.elapsed())));
                    *out = None;
                } else if let Some(waiter) = waiting.lock().unwrap().remove(&n) {
                    let _ = waiter.send(());
                }
                true
            }
            Message::Text(text) => {
                handle(&app, id, text.as_str());
                true
            }
            Message::Close(_) => false,
            _ => true,
        }
    };
    loop {
        tokio::select! {
            incoming = stream.next() => {
                let Some(Ok(message)) = incoming else { break };
                heard = tokio::time::Instant::now();
                if !arrived(message, &mut out) {
                    break;
                }
            }
            outgoing = rx.recv() => {
                let Some(text) = outgoing else { break };
                if !send(&mut sink, Message::Text(text.into())).await {
                    break;
                }
            }
            Some(n) = asked.recv() => {
                if !send(&mut sink, Message::Ping(n.to_be_bytes().to_vec().into())).await {
                    break;
                }
            }
            _ = ping.tick() => {
                // An answer already waiting (after a stall) is read before the
                // last ping is counted lost.
                use futures_util::FutureExt;
                if let Some(Some(Ok(message))) = stream.next().now_or_never() {
                    heard = tokio::time::Instant::now();
                    if !arrived(message, &mut out) {
                        break;
                    }
                }
                if out.take().is_some() {
                    timed(&app, id, connection, None);
                }
                let n = PING_NUMBER.fetch_add(1, Ordering::Relaxed);
                out = Some((n, tokio::time::Instant::now()));
                if !send(&mut sink, Message::Ping(n.to_be_bytes().to_vec().into())).await {
                    break;
                }
            }
            _ = tokio::time::sleep_until(heard + SILENT_FOR) => {
                // Something that came while this turn waited counts (after a
                // stall its answers may be there already).
                use futures_util::FutureExt;
                if let Some(Some(Ok(message))) = stream.next().now_or_never() {
                    heard = tokio::time::Instant::now();
                    if !arrived(message, &mut out) {
                        break;
                    }
                    continue;
                }
                crate::log_line!("device #{id} hasn't answered for {} s", SILENT_FOR.as_secs());
                break;
            }
        }
    }
    // When it was last heard from, not when that was given up on.
    let last = now() - heard.elapsed().as_secs() as i64;
    let gone = {
        let mut agents = app.agents.lock().unwrap();
        if agents.get(&id).is_some_and(|a| a.connection == connection) {
            agents.remove(&id)
        } else {
            None
        }
    };
    // Off while someone was on it: that's when they stopped.
    if let Some(live) = gone {
        for p in &live.people {
            in_use(&app, id, "session_end", &p.name, (last - p.since).max(0), None);
        }
    }
    let _ = app
        .db
        .lock()
        .unwrap()
        // A newer connection may have said more since: never back in time.
        .execute("UPDATE devices SET last_seen = MAX(last_seen, ?1) WHERE id = ?2", params![last, id]);
    // Restarting: it's gone down (restart.rs).
    if let Some(r) = app.restarts.lock().unwrap().get_mut(&id) {
        r.offline();
    }
    crate::log_line!("device #{id} offline");
}

pub(crate) fn handle(app: &App, id: i64, text: &str) {
    let Ok(message) = serde_json::from_str::<Value>(text) else { return };
    match message["type"].as_str() {
        Some("probe_result") => {
            // From the agent that was asked, and no other.
            let n = message["id"].as_u64().unwrap_or(0);
            let mut probes = PROBES.lock().unwrap();
            if probes.get(&n).is_some_and(|(agent, _)| *agent == id)
                && let Some((_, done)) = probes.remove(&n)
            {
                let _ = done.send(message);
            }
        }
        Some("hello") => {
            let about = message["about"].to_string();
            // Which build it runs (agents before this didn't say).
            let agent = message.get("agent").map_or_else(|| "{}".to_owned(), Value::to_string);
            let machine = message.get("machine").map_or_else(|| "{}".to_owned(), Value::to_string);
            if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
                live.reports_update = message["agent"]["reports_update"].as_bool() == Some(true);
                live.probe = message["agent"]["probe"].as_bool() == Some(true);
                live.browser = message["agent"]["browser"].as_bool() == Some(true);
            }
            // Back as the service after an upgrade was asked for: done.
            // A failed one is forgotten once it's back: Try Again isn't
            // offered for good.
            let upgraded = {
                let mut upgrades = app.upgrades.lock().unwrap();
                let pending = upgrades.get(&id).is_some_and(|s| !matches!(s["state"].as_str(), Some("done" | "failed")));
                if message["agent"]["runs_as"] == "service" && pending {
                    upgrades.insert(id, serde_json::json!({ "state": "done", "at": crate::auth::now() }));
                } else if upgrades.get(&id).is_some_and(|s| s["state"] == "failed") {
                    upgrades.remove(&id);
                }
                message["agent"]["runs_as"] == "service" && pending
            };
            // Restarting: back once this is a new start (restart.rs).
            if let Some(r) = app.restarts.lock().unwrap().get_mut(&id)
                && r.hello(message["agent"]["boot"].as_str(), now())
            {
                crate::log_line!("device #{id} is back from its restart");
            }
            let until: Option<i64> = {
                let db = app.db.lock().unwrap();
                // Back on a different build than it last said: it updated.
                let (name, was): (String, String) = db
                    .query_row("SELECT name, agent FROM devices WHERE id = ?1", params![id], |r| Ok((r.get(0)?, r.get(1)?)))
                    .unwrap_or_default();
                let was: Value = serde_json::from_str(&was).unwrap_or(Value::Null);
                let now_build = message["agent"]["build"].as_str().unwrap_or("");
                if let Some(was_build) = was["build"].as_str().filter(|b| !b.is_empty())
                    && !now_build.is_empty()
                    && was_build != now_build
                {
                    activity::record(
                        &db,
                        Actor::Nobody,
                        "agent_updated",
                        Some((id, &name)),
                        serde_json::json!({ "build": &now_build[..now_build.len().min(8)] }),
                        &ClientIp::default(),
                    );
                }
                let machine = crate::devices::with_remembered(&db, id, &machine, now());
                let _ = db.execute(
                    "UPDATE devices SET about = ?1, agent = ?2, machine = ?3, last_seen = ?4 WHERE id = ?5",
                    params![about, agent, machine, now(), id],
                );
                // Run Command sent in the moment before it said what it is.
                crate::commands::hello(&db, id, &message["about"]);
                if upgraded {
                    activity::record(&db, Actor::Nobody, "upgrade_done", Some((id, &name)), serde_json::json!({}), &ClientIp::default());
                }
                db.query_row("SELECT diagnostics_until FROM devices WHERE id = ?1", params![id], |r| r.get(0))
                    .unwrap_or(None)
            };
            // Detailed logging as its page has it, when that says on (on
            // again after a restart, for what's left of it) or was changed
            // there while the agent was away. Otherwise the agent's own word
            // stands: Keep On or an hour turned on at the computer while the
            // server couldn't be reached isn't undone by the page's "off".
            let changed = app.diagnostics_pending.lock().unwrap().remove(&id);
            let on = until.is_some_and(|u| u > now());
            if (on || changed)
                && let Some(live) = app.agents.lock().unwrap().get(&id)
            {
                let _ = live.tx.send(crate::devices::diagnostics_message(until, now()).to_string());
            }
            // The notes left for it while it was away (notes.rs).
            crate::notes::push(app, id);
            // Whether to record its sessions (recordings.rs).
            crate::recordings::hello(app, id, &message["agent"]);
        }
        // What became of a note: held there, or read (notes.rs).
        Some("note_status") => crate::notes::status(app, id, &message),
        Some("diagnostics") => {
            let minutes = message["minutes"].as_i64().unwrap_or(0);
            // Just back from a restart, it says it's off, then on again once
            // it's heard so (sent above): it settles on what it is.
            let db = app.db.lock().unwrap();
            let was: Option<i64> = db
                .query_row("SELECT diagnostics_until FROM devices WHERE id = ?1", params![id], |r| r.get(0))
                .unwrap_or(None);
            let until = crate::devices::diagnostics_reported(minutes, message["keep"].as_bool(), was, now());
            let _ = db.execute("UPDATE devices SET diagnostics_until = ?1 WHERE id = ?2", params![until, id]);
        }
        Some("files_out") => crate::browse::route(app, &message),
        // Run Command: what a command it was sent printed, and how it ended (commands.rs).
        Some("command_started" | "command_output" | "command_done") => crate::commands::heard(app, id, &message),
        Some("logs") => {
            let Some(waiting) = take_waiting(app, message["id"].as_u64(), id) else { return };
            // The whole answer: a list of logs, one log, or why not.
            let _ = waiting.send(Ok(message.to_string()));
        }
        // What became of a Power request (devices.rs power): the whole
        // answer, to whoever asked.
        Some("power") => {
            let Some(waiting) = take_waiting(app, message["id"].as_u64(), id) else { return };
            let _ = waiting.send(Ok(message.to_string()));
        }
        // It said yes, then its system said no: for Activity, since the
        // person was already told it was going.
        Some("power_failed") => {
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            let action = message["action"].as_str().filter(|a| crate::devices::PowerAction::parse(a).is_some()).unwrap_or("");
            let why: String = message["detail"].as_str().unwrap_or("").chars().take(200).collect();
            activity::record(&db, Actor::Nobody, "computer_power_failed", Some((id, &name)), serde_json::json!({ "action": action, "why": why }), &ClientIp::default());
        }
        Some("update_status") => {
            let state = message["state"].as_str().unwrap_or("").to_owned();
            let detail = update_failure_words(message["detail"].as_str().unwrap_or(""));
            let status = serde_json::json!({ "state": state, "percent": message["percent"], "detail": detail });
            if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
                live.update = Some(status);
            }
            if state == "failed" {
                let db = app.db.lock().unwrap();
                let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
                activity::record(&db, Actor::Nobody, "agent_update_failed", Some((id, &name)), serde_json::json!({ "why": detail }), &ClientIp::default());
            }
        }
        // Upgrading to full access (asked for on its page): waiting for
        // approval at the computer, or why it couldn't. Done is seen when
        // it comes back as the service (hello).
        Some("upgrade_status") => {
            let state = message["state"].as_str().unwrap_or("").to_owned();
            if state == "done" || state.is_empty() {
                return;
            }
            app.upgrades.lock().unwrap().insert(id, serde_json::json!({ "state": state, "detail": message["detail"], "at": crate::auth::now() }));
            if state == "failed" {
                let db = app.db.lock().unwrap();
                let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
                activity::record(&db, Actor::Nobody, "upgrade_failed", Some((id, &name)), serde_json::json!({ "why": message["detail"] }), &ClientIp::default());
            }
        }
        // Installing controller support (asked for on its page): how it's
        // going, and how it ended, for the page and Activity.
        Some("controller_support_status") => {
            let state = message["state"].as_str().unwrap_or("").to_owned();
            let status = serde_json::json!({ "state": state, "detail": message["detail"], "at": crate::auth::now() });
            if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
                live.controller_support = Some(status);
            }
            if matches!(state.as_str(), "done" | "failed") {
                let db = app.db.lock().unwrap();
                let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
                let (kind, data) = if state == "done" {
                    ("controller_support_done", serde_json::json!({ "note": message["detail"] }))
                } else {
                    ("controller_support_failed", serde_json::json!({ "why": message["detail"] }))
                };
                activity::record(&db, Actor::Nobody, kind, Some((id, &name)), data, &ClientIp::default());
            }
        }
        // Installing the virtual display driver: the same, for its page and
        // Activity.
        Some("display_support_status") => {
            let state = message["state"].as_str().unwrap_or("").to_owned();
            let status = serde_json::json!({ "state": state, "detail": message["detail"], "at": crate::auth::now() });
            if let Some(live) = app.agents.lock().unwrap().get_mut(&id) {
                live.display_support = Some(status);
            }
            if matches!(state.as_str(), "done" | "failed") {
                let db = app.db.lock().unwrap();
                let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
                let (kind, data) = if state == "done" {
                    ("display_support_done", serde_json::json!({ "note": message["detail"] }))
                } else {
                    ("display_support_failed", serde_json::json!({ "why": message["detail"] }))
                };
                activity::record(&db, Actor::Nobody, kind, Some((id, &name)), data, &ClientIp::default());
            }
        }
        // What it can do, again (controller support just installed).
        Some("about") => {
            let about = message["about"].to_string();
            let _ = app.db.lock().unwrap().execute("UPDATE devices SET about = ?1 WHERE id = ?2", params![about, id]);
        }
        Some("machine") => {
            let machine = message["machine"].to_string();
            let db = app.db.lock().unwrap();
            let machine = crate::devices::with_remembered(&db, id, &machine, now());
            let _ = db.execute("UPDATE devices SET machine = ?1 WHERE id = ?2", params![machine, id]);
        }
        Some(kind @ ("answer" | "refused")) => {
            let Some(waiting) = take_waiting(app, message["id"].as_u64(), id) else { return };
            let _ = waiting.send(if kind == "answer" {
                message["sdp"].as_str().map(str::to_owned).ok_or_else(|| "no answer".to_owned())
            } else {
                Err(message["error"].as_str().unwrap_or("no reason given").to_owned())
            });
        }
        // The keyboard and mouse at the computer blocked by the one
        // watching, or working again ("how": "viewer", "computer" for
        // Ctrl+Alt+Del there, "left" for the viewer gone, "ended" for the
        // agent's capture starting again).
        Some("input_block") => {
            let by = message["by"].as_str().unwrap_or("A viewer");
            let how = match message["how"].as_str() {
                Some(how @ ("viewer" | "computer" | "left" | "ended")) => how,
                _ => "viewer",
            };
            let kind = if message["on"].as_bool() == Some(true) { "input_blocked" } else { "input_unblocked" };
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            activity::record(&db, Actor::Nobody, kind, Some((id, &name)), serde_json::json!({ "viewer": by, "how": how }), &ClientIp::default());
        }
        // Privacy Mode turned on by the one watching, or ended ("how":
        // "viewer" turned it off, "computer" Ctrl+Alt+Del there, "left" the
        // viewer went, "dropped" its connection didn't come back, "ended"
        // the agent stopped; each but "viewer" locked the computer first).
        Some("privacy") => {
            let by = message["by"].as_str().unwrap_or("A viewer");
            let how = match message["how"].as_str() {
                Some(how @ ("viewer" | "computer" | "left" | "dropped" | "ended")) => how,
                _ => "viewer",
            };
            let kind = if message["on"].as_bool() == Some(true) { "privacy_started" } else { "privacy_ended" };
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            activity::record(&db, Actor::Nobody, kind, Some((id, &name)), serde_json::json!({ "viewer": by, "how": how }), &ClientIp::default());
        }
        // A port forward started or stopped by the one connected (the
        // agent's forward.rs): where to, and the port on their device.
        Some("forward") => {
            let clip = |v: &serde_json::Value, most: usize| v.as_str().unwrap_or("").chars().take(most).collect::<String>();
            let by = message["by"].as_str().filter(|b| !b.is_empty()).unwrap_or("A viewer").chars().take(120).collect::<String>();
            let kind = if message["on"].as_bool() == Some(true) { "forward_started" } else { "forward_stopped" };
            let mut detail = serde_json::json!({ "viewer": by, "target": clip(&message["target"], 270), "local": message["local"].as_u64().unwrap_or(0).min(65535) });
            // Started to a name: the addresses it had at the computer,
            // which are the ones it was checked as and connects to.
            if let Some(addrs) = message["addrs"].as_str().filter(|a| !a.is_empty()) {
                detail["addrs"] = addrs.chars().take(240).collect::<String>().into();
            }
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            activity::record(&db, Actor::Nobody, kind, Some((id, &name)), detail, &ClientIp::default());
        }
        // A printout sent to the one connected (Remote Printing, the
        // agent's print.rs): its file's name, and its pages when counted.
        Some("printed") => {
            let by = message["by"].as_str().filter(|b| !b.is_empty()).unwrap_or("A viewer").chars().take(120).collect::<String>();
            let name = message["name"].as_str().unwrap_or("").chars().take(130).collect::<String>();
            let mut detail = serde_json::json!({ "viewer": by, "name": name });
            if let Some(pages) = message["pages"].as_u64().filter(|&p| p > 0) {
                detail["pages"] = pages.min(1_000_000).into();
            }
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            activity::record(&db, Actor::Nobody, "printed", Some((id, &name)), detail, &ClientIp::default());
        }
        // Lock on Disconnect locked the computer as its viewer left ("how":
        // "left", "dropped" past the wait to come back, "ended" by End
        // Session), or couldn't ("error").
        Some("locked") => {
            let by = message["by"].as_str().unwrap_or("A viewer");
            let how = match message["how"].as_str() {
                Some(how @ ("left" | "dropped" | "ended")) => how,
                _ => "left",
            };
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            let mut detail = serde_json::json!({ "viewer": by, "how": how });
            if message["dry_run"].as_bool() == Some(true) {
                detail["dry_run"] = true.into();
            }
            if let Some(e) = message["error"].as_str() {
                detail["error"] = e.chars().take(200).collect::<String>().into();
            }
            activity::record(&db, Actor::Nobody, "computer_locked", Some((id, &name)), detail, &ClientIp::default());
        }
        Some("status") => {
            let viewer = message["viewer"].as_str().map(str::to_owned);
            // Together: everyone on; an agent from before says one.
            let together = message["people"].is_array();
            let named: Vec<(String, bool)> = match message["people"].as_array() {
                Some(list) => list.iter().filter_map(|p| Some((p["name"].as_str()?.to_owned(), p["control"] == true))).take(16).collect(),
                None => viewer.iter().map(|v| (v.clone(), true)).collect(),
            };
            let (started, ended) = {
                let mut agents = app.agents.lock().unwrap();
                let Some(live) = agents.get_mut(&id) else { return };
                live.together = together;
                let same = live.viewer == viewer && live.people.len() == named.len() && live.people.iter().zip(&named).all(|(p, (n, c))| p.name == *n && p.control == *c);
                if same {
                    return;
                }
                if live.viewer != viewer {
                    live.viewer_user = viewer.as_deref().and_then(|v| user_of(&live.vouched, v));
                    live.since = now();
                }
                live.arriving = None;
                live.viewer = viewer;
                let before = std::mem::take(&mut live.people);
                let t = now();
                live.people = named.iter().map(|(name, control)| OnIt { name: name.clone(), control: *control, since: before.iter().find(|p| p.name == *name).map_or(t, |p| p.since) }).collect();
                let ended: Vec<OnIt> = before.iter().filter(|p| !named.iter().any(|(n, _)| *n == p.name)).cloned().collect();
                // Who came: the first on started using it; anyone after
                // joined them.
                // (And who they are, where the server let them in: a
                // Session Report is theirs to read once they're in.)
                let started: Vec<(String, bool, Option<i64>)> = live
                    .people
                    .iter()
                    .enumerate()
                    .filter(|(_, p)| !before.iter().any(|b| b.name == p.name))
                    .map(|(i, p)| (p.name.clone(), i == 0 && ended.len() == before.len(), user_of(&live.vouched, &p.name)))
                    .collect();
                (started, ended)
            };
            for p in ended {
                in_use(app, id, "session_end", &p.name, now() - p.since, None);
            }
            for (name, first, user) in started {
                in_use(app, id, if first { "session_start" } else { "session_joined" }, &name, 0, user);
            }
        }
        // Together: control asked for, given, taken or let go, or someone
        // removed, for Activity (who joined and left is in the status).
        Some("together") => {
            let kind = match message["e"].as_str() {
                Some("asks") => "control_asked",
                Some("given") => "control_given",
                Some("taken") => "control_taken",
                Some("released") => "control_released",
                Some("removed") => "viewer_removed",
                Some("handed") => "handed_over",
                _ => return,
            };
            let clip = |v: &Value| v.as_str().map(|s| s.chars().filter(|c| !c.is_control()).take(120).collect::<String>());
            let Some(who) = clip(&message["who"]) else { return };
            let db = app.db.lock().unwrap();
            let name: String = db.query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0)).unwrap_or_default();
            let mut detail = serde_json::json!({ "viewer": who });
            if let Some(by) = clip(&message["by"]) {
                detail["by"] = by.into();
            }
            activity::record(&db, Actor::Nobody, kind, Some((id, &name)), detail, &ClientIp::default());
        }
        _ => {}
    }
}

/// Why an agent's update failed, with the way out where it's known. A
/// Linux service installed by an agent of 1.0.0-dev15 or earlier can't write
/// its own program (its unit makes /usr read-only to it), and nothing the
/// server sends changes that: it has to be installed again once.
fn update_failure_words(detail: &str) -> String {
    if detail.contains("/usr/local/libexec/periscope-agent") && detail.contains("Read-only file system") {
        return format!(
            "{detail}. This computer's service was installed by an older agent that can't update itself: run the install command from Add a Computer on it once (or sudo periscope-agent install-service with the new agent), and later updates work."
        );
    }
    detail.to_owned()
}

/// Someone started or stopped using computer [id] (as it says: through the
/// server, or on its own network).
/// [user]: who came, when the server let them in (their account, by name
/// as it is now); None for a link's guest or someone leaving.
fn in_use(app: &App, id: i64, kind: &str, viewer: &str, seconds: i64, user: Option<i64>) {
    let db = app.db.lock().unwrap();
    let account: Option<(i64, String)> = user.and_then(|u| db.query_row("SELECT id, name FROM users WHERE id = ?1", params![u], |r| Ok((r.get(0)?, r.get(1)?))).ok());
    let name: String = db
        .query_row("SELECT name FROM devices WHERE id = ?1", params![id], |r| r.get(0))
        .unwrap_or_default();
    let detail = if kind == "session_end" {
        serde_json::json!({ "viewer": viewer, "seconds": seconds })
    } else {
        serde_json::json!({ "viewer": viewer })
    };
    let actor = match &account {
        Some((u, n)) => Actor::Named(*u, n),
        None => Actor::Nobody,
    };
    activity::record(&db, actor, kind, Some((id, &name)), detail, &ClientIp::default());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_service_that_cant_update_itself_is_told_how_to_mend_it() {
        let stuck = update_failure_words("can't write /usr/local/libexec/periscope-agent/periscope-agent.new: Read-only file system (os error 30)");
        assert!(stuck.contains("install command from Add a Computer"), "{stuck}");
        assert_eq!(update_failure_words("the download stopped coming"), "the download stopped coming");
    }

    #[test]
    fn a_forward_to_a_name_keeps_the_addresses_it_reached() {
        let dir = std::env::temp_dir().join(format!("periscope-forward-activity-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let app = crate::test_app(&dir);
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'admin', 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'Desk', 1, '', 'ask', 'f7', 's', 0, 0);",
        ).unwrap();
        handle(&app, 7, r#"{"type":"forward","on":true,"by":"Sam","target":"nas.example.com:80","local":8080,"addrs":"192.0.2.20:80"}"#);
        handle(&app, 7, r#"{"type":"forward","on":false,"by":"Sam","target":"192.0.2.21:22","local":2222}"#);
        let db = app.db.lock().unwrap();
        let mut q = db.prepare("SELECT kind, detail FROM events ORDER BY id").unwrap();
        let rows: Vec<(String, Value)> = q.query_map([], |r| Ok((r.get(0)?, serde_json::from_str(&r.get::<_, String>(1)?).unwrap()))).unwrap().map(Result::unwrap).collect();
        assert_eq!(rows[0], ("forward_started".to_owned(), serde_json::json!({ "viewer": "Sam", "target": "nas.example.com:80", "local": 8080, "addrs": "192.0.2.20:80" })));
        assert_eq!(rows[1], ("forward_stopped".to_owned(), serde_json::json!({ "viewer": "Sam", "target": "192.0.2.21:22", "local": 2222 })));
        drop(q);
        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn everyone_on_a_computer_is_in_activity_and_ends_alone() {
        let dir = std::env::temp_dir().join(format!("periscope-together-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let app = crate::test_app(&dir);
        app.db.lock().unwrap().execute_batch(
            "INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'Sam', 'sam', 'x', 'admin', 0), (2, 'Jodie', 'jodie', 'x', 'member', 0);
             INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen) VALUES (7, 'Desk', 1, '', 'ask', 'f7', 's', 0, 0);",
        ).unwrap();
        let (desk, mut told) = test_live();
        app.agents.lock().unwrap().insert(7, desk);
        // Jodie was let in by the server (a share link's guest wouldn't be).
        note_vouched(&app, 7, "Jodie (Periscope for Android)", 2, "");
        let kinds = || -> Vec<(String, String)> {
            let db = app.db.lock().unwrap();
            let mut q = db.prepare("SELECT kind, detail FROM events ORDER BY id").unwrap();
            q.query_map([], |r| Ok((r.get::<_, String>(0)?, serde_json::from_str::<Value>(&r.get::<_, String>(1)?).unwrap()["viewer"].as_str().unwrap_or_default().to_owned()))).unwrap().map(Result::unwrap).collect()
        };
        let status = |people: &[(&str, bool)]| {
            let list: Vec<Value> = people.iter().map(|(n, c)| serde_json::json!({ "name": n, "control": c })).collect();
            let viewer = people.iter().find(|(_, c)| *c).or(people.first()).map(|(n, _)| *n);
            handle(&app, 7, &serde_json::json!({ "type": "status", "viewer": viewer, "people": list }).to_string());
        };
        status(&[("Sam (Chrome on Linux)", true)]);
        status(&[("Sam (Chrome on Linux)", true), ("Jodie (Periscope for Android)", false)]);
        handle(&app, 7, r#"{"type":"together","e":"given","who":"Jodie","by":"Sam"}"#);
        handle(&app, 7, r#"{"type":"together","e":"declined","who":"Sam"}"#);
        status(&[("Sam (Chrome on Linux)", false), ("Jodie (Periscope for Android)", true)]);
        status(&[("Jodie (Periscope for Android)", true)]);
        assert_eq!(
            kinds(),
            [
                ("session_start".to_owned(), "Sam (Chrome on Linux)".to_owned()),
                ("session_joined".to_owned(), "Jodie (Periscope for Android)".to_owned()),
                ("control_given".to_owned(), "Jodie".to_owned()),
                ("session_end".to_owned(), "Sam (Chrome on Linux)".to_owned()),
            ]
        );
        // Who came in, by account where the server let them in (a Session
        // Report is theirs to read once they're in); nobody named otherwise.
        let actors: Vec<(String, Option<i64>, Option<String>)> = {
            let db = app.db.lock().unwrap();
            let mut q = db.prepare("SELECT kind, actor_id, actor_name FROM events WHERE kind IN ('session_start', 'session_joined', 'session_end') ORDER BY id").unwrap();
            q.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?))).unwrap().map(Result::unwrap).collect()
        };
        assert_eq!(
            actors,
            [
                ("session_start".to_owned(), None, None),
                ("session_joined".to_owned(), Some(2), Some("Jodie".to_owned())),
                ("session_end".to_owned(), None, None),
            ]
        );
        {
            let agents = app.agents.lock().unwrap();
            let live = &agents[&7];
            assert_eq!(live.viewer.as_deref(), Some("Jodie (Periscope for Android)"));
            assert!(live.together);
            // Jodie's access taken away: his session alone ends.
            live.end_for("Jodie (Periscope for Android)");
        }
        let sent: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert_eq!(sent["who"], "Jodie (Periscope for Android)");
        // An agent from before Together: everyone's ends.
        handle(&app, 7, r#"{"type":"status","viewer":"Ann"}"#);
        app.agents.lock().unwrap()[&7].end_for("Ann");
        let sent: Value = serde_json::from_str(&told.try_recv().unwrap()).unwrap();
        assert!(sent["who"].is_null());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn someone_being_helped_hands_over_once_at_a_time_and_never_on() {
        let dir = std::env::temp_dir().join(format!("periscope-handoff-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'jay', 'jay', 'x', 'admin', 0)", []).unwrap();
        for (id, temporary) in [(1, 0), (2, 1)] {
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (?1, 'd', 1, 'Help', 'ask', 'f', 's', 0, 0, ?2)",
                params![id, temporary],
            )
            .unwrap();
        }
        // A computer of the helper's own can't.
        assert_eq!(handoff_link(&db, 1).unwrap_err().0, StatusCode::FORBIDDEN);
        // A help device can; asked again, the same link.
        let first = handoff_link(&db, 2).unwrap();
        assert_eq!(handoff_link(&db, 2).unwrap(), first);
        let owner: i64 = db.query_row("SELECT owner_id FROM join_links WHERE token = ?1 AND from_device = 2 AND help", params![first], |r| r.get(0)).unwrap();
        assert_eq!(owner, 1);
        // What joined with it can't hand over again.
        db.execute(
            "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (3, 'help', 1, 'Help', 'ask', 'g', 's', 0, 0, 1)",
            [],
        )
        .unwrap();
        db.execute("UPDATE join_links SET device_id = 3 WHERE token = ?1", params![first]).unwrap();
        assert_eq!(handoff_link(&db, 3).unwrap_err().0, StatusCode::FORBIDDEN);
        // Used, a new one; three in all.
        let second = handoff_link(&db, 2).unwrap();
        assert_ne!(second, first);
        db.execute("UPDATE join_links SET expires = 0 WHERE token = ?1", params![second]).unwrap();
        handoff_link(&db, 2).unwrap();
        db.execute("UPDATE join_links SET expires = 0 WHERE from_device = 2", []).unwrap();
        assert_eq!(handoff_link(&db, 2).unwrap_err().0, StatusCode::TOO_MANY_REQUESTS);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn someone_being_helped_may_keep_the_agent_asking_every_time() {
        let dir = std::env::temp_dir().join(format!("periscope-keep-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = crate::db::open(&dir).unwrap();
        db.execute("INSERT INTO users (id, name, username, password, role, created) VALUES (1, 'jay', 'jay', 'x', 'admin', 0)", []).unwrap();
        for (id, temporary) in [(1, 0), (2, 1)] {
            db.execute(
                "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (?1, 'd', 1, 'Help', 'ask', 'f', 's', 0, 0, ?2)",
                params![id, temporary],
            )
            .unwrap();
        }
        assert_eq!(keep_link(&db, 1).unwrap_err().0, StatusCode::FORBIDDEN);
        let keep = keep_link(&db, 2).unwrap();
        assert_eq!(keep_link(&db, 2).unwrap(), keep);
        // An install link (not help) of the helper's, asking every time.
        let (help, access, owner): (bool, String, i64) = db
            .query_row("SELECT help, access, owner_id FROM join_links WHERE token = ?1", params![keep], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .unwrap();
        assert_eq!((help, access.as_str(), owner), (false, "ask", 1));
        // The hand-off is its own: a keep link isn't one.
        let handoff = handoff_link(&db, 2).unwrap();
        assert_ne!(handoff, keep);
        // What a hand-off joined (Periscope Help) can't keep: only the help
        // session's own device.
        db.execute(
            "INSERT INTO devices (id, name, owner_id, grp, access, fingerprint, secret, created, last_seen, temporary) VALUES (3, 'help', 1, 'Help', 'ask', 'g', 's', 0, 0, 1)",
            [],
        )
        .unwrap();
        db.execute("UPDATE join_links SET device_id = 3 WHERE token = ?1", params![handoff]).unwrap();
        assert_eq!(keep_link(&db, 3).unwrap_err().0, StatusCode::FORBIDDEN);
        // Two in all.
        db.execute("UPDATE join_links SET expires = 0 WHERE token = ?1", params![keep]).unwrap();
        keep_link(&db, 2).unwrap();
        db.execute("UPDATE join_links SET expires = 0 WHERE from_device = 2 AND NOT help", []).unwrap();
        assert_eq!(keep_link(&db, 2).unwrap_err().0, StatusCode::TOO_MANY_REQUESTS);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_the_computer_asked_answers_for_a_connection() {
        let mut waiting = std::collections::HashMap::new();
        let (tx, _rx) = tokio::sync::oneshot::channel();
        waiting.insert(7, (12, tx));
        // Another computer (enrolled with a help link, say) can't.
        assert!(take_from(&mut waiting, 7, 99).is_none());
        assert!(waiting.contains_key(&7));
        assert!(take_from(&mut waiting, 8, 12).is_none());
        // The one asked can, once.
        assert!(take_from(&mut waiting, 7, 12).is_some());
        assert!(take_from(&mut waiting, 7, 12).is_none());
    }

    #[test]
    fn an_agent_signs_in_with_its_header_or_a_browser_with_its_subprotocol() {
        let mut h = HeaderMap::new();
        h.insert(header::AUTHORIZATION, "Bearer 12.abcdef".parse().unwrap());
        assert_eq!(credentials(&h), Some(("12".into(), "abcdef".into())));
        let mut h = HeaderMap::new();
        h.insert(header::SEC_WEBSOCKET_PROTOCOL, "periscope-agent, auth.12.abcdef".parse().unwrap());
        assert_eq!(credentials(&h), Some(("12".into(), "abcdef".into())));
        // Neither, or a protocol that isn't credentials: nothing.
        let mut h = HeaderMap::new();
        h.insert(header::SEC_WEBSOCKET_PROTOCOL, "periscope-agent".parse().unwrap());
        assert_eq!(credentials(&h), None);
        assert_eq!(credentials(&HeaderMap::new()), None);
    }
}
