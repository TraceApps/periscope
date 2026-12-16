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

static BUILD: OnceLock<String> = OnceLock::new();

/// This program's own checksum, which says which build it is (worked out
/// the first time it's asked, unless [check_build] has started on it).
pub fn build() -> &'static str {
    BUILD.get_or_init(|| {
        let began = Instant::now();
        // AGENT_TEST_SLOW_BUILD=30: as a slow computer, 30 s more (test
        // builds only).
        #[cfg(debug_assertions)]
        if let Some(secs) = std::env::var("AGENT_TEST_SLOW_BUILD").ok().and_then(|s| s.parse().ok()) {
            std::thread::sleep(Duration::from_secs(secs));
        }
        let sum = std::env::current_exe()
            .and_then(|exe| checksum(std::fs::File::open(exe)?))
            .unwrap_or_default();
        logln!("this build is {} (checked in {} ms)", &sum[..sum.len().min(8)], began.elapsed().as_millis());
        sum
    })
}

/// Starts working out [build] on a thread of its own, at once: the whole
/// program is read for it, which takes a moment (half a minute for a debug
/// build), and nothing that has to answer straight away (the connection to
/// the server, see server.rs) waits on it. Before an update can move the
/// program aside, too.
pub fn check_build() {
    if BUILD.get().is_none() {
        let started = std::thread::Builder::new().name("build".into()).spawn(|| {
            build();
        });
        // No thread for it: worked out here, then, rather than never (the
        // hello waits for it).
        if started.is_err() {
            build();
        }
    }
}

/// [build], once it's known.
pub fn build_known() -> Option<&'static str> {
    BUILD.get().map(String::as_str)
}

