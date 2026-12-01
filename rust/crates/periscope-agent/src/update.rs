//! Updating this agent when its Periscope Server says to: the server's
//! build is downloaded, checked against the checksum the server gave, and
//! put in place of this program, which then starts again as it (the same
//! process, so a service stays running). Never while someone's connected:
//! it waits until nobody is.

use std::io::Read as _;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use sha2::{Digest, Sha256};

use crate::settings::Status;

/// This program's own checksum, which says which build it is.
pub fn build() -> &'static str {
    static BUILD: OnceLock<String> = OnceLock::new();
    BUILD.get_or_init(|| {
        std::env::current_exe()
            .and_then(std::fs::read)
            .map(|bytes| hex(&Sha256::digest(bytes)))
            .unwrap_or_default()
    })
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Whether [bytes] are an executable for this operating system and
/// processor: a Windows x64 program (PE, machine x86-64) or a Linux one
/// (ELF, this machine's architecture).
fn runs_here(bytes: &[u8]) -> bool {
    #[cfg(windows)]
    {
        // "MZ", then the offset of the "PE\0\0" header (at 0x3c), whose
        // machine field is 0x8664 for x64.
        if bytes.len() < 0x40 || &bytes[..2] != b"MZ" {
            return false;
        }
        let pe = u32::from_le_bytes([bytes[0x3c], bytes[0x3d], bytes[0x3e], bytes[0x3f]]) as usize;
        bytes.get(pe..pe + 6).is_some_and(|h| &h[..4] == b"PE\0\0" && u16::from_le_bytes([h[4], h[5]]) == 0x8664)
    }
    #[cfg(unix)]
    {
        // "\x7fELF", with the machine at byte 18: 62 is x86-64, 183 aarch64.
        let want: u16 = if cfg!(target_arch = "aarch64") { 183 } else { 62 };
        bytes.len() > 20 && &bytes[..4] == b"\x7fELF" && u16::from_le_bytes([bytes[18], bytes[19]]) == want
    }
}

/// Where an update has got to, for the server's page: the state (downloading,
/// verifying, waiting, installing, failed), how far a download is, and in
/// words why, if it failed. [revision] says it changed, for the connection
/// to the server to send.
#[derive(Clone, Default)]
pub struct Progress {
    pub revision: u64,
    pub state: &'static str,
    pub percent: Option<u8>,
    pub detail: String,
}

static PROGRESS: Mutex<Progress> = Mutex::new(Progress { revision: 0, state: "", percent: None, detail: String::new() });

pub fn progress() -> Progress {
    PROGRESS.lock().unwrap().clone()
}

fn report(state: &'static str, percent: Option<u8>, detail: &str) {
    let mut p = PROGRESS.lock().unwrap();
    p.revision += 1;
    p.state = state;
    p.percent = percent;
    p.detail = detail.to_owned();
}

static UNDER_WAY: AtomicBool = AtomicBool::new(false);

/// Starts updating from [url] (the server's build), which must have
/// [sha256]; nothing if it's this build already, or an update is under way.
pub fn start(url: String, sha256: String, status: Arc<Mutex<Status>>) {
    if sha256.eq_ignore_ascii_case(build()) {
        logln!("update: this is that build already");
        report("failed", None, "It already runs the build the server has, so there was nothing to install.");
        return;
    }
    if UNDER_WAY.swap(true, Ordering::SeqCst) {
        return;
    }
    let _ = std::thread::Builder::new().name("update".into()).spawn(move || {
        if let Err(e) = update(&url, &sha256, &status) {
            logln!("update failed: {e:#}");
            report("failed", None, &format!("{e:#}"));
            UNDER_WAY.store(false, Ordering::SeqCst);
        }
    });
}

/// How long a download's server has to answer, and the whole of it to
/// come: with no limit, a connection gone quiet would leave an update
/// "downloading" for good, and no later one could start.
pub const ANSWER_WITHIN: Duration = Duration::from_secs(30);
pub const DOWNLOAD_WITHIN: Duration = Duration::from_secs(15 * 60);

