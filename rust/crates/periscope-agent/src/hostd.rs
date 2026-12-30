//! The Linux system service: the agent running as root, before anyone signs in,
//! at the sign-in screen, through lock screens and across people coming and
//! going. Design and threat model: design/linux-system-service.md.
//!
//! This module finds out what's on the screen to capture: the graphical
//! session that's active on the seat (from systemd-logind, never by guessing a
//! user name), which X display it uses, and the authority file that lets root
//! connect to that display. Each display manager keeps that file somewhere
//! different:
//!
//! * LightDM: `/var/run/lightdm/root/:N` (its greeter's X server, and the lock
//!   screen's, which is a new greeter);
//! * SDDM: a random file in `/var/run/sddm` named by the greeter's Xorg
//!   command line (`-auth`);
//! * GDM: `/run/user/<gdm uid>/gdm/Xauthority`;
//! * a person's own X11 session: `~/.Xauthority`, or `$XAUTHORITY` of any of
//!   its processes.

use std::path::{Path, PathBuf};
use std::process::Command;

use anyhow::{Context as _, Result};
use std::sync::atomic::{AtomicBool, Ordering};

static SYSTEM_MODE: AtomicBool = AtomicBool::new(false);

/// Set by the system service's own process: capture and input go through the
/// backends here, not the desktop's portal (which needs someone signed in to
/// answer).
pub fn set_system_mode() {
    SYSTEM_MODE.store(true, Ordering::SeqCst);
}

pub fn system_mode() -> bool {
    SYSTEM_MODE.load(Ordering::SeqCst)
}

/// A graphical session on a seat, as logind describes it.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Session {
    pub id: String,
    pub uid: u32,
    pub user: String,
    /// "x11", "wayland", "mir", "tty" or "unspecified".
    pub kind: String,
    /// "user", "greeter", "lock-screen" and others.
    pub class: String,
    /// The X display it says it's on (":0"), when it says.
    pub display: Option<String>,
    pub leader: u32,
    pub desktop: String,
    pub locked: bool,
}

impl Session {
    pub fn is_greeter(&self) -> bool {
        self.class == "greeter"
    }

    /// An X display that looks like one (":0", ":1.0"): logind's `Display`
    /// is sometimes "host:0" for forwarded sessions, or empty.
    pub fn x_display(&self) -> Option<String> {
        self.display.as_deref().and_then(valid_display).map(str::to_owned)
    }
}

/// [display] if it names a local X display (":N" or ":N.M").
pub fn valid_display(display: &str) -> Option<&str> {
    let rest = display.strip_prefix(':')?;
    let n = rest.split('.').next()?;
    (!n.is_empty() && n.chars().all(|c| c.is_ascii_digit())).then_some(display)
}

/// `Key=Value` lines (as `loginctl show-*` prints) into pairs.
fn properties(text: &str) -> Vec<(&str, &str)> {
    text.lines().filter_map(|l| l.split_once('=')).collect()
}

/// A session from `loginctl show-session` output.
pub fn parse_session(id: &str, text: &str) -> Option<Session> {
    let mut s = Session { id: id.to_owned(), ..Session::default() };
    for (k, v) in properties(text) {
        match k {
            "Type" => s.kind = v.to_owned(),
            "Class" => s.class = v.to_owned(),
            "Display" => s.display = (!v.is_empty()).then(|| v.to_owned()),
            "Name" => s.user = v.to_owned(),
            "User" => s.uid = v.parse().ok()?,
            "Leader" => s.leader = v.parse().unwrap_or(0),
            "Desktop" => s.desktop = v.to_owned(),
            "LockedHint" => s.locked = v == "yes",
            // Asked for by a name ("auto"): its real id.
            "Id" if !v.is_empty() => s.id = v.to_owned(),
            _ => {}
        }
    }
    (!s.kind.is_empty()).then_some(s)
}

