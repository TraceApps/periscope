//! Whether saved hosts answer, for the status dots on Computers (and Files
//! and the command bar) and for the page waiting on a wake.
//!
//! The rule is the app's (lib/features/hosts/data/reachability_probe.dart;
//! the cases both run are `pings_first` and `rechecks` in
//! design/host-probe.json). A host is up when the port it's opened with takes
//! a connection from here, which is where its session will come from. Except
//! a remote desktop that isn't Windows: KDE's RDP server (and other Linux
//! ones) starts a screen-sharing session for anything that connects, so a
//! status check fills the desktop's tray with sessions nobody opened. Those
//! are pinged first and only knocked on when the ping goes unanswered.
//!
//! That is a first check (and Recheck All). The minute-by-minute checks after
//! it ([recheck_step]) knock as little as they can, since a knock on SSH every
//! minute is what sshguard and fail2ban in their stricter modes ban for: a
//! ping where ping works, and a knock only when the ping can't tell (the
//! address has never answered one, or a host that was down now answers it)
//! or can't be sent, except on a desktop that pings first, which is then
//! unknown rather than knocked each minute. The wait for a wake knocks the port each time ([Checks::port]):
//! a machine answers ping seconds before its desktop or SSH listens.
//!
//! And gently: each address is checked once per [EVERY] however many tabs,
//! pages and people ask (one check under way per address, which everyone
//! asking waits on), Recheck All at most once per [ASKED], [AT_ONCE] at a
//! time.

use std::{
    collections::{HashMap, HashSet},
    future::Future,
    sync::{Arc, LazyLock, Mutex},
    time::Duration,
};

use futures_util::StreamExt;
use serde_json::Value;
// Tokio's clock, which a test can move.
use tokio::time::Instant;

/// How long an answer stands. The pages ask every minute; a little under
/// it, so each tab asking in its own minute is one check.
pub(crate) const EVERY: Duration = Duration::from_secs(50);
/// How long an answer stands against Recheck All (two tabs, two people, or
/// two presses).
const ASKED: Duration = Duration::from_secs(15);
/// Answers nobody has asked about for this long are forgotten.
const FORGET: Duration = Duration::from_secs(600);
/// Checks under way at once, for everyone together: a long list doesn't open
/// hundreds of connections together (some home routers take that badly),
/// and none is left out. A check is a ping of a second or a knock of
/// [KNOCK], so two hundred hosts take a few seconds.
const AT_ONCE: usize = 64;
/// How long a port has to take the connection, for the dots.
const KNOCK: Duration = Duration::from_millis(1500);

/// What is checked: where a host is opened, and how.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) struct Target {
    pub address: String,
    pub port: u16,
    /// Pinged before its port is knocked on (see [pings_first]).
    pub pings_first: bool,
}

/// Whether a host opened with [protocol], running [os] as far as is known
/// (its saved `os.id`), is pinged before its port is knocked on: a remote
/// desktop not known to be Windows. The app's `ReachabilityProbe.pingsFirst`.
pub(crate) fn pings_first(protocol: &str, os: Option<&str>) -> bool {
    matches!(protocol, "rdp" | "vnc") && os != Some("windows")
}

impl Target {
    /// A saved host's, from its row; None for a port that can't be one.
    pub(crate) fn of(protocol: &str, address: &str, port: i64, options: &Value) -> Option<Target> {
        let address = address.trim();
        // Nothing that `ping` could read as an option.
        if address.is_empty() || address.starts_with('-') {
            return None;
        }
        Some(Target { address: address.to_owned(), port: u16::try_from(port).ok()?, pings_first: pings_first(protocol, options["os"]["id"].as_str()) })
    }
}

/// What a minute's recheck of a host already checked once does with its
/// ping ([ping]: a reply, none, or None where this server can't ping),
/// whether the address has ever answered one ([answers_ping]) and the last
/// answer known ([last]): an answer without a knock, or [Step::Knock].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Step {
    Up,
    Down,
    /// Can't be told without a knock it shouldn't have.
    Unknown,
    Knock,
}