/// Asks for [url], giving up when nothing answers within [answer] or the
/// whole of it hasn't come within [whole].
pub fn download(url: &str, answer: Duration, whole: Duration) -> Result<ureq::http::Response<ureq::Body>, ureq::Error> {
    ureq::get(url)
        .config()
        .timeout_resolve(Some(answer))
        .timeout_connect(Some(answer))
        .timeout_recv_response(Some(answer))
        .timeout_recv_body(Some(whole))
        .build()
        .call()
}

fn update(url: &str, sha256: &str, status: &Mutex<Status>) -> Result<()> {
    let exe = std::env::current_exe().context("can't find this program")?;
    // The build's checksum is in the address too: a cache on the way (a
    // Cloudflare tunnel keeps .exe files for hours) must not hand back an
    // older copy under the same address.
    let url = &format!("{url}{}v={sha256}", if url.contains('?') { '&' } else { '?' });
    logln!("update: downloading {url}");
    report("downloading", Some(0), "");
    let mut body = Vec::new();
    let response = download(url, ANSWER_WITHIN, DOWNLOAD_WITHIN).with_context(|| format!("couldn't download {url}"))?;
    let total = response.body().content_length();
    let mut reader = response.into_body().into_reader().take(200 << 20);
    let mut chunk = vec![0u8; 64 * 1024];
    let mut last = Instant::now();
    loop {
        let n = reader.read(&mut chunk)?;
        if n == 0 {
            break;
        }
        body.extend_from_slice(&chunk[..n]);
        if last.elapsed() > Duration::from_millis(700) {
            last = Instant::now();
            if let Some(total) = total.filter(|t| *t > 0) {
                report("downloading", Some((body.len() as u64 * 100 / total).min(100) as u8), "");
            }
        }
    }
    report("verifying", None, "");
    let got = hex(&Sha256::digest(&body));
    if !got.eq_ignore_ascii_case(sha256) {
        bail!(
            "the download isn't the build the server named, so it was thrown away (it may be an older copy kept by a cache between here and the server; checksum {})",
            &got[..12]
        );
    }
    // Whatever the server named, never put in place a program this computer
    // can't run: it would leave the agent dead with nothing to start again.
    if !runs_here(&body) {
        bail!("the download isn't a program for this computer (the server sent another platform's build)");
    }
    // Beside this program, so putting it in place is one rename.
    let new = exe.with_extension("new");
    std::fs::write(&new, &body).with_context(|| format!("can't write {}", new.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(&new, std::fs::Permissions::from_mode(0o755))?;
    }
    // Nobody's session is cut short for it.
    let mut said = false;
    while status.lock().unwrap().viewer.is_some() {
        if !said {
            logln!("update: waiting until nobody's connected");
            report("waiting", None, "until nobody is connected");
            said = true;
        }
        std::thread::sleep(Duration::from_secs(5));
    }
    // The one before is kept (as `.old`), with a marker saying a new build
    // is on trial: if it keeps failing to stay up, startup_check puts the old
    // one back. Windows won't write over a running program, but will rename it.
    let old = exe.with_extension("old");
    #[cfg(windows)]
    clear_old(&old);
    #[cfg(unix)]
    let _ = std::fs::remove_file(&old);
    report("installing", None, "");
    put_in_place(&exe, &new, &old, cfg!(windows), REPLACE_PAUSE)?;
    logln!("update: in place, starting again");
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt as _;
        let err = std::process::Command::new(&exe).args(std::env::args_os().skip(1)).exec();
        bail!("couldn't start the new build: {err}")
    }
    #[cfg(windows)]
    {
        // The service's worker just ends: the service starts the new build
        // (and puts the old one back if that keeps failing).
        if crate::win::paths::service_mode() {
            crate::logs::exit(0);
        }
        // Otherwise the new build is started beside this one and told to wait
        // for it to end (it holds the single-instance lock and the settings
        // page's port); one that dies at once is put right back.
        let args: Vec<_> = std::env::args_os().skip(1).collect();
        let put_back = |why: String| -> Result<()> {
            logln!("update: {why}; going back to the one before");
            let bad = exe.with_extension("bad");
            let _ = std::fs::remove_file(&bad);
            std::fs::rename(&exe, &bad)?;
            std::fs::rename(&old, &exe)?;
            let _ = std::fs::remove_file(trial_marker(&exe));
            crate::win::service::start_detached(&exe, args.clone(), None).context("couldn't start the old build again")?;
            Ok(())
        };
        let mut child = match crate::win::service::start_detached(&exe, args.clone(), Some(std::process::id())) {
            Ok(child) => child,
            Err(e) => {
                put_back(format!("couldn't start the new build: {e}"))?;
                crate::logs::exit(0);
            }
        };
        for _ in 0..10 {
            std::thread::sleep(Duration::from_millis(300));
            if let Ok(Some(code)) = child.try_wait() {
                put_back(format!("the new build ended at once ({code})"))?;
                crate::logs::exit(0);
            }
        }
        // It's waiting for this one to end, which frees what it needs.
        crate::logs::exit(0)
    }
}

