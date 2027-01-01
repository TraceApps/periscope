//! Periscope Server: joining one with an install link, and staying
//! connected to it so it knows this computer is on, what it is, and who's
//! watching (see the server's agents.rs); and through that, taking the
//! connections the server hands over, from anywhere.
//!
//! Joining keeps the server's address, this computer's number there and
//! the secret it signs in with, in `server.json` in the agent's config
//! folder, readable only by this user.

use std::io::ErrorKind;
use std::net::TcpStream;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use anyhow::{Context, Result, bail};
use periscope_stream::identity::Identity;
use periscope_stream::wire::About;
use serde::{Deserialize, Serialize};
use serde_json::json;
use tungstenite::client::IntoClientRequest as _;
use tungstenite::stream::MaybeTlsStream;
use tungstenite::{Message, WebSocket};

use crate::access;
use crate::joining::Vouched;
use crate::serve::Door;
use crate::settings::Status;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Enrollment {
    /// The server, as its install link named it: "https://remote.example.com".
    pub url: String,
    pub device: i64,
    pub secret: String,
    /// Who made the link: for a help session, who's helping.
    #[serde(default, skip_serializing)]
    pub helper: Option<String>,
}

pub fn path() -> std::path::PathBuf {
    access::dir().join("server.json")
}

pub fn load() -> Option<Enrollment> {
    serde_json::from_str(&std::fs::read_to_string(path()).ok()?).ok()
}

/// Set when the server says to end the current session; the stream loop
/// takes it (see serve.rs).
pub static DISCONNECT: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// One person's session to end (Together: the server's Remove, or their
/// access taken away), by the name they connected as.
static END_FOR: std::sync::Mutex<Vec<String>> = std::sync::Mutex::new(Vec::new());

/// Those whose sessions the server ended, taken.
pub fn take_end_for() -> Vec<String> {
    std::mem::take(&mut *END_FOR.lock().unwrap())
}

fn save(e: &Enrollment) -> Result<()> {
    crate::os::write_private(&path(), serde_json::to_string_pretty(e)?.as_bytes())
}

/// Joins the server an install link belongs to ("https://host/join/TOKEN"),
/// for good: kept, so the agent connects to it from now on.
pub fn join(link: &str, identity: &Identity, about: &About) -> Result<Enrollment> {
    // What it can do from the start, not only once its first hello comes
    // (Run Command would say Update the Agent until then).
    let about = fresh(about, false);
    let enrollment = enroll(link, identity, &about)?;
    save(&enrollment)?;
    Ok(enrollment)
}

/// Joins with a link, keeping nothing (a help session's, which is over
/// when this program is).
pub fn enroll(link: &str, identity: &Identity, about: &About) -> Result<Enrollment> {
    let (url, token) = link
        .trim()
        .trim_end_matches('/')
        .rsplit_once("/join/")
        .context("that isn't an install link (it looks like https://server/join/ABCDE-12345)")?;
    let name = about.host.clone().unwrap_or_else(|| "This computer".to_owned());
    // Proof the identity is this computer's own (the link and the time,
    // signed with its key): a server this computer is on already takes the
    // join as the same computer only with it, since a fingerprint is no
    // secret. A server from before it asked ignores it.
    let at = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0);
    let response = ureq::post(&format!("{url}/api/enroll"))
        .config()
        .http_status_as_error(false)
        // An address that takes the connection and says nothing must not
        // hang the installer.
        .timeout_global(Some(Duration::from_secs(30)))
        .build()
        .send_json(json!({
            "token": token,
            "fingerprint": identity.fingerprint(),
            "name": name,
            "about": about,
            "proof": identity.rejoin_proof(token, at),
        }))
        .with_context(|| format!("couldn't reach {url}"))?;
    let status = response.status();
    let body: serde_json::Value = response.into_body().read_json().unwrap_or_default();
    if !status.is_success() {
        bail!("{}", body["error"].as_str().unwrap_or("the server refused"));
    }
    let enrollment = Enrollment {
        url: url.to_owned(),
        device: body["device"].as_i64().context("the server's answer has no device")?,
        secret: body["secret"].as_str().context("the server's answer has no secret")?.to_owned(),
        helper: body["owner"].as_str().map(str::to_owned),
    };
    Ok(enrollment)
}

/// Stays connected to the server for as long as the agent runs, coming
/// back after it (or the network) goes away, a little later each time.
///
/// A help session's ([help]) always has whoever connects asked about at
/// the computer, and ends the program when the server ends the session.
pub fn start(enrollment: Enrollment, about: About, status: Arc<Mutex<Status>>, door: Arc<Door>, help: bool) {
    // Which build this is, for the hello: worked out beside the connection,
    // never in its way (see until_known).
    crate::update::check_build();
    let _ = std::thread::Builder::new().name("server".into()).spawn(move || {
        let mut retry = Retry::default();
        loop {
            // AGENT_TEST_PANIC=1, for testing what a panic here leads to
            // (test builds only).
            #[cfg(debug_assertions)]
            if std::env::var_os("AGENT_TEST_PANIC").is_some() {
                std::thread::sleep(Duration::from_secs(2));
                panic!("AGENT_TEST_PANIC");
            }
            let began = awake_time();
            let result = run(&enrollment, &about, &status, &door, help);
            // A connection that held a good while (awake), or that the
            // computer's sleep ended: the computer slept or the network
            // changed, and it's tried again every second for a while (the
            // network comes back a few seconds after waking), not after the
            // waits grown by failures long ago. One dropped soon after (a
            // proxy that lets no pings through, say) waits longer each
            // time, as a failure does.
            let slept = result.as_ref().is_err_and(|e| e.to_string().contains(SLEPT));
            if slept || awake_time().saturating_sub(began) > Duration::from_secs(300) {
                retry.dropped(awake_time());
            }
            // Not reached (from the start too, before ever connecting).
            if result.is_err() {
                status.lock().unwrap().server = Some(false);
            }
            match result {
                Ok(()) => retry.dropped(awake_time()),
                Err(e) if help && answered(&e, 401) => {
                    // Ended there (End Help Session, or gone too long): its
                    // report still goes, by this computer's secret.
                    crate::session_report::send(&enrollment, Duration::from_secs(10));
                    println!("The help session is over. You can close this window.");
                    crate::logs::exit(0);
                }
                // Removed there, and to be uninstalled when it next came.
                Err(e) if !help && answered(&e, 410) => {
                    logln!("{} removed this computer, and asks it to uninstall", enrollment.url);
                    crate::uninstall::uninstall(true, crate::uninstall::By::Server);
                    crate::logs::exit(0);
                }
                Err(e) if answered(&e, 401) => {
                    logln!(
                        "{} doesn't know this computer any more (removed there?); not connecting again",
                        enrollment.url
                    );
                    // Nothing would send what it recorded (recording.rs).
                    crate::recording::left();
                    return;
                }
                Err(e) => logln!("server: {e:#}"),
            }
            std::thread::sleep(retry.next(awake_time()));
        }
    });
}

/// Whether the server answered the connection with [status]: only its
/// answer, never a number in its address ("https://host:8410" timing out
/// mustn't read as removed, and uninstall).
fn answered(e: &anyhow::Error, status: u16) -> bool {
    e.to_string() == format!("the server answered {status}")
}

/// The waits between tries at the server: a second at first, twice as long
/// after each failure up to a minute, except for half a minute after a
/// connection that held drops (the computer woke, the network changed),
/// when it's tried every second.
#[derive(Debug)]
struct Retry {
    wait: Duration,
    quick_until: Duration,
}

impl Default for Retry {
    fn default() -> Self {
        Self { wait: Duration::from_secs(1), quick_until: Duration::ZERO }
    }
}

/// How long after a connection drops it's tried every second.
const QUICK_FOR: Duration = Duration::from_secs(30);