fn loginctl(args: &[&str]) -> Option<String> {
    let out = Command::new("loginctl").args(args).output().ok()?;
    out.status.success().then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// A session by its id, or by logind's own names for the caller's ("auto":
/// the session it runs in, or else its person's graphical one).
pub fn session(id: &str) -> Option<Session> {
    let text = loginctl(&[
        "show-session", id, "-p", "Id", "-p", "Type", "-p", "Class", "-p", "Display", "-p", "Name", "-p", "User", "-p", "Leader",
        "-p", "Desktop", "-p", "LockedHint",
    ])?;
    parse_session(id, &text)
}

/// The session in front on seat0: the one logind says is active. At the
/// sign-in screen that's the greeter's, which is a session of class
/// "greeter".
pub fn active_session() -> Option<Session> {
    let seat = loginctl(&["show-seat", "seat0", "-p", "ActiveSession"])?;
    let id = properties(&seat).into_iter().find(|(k, _)| *k == "ActiveSession")?.1.to_owned();
    if id.is_empty() {
        return None;
    }
    let text = loginctl(&[
        "show-session", &id, "-p", "Type", "-p", "Class", "-p", "Display", "-p", "Name", "-p", "User", "-p", "Leader",
        "-p", "Desktop", "-p", "LockedHint",
    ])?;
    parse_session(&id, &text)
}

/// The `-auth` file named on an X server's command line (`Xorg ... -auth
/// /var/run/sddm/{uuid} ...`, NUL-separated as /proc gives it).
pub fn auth_from_cmdline(cmdline: &[u8]) -> Option<PathBuf> {
    let args: Vec<&[u8]> = cmdline.split(|b| *b == 0).collect();
    let at = args.iter().position(|a| *a == b"-auth")?;
    let file = args.get(at + 1)?;
    (!file.is_empty()).then(|| PathBuf::from(String::from_utf8_lossy(file).into_owned()))
}

/// The environment of a process, as /proc gives it, as pairs.
fn environ_of(pid: u32) -> Vec<(String, String)> {
    std::fs::read(format!("/proc/{pid}/environ"))
        .map(|b| {
            b.split(|c| *c == 0)
                .filter_map(|kv| {
                    let s = String::from_utf8_lossy(kv).into_owned();
                    s.split_once('=').map(|(k, v)| (k.to_owned(), v.to_owned()))
                })
                .collect()
        })
        .unwrap_or_default()
}

/// Where the authority file for [session]'s X display is, for the display
/// manager it belongs to; the first that exists. Root can read all of them.
pub fn find_xauthority(session: &Session, display: &str) -> Option<PathBuf> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    // LightDM: /var/run/lightdm/root/:N (also /run/lightdm).
    for base in ["/var/run/lightdm/root", "/run/lightdm/root"] {
        let name = display.split('.').next().unwrap_or(display);
        candidates.push(Path::new(base).join(name));
    }
    // The session's own environment, which says exactly (the leader is the
    // session's first process; so are the compositor's and panel's).
    if session.leader != 0 {
        for (k, v) in environ_of(session.leader) {
            if k == "XAUTHORITY" && !v.is_empty() {
                candidates.insert(0, PathBuf::from(v));
            }
        }
    }
    // SDDM (greeter): the Xorg server's own -auth argument.
    if let Ok(procs) = std::fs::read_dir("/proc") {
        for p in procs.flatten() {
            let name = p.file_name();
            let Some(pid) = name.to_str().and_then(|n| n.parse::<u32>().ok()) else { continue };
            let Ok(comm) = std::fs::read_to_string(format!("/proc/{pid}/comm")) else { continue };
            if matches!(comm.trim(), "Xorg" | "X" | "Xorg.bin") {
                if let Ok(cmd) = std::fs::read(format!("/proc/{pid}/cmdline")) {
                    // The server for this display only.
                    let has_display = cmd.split(|b| *b == 0).any(|a| a == display.as_bytes());
                    if has_display && let Some(file) = auth_from_cmdline(&cmd) {
                        candidates.push(file);
                    }
                }
            }
        }
    }
    // GDM's greeter, and a person's own.
    candidates.push(PathBuf::from(format!("/run/user/{}/gdm/Xauthority", session.uid)));
    candidates.push(PathBuf::from(format!("/var/run/user/{}/gdm/Xauthority", session.uid)));
    if session.uid != 0 || !session.user.is_empty() {
        for home in home_of(session) {
            candidates.push(home.join(".Xauthority"));
        }
    }
    candidates.into_iter().find(|p| p.is_file())
}

/// A session's home folder, from /etc/passwd.
fn home_of(session: &Session) -> Vec<PathBuf> {
    std::fs::read_to_string("/etc/passwd")
        .map(|t| {
            t.lines()
                .filter_map(|l| {
                    let f: Vec<&str> = l.split(':').collect();
                    (f.len() > 5 && f[2].parse::<u32>().ok() == Some(session.uid)).then(|| PathBuf::from(f[5]))
                })
                .collect()
        })
        .unwrap_or_default()
}

// ---- Installing and removing it ---------------------------------------------

pub const UNIT: &str = "periscope-agent-system.service";
const UNIT_PATH: &str = "/etc/systemd/system/periscope-agent-system.service";
pub const LIBEXEC: &str = "/usr/local/libexec/periscope-agent";
pub const DATA: &str = "/var/lib/periscope-agent";

/// Whether the system service is installed here.
pub fn installed() -> bool {
    Path::new(UNIT_PATH).exists()
}

fn is_root() -> bool {
    // SAFETY: plain query.
    unsafe { libc::geteuid() == 0 }
}

/// The unit: the agent as root, with what hardening still lets it capture, read
/// the display managers' authority files, make uinput devices and switch to the
/// signed-in person's identity for files (design/linux-system-service.md).
pub fn unit_text() -> String {
    format!(
        "[Unit]\n\
         Description=Periscope Agent (remote access to this computer, from before sign-in)\n\
         After=network-online.target systemd-logind.service systemd-user-sessions.service\n\
         Wants=network-online.target\n\
         \n\
         [Service]\n\
         ExecStart={LIBEXEC}/periscope-agent serve-system\n\
         EnvironmentFile=-{DATA}/environment\n\
         Restart=on-failure\n\
         RestartSec=3\n\
         # Hardening that leaves what it needs: DRM and uinput devices, the\n\
         # people's home folders (files are written as them), /tmp for X sockets.\n\
         NoNewPrivileges=yes\n\
         ProtectSystem=full\n\
         ProtectKernelModules=yes\n\
         ProtectKernelLogs=yes\n\
         ProtectControlGroups=yes\n\
         RestrictRealtime=yes\n\
         LockPersonality=yes\n\
         DevicePolicy=closed\n\
         DeviceAllow=char-drm rw\n\
         # NVIDIA's own driver has devices of its own beside those: 195 is its\n\
         # fixed number (there before its module is loaded), the rest by name.\n\
         DeviceAllow=char-195 rw\n\
         DeviceAllow=char-nvidia* rw\n\
         DeviceAllow=/dev/uinput rw\n\
         DeviceAllow=char-input rw\n\
         CapabilityBoundingSet=CAP_SYS_ADMIN CAP_SETUID CAP_SETGID CAP_DAC_OVERRIDE CAP_DAC_READ_SEARCH CAP_FOWNER CAP_CHOWN CAP_SYS_PTRACE\n\
         \n\
         [Install]\n\
         WantedBy=multi-user.target\n"
    )
}

