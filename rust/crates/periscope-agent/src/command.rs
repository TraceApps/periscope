//! Run Command: a command the server sends, for someone who manages this
//! computer (its owner or an admin, from the Computers page or the
//! computer's page), run here and answered with what it printed and how it
//! ended. Only over this agent's own connection to the server it joined
//! (which signs in with the computer's secret over TLS), never from a
//! viewer, and never in a help session.
//!
//! The person at the computer can turn it off (Allow Run Command in the
//! settings); the server is told, and runs say Not Allowed. Nothing shows at
//! the computer while a command runs, but the agent's log has each one (and
//! the server's Activity).
//!
//! As which account:
//! * "agent": this agent's own (the Windows service: SYSTEM; the Linux
//!   system service: root; otherwise whoever it runs as);
//! * "user": whoever is signed in at the computer (the services start it in
//!   their session as them; an agent running as a person is that person
//!   already). Nobody signed in: not run, and the server is told so.
//!
//! With the system's shell (PowerShell on Windows, `sh -c` elsewhere), in
//! the account's home folder, nothing to read on its input. What it prints
//! (its output and errors together, in the order they came) goes to the
//! server as it comes, up to [MAX_OUTPUT]. At its time limit, or when
//! stopped, it and everything it started are ended (a job object on
//! Windows, its process group elsewhere).

use std::io::Read;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use serde_json::{Value, json};

/// How much of what a command prints is sent; the rest is cut.
pub const MAX_OUTPUT: usize = 256 * 1024;
/// The longest a command may run, whatever it's sent with.
const MAX_TIMEOUT: u64 = 600;
/// How often what it printed goes up while it runs.
const FLUSH_EVERY: Duration = Duration::from_millis(250);
/// After it ended, how long what it left running may keep its output open
/// before it's no longer read.
const AFTER_EXIT: Duration = Duration::from_secs(1);

/// What's ready for the server.
static OUTBOX: Mutex<Vec<String>> = Mutex::new(Vec::new());
/// The runs going now, by the server's number, and their stop switches.
static RUNNING: Mutex<Vec<(i64, std::sync::Arc<AtomicBool>)>> = Mutex::new(Vec::new());

/// Whether Run Command is allowed here (Allow Run Command in the settings).
pub fn allowed() -> bool {
    !crate::access::Access::load().run_command_off
}

/// Whether a run is going (the server connection then turns quickly, so
/// what it prints shows soon).
pub fn running() -> bool {
    !RUNNING.lock().unwrap().is_empty()
}

/// What's ready for the server, taken.
pub fn drain() -> Vec<String> {
    std::mem::take(&mut *OUTBOX.lock().unwrap())
}

fn say(message: Value) {
    OUTBOX.lock().unwrap().push(message.to_string());
}

/// The account a command runs as here, by the server's word for it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RunAs {
    Agent,
    User,
}

impl RunAs {
    pub fn parse(word: &str) -> Option<RunAs> {
        match word {
            "agent" => Some(RunAs::Agent),
            "user" => Some(RunAs::User),
            _ => None,
        }
    }
}

/// What PowerShell is given for [command]: what it prints in UTF-8, no
/// progress bars, and its errors as plain lines among its output, in order
/// (with -EncodedCommand and its output taken, PowerShell would otherwise
/// write them as CLIXML), keeping its exit code (`exit 3`, or a program's).
#[cfg_attr(not(windows), allow(dead_code))]
fn powershell_script(command: &str) -> String {
    format!(
        "$ProgressPreference='SilentlyContinue'; [Console]::OutputEncoding=[Text.Encoding]::UTF8; $OutputEncoding=[Text.Encoding]::UTF8\n\
         & {{\n{command}\n}} 2>&1 | ForEach-Object {{ if ($_ -is [System.Management.Automation.ErrorRecord]) {{ \"$_\" }} else {{ $_ }} }} | Out-String -Stream\n\
         if ($LASTEXITCODE) {{ exit $LASTEXITCODE }}"
    )
}