impl Retry {
    /// A connection that held dropped, at [now] (an [awake_time]).
    fn dropped(&mut self, now: Duration) {
        self.wait = Duration::from_secs(1);
        self.quick_until = now + QUICK_FOR;
    }

    /// How long to wait before the next try, at [now].
    fn next(&mut self, now: Duration) -> Duration {
        if now < self.quick_until {
            return Duration::from_secs(1);
        }
        let wait = self.wait;
        self.wait = (self.wait * 2).min(Duration::from_secs(60));
        wait
    }
}

/// One connection, until it drops.
/// How this agent runs, for the computer's page: "service" (for the whole
/// computer, from startup, reaching the sign-in and lock screens and admin
/// prompts), "person" (installed for whoever is signed in, which can't), or
/// "help" (a help session, gone when it ends).
pub fn runs_as(help: bool) -> &'static str {
    if help {
        return "help";
    }
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        return "service";
    }
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        return "service";
    }
    "person"
}

fn run(e: &Enrollment, about: &About, status: &Arc<Mutex<Status>>, door: &Arc<Door>, help: bool) -> Result<()> {
    let ws_url = format!("{}/api/agent", e.url.replacen("http", "ws", 1));
    let mut request = ws_url.into_client_request()?;
    request
        .headers_mut()
        .insert("Authorization", format!("Bearer {}.{}", e.device, e.secret).parse()?);
    let mut ws = open(&e.url, request, CONNECT_WITHIN)?;
    logln!("connected to {}", e.url);
    // Answers worked out for the connection before are for offers this
    // one never had: not sent here.
    new_connection();
    // Never forwarded to (forward.rs): a connection from this computer
    // would reach the server as one it knows.
    crate::forward::set_server(&e.url);
    // Small messages (pings, status, input) go out at once, not held by Nagle:
    // a round trip over this connection stays the network's own.
    no_delay(&mut ws);
    status.lock().unwrap().server = Some(true);
    // Not connected once this returns, however it does.
    struct Dropped<'a>(&'a Arc<Mutex<Status>>);
    impl Drop for Dropped<'_> {
        fn drop(&mut self) {
            self.0.lock().unwrap().server = Some(false);
        }
    }
    let _dropped = Dropped(status);
    // The web file browser's transfers end with this connection: the server
    // can't reach them once it's gone (its cancel goes nowhere), so a file
    // half written goes and the tray's Stop with it.
    struct EndFiles;
    impl Drop for EndFiles {
        fn drop(&mut self) {
            end_files();
        }
    }
    let _end_files = EndFiles;
    // A write held up as long as the server may stay silent: the connection is gone.
    write_timeout(&mut ws, SILENT_FOR);
    // Someone connecting the moment this is back (Restart and Reconnect,
    // Wake and Connect, a viewer trying again) is answered now, not once
    // the hello can say which build this is.
    read_timeout(&mut ws, Duration::from_millis(100));
    let Some(build) = until_known(&mut ws, crate::update::build_known, take_answers, |text| handle(text, door, e, status, about, help))? else {
        return Ok(());
    };
    let agent = json!({ "version": env!("CARGO_PKG_VERSION"), "build": build, "reports_update": true, "probe": true, "power": !help, "runs_as": runs_as(help),
        // A help session sends its part of the Session Report as it ends.
        "report": help,
        // It records its sessions when the server says to (recording.rs);
        // never a help session.
        "record": !help,
        // Which start of the computer this is (Restart and Reconnect waits
        // for a new one), whether it's Safe Mode, and whether Restart in
        // Safe Mode can be asked (boot.rs).
        "boot": crate::boot::id(), "safe_mode": crate::boot::safe_mode(), "safe_boot": crate::boot::can_restart_safe(help) });
    // What can be done here, as it is now: a controller driver installed
    // since this started shows on the computer's page from the next hello.
    ws.send(Message::text(
        json!({ "type": "hello", "about": fresh(about, help), "agent": agent, "machine": crate::machine::machine() }).to_string(),
    ))?;
    // Where installing controller support has got to, said as it changes;
    // once it's done, what this computer can do, again.
    // One under way is said again on connecting (the server forgot it).
    let mut told_controllers = match crate::controller_support::progress() {
        p if matches!(p.state, "" | "done" | "failed") => p.revision,
        _ => u64::MAX,
    };
    // And the virtual display driver, as controller support.
    let mut told_displays = match crate::display_support::progress() {
        p if matches!(p.state, "" | "done" | "failed") => p.revision,
        _ => u64::MAX,
    };
    let mut told: Option<(Option<String>, Vec<(String, bool)>)> = None;
    let mut told_upgrade = crate::upgrade::progress().revision;
    // Detailed logging as last said, so the server's page shows it as it
    // is (it may be turned on here, too).
    let mut told_diagnostics: Option<(u64, bool)> = None;
    // Where an update has got to, said as it changes.
    let mut told_update = 0u64;
    // The computer's page on the server, kept current (the disks fill, the
    // addresses change): every ten minutes.
    let mut described = std::time::Instant::now();
    // When anything last came from the server (it pings every 30 s), and
    // when this last pinged it: a connection that died without a word (the
    // computer slept, and the server let it go meanwhile) is noticed and
    // made again, instead of the computer showing offline there until the
    // next thing sent fails.
    let mut heard = std::time::Instant::now();
    let mut pinged = std::time::Instant::now();
    let mut clock = (std::time::SystemTime::now(), awake_time());
    loop {
        if slept(clock.0, clock.1) {
            anyhow::bail!("{SLEPT}: connecting again");
        }
        clock = (std::time::SystemTime::now(), awake_time());
        if pinged.elapsed() > PING_EVERY {
            ws.send(Message::Ping(Vec::new().into()))?;
            pinged = std::time::Instant::now();
        }
        if described.elapsed() > Duration::from_secs(600) {
            ws.send(Message::text(json!({ "type": "machine", "machine": crate::machine::machine() }).to_string()))?;
            described = std::time::Instant::now();
        }
        // The keyboard and mouse at the computer blocked or working again,
        // for Activity.
        for t in crate::block::for_server() {
            ws.send(Message::text(json!({ "type": "input_block", "on": t.on, "by": t.by, "how": t.how }).to_string()))?;
        }
        // Privacy Mode on or ended, for Activity.
        for t in crate::privacy::for_server() {
            ws.send(Message::text(json!({ "type": "privacy", "on": t.on, "by": t.by, "how": t.how }).to_string()))?;
        }
        // Locked as the viewer left (Lock on Disconnect), for Activity.
        for t in crate::lock_leave::for_server() {
            ws.send(Message::text(json!({ "type": "locked", "by": t.by, "how": t.how, "dry_run": t.dry_run, "error": t.error }).to_string()))?;
        }
        // Who joined, left, asked for, gave or took control (Together),
        // for Activity.
        for g in crate::together::for_server() {
            ws.send(Message::text(json!({ "type": "together", "e": g.e, "who": g.who, "by": g.by }).to_string()))?;
        }
        // Port forwards started and stopped, for Activity: each let go
        // once it's sent, so none is lost to a connection failing.
        crate::forward::send_to_server(|t| {
            let mut m = json!({ "type": "forward", "on": t.on, "by": t.by, "target": t.target, "local": t.local });
            if let Some(addrs) = &t.addrs {
                m["addrs"] = addrs.as_str().into();
            }
            ws.send(Message::text(m.to_string()))
        })?;
        // Printouts sent to a viewer, for Activity (as forwards are).
        crate::print::send_to_server(|p| {
            ws.send(Message::text(json!({ "type": "printed", "by": p.by, "name": p.name, "pages": p.pages }).to_string()))
        })?;
        // Who's on (whoever's in control first, and everyone, Together),
        // whenever that changes. A server from before reads "viewer" alone.
        let now = {
            let s = status.lock().unwrap();
            (s.viewer.clone(), s.people.clone())
        };
        if told.as_ref() != Some(&now) {
            let people: Vec<serde_json::Value> = now.1.iter().map(|(name, control)| json!({ "name": name, "control": control })).collect();
            ws.send(Message::text(json!({ "type": "status", "viewer": now.0, "people": people }).to_string()))?;
            told = Some(now);
        }
        let progress = crate::update::progress();
        if progress.revision != told_update {
            ws.send(Message::text(
                json!({ "type": "update_status", "state": progress.state, "percent": progress.percent, "detail": progress.detail }).to_string(),
            ))?;
            told_update = progress.revision;
        }
        let (left, keep) = crate::diagnostics::state();
        // Said when it goes on or off, is turned on again for longer, or is
        // kept on (or not any more).
        if told_diagnostics.is_none_or(|(was, kept)| kept != keep || (was == 0) != (left == 0) || left > was) {
            ws.send(Message::text(json!({ "type": "diagnostics", "minutes": left, "keep": keep }).to_string()))?;
        }
        told_diagnostics = Some((left, keep));
        let upgrade = crate::upgrade::progress();
        if upgrade.revision != told_upgrade {
            ws.send(Message::text(json!({ "type": "upgrade_status", "state": upgrade.state, "detail": upgrade.detail }).to_string()))?;
            told_upgrade = upgrade.revision;
        }
        let controllers = crate::controller_support::progress();
        if controllers.revision != told_controllers {
            ws.send(Message::text(
                json!({ "type": "controller_support_status", "state": controllers.state, "detail": controllers.detail }).to_string(),
            ))?;
            if matches!(controllers.state, "done" | "failed") {
                ws.send(Message::text(json!({ "type": "about", "about": fresh(about, help) }).to_string()))?;
            }
            told_controllers = controllers.revision;
        }
        if crate::settings::ABOUT_CHANGED.swap(false, std::sync::atomic::Ordering::Relaxed) {
            ws.send(Message::text(json!({ "type": "about", "about": fresh(about, help) }).to_string()))?;
        }
        let displays = crate::display_support::progress();
        if displays.revision != told_displays {
            ws.send(Message::text(json!({ "type": "display_support_status", "state": displays.state, "detail": displays.detail }).to_string()))?;
            if matches!(displays.state, "done" | "failed") {
                ws.send(Message::text(json!({ "type": "about", "about": fresh(about, help) }).to_string()))?;
            }
            told_displays = displays.revision;
        }
        // Files the server asked for (its web file browser): what the worker
        // has ready goes up, every turn (a read never waits long on a full
        // queue), and while one is asked for or under way the loop turns
        // quickly.
        let browsing = files_active() || (FILES.lock().unwrap().is_some() && !crate::files::on_its_way().is_empty());
        // A command running: what it prints goes up soon. An offer being
        // answered: its answer goes the moment it's ready.
        let answering = ANSWERING.load(std::sync::atomic::Ordering::SeqCst) > 0;
        read_timeout(&mut ws, if browsing || answering { Duration::from_millis(15) } else if crate::command::running() { Duration::from_millis(200) } else { Duration::from_secs(1) });
        for answer in take_answers() {
            ws.send(Message::text(answer.to_string()))?;
        }
        {
            while let Some(out) = next_files_out() {
                use base64::Engine as _;
                let msg = match out {
                    crate::files::Out::Text(t) => json!({ "type": "files_out", "msg": serde_json::from_str::<serde_json::Value>(&t).unwrap_or_default() }),
                    crate::files::Out::Binary(b) => json!({ "type": "files_out", "bin": base64::engine::general_purpose::STANDARD.encode(b) }),
                };
                ws.send(Message::text(msg.to_string()))?;
            }
        }
        // Checks of another computer that have finished (Check From the Network).
        for answer in crate::probe::drain() {
            ws.send(Message::text(answer))?;
        }
        // What became of the server's notes: held here, or read (notes.rs).
        for n in crate::notes::for_server() {
            ws.send(Message::text(n.to_string()))?;
        }
        // What became of a Power request (power.rs).
        for answer in crate::power::drain() {
            ws.send(Message::text(answer))?;
        }
        // Run Command: what each run printed, and how it ended (command.rs).
        for said in crate::command::drain() {
            ws.send(Message::text(said))?;
        }
        let read = ws.read();
        if read.is_ok() {
            heard = std::time::Instant::now();
        } else if heard.elapsed() > SILENT_FOR {
            // Looked at after reading, so pings waiting behind a slow turn of
            // the loop count.
            anyhow::bail!("nothing from the server for {} s: connecting again", heard.elapsed().as_secs());
        }
        match read {
            Ok(Message::Close(_)) => return Ok(()),
            Ok(Message::Text(text)) => {
                if let Some(reply) = handle(&text, door, e, status, about, help) {
                    ws.send(Message::text(reply.to_string()))?;
                }
            }
            Ok(_) => {}
            Err(tungstenite::Error::Io(io))
                if matches!(io.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {}
            Err(err) => return Err(err.into()),
        }
    }
}

