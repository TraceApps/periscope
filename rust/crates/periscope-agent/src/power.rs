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
    /// Windows, from the service: Safe Mode with Networking, once (see
    /// win/safe_mode.rs).
    RestartSafe,
    ShutDown,
}

impl Action {
    /// From the server's word for it.
    pub fn parse(word: &str) -> Option<Action> {
        match word {
            "sleep" => Some(Action::Sleep),
            "restart" => Some(Action::Restart),
            "restart_safe" => Some(Action::RestartSafe),
            "shutdown" => Some(Action::ShutDown),
            _ => None,
        }
    }

    /// The server's word for it.
    pub fn word(self) -> &'static str {
        match self {
            Action::Sleep => "sleep",
            Action::Restart => "restart",
            Action::RestartSafe => "restart_safe",
            Action::ShutDown => "shutdown",
        }
    }

    /// What whoever is at the computer is told as it goes.
    fn notice(self) -> &'static str {
        match self {
            Action::Sleep => "Periscope is putting this computer to sleep now.",
            Action::Restart => "Periscope is restarting this computer now.",
            Action::RestartSafe => "Periscope is restarting this computer in Safe Mode now.",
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

/// How [action] is carried out on a system: a program with its arguments,
/// or, for Windows' Sleep, its own call.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Plan {
    Run(&'static str, Vec<String>),
    /// `SetSuspendState(FALSE, FALSE, FALSE)`: sleep (not hibernate), not
    /// forced, wake events kept (Wake needs them). Called itself, not
    /// through rundll32, which hands a function its own (window, instance,
    /// command line, show) arguments: "0,1,0" was never read, and the
    /// window handle was taken for "hibernate" and a pointer's byte for
    /// "no wake events", with rundll32 ending happily whatever happened.
    WindowsSuspend,
    /// Restart in Safe Mode: the service listed for Safe Mode with
    /// Networking and the next start set to it (win/safe_mode.rs), then
    /// shutdown's countdown with the notice; both undone if that can't
    /// start.
    WindowsSafeRestart(Vec<String>),
    /// Nothing this system has (Safe Mode anywhere but Windows).
    Nothing,
}

impl std::fmt::Display for Plan {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Plan::Run(program, args) => write!(f, "{program} {}", args.join(" ")),
            Plan::WindowsSuspend => f.write_str("SetSuspendState(FALSE, FALSE, FALSE)"),
            Plan::WindowsSafeRestart(args) => write!(f, "bcdedit /set {{current}} safeboot network; shutdown {}", args.join(" ")),
            Plan::Nothing => f.write_str("nothing"),
        }
    }
}