/// The app's `recheckStep` (reachability_probe.dart); the cases are
/// `rechecks` in design/host-probe.json.
pub(crate) fn recheck_step(pings_first: bool, ping: Option<bool>, answers_ping: bool, last: Option<bool>) -> Step {
    match ping {
        // A reply: up, except a host that was down (or never known) whose
        // service may not listen yet, which its port confirms once. A remote
        // desktop that pings first is never knocked for this.
        Some(true) if pings_first || last == Some(true) => Step::Up,
        Some(true) => Step::Knock,
        // No reply from an address that answers ping: down.
        Some(false) if answers_ping => Step::Down,
        // One that never has (a firewall that drops ping, as Windows' does
        // by default, and a Windows PC's system isn't always known): its
        // port decides, as the first check's does.
        Some(false) => Step::Knock,
        // No ping here: the port, except for those desktops.
        None if pings_first => Step::Unknown,
        None => Step::Knock,
    }
}

/// The network, as the checks use it (the real one, or a test's).
pub(crate) trait Net: Sync {
    /// Whether [address] answers a ping: yes, no, or None where this server
    /// can't ping (no `ping` to run, or it isn't allowed to).
    fn ping(&self, address: &str) -> impl Future<Output = Option<bool>> + Send;
    /// Whether [port] at [address] takes a TCP connection within [wait].
    fn knock(&self, address: &str, port: u16, wait: Duration) -> impl Future<Output = bool> + Send;
}

/// The real network.
pub(crate) struct Real;

/// `ping`'s arguments for one ping waiting a second, on the system the
/// server runs on: iputils' and BusyBox's `-W` is seconds, macOS's is
/// milliseconds (its `-t` is the whole wait in seconds), Windows' `-w`
/// milliseconds.
pub(crate) fn ping_args(address: &str) -> Vec<String> {
    let args: &[&str] = if cfg!(windows) {
        &["-n", "1", "-w", "1000"]
    } else if cfg!(any(target_os = "macos", target_os = "ios", target_os = "freebsd", target_os = "openbsd", target_os = "netbsd")) {
        &["-c", "1", "-t", "1"]
    } else {
        &["-c", "1", "-W", "1"]
    };
    args.iter().map(|a| (*a).to_owned()).chain([address.to_owned()]).collect()
}

/// Whether `ping`'s own words say it couldn't ping at all here (not
/// permitted, no raw or ICMP socket), as opposed to this one address.
pub(crate) fn ping_cannot_run(stderr: &str) -> bool {
    let s = stderr.to_lowercase();
    s.contains("not permitted") || s.contains("permission denied") || s.contains("socket:") || s.contains("must be root")
}

/// Said once in the server's log, the first time ping can't run here.
static PING_SAID: std::sync::Once = std::sync::Once::new();

fn cannot_ping(why: &str) {
    PING_SAID.call_once(|| eprintln!("status checks: this server can't ping ({why}), so remote desktops that would be pinged first show as unknown between checks, and other hosts are knocked on"));
}

impl Net for Real {
    /// One ping with the system's own `ping`, as the app's `pingOnce`: it
    /// needs no privileges of the server's.
    async fn ping(&self, address: &str) -> Option<bool> {
        let run = tokio::process::Command::new("ping")
            .args(ping_args(address))
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::piped())
            .kill_on_drop(true)
            .output();
        match tokio::time::timeout(Duration::from_secs(3), run).await {
            Ok(Ok(out)) => match out.status.code() {
                // Windows' ping ends 0 for a router's "unreachable" too: a
                // reply is what counts there.
                Some(0) if cfg!(windows) => Some(String::from_utf8_lossy(&out.stdout).contains("TTL=")),
                Some(0) => Some(true),
                Some(1) => Some(false),
                // macOS' and the BSDs' ping end 2 when nothing answered.
                Some(2) if cfg!(any(target_os = "macos", target_os = "ios", target_os = "freebsd", target_os = "openbsd", target_os = "netbsd")) && !ping_cannot_run(&String::from_utf8_lossy(&out.stderr)) => Some(false),
                // Anything else: this address couldn't be pinged (a name that
                // doesn't resolve), or ping can't run here at all.
                _ => {
                    let said = String::from_utf8_lossy(&out.stderr);
                    if ping_cannot_run(&said) {
                        cannot_ping(said.trim());
                    }
                    None
                }
            },
            Ok(Err(e)) => {
                cannot_ping(&e.to_string());
                None
            }
            Err(_) => Some(false),
        }
    }

    async fn knock(&self, address: &str, port: u16, wait: Duration) -> bool {
        matches!(tokio::time::timeout(wait, tokio::net::TcpStream::connect((address, port))).await, Ok(Ok(_)))
    }
}

