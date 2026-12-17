//! The server's log: each line goes to its output (what `docker logs` shows),
//! and the latest ones are kept in memory too, for admins to read from the
//! page and the app (Settings, Diagnostics, Server Log) without a shell on the
//! machine. Nothing here is written to disk, and a restart starts it empty.
//!
//! Every wake writes its own set of `wake:` lines (see [WakeTrace]): who asked,
//! what it was sent to and how, and what came of it, so a computer that won't
//! wake can be read about rather than guessed at.

use std::collections::VecDeque;
use std::sync::{Mutex, OnceLock};

use axum::Json;
use axum::extract::Query;
use axum::http::{StatusCode, header};
use axum::response::{IntoResponse, Response};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::auth::{ApiError, ApiResult, User};

/// How many lines are kept, and how many bytes at most: small enough to
/// read whole (the same as an agent's log, see the agent's logs.rs).
const KEEP: usize = 2000;
const KEEP_BYTES: usize = 256 << 10;

/// The kept lines, and their bytes.
fn lines() -> &'static Mutex<(VecDeque<String>, usize)> {
    static LINES: OnceLock<Mutex<(VecDeque<String>, usize)>> = OnceLock::new();
    LINES.get_or_init(|| Mutex::new((VecDeque::with_capacity(KEEP), 0)))
}

/// `2026-10-03T14:05:09Z`, for a Unix time.
fn timestamp(at: i64) -> String {
    let (y, m, d) = crate::backup::civil_from_days(at.div_euclid(86_400));
    let s = at.rem_euclid(86_400);
    format!("{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}Z", s / 3600, s % 3600 / 60, s % 60)
}

/// Writes [line] to the server's output and keeps it, with the time.
pub fn push(line: impl Into<String>) {
    let line = line.into();
    eprintln!("{line}");
    let line = format!("{} {line}", timestamp(crate::auth::now()));
    let mut kept = lines().lock().unwrap_or_else(|e| e.into_inner());
    let (lines, bytes) = &mut *kept;
    *bytes += line.len() + 1;
    lines.push_back(line);
    // The oldest go past [KEEP] lines or [KEEP_BYTES].
    while lines.len() > KEEP || (*bytes > KEEP_BYTES && lines.len() > 1) {
        *bytes -= lines.pop_front().map_or(0, |l| l.len() + 1);
    }
}

/// A line for the server's log, as `format!` writes it: to its output, and
/// kept for Server Log.
#[macro_export]
macro_rules! log_line {
    ($($arg:tt)*) => {
        $crate::server_log::push(format!($($arg)*))
    };
}

/// The kept lines, oldest first, those containing [filter] only (any case)
/// when it isn't empty.
pub fn recent(filter: &str) -> Vec<String> {
    let filter = filter.trim().to_lowercase();
    let kept = lines().lock().unwrap_or_else(|e| e.into_inner());
    kept.0.iter().filter(|l| filter.is_empty() || l.to_lowercase().contains(&filter)).cloned().collect()
}

#[derive(Deserialize, Default)]
pub struct LogQuery {
    #[serde(default)]
    filter: String,
}

/// GET /api/server-log: the latest lines, as text (admins only). `?filter=wake`
/// keeps the lines that contain it.
pub async fn get(user: User, Query(q): Query<LogQuery>) -> ApiResult<Response> {
    if !user.admin() {
        return Err(ApiError::new(StatusCode::FORBIDDEN, "Only an admin can do that."));
    }
    let mut text = recent(&q.filter).join("\n");
    if !text.is_empty() {
        text.push('\n');
    }
    Ok(([(header::CONTENT_TYPE, "text/plain; charset=utf-8"), (header::CACHE_CONTROL, "no-store")], text).into_response())
}

/// The lines one wake writes, as `wake: <what>: <line>`: each to the server's
/// log as it happens, and all of them back to whoever asked, as the answer's
/// `log` (the waking dialog's Details).
pub struct WakeTrace {
    target: String,
    pub lines: Vec<String>,
}

impl WakeTrace {
    /// A wake of [target] (its name, once known: see [Self::named]).
    pub fn new(target: impl Into<String>) -> Self {
        Self { target: target.into(), lines: Vec::new() }
    }

    /// What the wake is of, once its name is known.
    pub fn named(&mut self, target: &str) {
        self.target = target.to_owned();
    }

    pub fn line(&mut self, text: impl std::fmt::Display) {
        let line = format!("wake: {}: {text}", self.target);
        push(line.clone());
        self.lines.push(line);
    }

    /// Writes how the wake went, last.
    pub fn finish(&mut self, result: &ApiResult<Json<Value>>) {
        match result {
            Ok(Json(v)) => self.line(format!("result: {}", summary(v))),
            Err(ApiError(status, message)) => self.line(format!("result: failed ({}): {message}", status.as_u16())),
        }
    }

    /// The answer to the page or the app, with how it went written last and
    /// every line of this wake as its `log` (on an error too).
    pub fn answer(mut self, result: ApiResult<Json<Value>>) -> Response {
        self.finish(&result);
        match result {
            Ok(Json(mut v)) => {
                if let Some(o) = v.as_object_mut() {
                    o.insert("log".into(), json!(self.lines));
                }
                Json(v).into_response()
            }
            Err(ApiError(status, message)) => (status, Json(json!({ "error": message, "log": self.lines }))).into_response(),
        }
    }
}

