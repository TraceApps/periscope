//! A help link carried in the agent's own file: the server appends one to
//! the Windows agent it hands someone being helped (Periscope-Help.exe from
//! the help page), so opening that file is all they do. Read from the end
//! of the file; nothing is written anywhere.

use std::io::{Read as _, Seek as _, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

/// The person being helped closed the window (or pressed Ctrl+C): the
/// viewer is told the session was stopped here (`e stopped`), not ended
/// from the server.
pub static STOPPED_HERE: AtomicBool = AtomicBool::new(false);

/// Closing the window, or Ctrl+C, ends the help session now, as Stop on a
/// phone or in a browser does: the helper's viewer is told, and the server
/// ends the help session (rather than ten minutes later).
pub fn end_on_close(e: crate::server::Enrollment) {
    let _ = ENROLLED.set(e);
    #[cfg(windows)]
    {
        use windows::core::BOOL;
        use windows::Win32::System::Console::SetConsoleCtrlHandler;
        // Ctrl+C, Ctrl+Break, the window closed: the help ends.
        unsafe extern "system" fn on_close(kind: u32) -> BOOL {
            if kind <= 2 {
                leave();
                std::process::exit(0);
            }
            BOOL(0)
        }
        // SAFETY: a handler for this process's console, kept for its life.
        unsafe {
            let _ = SetConsoleCtrlHandler(Some(on_close), true);
        }
    }
    #[cfg(target_os = "linux")]
    {
        static ASKED: AtomicBool = AtomicBool::new(false);
        extern "C" fn on_signal(_: libc::c_int) {
            ASKED.store(true, Ordering::SeqCst);
        }
        let handler = on_signal as extern "C" fn(libc::c_int) as libc::sighandler_t;
        // SAFETY: the handler only sets a flag, which is safe in a signal.
        unsafe {
            libc::signal(libc::SIGINT, handler);
            libc::signal(libc::SIGTERM, handler);
            libc::signal(libc::SIGHUP, handler);
        }
        let _ = std::thread::Builder::new().name("help close".into()).spawn(|| {
            while !ASKED.load(Ordering::SeqCst) {
                std::thread::sleep(Duration::from_millis(100));
            }
            leave();
            std::process::exit(0);
        });
    }
}

static ENROLLED: std::sync::OnceLock<crate::server::Enrollment> = std::sync::OnceLock::new();

/// The viewer told (the stream loop sends `e stopped` within a moment), then
/// the server: the help session is over.
fn leave() {
    STOPPED_HERE.store(true, Ordering::SeqCst);
    crate::server::DISCONNECT.store(true, Ordering::SeqCst);
    std::thread::sleep(Duration::from_millis(400));
    if let Some(e) = ENROLLED.get() {
        // Over there first: Windows closes the console about 5 seconds
        // after its window is closed, and the session then ends as lost.
        // Its report after (the server keeps it by the help session's own
        // secret once the computer is gone), in what's left of those seconds.
        let _ = ureq::delete(&format!("{}/api/agent", e.url))
            .header("Authorization", &format!("Bearer {}.{}", e.device, e.secret))
            .config()
            .timeout_global(Some(Duration::from_millis(1500)))
            .build()
            .call();
        crate::session_report::send(e, Duration::from_secs(3));
    }
    println!("\nThe help session is over.");
}

/// What comes before the link, at the end of the file (the server's
/// devices.rs appends the same), and a newline after it.
pub const MARK: &[u8] = b"\nPERISCOPE-HELP-LINK:";

/// The help link at the end of [tail], if there is one.
pub fn in_tail(tail: &[u8]) -> Option<String> {
    let at = tail.windows(MARK.len()).rposition(|w| w == MARK)?;
    let rest = &tail[at + MARK.len()..];
    let end = rest.iter().position(|b| *b == b'\n')?;
    let link = std::str::from_utf8(&rest[..end]).ok()?;
    let plain = link.chars().all(|c| c.is_ascii_graphic());
    ((link.starts_with("https://") || link.starts_with("http://")) && link.contains("/join/") && plain).then(|| link.to_owned())
}

/// The window shows the person only what's for them (Ready, messages, files
/// on their way, as the Linux command's does): the log goes to this
/// session's file in the temporary folder, and the video libraries' own
/// chatter nowhere.
pub fn quiet_window() {
    ffmpeg_next::util::log::set_level(ffmpeg_next::util::log::Level::Quiet);
    // This session's own file (a new one each time, never one overwritten),
    // shared with its report's log (crate::session_report).
    let Ok(file) = std::fs::OpenOptions::new().create(true).append(true).open(crate::session_report::log_path()) else { return };
    crate::logs::output_is_file();
    #[cfg(windows)]
    {
        use std::os::windows::io::IntoRawHandle as _;
        use windows::Win32::Foundation::HANDLE;
        use windows::Win32::System::Console::{STD_ERROR_HANDLE, SetStdHandle};
        // SAFETY: a file handle of our own, kept open (never closed) for as
        // long as the process writes its log to it.
        unsafe {
            let _ = SetStdHandle(STD_ERROR_HANDLE, HANDLE(file.into_raw_handle()));
        }
    }
    #[cfg(target_os = "linux")]
    {
        use std::os::fd::IntoRawFd as _;
        // SAFETY: our own open file, made this process's stderr for good.
        unsafe {
            libc::dup2(file.into_raw_fd(), 2);
        }
    }
}

/// The help link this program's own file carries, if any.
pub fn own() -> Option<String> {
    let mut f = std::fs::File::open(std::env::current_exe().ok()?).ok()?;
    let n = f.metadata().ok()?.len().min(1024);
    f.seek(SeekFrom::End(-(n as i64))).ok()?;
    let mut tail = vec![0; n as usize];
    f.read_exact(&mut tail).ok()?;
    in_tail(&tail)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_link_appended_to_the_file_is_found() {
        let mut file = b"MZ\x90\x00 the program itself ...".to_vec();
        assert_eq!(in_tail(&file), None);
        file.extend_from_slice(b"\nPERISCOPE-HELP-LINK:https://periscope.example.com/join/ABCDE-FGHIJ\n");
        assert_eq!(in_tail(&file).as_deref(), Some("https://periscope.example.com/join/ABCDE-FGHIJ"));
    }

    #[test]
    fn anything_else_there_is_not_a_link() {
        for bad in [
            &b"\nPERISCOPE-HELP-LINK:file:///etc/passwd/join/x\n"[..],
            b"\nPERISCOPE-HELP-LINK:https://example.com/elsewhere\n",
            b"\nPERISCOPE-HELP-LINK:https://example.com/join/A B\n",
            b"\nPERISCOPE-HELP-LINK:https://example.com/join/AB",
        ] {
            assert_eq!(in_tail(bad), None, "{}", String::from_utf8_lossy(bad));
        }
    }
}
