//! Periscope Agent as a Windows service, for the computer rather than for
//! whoever is signed in: running before anyone signs in, at the sign-in and
//! lock screens, through UAC's prompts and when people come and go.
//! Design and threat model: design/windows-system-service.md.
//!
//! Two parts, one program:
//!
//! - the **service** (`service-run`, LocalSystem) does nothing but keep one
//!   **worker** alive in the console session: no network, no files;
//! - the **worker** (`serve-system`, SYSTEM, in that session) is the agent,
//!   with its data in ProgramData.
//!
//! The program is in Program Files and the data in ProgramData, neither of
//! which a standard user can change: a SYSTEM program that a standard user
//! could replace would hand them the computer.

use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicU32, Ordering};
use std::time::Duration;

use anyhow::{Context, Result, bail};
use windows::Win32::Foundation::{CloseHandle, HANDLE, WAIT_TIMEOUT};
use windows::Win32::Security::{
    DuplicateTokenEx, GetTokenInformation, SecurityImpersonation, SetTokenInformation, TOKEN_ALL_ACCESS, TOKEN_ELEVATION,
    TOKEN_QUERY, TokenElevation, TokenPrimary, TokenSessionId,
};
use windows::Win32::System::Environment::{CreateEnvironmentBlock, DestroyEnvironmentBlock};
use windows::Win32::System::RemoteDesktop::WTSGetActiveConsoleSessionId;
use windows::Win32::System::Services::{
    ChangeServiceConfig2W, CloseServiceHandle, ControlService, CreateServiceW, DeleteService, OpenSCManagerW, OpenServiceW,
    QueryServiceStatus, RegisterServiceCtrlHandlerExW, SC_ACTION, SC_ACTION_RESTART, SC_HANDLE, SC_MANAGER_ALL_ACCESS,
    SERVICE_ACCEPT_SESSIONCHANGE, SERVICE_ACCEPT_STOP, SERVICE_ALL_ACCESS, SERVICE_AUTO_START, SERVICE_CONFIG_DESCRIPTION,
    SERVICE_CONFIG_FAILURE_ACTIONS, SERVICE_CONTROL_INTERROGATE, SERVICE_CONTROL_PRESHUTDOWN, SERVICE_CONTROL_SESSIONCHANGE,
    SERVICE_CONTROL_SHUTDOWN, SERVICE_CONTROL_STOP, SERVICE_DESCRIPTIONW, SERVICE_ERROR_NORMAL, SERVICE_FAILURE_ACTIONSW,
    SERVICE_RUNNING, SERVICE_START_PENDING, SERVICE_STATUS, SERVICE_QUERY_STATUS, SERVICE_STATUS_HANDLE, SERVICE_STOPPED,
    SERVICE_STOP_PENDING, SERVICE_TABLE_ENTRYW, SERVICE_WIN32_OWN_PROCESS, SetServiceStatus, StartServiceCtrlDispatcherW,
    StartServiceW,
};
use windows::Win32::System::Threading::{
    CREATE_NO_WINDOW, CREATE_UNICODE_ENVIRONMENT, CreateProcessAsUserW, GetCurrentProcess, GetExitCodeProcess,
    OpenProcessToken, PROCESS_INFORMATION, STARTUPINFOW, TerminateProcess, WaitForSingleObject,
};
use windows::core::{PCWSTR, PWSTR};

use super::{paths, wide};

pub const SERVICE_NAME: &str = "PeriscopeAgent";
const DISPLAY_NAME: &str = "Periscope Agent";
const DESCRIPTION: &str = "Remote access to this computer for Periscope: the screen, sound and input, at the sign-in screen and through UAC prompts too.";

/// Whether the service is installed.
pub fn installed() -> bool {
    // SAFETY: opening handles that are closed again below.
    unsafe {
        let Ok(scm) = OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_ALL_ACCESS) else { return false };
        let name = wide(SERVICE_NAME);
        let found = OpenServiceW(scm, PCWSTR(name.as_ptr()), SERVICE_QUERY_STATUS).map(|h| {
            let _ = CloseServiceHandle(h);
        });
        let _ = CloseServiceHandle(scm);
        found.is_ok()
    }
}

