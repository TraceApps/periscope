//! Whether saved hosts answer, for the status dots on Computers (and Files
//! and the command bar) and for the page waiting on a wake.
//!
//! The rule is the app's (lib/features/hosts/data/reachability_probe.dart;
//! the cases both run are `pings_first` in design/host-probe.json): a host is
//! up when the port it's opened with takes a connection from here, which is
//! where its session will come from. Except a remote desktop that isn't
//! Windows: KDE's RDP server (and other Linux ones) starts a screen-sharing
//! session for anything that connects, so a status check fills the desktop's
//! tray with sessions nobody opened. Those are pinged first and only knocked
//! on when the ping goes unanswered (asleep, where the knock reaches nothing
//! anyway, or a firewall that drops ping).
//!
//! And gently: each address is checked once per [EVERY] however many tabs,
//! pages and people ask, one round at a time per person, a few at a time.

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
/// it, so each of a person's tabs asking in its own minute is one check.
pub(crate) const EVERY: Duration = Duration::from_secs(50);
/// How long it stands against Recheck All (two tabs, or two presses).
const ASKED: Duration = Duration::from_secs(5);
/// Answers nobody has asked about for this long are forgotten.
const FORGET: Duration = Duration::from_secs(600);
/// Checks under way at once in one round: a long list doesn't open hundreds
/// of connections together (some home routers take that badly), and none is
/// left out.
const AT_ONCE: usize = 16;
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

impl Net for Real {
    /// One ping with the system's own `ping`, as the app's `pingOnce`: it
    /// needs no privileges of the server's.
    async fn ping(&self, address: &str) -> Option<bool> {
        let run = tokio::process::Command::new("ping")
            .args(["-c", "1", "-W", "1", address])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .kill_on_drop(true)
            .status();
        match tokio::time::timeout(Duration::from_secs(3), run).await {
            // 0: a reply. 1: none. Anything else: it couldn't ping at all
            // (not permitted in this container, a name that doesn't resolve).
            Ok(Ok(status)) => match status.code() {
                Some(0) => Some(true),
                Some(1) => Some(false),
                _ => None,
            },
            Ok(Err(_)) => None,
            Err(_) => Some(false),
        }
    }

    async fn knock(&self, address: &str, port: u16, wait: Duration) -> bool {
        matches!(tokio::time::timeout(wait, tokio::net::TcpStream::connect((address, port))).await, Ok(Ok(_)))
    }
}

/// Whether [target] is up: a ping's reply where it's pinged first, its port
/// otherwise (and when the ping wasn't answered or couldn't be sent).
pub(crate) async fn check<N: Net>(net: &N, target: &Target, wait: Duration) -> bool {
    if target.pings_first && net.ping(&target.address).await == Some(true) {
        return true;
    }
    net.knock(&target.address, target.port, wait).await
}

/// What the checks last found, and whose round is under way.
#[derive(Default)]
pub(crate) struct Checks {
    known: Mutex<HashMap<Target, (bool, Instant)>>,
    turns: Mutex<HashMap<i64, Arc<tokio::sync::Mutex<()>>>>,
}

/// The server's one set of answers.
pub(crate) static CHECKS: LazyLock<Checks> = LazyLock::new(Checks::default);

impl Checks {
    /// Whether each of [person]'s [hosts] (id and target) is up. Only what
    /// hasn't been checked within [EVERY] is checked now (within a few
    /// seconds when [asked]: Recheck All); a second tab asking meanwhile
    /// waits for the first's round and reads its answers.
    pub(crate) async fn all<N: Net>(&self, net: &N, person: i64, hosts: &[(i64, Target)], asked: bool) -> HashMap<i64, bool> {
        let turn = self.turns.lock().unwrap().entry(person).or_default().clone();
        let _mine = turn.clone().lock_owned().await;
        let stands = if asked { ASKED } else { EVERY };
        let due: Vec<Target> = {
            let known = self.known.lock().unwrap();
            let mut seen = HashSet::new();
            hosts
                .iter()
                .map(|(_, t)| t)
                .filter(|t| known.get(*t).is_none_or(|(_, at)| at.elapsed() >= stands))
                .filter(|t| seen.insert(*t))
                .cloned()
                .collect()
        };
        let found: Vec<(Target, bool)> = futures_util::stream::iter(due)
            .map(|t| async move {
                let up = check(net, &t, KNOCK).await;
                (t, up)
            })
            .buffer_unordered(AT_ONCE)
            .collect()
            .await;
        let mut known = self.known.lock().unwrap();
        let now = Instant::now();
        for (t, up) in found {
            known.insert(t, (up, now));
        }
        let out = hosts.iter().filter_map(|(id, t)| Some((*id, known.get(t)?.0))).collect();
        known.retain(|_, (_, at)| at.elapsed() < FORGET);
        drop(known);
        // Nobody waiting behind this round: its turn isn't kept.
        drop(_mine);
        drop(turn);
        self.turns.lock().unwrap().retain(|_, turn| Arc::strong_count(turn) > 1);
        out
    }

