//! Keeping Periscope Agent running on Windows, for the signed-in person, the
//! way a per-user app is meant to on Windows:
//!
//! - the program in `%LOCALAPPDATA%\Programs\Periscope Agent` (no admin, as
//!   VS Code's user build and Discord install themselves);
//! - started at every sign-in from the account's Run key;
//! - a Start menu shortcut, and an entry in Settings > Apps that uninstalls
//!   it like any other program;
//! - one copy at a time (a named mutex), stopped cleanly by a named event
//!   rather than being force-killed;
//! - its log in a file, since Windows has no journal.
//!
//! It runs as the person, in their session, and is gone when they sign out,
//! like the Linux user service. For running before anyone signs in, at the
//! sign-in screen and through UAC, see system.rs (a Windows service).

use std::time::Duration;

use anyhow::{Context, Result};
use windows::Win32::Foundation::{CloseHandle, HANDLE, WAIT_OBJECT_0};
use windows::Win32::System::Registry::{
    HKEY, HKEY_CURRENT_USER, KEY_SET_VALUE, REG_DWORD, REG_OPTION_NON_VOLATILE, REG_SZ, RegCloseKey, RegCreateKeyExW,
    RegDeleteTreeW, RegDeleteValueW, RegOpenKeyExW, RegSetValueExW,
};
use windows::Win32::System::Threading::{
    CreateEventW, CreateMutexW, INFINITE, OpenEventW, OpenProcess, PROCESS_SYNCHRONIZE, SetEvent, WaitForSingleObject,
};
use windows::core::PCWSTR;

use super::{paths, wide};
use crate::approve;

const RUN_NAME: &str = "PeriscopeAgent";
const RUN_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
const UNINSTALL_KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\PeriscopeAgent";
/// Named so another copy finds it: one serving agent at a time, stopped by
/// the quit event.
const RUNNING_MUTEX: &str = r"Local\PeriscopeAgentServing";
const QUIT_EVENT: &str = r"Local\PeriscopeAgentQuit";

/// Copies this program into the person's Programs folder and sets it to
/// start when they sign in. Run again after an update: it replaces the copy
/// and starts it.
pub fn install() -> Result<()> {
    anyhow::ensure!(
        !super::system::installed(),
        "Periscope Agent already runs as a service on this computer, for everyone. Remove that first (`uninstall-service`) to use a per-user install."
    );
    let exe = paths::installed_exe();
    let dir = paths::install_dir();
    std::fs::create_dir_all(&dir)?;
    let me = std::env::current_exe()?;
    let same = me.canonicalize().ok() == exe.canonicalize().ok();
    if !same {
        // Beside it first, then in place: a running copy can be moved aside
        // and replaced that way.
        let tmp = exe.with_extension("new");
        std::fs::copy(&me, &tmp)?;
        if exe.exists() {
            let old = exe.with_extension("old");
            let _ = std::fs::remove_file(&old);
            let _ = std::fs::rename(&exe, &old);
        }
        std::fs::rename(&tmp, &exe)?;
    }
    set_run(Some(&exe))?;
    register_uninstall(&exe, &dir)?;
    launcher()?;
    if !same {
        // An older copy is being replaced: stop it and start the new one.
        signal_quit();
        std::thread::sleep(Duration::from_millis(400));
        start()?;
    }
    println!(
        "Periscope Agent runs now, and starts when you sign in.\n\
         Settings: its tray icon, or http://127.0.0.1:8740/settings\n\
         Remove it from Settings > Apps, or with `periscope-agent uninstall`.\n\
         Log: {}",
        paths::log_file().display()
    );
    Ok(())
}

/// Installing the service replaces this person's own copy: it's not started
/// at sign-in any more, and the running one is told to quit (it would
/// otherwise hold the one-agent lock the service's worker needs).
pub fn stand_down() {
    let _ = set_run(None);
    signal_quit();
}

/// This person's copy gives way to the service for good, once the service
/// has its identity (crate::carry): stopped, not started at sign-in, and
/// out of the Start menu and Settings > Apps. Its program file stays (this
/// process may be running from it); the service never starts it.
pub fn give_way() {
    stand_down();
    remove_entries();
}