/// Starts run [id] of [command], asked by [by]: answered on later turns
/// ([drain]).
pub fn start(id: i64, command: &str, run_as: &str, timeout: u64, by: &str) {
    let Some(run_as) = RunAs::parse(run_as) else {
        say(json!({ "type": "command_done", "id": id, "state": "error" }));
        return;
    };
    if !allowed() {
        logln!("{by} asked to run a command (run {id}), but Allow Run Command is off here");
        say(json!({ "type": "command_done", "id": id, "state": "not_allowed" }));
        return;
    }
    let stop = std::sync::Arc::new(AtomicBool::new(false));
    RUNNING.lock().unwrap().push((id, stop.clone()));
    let command = command.to_owned();
    let by = by.to_owned();
    let timeout = Duration::from_secs(timeout.clamp(1, MAX_TIMEOUT));
    std::thread::spawn(move || {
        let done = run(id, &command, run_as, timeout, &by, &stop);
        RUNNING.lock().unwrap().retain(|(r, _)| *r != id);
        say(done);
    });
}

/// Stops run [id], if it's going here.
pub fn stop(id: i64, by: &str) {
    if let Some((_, stop)) = RUNNING.lock().unwrap().iter().find(|(r, _)| *r == id) {
        logln!("{by} stopped run {id}");
        stop.store(true, Ordering::SeqCst);
    }
}

/// Runs it to the end; how it ended, for the server.
fn run(id: i64, command: &str, run_as: RunAs, timeout: Duration, by: &str, stop: &AtomicBool) -> Value {
    let first = command.trim().lines().next().unwrap_or("").chars().take(120).collect::<String>();
    let mut child = match spawn(command, run_as) {
        Ok(c) => c,
        Err(Refused::NoUser) => {
            logln!("{by} asked to run a command as the person signed in (run {id}), but nobody is signed in");
            return json!({ "type": "command_done", "id": id, "state": "no_user" });
        }
        Err(Refused::Failed(why)) => {
            logln!("couldn't start run {id} for {by}: {why}");
            say(json!({ "type": "command_output", "id": id, "data": format!("{why}\n") }));
            return json!({ "type": "command_done", "id": id, "state": "error" });
        }
    };
    logln!("{by} ran a command as {} (run {id}): {first}", child.account);
    say(json!({ "type": "command_started", "id": id, "account": child.account }));
    // What it prints, read on its own thread so a long wait never stalls it.
    let (tx, rx) = mpsc::channel::<Vec<u8>>();
    let mut reader = child.output.take().expect("its output");
    std::thread::spawn(move || {
        let mut buf = [0u8; 16 * 1024];
        loop {
            match reader.read(&mut buf) {
                Ok(0) | Err(_) => break,
                Ok(n) => {
                    if tx.send(buf[..n].to_vec()).is_err() {
                        break;
                    }
                }
            }
        }
    });
    let started = Instant::now();
    let mut out = Output::default();
    let mut flushed = Instant::now();
    let mut ended: Option<(&str, Option<i64>)> = None;
    let mut exited_at: Option<Instant> = None;
    loop {
        match rx.recv_timeout(Duration::from_millis(50)) {
            Ok(bytes) => out.take(&bytes),
            // Everything holding its output open is gone.
            Err(mpsc::RecvTimeoutError::Disconnected) if ended.is_some() => break,
            Err(_) => {}
        }
        if flushed.elapsed() >= FLUSH_EVERY {
            out.send(id);
            flushed = Instant::now();
        }
        if ended.is_none() {
            if let Some(code) = child.exited() {
                ended = Some(if code == Some(0) { ("done", code) } else { ("failed", code) });
                exited_at = Some(Instant::now());
            } else if stop.load(Ordering::SeqCst) {
                child.kill();
                ended = Some(("stopped", None));
                exited_at = Some(Instant::now());
            } else if started.elapsed() >= timeout {
                child.kill();
                ended = Some(("timed_out", None));
                exited_at = Some(Instant::now());
            }
        } else if exited_at.is_some_and(|at| at.elapsed() >= AFTER_EXIT) {
            // Something it started still holds its output: not waited for.
            while let Ok(bytes) = rx.try_recv() {
                out.take(&bytes);
            }
            break;
        }
    }
    out.finish();
    out.send(id);
    child.reap();
    let (state, exit) = ended.unwrap_or(("error", None));
    logln!("run {id} {state}{}", exit.map(|e| format!(" (exit {e})")).unwrap_or_default());
    json!({ "type": "command_done", "id": id, "state": state, "exit": exit, "cut": out.cut })
}