/// Until [known] says (this program's checksum, see update::check_build),
/// what the server sends is read and answered by [answer] as the
/// connection's loop does, and what's [ready] since (offers' answers) sent:
/// an offer waits for nothing. Looked at again after each read, which waits
/// as long as the connection's read timeout (set short for this). The
/// checksum; none once the server closed the connection.
fn until_known<S: std::io::Read + std::io::Write>(
    ws: &mut WebSocket<S>,
    known: impl Fn() -> Option<&'static str>,
    ready: impl Fn() -> Vec<serde_json::Value>,
    mut answer: impl FnMut(&str) -> Option<serde_json::Value>,
) -> Result<Option<&'static str>> {
    let mut heard = std::time::Instant::now();
    loop {
        for said in ready() {
            ws.send(Message::text(said.to_string()))?;
        }
        if let Some(build) = known() {
            return Ok(Some(build));
        }
        let read = ws.read();
        if read.is_ok() {
            heard = std::time::Instant::now();
        }
        match read {
            Ok(Message::Close(_)) => return Ok(None),
            Ok(Message::Text(text)) => {
                if let Some(reply) = answer(&text) {
                    ws.send(Message::text(reply.to_string()))?;
                }
            }
            Ok(_) => {}
            Err(tungstenite::Error::Io(io)) if matches!(io.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) => {
                if heard.elapsed() > SILENT_FOR {
                    anyhow::bail!("nothing from the server for {} s: connecting again", heard.elapsed().as_secs());
                }
            }
            Err(err) => return Err(err.into()),
        }
    }
}

/// How often the server is pinged, and how long nothing at all may come from
/// it (its pings, every 30 s, and the answers to these) before the
/// connection is taken for dead.
const PING_EVERY: Duration = Duration::from_secs(30);
const SILENT_FOR: Duration = Duration::from_secs(75);

/// What a connection the computer's sleep ended says.
const SLEPT: &str = "the computer slept";

/// Whether the computer slept between [wall] and [awake] (the clock and
/// [awake_time], read together) and now: the clock moved on much further
/// than the time awake.
fn slept(wall: std::time::SystemTime, awake: Duration) -> bool {
    let on_clock = std::time::SystemTime::now().duration_since(wall).unwrap_or_default();
    asleep_between(on_clock, awake_time().saturating_sub(awake))
}

