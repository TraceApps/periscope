//! Lock on Disconnect on Windows (see crate::lock_leave): LockWorkStation in
//! the signed-in person's session. It only works from a program on that
//! person's desktop, so the service's worker (SYSTEM) starts it there as
//! them, the way the tray icon is started (system.rs); an agent running as
//! the person runs it itself. Windows' own rundll32 by its full path, so a
//! program of that name elsewhere is never the one run. The service locks
//! the console's session, not a Remote Desktop one (see BACKLOG).

use std::ffi::c_void;

use anyhow::{Context, Result};
use windows::Win32::Foundation::{CloseHandle, HANDLE, WAIT_OBJECT_0};
use windows::Win32::System::Environment::{CreateEnvironmentBlock, DestroyEnvironmentBlock};
use windows::Win32::System::RemoteDesktop::{WTSGetActiveConsoleSessionId, WTSQueryUserToken};
use windows::Win32::System::Threading::{
    CREATE_NO_WINDOW, CREATE_UNICODE_ENVIRONMENT, CreateProcessAsUserW, GetExitCodeProcess, PROCESS_INFORMATION, STARTUPINFOW,
    WaitForSingleObject,
};
use windows::core::{PCWSTR, PWSTR};

use super::{paths, wide};
use crate::lock_leave::Locked;

/// Windows' rundll32, by its full path.
fn rundll32() -> String {
    let root = std::env::var("SystemRoot").ok().filter(|r| !r.is_empty()).unwrap_or_else(|| r"C:\Windows".to_owned());
    format!(r"{root}\System32\rundll32.exe")
}

pub fn lock_session() -> Result<Locked> {
    if !paths::service_mode() {
        let status = std::process::Command::new(rundll32()).arg("user32.dll,LockWorkStation").status().context("couldn't run rundll32")?;
        anyhow::ensure!(status.success(), "LockWorkStation failed (exit code {:?})", status.code());
        return Ok(Locked::Yes);
    }
    // SAFETY: the person's token, used and closed here; the environment
    // block is freed; strings outlive CreateProcessAsUserW.
    unsafe {
        let session = WTSGetActiveConsoleSessionId();
        if session == u32::MAX {
            return Ok(Locked::Nothing("nobody is at the console"));
        }
        let mut token = HANDLE::default();
        // Nobody signed in (the sign-in screen): nothing to lock.
        if WTSQueryUserToken(session, &mut token).is_err() {
            return Ok(Locked::Nothing("nobody is signed in at the console"));
        }
        let result = (|| -> Result<Locked> {
            let program = wide(&rundll32());
            let mut cmd = wide(&format!("\"{}\" user32.dll,LockWorkStation", rundll32()));
            let mut desktop = wide(r"winsta0\default");
            let mut env: *mut c_void = std::ptr::null_mut();
            let have_env = CreateEnvironmentBlock(&mut env, Some(token), false).is_ok();
            let si = STARTUPINFOW { cb: size_of::<STARTUPINFOW>() as u32, lpDesktop: PWSTR(desktop.as_mut_ptr()), ..Default::default() };
            let mut pi = PROCESS_INFORMATION::default();
            let made = CreateProcessAsUserW(
                Some(token),
                PCWSTR(program.as_ptr()),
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
            made.context("couldn't start the lock in the person's session")?;
            let waited = WaitForSingleObject(pi.hProcess, 5_000);
            let mut code = 0u32;
            let read = GetExitCodeProcess(pi.hProcess, &mut code);
            let _ = CloseHandle(pi.hThread);
            let _ = CloseHandle(pi.hProcess);
            anyhow::ensure!(waited == WAIT_OBJECT_0, "the lock didn't finish within 5 seconds");
            read.context("couldn't read how the lock went")?;
            anyhow::ensure!(code == 0, "LockWorkStation failed (exit code {code})");
            Ok(Locked::Yes)
        })();
        let _ = CloseHandle(token);
        result
    }
}