/// Whether this process runs elevated (as an administrator, with UAC's
/// approval): installing a service needs it.
pub fn elevated() -> bool {
    // SAFETY: the process's own token, queried and closed.
    unsafe {
        let mut token = HANDLE::default();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token).is_err() {
            return false;
        }
        let mut elevation = TOKEN_ELEVATION::default();
        let mut len = 0u32;
        let ok = GetTokenInformation(
            token,
            TokenElevation,
            Some((&mut elevation as *mut TOKEN_ELEVATION).cast()),
            size_of::<TOKEN_ELEVATION>() as u32,
            &mut len,
        )
        .is_ok();
        let _ = CloseHandle(token);
        ok && elevation.TokenIsElevated != 0
    }
}

/// Runs this program again, elevated (UAC asks), with [args], and waits;
/// the exit code it ended with.
fn relaunch_elevated(args: &str) -> Result<u32> {
    use windows::Win32::UI::Shell::{SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW, ShellExecuteExW};
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
    let exe = wide(&std::env::current_exe()?.to_string_lossy());
    let verb = wide("runas");
    let params = wide(args);
    let mut info = SHELLEXECUTEINFOW {
        cbSize: size_of::<SHELLEXECUTEINFOW>() as u32,
        fMask: SEE_MASK_NOCLOSEPROCESS,
        lpVerb: PCWSTR(verb.as_ptr()),
        lpFile: PCWSTR(exe.as_ptr()),
        lpParameters: PCWSTR(params.as_ptr()),
        nShow: SW_SHOWNORMAL.0,
        ..Default::default()
    };
    // SAFETY: strings outlive the call; the process handle is waited on and closed.
    unsafe {
        ShellExecuteExW(&mut info).context("Windows didn't allow it (it needs an administrator's approval)")?;
        let process = info.hProcess;
        WaitForSingleObject(process, 120_000);
        let mut code = 1u32;
        let _ = GetExitCodeProcess(process, &mut code);
        let _ = CloseHandle(process);
        Ok(code)
    }
}

/// Installs the service: the program into Program Files, the data folder with
/// its access list, the service itself, and starts it. Asks Windows for
/// administrator approval when this isn't elevated.
pub fn install(join: Option<&str>) -> Result<()> {
    if !elevated() {
        println!("Installing the service needs an administrator's approval; Windows will ask.");
        let args = match join {
            // Quoted for the command line it goes on.
            Some(link) => format!("install-service --join \"{}\"", link.replace('"', "")),
            None => "install-service".to_owned(),
        };
        let code = relaunch_elevated(&args)?;
        anyhow::ensure!(code == 0, "the elevated install didn't finish (exit {code}); see its window");
        println!("Periscope Agent now runs as a service, from before anyone signs in.");
        return Ok(());
    }
    // Stop an older copy first, so its file can be replaced.
    if installed() {
        let _ = stop_service();
    }
    let dir = paths::system_dir();
    let exe = paths::system_exe();
    std::fs::create_dir_all(&dir)?;
    let me = std::env::current_exe()?;
    if me.canonicalize().ok() != exe.canonicalize().ok() {
        let tmp = exe.with_extension("new");
        std::fs::copy(&me, &tmp).context("couldn't copy the program into Program Files")?;
        let old = exe.with_extension("old");
        let _ = std::fs::remove_file(&old);
        if exe.exists() {
            let _ = std::fs::rename(&exe, &old);
        }
        std::fs::rename(&tmp, &exe)?;
    }
    lock_down(&paths::program_data())?;
    // Joining a Periscope Server, as the service (its settings are the
    // service's, in ProgramData).
    if let Some(link) = join {
        paths::set_service_mode();
        let identity = crate::access::identity()?;
        let e = crate::server::join(link, &identity, &crate::about::about())?;
        println!("This computer joined {} (as device {}).", e.url, e.device);
    }
    // This person's own copy gives way to the service's.
    super::service::stand_down();
    std::thread::sleep(Duration::from_millis(600));
    create_or_update(&exe)?;
    start_service()?;
    // The tray icon for whoever signs in (it follows the service).
    if let Err(e) = super::service::set_tray_run(Some(&exe)) {
        eprintln!("the tray icon won't start at sign-in: {e:#}");
    }
    println!(
        "Periscope Agent runs as a service now: it starts with the computer.\n\
         Its data: {}\nIts log: {}",
        paths::program_data().display(),
        paths::program_data().join("agent.log").display()
    );
    Ok(())
}

