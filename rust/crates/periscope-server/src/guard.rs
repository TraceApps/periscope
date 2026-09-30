//! Guarding the server where it faces the internet: guesses at codes and
//! passwords slowed to nothing, pages that browsers keep to themselves, and
//! changes refused when another site's page asks for them.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::extract::{Request, State};
use axum::http::{HeaderValue, Method, StatusCode, header};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};

use crate::App;
use crate::activity::ClientIp;
use crate::auth::ApiError;

/// What's being guessed at, and how many wrong tries an address gets in
/// how long: sign-ins (across every username), and the codes in links
/// (install, invite, reset, help, deploy, setup).
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Guess {
    SignIn,
    Code,
}

impl Guess {
    fn allowed(self) -> (u32, Duration) {
        match self {
            Guess::SignIn => (20, Duration::from_secs(600)),
            Guess::Code => (20, Duration::from_secs(600)),
        }
    }
}

/// Wrong tries, by address.
#[derive(Default)]
pub struct Limits(Mutex<HashMap<(String, Guess), (u32, Instant)>>);

impl Limits {
    fn key(ip: &ClientIp, what: Guess) -> (String, Guess) {
        (ip.0.clone().unwrap_or_default(), what)
    }

    /// Refused for now, after too many wrong tries.
    pub fn check(&self, ip: &ClientIp, what: Guess) -> Result<(), ApiError> {
        let (most, window) = what.allowed();
        let map = self.0.lock().unwrap();
        match map.get(&Self::key(ip, what)) {
            Some((n, since)) if *n >= most && since.elapsed() < window => Err(ApiError::new(
                StatusCode::TOO_MANY_REQUESTS,
                "Too many wrong tries from here. Wait a few minutes, then try again.",
            )),
            _ => Ok(()),
        }
    }

    /// One more wrong try.
    pub fn failed(&self, ip: &ClientIp, what: Guess) {
        let (_, window) = what.allowed();
        let mut map = self.0.lock().unwrap();
        // Old entries go as new ones come, so the map stays small.
        if map.len() > 10_000 {
            map.retain(|(_, g), (_, since)| since.elapsed() < g.allowed().1);
        }
        let entry = map.entry(Self::key(ip, what)).or_insert((0, Instant::now()));
        if entry.1.elapsed() >= window {
            *entry = (0, Instant::now());
        }
        entry.0 += 1;
    }
}

/// The Content Security Policy for the web interface: its own scripts,
/// styles, fonts and images only, never framed.
const POLICY: &str = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; \
    img-src 'self' data:; font-src 'self'; connect-src 'self'; object-src 'none'; \
    base-uri 'none'; form-action 'self'; frame-ancestors 'none'";

/// Every request: a change asked for by another site's page is refused
/// (on top of the session cookie being SameSite=Strict), and every answer
/// carries the headers that keep browsers careful with it.
pub async fn layer(State(app): State<Arc<App>>, req: Request, next: Next) -> Response {
    if !matches!(req.method(), &Method::GET | &Method::HEAD | &Method::OPTIONS)
        && req.uri().path().starts_with("/api/")
        && !same_site(&req)
    {
        return ApiError::new(StatusCode::FORBIDDEN, "That came from another site.").into_response();
    }
    let api = req.uri().path().starts_with("/api/");
    let mut res = next.run(req).await;
    let h = res.headers_mut();
    h.insert(header::X_CONTENT_TYPE_OPTIONS, HeaderValue::from_static("nosniff"));
    // Links carry codes (/join/..., /invite/...): never passed on to
    // another site.
    h.insert(header::REFERRER_POLICY, HeaderValue::from_static("no-referrer"));
    h.insert(header::X_FRAME_OPTIONS, HeaderValue::from_static("DENY"));
    if !h.contains_key(header::CONTENT_SECURITY_POLICY) {
        h.insert(header::CONTENT_SECURITY_POLICY, HeaderValue::from_static(POLICY));
    }
    if app.secure {
        h.insert(
            header::STRICT_TRANSPORT_SECURITY,
            HeaderValue::from_static("max-age=31536000"),
        );
    }
    if api && !h.contains_key(header::CACHE_CONTROL) {
        h.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    }
    res
}

/// Whether a request came from this server's own pages: no Origin (the app,
/// an agent, a script), or one naming the host it was sent to.
fn same_site(req: &Request) -> bool {
    let Some(origin) = req.headers().get(header::ORIGIN).and_then(|v| v.to_str().ok()) else {
        return true;
    };
    let get = |name: &str| req.headers().get(name).and_then(|v| v.to_str().ok());
    let host = get("x-forwarded-host").or(get("host")).unwrap_or("");
    let origin_host = origin.split_once("://").map_or(origin, |(_, rest)| rest);
    !host.is_empty() && origin_host.eq_ignore_ascii_case(host)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wrong_tries_are_counted_per_address() {
        let limits = Limits::default();
        let me = ClientIp(Some("203.0.113.7".into()));
        let other = ClientIp(Some("198.51.100.2".into()));
        for _ in 0..20 {
            assert!(limits.check(&me, Guess::Code).is_ok());
            limits.failed(&me, Guess::Code);
        }
        assert!(limits.check(&me, Guess::Code).is_err());
        assert!(limits.check(&me, Guess::SignIn).is_ok());
        assert!(limits.check(&other, Guess::Code).is_ok());
    }

    #[test]
    fn origins_must_match_the_host() {
        let req = |origin: Option<&str>, host: &str| {
            let mut b = Request::builder().uri("/api/x").header("host", host);
            if let Some(o) = origin {
                b = b.header("origin", o);
            }
            b.body(axum::body::Body::empty()).unwrap()
        };
        assert!(same_site(&req(None, "remote.example.com")));
        assert!(same_site(&req(Some("https://remote.example.com"), "remote.example.com")));
        assert!(same_site(&req(Some("http://198.51.100.159:8090"), "198.51.100.159:8090")));
        assert!(!same_site(&req(Some("https://evil.example"), "remote.example.com")));
    }
}