    /// One host, checked now (the page waiting for it to wake), and kept
    /// for the dots, so the list doesn't say Offline of what just answered.
    pub(crate) async fn one<N: Net>(&self, net: &N, target: &Target, wait: Duration) -> bool {
        let up = check(net, target, wait).await;
        self.known.lock().unwrap().insert(target.clone(), (up, Instant::now()));
        up
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    /// A network that answers as told and counts what was sent.
    #[derive(Default)]
    struct Fake {
        pings: Option<bool>,
        open: bool,
        pinged: AtomicUsize,
        knocked: AtomicUsize,
        /// How long each knock takes.
        slow: Duration,
        /// The most knocks under way together.
        together: AtomicUsize,
        most: AtomicUsize,
    }

    impl Net for Fake {
        async fn ping(&self, _: &str) -> Option<bool> {
            self.pinged.fetch_add(1, Ordering::SeqCst);
            self.pings
        }
        async fn knock(&self, _: &str, _: u16, _: Duration) -> bool {
            self.knocked.fetch_add(1, Ordering::SeqCst);
            let now = self.together.fetch_add(1, Ordering::SeqCst) + 1;
            self.most.fetch_max(now, Ordering::SeqCst);
            tokio::time::sleep(self.slow).await;
            self.together.fetch_sub(1, Ordering::SeqCst);
            self.open
        }
    }

    fn target(protocol: &str, os: Option<&str>, n: u8) -> Target {
        Target::of(protocol, &format!("192.0.2.{n}"), 3389, &serde_json::json!({ "os": os.map(|id| serde_json::json!({ "id": id })) })).unwrap()
    }

    #[test]
    fn pings_first_as_the_app_does() {
        let doc: Value = serde_json::from_str(include_str!("../../../../design/host-probe.json")).unwrap();
        let cases = doc["pings_first"].as_array().unwrap();
        assert!(cases.len() >= 5);
        for c in cases {
            assert_eq!(pings_first(c["protocol"].as_str().unwrap(), c["os"].as_str()), c["expect"].as_bool().unwrap(), "{}", c["name"]);
        }
    }

    #[test]
    fn nothing_ping_could_read_as_an_option() {
        assert!(Target::of("rdp", "-f", 3389, &Value::Null).is_none());
        assert!(Target::of("rdp", " ", 3389, &Value::Null).is_none());
        assert!(Target::of("rdp", "192.0.2.1", 70000, &Value::Null).is_none());
        assert_eq!(Target::of("ssh", " 192.0.2.1 ", 22, &Value::Null).unwrap().address, "192.0.2.1");
    }

    #[tokio::test]
    async fn a_linux_desktop_that_answers_ping_is_never_knocked_on() {
        let net = Fake { pings: Some(true), open: true, ..Fake::default() };
        assert!(check(&net, &target("rdp", Some("arch"), 1), KNOCK).await);
        assert!(check(&net, &target("vnc", None, 1), KNOCK).await);
        assert_eq!((net.pinged.load(Ordering::SeqCst), net.knocked.load(Ordering::SeqCst)), (2, 0));
    }

    #[tokio::test]
    async fn no_reply_or_no_ping_here_and_the_port_decides() {
        for pings in [Some(false), None] {
            let net = Fake { pings, open: true, ..Fake::default() };
            assert!(check(&net, &target("rdp", Some("arch"), 1), KNOCK).await);
            assert_eq!(net.knocked.load(Ordering::SeqCst), 1);
            let shut = Fake { pings, open: false, ..Fake::default() };
            assert!(!check(&shut, &target("rdp", Some("arch"), 1), KNOCK).await);
        }
    }

    #[tokio::test]
    async fn windows_and_ssh_are_knocked_on_without_a_ping() {
        let net = Fake { pings: Some(true), open: false, ..Fake::default() };
        // Ping answers, the port doesn't: not up, as a session would find.
        assert!(!check(&net, &target("rdp", Some("windows"), 1), KNOCK).await);
        assert!(!check(&net, &target("ssh", Some("arch"), 1), KNOCK).await);
        assert_eq!((net.pinged.load(Ordering::SeqCst), net.knocked.load(Ordering::SeqCst)), (0, 2));
    }

    #[tokio::test(start_paused = true)]
    async fn once_per_interval_however_many_tabs_ask() {
        let checks = Checks::default();
        let net = Fake { open: true, slow: Duration::from_millis(200), ..Fake::default() };
        let hosts = vec![(1, target("ssh", None, 1)), (2, target("rdp", Some("windows"), 2)), (3, target("ssh", None, 1))];
        // Two tabs at the same moment: one round, and both get its answers
        // (hosts 1 and 3 are one address and port: one knock).
        let (a, b) = tokio::join!(checks.all(&net, 7, &hosts, false), checks.all(&net, 7, &hosts, false));
        assert_eq!(a, HashMap::from([(1, true), (2, true), (3, true)]));
        assert_eq!(a, b);
        assert_eq!(net.knocked.load(Ordering::SeqCst), 2);
        // A tab asking half a minute later, the command bar, another person
        // the host is shared with: the same answers, nothing sent.
        tokio::time::advance(Duration::from_secs(30)).await;
        checks.all(&net, 7, &hosts, false).await;
        checks.all(&net, 8, &hosts[..1], false).await;
        assert_eq!(net.knocked.load(Ordering::SeqCst), 2);
        // The next minute: checked again, once.
        tokio::time::advance(Duration::from_secs(30)).await;
        tokio::join!(checks.all(&net, 7, &hosts, false), checks.all(&net, 7, &hosts, false));
        assert_eq!(net.knocked.load(Ordering::SeqCst), 4);
        // Recheck All asks now, but two presses (or tabs) are one check.
        tokio::time::advance(Duration::from_secs(10)).await;
        checks.all(&net, 7, &hosts, true).await;
        checks.all(&net, 7, &hosts, true).await;
        assert_eq!(net.knocked.load(Ordering::SeqCst), 6);
        // A host whose address was edited is a new question at once.
        let moved = vec![(1, target("ssh", None, 9))];
        assert_eq!(checks.all(&net, 7, &moved, false).await, HashMap::from([(1, true)]));
        assert_eq!(net.knocked.load(Ordering::SeqCst), 7);
        assert!(checks.turns.lock().unwrap().is_empty());
    }

    #[tokio::test(start_paused = true)]
    async fn a_long_list_is_all_checked_a_few_at_a_time() {
        let checks = Checks::default();
        let net = Fake { open: true, slow: Duration::from_millis(100), ..Fake::default() };
        // More than the 200 the list used to stop at.
        let hosts: Vec<(i64, Target)> = (0..450).map(|i| (i, Target { address: format!("192.0.2.{}", i % 250), port: 1000 + i as u16, pings_first: false })).collect();
        let found = checks.all(&net, 1, &hosts, false).await;
        assert_eq!(found.len(), 450);
        assert!(found.values().all(|up| *up));
        assert_eq!(net.most.load(Ordering::SeqCst), AT_ONCE);
    }

    #[tokio::test(start_paused = true)]
    async fn a_host_that_just_woke_is_up_on_the_list_too() {
        let checks = Checks::default();
        let t = target("ssh", None, 1);
        let asleep = Fake { open: false, ..Fake::default() };
        assert_eq!(checks.all(&asleep, 1, &[(1, t.clone())], false).await, HashMap::from([(1, false)]));
        let awake = Fake { open: true, ..Fake::default() };
        assert!(checks.one(&awake, &t, KNOCK).await);
        // The list, asked right after: up, with nothing more sent.
        assert_eq!(checks.all(&awake, 1, &[(1, t)], false).await, HashMap::from([(1, true)]));
        assert_eq!(awake.knocked.load(Ordering::SeqCst), 1);
    }
}