fn systemctl(args: &[&str]) -> Result<()> {
    let status = Command::new("systemctl").args(args).status()?;
    anyhow::ensure!(status.success(), "systemctl {} failed", args.join(" "));
    Ok(())
}

/// Runs this program again as root with [args], through sudo (or pkexec),
/// and returns how it ended.
pub(crate) fn again_as_root(args: &[String]) -> Result<()> {
    let exe = std::env::current_exe()?;
    for tool in ["sudo", "pkexec"] {
        if Command::new(tool).arg("--version").stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null()).status().is_ok() {
            println!("This needs administrator rights; {tool} will ask.");
            let status = Command::new(tool).arg(&exe).args(args).status()?;
            anyhow::ensure!(status.success(), "it didn't finish (exit {})", status.code().unwrap_or(-1));
            return Ok(());
        }
    }
    anyhow::bail!("run it as root: sudo {} {}", exe.display(), args.join(" "))
}

/// Installs the service: this program into /usr/local/libexec (root's, so no
/// one else can change it), the data folder (root only), the unit, and starts
/// it. With [join], the server's install link, joined as the service. The
/// person's own user service, if there is one, is turned off: one agent at a
/// time.
pub fn install(join: Option<&str>, from: Option<&Path>) -> Result<()> {
    if !is_root() {
        let mut args = vec!["install-service".to_owned()];
        if let Some(link) = join {
            args.extend(["--join".to_owned(), link.to_owned()]);
        }
        // This person's agent goes with it, as the same computer (see
        // crate::carry), to a service not installed yet.
        let mine = crate::access::dir();
        let carried = (!installed() && crate::carry::has_identity(&mine)).then_some(mine);
        if let Some(dir) = &carried {
            args.extend(["--from".to_owned(), dir.display().to_string()]);
        }
        again_as_root(&args)?;
        if let Some(dir) = carried {
            crate::carry::forget(&dir);
        }
        crate::service::give_way();
        return Ok(());
    }
    // A person's agent, carried over to a service not installed before:
    // the one said (`--from`), or, run with sudo or pkexec already, the
    // agent of whoever ran it.
    let fresh = !installed();
    let from = from.map(Path::to_path_buf).or_else(crate::carry::invoker_dir).filter(|_| fresh);
    anyhow::ensure!(Path::new("/run/systemd/system").exists(), "this computer doesn't run systemd, which the service needs");
    std::fs::create_dir_all(LIBEXEC)?;
    let bin = Path::new(LIBEXEC).join("periscope-agent");
    // A build installed by hand isn't on trial, and nothing from an update
    // before it can be gone back to.
    forget_updates(&bin, Path::new(DATA));
    let me = std::env::current_exe()?;
    if me.canonicalize().ok() != bin.canonicalize().ok() {
        // Beside it first, then in place: a running copy can be replaced that way.
        let tmp = bin.with_extension("new");
        std::fs::copy(&me, &tmp)?;
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o755))?;
        std::fs::rename(&tmp, &bin)?;
    }
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::create_dir_all(DATA)?;
        std::fs::set_permissions(DATA, std::fs::Permissions::from_mode(0o700))?;
    }
    set_system_mode();
    let carried = match &from {
        Some(dir) if crate::carry::has_identity(dir) => {
            crate::carry::carry(dir, &crate::access::dir())?;
            println!("Kept this computer's identity, its place on its server and its paired devices.");
            true
        }
        _ => false,
    };
    // Carried over, it's the same computer to the server (same identity,
    // same owner), so a link is still joined: it may be another server's,
    // or mend a removed one.
    if let Some(link) = join {
        let identity = crate::access::identity()?;
        let e = crate::server::join(link, &identity, &crate::about::about())?;
        println!("This computer joined {} (as device {}).", e.url, e.device);
    }
    // The person who ran sudo: their own agent gives way.
    let user = std::env::var("SUDO_USER").ok().or_else(|| {
        let uid: u32 = std::env::var("PKEXEC_UID").ok()?.parse().ok()?;
        passwd_of(uid).map(|(name, _, _)| name)
    });
    if let Some(user) = user
        && user != "root"
    {
        // Most have none, and systemctl's "Failed to disable" reads as an error.
        let _ = Command::new("systemctl").args(["--user", "--machine", &format!("{user}@.host"), "disable", "--now", crate::service::UNIT]).output();
    }
    std::fs::write(UNIT_PATH, unit_text())?;
    systemctl(&["daemon-reload"])?;
    systemctl(&["enable", UNIT])?;
    systemctl(&["restart", UNIT])?;
    // Running now: the person's copy cleared, so two agents never share
    // one identity, and their user service's unit gone (stopped above).
    if carried && let Some(dir) = &from {
        crate::carry::forget(dir);
        if let Some(home) = dir.parent().and_then(Path::parent) {
            let _ = std::fs::remove_file(home.join(".config/systemd/user").join(crate::service::UNIT));
        }
    }
    println!(
        "Periscope Agent runs as a service now: it starts with the computer.\n\
         Its data: {DATA}\nIts log: journalctl -u {UNIT}\n\
         Settings (administrators only): http://127.0.0.1:8740/settings"
    );
    Ok(())
}

/// How long the service is given to finish what it's doing (answer the
/// page, leave its server) before its own removal stops it.
pub const UNINSTALL_AFTER: std::time::Duration = std::time::Duration::from_secs(12);

