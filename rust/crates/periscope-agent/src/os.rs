//! What differs between systems in small ways: where things are kept, the
//! home and Downloads folders, files only this user reads, opening a page
//! in the browser, the name of whoever is at the computer, and a password
//! typed at the terminal.
//!
//! PERISCOPE_AGENT_DIR, when set, is where the agent keeps its settings,
//! on any system (a test's own folder, or the Windows service's).

use std::path::PathBuf;

use anyhow::Result;

/// Where the agent keeps its settings: paired devices, its identity, its
/// server.
pub fn config_dir() -> PathBuf {
    if let Some(dir) = std::env::var_os("PERISCOPE_AGENT_DIR") {
        return PathBuf::from(dir);
    }
    #[cfg(windows)]
    {
        crate::win::paths::config_dir()
    }
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() || (crate::hostd::installed() && crate::hostd::is_admin_command()) {
        return PathBuf::from(crate::hostd::DATA).join("config");
    }
    #[cfg(not(windows))]
    {
        let base = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home().join(".config"));
        base.join("periscope-agent")
    }
}

/// Where it keeps what can go at any time (files sent to paste).
pub fn cache_dir() -> PathBuf {
    #[cfg(windows)]
    {
        crate::win::paths::cache_dir()
    }
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        // Files sent to be pasted belong to the person at the computer.
        return crate::hostd::console_home().unwrap_or_else(|| PathBuf::from(crate::hostd::DATA)).join(".cache/periscope-agent");
    }
    #[cfg(not(windows))]
    {
        std::env::var_os("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home().join(".cache"))
            .join("periscope-agent")
    }
}

/// The home folder of whoever is at the computer.
pub fn home() -> PathBuf {
    #[cfg(windows)]
    {
        crate::win::paths::home()
    }
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        return crate::hostd::console_home().unwrap_or_else(|| PathBuf::from("/"));
    }
    #[cfg(not(windows))]
    {
        std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"))
    }
}

/// The Downloads folder, as the system names it; the home folder when
/// there's none.
pub fn downloads() -> PathBuf {
    #[cfg(windows)]
    {
        crate::win::paths::downloads()
    }
    #[cfg(not(windows))]
    {
        // XDG_DOWNLOAD_DIR in user-dirs.dirs.
        let home = home();
        let config = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".config"));
        let named = std::fs::read_to_string(config.join("user-dirs.dirs")).ok().and_then(|s| {
            s.lines().find_map(|l| {
                let v = l.trim().strip_prefix("XDG_DOWNLOAD_DIR=")?.trim_matches('"');
                Some(match v.strip_prefix("$HOME") {
                    Some(rest) => home.join(rest.trim_start_matches('/')),
                    None => PathBuf::from(v),
                })
            })
        });
        match named {
            Some(p) if p.is_dir() => p,
            _ => {
                let plain = home.join("Downloads");
                if plain.is_dir() { plain } else { home }
            }
        }
    }
}

/// Writes [bytes] to [path] so only this user (or, for the Windows
/// service, the administrators) can read it, in one step: a reader never
/// sees half of it.
pub fn write_private(path: &std::path::Path, bytes: &[u8]) -> Result<()> {
    use std::io::Write as _;
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("new");
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt as _;
        options.mode(0o600);
    }
    // On Windows the folder's own permissions are what keep it private
    // (see win::paths): the user's profile, or the service's folder that
    // only administrators reach.
    let mut f = options.open(&tmp)?;
    f.write_all(bytes)?;
    f.sync_all()?;
    drop(f);
    std::fs::rename(tmp, path)?;
    Ok(())
}

/// Opens [url] in the browser of whoever is at the computer.
pub fn open_url(url: &str) {
    #[cfg(windows)]
    crate::win::session::open_url(url);
    #[cfg(not(windows))]
    {
        let _ = std::process::Command::new("xdg-open")
            .arg(url)
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .spawn();
    }
}