/// Out of sign-in, the Start menu and Settings > Apps.
fn remove_entries() {
    let _ = set_run(None);
    delete_key(UNINSTALL_KEY);
    if let Some(p) = super::known_folder(&windows::Win32::UI::Shell::FOLDERID_Programs) {
        let _ = std::fs::remove_file(p.join("Periscope Agent.lnk"));
    }
}

/// On again (the Start menu's Periscope Agent, or `start`): the installed
/// program run if it isn't already, and said so at the computer either way.
pub fn start() -> Result<()> {
    let exe = paths::installed_exe();
    anyhow::ensure!(exe.exists(), "Periscope Agent isn't installed yet (run `periscope-agent install`)");
    let running = already_running();
    if !running {
        spawn_serving(&exe).context("couldn't start Periscope Agent")?;
    }
    if let Ok(a) = approve::Approvals::start() {
        a.tell(
            "Periscope Agent Is On".into(),
            if running {
                "It was on already: this computer can be reached. Its tray icon has its settings.".into()
            } else {
                "This computer can be reached again. Its tray icon has its settings.".into()
            },
        );
        std::thread::sleep(Duration::from_millis(400));
    }
    Ok(())
}

/// Held by the serving agent for as long as it runs, so a second start
/// finds it and does nothing. Dropped (the process ending) frees it. None
/// when another copy already holds it.
pub fn single_instance() -> Option<Handle> {
    let name = wide(RUNNING_MUTEX);
    // SAFETY: a named mutex; the handle is owned by the returned Handle.
    unsafe {
        let handle = CreateMutexW(None, true, PCWSTR(name.as_ptr())).ok()?;
        // Already there: another agent is serving.
        if windows::Win32::Foundation::GetLastError() == windows::Win32::Foundation::ERROR_ALREADY_EXISTS {
            let _ = CloseHandle(handle);
            return None;
        }
        Some(Handle(handle))
    }
}

/// The environment variable an updating agent gives the build it starts:
/// its own process id, so the new build waits for it to be gone (it holds
/// the single-instance lock and the settings page's port) before serving.
pub const UPDATED_FROM: &str = "PERISCOPE_UPDATED_FROM";

/// Waits up to [seconds] for the process [pid] to end.
pub fn wait_for_exit(pid: u32, seconds: u32) {
    // SAFETY: a process handle opened to wait on, closed after.
    unsafe {
        let Ok(process) = OpenProcess(PROCESS_SYNCHRONIZE, false, pid) else { return };
        let _ = WaitForSingleObject(process, seconds.saturating_mul(1000));
        let _ = CloseHandle(process);
    }
}

/// Starts [exe] serving as the installed copy is: no window and no console
/// handles of this process's (an updating agent, or one put back). Said
/// [after] is this process's id when the new copy must wait for it.
pub fn start_detached(exe: &std::path::Path, args: Vec<std::ffi::OsString>, after: Option<u32>) -> std::io::Result<std::process::Child> {
    use std::os::windows::process::CommandExt as _;
    // CREATE_NO_WINDOW | DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP.
    const FLAGS: u32 = 0x0800_0000 | 0x0000_0008 | 0x0000_0200;
    let mut cmd = std::process::Command::new(exe);
    cmd.args(args);
    if let Some(pid) = after {
        cmd.env(UPDATED_FROM, pid.to_string());
    }
    if paths::is_installed_copy() {
        cmd.creation_flags(FLAGS)
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null());
    }
    cmd.spawn()
}

/// Lets go of this process's console, so a window an updating copy opened
/// for it (an older one starts the new build with a visible console) closes.
pub fn leave_console() {
    // SAFETY: detaches from the console; nothing else holds it open here.
    unsafe {
        let _ = windows::Win32::System::Console::FreeConsole();
    }
}

/// Whether an agent is already serving.
fn already_running() -> bool {
    match single_instance() {
        // We just took it; free it again and say no.
        Some(_) => false,
        None => true,
    }
}