/// Takes the service off from inside it (its settings page, or its
/// server removing it): in a unit of its own, since stopping the service
/// ends every process in it, this one too, and the service may not change
/// /etc or /usr (ProtectSystem). Started [after] from now (a timer of its
/// own), so the service can
/// answer or leave its server first; whether it could be is known at once,
/// before anything is said or undone.
pub fn uninstall_detached_in(forget: bool, after: std::time::Duration) -> Result<()> {
    let exe = std::env::current_exe()?;
    let mut cmd = Command::new("systemd-run");
    cmd.args(["--no-block", "--collect", "--unit", "periscope-agent-uninstall"]);
    if !after.is_zero() {
        cmd.arg(format!("--on-active={}", after.as_secs()));
    }
    cmd.arg(&exe).arg("uninstall-service");
    if forget {
        cmd.arg("--forget");
    }
    let status = cmd.status().context("couldn't run systemd-run")?;
    anyhow::ensure!(status.success(), "systemd-run didn't start the uninstall");
    Ok(())
}

// ---- Updating it ---------------------------------------------------------
//
// The service may not change its own program or unit (ProtectSystem=full:
// /usr and /etc are read-only to it), so an update can't be put in place from
// inside it. The service downloads and checks the new build into its data
// folder, then starts that build in a unit of its own (as uninstall does):
// it puts itself in place, keeps the one before, writes its own unit (so a
// unit changed in a later build reaches computers already installed) and
// restarts the service. Should it fail, it says why in a file the waiting
// service reads. A build that then keeps failing to stay up is taken back
// the same way, by the one before it.

/// The service's program.
pub fn program() -> PathBuf {
    Path::new(LIBEXEC).join("periscope-agent")
}

fn staged() -> PathBuf {
    Path::new(DATA).join("update.new")
}

fn update_result() -> PathBuf {
    Path::new(DATA).join("update.result")
}

/// Keeps a downloaded, checked build in the data folder (root's only), for
/// [update_detached].
pub fn stage_update(body: &[u8]) -> Result<PathBuf> {
    use std::os::unix::fs::PermissionsExt as _;
    let staged = staged();
    std::fs::write(&staged, body).with_context(|| format!("can't write {}", staged.display()))?;
    std::fs::set_permissions(&staged, std::fs::Permissions::from_mode(0o700))?;
    Ok(staged)
}

/// How long the service waits for the new build to put itself in place
/// (which restarts the service, ending this one) before calling it failed.
const SWAP_WITHIN: std::time::Duration = std::time::Duration::from_secs(120);

/// Starts the build at [staged] as a unit of its own, which puts it in
/// place and restarts the service; returns only if that failed.
pub fn update_detached(staged: &Path) -> Result<()> {
    let result = update_result();
    let _ = std::fs::remove_file(&result);
    let _ = Command::new("systemctl").args(["reset-failed", "periscope-agent-update.service"]).stderr(std::process::Stdio::null()).status();
    let status = Command::new("systemd-run")
        .args(["--no-block", "--collect", "--unit", "periscope-agent-update"])
        .arg(staged)
        .arg("finish-update")
        .status()
        .context("couldn't run systemd-run")?;
    anyhow::ensure!(status.success(), "systemd-run didn't start the new build");
    logln!("update: the new build is putting itself in place");
    let began = std::time::Instant::now();
    while began.elapsed() < SWAP_WITHIN {
        std::thread::sleep(std::time::Duration::from_millis(500));
        if let Ok(why) = std::fs::read_to_string(&result) {
            let _ = std::fs::remove_file(&result);
            let _ = std::fs::remove_file(staged);
            anyhow::bail!("{}", update_words(why.trim()));
        }
    }
    let _ = std::fs::remove_file(staged);
    anyhow::bail!("the new build didn't put itself in place within {} s, so this one was kept (journalctl -u periscope-agent-update says why)", SWAP_WITHIN.as_secs())
}

/// Starts the build before ([old]) as a unit of its own, which puts itself
/// back in place of this one and restarts the service.
pub fn go_back_detached(old: &Path) -> Result<()> {
    let _ = Command::new("systemctl").args(["reset-failed", "periscope-agent-update.service"]).stderr(std::process::Stdio::null()).status();
    let status = Command::new("systemd-run")
        .args(["--no-block", "--collect", "--unit", "periscope-agent-update"])
        .arg(old)
        .args(["finish-update", "--back"])
        .status()
        .context("couldn't run systemd-run")?;
    anyhow::ensure!(status.success(), "systemd-run didn't start the build before");
    Ok(())
}

/// `finish-update`: run by [update_detached] from this new build, outside
/// the service, as root. Puts this build in place, writes its unit, and
/// restarts the service. With [back], run from the build before: puts that
/// one back. A failure is written where the waiting service reads it.
pub fn finish_update(back: bool) -> Result<()> {
    anyhow::ensure!(is_root(), "only the service starts this");
    let (bin, unit_path) = (program(), Path::new(UNIT_PATH));
    if back {
        // Run from the build before: its own unit goes back with it.
        let changed = swap_back(&bin, unit_path, &unit_text())?;
        return restart(changed);
    }
    let me = std::env::current_exe().context("can't find this program")?;
    let changed = match swap_in(&me, &bin, unit_path, &unit_text()) {
        Ok(changed) => changed,
        Err(e) => {
            let _ = std::fs::write(update_result(), format!("{e:#}"));
            return Err(e);
        }
    };
    let _ = std::fs::remove_file(staged());
    // In place, but the service wouldn't restart on it: said as that, not
    // as an update that failed (the new build runs from the next start).
    if let Err(e) = restart(changed) {
        let _ = std::fs::write(update_result(), format!("{IN_PLACE}{e:#}"));
        return Err(e);
    }
    // Started? A build (or its unit) that never gets as far as its own
    // start counts no trial, so it could never be taken back: it's taken
    // back here, and the one before says why when it's up again.
    if !started(&crate::update::trial_marker(&bin), STARTED_WITHIN) {
        logln!("update: the new build didn't start; putting the one before back");
        let changed = swap_back(&bin, unit_path, &unit_text())?;
        let _ = std::fs::write(update_result(), "the new build didn't start as the service, so the one before was put back (journalctl -u periscope-agent-system says why)");
        return restart(changed);
    }
    Ok(())
}