/// How often putting the new build in place is tried, and how long
/// between: something else may hold a file just written for a moment (a
/// virus scanner reading it).
const REPLACE_TRIES: u32 = 10;
const REPLACE_PAUSE: Duration = Duration::from_millis(300);

/// Puts the build at [new] in place of the program at [exe], the one
/// before kept at [old], and marks it as on trial. [aside] is Windows's
/// way, where a running program can't be written over but can be renamed:
/// it's moved to [old] first, and if the new one then can't be put in its
/// place, moved back, so there's always a program at [exe] for the next
/// start (the service starts its worker from there at every sign-in).
/// Elsewhere the one before is copied to [old] and replaced in one step.
fn put_in_place(exe: &std::path::Path, new: &std::path::Path, old: &std::path::Path, aside: bool, pause: Duration) -> Result<()> {
    if aside {
        std::fs::rename(exe, old).with_context(|| format!("can't move {} aside", exe.display()))?;
    } else {
        std::fs::copy(exe, old).with_context(|| format!("can't keep {}", old.display()))?;
    }
    let _ = std::fs::write(trial_marker(exe), "0");
    let mut failed = None;
    for attempt in 0..REPLACE_TRIES {
        if attempt > 0 {
            std::thread::sleep(pause);
        }
        match std::fs::rename(new, exe) {
            Ok(()) => return Ok(()),
            Err(e) => failed = Some(e),
        }
    }
    let failed = failed.expect("tried at least once");
    // Not on trial: the one before runs on.
    let _ = std::fs::remove_file(trial_marker(exe));
    if aside {
        let mut back = std::fs::rename(old, exe);
        for _ in 1..REPLACE_TRIES {
            if back.is_ok() {
                break;
            }
            std::thread::sleep(pause);
            back = std::fs::rename(old, exe);
        }
        if let Err(e) = back {
            logln!("update: couldn't put {} back at {}: {e}", old.display(), exe.display());
            bail!(
                "couldn't put the new build in place ({failed}), and couldn't put the one before back ({e}): it's at {} and has to be renamed to {} by hand",
                old.display(),
                exe.file_name().unwrap_or_default().to_string_lossy()
            );
        }
    }
    let _ = std::fs::remove_file(new);
    Err(failed).with_context(|| format!("couldn't put the new build in place of {} (the one before was kept)", exe.display()))
}

/// Present while a new build is on trial: how many times it has started.
fn trial_marker(exe: &std::path::Path) -> std::path::PathBuf {
    exe.with_extension("trial")
}

/// Whether this build has just been put in place by an update and is still
/// on trial.
#[cfg(windows)]
pub fn on_trial() -> bool {
    std::env::current_exe().is_ok_and(|exe| trial_marker(&exe).exists())
}

/// What a start does about a build on trial: [tries] is how many starts it
/// has had, this one included.
#[derive(Debug, PartialEq)]
enum Trial {
    /// Keep going, and call it good once it has stayed up.
    Continue,
    /// It keeps failing: put the build before it back.
    GoBack,
}

fn judge(tries: u32, have_old: bool) -> Trial {
    if tries > 3 && have_old { Trial::GoBack } else { Trial::Continue }
}

