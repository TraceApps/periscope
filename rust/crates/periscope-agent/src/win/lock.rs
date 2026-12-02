//! Lock on Disconnect on Windows (see crate::lock_leave): LockWorkStation in
//! the signed-in person's session. It only works from a program on that
//! person's desktop, so the service's worker (SYSTEM) starts it there as
//! them, the way the tray icon is started (system.rs); an agent running as
//! the person runs it itself.

use std::ffi::c_void;

use anyhow::{Context, Result};
use windows::Win32::Foundation::{CloseHandle, HANDLE, WAIT_TIMEOUT};
use windows::Win32::System::Environment::{CreateEnvironmentBlock, DestroyEnvironmentBlock};
use windows::Win32::System::RemoteDesktop::{WTSGetActiveConsoleSessionId, WTSQueryUserToken};
use windows::Win32::System::Threading::{
    CREATE_NO_WINDOW, CREATE_UNICODE_ENVIRONMENT, CreateProcessAsUserW, PROCESS_INFORMATION, STARTUPINFOW, WaitForSingleObject,
};
use windows::core::{PCWSTR, PWSTR};

use super::{paths, wide};

/// The program that locks: Windows' own, through rundll32.
const LOCK: &str = r"rundll32.exe user32.dll,LockWorkStation";

pub fn lock_session() -> Result<()> {
    if !paths::service_mode() {
        let status = std::process::Command::new("rundll32.exe").arg("user32.dll,LockWorkStation").status()?;
        anyhow::ensure!(status.success(), "LockWorkStation failed");
        return Ok(());
    }
    // SAFETY: the person's token, used and closed here; the environment
    // block is freed; strings outlive CreateProcessAsUserW.
    unsafe {
        let session = WTSGetActiveConsoleSessionId();
        anyhow::ensure!(session != u32::MAX, "nobody is at the console");
        let mut token = HANDLE::default();
        // Nobody signed in (the sign-in screen): nothing to lock.
        if WTSQueryUserToken(session, &mut token).is_err() {
            return Ok(());
        }
        let result = (|| -> Result<()> {
            let mut cmd = wide(LOCK);
            let mut desktop = wide(r"winsta0\default");
            let mut env: *mut c_void = std::ptr::null_mut();
            let have_env = CreateEnvironmentBlock(&mut env, Some(token), false).is_ok();
            let si = STARTUPINFOW { cb: size_of::<STARTUPINFOW>() as u32, lpDesktop: PWSTR(desktop.as_mut_ptr()), ..Default::default() };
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
            made.context("couldn't start the lock in the person's session")?;
            let _ = WaitForSingleObject(pi.hProcess, 5_000) == WAIT_TIMEOUT;
            let _ = CloseHandle(pi.hThread);
            let _ = CloseHandle(pi.hProcess);
            Ok(())
        })();
        let _ = CloseHandle(token);
        result
    }
}
