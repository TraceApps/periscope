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
/// how long: sign-ins (across every username), the codes in links
/// (install, invite, reset, help, deploy, setup), and help codes typed at
/// /help, which are short enough to read out, so every try counts and the
/// whole server gets [HELP_CODES_EVERYWHERE] of them.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Guess {
    SignIn,
    Code,
    HelpCode,
    /// The token for copies of backups elsewhere: counted on its own, so a
    /// cron job set up wrong doesn't turn people's codes away.
    BackupToken,
    /// Asking how strong a password is (every ask counts, see [Limits::spend]).
    Strength,
}

/// Help codes tried across every address, in [Guess::HelpCode]'s window:
/// past it, codes wait a while (help links still work), so no number of
/// addresses guesses one in its hour.
const HELP_CODES_EVERYWHERE: u32 = 2000;

impl Guess {
    fn allowed(self) -> (u32, Duration) {
        match self {
            Guess::SignIn => (20, Duration::from_secs(600)),
            Guess::Code => (20, Duration::from_secs(600)),
            Guess::HelpCode => (20, Duration::from_secs(600)),
            Guess::BackupToken => (20, Duration::from_secs(600)),
            // Plenty for typing (the app asks a moment after each pause).
            Guess::Strength => (120, Duration::from_secs(60)),
        }
    }
}

/// Wrong tries, by address.
#[derive(Default)]
pub struct Limits(Mutex<HashMap<(String, Guess), (u32, Instant)>>);

impl Limits {
    /// Who's guessing: the address, or for IPv6 its /64, which one
    /// connection usually has the whole of (counted as one, rather than as
    /// as many addresses as it has).
    fn key(ip: &ClientIp, what: Guess) -> (String, Guess) {
        let who = ip.0.clone().unwrap_or_default();
        let who = match who.parse::<std::net::IpAddr>() {
            Ok(std::net::IpAddr::V6(v6)) if v6.to_ipv4_mapped().is_none() => {
                let s = v6.segments();
                format!("{:x}:{:x}:{:x}:{:x}::/64", s[0], s[1], s[2], s[3])
            }
            _ => who,
        };
        (who, what)
    }

    /// A help code tried: counted before it's looked at (so tries at once
    /// can't all get in under the limit), from here and server-wide.
    pub fn try_help_code(&self, ip: &ClientIp) -> Result<(), ApiError> {
        self.check(ip, Guess::HelpCode)?;
        let everywhere = ClientIp(Some("*".to_owned()));
        let (_, window) = Guess::HelpCode.allowed();
        {
            let map = self.0.lock().unwrap();
            if let Some((n, since)) = map.get(&Self::key(&everywhere, Guess::HelpCode))
                && *n >= HELP_CODES_EVERYWHERE
                && since.elapsed() < window
            {
                return Err(ApiError::new(
                    StatusCode::TOO_MANY_REQUESTS,
                    "Help codes are paused for a few minutes. Ask for a help link instead.",
                ));
            }
        }
        self.failed(ip, Guess::HelpCode);
        self.failed(&everywhere, Guess::HelpCode);
        Ok(())
    }

    /// Refused for now, after too many wrong tries.
    pub fn check(&self, ip: &ClientIp, what: Guess) -> Result<(), ApiError> {
        let (most, window) = what.allowed();
        let map = self.0.lock().unwrap();
        match map.get(&Self::key(ip, what)) {
            Some((n, since)) if *n >= most && since.elapsed() < window => Err(ApiError::new(
                StatusCode::TOO_MANY_REQUESTS,
                if what == Guess::Strength {
                    "Too many checks from here. Wait a minute."
                } else {
                    "Too many wrong tries from here. Wait a few minutes, then try again."
                },
            )),
            _ => Ok(()),
        }
    }

    /// One ask of something that costs the server (every one counts, not
    /// only wrong ones): refused past the limit.
    pub fn spend(&self, ip: &ClientIp, what: Guess) -> Result<(), ApiError> {
        self.check(ip, what)?;
        self.failed(ip, what);
        Ok(())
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
    fn help_codes_are_counted_by_try_by_connection_and_everywhere() {
        let limits = Limits::default();
        let ip = |s: &str| ClientIp(Some(s.to_owned()));
        // Every try counts, right or wrong: the 21st from here is refused.
        for _ in 0..20 {
            assert!(limits.try_help_code(&ip("203.0.113.9")).is_ok());
        }
        assert!(limits.try_help_code(&ip("203.0.113.9")).is_err());
        // Another address of the same IPv6 connection (its /64) is the same.
        for n in 0..20 {
            assert!(limits.try_help_code(&ip(&format!("2001:db8:1:2::{n:x}"))).is_ok());
        }
        assert!(limits.try_help_code(&ip("2001:db8:1:2:ffff::1")).is_err());
        // Across the server, there's a ceiling too.
        for n in 0..(HELP_CODES_EVERYWHERE - 40) {
            assert!(limits.try_help_code(&ip(&format!("10.{}.{}.1", n / 250, n % 250))).is_ok());
        }
        assert!(limits.try_help_code(&ip("198.51.100.1")).is_err());
    }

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