/// Waits (on its own thread) for the quit event and ends the process when
/// it's set, so `uninstall` or a new install can stop this copy cleanly.
pub fn watch_for_quit() {
    let name = wide(QUIT_EVENT);
    std::thread::Builder::new()
        .name("quit".into())
        .spawn(move || {
            // SAFETY: a named event; waited on, then the handle closed.
            unsafe {
                let Ok(event) = CreateEventW(None, true, false, PCWSTR(name.as_ptr())) else { return };
                if WaitForSingleObject(event, INFINITE) == WAIT_OBJECT_0 {
                    // Told by the service's install, upgraded from the
                    // computer's page: this person's copy is cleared and its
                    // entries go (as this person, whose they are), so a
                    // leftover can't sign in to the server or be uninstalled
                    // in the service's name.
                    if crate::upgrade::under_way() && super::system::installed() {
                        crate::carry::forget(&crate::access::dir());
                        remove_entries();
                    }
                    crate::logs::exit(0);
                }
                let _ = CloseHandle(event);
            }
        })
        .ok();
}

/// Tells the serving agent to quit (opening the event it waits on).
fn signal_quit() {
    let name = wide(QUIT_EVENT);
    // SAFETY: opens the named event if it exists, sets it, closes it.
    unsafe {
        if let Ok(event) = OpenEventW(windows::Win32::System::Threading::EVENT_MODIFY_STATE, false, PCWSTR(name.as_ptr())) {
            let _ = SetEvent(event);
            let _ = CloseHandle(event);
        }
    }
}

/// Whether it's installed (set to start at sign-in).
pub fn installed() -> bool {
    paths::installed_exe().exists()
}

/// Periscope Agent in the Start menu, for turning it on again after
/// quitting. Written on install, and by the serving agent whenever it
/// starts, so a copy that came as an update has it too.
pub fn launcher() -> Result<()> {
    let exe = paths::installed_exe();
    let programs = super::known_folder(&windows::Win32::UI::Shell::FOLDERID_Programs)
        .unwrap_or_else(|| paths::home().join(r"AppData\Roaming\Microsoft\Windows\Start Menu\Programs"));
    std::fs::create_dir_all(&programs)?;
    let link = programs.join("Periscope Agent.lnk");
    if !link.exists() {
        shortcut(&link, &exe, "start").context("couldn't make the Start menu shortcut")?;
    }
    Ok(())
}

/// After joining a server: the running agent restarted so it connects to
/// it, if this was its own setup (not a test's, or a help session's).
pub fn joined() {
    if crate::access::dir() == paths::config_dir() && already_running() {
        signal_quit();
        std::thread::sleep(Duration::from_millis(400));
        let exe = paths::installed_exe();
        if exe.exists() {
            let _ = spawn_serving(&exe);
        }
    }
}

/// Everything [install] put down gone, and the running agent stopped
/// cleanly; [said] is printed first.
///
/// A program can't delete the folder it's running from, so when this is the
/// installed copy it re-runs itself from a temp copy (as installers do) to
/// finish the job.
pub fn remove(said: &str) {
    let me = std::env::current_exe().unwrap_or_default();
    let from_install = me.starts_with(paths::install_dir());
    if from_install && std::env::var_os("PERISCOPE_UNINSTALL_TEMP").is_none() {
        // Copy out and hand off, so the folder is free to delete.
        let tmp = std::env::temp_dir().join("periscope-agent-uninstall.exe");
        if std::fs::copy(&me, &tmp).is_ok() {
            use std::os::windows::process::CommandExt as _;
            const FLAGS: u32 = 0x0800_0000 | 0x0000_0008 | 0x0000_0200;
            let _ = std::process::Command::new(&tmp)
                .arg("uninstall")
                .env("PERISCOPE_UNINSTALL_TEMP", "1")
                .args(std::env::args().skip(2))
                .creation_flags(FLAGS)
                .stdin(std::process::Stdio::null())
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn();
            println!("{said}");
            return;
        }
    }
    let _ = set_run(None);
    delete_key(UNINSTALL_KEY);
    if let Some(p) = super::known_folder(&windows::Win32::UI::Shell::FOLDERID_Programs) {
        let _ = std::fs::remove_file(p.join("Periscope Agent.lnk"));
    }
    signal_quit();
    std::thread::sleep(Duration::from_millis(500));
    let _ = std::fs::remove_dir_all(paths::install_dir());
    println!("{said}");
}

/// The installed agent's own output, newest last (the file before it too,
/// when it filled), and when it was last written: what didn't go through
/// the log (crate::logs), such as a crash. None when there's none (a help
/// session, a test run from a terminal).
pub fn output() -> Option<(String, u64)> {
    let path = paths::log_file();
    let when = std::fs::metadata(&path).and_then(|m| m.modified()).ok()?;
    let text = crate::diagnostics::read_rotated(&path)?;
    Some((text, when.duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)))
}