/// What carries out [action] on [system]. Pure, so a test can check the
/// right one is chosen for each.
pub fn plan(action: Action, system: System) -> Plan {
    let sh = |script: &str| Plan::Run("sh", vec!["-c".to_owned(), script.to_owned()]);
    let words = |program: &'static str, args: &[&str]| Plan::Run(program, args.iter().map(|a| (*a).to_owned()).collect());
    match (system, action) {
        // logind, as the person's own desktop asks it (systemd first, the
        // older commands where there is none). Never asking for a password
        // on the computer's screen: the answer is yes or no.
        (System::Linux, Action::Sleep) => sh("systemctl --no-ask-password suspend || loginctl --no-ask-password suspend"),
        (System::Linux, Action::Restart) => sh("systemctl --no-ask-password reboot || shutdown -r now"),
        (System::Linux, Action::ShutDown) => sh("systemctl --no-ask-password poweroff || shutdown -h now"),
        // Windows' own sleep, and a ten second countdown dialog with the
        // notice before a restart or a shutdown (shutdown.exe enables the
        // privilege it needs itself and ends unhappily, with why, when it
        // can't).
        (System::Windows, Action::Sleep) => Plan::WindowsSuspend,
        (System::Windows, Action::Restart) => words("shutdown", &["/r", "/t", "10", "/c", action.notice()]),
        (System::Windows, Action::RestartSafe) => Plan::WindowsSafeRestart(["/r", "/t", "10", "/c", action.notice()].iter().map(|a| (*a).to_owned()).collect()),
        (System::Linux | System::Mac, Action::RestartSafe) => Plan::Nothing,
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
        Action::Restart | Action::RestartSafe => "CanReboot",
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

/// Whether the system would let this agent, which is or isn't the
/// [service], do [action], asked before anything runs: `Ok(true)` when it
/// says yes, `Ok(false)` when it can't be asked (then the command's own
/// verdict decides), or the refusal.
fn precheck(action: Action, service: bool) -> Result<bool, Refusal> {
    if action == Action::RestartSafe {
        safe_verdict(System::this(), service)?;
    }
    match System::this() {
        System::Linux => {
            let said = can(action);
            verdict(said.as_deref(), service).map(|()| said.is_some())
        }
        System::Mac => mac_verdict(action, service).map(|()| true),
        System::Windows => windows_precheck(action),
    }
}

/// Restart in Safe Mode: Windows only (nowhere else has it), and only from
/// the service, which alone is started in Safe Mode (so the computer comes
/// back to Periscope) and may change how it starts.
pub fn safe_verdict(system: System, service: bool) -> Result<(), Refusal> {
    match (system, service) {
        (System::Windows, true) => Ok(()),
        (System::Windows, false) => Err(Refusal::NeedsService),
        _ => Err(Refusal::Unsupported),
    }
}

/// On a Mac, `pmset sleepnow` is anyone's, but `shutdown` is only root's:
/// an agent that isn't the service (which runs as root there) is refused
/// before anything is said to be going.
pub fn mac_verdict(action: Action, service: bool) -> Result<(), Refusal> {
    if action == Action::Sleep || service {
        Ok(())
    } else {
        Err(Refusal::NeedsService)
    }
}

#[cfg(windows)]
fn windows_precheck(action: Action) -> Result<bool, Refusal> {
    if action != Action::Sleep {
        // shutdown.exe's own verdict is waited for (answers_first).
        return Ok(false);
    }
    // Sleep: the privilege it needs, and a sleep state to go to.
    if let Err(why) = win::shutdown_privilege() {
        logln!("can't put this computer to sleep: {why}");
        return Err(Refusal::NotAllowed);
    }
    if !win::can_suspend() {
        return Err(Refusal::Unsupported);
    }
    Ok(true)
}

#[cfg(not(windows))]
fn windows_precheck(_: Action) -> Result<bool, Refusal> {
    Ok(false)
}

/// Whether the server is answered before the command runs: only once the
/// system has said yes ([checked]), and wherever the computer may be gone
/// before an answer could leave it (asleep in a moment, or its services
/// stopping). Windows counts ten seconds down before a restart or
/// shutdown, so there the command's own verdict is waited for first; and
/// where nothing could be asked first, the command's verdict decides
/// (if the computer is gone before that answer leaves, the server says it
/// was asked, not done).
pub fn answers_first(action: Action, system: System, checked: bool) -> bool {
    checked && !(system == System::Windows && action != Action::Sleep)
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
    let dry = dry_run();
    if !dry {
        notify(action);
    }
    // A normal restart from Safe Mode (Restart Normally): the setting the
    // service cleared as it started is cleared again, in case that failed.
    #[cfg(windows)]
    if action == Action::Restart && !dry && crate::boot::safe_mode()
        && let Err(e) = crate::win::safe_mode::clear()
    {
        logln!("{e:#}");
    }
    perform(plan(action, System::this()), dry)
}

/// Carries out [step], or, [dry], only logs it.
fn perform(step: Plan, dry: bool) -> Result<(), String> {
    if dry {
        logln!("dry run: would run `{step}`");
        return Ok(());
    }
    let (program, args) = match step {
        Plan::Run(program, args) => (program, args),
        Plan::WindowsSuspend => return windows_suspend(),
        Plan::WindowsSafeRestart(args) => return windows_safe_restart(args),
        Plan::Nothing => return Err("this computer has no Safe Mode".to_owned()),
    };
    spawn_and_wait(program, &args)
}

/// Runs [program] and waits a moment for it to fail (see [run]).
fn spawn_and_wait(program: &str, args: &[String]) -> Result<(), String> {
    let mut cmd = Command::new(program);
    cmd.args(args).stdin(std::process::Stdio::null()).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::piped());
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

#[cfg(windows)]
fn windows_suspend() -> Result<(), String> {
    win::shutdown_privilege()?;
    win::suspend()
}

#[cfg(not(windows))]
fn windows_suspend() -> Result<(), String> {
    Err("Windows' sleep is only on Windows".to_owned())
}

/// Safe Mode set for the next start, then shutdown's countdown; Safe Mode
/// undone if the restart can't be started.
#[cfg(windows)]
fn windows_safe_restart(args: Vec<String>) -> Result<(), String> {
    crate::win::safe_mode::arm().map_err(|e| format!("{e:#}"))?;
    spawn_and_wait("shutdown", &args).inspect_err(|_| crate::win::safe_mode::disarm())
}

#[cfg(not(windows))]
fn windows_safe_restart(_: Vec<String>) -> Result<(), String> {
    Err("Safe Mode is only on Windows".to_owned())
}

/// Windows' own sleep, called directly (Plan::WindowsSuspend).
#[cfg(windows)]
mod win {
    use windows::Win32::Foundation::{CloseHandle, GetLastError, HANDLE, LUID};
    use windows::Win32::Security::{AdjustTokenPrivileges, LUID_AND_ATTRIBUTES, LookupPrivilegeValueW, SE_PRIVILEGE_ENABLED, SE_SHUTDOWN_NAME, TOKEN_ADJUST_PRIVILEGES, TOKEN_PRIVILEGES, TOKEN_QUERY};
    use windows::Win32::System::Power::{IsPwrSuspendAllowed, SetSuspendState};
    use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};

    /// Turns on SeShutdownPrivilege in this process's token, which
    /// SetSuspendState needs (the service has it; a person usually does
    /// too, turned off until asked for). Err with Windows' words when it
    /// isn't this account's to have.
    pub fn shutdown_privilege() -> Result<(), String> {
        unsafe {
            let mut token = HANDLE::default();
            OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &mut token).map_err(|e| e.message())?;
            let mut luid = LUID::default();
            let looked = LookupPrivilegeValueW(None, SE_SHUTDOWN_NAME, &mut luid);
            let adjusted = looked.and_then(|()| {
                let wanted = TOKEN_PRIVILEGES { PrivilegeCount: 1, Privileges: [LUID_AND_ATTRIBUTES { Luid: luid, Attributes: SE_PRIVILEGE_ENABLED }] };
                AdjustTokenPrivileges(token, false, Some(&wanted), 0, None, None)
            });
            // AdjustTokenPrivileges succeeds without granting what the
            // account doesn't hold: ERROR_NOT_ALL_ASSIGNED (1300) says so.
            let missing = adjusted.is_ok() && GetLastError().0 == 1300;
            let _ = CloseHandle(token);
            adjusted.map_err(|e| e.message())?;
            if missing {
                return Err("this account isn't allowed to shut the computer down or put it to sleep".to_owned());
            }
            Ok(())
        }
    }

    /// Whether the computer has a sleep state to go to (not a computer
    /// whose firmware or Modern Standby leaves it none).
    pub fn can_suspend() -> bool {
        unsafe { IsPwrSuspendAllowed() }
    }

    /// Sleep: returns once the computer is awake again, or at once with
    /// Windows' reason when it won't go.
    pub fn suspend() -> Result<(), String> {
        unsafe {
            if SetSuspendState(false, false, false) {
                return Ok(());
            }
            let error = windows::core::Error::from_thread();
            let said = error.message();
            Err(if said.trim().is_empty() { format!("Windows wouldn't sleep ({:#x})", error.code().0) } else { said.trim().to_owned() })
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
        let checked = match precheck(action, service) {
            Ok(checked) => checked,
            Err(no) => {
                logln!("{by} asked this computer to {what}, but the system won't allow it ({})", no.word());
                say(json!({ "type": "power", "id": id, "ok": false, "why": no.word() }));
                return;
            }
        };
        logln!("{by} asks this computer to {what}");
        if answers_first(action, System::this(), checked) {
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
    /// A restart that can't start leaves nothing set: on a Windows test
    /// machine as an administrator (see win::safe_mode's tests).
    #[cfg(windows)]
    #[test]
    #[ignore = "sets and clears this computer's next start: a test VM only"]
    fn a_safe_restart_that_cannot_start_is_undone() {
        // shutdown refuses an unknown switch, after Safe Mode was set.
        let e = windows_safe_restart(vec!["/no-such-switch".into()]).unwrap_err();
        assert!(!e.is_empty());
        let out = std::process::Command::new("bcdedit").args(["/enum", "{current}"]).output().unwrap();
        assert!(!String::from_utf8_lossy(&out.stdout).lines().any(|l| l.trim_start().starts_with("safeboot")), "safeboot undone");
        let key = format!(r"HKLM\{}", crate::win::safe_mode::safe_boot_key());
        assert!(!std::process::Command::new("reg").args(["query", &key]).output().unwrap().status.success(), "listing undone");
    }

    use super::*;

    fn line(action: Action, system: System) -> String {
        plan(action, system).to_string()
    }

    #[test]
    fn each_action_runs_its_own_command_on_each_system() {
        // Linux: logind through systemctl, never asking for a password at
        // the computer, with the older command behind it.
        assert_eq!(line(Action::Sleep, System::Linux), "sh -c systemctl --no-ask-password suspend || loginctl --no-ask-password suspend");
        assert_eq!(line(Action::Restart, System::Linux), "sh -c systemctl --no-ask-password reboot || shutdown -r now");
        assert_eq!(line(Action::ShutDown, System::Linux), "sh -c systemctl --no-ask-password poweroff || shutdown -h now");
        // Windows: its own sleep, called itself (never through rundll32,
        // whose "0,1,0" is never read), and shutdown's countdown with the
        // notice.
        assert_eq!(plan(Action::Sleep, System::Windows), Plan::WindowsSuspend);
        assert_eq!(line(Action::Sleep, System::Windows), "SetSuspendState(FALSE, FALSE, FALSE)");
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
    fn the_answer_leaves_before_the_computer_does_only_once_the_system_said_yes() {
        for system in [System::Linux, System::Mac] {
            for action in [Action::Sleep, Action::Restart, Action::ShutDown] {
                assert!(answers_first(action, system, true));
                // Nothing could be asked first: the command's verdict decides.
                assert!(!answers_first(action, system, false));
            }
        }
        assert!(answers_first(Action::Sleep, System::Windows, true));
        // Windows counts down ten seconds: shutdown's own verdict first.
        assert!(!answers_first(Action::Restart, System::Windows, true));
        assert!(!answers_first(Action::ShutDown, System::Windows, true));
    }

    #[test]
    fn safe_mode_is_windows_from_the_service_and_once() {
        assert_eq!(Action::parse("restart_safe"), Some(Action::RestartSafe));
        assert_eq!(Action::RestartSafe.word(), "restart_safe");
        // Safe Mode set for the next start, then the same countdown as a
        // restart, never a shutdown.
        assert_eq!(
            line(Action::RestartSafe, System::Windows),
            "bcdedit /set {current} safeboot network; shutdown /r /t 10 /c Periscope is restarting this computer in Safe Mode now."
        );
        // Nowhere else has it: nothing would run.
        assert_eq!(plan(Action::RestartSafe, System::Linux), Plan::Nothing);
        assert_eq!(plan(Action::RestartSafe, System::Mac), Plan::Nothing);
        assert_eq!(safe_verdict(System::Windows, true), Ok(()));
        assert_eq!(safe_verdict(System::Windows, false), Err(Refusal::NeedsService));
        assert_eq!(safe_verdict(System::Linux, true), Err(Refusal::Unsupported));
        assert_eq!(safe_verdict(System::Mac, true), Err(Refusal::Unsupported));
        // Windows counts down first: shutdown's own verdict is waited for.
        assert!(!answers_first(Action::RestartSafe, System::Windows, true));
        assert_eq!(perform(Plan::Nothing, false), Err("this computer has no Safe Mode".to_owned()));
    }

    #[test]
    fn a_mac_shuts_down_only_from_the_service() {
        assert_eq!(mac_verdict(Action::Sleep, false), Ok(()));
        assert_eq!(mac_verdict(Action::Restart, false), Err(Refusal::NeedsService));
        assert_eq!(mac_verdict(Action::ShutDown, false), Err(Refusal::NeedsService));
        assert_eq!(mac_verdict(Action::Restart, true), Ok(()));
        assert_eq!(mac_verdict(Action::ShutDown, true), Ok(()));
    }

    // PERISCOPE_POWER_DRY_RUN: nothing runs (the rig's agent runs on the
    // machine it would otherwise switch off). The same command, not dry,
    // does run: the marker is how a test can tell.
    #[cfg(unix)]
    #[test]
    fn a_dry_run_runs_nothing() {
        let marker = std::env::temp_dir().join(format!("periscope-power-dry-{}", std::process::id()));
        let _ = std::fs::remove_file(&marker);
        let touch = || Plan::Run("sh", vec!["-c".to_owned(), format!("touch '{}'", marker.display())]);
        assert_eq!(perform(touch(), true), Ok(()));
        std::thread::sleep(Duration::from_millis(200));
        assert!(!marker.exists(), "a dry run ran the command");
        assert_eq!(perform(touch(), false), Ok(()));
        assert!(marker.exists(), "not dry, the command runs");
        let _ = std::fs::remove_file(&marker);
        // Windows' own sleep is never called on a dry run either.
        assert_eq!(perform(Plan::WindowsSuspend, true), Ok(()));
    }
}