/// What a check found: whether it's up (None: can't be told), and whether
/// it answered a ping (None: none sent, or none could be).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Found {
    pub up: Option<bool>,
    pub pinged: Option<bool>,
}

/// A first check (or Recheck All) of [target]: a ping's reply where it's
/// pinged first, its port otherwise (and when the ping wasn't answered or
/// couldn't be sent). The others are pinged too, alongside, to learn whether
/// the address answers ping for the minute's rechecks.
pub(crate) async fn check<N: Net>(net: &N, target: &Target, wait: Duration) -> Found {
    if target.pings_first {
        let pinged = net.ping(&target.address).await;
        if pinged == Some(true) {
            return Found { up: Some(true), pinged };
        }
        return Found { up: Some(net.knock(&target.address, target.port, wait).await), pinged };
    }
    let (pinged, up) = tokio::join!(net.ping(&target.address), net.knock(&target.address, target.port, wait));
    Found { up: Some(up), pinged }
}

/// A minute's recheck of [target], whose last answer was [last] and whose
/// address has [answers_ping]: [recheck_step], knocking only when it says.
pub(crate) async fn recheck<N: Net>(net: &N, target: &Target, answers_ping: bool, last: Option<bool>, wait: Duration) -> Found {
    let pinged = net.ping(&target.address).await;
    let up = match recheck_step(target.pings_first, pinged, answers_ping, last) {
        Step::Up => Some(true),
        Step::Down => Some(false),
        Step::Unknown => None,
        Step::Knock => Some(net.knock(&target.address, target.port, wait).await),
    };
    Found { up, pinged }
}

/// What's known of one target.
#[derive(Clone, Copy, Debug)]
struct Known {
    /// The last answer (None: unknown).
    up: Option<bool>,
    /// The last answer that was up or down, for the next recheck.
    last: Option<bool>,
    /// Whether the address has ever answered a ping.
    answers_ping: bool,
    /// When it was last checked, and when last checked fully (a first check
    /// or Recheck All).
    at: Instant,
    full_at: Instant,
}

/// What the checks last found, and the checks under way.
pub(crate) struct Checks {
    known: Mutex<HashMap<Target, Known>>,
    /// One check under way per target and kind (a full one, for a first
    /// check or Recheck All, never stands in for a minute's gentle one or
    /// the other way round), which everyone asking waits on.
    under_way: Mutex<HashMap<(Target, bool), Arc<tokio::sync::OnceCell<Option<bool>>>>>,
    /// Checks under way at once, for everyone together.
    slots: tokio::sync::Semaphore,
}

impl Default for Checks {
    fn default() -> Self {
        Checks { known: Mutex::default(), under_way: Mutex::default(), slots: tokio::sync::Semaphore::new(AT_ONCE) }
    }
}

/// The server's one set of answers.
pub(crate) static CHECKS: LazyLock<Checks> = LazyLock::new(Checks::default);

/// How a target is to be checked now.
#[derive(Clone, Copy, PartialEq, Eq)]
enum How {
    Full,
    Recheck,
    /// Its port alone (the wait for a wake).
    Port,
}