/// A folder only SYSTEM and Administrators can open: no inheritance, so
/// nothing a standard user can do reaches the device's secret.
pub(crate) fn lock_down(dir: &std::path::Path) -> Result<()> {
    std::fs::create_dir_all(dir)?;
    // By SID, so a localized Windows reads it the same: S-1-5-18 is SYSTEM,
    // S-1-5-32-544 the Administrators group.
    let status = std::process::Command::new("icacls")
        .arg(dir)
        .args(["/inheritance:r", "/grant:r", "*S-1-5-18:(OI)(CI)F", "/grant:r", "*S-1-5-32-544:(OI)(CI)F"])
        .stdout(std::process::Stdio::null())
        .status()
        .context("couldn't run icacls")?;
    anyhow::ensure!(status.success(), "couldn't restrict {} to administrators", dir.display());
    Ok(())
}

fn create_or_update(exe: &std::path::Path) -> Result<()> {
    let name = wide(SERVICE_NAME);
    let display = wide(DISPLAY_NAME);
    // The path quoted, so a space can't be taken for the end of it.
    let bin = wide(&format!("\"{}\" service-run", exe.display()));
    // SAFETY: handles opened and closed here; strings outlive the calls.
    unsafe {
        let scm = OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_ALL_ACCESS).context("couldn't open the service manager")?;
        let service = match CreateServiceW(
            scm,
            PCWSTR(name.as_ptr()),
            PCWSTR(display.as_ptr()),
            SERVICE_ALL_ACCESS,
            SERVICE_WIN32_OWN_PROCESS,
            SERVICE_AUTO_START,
            SERVICE_ERROR_NORMAL,
            PCWSTR(bin.as_ptr()),
            PCWSTR::null(),
            None,
            PCWSTR::null(),
            PCWSTR::null(), // LocalSystem
            PCWSTR::null(),
        ) {
            Ok(h) => h,
            // Already there (an update): its program path is the thing to keep right.
            Err(_) => {
                let h = OpenServiceW(scm, PCWSTR(name.as_ptr()), SERVICE_ALL_ACCESS).context("couldn't open the service")?;
                windows::Win32::System::Services::ChangeServiceConfigW(
                    h,
                    SERVICE_WIN32_OWN_PROCESS,
                    SERVICE_AUTO_START,
                    SERVICE_ERROR_NORMAL,
                    PCWSTR(bin.as_ptr()),
                    PCWSTR::null(),
                    None,
                    PCWSTR::null(),
                    PCWSTR::null(),
                    PCWSTR::null(),
                    PCWSTR(display.as_ptr()),
                )
                .context("couldn't update the service")?;
                h
            }
        };
        let mut description = wide(DESCRIPTION);
        let info = SERVICE_DESCRIPTIONW { lpDescription: PWSTR(description.as_mut_ptr()) };
        let _ = ChangeServiceConfig2W(service, SERVICE_CONFIG_DESCRIPTION, Some((&info as *const SERVICE_DESCRIPTIONW).cast()));
        // If the service itself ever ends unexpectedly: again after 5 s, 30 s, then a minute.
        let mut actions = [
            SC_ACTION { Type: SC_ACTION_RESTART, Delay: 5_000 },
            SC_ACTION { Type: SC_ACTION_RESTART, Delay: 30_000 },
            SC_ACTION { Type: SC_ACTION_RESTART, Delay: 60_000 },
        ];
        let failure = SERVICE_FAILURE_ACTIONSW {
            dwResetPeriod: 86_400,
            lpRebootMsg: PWSTR::null(),
            lpCommand: PWSTR::null(),
            cActions: actions.len() as u32,
            lpsaActions: actions.as_mut_ptr(),
        };
        let _ = ChangeServiceConfig2W(service, SERVICE_CONFIG_FAILURE_ACTIONS, Some((&failure as *const SERVICE_FAILURE_ACTIONSW).cast()));
        let _ = CloseServiceHandle(service);
        let _ = CloseServiceHandle(scm);
    }
    Ok(())
}