/// What a result begins with when the new build is in place but the
/// service couldn't be restarted on it.
pub const IN_PLACE: &str = "in place: ";

/// How long a new build has to start as the service (and count its first
/// trial) before it's taken back.
const STARTED_WITHIN: std::time::Duration = std::time::Duration::from_secs(30);

fn restart(unit_changed: bool) -> Result<()> {
    if unit_changed {
        systemctl(&["daemon-reload"])?;
    }
    systemctl(&["restart", UNIT])
}

/// Whether the build on trial (its marker at [marker]) has started at least
/// once within [within]: its first start writes 1 there over the 0 the swap
/// left (and a gone marker means it has finished its trial).
fn started(marker: &Path, within: std::time::Duration) -> bool {
    let began = std::time::Instant::now();
    loop {
        match std::fs::read_to_string(marker) {
            Err(_) => return true,
            Ok(n) if n.trim().parse::<u32>().unwrap_or(0) >= 1 => return true,
            Ok(_) => {}
        }
        if began.elapsed() >= within {
            return false;
        }
        std::thread::sleep(std::time::Duration::from_millis(250));
    }
}

/// What an update that ended while this build wasn't running left to say
/// (it was put back, or is in place without a restart), once.
pub fn take_update_result() -> Option<String> {
    let why = std::fs::read_to_string(update_result()).ok()?;
    let _ = std::fs::remove_file(update_result());
    Some(update_words(why.trim()))
}

/// An update's result, as the server's page says it.
pub fn update_words(result: &str) -> String {
    match result.strip_prefix(IN_PLACE) {
        Some(why) => format!(
            "The new build is in place, but the service couldn't be restarted on it ({why}). It runs from the next restart: sudo systemctl restart {UNIT}"
        ),
        None => result.to_owned(),
    }
}

/// The unit the build before ran with, kept beside it for going back.
fn unit_before(bin: &Path) -> PathBuf {
    bin.with_extension("old-unit")
}

/// Puts the build at [me] in place of the program at [bin] (the one
/// before kept as `.old`, the new one on trial), and writes [unit] at
/// [unit_path]. Whether the unit changed.
fn swap_in(me: &Path, bin: &Path, unit_path: &Path, unit: &str) -> Result<bool> {
    use std::os::unix::fs::PermissionsExt as _;
    let new = bin.with_extension("new");
    std::fs::copy(me, &new).with_context(|| format!("can't write {}", new.display()))?;
    std::fs::set_permissions(&new, std::fs::Permissions::from_mode(0o755))?;
    let old = bin.with_extension("old");
    let _ = std::fs::remove_file(&old);
    crate::update::put_in_place(bin, &new, &old, false, crate::update::REPLACE_PAUSE)?;
    let before = std::fs::read_to_string(unit_path).ok();
    // The unit the one before ran with, for going back to both.
    match &before {
        Some(text) => std::fs::write(unit_before(bin), text).with_context(|| format!("can't keep {}", unit_before(bin).display()))?,
        None => {
            let _ = std::fs::remove_file(unit_before(bin));
        }
    }
    let changed = before.as_deref() != Some(unit);
    if changed {
        std::fs::write(unit_path, unit).with_context(|| format!("can't write {}", unit_path.display()))?;
    }
    Ok(changed)
}

/// Puts the build before (`.old`) back in place of the program at [bin],
/// which is kept as `.bad`, and the unit it ran with back at [unit_path]
/// (kept beside it by the swap; [fallback], the build before's own, when
/// none was). Whether the unit changed.
fn swap_back(bin: &Path, unit_path: &Path, fallback: &str) -> Result<bool> {
    let (old, bad) = (bin.with_extension("old"), bin.with_extension("bad"));
    anyhow::ensure!(old.exists(), "there's no build before to go back to");
    let _ = std::fs::remove_file(&bad);
    std::fs::rename(bin, &bad).with_context(|| format!("can't move {} aside", bin.display()))?;
    std::fs::rename(&old, bin).with_context(|| format!("can't put {} back", old.display()))?;
    let _ = std::fs::remove_file(crate::update::trial_marker(bin));
    let unit = std::fs::read_to_string(unit_before(bin)).unwrap_or_else(|_| fallback.to_owned());
    let _ = std::fs::remove_file(unit_before(bin));
    let changed = std::fs::read_to_string(unit_path).ok().as_deref() != Some(unit.as_str());
    if changed {
        std::fs::write(unit_path, &unit).with_context(|| format!("can't write {}", unit_path.display()))?;
    }
    Ok(changed)
}

/// What updates leave beside [bin] and in [data] (the trial, the build and
/// unit before, a staged download, a result), cleared by an install.
fn forget_updates(bin: &Path, data: &Path) {
    for ext in ["old", "bad", "new", "old-unit"] {
        let _ = std::fs::remove_file(bin.with_extension(ext));
    }
    for name in ["update.trial", "update.new", "update.result"] {
        let _ = std::fs::remove_file(data.join(name));
    }
    let _ = std::fs::remove_file(bin.with_extension("trial"));
}