impl Checks {
    /// Whether each of [hosts] (id and target) is up, None where that can't
    /// be told without a knock it shouldn't have. Only what hasn't been
    /// checked within [EVERY] is checked now ([asked], Recheck All: what
    /// hasn't been checked fully within [ASKED]), whoever asks; a check
    /// already under way for an address is waited on, not repeated.
    pub(crate) async fn all<N: Net>(&self, net: &N, hosts: &[(i64, Target)], asked: bool) -> HashMap<i64, Option<bool>> {
        let due: Vec<(Target, How)> = {
            let known = self.known.lock().unwrap();
            let mut seen = HashSet::new();
            hosts
                .iter()
                .map(|(_, t)| t)
                .filter(|t| seen.insert(*t))
                .filter_map(|t| match known.get(t) {
                    None => Some((t.clone(), How::Full)),
                    Some(k) if asked && k.full_at.elapsed() >= ASKED => Some((t.clone(), How::Full)),
                    Some(k) if k.at.elapsed() >= EVERY => Some((t.clone(), How::Recheck)),
                    Some(_) => None,
                })
                .collect()
        };
        futures_util::stream::iter(due)
            .map(|(t, how)| async move {
                self.run(net, &t, how, KNOCK).await;
            })
            .buffer_unordered(AT_ONCE)
            .collect::<Vec<()>>()
            .await;
        let mut known = self.known.lock().unwrap();
        let out = hosts.iter().filter_map(|(id, t)| Some((*id, known.get(t)?.up))).collect();
        known.retain(|_, k| k.at.elapsed() < FORGET);
        out
    }

    /// One host's port, knocked on now (the page waiting for it to wake),
    /// and kept for the dots, so the list doesn't say Offline of what just
    /// answered.
    pub(crate) async fn port<N: Net>(&self, net: &N, target: &Target, wait: Duration) -> bool {
        self.run(net, target, How::Port, wait).await == Some(true)
    }

    /// Checks [target] [how], or waits on the check of it already under way.
    async fn run<N: Net>(&self, net: &N, target: &Target, how: How, wait: Duration) -> Option<bool> {
        // The wait for a wake has its own question (the port, now): it
        // never stands in for a minute's check or waits on one.
        if how == How::Port {
            let _slot = self.slots.acquire().await;
            let up = net.knock(&target.address, target.port, wait).await;
            self.learn(target, Found { up: Some(up), pinged: None }, true);
            return Some(up);
        }
        let key = (target.clone(), how == How::Full);
        let cell = self.under_way.lock().unwrap().entry(key.clone()).or_default().clone();
        let up = *cell
            .get_or_init(|| async {
                let _slot = self.slots.acquire().await;
                let (answers_ping, last) = self.known.lock().unwrap().get(target).map_or((false, None), |k| (k.answers_ping, k.last));
                let found = match how {
                    How::Recheck => recheck(net, target, answers_ping, last, wait).await,
                    _ => check(net, target, wait).await,
                };
                self.learn(target, found, how == How::Full);
                found.up
            })
            .await;
        let mut under_way = self.under_way.lock().unwrap();
        if under_way.get(&key).is_some_and(|c| Arc::ptr_eq(c, &cell)) {
            under_way.remove(&key);
        }
        up
    }