fn with_service<T>(access: u32, f: impl FnOnce(SC_HANDLE) -> Result<T>) -> Result<T> {
    let name = wide(SERVICE_NAME);
    // SAFETY: handles opened and closed here.
    unsafe {
        let scm = OpenSCManagerW(PCWSTR::null(), PCWSTR::null(), SC_MANAGER_ALL_ACCESS).context("couldn't open the service manager")?;
        let service = OpenServiceW(scm, PCWSTR(name.as_ptr()), access);
        let result = match service {
            Ok(h) => {
                let r = f(h);
                let _ = CloseServiceHandle(h);
                r
            }
            Err(_) => Err(anyhow::anyhow!("the Periscope Agent service isn't installed")),
        };
        let _ = CloseServiceHandle(scm);
        result
    }
}

fn start_service() -> Result<()> {
    with_service(SERVICE_ALL_ACCESS, |h| {
        // SAFETY: a service handle.
        unsafe { StartServiceW(h, None) }.or_else(|e| {
            // Already running is fine.
            if e.code().0 as u32 & 0xffff == 1056 { Ok(()) } else { Err(e) }
        })?;
        Ok(())
    })
}

fn stop_service() -> Result<()> {
    with_service(SERVICE_ALL_ACCESS, |h| {
        let mut status = SERVICE_STATUS::default();
        // SAFETY: a service handle; the status is written.
        unsafe {
            let _ = ControlService(h, SERVICE_CONTROL_STOP, &mut status);
            for _ in 0..40 {
                if QueryServiceStatus(h, &mut status).is_ok() && status.dwCurrentState == SERVICE_STOPPED {
                    break;
                }
                std::thread::sleep(Duration::from_millis(250));
            }
        }
        Ok(())
    })
}

/// Takes the service off: stopped, deleted, its program removed. [forget]
/// also deletes its data (this computer's identity with the server).
pub fn uninstall(forget: bool) -> Result<()> {
    if !elevated() {
        let code = relaunch_elevated(if forget { "uninstall-service --forget" } else { "uninstall-service" })?;
        anyhow::ensure!(code == 0, "the elevated uninstall didn't finish (exit {code})");
        println!("Periscope Agent's service is gone.");
        return Ok(());
    }
    if installed() {
        let _ = stop_service();
        with_service(SERVICE_ALL_ACCESS, |h| {
            // SAFETY: a service handle.
            unsafe { DeleteService(h) }.context("couldn't delete the service")
        })?;
    }
    let _ = super::service::set_tray_run(None);
    // Its program: this process may be running from there, so a leftover
    // is cleared when the next one starts. Best effort.
    let dir = paths::system_dir();
    let _ = std::fs::remove_file(paths::system_exe());
    let _ = std::fs::remove_file(paths::system_exe().with_extension("old"));
    let _ = std::fs::remove_dir(&dir);
    if forget {
        let _ = std::fs::remove_dir_all(paths::program_data());
    }
    println!("Periscope Agent's service is gone.");
    Ok(())
}

/// For the worker (which the service's stopping ends): the uninstall run
/// by a copy of this program in a temp folder, detached, so it outlives the
/// worker and can remove the program's own folder.
pub fn uninstall_detached(forget: bool) -> Result<()> {
    use std::os::windows::process::CommandExt as _;
    let copy = std::env::temp_dir().join("periscope-agent-uninstall.exe");
    std::fs::copy(std::env::current_exe()?, &copy)?;
    let mut cmd = std::process::Command::new(&copy);
    cmd.arg("uninstall-service");
    if forget {
        cmd.arg("--forget");
    }
    // DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW
    cmd.creation_flags(0x0000_0008 | 0x0000_0200 | 0x0800_0000).spawn().context("couldn't start the uninstall")?;
    Ok(())
}

// What the service is doing, shared with its control handler.
static STATUS_HANDLE: AtomicIsize = AtomicIsize::new(0);
static STOPPING: AtomicBool = AtomicBool::new(false);
static SESSION_CHANGED: AtomicBool = AtomicBool::new(false);
static CHECKPOINT: AtomicU32 = AtomicU32::new(1);

/// Hands the process to the service manager (called by `service-run`); it
/// returns when the service has stopped.
pub fn run_service() -> Result<()> {
    let mut name = wide(SERVICE_NAME);
    let table = [
        SERVICE_TABLE_ENTRYW { lpServiceName: PWSTR(name.as_mut_ptr()), lpServiceProc: Some(service_main) },
        SERVICE_TABLE_ENTRYW::default(),
    ];
    // SAFETY: the table ends in a zeroed entry, and outlives the call.
    unsafe { StartServiceCtrlDispatcherW(table.as_ptr()) }.context("this is for the service manager to start (use `install-service`)")?;
    Ok(())
}