/// The SHA-256 of what [from] reads, a piece at a time (never the whole
/// program in memory at once).
fn checksum(mut from: impl std::io::Read) -> std::io::Result<String> {
    let mut sha = Sha256::new();
    std::io::copy(&mut from, &mut sha)?;
    Ok(hex(&sha.finalize()))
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

/// An update that ended before this start, said as failed with [why].
#[cfg(target_os = "linux")]
pub fn said_failed(why: &str) {
    logln!("update: {why}");
    report("failed", None, why);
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

/// How long a download's server has to answer, and how long nothing may
/// come in the middle of one: with no limit, a connection gone quiet would
/// leave an update "downloading" for good, and no later one could start.
/// However long the whole takes is the link's business: a slow one still
/// gets its update.
pub const ANSWER_WITHIN: Duration = Duration::from_secs(30);
pub const STALLED_AFTER: Duration = Duration::from_secs(60);
/// And the whole of it at the very most (what frees a reader left behind
/// by a stall).
pub const DOWNLOAD_WITHIN: Duration = Duration::from_secs(6 * 60 * 60);

/// Everything [from] has, up to [most] bytes, giving up when nothing comes
/// for [stall]. [progress] hears how many bytes are in so far.
pub fn read_all(from: impl std::io::Read + Send + 'static, most: u64, stall: Duration, mut progress: impl FnMut(usize)) -> Result<Vec<u8>> {
    // Read on a thread of its own, so a read that never returns can be
    // walked away from (it ends with its connection).
    let (send, receive) = std::sync::mpsc::sync_channel::<std::io::Result<Vec<u8>>>(4);
    std::thread::Builder::new().name("download".into()).spawn(move || {
        let mut from = from.take(most);
        loop {
            let mut chunk = vec![0u8; 64 * 1024];
            let got = from.read(&mut chunk).map(|n| {
                chunk.truncate(n);
                chunk
            });
            let done = !matches!(&got, Ok(c) if !c.is_empty());
            if send.send(got).is_err() || done {
                break;
            }
        }
    })?;
    let mut all = Vec::new();
    loop {
        match receive.recv_timeout(stall) {
            Ok(Ok(chunk)) if chunk.is_empty() => return Ok(all),
            Ok(Ok(chunk)) => {
                all.extend_from_slice(&chunk);
                progress(all.len());
            }
            Ok(Err(e)) => return Err(e).context("the download broke off"),
            Err(_) => bail!("the download stopped coming ({} of it had, then nothing for {} s)", size(all.len()), stall.as_secs()),
        }
    }
}

fn size(bytes: usize) -> String {
    format!("{:.1} MB", bytes as f64 / (1024.0 * 1024.0))
}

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
    let response = download(url, ANSWER_WITHIN, DOWNLOAD_WITHIN).with_context(|| format!("couldn't download {url}"))?;
    let total = response.body().content_length();
    let mut last = Instant::now();
    let body = read_all(response.into_body().into_reader(), 200 << 20, STALLED_AFTER, |so_far| {
        if last.elapsed() > Duration::from_millis(700) {
            last = Instant::now();
            if let Some(total) = total.filter(|t| *t > 0) {
                report("downloading", Some((so_far as u64 * 100 / total).min(100) as u8), "");
            }
        }
    })?;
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
    // The Linux service may not change its own program (ProtectSystem): the
    // new build puts itself in place from a unit of its own (hostd.rs).
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        let staged = crate::hostd::stage_update(&body)?;
        wait_for_nobody(status);
        report("installing", None, "");
        return crate::hostd::update_detached(&staged);
    }
    // Beside this program, so putting it in place is one rename.
    let new = exe.with_extension("new");
    std::fs::write(&new, &body).with_context(|| format!("can't write {}", new.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(&new, std::fs::Permissions::from_mode(0o755))?;
    }
    wait_for_nobody(status);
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

/// Nobody's session is cut short for an update.
fn wait_for_nobody(status: &Mutex<Status>) {
    let mut said = false;
    while status.lock().unwrap().viewer.is_some() {
        if !said {
            logln!("update: waiting until nobody's connected");
            report("waiting", None, "until nobody is connected");
            said = true;
        }
        std::thread::sleep(Duration::from_secs(5));
    }
}

/// How often putting the new build in place is tried, and how long
/// between: something else may hold a file just written for a moment (a
/// virus scanner reading it).
const REPLACE_TRIES: u32 = 10;
pub(crate) const REPLACE_PAUSE: Duration = Duration::from_millis(300);

/// Puts the build at [new] in place of the program at [exe], the one
/// before kept at [old], and marks it as on trial. [aside] is Windows's
/// way, where a running program can't be written over but can be renamed:
/// it's moved to [old] and the new one put in its place, one rename right
/// after the other, so there's a program at [exe] for the next start (the
/// service starts its worker from there at every sign-in) but for an
/// instant. What can make the new file wait (a virus scanner reading what
/// was just written) is found out first, with the running program still
/// where it was: the new file is renamed beside itself, tried for a few
/// seconds. Should the second rename fail all the same, the one before is
/// moved back. Elsewhere the one before is copied to [old] and replaced in
/// one step.
pub(crate) fn put_in_place(exe: &std::path::Path, new: &std::path::Path, old: &std::path::Path, aside: bool, pause: Duration) -> Result<()> {
    if !aside {
        std::fs::copy(exe, old).with_context(|| format!("can't keep {}", old.display()))?;
        let _ = std::fs::write(trial_marker(exe), "0");
        return std::fs::rename(new, exe).with_context(|| {
            let _ = std::fs::remove_file(trial_marker(exe));
            format!("couldn't put the new build in place of {} (the one before was kept)", exe.display())
        });
    }
    // Free to be moved? Nothing of the program in use is touched until it is.
    let ready = exe.with_extension("ready");
    let _ = std::fs::remove_file(&ready);
    let mut moved = std::fs::rename(new, &ready);
    for _ in 1..REPLACE_TRIES {
        if moved.is_ok() {
            break;
        }
        std::thread::sleep(pause);
        moved = std::fs::rename(new, &ready);
    }
    if let Err(e) = moved {
        let _ = std::fs::remove_file(new);
        return Err(e).with_context(|| format!("couldn't put the new build in place of {}: something holds the downloaded file (the one before was kept)", exe.display()));
    }
    // The two renames, back to back.
    if let Err(e) = std::fs::rename(exe, old) {
        let _ = std::fs::remove_file(&ready);
        return Err(e).with_context(|| format!("can't move {} aside (the one before was kept)", exe.display()));
    }
    let failed = match std::fs::rename(&ready, exe) {
        Ok(()) => {
            let _ = std::fs::write(trial_marker(exe), "0");
            return Ok(());
        }
        Err(e) => e,
    };
    // Back at once; tried again only if that fails too.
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
    let _ = std::fs::remove_file(&ready);
    Err(failed).with_context(|| format!("couldn't put the new build in place of {} (the one before was kept)", exe.display()))
}

/// Present while a new build is on trial: how many times it has started.
/// The Linux service's program folder is read-only to it, so its marker is
/// in its data folder.
pub(crate) fn trial_marker(exe: &std::path::Path) -> std::path::PathBuf {
    #[cfg(target_os = "linux")]
    if exe.starts_with(crate::hostd::LIBEXEC) {
        return std::path::Path::new(crate::hostd::DATA).join("update.trial");
    }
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
        // The service can't rename its own program: the one before does it.
        #[cfg(target_os = "linux")]
        if crate::hostd::system_mode() {
            if let Err(e) = crate::hostd::go_back_detached(&old) {
                logln!("update: couldn't go back: {e:#}");
            }
            return;
        }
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

    #[test]
    fn the_build_checksum_read_a_piece_at_a_time_is_the_whole_files() {
        // The SHA-256 of "abc" (FIPS 180-2's own example).
        assert_eq!(checksum(&b"abc"[..]).unwrap(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        // Far past one read's worth, as a program is.
        let big: Vec<u8> = (0..3_000_000u32).map(|i| (i % 251) as u8).collect();
        assert_eq!(checksum(&big[..]).unwrap(), hex(&Sha256::digest(&big)));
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
        // The new one can't be moved (here it isn't there; on Windows,
        // something holds it): the program must still be where the next
        // start looks for it, not on trial.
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
    fn the_program_stays_put_while_the_new_build_is_held() {
        // Held for a while (a scanner reading it; here it turns up late):
        // all that time the program in use is where it was, never moved
        // aside to wait. Then the new one goes in.
        let (exe, new, old) = program("held");
        let (late, watched, aside) = (new.clone(), exe.clone(), old.clone());
        let writer = std::thread::spawn(move || {
            let mut always_there = true;
            for _ in 0..12 {
                std::thread::sleep(Duration::from_millis(10));
                always_there &= std::fs::read_to_string(&watched).is_ok_and(|s| s == "one") && !aside.exists();
            }
            std::fs::write(late, "two").unwrap();
            always_there
        });
        put_in_place(&exe, &new, &old, true, Duration::from_millis(100)).unwrap();
        assert!(writer.join().unwrap(), "the program was moved aside before the new build was free");
        assert_eq!(std::fs::read_to_string(&exe).unwrap(), "two");
        assert_eq!(std::fs::read_to_string(&old).unwrap(), "one");
        assert!(trial_marker(&exe).exists() && !exe.with_extension("ready").exists());
        std::fs::remove_dir_all(exe.parent().unwrap()).unwrap();
    }

    #[test]
    fn a_program_that_cant_be_moved_aside_is_left_alone() {
        // The first of the two renames fails (something sits where the one
        // before would be kept): nothing changed, nothing left behind.
        let (exe, new, old) = program("stuck");
        std::fs::write(&new, "two").unwrap();
        std::fs::create_dir_all(old.join("in-the-way")).unwrap();
        let e = put_in_place(&exe, &new, &old, true, Duration::ZERO).unwrap_err();
        assert!(format!("{e:#}").contains("the one before was kept"), "{e:#}");
        assert_eq!(std::fs::read_to_string(&exe).unwrap(), "one");
        assert!(!trial_marker(&exe).exists() && !exe.with_extension("ready").exists());
        std::fs::remove_dir_all(exe.parent().unwrap()).unwrap();
    }

    #[test]
    fn a_slow_download_is_let_finish_and_a_stalled_one_is_not() {
        use std::io::Write as _;
        // A trickle (a byte every 50 ms, twice as long in all as the stall
        // limit): all of it comes. Then one that stops halfway.
        for (stalls, limit) in [(false, 1000), (true, 300)] {
            let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
            let url = format!("http://{}/agent", listener.local_addr().unwrap());
            let server = std::thread::spawn(move || {
                let (mut socket, _) = listener.accept().unwrap();
                let _ = socket.write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 40\r\n\r\n");
                for i in 0..40 {
                    if stalls && i == 20 {
                        std::thread::sleep(Duration::from_millis(1500));
                        return;
                    }
                    let _ = socket.write_all(b"x");
                    std::thread::sleep(Duration::from_millis(50));
                }
            });
            let response = download(&url, Duration::from_secs(2), Duration::from_secs(30)).unwrap();
            let mut seen = 0;
            let got = read_all(response.into_body().into_reader(), 1 << 20, Duration::from_millis(limit), |n| seen = n);
            match (stalls, got) {
                (false, Ok(all)) => assert_eq!((all.len(), seen), (40, 40)),
                (true, Err(e)) => assert!(format!("{e:#}").contains("stopped coming"), "{e:#}"),
                (stalls, got) => panic!("stalls {stalls}: {got:?}"),
            }
            server.join().unwrap();
        }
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