    fn learn(&self, target: &Target, found: Found, full: bool) {
        let now = Instant::now();
        let mut known = self.known.lock().unwrap();
        let before = known.get(target).copied();
        known.insert(
            target.clone(),
            Known {
                up: found.up,
                last: found.up.or(before.and_then(|k| k.last)),
                answers_ping: found.pinged == Some(true) || before.is_some_and(|k| k.answers_ping),
                at: now,
                full_at: if full { now } else { before.map_or(now, |k| k.full_at) },
            },
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    /// A network that answers as told and counts what was sent.
    #[derive(Default)]
    struct Fake {
        pings: Mutex<Option<bool>>,
        open: std::sync::atomic::AtomicBool,
        pinged: AtomicUsize,
        knocked: AtomicUsize,
        /// How long each knock takes.
        slow: Duration,
        /// The most checks under way together.
        together: AtomicUsize,
        most: AtomicUsize,
    }

    impl Fake {
        fn new(pings: Option<bool>, open: bool) -> Fake {
            Fake { pings: Mutex::new(pings), open: open.into(), ..Fake::default() }
        }
        fn set(&self, pings: Option<bool>, open: bool) {
            *self.pings.lock().unwrap() = pings;
            self.open.store(open, Ordering::SeqCst);
        }
        fn sent(&self) -> (usize, usize) {
            (self.pinged.load(Ordering::SeqCst), self.knocked.load(Ordering::SeqCst))
        }
    }

    impl Net for Fake {
        async fn ping(&self, _: &str) -> Option<bool> {
            self.pinged.fetch_add(1, Ordering::SeqCst);
            *self.pings.lock().unwrap()
        }
        async fn knock(&self, _: &str, _: u16, _: Duration) -> bool {
            self.knocked.fetch_add(1, Ordering::SeqCst);
            let now = self.together.fetch_add(1, Ordering::SeqCst) + 1;
            self.most.fetch_max(now, Ordering::SeqCst);
            tokio::time::sleep(self.slow).await;
            self.together.fetch_sub(1, Ordering::SeqCst);
            self.open.load(Ordering::SeqCst)
        }
    }

    fn target(protocol: &str, os: Option<&str>, n: u8) -> Target {
        Target::of(protocol, &format!("192.0.2.{n}"), 3389, &serde_json::json!({ "os": os.map(|id| serde_json::json!({ "id": id })) })).unwrap()
    }

    fn doc() -> Value {
        serde_json::from_str(include_str!("../../../../design/host-probe.json")).unwrap()
    }

    #[test]
    fn pings_first_as_the_app_does() {
        let doc = doc();
        let cases = doc["pings_first"].as_array().unwrap();
        assert!(cases.len() >= 5);
        for c in cases {
            assert_eq!(pings_first(c["protocol"].as_str().unwrap(), c["os"].as_str()), c["expect"].as_bool().unwrap(), "{}", c["name"]);
        }
    }

    #[test]
    fn rechecks_as_the_app_does() {
        let doc = doc();
        let cases = doc["rechecks"].as_array().unwrap();
        assert!(cases.len() >= 10);
        for c in cases {
            let want = match c["expect"].as_str().unwrap() {
                "up" => Step::Up,
                "down" => Step::Down,
                "unknown" => Step::Unknown,
                "knock" => Step::Knock,
                other => panic!("{other}"),
            };
            let got = recheck_step(c["pings_first"].as_bool().unwrap(), c["ping"].as_bool(), c["answers_ping"].as_bool().unwrap(), c["last"].as_bool());
            assert_eq!(got, want, "{}", c["name"]);
        }
    }

    #[test]
    fn nothing_ping_could_read_as_an_option() {
        assert!(Target::of("rdp", "-f", 3389, &Value::Null).is_none());
        assert!(Target::of("rdp", " ", 3389, &Value::Null).is_none());
        assert!(Target::of("rdp", "192.0.2.1", 70000, &Value::Null).is_none());
        assert_eq!(Target::of("ssh", " 192.0.2.1 ", 22, &Value::Null).unwrap().address, "192.0.2.1");
    }

    #[test]
    fn ping_waits_a_second_on_this_system() {
        let args = ping_args("192.0.2.1");
        assert_eq!(args.last().unwrap(), "192.0.2.1");
        if cfg!(target_os = "linux") {
            assert_eq!(args[..4], ["-c", "1", "-W", "1"]);
        }
        assert!(ping_cannot_run("ping: socktype: SOCK_RAW\nping: socket: Operation not permitted"));
        assert!(!ping_cannot_run("ping: desk.example: Name or service not known"));
    }

    #[tokio::test]
    async fn a_linux_desktop_that_answers_ping_is_never_knocked_on() {
        let net = Fake::new(Some(true), true);
        assert_eq!(check(&net, &target("rdp", Some("arch"), 1), KNOCK).await.up, Some(true));
        assert_eq!(check(&net, &target("vnc", None, 1), KNOCK).await.up, Some(true));
        assert_eq!(net.sent(), (2, 0));
    }

    #[tokio::test]
    async fn first_check_no_reply_or_no_ping_here_and_the_port_decides() {
        for pings in [Some(false), None] {
            let net = Fake::new(pings, true);
            assert_eq!(check(&net, &target("rdp", Some("arch"), 1), KNOCK).await.up, Some(true));
            assert_eq!(net.sent().1, 1);
            let shut = Fake::new(pings, false);
            assert_eq!(check(&shut, &target("rdp", Some("arch"), 1), KNOCK).await.up, Some(false));
        }
    }

    #[tokio::test]
    async fn first_check_windows_and_ssh_go_by_their_port() {
        let net = Fake::new(Some(true), false);
        // Ping answers, the port doesn't: not up, as a session would find.
        let found = check(&net, &target("rdp", Some("windows"), 1), KNOCK).await;
        assert_eq!(found, Found { up: Some(false), pinged: Some(true) });
        assert_eq!(check(&net, &target("ssh", Some("arch"), 1), KNOCK).await.up, Some(false));
        assert_eq!(net.sent().1, 2);
    }

    #[tokio::test(start_paused = true)]
    async fn ssh_is_knocked_once_then_pinged_each_minute() {
        let checks = Checks::default();
        let net = Fake::new(Some(true), true);
        let hosts = vec![(1, target("ssh", None, 1))];
        assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, Some(true))]));
        assert_eq!(net.sent(), (1, 1));
        // Ten minutes of rechecks: a ping a minute, never a knock.
        for _ in 0..10 {
            tokio::time::advance(Duration::from_secs(60)).await;
            assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, Some(true))]));
        }
        assert_eq!(net.sent(), (11, 1));
        // It goes to sleep: no reply from an address that answers ping.
        net.set(Some(false), false);
        tokio::time::advance(Duration::from_secs(60)).await;
        assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, Some(false))]));
        assert_eq!(net.sent(), (12, 1));
        // It wakes: the reply, then its port confirms it, once.
        net.set(Some(true), true);
        tokio::time::advance(Duration::from_secs(60)).await;
        assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, Some(true))]));
        tokio::time::advance(Duration::from_secs(60)).await;
        checks.all(&net, &hosts, false).await;
        assert_eq!(net.sent(), (14, 2));
    }

    #[tokio::test(start_paused = true)]
    async fn where_this_cant_ping_a_desktop_is_unknown_between_checks_not_knocked() {
        let checks = Checks::default();
        let net = Fake::new(None, true);
        let hosts = vec![(1, target("rdp", Some("arch"), 1)), (2, target("ssh", None, 2))];
        // First check: the ports decide.
        assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, Some(true)), (2, Some(true))]));
        assert_eq!(net.sent().1, 2);
        tokio::time::advance(Duration::from_secs(60)).await;
        // The desktop: unknown rather than a knock (a session in its tray
        // each minute); SSH: its port, as nothing else can tell.
        assert_eq!(checks.all(&net, &hosts, false).await, HashMap::from([(1, None), (2, Some(true))]));
        assert_eq!(net.sent().1, 3);
        // Recheck All asks it properly.
        assert_eq!(checks.all(&net, &hosts, true).await[&1], Some(true));
    }

    #[tokio::test(start_paused = true)]
    async fn once_per_interval_for_everyone_however_many_tabs_and_people_ask() {
        let checks = Checks::default();
        let net = Fake { slow: Duration::from_millis(200), ..Fake::new(Some(false), true) };
        let hosts = vec![(1, target("ssh", None, 1)), (2, target("rdp", Some("windows"), 2)), (3, target("ssh", None, 1))];
        // Two people's tabs at the same moment: one check per address, and
        // both get its answers (hosts 1 and 3 are one address and port).
        let (a, b) = tokio::join!(checks.all(&net, &hosts, false), checks.all(&net, &hosts[..1], false));
        assert_eq!(a, HashMap::from([(1, Some(true)), (2, Some(true)), (3, Some(true))]));
        assert_eq!(b, HashMap::from([(1, Some(true))]));
        assert_eq!(net.sent().1, 2);
        // Half a minute later, anyone: the same answers, nothing sent.
        tokio::time::advance(Duration::from_secs(30)).await;
        checks.all(&net, &hosts, false).await;
        assert_eq!(net.sent().1, 2);
        // The next minute: checked again, once (these never answer ping, so
        // their ports decide).
        tokio::time::advance(Duration::from_secs(30)).await;
        tokio::join!(checks.all(&net, &hosts, false), checks.all(&net, &hosts, false));
        assert_eq!(net.sent().1, 4);
        // Recheck All: at most once per address in fifteen seconds, whoever
        // presses it.
        tokio::time::advance(Duration::from_secs(10)).await;
        let (_, _) = tokio::join!(checks.all(&net, &hosts, true), checks.all(&net, &hosts, true));
        assert_eq!(net.sent().1, 6);
        tokio::time::advance(Duration::from_secs(5)).await;
        checks.all(&net, &hosts, true).await;
        assert_eq!(net.sent().1, 6);
        tokio::time::advance(Duration::from_secs(10)).await;
        checks.all(&net, &hosts, true).await;
        assert_eq!(net.sent().1, 8);
        // A host whose address was edited is a new question at once.
        let moved = vec![(1, target("ssh", None, 9))];
        assert_eq!(checks.all(&net, &moved, false).await, HashMap::from([(1, Some(true))]));
        assert_eq!(net.sent().1, 9);
        assert!(checks.under_way.lock().unwrap().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn a_long_list_is_all_checked_many_at_a_time_and_quickly() {
        let checks = Checks::default();
        let net = Fake { slow: Duration::from_millis(1500), ..Fake::new(Some(false), false) };
        // Two hundred asleep hosts, each knock its full wait.
        let hosts: Vec<(i64, Target)> = (0..450).map(|i| (i, Target { address: format!("192.0.2.{}", i % 250), port: 1000 + i as u16, pings_first: false })).collect();
        let started = Instant::now();
        let found = checks.all(&net, &hosts, false).await;
        assert_eq!(found.len(), 450);
        assert!(found.values().all(|up| *up == Some(false)));
        assert_eq!(net.most.load(Ordering::SeqCst), AT_ONCE);
        assert!(started.elapsed() <= Duration::from_secs(12), "{:?}", started.elapsed());
    }

    #[tokio::test(start_paused = true)]
    async fn recheck_all_checks_fully_even_while_a_gentle_check_is_under_way() {
        let checks = Checks::default();
        // Where this can't ping, a desktop's gentle recheck says unknown;
        // Recheck All at the same moment must still ask its port.
        let net = Fake { slow: Duration::from_millis(500), ..Fake::new(None, true) };
        let hosts = vec![(1, target("rdp", Some("arch"), 1))];
        checks.all(&net, &hosts, false).await;
        tokio::time::advance(Duration::from_secs(60)).await;
        let (gentle, full) = tokio::join!(checks.all(&net, &hosts, false), checks.all(&net, &hosts, true));
        assert_eq!(full, HashMap::from([(1, Some(true))]));
        assert!(gentle[&1].is_none() || gentle[&1] == Some(true));
        assert_eq!(net.sent().1, 2);
    }

    #[tokio::test(start_paused = true)]
    async fn the_wait_for_a_wake_knocks_its_port_even_when_ping_answers() {
        let checks = Checks::default();
        // A Linux desktop answering ping seconds before its desktop listens.
        let t = target("rdp", Some("arch"), 1);
        let waking = Fake::new(Some(true), false);
        assert!(!checks.port(&waking, &t, KNOCK).await);
        assert_eq!(waking.sent(), (0, 1));
        let up = Fake::new(Some(true), true);
        assert!(checks.port(&up, &t, KNOCK).await);
        // The list, asked right after: up, with nothing more sent.
        assert_eq!(checks.all(&up, &[(1, t)], false).await, HashMap::from([(1, Some(true))]));
        assert_eq!(up.sent(), (0, 1));
    }
}
