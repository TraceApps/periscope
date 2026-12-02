//! Power: the agent puts the computer it runs on to sleep, restarts it or
//! shuts it down, asked by the server for someone who manages the computer
//! (its card's Power menu and its page, on the app and the web console),
//! with a short visible notice to whoever is at it.
//!
//! An agent that runs as the service may do all three. One that runs as the
//! person signed in asks the system as that person would, and the system may
//! say no (someone else is signed in too, or a policy forbids it): the
//! server is told why, in a word, rather than nothing happening silently.
//!
//! `PERISCOPE_POWER_DRY_RUN` set to anything: nothing is run. The agent logs
//! what it would have run and answers as if it had (for tests and the rig,
//! which must never switch off the machine they run on).

use std::process::Command;
use std::sync::Mutex;
use std::time::Duration;

use serde_json::{Value, json};

/// What the computer is asked to do.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Sleep,
    Restart,
    ShutDown,
}

impl Action {
    /// From the server's word for it.
    pub fn parse(word: &str) -> Option<Action> {
        match word {
            "sleep" => Some(Action::Sleep),
            "restart" => Some(Action::Restart),
            "shutdown" => Some(Action::ShutDown),
            _ => None,
        }
    }

    /// The server's word for it.
    pub fn word(self) -> &'static str {
        match self {
            Action::Sleep => "sleep",
            Action::Restart => "restart",
            Action::ShutDown => "shutdown",
        }
    }

    /// What whoever is at the computer is told as it goes.
    fn notice(self) -> &'static str {
        match self {
            Action::Sleep => "Periscope is putting this computer to sleep now.",
            Action::Restart => "Periscope is restarting this computer now.",
            Action::ShutDown => "Periscope is shutting this computer down now.",
        }
    }
}

/// The systems the agent runs on, so every plan can be checked from any.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum System {
    Linux,
    Windows,
    Mac,
}

impl System {
    /// The one this agent was built for.
    pub fn this() -> System {
        if cfg!(windows) {
            System::Windows
        } else if cfg!(target_os = "macos") {
            System::Mac
        } else {
            System::Linux
        }
    }
}

/// The program and arguments that carry out [action] on [system]. Pure, so
/// a test can check the right one is chosen for each.
pub fn plan(action: Action, system: System) -> (&'static str, Vec<String>) {
    let sh = |script: &str| ("sh", vec!["-c".to_owned(), script.to_owned()]);
    let words = |program: &'static str, args: &[&str]| (program, args.iter().map(|a| (*a).to_owned()).collect());
    match (system, action) {
        // logind, as the person's own desktop asks it (systemd first, the
        // older commands where there is none). Never asking for a password
        // on the computer's screen: the answer is yes or no.
        (System::Linux, Action::Sleep) => sh("systemctl --no-ask-password suspend || loginctl --no-ask-password suspend"),
        (System::Linux, Action::Restart) => sh("systemctl --no-ask-password reboot || shutdown -r now"),
        (System::Linux, Action::ShutDown) => sh("systemctl --no-ask-password poweroff || shutdown -h now"),
        // Windows' own: sleep (it hibernates instead where hibernation is
        // on, which is Windows' choice), and a ten second countdown dialog
        // with the notice before a restart or a shutdown.
        (System::Windows, Action::Sleep) => words("rundll32.exe", &["powrprof.dll,SetSuspendState", "0,1,0"]),
        (System::Windows, Action::Restart) => words("shutdown", &["/r", "/t", "10", "/c", action.notice()]),
        (System::Windows, Action::ShutDown) => words("shutdown", &["/s", "/t", "10", "/c", action.notice()]),
        (System::Mac, Action::Sleep) => words("pmset", &["sleepnow"]),
        (System::Mac, Action::Restart) => words("shutdown", &["-r", "now"]),
        (System::Mac, Action::ShutDown) => words("shutdown", &["-h", "now"]),
    }
}

/// Why the computer won't do it, in the server's word.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// The system would only do it for the service (or with a password at
    /// the computer): this agent runs as the person signed in.
    NeedsService,
    /// The system refuses it outright, the service included.
    NotAllowed,
    /// It has no such state (a computer that can't sleep).
    Unsupported,
}

impl Refusal {
    pub fn word(self) -> &'static str {
        match self {
            Refusal::NeedsService => "needs_service",
            Refusal::NotAllowed => "not_allowed",
            Refusal::Unsupported => "unsupported",
        }
    }
}

/// What logind's CanSuspend, CanReboot or CanPowerOff answer means for an
/// agent that is or isn't the [service]: "yes" goes ahead; "na" is a
/// computer without it; "challenge" (a password would be asked at the
/// computer) and "no" are refusals. No answer (no logind, no busctl): tried
/// anyway, and what the command says decides.
pub fn verdict(can: Option<&str>, service: bool) -> Result<(), Refusal> {
    match can {
        Some("yes") | None => Ok(()),
        Some("na") => Err(Refusal::Unsupported),
        Some(_) if service => Err(Refusal::NotAllowed),
        Some(_) => Err(Refusal::NeedsService),
    }
}