/// What it printed, as text for the server: kept to [MAX_OUTPUT] bytes, a
/// character split between two reads put together first.
#[derive(Default)]
struct Output {
    /// Ready to send.
    ready: String,
    /// The start of a character whose rest hasn't come yet.
    partial: Vec<u8>,
    /// Bytes kept so far.
    kept: usize,
    cut: bool,
}

impl Output {
    fn take(&mut self, bytes: &[u8]) {
        self.partial.extend_from_slice(bytes);
        let text = match std::str::from_utf8(&self.partial) {
            Ok(t) => {
                let t = t.to_owned();
                self.partial.clear();
                t
            }
            Err(e) if e.error_len().is_none() => {
                // Ends mid-character: the rest waits for the next read.
                let good = e.valid_up_to();
                let t = String::from_utf8_lossy(&self.partial[..good]).into_owned();
                self.partial.drain(..good);
                t
            }
            Err(_) => {
                let t = String::from_utf8_lossy(&self.partial).into_owned();
                self.partial.clear();
                t
            }
        };
        self.keep(&text);
    }

    fn keep(&mut self, text: &str) {
        if self.cut {
            return;
        }
        let room = MAX_OUTPUT - self.kept;
        if text.len() <= room {
            self.ready.push_str(text);
            self.kept += text.len();
            return;
        }
        let mut end = room;
        while !text.is_char_boundary(end) {
            end -= 1;
        }
        self.ready.push_str(&text[..end]);
        self.kept += end;
        self.cut = true;
    }

    /// The end: a character left half written goes as it is.
    fn finish(&mut self) {
        if !self.partial.is_empty() {
            let rest = String::from_utf8_lossy(&std::mem::take(&mut self.partial)).into_owned();
            self.keep(&rest);
        }
    }

    fn send(&mut self, id: i64) {
        if !self.ready.is_empty() {
            say(json!({ "type": "command_output", "id": id, "data": std::mem::take(&mut self.ready) }));
        }
    }
}

/// Why a command didn't start.
#[derive(Debug)]
enum Refused {
    /// As the person signed in, and nobody is.
    NoUser,
    Failed(String),
}

/// A command started: who it runs as, what it prints, and how to end it.
struct Started {
    account: String,
    output: Option<Box<dyn Read + Send>>,
    #[cfg(unix)]
    child: std::process::Child,
    #[cfg(windows)]
    child: win::Child,
}

#[cfg(unix)]
impl Started {
    /// Its exit code once it has ended (None inside: ended by a signal).
    fn exited(&mut self) -> Option<Option<i64>> {
        match self.child.try_wait() {
            Ok(Some(status)) => Some(status.code().map(i64::from)),
            Ok(None) => None,
            Err(_) => Some(None),
        }
    }

    /// Ends it and everything in its process group.
    fn kill(&mut self) {
        // SAFETY: a signal to the group this command leads.
        unsafe {
            libc::kill(-(self.child.id() as i32), libc::SIGKILL);
        }
        let _ = self.child.kill();
    }

    fn reap(&mut self) {
        let _ = self.child.try_wait();
    }
}