/// Takes the service off: stopped, disabled, its program removed; [forget]
/// also its data (this computer's identity with the server).
pub fn uninstall(forget: bool) -> Result<()> {
    if !is_root() {
        let mut args = vec!["uninstall-service".to_owned()];
        if forget {
            args.push("--forget".to_owned());
        }
        return again_as_root(&args);
    }
    let _ = systemctl(&["disable", "--now", UNIT]);
    crate::print::gone();
    let _ = std::fs::remove_file(UNIT_PATH);
    let _ = systemctl(&["daemon-reload"]);
    let _ = std::fs::remove_dir_all(LIBEXEC);
    if forget {
        let _ = std::fs::remove_dir_all(DATA);
    }
    println!("Periscope Agent's service is gone.");
    Ok(())
}

// ---- Acting as the person, and who may change the settings ------------------

/// A user from /etc/passwd: uid, gid and home, by uid.
pub fn passwd_of(uid: u32) -> Option<(String, u32, PathBuf)> {
    std::fs::read_to_string("/etc/passwd").ok()?.lines().find_map(|l| {
        let f: Vec<&str> = l.split(':').collect();
        (f.len() > 5 && f[2].parse::<u32>().ok() == Some(uid)).then(|| (f[0].to_owned(), f[3].parse().unwrap_or(uid), PathBuf::from(f[5])))
    })
}

/// The supplementary group ids of [user] (with [gid]), as getgrouplist says.
pub fn groups_of(user: &str, gid: u32) -> Vec<u32> {
    let Ok(name) = std::ffi::CString::new(user) else { return vec![gid] };
    let mut groups = vec![0 as libc::gid_t; 64];
    let mut n = groups.len() as libc::c_int;
    // SAFETY: the buffer's length is given and updated.
    let ok = unsafe { libc::getgrouplist(name.as_ptr(), gid, groups.as_mut_ptr(), &mut n) };
    if ok < 0 {
        // Too small: n says how many.
        groups = vec![0; n.max(1) as usize];
        // SAFETY: as above.
        unsafe { libc::getgrouplist(name.as_ptr(), gid, groups.as_mut_ptr(), &mut n) };
    }
    groups.truncate(n.max(0) as usize);
    groups
}

/// While held, this thread's file access is the person's (their user and
/// group ids and their groups), not root's: what it opens is what they could
/// open, and what it makes is theirs. Per thread, with raw system calls:
/// glibc's setuid and setgroups change every thread in the process. Ended when
/// dropped, which puts it back.
pub struct Person {
    previous: (u32, u32),
}

impl Person {
    /// Becomes whoever is at the console, or says why not.
    pub fn console() -> Result<Self, String> {
        let session = active_session().filter(|s| !s.is_greeter() && s.uid != 0).ok_or("Nobody is signed in on this computer, so there are no files to reach yet.")?;
        let (user, gid, _) = passwd_of(session.uid).ok_or("Couldn't find the person signed in.")?;
        Self::become_(session.uid, gid, &user)
    }

    fn become_(uid: u32, gid: u32, user: &str) -> Result<Self, String> {
        let groups = groups_of(user, gid);
        // SAFETY: raw per-thread calls; the group list outlives the call.
        unsafe {
            let previous_uid = libc::syscall(libc::SYS_setfsuid, uid) as u32;
            let previous_gid = libc::syscall(libc::SYS_setfsgid, gid) as u32;
            let setgroups = libc::syscall(libc::SYS_setgroups, groups.len(), groups.as_ptr());
            // setfsuid has no error return: ask for the current one to see.
            let now_uid = libc::syscall(libc::SYS_setfsuid, u32::MAX) as u32;
            let now_gid = libc::syscall(libc::SYS_setfsgid, u32::MAX) as u32;
            if setgroups != 0 || now_uid != uid || now_gid != gid {
                libc::syscall(libc::SYS_setfsuid, previous_uid);
                libc::syscall(libc::SYS_setfsgid, previous_gid);
                return Err("Couldn't act as the person signed in.".to_owned());
            }
            Ok(Self { previous: (previous_uid, previous_gid) })
        }
    }
}

impl Drop for Person {
    fn drop(&mut self) {
        // SAFETY: back to what it was, on this thread.
        unsafe {
            libc::syscall(libc::SYS_setfsuid, self.previous.0);
            libc::syscall(libc::SYS_setfsgid, self.previous.1);
            // Root's groups: none beyond its own.
            let root_groups = [0u32];
            libc::syscall(libc::SYS_setgroups, 1usize, root_groups.as_ptr());
        }
    }
}

/// The home folder of the person at the console (not a greeter's), cached for
/// a few seconds so file listings don't ask logind every time.
pub fn console_home() -> Option<PathBuf> {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};
    static CACHE: Mutex<Option<(Instant, Option<PathBuf>)>> = Mutex::new(None);
    let mut cache = CACHE.lock().unwrap();
    if let Some((at, home)) = cache.as_ref()
        && at.elapsed() < Duration::from_secs(5)
    {
        return home.clone();
    }
    let home = active_session().filter(|s| !s.is_greeter() && s.uid != 0).and_then(|s| passwd_of(s.uid)).map(|(_, _, home)| home);
    *cache = Some((Instant::now(), home.clone()));
    home
}

/// The user id of the person at the console (not a greeter's); None at the
/// sign-in screen.
pub fn console_uid() -> Option<u32> {
    active_session().filter(|s| !s.is_greeter() && s.uid != 0).map(|s| s.uid)
}

/// The settings commands that change who may connect (password, code, pair...):
/// with the service installed they act on the service's own settings.
pub fn is_admin_command() -> bool {
    matches!(
        std::env::args().nth(1).as_deref(),
        Some("password" | "code" | "devices" | "unpair" | "ask-every-time" | "join")
    )
}