/// logind's method that says whether [action] is allowed for whoever asks.
pub fn can_method(action: Action) -> &'static str {
    match action {
        Action::Sleep => "CanSuspend",
        Action::Restart => "CanReboot",
        Action::ShutDown => "CanPowerOff",
    }
}

/// Reads `busctl call`'s answer (`s "yes"`).
pub fn parse_can(out: &str) -> Option<String> {
    let word = out.trim().strip_prefix("s ")?.trim().trim_matches('"');
    (!word.is_empty()).then(|| word.to_owned())
}

/// Whether the system would let this agent do [action], asked of logind;
/// None where that can't be asked.
fn can(action: Action) -> Option<String> {
    if System::this() != System::Linux {
        return None;
    }
    let out = Command::new("busctl")
        .args(["--system", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", can_method(action)])
        .output()
        .ok()?;
    out.status.success().then(|| parse_can(&String::from_utf8_lossy(&out.stdout))).flatten()
}

/// Whether the server is answered before the command runs: wherever the
/// computer may be gone before an answer could leave it (asleep in a
/// moment, or its services stopping). Windows counts ten seconds down
/// before a restart or shutdown, so there the command's own verdict is
/// waited for first.
pub fn answers_first(action: Action, system: System) -> bool {
    !(system == System::Windows && action != Action::Sleep)
}

/// Whether nothing is to be run (see the module's comment).
fn dry_run() -> bool {
    std::env::var_os("PERISCOPE_POWER_DRY_RUN").is_some_and(|v| !v.is_empty())
}

/// Answers ready for the server, sent on the connection's next turn.
static OUTBOX: Mutex<Vec<String>> = Mutex::new(Vec::new());

/// What's ready for the server.
pub fn drain() -> Vec<String> {
    std::mem::take(&mut *OUTBOX.lock().unwrap())
}

fn say(message: Value) {
    OUTBOX.lock().unwrap().push(message.to_string());
}

/// Runs the plan and waits a moment for it to fail: Err with why when it
/// exits unhappily at once, Ok when it succeeded or is still at it (a
/// sleep's call only returns after the computer wakes).
fn run(action: Action) -> Result<(), String> {
    let (program, args) = plan(action, System::this());
    if dry_run() {
        logln!("dry run: would run `{program} {}`", args.join(" "));
        return Ok(());
    }
    notify(action);
    let mut cmd = Command::new(program);
    cmd.args(&args).stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::piped());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    let mut child = cmd.spawn().map_err(|e| format!("couldn't run {program}: {e}"))?;
    let until = std::time::Instant::now() + Duration::from_millis(1500);
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => return Ok(()),
            Ok(Some(status)) => {
                let mut said = String::new();
                if let Some(mut err) = child.stderr.take() {
                    use std::io::Read;
                    let _ = err.read_to_string(&mut said);
                }
                let said = said.lines().map(str::trim).filter(|l| !l.is_empty()).next_back().unwrap_or("").to_owned();
                return Err(if said.is_empty() { format!("{program} ended with {status}") } else { said });
            }
            Ok(None) if std::time::Instant::now() >= until => return Ok(()),
            Ok(None) => std::thread::sleep(Duration::from_millis(50)),
            Err(e) => return Err(e.to_string()),
        }
    }
}

/// The notice for whoever is at the computer, best effort, where the
/// command itself carries none (Windows' shutdown shows its own).
fn notify(action: Action) {
    match System::this() {
        System::Linux => {
            let _ = Command::new("wall").arg(action.notice()).stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null()).spawn();
        }
        System::Mac => {
            let _ = Command::new("osascript").args(["-e", &format!("display notification \"{}\" with title \"Periscope\"", action.notice())]).spawn();
        }
        System::Windows => {}
    }
}

/// Carries out the server's request [id]: [action] for [by], from an agent
/// that is or isn't the [service]. Answered `{"type":"power","id",...}`
/// with `ok`, or `why` (a [Refusal]'s word, or "failed" with `detail`); a
/// command that fails after the server was already told yes is said again
/// as `{"type":"power_failed"}`, for Activity.
pub fn start(id: Value, action: &str, by: &str, service: bool) {
    let Some(action) = Action::parse(action) else {
        say(json!({ "type": "power", "id": id, "ok": false, "why": "failed", "detail": "This agent doesn't know that action." }));
        return;
    };
    let by = by.to_owned();
    let _ = std::thread::Builder::new().name("power".into()).spawn(move || {
        let what = action.word();
        if let Err(no) = verdict(can(action).as_deref(), service) {
            logln!("{by} asked this computer to {what}, but the system won't allow it ({})", no.word());
            say(json!({ "type": "power", "id": id, "ok": false, "why": no.word() }));
            return;
        }
        logln!("{by} asks this computer to {what}");
        if answers_first(action, System::this()) {
            say(json!({ "type": "power", "id": id, "ok": true }));
            // Long enough for the answer to leave on the connection's next turn.
            if !dry_run() {
                std::thread::sleep(Duration::from_millis(1500));
            }
            if let Err(why) = run(action) {
                logln!("couldn't {what}: {why}");
                say(json!({ "type": "power_failed", "action": what, "detail": why }));
            }
        } else {
            match run(action) {
                Ok(()) => say(json!({ "type": "power", "id": id, "ok": true })),
                Err(why) => {
                    logln!("couldn't {what}: {why}");
                    say(json!({ "type": "power", "id": id, "ok": false, "why": "failed", "detail": why }));
                }
            }
        }
    });
}