/// The time the computer has been awake, which stands still while it
/// sleeps: on Windows, its unbiased interrupt time (documented to leave out
/// sleep and hibernation; Rust's timer there can count them, so the clock
/// never ran ahead of it and a sleep went unnoticed until the next ping, up
/// to half a minute after waking); elsewhere this process's timer (Linux's
/// monotonic clock, which leaves out suspend).
fn awake_time() -> Duration {
    #[cfg(windows)]
    {
        let mut hundred_ns = 0u64;
        // SAFETY: writes the count to the u64 given.
        unsafe {
            let _ = windows::Win32::System::WindowsProgramming::QueryUnbiasedInterruptTime(&mut hundred_ns);
        }
        Duration::from_nanos(hundred_ns.saturating_mul(100))
    }
    #[cfg(not(windows))]
    {
        static START: std::sync::OnceLock<std::time::Instant> = std::sync::OnceLock::new();
        START.get_or_init(std::time::Instant::now).elapsed()
    }
}

/// [slept], from how far the clock and the timer each moved.
fn asleep_between(on_clock: Duration, on_timer: Duration) -> bool {
    on_clock > on_timer + Duration::from_secs(20)
}

/// The file worker behind the server's web file browser, made when first
/// asked, and ended with the connection to the server ([end_files]).
static FILES: Mutex<Option<crate::files::Files>> = Mutex::new(None);

/// When a file request last came, in seconds since the epoch.
static FILES_LAST: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// Whether a file request came lately (the loop then turns quickly, so a
/// file moves as fast as the connection allows).
fn files_active() -> bool {
    let last = FILES_LAST.load(std::sync::atomic::Ordering::Relaxed);
    last != 0 && crate::access::now().saturating_sub(last) < 90
}

/// [f] with the web file browser's worker, started if need be.
fn with_files(f: impl FnOnce(&crate::files::Files)) {
    f(FILES.lock().unwrap().get_or_insert_with(|| crate::files::Files::start(None)));
}

/// The next thing the worker has for the server.
fn next_files_out() -> Option<crate::files::Out> {
    FILES.lock().unwrap().as_ref().and_then(crate::files::Files::next)
}

/// Answers to the server's offers, worked out on threads of their own
/// ([offer]), waiting to be sent, each with the connection it's for; and
/// how many are still being worked out.
static ANSWERS: Mutex<Vec<(u64, serde_json::Value)>> = Mutex::new(Vec::new());
static ANSWERING: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
/// Which connection to the server this is (one more each time it's made).
static CONNECTION: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// Offers worked out at once, at most: more are refused at once (each is
/// a thread, and a viewer waits for its answer either way).
const MOST_ANSWERING: usize = 32;

/// A connection to the server is made: what's waiting from the one before
/// is let go (the server has forgotten those offers).
fn new_connection() {
    let mut answers = ANSWERS.lock().unwrap();
    CONNECTION.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
    answers.clear();
}

/// The answers ready for this connection; any for one before are let go.
fn take_answers() -> Vec<serde_json::Value> {
    let now = CONNECTION.load(std::sync::atomic::Ordering::SeqCst);
    std::mem::take(&mut *ANSWERS.lock().unwrap()).into_iter().filter(|(c, _)| *c == now).map(|(_, a)| a).collect()
}

fn answer_ready(connection: u64, said: serde_json::Value) {
    ANSWERS.lock().unwrap().push((connection, said));
}

/// Answers the server's offer [id] on a thread of its own: making the
/// connection's end can wait on the network (looking up the public address
/// services, asking them: up to about 2 s, longer on a slow computer), and
/// meanwhile this connection keeps reading what the server sends, another
/// viewer's offer and its pings too. [answer] works the answer out; offers
/// from the same device (by its certificate, [key]) are answered in the
/// order they came, so its later try never overtakes an earlier one. The
/// log's lines from the thread say whose offer they're for ([by], and
/// the offer's id), and go to a session that names them.
/// Past [MOST_ANSWERING] at once, refused straight away.
fn offer(id: serde_json::Value, key: String, by: String, answer: impl FnOnce() -> serde_json::Value + Send + 'static) {
    /// Counted in [ANSWERING] while it lives, however the answer goes.
    struct Answering;
    impl Drop for Answering {
        fn drop(&mut self) {
            ANSWERING.fetch_sub(1, std::sync::atomic::Ordering::SeqCst);
        }
    }
    let connection = CONNECTION.load(std::sync::atomic::Ordering::SeqCst);
    let named = format!("{by}, offer {id}");
    if ANSWERING.fetch_add(1, std::sync::atomic::Ordering::SeqCst) >= MOST_ANSWERING {
        drop(Answering);
        logln!("{named}: refused, {MOST_ANSWERING} offers are being answered already");
        answer_ready(connection, json!({ "type": "refused", "id": id, "error": "this computer is answering too many connections at once; try again" }));
        return;
    }
    let (turn, answering) = (Turn::take(key), Answering);
    let started = std::thread::Builder::new().name("offer".into()).spawn(move || {
        turn.wait();
        let said = crate::logs::for_offer(&by, &named, answer);
        answer_ready(connection, said);
        drop((turn, answering));
    });
    // Never started: its place given up (those after it still wait for
    // those before it, see [Turn]), and the offer refused.
    if let Err(e) = started {
        answer_ready(connection, json!({ "type": "refused", "id": id, "error": format!("couldn't start answering: {e}") }));
    }
}

/// One offer's place in its device's queue (see [offer]): taken as it
/// comes, its turn once those before it are answered. Given up when
/// dropped, however the answer went; the turn moves on only past places
/// given up in a row, so one given up early never lets a later one past
/// one still being answered.
struct Turn {
    key: String,
    n: u64,
}

/// A device's places: the next to give out, the one answered now, and
/// those after it given up already.
#[derive(Default)]
struct Places {
    next: u64,
    now: u64,
    done: std::collections::BTreeSet<u64>,
}

static TURNS: Mutex<std::collections::BTreeMap<String, Places>> = Mutex::new(std::collections::BTreeMap::new());
static TURN_NOW: std::sync::Condvar = std::sync::Condvar::new();

impl Turn {
    fn take(key: String) -> Self {
        let mut turns = TURNS.lock().unwrap();
        let places = turns.entry(key.clone()).or_default();
        let n = places.next;
        places.next += 1;
        Self { key, n }
    }

    fn wait(&self) {
        let mut turns = TURNS.lock().unwrap();
        while turns.get(&self.key).is_some_and(|p| p.now != self.n) {
            turns = TURN_NOW.wait(turns).unwrap();
        }
    }
}

impl Drop for Turn {
    fn drop(&mut self) {
        let mut turns = TURNS.lock().unwrap();
        if let Some(places) = turns.get_mut(&self.key) {
            places.done.insert(self.n);
            while places.done.remove(&places.now) {
                places.now += 1;
            }
            if places.now == places.next {
                turns.remove(&self.key);
            }
        }
        TURN_NOW.notify_all();
    }
}

/// The connection to the server is gone: its file worker goes with it, so
/// files half written are removed, reads stop, and nothing stays in the
/// tray's Files on Their Way.
fn end_files() {
    let files = FILES.lock().unwrap().take();
    drop(files);
}