/// Sends this process's output to the log file (the installed agent has no
/// terminal), kept to the last [crate::diagnostics::LOG_KEPT] bytes: past
/// half of that it's moved aside (over the one before it) and a new one is
/// started, checked now and every half minute (detailed logging kept on
/// writes all day). The service and its worker both write it, so each opens
/// the file again every time, to follow it when the other moved it aside.
pub fn log_to_file() {
    crate::logs::output_is_file();
    let path = paths::log_file();
    let _ = std::fs::create_dir_all(path.parent().unwrap_or(&path));
    crate::diagnostics::rotate(&path, crate::diagnostics::LOG_KEPT);
    let mut open = open_log(&path, None);
    let _ = std::thread::Builder::new().name("log file".into()).spawn(move || {
        loop {
            std::thread::sleep(Duration::from_secs(30));
            crate::diagnostics::rotate(&path, crate::diagnostics::LOG_KEPT);
            open = open_log(&path, open.take());
        }
    });
}

/// Opens the log at [path] for this process's output; the file it wrote to
/// before ([was]) is closed only on the next turn, so a line being written
/// to it as it's swapped still lands.
fn open_log(path: &std::path::Path, was: Option<(std::fs::File, Option<std::fs::File>)>) -> Option<(std::fs::File, Option<std::fs::File>)> {
    let Ok(file) = std::fs::OpenOptions::new().create(true).append(true).open(path) else { return was };
    use std::os::windows::io::AsRawHandle as _;
    use windows::Win32::System::Console::{SetStdHandle, STD_ERROR_HANDLE, STD_OUTPUT_HANDLE};
    let handle = HANDLE(file.as_raw_handle());
    // SAFETY: a valid file handle, set as this process's output; it's kept
    // open (returned, and held by the log thread) while it's in use.
    unsafe {
        let _ = SetStdHandle(STD_OUTPUT_HANDLE, handle);
        let _ = SetStdHandle(STD_ERROR_HANDLE, handle);
    }
    // The one before the last is dropped (closed) here.
    Some((file, was.map(|(last, _)| last)))
}

/// Starts the installed agent serving, detached: its own process group, no
/// window, and no inherited console handles, so whatever started it (an
/// installer, a terminal, the Start menu) doesn't wait on it.
fn spawn_serving(exe: &std::path::Path) -> std::io::Result<()> {
    use std::os::windows::process::CommandExt as _;
    // CREATE_NO_WINDOW | DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP.
    const FLAGS: u32 = 0x0800_0000 | 0x0000_0008 | 0x0000_0200;
    std::process::Command::new(exe)
        .arg("serve")
        .creation_flags(FLAGS)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn()
        .map(|_| ())
}

/// Sets the Run value to [exe] with `serve`, or removes it (None).
/// The tray client's start for everyone who signs in (the machine-wide
/// startup list): `periscope-agent tray`; None takes it out. Needs an
/// administrator, as the service's install has.
pub(super) fn set_tray_run(exe: Option<&std::path::Path>) -> Result<()> {
    const NAME: &str = "PeriscopeAgentTray";
    // SAFETY: the key is opened and closed here; the value's bytes outlive the call.
    unsafe {
        let mut key = HKEY::default();
        let path = wide(RUN_KEY);
        RegOpenKeyExW(windows::Win32::System::Registry::HKEY_LOCAL_MACHINE, PCWSTR(path.as_ptr()), None, KEY_SET_VALUE, &mut key)
            .ok()
            .context("couldn't open the machine's startup list")?;
        let result = match exe {
            Some(exe) => set_string(key, NAME, &format!("\"{}\" tray", exe.display())),
            None => {
                let name = wide(NAME);
                let _ = RegDeleteValueW(key, PCWSTR(name.as_ptr()));
                Ok(())
            }
        };
        let _ = RegCloseKey(key);
        result
    }
}