/// Who's at the computer, as the viewer sees them: the account's full name
/// ("Jodie Rivera"), or its username.
pub fn local_name() -> String {
    #[cfg(windows)]
    {
        // The service runs as SYSTEM: whoever is signed in is the one here.
        let name = if crate::win::paths::service_mode() { Some(crate::win::session::console_user_name()) } else { crate::win::session::user_name() };
        name.filter(|n| !n.is_empty()).unwrap_or_else(|| "Someone".to_owned())
    }
    #[cfg(not(windows))]
    {
        // SAFETY: getpwuid's answer is read before anything else could change it.
        let full = unsafe {
            let pw = libc::getpwuid(libc::getuid());
            (!pw.is_null() && !(*pw).pw_gecos.is_null())
                .then(|| std::ffi::CStr::from_ptr((*pw).pw_gecos).to_string_lossy().into_owned())
        };
        full.and_then(|g| g.split(',').next().map(str::trim).filter(|n| !n.is_empty()).map(str::to_owned))
            .or_else(|| std::env::var("USER").ok())
            .unwrap_or_else(|| "Someone".to_owned())
    }
}

/// A line typed at the terminal without showing it.
pub fn read_secret(prompt: &str) -> Result<String> {
    use std::io::Write as _;
    print!("{prompt}");
    std::io::stdout().flush()?;
    let quiet = Quiet::new();
    let mut line = String::new();
    let read = std::io::stdin().read_line(&mut line);
    if quiet.is_some() {
        println!();
    }
    drop(quiet);
    read?;
    Ok(line.trim_end_matches(['\r', '\n']).to_owned())
}

/// The terminal's echo off, until dropped; None when it isn't a terminal.
#[cfg(unix)]
struct Quiet(libc::termios);

#[cfg(unix)]
impl Quiet {
    fn new() -> Option<Self> {
        let fd = libc::STDIN_FILENO;
        // SAFETY: termios is plain data, filled in by tcgetattr.
        let mut term: libc::termios = unsafe { std::mem::zeroed() };
        if unsafe { libc::tcgetattr(fd, &mut term) } != 0 {
            return None;
        }
        let mut quiet = term;
        quiet.c_lflag &= !libc::ECHO;
        unsafe { libc::tcsetattr(fd, libc::TCSANOW, &quiet) };
        Some(Self(term))
    }
}

#[cfg(unix)]
impl Drop for Quiet {
    fn drop(&mut self) {
        unsafe { libc::tcsetattr(libc::STDIN_FILENO, libc::TCSANOW, &self.0) };
    }
}

#[cfg(windows)]
struct Quiet(windows::Win32::System::Console::CONSOLE_MODE);

#[cfg(windows)]
impl Quiet {
    fn new() -> Option<Self> {
        use windows::Win32::System::Console::*;
        // SAFETY: plain console calls on this process's own input handle.
        unsafe {
            let input = GetStdHandle(STD_INPUT_HANDLE).ok()?;
            let mut mode = CONSOLE_MODE::default();
            GetConsoleMode(input, &mut mode).ok()?;
            SetConsoleMode(input, mode & !ENABLE_ECHO_INPUT).ok()?;
            Some(Self(mode))
        }
    }
}

#[cfg(windows)]
impl Drop for Quiet {
    fn drop(&mut self) {
        use windows::Win32::System::Console::*;
        // SAFETY: as above.
        unsafe {
            if let Ok(input) = GetStdHandle(STD_INPUT_HANDLE) {
                let _ = SetConsoleMode(input, self.0);
            }
        }
    }
}

/// While held, file work acts as the person at the computer rather than as
/// the agent (the Windows service runs as SYSTEM, which must never be what
/// reads or writes a viewer's files). Elsewhere the agent already is them.
pub struct Person(#[allow(dead_code)] Option<Box<dyn std::any::Any>>);

/// Takes the person's identity for the calling thread; Err says why not
/// (nobody is signed in), in words for the viewer.
pub fn act_as_person() -> Result<Person, String> {
    #[cfg(target_os = "linux")]
    if crate::hostd::system_mode() {
        return Ok(Person(Some(Box::new(crate::hostd::Person::console()?))));
    }
    #[cfg(windows)]
    if crate::win::paths::service_mode() {
        let token = crate::win::session::console_person()
            .ok_or("Nobody is signed in on this computer, so there are no files to reach yet.")?;
        // Their folders found now, while this is still the service: they
        // can't be asked for once acting as them.
        let _ = (home(), downloads(), cache_dir());
        let guard = crate::win::session::Impersonating::person(&token).ok_or("Couldn't act as the person signed in.")?;
        return Ok(Person(Some(Box::new((guard, token)))));
    }
    Ok(Person(None))
}