/// What the server asks, and the answer to send back.
fn handle(
    text: &str,
    door: &Arc<Door>,
    e: &Enrollment,
    status: &Arc<Mutex<Status>>,
    about: &About,
    help: bool,
) -> Option<serde_json::Value> {
    let m: serde_json::Value = serde_json::from_str(text).ok()?;
    match m["type"].as_str()? {
        // Someone signed in to the server, connecting: their offer, who
        // they are, whether to ask at the computer, and the relay.
        "connect" => {
            let id = m["id"].clone();
            let by = m["by"].as_str().unwrap_or("Someone").to_owned();
            let relay = m["relay"]
                .as_str()
                .and_then(|a| a.parse().ok())
                .zip(m["token"].as_str());
            let vouched = Vouched {
                by: by.clone(),
                // Someone being helped always says who comes in.
                ask: help || m["ask"].as_bool().unwrap_or(true),
                // A server from before says nothing, which is everything.
                rights: m["rights"].as_u64().map_or(crate::joining::rights::ALL, |r| {
                    use crate::joining::rights::{ALL, BLOCK, FORWARD, MANAGE, PRIVACY, PRIVACY_OFF};
                    r as u8 & (ALL | BLOCK | PRIVACY | PRIVACY_OFF | MANAGE | FORWARD)
                }),
                // Let in watching beside those on, without asking again
                // there (a helper invited by the person being helped).
                join: m["join"].as_bool().unwrap_or(false),
            };
            // Which public address services to ask (the server's choice).
            let stun: Vec<String> = m["stun"]
                .as_array()
                .map(|a| a.iter().filter_map(|s| s.as_str().map(str::to_owned)).collect())
                .unwrap_or_default();
            crate::logs::session_starts();
            crate::logs::viewer_named(&by);
            logln!("{by} connecting through the server");
            if let Some((addr, _)) = relay {
                crate::forward::add_relay(addr);
            }
            // The relay over a WebSocket, at the server this is joined to.
            let tunnel = relay.and_then(|_| periscope_stream::tunnel::url_for(&e.url));
            let relay = relay.map(|(addr, token)| (addr, token.to_owned()));
            let sdp = m["offer"].as_str()?.to_owned();
            let key = periscope_stream::identity::sdp_fingerprint(&sdp).unwrap_or_default();
            let door = door.clone();
            offer(id.clone(), key, by.clone(), move || match door.open(&sdp, Some(vouched), relay.as_ref().map(|(a, t)| (*a, t.as_str())), tunnel, &stun) {
                Ok(sdp) => json!({ "type": "answer", "id": id, "sdp": sdp }),
                Err(e) => json!({ "type": "refused", "id": id, "error": format!("{e:#}") }),
            });
            None
        }
        // Record Sessions, as the server has it (recording.rs): on every
        // hello and whenever an admin changes it.
        "recording" if !help => {
            crate::recording::set(m["on"].as_bool().unwrap_or(false));
            None
        }
        // Removed there by an admin, uninstalling it too.
        "uninstall" if !help => {
            logln!("{} asks this computer to uninstall", e.url);
            crate::uninstall::uninstall(true, crate::uninstall::By::Server);
            crate::logs::exit(0);
        }
        // A newer build on the server: its path there, and its checksum.
        // Not for a help session's agent, which is gone soon anyway.
        "update" if !help => {
            let path = m["path"].as_str()?;
            let url = format!("{}{path}", e.url);
            crate::update::start(url, m["sha256"].as_str()?.to_owned(), status.clone());
            None
        }
        // The server's web file browser: a request for the file worker (the
        // protocol of files.rs), and file bytes for a write.
        "files" if !help => {
            FILES_LAST.store(crate::access::now(), std::sync::atomic::Ordering::Relaxed);
            with_files(|f| f.text(&m["req"].to_string()));
            None
        }
        "files_bin" if !help => {
            use base64::Engine as _;
            FILES_LAST.store(crate::access::now(), std::sync::atomic::Ordering::Relaxed);
            if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(m["b64"].as_str()?) {
                with_files(|f| f.binary(&bytes));
            }
            None
        }
        // End whoever is connected (the Sessions page on the server, a share
        // link turned off, access taken away). In a help session too: it
        // only drops the one watching, and the person still decides who
        // comes back.
        // With "who": that one person only (Together), everyone else stays.
        "disconnect" => {
            match m["who"].as_str() {
                Some(who) => END_FOR.lock().unwrap().push(who.to_owned()),
                None => DISCONNECT.store(true, std::sync::atomic::Ordering::SeqCst),
            }
            None
        }
        // Restart and Reconnect: the server (an admin, or the owner from the
        // computer's page) asks this computer to restart. Only an agent that
        // runs as the service restarts the whole computer; the session comes
        // back on its own once the agent is up again.
        "restart" if !help => {
            let by = m["by"].as_str().unwrap_or("The server");
            if runs_as(help) == "service" {
                logln!("{by} asks this computer to restart");
                if let Err(e) = crate::power::restart() {
                    logln!("couldn't restart this computer: {e}");
                }
            } else {
                logln!("{by} asked this computer to restart, but this agent isn't the service and can't");
            }
            None
        }
        // Power: Sleep, Restart or Shut Down, asked for by someone who
        // manages this computer (its card's Power menu, its page). Answered
        // on a later turn (power.rs), with why not when the system refuses.
        // Never a help session's computer, which is only lent.
        "power" if !help => {
            crate::power::start(m["id"].clone(), m["action"].as_str().unwrap_or(""), m["by"].as_str().unwrap_or("The server"), runs_as(help) == "service");
            None
        }
        // Run Command: a command to run here, asked for by someone who
        // manages this computer, over this connection only (the server's
        // checked who may); answered as it goes (command.rs). Never in a
        // help session.
        "command" if !help => {
            crate::command::start(m["id"].as_i64()?, m["command"].as_str()?, m["run_as"].as_str().unwrap_or("agent"), m["timeout"].as_u64().unwrap_or(60), m["by"].as_str().unwrap_or("The server"));
            None
        }
        "command_stop" if !help => {
            crate::command::stop(m["id"].as_i64()?, m["by"].as_str().unwrap_or("The server"));
            None
        }
        // Install or update controller support (the driver game controllers
        // need on Windows), asked for on the computer's page on the server.
        // Upgrade to Full Access (the service for the whole computer),
        // asked for on the computer's page on the server.
        "upgrade" if !help => {
            crate::upgrade::start(m["by"].as_str().unwrap_or("The server"));
            None
        }
        "controller_support" if !help => {
            logln!("{} asks for controller support", m["by"].as_str().unwrap_or("The server"));
            crate::controller_support::start();
            None
        }
        // Tell whoever's at the computer when a viewer connects and leaves,
        // or don't (the computer's page on the server); what it can do is
        // said again, with the setting as it is now.
        // Never in a help session, which writes nothing here and always
        // says who's connected.
        // Lock on Disconnect as this computer's default (its page on the
        // server); what it can do is said again, with it.
        // The server's notes for this computer, all of them still to be
        // read (notes.rs): a help session's too, for its helper.
        "notes" => {
            crate::notes::from_server(&m);
            None
        }
        "lock_on_disconnect" if !help => {
            crate::lock_leave::set_default(m["on"].as_bool() == Some(true), m["by"].as_str().unwrap_or("The server"));
            Some(json!({ "type": "about", "about": fresh(about, help) }))
        }
        "connection_notices" if !help => {
            let mut access = crate::access::Access::load();
            access.quiet_connections = m["on"].as_bool() == Some(false);
            if let Err(e) = access.save() {
                logln!("couldn't keep the connection notices setting: {e:#}");
            }
            logln!("{} turned connection notices {}", m["by"].as_str().unwrap_or("The server"), if access.quiet_connections { "off" } else { "on" });
            Some(json!({ "type": "about", "about": fresh(about, help) }))
        }
        // Install or update the virtual display driver (Windows), asked
        // for on the computer's page on the server.
        "display_support" if !help => {
            logln!("{} asks for virtual displays", m["by"].as_str().unwrap_or("The server"));
            crate::display_support::start();
            None
        }
        // Detailed logging on for a while, kept on until turned off, or off
        // (from the computer's page on the server, and as it is there each
        // time the agent connects).
        "diagnostics" => {
            if m["keep"].as_bool() == Some(true) && !help {
                if !crate::diagnostics::kept() {
                    crate::diagnostics::keep();
                }
            } else {
                crate::diagnostics::set(m["minutes"].as_u64().unwrap_or(0));
            }
            None
        }
        // The logs kept, for the computer's page on the server, or one of
        // them; a server from before asks for "the log", the newest.
        "logs" => Some(if m["list"].as_bool() == Some(true) {
            json!({ "type": "logs", "id": m["id"], "logs": crate::logs::list() })
        } else if let Some(log) = m["log"].as_str() {
            match crate::logs::read(log) {
                Some(text) => json!({ "type": "logs", "id": m["id"], "text": text }),
                None => json!({ "type": "logs", "id": m["id"], "error": "That log is gone." }),
            }
        } else {
            json!({ "type": "logs", "id": m["id"], "text": crate::logs::newest() })
        }),
        // Check From the Network: ping another computer here, answered on a
        // later turn (probe.rs). Not from a help session's computer, which
        // is only lent for the session (the server doesn't ask one either).
        "probe" if !help => {
            crate::probe::start(m["id"].clone(), m["address"].as_str().unwrap_or(""));
            None
        }
        // Wake a sleeping computer on this one's network: the server asks an
        // online agent that shares the LAN to send the magic packet, since
        // the server itself usually can't reach that network.
        "wake" => {
            if let Some(mac) = m["mac"].as_str() {
                let to = m["to"].as_str().and_then(|t| t.parse().ok());
                match crate::wol::wake(mac, to) {
                    Ok(sent) => logln!("sent a wake packet to {mac} ({})", sent.iter().map(|d| d.to_string()).collect::<Vec<_>>().join(", ")),
                    Err(e) => logln!("couldn't wake {mac}: {e:#}"),
                }
            }
            None
        }
        _ => None,
    }
}