fn report(state: windows::Win32::System::Services::SERVICE_STATUS_CURRENT_STATE, accept: u32) {
    let status = SERVICE_STATUS {
        dwServiceType: SERVICE_WIN32_OWN_PROCESS,
        dwCurrentState: state,
        dwControlsAccepted: accept,
        dwWin32ExitCode: 0,
        dwServiceSpecificExitCode: 0,
        dwCheckPoint: if state == SERVICE_RUNNING || state == SERVICE_STOPPED { 0 } else { CHECKPOINT.fetch_add(1, Ordering::SeqCst) },
        dwWaitHint: if state == SERVICE_RUNNING || state == SERVICE_STOPPED { 0 } else { 10_000 },
    };
    let handle = SERVICE_STATUS_HANDLE(STATUS_HANDLE.load(Ordering::SeqCst) as *mut c_void);
    // SAFETY: the handle the service manager gave.
    let _ = unsafe { SetServiceStatus(handle, &status) };
}

unsafe extern "system" fn control_handler(control: u32, _event: u32, _data: *mut c_void, _context: *mut c_void) -> u32 {
    match control {
        SERVICE_CONTROL_STOP | SERVICE_CONTROL_SHUTDOWN | SERVICE_CONTROL_PRESHUTDOWN => {
            STOPPING.store(true, Ordering::SeqCst);
            report(SERVICE_STOP_PENDING, 0);
            0
        }
        SERVICE_CONTROL_SESSIONCHANGE => {
            SESSION_CHANGED.store(true, Ordering::SeqCst);
            0
        }
        SERVICE_CONTROL_INTERROGATE => 0,
        _ => 120, // ERROR_CALL_NOT_IMPLEMENTED
    }
}

unsafe extern "system" fn service_main(_argc: u32, _argv: *mut PWSTR) {
    let name = wide(SERVICE_NAME);
    // SAFETY: registering this process's control handler.
    let Ok(handle) = (unsafe { RegisterServiceCtrlHandlerExW(PCWSTR(name.as_ptr()), Some(control_handler), None) }) else {
        return;
    };
    STATUS_HANDLE.store(handle.0 as isize, Ordering::SeqCst);
    report(SERVICE_START_PENDING, 0);
    paths::set_service_mode();
    super::service::log_to_file();
    eprintln!("service: starting (v{})", env!("CARGO_PKG_VERSION"));
    report(SERVICE_RUNNING, SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SESSIONCHANGE | 0x100 /* PRESHUTDOWN */);
    supervise();
    eprintln!("service: stopped");
    report(SERVICE_STOPPED, 0);
}

/// Keeps a worker in the console session until told to stop.
fn supervise() {
    let mut session = u32::MAX;
    let mut worker: Option<Worker> = None;
    let mut failures = 0u32;
    while !STOPPING.load(Ordering::SeqCst) {
        // SAFETY: plain query.
        let now = unsafe { WTSGetActiveConsoleSessionId() };
        let changed = SESSION_CHANGED.swap(false, Ordering::SeqCst) || now != session;
        // 0xFFFFFFFF: no console session just now (between sessions); wait.
        if now != u32::MAX {
            let exited = worker.as_ref().is_none_or(Worker::exited);
            // A worker that ends within half a minute is failing: the next
            // start waits longer each time (5 s, 10 s ... 30 s).
            if exited && let Some(w) = &worker {
                if w.started.elapsed() < Duration::from_secs(30) {
                    failures += 1;
                } else {
                    failures = 0;
                }
            }
            if changed && worker.is_some() && now != session {
                eprintln!("service: console session {session} -> {now}");
                worker = None; // dropping ends it
            }
            if worker.is_none() || exited {
                if exited && worker.is_some() {
                    eprintln!("service: the worker ended; starting another");
                }
                // A worker that keeps dying immediately is slowed down.
                if failures > 0 {
                    std::thread::sleep(Duration::from_secs((failures.min(6) * 5) as u64));
                }
                session = now;
                match Worker::start(now) {
                    Ok(w) => worker = Some(w),
                    Err(e) => {
                        failures += 1;
                        eprintln!("service: couldn't start the worker in session {now}: {e:#}");
                        worker = None;
                    }
                }
            }
        }
        std::thread::sleep(Duration::from_secs(2));
    }
    drop(worker);
}