/// Restart and Reconnect as servers before Power ask for it (a bare
/// "restart" with nothing to answer).
pub fn restart() -> std::io::Result<()> {
    run(Action::Restart).map_err(std::io::Error::other)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(action: Action, system: System) -> String {
        let (program, args) = plan(action, system);
        format!("{program} {}", args.join(" "))
    }

    #[test]
    fn each_action_runs_its_own_command_on_each_system() {
        // Linux: logind through systemctl, never asking for a password at
        // the computer, with the older command behind it.
        assert_eq!(line(Action::Sleep, System::Linux), "sh -c systemctl --no-ask-password suspend || loginctl --no-ask-password suspend");
        assert_eq!(line(Action::Restart, System::Linux), "sh -c systemctl --no-ask-password reboot || shutdown -r now");
        assert_eq!(line(Action::ShutDown, System::Linux), "sh -c systemctl --no-ask-password poweroff || shutdown -h now");
        // Windows: its own sleep, and shutdown's countdown with the notice.
        assert_eq!(line(Action::Sleep, System::Windows), "rundll32.exe powrprof.dll,SetSuspendState 0,1,0");
        assert_eq!(line(Action::Restart, System::Windows), "shutdown /r /t 10 /c Periscope is restarting this computer now.");
        assert_eq!(line(Action::ShutDown, System::Windows), "shutdown /s /t 10 /c Periscope is shutting this computer down now.");
        assert_eq!(line(Action::Sleep, System::Mac), "pmset sleepnow");
        assert_eq!(line(Action::Restart, System::Mac), "shutdown -r now");
        assert_eq!(line(Action::ShutDown, System::Mac), "shutdown -h now");
    }

    #[test]
    fn a_restart_never_shuts_down_and_a_sleep_does_neither() {
        for system in [System::Linux, System::Windows, System::Mac] {
            let restart = line(Action::Restart, system);
            assert!(!restart.contains("/s ") && !restart.contains("-h ") && !restart.contains("poweroff"), "{restart}");
            let sleep = line(Action::Sleep, system);
            assert!(!sleep.contains("shutdown") && !sleep.contains("reboot") && !sleep.contains("poweroff"), "{sleep}");
            let off = line(Action::ShutDown, system);
            assert!(!off.contains("/r ") && !off.contains("-r ") && !off.contains("reboot"), "{off}");
        }
    }

    #[test]
    fn the_servers_words() {
        for action in [Action::Sleep, Action::Restart, Action::ShutDown] {
            assert_eq!(Action::parse(action.word()), Some(action));
        }
        assert_eq!(Action::parse("hibernate"), None);
        assert_eq!(Action::parse(""), None);
    }

    #[test]
    fn what_logind_says_decides() {
        // Allowed, for the service and for a person alone at the computer.
        assert_eq!(verdict(Some("yes"), true), Ok(()));
        assert_eq!(verdict(Some("yes"), false), Ok(()));
        // Nothing to ask (no logind): tried, and the command's word decides.
        assert_eq!(verdict(None, false), Ok(()));
        // A password would be asked at the computer, or it's forbidden: an
        // agent that isn't the service says the service could.
        assert_eq!(verdict(Some("challenge"), false), Err(Refusal::NeedsService));
        assert_eq!(verdict(Some("no"), false), Err(Refusal::NeedsService));
        assert_eq!(verdict(Some("no"), true), Err(Refusal::NotAllowed));
        // A computer that can't sleep.
        assert_eq!(verdict(Some("na"), true), Err(Refusal::Unsupported));
        assert_eq!(verdict(Some("na"), false), Err(Refusal::Unsupported));
    }

    #[test]
    fn asks_logind_the_matching_question_and_reads_its_answer() {
        assert_eq!(can_method(Action::Sleep), "CanSuspend");
        assert_eq!(can_method(Action::Restart), "CanReboot");
        assert_eq!(can_method(Action::ShutDown), "CanPowerOff");
        assert_eq!(parse_can("s \"yes\"\n").as_deref(), Some("yes"));
        assert_eq!(parse_can("s \"challenge\"").as_deref(), Some("challenge"));
        assert_eq!(parse_can(""), None);
        assert_eq!(parse_can("b true"), None);
    }

    #[test]
    fn the_answer_leaves_before_the_computer_does() {
        for system in [System::Linux, System::Mac] {
            for action in [Action::Sleep, Action::Restart, Action::ShutDown] {
                assert!(answers_first(action, system));
            }
        }
        assert!(answers_first(Action::Sleep, System::Windows));
        // Windows counts down ten seconds: shutdown's own verdict first.
        assert!(!answers_first(Action::Restart, System::Windows));
        assert!(!answers_first(Action::ShutDown, System::Windows));
    }
}