/// What this computer can do, as it is now: a controller driver installed
/// since this started counts.
fn fresh(about: &About, help: bool) -> About {
    let mut about = about.clone();
    about.gamepads = crate::gamepad::available();
    about.gamepad_driver = crate::controller_support::installed();
    // Not offered by a help session's agent, which doesn't take the ask.
    about.gamepad_driver_action = crate::controller_support::action().filter(|_| !help).map(str::to_owned);
    about.display_driver = crate::display_support::installed();
    about.display_driver_action = crate::display_support::action().filter(|_| !help).map(str::to_owned);
    about.connection_notices = (!help).then(|| !crate::access::Access::load().quiet_connections);
    about.lock_on_disconnect = (!help && crate::lock_leave::possible()).then(crate::lock_leave::default_on);
    // Run Command, as Allow Run Command is here (never a help session's).
    about.run_command = (!help).then(crate::command::allowed);
    about.virtual_display = crate::virtual_display::available();
    about.video_encoder = crate::encode::used();
    // Leave a Note: never in a help session (its notes would go with it).
    about.notes = Some(!help && crate::notes::possible());
    about
}

/// How long each step of reaching the server (the TCP connection, then each
/// read and write of the TLS and WebSocket handshakes) may take. Without it,
/// a connection whose network went away mid-handshake (a card gone a moment
/// after waking) waits forever, and the server sees the computer asleep.
const CONNECT_WITHIN: Duration = Duration::from_secs(10);

/// The WebSocket [request] asks for, at the server [url], each step within [within].
fn open(url: &str, request: tungstenite::handshake::client::Request, within: Duration) -> Result<WebSocket<MaybeTlsStream<TcpStream>>> {
    let late = || anyhow::anyhow!("{url} didn't answer within {} s", within.as_secs());
    let tcp = connect_tcp(request.uri(), within).map_err(|err| match err.kind() {
        ErrorKind::TimedOut => late(),
        _ => anyhow::anyhow!("couldn't connect to {url}: IO error: {err}"),
    })?;
    let (ws, _) = tungstenite::client_tls(request, tcp).map_err(|err| match err {
        tungstenite::HandshakeError::Failure(tungstenite::Error::Http(r)) => {
            anyhow::anyhow!("the server answered {}", r.status().as_u16())
        }
        tungstenite::HandshakeError::Interrupted(_) => late(),
        tungstenite::HandshakeError::Failure(tungstenite::Error::Io(err))
            if matches!(err.kind(), ErrorKind::WouldBlock | ErrorKind::TimedOut) =>
        {
            late()
        }
        other => anyhow::anyhow!("couldn't connect to {url}: {other}"),
    })?;
    Ok(ws)
}

/// A TCP connection to [uri]'s host, trying each of its addresses within
/// [within], and reads and writes on it limited the same.
fn connect_tcp(uri: &tungstenite::http::Uri, within: Duration) -> std::io::Result<TcpStream> {
    use std::net::ToSocketAddrs as _;
    let host = uri.host().unwrap_or_default().trim_start_matches('[').trim_end_matches(']');
    let port = uri.port_u16().unwrap_or(if uri.scheme_str() == Some("wss") { 443 } else { 80 });
    let mut last = std::io::Error::new(ErrorKind::NotFound, format!("{host} has no address"));
    for addr in (host, port).to_socket_addrs()? {
        match TcpStream::connect_timeout(&addr, within) {
            Ok(tcp) => {
                tcp.set_read_timeout(Some(within))?;
                tcp.set_write_timeout(Some(within))?;
                return Ok(tcp);
            }
            Err(err) => last = err,
        }
    }
    Err(last)
}

fn read_timeout(ws: &mut WebSocket<MaybeTlsStream<TcpStream>>, t: Duration) {
    let tcp = match ws.get_mut() {
        MaybeTlsStream::Plain(s) => s,
        MaybeTlsStream::Rustls(s) => s.get_mut(),
        _ => return,
    };
    let _ = tcp.set_read_timeout(Some(t));
}

fn write_timeout(ws: &mut WebSocket<MaybeTlsStream<TcpStream>>, t: Duration) {
    let tcp = match ws.get_mut() {
        MaybeTlsStream::Plain(s) => s,
        MaybeTlsStream::Rustls(s) => s.get_mut(),
        _ => return,
    };
    let _ = tcp.set_write_timeout(Some(t));
}

fn no_delay(ws: &mut WebSocket<MaybeTlsStream<TcpStream>>) {
    let tcp = match ws.get_mut() {
        MaybeTlsStream::Plain(s) => s,
        MaybeTlsStream::Rustls(s) => s.get_mut(),
        _ => return,
    };
    let _ = tcp.set_nodelay(true);
}

#[cfg(test)]
mod files_tests {
    use super::*;
    use std::time::Instant;