/// The worker process, in a session; ended when dropped.
struct Worker {
    process: HANDLE,
    thread: HANDLE,
    started: std::time::Instant,
}

// SAFETY: process handles can be used from any thread.
unsafe impl Send for Worker {}

impl Worker {
    /// Starts `serve-system` as SYSTEM in [session]: this service's own token,
    /// copied, and told to belong to that session (LocalSystem may do that),
    /// so it's the same privileges on the console's desktop.
    fn start(session: u32) -> Result<Worker> {
        let exe = std::env::current_exe()?;
        let mut cmd = wide(&format!("\"{}\" serve-system", exe.display()));
        let mut desktop = wide(r"winsta0\default");
        // SAFETY: the token is duplicated, changed and closed; the environment
        // block is freed; strings outlive CreateProcessAsUserW.
        unsafe {
            let mut mine = HANDLE::default();
            OpenProcessToken(GetCurrentProcess(), TOKEN_ALL_ACCESS, &mut mine).context("no token")?;
            let mut token = HANDLE::default();
            let dup = DuplicateTokenEx(mine, TOKEN_ALL_ACCESS, None, SecurityImpersonation, TokenPrimary, &mut token);
            let _ = CloseHandle(mine);
            dup.context("couldn't copy the service's token")?;
            let result = (|| -> Result<Worker> {
                SetTokenInformation(token, TokenSessionId, (&session as *const u32).cast(), size_of::<u32>() as u32)
                    .context("couldn't put the token in that session")?;
                let mut env: *mut c_void = std::ptr::null_mut();
                let have_env = CreateEnvironmentBlock(&mut env, Some(token), false).is_ok();
                let si = STARTUPINFOW {
                    cb: size_of::<STARTUPINFOW>() as u32,
                    lpDesktop: PWSTR(desktop.as_mut_ptr()),
                    ..Default::default()
                };
                let mut pi = PROCESS_INFORMATION::default();
                let made = CreateProcessAsUserW(
                    Some(token),
                    PCWSTR::null(),
                    Some(PWSTR(cmd.as_mut_ptr())),
                    None,
                    None,
                    false,
                    CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW,
                    if have_env { Some(env.cast_const()) } else { None },
                    PCWSTR::null(),
                    &si,
                    &mut pi,
                );
                if have_env {
                    let _ = DestroyEnvironmentBlock(env);
                }
                made.context("couldn't start the worker")?;
                eprintln!("service: worker {} started in session {session}", pi.dwProcessId);
                Ok(Worker { process: pi.hProcess, thread: pi.hThread, started: std::time::Instant::now() })
            })();
            let _ = CloseHandle(token);
            result
        }
    }

    fn exited(&self) -> bool {
        // SAFETY: a process handle this owns.
        unsafe { WaitForSingleObject(self.process, 0) != WAIT_TIMEOUT }
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        // SAFETY: handles this owns.
        unsafe {
            if WaitForSingleObject(self.process, 0) == WAIT_TIMEOUT {
                let _ = TerminateProcess(self.process, 0);
                let _ = WaitForSingleObject(self.process, 5_000);
            }
            let _ = CloseHandle(self.thread);
            let _ = CloseHandle(self.process);
        }
    }
}

/// Run by the worker before anything else: its data folder made and locked
/// down (it's SYSTEM, so it can), and the one worker per computer enforced.
pub fn prepare_worker() -> Result<()> {
    paths::set_service_mode();
    lock_down(&paths::program_data())?;
    super::service::log_to_file();
    // One worker per computer. A Global name: standard users can't create
    // objects there, so none can squat on it to keep the worker from starting.
    let name = wide(r"Global\PeriscopeAgentSystemWorker");
    // SAFETY: a named mutex, held (leaked) for the life of the process.
    unsafe {
        let mutex = windows::Win32::System::Threading::CreateMutexW(None, true, PCWSTR(name.as_ptr()))
            .context("couldn't take the worker lock")?;
        if windows::Win32::Foundation::GetLastError() == windows::Win32::Foundation::ERROR_ALREADY_EXISTS {
            let _ = CloseHandle(mutex);
            bail!("another Periscope Agent worker is already running");
        }
    }
    Ok(())
}