/// What a wake's answer says happened, in a few words.
pub fn summary(v: &Value) -> String {
    let list = |k: &str| v[k].as_array().map(|a| a.iter().filter_map(Value::as_str).collect::<Vec<_>>().join(", ")).unwrap_or_default();
    if let Some(ask) = v["ask"].as_str() {
        return format!("needs {}'s sign-in first ({ask})", v["via"].as_str().unwrap_or("the router"));
    }
    if let Some(via) = v["via"].as_str() {
        let on = list("on");
        return if on.is_empty() { format!("sent through {via}") } else { format!("sent through {via} on {on}") };
    }
    if v["unicast"] == true {
        let to = v["to"].as_str().unwrap_or("unicast");
        return match v["network"].as_str() {
            Some(network) => format!("sent to its network ({network}) and straight to its address ({to})"),
            None => format!("sent straight to its address ({to}), no broadcast"),
        };
    }
    let through = list("through");
    match (through.is_empty(), v["direct"] == true) {
        (false, true) => format!("sent through {through}, and from the server"),
        (false, false) => format!("sent through {through}"),
        (true, true) => "sent from the server".to_owned(),
        (true, false) => "nothing sent".to_owned(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The kept lines are one list for the whole server: tests that fill it
    /// take turns.
    static TURN: Mutex<()> = Mutex::new(());

    fn person(role: &str) -> User {
        User { id: 1, name: "A".into(), username: "a".into(), role: role.into(), two_step: false }
    }

    #[test]
    fn times_are_utc_iso() {
        assert_eq!(timestamp(0), "1970-01-01T00:00:00Z");
        assert_eq!(timestamp(1_791_036_309), "2026-10-03T14:05:09Z");
    }

    #[test]
    fn the_latest_lines_are_kept_and_filtered() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        push("ring test: before");
        for i in 0..KEEP + 5 {
            push(format!("ring test: filler {i}"));
        }
        let all = recent("");
        assert!(all.len() <= KEEP);
        assert!(!all.iter().any(|l| l.ends_with("ring test: before")), "the oldest go first");
        assert!(all.last().is_some_and(|l| l.ends_with(&format!("ring test: filler {}", KEEP + 4))));
        let mut t = WakeTrace::new("RING-TEST-PC");
        t.line("asked by a");
        let wake = recent("WAKE: ring-test-pc");
        assert_eq!(wake.len(), 1);
        assert!(wake[0].contains("wake: RING-TEST-PC: asked by a"));
    }

    #[test]
    fn long_lines_are_kept_to_a_size() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        for i in 0..400 {
            push(format!("size test {i} {}", "x".repeat(2000)));
        }
        let all = recent("");
        assert!(all.iter().map(|l| l.len() + 1).sum::<usize>() <= KEEP_BYTES);
        assert!(all.last().is_some_and(|l| l.contains("size test 399 ")));
        assert!(!all.iter().any(|l| l.contains("size test 0 ")));
    }

    #[test]
    fn only_admins_read_it() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        push("admin guard test line");
        let text = tokio::runtime::Builder::new_current_thread().build().unwrap().block_on(async {
            let denied = get(person("member"), Query(LogQuery { filter: "guard test".into() })).await;
            assert!(matches!(denied, Err(ApiError(StatusCode::FORBIDDEN, _))));
            let Ok(r) = get(person("admin"), Query(LogQuery { filter: "guard test".into() })).await else { panic!("an admin reads it") };
            assert_eq!(r.headers()[header::CONTENT_TYPE], "text/plain; charset=utf-8");
            let body = axum::body::to_bytes(r.into_body(), 1 << 20).await.unwrap();
            String::from_utf8(body.to_vec()).unwrap()
        });
        assert!(text.contains("admin guard test line"));
        assert!(!text.contains("filler"));
    }

    #[test]
    fn a_wake_answer_carries_its_lines() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut t = WakeTrace::new("PC");
        t.line("asked by a");
        let r = t.answer(Ok(Json(json!({ "ok": true, "via": "Router", "on": ["br0"] }))));
        assert_eq!(r.status(), StatusCode::OK);
        let mut t = WakeTrace::new("PC");
        t.line("asked by a");
        let r = t.answer(Err(ApiError::new(StatusCode::CONFLICT, "Couldn't wake PC.")));
        assert_eq!(r.status(), StatusCode::CONFLICT);
        assert!(recent("wake: PC: result: sent through Router on br0").len() == 1);
        assert!(!recent("wake: PC: result: failed (409): Couldn't wake PC.").is_empty());
    }

    #[test]
    fn answers_are_summed_up() {
        assert_eq!(summary(&json!({ "ok": true, "relayed": true, "direct": false, "through": ["Den PC"] })), "sent through Den PC");
        assert_eq!(summary(&json!({ "ok": true, "relayed": false, "direct": true, "through": [] })), "sent from the server");
        assert_eq!(summary(&json!({ "ask": "login", "via": "Router" })), "needs Router's sign-in first (login)");
        assert_eq!(summary(&json!({ "ok": true, "unicast": true, "to": "192.168.41.60" })), "sent straight to its address (192.168.41.60), no broadcast");
        assert_eq!(
            summary(&json!({ "ok": true, "unicast": true, "to": "192.168.40.10", "network": "192.168.40.255" })),
            "sent to its network (192.168.40.255) and straight to its address (192.168.40.10)"
        );
    }
}