fn set_run(exe: Option<&std::path::Path>) -> Result<()> {
    let name = wide(RUN_NAME);
    // SAFETY: the key is opened and closed here; the value's bytes outlive
    // the call.
    unsafe {
        let mut key = HKEY::default();
        let path = wide(RUN_KEY);
        RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(path.as_ptr()), None, KEY_SET_VALUE, &mut key)
            .ok()
            .context("couldn't open the startup list")?;
        let result = match exe {
            Some(exe) => set_string(key, RUN_NAME, &format!("\"{}\" serve", exe.display())),
            None => {
                let _ = RegDeleteValueW(key, PCWSTR(name.as_ptr()));
                Ok(())
            }
        };
        let _ = RegCloseKey(key);
        result?;
    }
    Ok(())
}

/// The entry in Settings > Apps, so it uninstalls like any program.
fn register_uninstall(exe: &std::path::Path, dir: &std::path::Path) -> Result<()> {
    let key_path = wide(UNINSTALL_KEY);
    // SAFETY: the key is created, filled and closed here.
    unsafe {
        let mut key = HKEY::default();
        RegCreateKeyExW(
            HKEY_CURRENT_USER,
            PCWSTR(key_path.as_ptr()),
            None,
            PCWSTR::null(),
            REG_OPTION_NON_VOLATILE,
            KEY_SET_VALUE,
            None,
            &mut key,
            None,
        )
        .ok()
        .context("couldn't register the uninstaller")?;
        let set = |name: &str, value: &str| set_string(key, name, value);
        let _ = set("DisplayName", "Periscope Agent");
        let _ = set("DisplayVersion", env!("CARGO_PKG_VERSION"));
        let _ = set("Publisher", "Periscope");
        let _ = set("DisplayIcon", &exe.display().to_string());
        let _ = set("InstallLocation", &dir.display().to_string());
        let _ = set("UninstallString", &format!("\"{}\" uninstall", exe.display()));
        // No Change or Repair buttons; it's install-or-remove.
        for flag in ["NoModify", "NoRepair"] {
            let fname = wide(flag);
            let one = 1u32;
            let _ = RegSetValueExW(key, PCWSTR(fname.as_ptr()), None, REG_DWORD, Some(&one.to_ne_bytes()));
        }
        let _ = RegCloseKey(key);
    }
    Ok(())
}

/// Sets a string value on an open key.
unsafe fn set_string(key: HKEY, name: &str, value: &str) -> Result<()> {
    let n = wide(name);
    let v = wide(value);
    // SAFETY: the bytes are the UTF-16 string, ending zero and all.
    let bytes = unsafe { std::slice::from_raw_parts(v.as_ptr().cast::<u8>(), v.len() * 2) };
    // SAFETY: a valid open key and a value named by n.
    unsafe {
        RegSetValueExW(key, PCWSTR(n.as_ptr()), None, REG_SZ, Some(bytes)).ok().with_context(|| format!("set {name}"))
    }
}

/// Deletes a registry key under HKCU (the uninstall entry).
fn delete_key(path: &str) {
    let w = wide(path);
    // SAFETY: a plain key path under HKCU.
    unsafe {
        let _ = RegDeleteTreeW(HKEY_CURRENT_USER, PCWSTR(w.as_ptr()));
    }
}

/// A Windows shortcut (.lnk) at [path] that runs [target] with [args].
fn shortcut(path: &std::path::Path, target: &std::path::Path, args: &str) -> Result<()> {
    use windows::Win32::System::Com::{
        CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, IPersistFile,
    };
    use windows::Win32::UI::Shell::{IShellLinkW, ShellLink};
    use windows::core::Interface as _;
    // SAFETY: COM for this call; the link is filled in and saved, the
    // strings outlive it.
    unsafe {
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
        let t = wide(&target.to_string_lossy());
        link.SetPath(PCWSTR(t.as_ptr()))?;
        let a = wide(args);
        link.SetArguments(PCWSTR(a.as_ptr()))?;
        if let Some(dir) = target.parent() {
            let d = wide(&dir.to_string_lossy());
            link.SetWorkingDirectory(PCWSTR(d.as_ptr()))?;
        }
        let file: IPersistFile = link.cast()?;
        let p = wide(&path.to_string_lossy());
        file.Save(PCWSTR(p.as_ptr()), true)?;
    }
    Ok(())
}

/// A Windows handle closed when dropped.
pub struct Handle(HANDLE);

unsafe impl Send for Handle {}

impl Drop for Handle {
    fn drop(&mut self) {
        // SAFETY: a handle this owns.
        let _ = unsafe { CloseHandle(self.0) };
    }
}