/// Makes room for the build being replaced at [old]. The one there may
/// still be running: the Windows service's own process stays on the build
/// it started with, which an update moved to `.old`, so it can't be removed
/// or written over. A running program can be renamed, though: it's moved
/// to a name of its own (`.old-<time>`), cleared by a later start once
/// nothing runs it ([clear_leftovers]).
#[cfg(windows)]
fn clear_old(old: &std::path::Path) {
    if !old.exists() || std::fs::remove_file(old).is_ok() {
        return;
    }
    let aside = old.with_extension(format!("old-{}", crate::access::now()));
    if let Err(e) = std::fs::rename(old, &aside) {
        logln!("update: couldn't move {} aside: {e}", old.display());
    }
}

/// Builds moved aside while they still ran ([clear_old]), removed now
/// where nothing runs them any more.
#[cfg(windows)]
fn clear_leftovers(exe: &std::path::Path) {
    let (Some(dir), Some(stem)) = (exe.parent(), exe.file_stem().and_then(|s| s.to_str())) else { return };
    let Ok(entries) = std::fs::read_dir(dir) else { return };
    let prefix = format!("{stem}.old-");
    for e in entries.flatten() {
        if e.file_name().to_str().is_some_and(|n| n.starts_with(&prefix)) {
            let _ = std::fs::remove_file(e.path());
        }
    }
}

/// Run first by anything that serves. A build that has just replaced the
/// one before is on trial: if it is started four times without staying up
/// for a minute and a half (it crashes, or can't run here), the build
/// before it is put back and started, so an update can't strand a computer.
pub fn startup_check() {
    let Ok(exe) = std::env::current_exe() else { return };
    #[cfg(windows)]
    clear_leftovers(&exe);
    let marker = trial_marker(&exe);
    let Ok(text) = std::fs::read_to_string(&marker) else { return };
    let tries = text.trim().parse::<u32>().unwrap_or(0) + 1;
    let old = exe.with_extension("old");
    if judge(tries, old.exists()) == Trial::GoBack {
        logln!("update: this build failed to stay up {tries} times; going back to the one before");
        let _ = std::fs::remove_file(&marker);
        let bad = exe.with_extension("bad");
        let _ = std::fs::remove_file(&bad);
        if std::fs::rename(&exe, &bad).is_ok() && std::fs::rename(&old, &exe).is_ok() {
            relaunch(&exe);
        }
        return;
    }
    let _ = std::fs::write(&marker, tries.to_string());
    // Stayed up: no longer on trial.
    let _ = std::thread::Builder::new().name("trial".into()).spawn(move || {
        std::thread::sleep(Duration::from_secs(90));
        if std::fs::remove_file(&marker).is_ok() {
            logln!("update: this build has stayed up; it's kept");
        }
    });
}