/// Whether [uid] may change this computer's agent settings: root, or a member
/// of a group that administers the computer (sudo, wheel, admin).
pub fn is_admin_uid(uid: u32) -> bool {
    if uid == 0 {
        return true;
    }
    let Some((user, gid, _)) = passwd_of(uid) else { return false };
    let admin_groups: Vec<u32> = std::fs::read_to_string("/etc/group")
        .map(|t| {
            t.lines()
                .filter_map(|l| {
                    let f: Vec<&str> = l.split(':').collect();
                    (f.len() > 2 && matches!(f[0], "sudo" | "wheel" | "admin")).then(|| f[2].parse().ok()).flatten()
                })
                .collect()
        })
        .unwrap_or_default();
    groups_of(&user, gid).iter().any(|g| admin_groups.contains(g))
}

/// The user id that owns the TCP connection from [peer_port] to [server_port]
/// on this computer, from /proc/net/tcp (IPv4 loopback). None when not found.
pub fn connection_owner(peer_port: u16, server_port: u16) -> Option<u32> {
    let text = std::fs::read_to_string("/proc/net/tcp").ok()?;
    text.lines().skip(1).find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        let port = |a: &str| a.rsplit(':').next().and_then(|p| u16::from_str_radix(p, 16).ok());
        (f.len() > 7 && port(f[1]) == Some(peer_port) && port(f[2]) == Some(server_port)).then(|| f[7].parse().ok()).flatten()
    })
}