/// Starts [command] with the system's shell as [run_as].
#[cfg(unix)]
fn spawn(command: &str, run_as: RunAs) -> Result<Started, Refused> {
    use std::os::unix::process::CommandExt;
    use std::process::{Command, Stdio};
    // SAFETY: plain reads of this process's ids.
    let me = unsafe { libc::geteuid() };
    // The system service (root) runs it as the person signed in when asked;
    // otherwise as itself, whoever that is.
    let person = if run_as == RunAs::User && me == 0 { Some(signed_in().ok_or(Refused::NoUser)?) } else { None };
    let (account, uid, gid, home) = match &person {
        Some(p) => p.clone(),
        None => {
            let (name, home) = own_account(me);
            // SAFETY: as above.
            (name, me, unsafe { libc::getegid() }, home)
        }
    };
    let (reader, writer) = std::io::pipe().map_err(|e| Refused::Failed(format!("couldn't make a pipe: {e}")))?;
    let errors = writer.try_clone().map_err(|e| Refused::Failed(format!("couldn't make a pipe: {e}")))?;
    let mut cmd = Command::new("/bin/sh");
    cmd.arg("-c").arg(command).stdin(Stdio::null()).stdout(writer).stderr(errors).process_group(0);
    if home.is_dir() {
        cmd.current_dir(&home);
    } else {
        cmd.current_dir("/");
    }
    cmd.env("HOME", &home).env("USER", &account).env("LOGNAME", &account);
    if std::env::var_os("PATH").is_none() {
        cmd.env("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
    }
    if let Some((_, uid, gid, _)) = &person {
        let (uid, gid) = (*uid, *gid);
        // The person's own surroundings, not root's.
        cmd.env_clear()
            .env("HOME", &home)
            .env("USER", &account)
            .env("LOGNAME", &account)
            .env("SHELL", "/bin/sh")
            .env("PATH", "/usr/local/bin:/usr/bin:/bin");
        if let Ok(lang) = std::env::var("LANG") {
            cmd.env("LANG", lang);
        }
        let runtime = std::path::PathBuf::from(format!("/run/user/{uid}"));
        if runtime.is_dir() {
            cmd.env("XDG_RUNTIME_DIR", &runtime).env("DBUS_SESSION_BUS_ADDRESS", format!("unix:path={}/bus", runtime.display()));
        }
        let groups = groups_of(&account, gid);
        // SAFETY: only async-signal-safe calls between fork and exec; the
        // group list is made before.
        unsafe {
            cmd.pre_exec(move || {
                if libc::setgroups(groups.len() as _, groups.as_ptr()) != 0 || libc::setgid(gid) != 0 || libc::setuid(uid) != 0 {
                    return Err(std::io::Error::last_os_error());
                }
                Ok(())
            });
        }
    }
    let _ = (uid, gid);
    let child = cmd.spawn().map_err(|e| Refused::Failed(format!("couldn't start /bin/sh: {e}")))?;
    // Ours closed (the command holds its own): the read ends with it.
    drop(cmd);
    Ok(Started { account, output: Some(Box::new(reader)), child })
}

/// The person signed in at the computer: their name, ids and home.
#[cfg(target_os = "linux")]
fn signed_in() -> Option<(String, u32, u32, std::path::PathBuf)> {
    let uid = crate::hostd::console_uid()?;
    let (name, gid, home) = crate::hostd::passwd_of(uid)?;
    Some((name, uid, gid, home))
}

#[cfg(all(unix, not(target_os = "linux")))]
fn signed_in() -> Option<(String, u32, u32, std::path::PathBuf)> {
    None
}

/// This agent's own account's name and home.
#[cfg(unix)]
fn own_account(uid: u32) -> (String, std::path::PathBuf) {
    #[cfg(target_os = "linux")]
    if let Some((name, _, home)) = crate::hostd::passwd_of(uid) {
        return (name, home);
    }
    let name = std::env::var("USER").unwrap_or_else(|_| if uid == 0 { "root".into() } else { uid.to_string() });
    let home = std::env::var_os("HOME").map(std::path::PathBuf::from).unwrap_or_else(|| "/".into());
    (name, home)
}

#[cfg(target_os = "linux")]
fn groups_of(user: &str, gid: u32) -> Vec<libc::gid_t> {
    crate::hostd::groups_of(user, gid)
}

#[cfg(all(unix, not(target_os = "linux")))]
fn groups_of(_user: &str, gid: u32) -> Vec<libc::gid_t> {
    vec![gid]
}

#[cfg(windows)]
impl Started {
    fn exited(&mut self) -> Option<Option<i64>> {
        self.child.exited()
    }

    fn kill(&mut self) {
        self.child.kill();
    }

    fn reap(&mut self) {}
}

#[cfg(windows)]
fn spawn(command: &str, run_as: RunAs) -> Result<Started, Refused> {
    let service = crate::win::paths::service_mode();
    let child = win::spawn(command, run_as == RunAs::User && service).map_err(|e| match e {
        win::Error::NoUser => Refused::NoUser,
        win::Error::Failed(why) => Refused::Failed(why),
    })?;
    let account = child.account.clone();
    let mut child = child;
    let output = child.output.take().map(|o| Box::new(o) as Box<dyn Read + Send>);
    Ok(Started { account, output, child })
}

/// PowerShell started as the service itself (SYSTEM) or, in the signed-in
/// person's session, as them; in a job object, so ending it ends everything
/// it started.
#[cfg(windows)]
mod win {
    use std::ffi::c_void;
    use std::os::windows::io::{FromRawHandle, OwnedHandle};

    use windows::Win32::Foundation::{CloseHandle, HANDLE, HANDLE_FLAG_INHERIT, SetHandleInformation, WAIT_OBJECT_0};
    use windows::Win32::Security::SECURITY_ATTRIBUTES;
    use windows::Win32::System::Environment::{CreateEnvironmentBlock, DestroyEnvironmentBlock};
    use windows::Win32::System::JobObjects::{
        AssignProcessToJobObject, CreateJobObjectW, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
        JobObjectExtendedLimitInformation, SetInformationJobObject, TerminateJobObject,
    };
    use windows::Win32::System::Pipes::CreatePipe;
    use windows::Win32::System::RemoteDesktop::{WTSGetActiveConsoleSessionId, WTSQueryUserToken};
    use windows::Win32::System::Threading::{
        CREATE_NO_WINDOW, CREATE_SUSPENDED, CREATE_UNICODE_ENVIRONMENT, CreateProcessAsUserW, CreateProcessW, GetExitCodeProcess,
        PROCESS_INFORMATION, ResumeThread, STARTF_USESTDHANDLES, STARTUPINFOW, WaitForSingleObject,
    };
    use windows::Win32::UI::Shell::GetUserProfileDirectoryW;
    use windows::core::{PCWSTR, PWSTR};

    use crate::win::wide;

    pub enum Error {
        NoUser,
        Failed(String),
    }

    pub struct Child {
        pub account: String,
        pub output: Option<std::fs::File>,
        process: HANDLE,
        job: HANDLE,
    }

    // SAFETY: the handles are owned here and used from one thread at a time.
    unsafe impl Send for Child {}

    impl Child {
        pub fn exited(&mut self) -> Option<Option<i64>> {
            // SAFETY: the process handle is ours until dropped.
            unsafe {
                if WaitForSingleObject(self.process, 0) != WAIT_OBJECT_0 {
                    return None;
                }
                let mut code = 0u32;
                Some(GetExitCodeProcess(self.process, &mut code).ok().map(|_| i64::from(code as i32)))
            }
        }

        pub fn kill(&mut self) {
            // SAFETY: the job is ours; ending it ends every process in it.
            unsafe {
                let _ = TerminateJobObject(self.job, 1);
            }
        }
    }

    impl Drop for Child {
        fn drop(&mut self) {
            // SAFETY: ours, closed once. Closing the job doesn't end what's
            // left in it (only kill does): something started to stay, stays.
            unsafe {
                let _ = CloseHandle(self.process);
                let _ = CloseHandle(self.job);
            }
        }
    }

    /// Windows PowerShell, by its full path.
    fn powershell() -> String {
        let root = std::env::var("SystemRoot").ok().filter(|r| !r.is_empty()).unwrap_or_else(|| r"C:\Windows".to_owned());
        format!(r"{root}\System32\WindowsPowerShell\v1.0\powershell.exe")
    }

    /// [command] for -EncodedCommand: UTF-16LE in base64, so nothing in it
    /// is ever taken apart by the command line; what it prints in UTF-8.
    pub fn encoded(command: &str) -> String {
        use base64::Engine as _;
        let bytes: Vec<u8> = super::powershell_script(command).encode_utf16().flat_map(u16::to_le_bytes).collect();
        base64::engine::general_purpose::STANDARD.encode(bytes)
    }

    pub fn spawn(command: &str, as_person: bool) -> Result<Child, Error> {
        let failed = |what: &str, e: windows::core::Error| Error::Failed(format!("{what}: {e}"));
        // SAFETY: every handle made here is closed or handed to the Child;
        // strings outlive the calls that use them.
        unsafe {
            let token = if as_person {
                let session = WTSGetActiveConsoleSessionId();
                let mut token = HANDLE::default();
                if session == u32::MAX || WTSQueryUserToken(session, &mut token).is_err() {
                    return Err(Error::NoUser);
                }
                Some(token)
            } else {
                None
            };
            let result = (|| {
                let attrs = SECURITY_ATTRIBUTES { nLength: size_of::<SECURITY_ATTRIBUTES>() as u32, bInheritHandle: true.into(), lpSecurityDescriptor: std::ptr::null_mut() };
                let (mut read, mut write) = (HANDLE::default(), HANDLE::default());
                CreatePipe(&mut read, &mut write, Some(&attrs), 0).map_err(|e| failed("couldn't make a pipe", e))?;
                // Only the end the command writes to goes to it.
                let _ = SetHandleInformation(read, HANDLE_FLAG_INHERIT.0, windows::Win32::Foundation::HANDLE_FLAGS(0));
                let output = std::fs::File::from(OwnedHandle::from_raw_handle(read.0));
                let job = CreateJobObjectW(None, PCWSTR::null()).map_err(|e| failed("couldn't make a job object", e))?;
                let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
                // Ended with the agent, if it goes first.
                limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                let _ = SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits as *const _ as *const c_void, size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32);
                let program = wide(&powershell());
                let mut line = wide(&format!("\"{}\" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {}", powershell(), encoded(command)));
                let si = STARTUPINFOW {
                    cb: size_of::<STARTUPINFOW>() as u32,
                    dwFlags: STARTF_USESTDHANDLES,
                    hStdInput: HANDLE::default(),
                    hStdOutput: write,
                    hStdError: write,
                    ..Default::default()
                };
                let mut pi = PROCESS_INFORMATION::default();
                let (account, made) = match token {
                    Some(token) => {
                        let mut env: *mut c_void = std::ptr::null_mut();
                        let have_env = CreateEnvironmentBlock(&mut env, Some(token), false).is_ok();
                        let mut home = vec![0u16; 1024];
                        let mut size = home.len() as u32;
                        let home = if GetUserProfileDirectoryW(token, Some(PWSTR(home.as_mut_ptr())), &mut size).is_ok() { Some(home) } else { None };
                        let made = CreateProcessAsUserW(
                            Some(token),
                            PCWSTR(program.as_ptr()),
                            Some(PWSTR(line.as_mut_ptr())),
                            None,
                            None,
                            true,
                            CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW | CREATE_SUSPENDED,
                            if have_env { Some(env.cast_const()) } else { None },
                            home.as_ref().map_or(PCWSTR::null(), |h| PCWSTR(h.as_ptr())),
                            &si,
                            &mut pi,
                        );
                        if have_env {
                            let _ = DestroyEnvironmentBlock(env);
                        }
                        (Some(crate::win::session::console_user_name()).filter(|n| !n.is_empty()).unwrap_or_else(|| "the person signed in".into()), made)
                    }
                    None => {
                        // SYSTEM's own folder for the service; a person's agent, theirs.
                        let home = if crate::win::paths::service_mode() {
                            std::env::var("SystemRoot").map(|r| format!(r"{r}\System32\config\systemprofile")).ok()
                        } else {
                            std::env::var("USERPROFILE").ok()
                        };
                        let home = home.filter(|h| std::path::Path::new(h).is_dir()).map(|h| wide(&h));
                        let made = CreateProcessW(
                            PCWSTR(program.as_ptr()),
                            Some(PWSTR(line.as_mut_ptr())),
                            None,
                            None,
                            true,
                            CREATE_NO_WINDOW | CREATE_SUSPENDED,
                            None,
                            home.as_ref().map_or(PCWSTR::null(), |h| PCWSTR(h.as_ptr())),
                            &si,
                            &mut pi,
                        );
                        let me = if crate::win::paths::service_mode() { "SYSTEM".to_owned() } else { crate::win::session::user_name().unwrap_or_else(|| "this agent's account".into()) };
                        (me, made)
                    }
                };
                // Its copy is its own now; ours goes, so the read ends with it.
                let _ = CloseHandle(write);
                if let Err(e) = made {
                    let _ = CloseHandle(job);
                    return Err(failed("couldn't start PowerShell", e));
                }
                let _ = AssignProcessToJobObject(job, pi.hProcess);
                ResumeThread(pi.hThread);
                let _ = CloseHandle(pi.hThread);
                Ok(Child { account, output: Some(output), process: pi.hProcess, job })
            })();
            if let Some(token) = token {
                let _ = CloseHandle(token);
            }
            result
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn powershell_gets_the_command_whole_with_its_errors_as_lines_and_its_exit_code() {
        let script = powershell_script("Write-Error \"oops\"\nexit 3");
        // Inside a script block, every line of it, its errors merged in as text.
        assert!(script.contains("& {\nWrite-Error \"oops\"\nexit 3\n} 2>&1 |"), "{script}");
        assert!(script.contains("[System.Management.Automation.ErrorRecord]"));
        assert!(script.ends_with("if ($LASTEXITCODE) { exit $LASTEXITCODE }"));
        assert!(script.starts_with("$ProgressPreference='SilentlyContinue'; [Console]::OutputEncoding=[Text.Encoding]::UTF8"));
    }

    fn run_here(command: &str, timeout: u64, stop_after: Option<Duration>) -> (Value, String) {
        let id = rand_id();
        let stop = std::sync::Arc::new(AtomicBool::new(false));
        if let Some(after) = stop_after {
            let s = stop.clone();
            std::thread::spawn(move || {
                std::thread::sleep(after);
                s.store(true, Ordering::SeqCst);
            });
        }
        let done = run(id, command, RunAs::Agent, Duration::from_secs(timeout), "Test", &stop);
        // Only this run's (tests run side by side).
        let mut printed = String::new();
        let mut outbox = OUTBOX.lock().unwrap();
        outbox.retain(|m| {
            let v: Value = serde_json::from_str(m).unwrap();
            if v["id"] != id {
                return true;
            }
            if v["type"] == "command_output" {
                printed.push_str(v["data"].as_str().unwrap());
            }
            false
        });
        (done, printed)
    }

    fn rand_id() -> i64 {
        static NEXT: std::sync::atomic::AtomicI64 = std::sync::atomic::AtomicI64::new(1000);
        NEXT.fetch_add(1, Ordering::SeqCst)
    }

    #[cfg(unix)]
    #[test]
    fn a_command_says_what_it_printed_and_how_it_ended() {
        let (done, printed) = run_here("echo out; echo err >&2; echo again", 30, None);
        assert_eq!((done["state"].as_str(), done["exit"].as_i64()), (Some("done"), Some(0)));
        assert_eq!(printed, "out\nerr\nagain\n", "output and errors together, in order");
        let (done, _) = run_here("exit 3", 30, None);
        assert_eq!((done["state"].as_str(), done["exit"].as_i64()), (Some("failed"), Some(3)));
    }

    #[cfg(unix)]
    #[test]
    fn its_time_limit_and_stop_end_it_and_what_it_started() {
        let marker = std::env::temp_dir().join(format!("periscope-command-tree-{}", std::process::id()));
        let started = Instant::now();
        let (done, _) = run_here(&format!("(sleep 3; touch {}) & sleep 100", marker.display()), 1, None);
        assert_eq!(done["state"], "timed_out");
        assert!(started.elapsed() < Duration::from_secs(4));
        let (done, _) = run_here("sleep 100", 30, Some(Duration::from_millis(300)));
        assert_eq!(done["state"], "stopped");
        std::thread::sleep(Duration::from_secs(4));
        assert!(!marker.exists(), "what it started went with it");
    }

    #[cfg(unix)]
    #[test]
    fn what_it_prints_is_cut_at_256_kb() {
        let (done, printed) = run_here("head -c 400000 /dev/zero | tr '\\0' 'a'", 30, None);
        assert_eq!(done["cut"], true);
        assert_eq!(printed.len(), MAX_OUTPUT);
    }

    #[test]
    fn a_character_split_between_reads_comes_out_whole() {
        let mut out = Output::default();
        let bytes = "héllo".as_bytes();
        out.take(&bytes[..2]);
        out.take(&bytes[2..]);
        out.finish();
        assert_eq!(out.ready, "héllo");
        let mut out = Output { kept: MAX_OUTPUT - 1, ..Default::default() };
        out.take("é".as_bytes());
        assert_eq!((out.ready.as_str(), out.cut), ("", true), "never half a character");
    }
}