/// Starts [exe] in this one's place: the same process on Unix; beside it,
/// with this one ending, on Windows.
fn relaunch(exe: &std::path::Path) {
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt as _;
        let err = std::process::Command::new(exe).args(std::env::args_os().skip(1)).exec();
        logln!("update: couldn't start the build before: {err}");
    }
    #[cfg(windows)]
    {
        let args: Vec<_> = std::env::args_os().skip(1).collect();
        let _ = crate::win::service::start_detached(exe, args, Some(std::process::id()));
        crate::logs::exit(0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_build_that_keeps_failing_is_taken_back() {
        assert_eq!(judge(1, true), Trial::Continue);
        assert_eq!(judge(3, true), Trial::Continue);
        assert_eq!(judge(4, true), Trial::GoBack);
        // Nothing to go back to: carry on.
        assert_eq!(judge(9, false), Trial::Continue);
    }

    /// A folder of its own with a program in it ("one"), and the paths an
    /// update uses.
    fn program(name: &str) -> (std::path::PathBuf, std::path::PathBuf, std::path::PathBuf) {
        let dir = std::env::temp_dir().join(format!("periscope-update-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let exe = dir.join("agent.exe");
        std::fs::write(&exe, "one").unwrap();
        (exe.clone(), exe.with_extension("new"), exe.with_extension("old"))
    }

    #[test]
    fn a_new_build_goes_in_with_the_one_before_kept() {
        for aside in [false, true] {
            let (exe, new, old) = program(if aside { "in-aside" } else { "in" });
            std::fs::write(&new, "two").unwrap();
            put_in_place(&exe, &new, &old, aside, Duration::ZERO).unwrap();
            assert_eq!(std::fs::read_to_string(&exe).unwrap(), "two");
            assert_eq!(std::fs::read_to_string(&old).unwrap(), "one");
            assert!(trial_marker(&exe).exists() && !new.exists());
            std::fs::remove_dir_all(exe.parent().unwrap()).unwrap();
        }
    }

    #[test]
    fn a_new_build_that_cant_go_in_leaves_the_one_before_in_place() {
        // Windows's way (the running program moved aside first): the new
        // one can't be renamed into place (here it isn't there; there,
        // something holds it), and the program must still be where the
        // next start looks for it, not on trial.
        for aside in [true, false] {
            let (exe, new, old) = program(if aside { "back-aside" } else { "back" });
            let e = put_in_place(&exe, &new, &old, aside, Duration::ZERO).unwrap_err();
            assert!(format!("{e:#}").contains("the one before was kept"), "{e:#}");
            assert_eq!(std::fs::read_to_string(&exe).unwrap(), "one");
            assert!(!trial_marker(&exe).exists());
            std::fs::remove_dir_all(exe.parent().unwrap()).unwrap();
        }
    }

    #[test]
    fn a_new_build_held_for_a_moment_still_goes_in() {
        // Held at first (a scanner reading it), free a moment later.
        let (exe, new, old) = program("held");
        let late = new.clone();
        let writer = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(60));
            std::fs::write(late, "two").unwrap();
        });
        put_in_place(&exe, &new, &old, true, Duration::from_millis(20)).unwrap();
        writer.join().unwrap();
        assert_eq!(std::fs::read_to_string(&exe).unwrap(), "two");
        std::fs::remove_dir_all(exe.parent().unwrap()).unwrap();
    }

    #[test]
    fn a_download_that_never_answers_gives_up() {
        // A server that takes the connection and says nothing, then one
        // that starts answering and stops.
        for start in [&b""[..], b"HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nabc"] {
            let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
            let url = format!("http://{}/agent", listener.local_addr().unwrap());
            let quiet = std::thread::spawn(move || {
                use std::io::Write as _;
                let (mut socket, _) = listener.accept().unwrap();
                let _ = socket.write_all(start);
                std::thread::sleep(Duration::from_secs(3));
            });
            let began = Instant::now();
            let got = download(&url, Duration::from_millis(300), Duration::from_millis(600)).and_then(|r| {
                let mut all = Vec::new();
                r.into_body().into_reader().read_to_end(&mut all).map_err(ureq::Error::Io)
            });
            assert!(got.is_err());
            assert!(began.elapsed() < Duration::from_secs(2), "{:?}", began.elapsed());
            quiet.join().unwrap();
        }
    }

    #[test]
    fn only_a_program_for_this_platform_is_taken() {
        assert!(!runs_here(b""));
        assert!(!runs_here(b"<html>Not found</html>"));
        #[cfg(unix)]
        {
            let mut elf = vec![0u8; 64];
            elf[..4].copy_from_slice(b"\x7fELF");
            let machine: u16 = if cfg!(target_arch = "aarch64") { 183 } else { 62 };
            elf[18..20].copy_from_slice(&machine.to_le_bytes());
            assert!(runs_here(&elf));
            // Another processor's, or a Windows program.
            elf[18..20].copy_from_slice(&40u16.to_le_bytes());
            assert!(!runs_here(&elf));
            assert!(!runs_here(b"MZ\x90\0\x03\0\0\0"));
        }
        #[cfg(windows)]
        {
            let mut pe = vec![0u8; 0x100];
            pe[..2].copy_from_slice(b"MZ");
            pe[0x3c] = 0x80;
            pe[0x80..0x84].copy_from_slice(b"PE\0\0");
            pe[0x84..0x86].copy_from_slice(&0x8664u16.to_le_bytes());
            assert!(runs_here(&pe));
            // A Linux program is not.
            assert!(!runs_here(b"\x7fELF\x02\x01\x01\0\0\0\0\0\0\0\0\0\x03\0\x3e\0"));
        }
    }
}