    fn until(what: &str, mut done: impl FnMut() -> bool) {
        let by = Instant::now() + Duration::from_secs(5);
        while !done() {
            assert!(Instant::now() < by, "{what}");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn a_web_upload_half_written_goes_with_the_connection_to_the_server() {
        let dir = std::env::temp_dir().join(format!("periscope-web-files-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let to = dir.join("big.bin");
        let part = dir.join(".big.bin.periscope-part");
        with_files(|f| f.text(&json!({ "op": "write", "id": 7, "path": to, "size": 1000 }).to_string()));
        let mut ready = None;
        until("no answer to the write", || {
            if let Some(crate::files::Out::Text(t)) = next_files_out() {
                ready = Some(serde_json::from_str::<serde_json::Value>(&t).unwrap());
            }
            ready.is_some()
        });
        assert_eq!(ready.unwrap()["ready"], true);
        let mut bytes = 7u32.to_be_bytes().to_vec();
        bytes.extend_from_slice(&[1u8; 100]);
        with_files(|f| f.binary(&bytes));
        until("no part file", || part.exists());
        assert!(crate::files::on_its_way().iter().any(|g| g.path == to.display().to_string()));
        // The connection to the server drops.
        end_files();
        until("the part file stayed", || !part.exists());
        until("still in the tray", || !crate::files::on_its_way().iter().any(|g| g.path == to.display().to_string()));
        assert!(!to.exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod connect_tests {
    use super::*;
    use std::io::{Read as _, Write as _};
    use std::time::Instant;

    fn request(port: u16) -> tungstenite::handshake::client::Request {
        format!("ws://127.0.0.1:{port}/api/agent").into_client_request().unwrap()
    }

    /// A server (on its own thread, doing [server]) and this side's end of
    /// its WebSocket, reads waiting 100 ms as the connection's do.
    fn connected(server: impl FnOnce(WebSocket<TcpStream>) + Send + 'static) -> WebSocket<TcpStream> {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        std::thread::spawn(move || server(tungstenite::accept(listener.accept().unwrap().0).unwrap()));
        let (ws, _) = tungstenite::client(request(port), TcpStream::connect(("127.0.0.1", port)).unwrap()).unwrap();
        ws.get_ref().set_read_timeout(Some(Duration::from_millis(100))).unwrap();
        ws
    }

    #[test]
    fn an_offer_is_answered_while_the_build_is_still_being_worked_out() {
        // The server sends an offer the moment the computer is back; the
        // answer comes back before the hello could say which build it is.
        let (said, heard) = std::sync::mpsc::channel();
        let mut ws = connected(move |mut server| {
            server.send(Message::text(r#"{"type":"connect","id":7}"#)).unwrap();
            let _ = said.send(server.read().unwrap().into_text().unwrap().to_string());
            // And then nothing: only the checksum ends the wait.
            let _ = server.read();
        });
        let known = std::sync::atomic::AtomicBool::new(false);
        let began = Instant::now();
        let build = until_known(
            &mut ws,
            || known.load(std::sync::atomic::Ordering::Relaxed).then_some("abc123"),
            Vec::new,
            |text| {
                let m: serde_json::Value = serde_json::from_str(text).unwrap();
                known.store(true, std::sync::atomic::Ordering::Relaxed);
                Some(json!({ "type": "answer", "id": m["id"] }))
            },
        )
        .unwrap();
        assert_eq!(build, Some("abc123"));
        let reply: serde_json::Value = serde_json::from_str(&heard.recv_timeout(Duration::from_secs(5)).unwrap()).unwrap();
        assert_eq!(reply, json!({ "type": "answer", "id": 7 }));
        assert!(began.elapsed() < Duration::from_secs(2), "took {:?}", began.elapsed());
    }

    #[test]
    fn a_build_already_known_waits_for_nothing() {
        let mut ws = connected(|mut server| {
            let _ = server.read();
        });
        let began = Instant::now();
        assert_eq!(until_known(&mut ws, || Some("abc123"), Vec::new, |_| panic!("nothing was sent")).unwrap(), Some("abc123"));
        assert!(began.elapsed() < Duration::from_millis(50), "took {:?}", began.elapsed());
    }

    #[test]
    fn an_answer_worked_out_meanwhile_goes_before_the_build_is_known() {
        // An offer's answer worked out on its own thread (offer) goes while
        // the hello still waits.
        let (said, heard) = std::sync::mpsc::channel();
        let mut ws = connected(move |mut server| {
            let _ = said.send(server.read().unwrap().into_text().unwrap().to_string());
            let _ = server.read();
        });
        let ready = std::sync::Mutex::new(vec![json!({ "type": "answer", "id": 9 })]);
        let turns = std::sync::atomic::AtomicU32::new(0);
        let build = until_known(
            &mut ws,
            || (turns.fetch_add(1, std::sync::atomic::Ordering::Relaxed) > 2).then_some("abc123"),
            || std::mem::take(&mut *ready.lock().unwrap()),
            |_| None,
        )
        .unwrap();
        assert_eq!(build, Some("abc123"));
        let reply: serde_json::Value = serde_json::from_str(&heard.recv_timeout(Duration::from_secs(5)).unwrap()).unwrap();
        assert_eq!(reply, json!({ "type": "answer", "id": 9 }));
    }

    #[test]
    fn the_server_closing_before_the_build_is_known_ends_the_wait() {
        let mut ws = connected(|mut server| {
            server.close(None).unwrap();
            while server.read().is_ok() {}
        });
        assert_eq!(until_known(&mut ws, || None, Vec::new, |_| None).unwrap(), None);
    }

    #[test]
    fn a_server_gone_silent_mid_handshake_is_given_up_on() {
        // Takes the connection, reads the request, never answers: the
        // network went away (a card gone a moment after waking).
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        std::thread::spawn(move || {
            let (mut held, _) = listener.accept().unwrap();
            let mut buf = [0; 4096];
            while held.read(&mut buf).is_ok_and(|n| n > 0) {}
        });
        let began = Instant::now();
        let err = open("http://127.0.0.1", request(port), Duration::from_secs(1)).unwrap_err();
        assert!(began.elapsed() < Duration::from_secs(5), "took {:?}", began.elapsed());
        assert_eq!(err.to_string(), "http://127.0.0.1 didn't answer within 1 s");
    }

    #[test]
    fn a_refusal_still_says_its_status() {
        // What decides a computer removed there (401, 410) is the status.
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        std::thread::spawn(move || {
            let (mut c, _) = listener.accept().unwrap();
            let mut buf = [0; 4096];
            let _ = c.read(&mut buf);
            let _ = c.write_all(b"HTTP/1.1 410 Gone\r\ncontent-length: 0\r\nconnection: close\r\n\r\n");
        });
        let err = open("http://127.0.0.1", request(port), Duration::from_secs(5)).unwrap_err();
        assert_eq!(err.to_string(), "the server answered 410");
        // And it's what decides removed (uninstall), whatever the wording.
        assert!(answered(&err, 410));
        assert!(!answered(&err, 401));
    }

    #[test]
    fn only_the_answer_counts_not_a_number_in_the_address() {
        assert!(answered(&anyhow::anyhow!("the server answered 410"), 410));
        assert!(!answered(&anyhow::anyhow!("the server answered 410"), 401));
        assert!(!answered(&anyhow::anyhow!("https://remote.example.com:8410 didn't answer within 10 s"), 410));
        assert!(!answered(&anyhow::anyhow!("couldn't connect to https://s401.example.com: IO error: refused"), 401));
    }
}

#[cfg(test)]
mod sleep_tests {
    use super::*;

    #[test]
    fn a_sleep_is_the_clock_running_ahead_of_the_timer() {
        // Four hours asleep: the clock moved on, the timer barely did.
        assert!(asleep_between(Duration::from_secs(4 * 3600 + 2), Duration::from_secs(2)));
        // Awake: both moved alike, give or take a clock nudge.
        assert!(!asleep_between(Duration::from_secs(61), Duration::from_secs(60)));
        assert!(!asleep_between(Duration::from_secs(5), Duration::from_secs(1)));
    }

    #[test]
    fn awake_time_moves_with_the_clock_while_awake() {
        let (wall, awake) = (std::time::SystemTime::now(), awake_time());
        std::thread::sleep(Duration::from_millis(50));
        let moved = awake_time() - awake;
        assert!(moved >= Duration::from_millis(40) && moved < Duration::from_secs(5), "{moved:?}");
        assert!(!slept(wall, awake));
    }

    #[test]
    fn after_waking_it_tries_every_second_then_backs_off() {
        let s = Duration::from_secs;
        let mut r = Retry::default();
        // Failures from the start: 1, 2, 4 ... up to a minute.
        assert_eq!([r.next(s(0)), r.next(s(1)), r.next(s(3)), r.next(s(7))], [s(1), s(2), s(4), s(8)]);
        for _ in 0..10 {
            r.next(s(100));
        }
        assert_eq!(r.next(s(100)), s(60));
        // The computer woke at 1000 s: every second for half a minute,
        // however many tries fail (the network isn't back yet) ...
        r.dropped(s(1000));
        for t in 1000..1029 {
            assert_eq!(r.next(s(t)), s(1), "at {t} s");
        }
        // ... then longer again.
        assert_eq!([r.next(s(1031)), r.next(s(1032)), r.next(s(1034))], [s(1), s(2), s(4)]);
    }
}

#[cfg(test)]
mod offer_tests {
    use super::*;
    use std::time::Instant;

    /// The answers waiting are one queue, and the count one count: one
    /// test at a time.
    static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());

    fn settled() {
        let by = Instant::now() + Duration::from_secs(5);
        while !TURNS.lock().unwrap().is_empty() || ANSWERING.load(std::sync::atomic::Ordering::SeqCst) != 0 {
            assert!(Instant::now() < by, "places or answers left over");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn past_the_most_at_once_an_offer_is_refused_straight_away() {
        let _one = ONE_AT_A_TIME.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let (go, wait) = std::sync::mpsc::channel::<()>();
        let wait = Arc::new(Mutex::new(wait));
        for id in 0..MOST_ANSWERING as i64 {
            let wait = wait.clone();
            offer(json!(300 + id), format!("device {id}"), "Sam Rivera".into(), move || {
                let _ = wait.lock().unwrap().recv_timeout(Duration::from_secs(10));
                json!({ "type": "answer", "id": 300 + id })
            });
        }
        let began = Instant::now();
        offer(json!(399), "one more".into(), "Sam Rivera".into(), || -> serde_json::Value { panic!("never worked out") });
        let got = answers_within(&[399], Duration::from_secs(1));
        assert!(began.elapsed() < Duration::from_millis(200));
        assert_eq!(got.len(), 1);
        assert_eq!(got[0].2["type"], "refused");
        for _ in 0..MOST_ANSWERING {
            go.send(()).unwrap();
        }
        let ids: Vec<i64> = (300..300 + MOST_ANSWERING as i64).collect();
        assert_eq!(answers_within(&ids, Duration::from_secs(5)).len(), MOST_ANSWERING);
        settled();
    }

    #[test]
    fn an_answer_is_sent_only_on_the_connection_its_offer_came_on() {
        let _one = ONE_AT_A_TIME.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let (go, wait) = std::sync::mpsc::channel::<()>();
        offer(json!(501), "device".into(), "Sam Rivera".into(), move || {
            let _ = wait.recv_timeout(Duration::from_secs(5));
            json!({ "type": "answer", "id": 501 })
        });
        // The connection drops and is made again while it's worked out.
        new_connection();
        go.send(()).unwrap();
        settled();
        assert!(take_answers().is_empty(), "the old connection's answer is let go");
        offer(json!(502), "device".into(), "Sam Rivera".into(), || json!({ "type": "answer", "id": 502 }));
        assert_eq!(answers_within(&[502], Duration::from_secs(2)).len(), 1);
        settled();
    }

    #[test]
    fn a_place_given_up_early_lets_nobody_past_one_before_it() {
        let _one = ONE_AT_A_TIME.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let key = "a device whose third try never started".to_owned();
        let (t0, t1, t2) = (Turn::take(key.clone()), Turn::take(key.clone()), Turn::take(key.clone()));
        let now = || TURNS.lock().unwrap().get(&key).map(|p| p.now);
        // The third gives up first (its thread never started): still the
        // first's turn, not the second's.
        drop(t2);
        assert_eq!(now(), Some(0));
        drop(t0);
        assert_eq!(now(), Some(1));
        t1.wait();
        drop(t1);
        assert_eq!(now(), None, "all given up: forgotten");
    }

    /// What [take_answers] gives within [within], by id, with when each came.
    fn answers_within(ids: &[i64], within: Duration) -> Vec<(i64, Duration, serde_json::Value)> {
        let began = Instant::now();
        let mut got = Vec::new();
        while got.len() < ids.len() && began.elapsed() < within {
            for a in take_answers() {
                if let Some(id) = a["id"].as_i64().filter(|id| ids.contains(id)) {
                    got.push((id, began.elapsed(), a));
                }
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        got
    }

    /// A viewer's offer, as the app makes one (its own certificate).
    fn viewer_offer() -> String {
        let identity = periscope_stream::identity::Identity::generate().unwrap();
        let mut peer = periscope_stream::peer::Peer::viewer("127.0.0.1", Some(&identity), false).unwrap();
        let mut api = peer.rtc.sdp_api();
        api.add_media(str0m::media::MediaKind::Video, str0m::media::Direction::RecvOnly, None, None, None);
        api.add_channel("input".into());
        api.apply().unwrap().0.to_sdp_string()
    }

    #[test]
    fn an_offer_waiting_on_the_network_holds_up_neither_the_connection_nor_another_viewer() {
        let _one = ONE_AT_A_TIME.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        // Both in one test: the answers waiting to be sent are one queue.
        let (door, _arrivals) = Door::for_tests("127.0.0.1");
        let door = Arc::new(door);
        let e = Enrollment { url: "http://127.0.0.1:9".into(), device: 1, secret: String::new(), helper: None };
        let status = Arc::new(Mutex::new(Status::default()));
        let about = About::default();
        // A public address service that never answers (UDP dropped on the
        // way): the first offer's end waits it out.
        let silent = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        let stun = silent.local_addr().unwrap().to_string();
        let connect = |id: i64, offer: &str, stun: &[&str]| json!({ "type": "connect", "id": id, "offer": offer, "by": "Sam Rivera", "stun": stun }).to_string();
        let (a, b) = (viewer_offer(), viewer_offer());

        let began = Instant::now();
        assert_eq!(handle(&connect(101, &a, &[&stun]), &door, &e, &status, &about, false), None);
        assert_eq!(handle(&connect(102, &b, &[]), &door, &e, &status, &about, false), None);
        // The connection was free again at once, for the server's pings and
        // anything else it sends.
        assert!(began.elapsed() < Duration::from_millis(300), "handled in {:?}", began.elapsed());
        let got = answers_within(&[101, 102], Duration::from_secs(10));
        assert_eq!(got.iter().map(|g| g.0).collect::<Vec<_>>(), [102, 101], "{got:?}");
        assert!(got.iter().all(|g| g.2["type"] == "answer"), "{got:?}");
        // The other viewer's answer didn't wait for the service; the first
        // waited about its 0.8 s, no more.
        assert!(got[0].1 < Duration::from_millis(500), "{got:?}");
        assert!(got[1].1 >= Duration::from_millis(700) && got[1].1 < Duration::from_secs(3), "{got:?}");

        // The same device trying again while its first try waits: answered
        // after it, in the order they came.
        let order = Arc::new(Mutex::new(Vec::new()));
        for (id, wait) in [(201, 400), (202, 0), (203, 0)] {
            let order = order.clone();
            offer(json!(id), "the same certificate".into(), "Sam Rivera".into(), move || {
                std::thread::sleep(Duration::from_millis(wait));
                order.lock().unwrap().push(id);
                json!({ "type": "answer", "id": id })
            });
        }
        // Another device's offer meanwhile isn't kept waiting.
        offer(json!(204), "another certificate".into(), "Sam Rivera".into(), || json!({ "type": "answer", "id": 204 }));
        let got = answers_within(&[201, 202, 203, 204], Duration::from_secs(5));
        assert_eq!(got.iter().map(|g| g.0).collect::<Vec<_>>(), [204, 201, 202, 203], "{got:?}");
        assert_eq!(*order.lock().unwrap(), [201, 202, 203]);
        // Each thread gives its place up just after its answer is queued.
        let by = Instant::now() + Duration::from_secs(5);
        while !TURNS.lock().unwrap().is_empty() || ANSWERING.load(std::sync::atomic::Ordering::SeqCst) != 0 {
            assert!(Instant::now() < by, "places or answers left over");
            std::thread::sleep(Duration::from_millis(5));
        }
    }
}