/// Whether the TCP connection from [peer_port] to [server_port] on this
/// computer was made by this very process (its socket, by the inode in
/// /proc/net/tcp, is one of this process's own): the agent connecting to
/// itself, as a port forward would, is never the administrator it runs as.
pub fn connection_is_ours(peer_port: u16, server_port: u16) -> bool {
    let Ok(text) = std::fs::read_to_string("/proc/net/tcp") else { return false };
    let inode = text.lines().skip(1).find_map(|l| {
        let f: Vec<&str> = l.split_whitespace().collect();
        let port = |a: &str| a.rsplit(':').next().and_then(|p| u16::from_str_radix(p, 16).ok());
        (f.len() > 9 && port(f[1]) == Some(peer_port) && port(f[2]) == Some(server_port)).then(|| f[9].to_owned())
    });
    let Some(inode) = inode.filter(|i| i != "0") else { return false };
    let wanted = format!("socket:[{inode}]");
    std::fs::read_dir("/proc/self/fd")
        .map(|fds| fds.flatten().any(|fd| std::fs::read_link(fd.path()).is_ok_and(|l| l.as_os_str() == wanted.as_str())))
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_connection_this_process_made_is_told_from_anothers() {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let server = l.local_addr().unwrap().port();
        // Ours.
        let mine = std::net::TcpStream::connect(("127.0.0.1", server)).unwrap();
        let (_mine_there, _) = l.accept().unwrap();
        let from = mine.local_addr().unwrap().port();
        assert!(connection_is_ours(from, server));
        // Another program's (a shell's), to the same port.
        let mut other = std::process::Command::new("bash")
            .args(["-c", &format!("exec 3<>/dev/tcp/127.0.0.1/{server}; sleep 5")])
            .spawn()
            .unwrap();
        let (theirs, peer) = l.accept().unwrap();
        assert!(!connection_is_ours(peer.port(), server));
        // Nothing there: not ours either.
        assert!(!connection_is_ours(1, server));
        let _ = other.kill();
        let _ = other.wait();
        drop(theirs);
    }

    #[test]
    fn an_update_puts_itself_in_place_with_its_unit_and_can_go_back() {
        // The service's program folder and unit, in a folder of their own.
        let dir = std::env::temp_dir().join(format!("periscope-swap-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let (bin, unit, staged) = (dir.join("periscope-agent"), dir.join("agent.service"), dir.join("update.new"));
        std::fs::write(&bin, "one").unwrap();
        std::fs::write(&unit, "[Service]\nProtectSystem=full\n").unwrap();
        std::fs::write(&staged, "two").unwrap();
        // The new build in place, the one before kept, on trial, its unit
        // written (an older install's unit is brought up to date).
        assert!(swap_in(&staged, &bin, &unit, "new unit").unwrap());
        assert_eq!(std::fs::read_to_string(&bin).unwrap(), "two");
        assert_eq!(std::fs::read_to_string(bin.with_extension("old")).unwrap(), "one");
        assert_eq!(std::fs::read_to_string(&unit).unwrap(), "new unit");
        assert!(crate::update::trial_marker(&bin).exists());
        use std::os::unix::fs::PermissionsExt as _;
        assert_eq!(std::fs::metadata(&bin).unwrap().permissions().mode() & 0o777, 0o755);
        // The same unit again: no reload needed.
        std::fs::write(&staged, "three").unwrap();
        std::fs::write(bin.with_extension("old"), "one").unwrap();
        assert!(!swap_in(&staged, &bin, &unit, "new unit").unwrap());
        // It kept failing: the one before goes back, the bad one aside.
        std::fs::write(bin.with_extension("old"), "two").unwrap();
        assert!(!swap_back(&bin, &unit, "two's own unit").unwrap());
        assert_eq!(std::fs::read_to_string(&bin).unwrap(), "two");
        assert_eq!(std::fs::read_to_string(bin.with_extension("bad")).unwrap(), "three");
        assert!(!crate::update::trial_marker(&bin).exists());
        // Nothing to go back to: said, and nothing moved.
        assert!(swap_back(&bin, &unit, "x").is_err());
        assert_eq!(std::fs::read_to_string(&bin).unwrap(), "two");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn going_back_puts_the_unit_back_too() {
        let dir = std::env::temp_dir().join(format!("periscope-swap-back-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let (bin, unit, staged) = (dir.join("periscope-agent"), dir.join("agent.service"), dir.join("update.new"));
        std::fs::write(&bin, "one").unwrap();
        std::fs::write(&unit, "one's unit").unwrap();
        std::fs::write(&staged, "two").unwrap();
        // A newer build with a unit the build before wouldn't run with.
        assert!(swap_in(&staged, &bin, &unit, "two's unit").unwrap());
        assert_eq!(std::fs::read_to_string(&unit).unwrap(), "two's unit");
        // Taken back: the build before and the unit it ran with, with a
        // reload said to be needed.
        assert!(swap_back(&bin, &unit, "fallback").unwrap());
        assert_eq!(std::fs::read_to_string(&bin).unwrap(), "one");
        assert_eq!(std::fs::read_to_string(&unit).unwrap(), "one's unit");
        assert!(!bin.with_extension("old-unit").exists());
        // With no unit kept (an update from before it was): the running
        // build's own.
        std::fs::write(bin.with_extension("old"), "zero").unwrap();
        assert!(swap_back(&bin, &unit, "zero's own unit").unwrap());
        assert_eq!(std::fs::read_to_string(&unit).unwrap(), "zero's own unit");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_build_that_never_starts_is_noticed() {
        let dir = std::env::temp_dir().join(format!("periscope-started-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let marker = dir.join("update.trial");
        // The swap's 0, never moved on: not started.
        std::fs::write(&marker, "0").unwrap();
        assert!(!started(&marker, std::time::Duration::from_millis(300)));
        // Its first start writes 1.
        std::fs::write(&marker, "1").unwrap();
        assert!(started(&marker, std::time::Duration::ZERO));
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn an_update_in_place_without_a_restart_says_so() {
        let said = update_words(&format!("{IN_PLACE}systemctl restart periscope-agent-system.service failed"));
        assert!(said.starts_with("The new build is in place, but the service couldn't be restarted"), "{said}");
        assert_eq!(update_words("can't write x"), "can't write x");
    }

    #[test]
    fn an_install_forgets_what_updates_left() {
        let dir = std::env::temp_dir().join(format!("periscope-forget-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let bin = dir.join("periscope-agent");
        for f in [bin.with_extension("old"), bin.with_extension("old-unit"), dir.join("update.trial"), dir.join("update.result"), bin.clone()] {
            std::fs::write(f, "x").unwrap();
        }
        forget_updates(&bin, &dir);
        let left: Vec<_> = std::fs::read_dir(&dir).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap()).collect();
        assert_eq!(left, vec!["periscope-agent".to_owned()]);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn the_service_keeps_its_trial_marker_where_it_may_write() {
        // ProtectSystem=full: its program folder is read-only to it.
        assert_eq!(crate::update::trial_marker(&program()), Path::new(DATA).join("update.trial"));
        assert_eq!(crate::update::trial_marker(Path::new("/home/a/.local/bin/periscope-agent")), Path::new("/home/a/.local/bin/periscope-agent.trial"));
    }

    #[test]
    fn a_session_is_read_from_loginctl() {
        let text = "Type=x11\nClass=greeter\nDisplay=:0\nName=lightdm\nUser=117\nLeader=915\nDesktop=\nLockedHint=no\n";
        let s = parse_session("c1", text).unwrap();
        assert!(s.is_greeter());
        assert_eq!(s.x_display().as_deref(), Some(":0"));
        assert_eq!(s.uid, 117);
        assert!(!s.locked);
        // Asked for as "auto" (the agent's own person's): its real id.
        let s = parse_session("auto", "Id=4\nType=tty\nClass=user\nName=jay\nUser=1000\nLockedHint=yes\n").unwrap();
        assert_eq!((s.id.as_str(), s.kind.as_str(), s.locked), ("4", "tty", true));
    }

    #[test]
    fn a_connections_owner_is_read_from_proc_net_tcp() {
        // 0100007F:E1A4 -> 0100007F:1F44 (8004 -> 8004? ports in hex), uid 1000.
        let line = "   3: 0100007F:E1A4 0100007F:1F44 01 00000000:00000000 00:00000000 00000000  1000        0 12345 1 0000000000000000 100 0 0 10 0";
        let f: Vec<&str> = line.split_whitespace().collect();
        let port = |a: &str| a.rsplit(':').next().and_then(|p| u16::from_str_radix(p, 16).ok());
        assert_eq!(port(f[1]), Some(0xE1A4));
        assert_eq!(port(f[2]), Some(8004));
        assert_eq!(f[7], "1000");
    }

    #[test]
    fn only_local_displays_are_taken() {
        assert_eq!(valid_display(":0"), Some(":0"));
        assert_eq!(valid_display(":1.0"), Some(":1.0"));
        assert_eq!(valid_display("localhost:10.0"), None);
        assert_eq!(valid_display(":"), None);
        assert_eq!(valid_display(""), None);
    }

    #[test]
    fn sddms_auth_file_is_on_the_xorg_command_line() {
        let cmd = b"/usr/bin/Xorg\0-nolisten\0tcp\0-auth\0/var/run/sddm/{4f2a}\0-background\0none\0:0\0vt1\0";
        assert_eq!(auth_from_cmdline(cmd), Some(PathBuf::from("/var/run/sddm/{4f2a}")));
        assert_eq!(auth_from_cmdline(b"/usr/bin/Xorg\0:0\0"), None);
    }
}
