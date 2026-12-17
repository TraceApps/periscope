//! Remote Printing: a printer named "Periscope" on this computer whose
//! printouts go, as PDFs, to whoever's in control of it with Periscope, to
//! print (or open, or keep) on their own device.
//!
//! The printer is part of the computer, there whenever Allow Remote
//! Printing is on, not only while someone's connected: a program sees it at
//! once, a first printout in a session works, and the person's list of
//! printers (and their default) doesn't change each time someone comes and
//! goes. A printout with nobody to take it waits [KEEP] for one (a viewer
//! coming back after a dropped connection), then goes, and the person at
//! the computer is told.
//!
//! * Windows: the built-in Microsoft Print To PDF driver on a Standard
//!   TCP/IP port (raw, no SNMP) to the agent on 127.0.0.1 (see
//!   windows::PORT), so nothing is installed but the printer itself. The
//!   spooler sends each job there, from a program in anyone's session; the
//!   agent takes it only from the spooler (the connection's owner is
//!   System32\spoolsv.exe) and asks it for the job's document name. Only
//!   the service install (SYSTEM) can add a printer, for everyone.
//! * Linux: a CUPS queue whose backend is this program, copied into CUPS'
//!   backend folder (root's, run as root: see [backend]). CUPS turns what
//!   a program prints into a PDF (cups-filters), and the backend hands it
//!   to the agent of the person who printed, over a socket in their own
//!   runtime folder, or to the system service's. The service install sets
//!   the queue up by itself; a person's own agent needs it set up once, as
//!   root: `sudo periscope-agent printer install`.
//!
//! What goes to the viewer, on the files channel (see crate::files): a
//! printout ({"op":"printed","id","name","pages","size","key"}, the PDF in
//! binary messages, then {"id","done":true}), to one that asked
//! ({"op":"printing","on":true}), which says it came when it asked with
//! "acks". It goes to whoever's in control and may use files there, as
//! files do, and only when it's theirs to see: a printout from the account
//! whose session is the one being viewed ([viewed_user]), never another
//! person's on the same computer.
//!
//! What it doesn't guard against: on Linux, CUPS doesn't vouch for the
//! name a job says it's from (anyone on the computer can print as anyone,
//! `lp -U`), and on Windows anyone may print to the printer. So a printout
//! can be one someone else there made up. Viewers treat each as untrusted
//! (a PDF only, a name they clean themselves, opened by the system's own
//! PDF app or browser, never parsed by Periscope; see docs/security.md).

use std::collections::VecDeque;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::time::{Duration, Instant};

/// The printer's name, on every system.
pub const PRINTER: &str = "Periscope";

/// The most a printout may be.
pub const MOST: usize = 100 << 20;

/// How long a printout waits for someone to take it.
pub const KEEP: Duration = Duration::from_secs(30);

/// The most printouts waiting at once (more are refused).
const WAITING_MOST: usize = 16;

/// The most printouts may take here at once, waiting and on their way to a
/// viewer together (more are refused until some have gone).
const BUDGET: usize = 256 << 20;

/// What printouts take here now (see [BUDGET]).
static HELD: AtomicUsize = AtomicUsize::new(0);

/// A printout's share of [BUDGET], given back when it goes.
#[derive(Debug)]
struct Held(usize);

impl Held {
    fn take(bytes: usize) -> Option<Self> {
        HELD.fetch_update(Ordering::SeqCst, Ordering::SeqCst, |h| (h + bytes <= BUDGET).then_some(h + bytes)).ok()?;
        Some(Self(bytes))
    }
}

impl Drop for Held {
    fn drop(&mut self) {
        HELD.fetch_sub(self.0, Ordering::SeqCst);
    }
}

/// Why a viewer can't have it, as About says (each viewer says it in its
/// own words).
pub mod why {
    /// Allow Remote Printing is off at the computer.
    pub const OFF: &str = "off";
    /// This viewer may not use files there (view only, a guest).
    pub const RIGHTS: &str = "rights";
    /// The printer isn't set up (Linux: `sudo periscope-agent printer
    /// install`; it couldn't be added, elsewhere).
    pub const SETUP: &str = "setup";
    /// Linux without CUPS.
    pub const CUPS: &str = "cups";
    /// Windows, a person's own install: only the service can add the printer.
    pub const SERVICE: &str = "service";
    /// No printer on this system yet (macOS).
    #[cfg_attr(any(target_os = "linux", windows), allow(dead_code))]
    pub const OTHER: &str = "other";
}

/// A printout, ready to go.
#[derive(Debug)]
pub struct Job {
    /// Its file's name ("Report.pdf", see [file_name]).
    pub name: String,
    pub pages: Option<u32>,
    pub pdf: Vec<u8>,
    /// When it came, or came back (a send cut short).
    pub at: Instant,
    /// The account that printed it, as the spooler or CUPS says.
    pub owner: String,
    /// The same each time it's sent, so a viewer that has it already
    /// doesn't show it twice (see crate::files).
    pub key: String,
    _held: Held,
}

impl Job {
    /// A printout of [pdf], if there's room for it (see [BUDGET]).
    pub(crate) fn new(name: String, owner: String, pdf: Vec<u8>) -> Option<Self> {
        let held = Held::take(pdf.len())?;
        let mut raw = [0u8; 12];
        getrandom::getrandom(&mut raw).expect("the system has no randomness");
        let key = raw.iter().map(|b| format!("{b:02x}")).collect();
        Some(Self { name, pages: pages(&pdf), pdf, at: Instant::now(), owner, key, _held: held })
    }
}

/// Printouts waiting for someone to take them, in order.
static WAITING: Mutex<VecDeque<Job>> = Mutex::new(VecDeque::new());

/// What's to be said at the computer (see [told]).
static TOLD: Mutex<Vec<Told>> = Mutex::new(Vec::new());

/// What happened to a printout, for the person at the computer.
#[derive(Debug, Clone, PartialEq)]
pub enum Told {
    /// It went to [by] (their name alone).
    Sent { name: String, by: String },
    /// Nobody took it in time, or nobody may.
    Nobody { name: String },
    /// Allow Remote Printing is off.
    Off { name: String },
    /// The session being viewed isn't the account's that printed it (said
    /// to that account, not here; see [arrived]).
    NotYours { name: String },
}

impl Told {
    /// Its notification: title, body.
    pub fn words(&self) -> (String, String) {
        match self {
            Told::Sent { name, by } => ("Remote Printing".into(), format!("{name} went to {by}'s device.")),
            Told::Nobody { name } => ("Nobody to Print For".into(), format!("{name} wasn't printed: nobody connected with Periscope can take it.")),
            Told::Off { name } => ("Remote Printing Is Off".into(), format!("{name} wasn't printed: Allow Remote Printing is off in Periscope's settings.")),
            Told::NotYours { name } => ("Nobody to Print For".into(), format!("{name} wasn't printed: nobody connected with Periscope is viewing your session.")),
        }
    }
}

fn tell(t: Told) {
    let mut told = TOLD.lock().unwrap();
    if told.len() < 32 {
        told.push(t);
    }
}

/// What's to be said at the computer since last asked.
pub fn told() -> Vec<Told> {
    std::mem::take(&mut *TOLD.lock().unwrap())
}

/// Whether Allow Remote Printing is on (it is unless turned off).
pub fn allowed() -> bool {
    !crate::access::Access::load().print_off
}

/// A job's title as the file name a viewer saves it under: the name alone
/// (no folders), nothing a file system refuses, at most 120 characters,
/// ending ".pdf" in place of the document's own kind ("Report.docx" is
/// "Report.pdf"); "Printout.pdf" when there's nothing left.
pub fn file_name(title: &str) -> String {
    let last = title.rsplit(['/', '\\']).next().unwrap_or("");
    let mut name: String = last
        .chars()
        .filter(|&c| !periscope_stream::files::hides_text(c))
        .map(|c| if c.is_control() || "<>:\"|?*".contains(c) { ' ' } else { c })
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");
    // The document's own kind: a short run of letters and digits after the
    // last dot.
    if let Some(dot) = name.rfind('.') {
        let ext = &name[dot + 1..];
        if (1..=5).contains(&ext.len()) && ext.chars().all(|c| c.is_ascii_alphanumeric()) && dot > 0 {
            name.truncate(dot);
        }
    }
    let name = name.trim_matches(|c: char| c == '.' || c == ' ');
    let name: String = name.chars().take(120).collect();
    let name = name.trim_end_matches(['.', ' ']);
    if name.is_empty() {
        "Printout.pdf".into()
    } else if periscope_stream::files::windows_device(name) {
        // "CON.pdf" is a device on Windows, not a file.
        format!("_{name}.pdf")
    } else {
        format!("{name}.pdf")
    }
}

/// Where a PDF's header is, in its first kilobyte (as readers allow); None
/// when it isn't a PDF.
fn pdf_start(data: &[u8]) -> Option<usize> {
    data[..data.len().min(1024)].windows(5).position(|w| w == b"%PDF-")
}

/// How many pages a PDF has, where it says so plainly: its page objects
/// counted, or its page tree's largest count. None when they're packed
/// out of sight (compressed object streams).
pub fn pages(pdf: &[u8]) -> Option<u32> {
    let name_char = |c: u8| c.is_ascii_alphanumeric() || c == b'_' || c == b'-' || c == b'.';
    let mut count = 0u32;
    let mut most_count = 0u32;
    let mut i = 0;
    while let Some(at) = find(&pdf[i..], b"/Type") {
        let mut j = i + at + 5;
        while j < pdf.len() && pdf[j].is_ascii_whitespace() {
            j += 1;
        }
        if pdf[j..].starts_with(b"/Pages") && !pdf.get(j + 6).copied().is_some_and(name_char) {
            // The page tree's count, within its dictionary.
            let end = (j + 400).min(pdf.len());
            let near = &pdf[(i + at).saturating_sub(400)..end];
            if let Some(c) = find(near, b"/Count") {
                let digits: String = near[c + 6..].iter().skip_while(|b| b.is_ascii_whitespace()).take_while(|b| b.is_ascii_digit()).map(|&b| b as char).collect();
                most_count = most_count.max(digits.parse().unwrap_or(0));
            }
        } else if pdf[j..].starts_with(b"/Page") && !pdf.get(j + 5).copied().is_some_and(name_char) {
            count += 1;
        }
        i = j;
    }
    let pages = if count > 0 { count } else { most_count };
    (pages > 0).then_some(pages)
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

/// Whether [owner] (the account a printout is from) is the one whose
/// session is being viewed ([viewed]).
pub fn owners_match(owner: &str, viewed: Option<&str>) -> bool {
    let Some(viewed) = viewed.filter(|v| !v.is_empty()) else { return false };
    // Windows' account names aren't case-sensitive; Linux's are.
    if cfg!(windows) { owner.eq_ignore_ascii_case(viewed) } else { owner == viewed }
}

/// A printout came (from the spooler, or CUPS' backend) from [owner]: kept
/// for someone to take, or refused with why. Only the account whose
/// session is being viewed has its printouts taken ([viewed_user]); one
/// from anyone else is refused, and they're told (crate::print::platform).
pub fn arrived(title: &str, owner: &str, mut pdf: Vec<u8>) -> Result<(), String> {
    let name = file_name(title);
    if !allowed() {
        logln!("printing: {name} refused: Allow Remote Printing is off");
        tell(Told::Off { name });
        return Err("Allow Remote Printing is off in Periscope's settings on this computer.".into());
    }
    if pdf.len() > MOST {
        return Err(format!("It's too big to send: the most is {}.", crate::files::amount(MOST as u64)));
    }
    // Anything before the header (a printer language's preamble) isn't
    // sent: a viewer takes a PDF from its first byte.
    let Some(start) = pdf_start(&pdf) else { return Err("It isn't a PDF.".into()) };
    pdf.drain(..start);
    let viewed = platform::viewed_user();
    if !owners_match(owner, viewed.as_deref()) {
        logln!("printing: {name} refused: it's from {owner:?}, and the session here is {viewed:?}'s");
        let (_, body) = Told::NotYours { name }.words();
        platform::tell_owner(owner, &body);
        return Err(body);
    }
    let mut waiting = WAITING.lock().unwrap();
    if waiting.len() >= WAITING_MOST {
        return Err("Too many printouts are waiting already.".into());
    }
    let size = pdf.len();
    let Some(job) = Job::new(name, owner.to_owned(), pdf) else {
        return Err("Too many printouts are waiting already.".into());
    };
    logln!("printing: {} ({}, {}) came from {owner}", job.name, crate::files::amount(size as u64), job.pages.map_or("pages not said".into(), |p| format!("{p} pages")));
    waiting.push_back(job);
    drop(waiting);
    crate::serve::ring();
    Ok(())
}

/// A printout whose send was cut short (the viewer went, or didn't say it
/// came): first in line again, for [KEEP] more, unless Allow Remote
/// Printing was turned off since.
pub fn again(mut job: Job) {
    if !allowed() {
        refused_off(job);
        return;
    }
    job.at = Instant::now();
    logln!("printing: {} didn't reach the viewer; it waits for one again", job.name);
    WAITING.lock().unwrap().push_front(job);
}

/// A printout let go because Allow Remote Printing was turned off before
/// it went; the person at the computer is told.
pub fn refused_off(job: Job) {
    logln!("printing: {} let go: Allow Remote Printing was turned off", job.name);
    tell(Told::Off { name: job.name });
}

/// A printout the viewer wouldn't take (it isn't a PDF, as it sees it).
pub fn refused_by_viewer(job: Job) {
    logln!("printing: the viewer refused {} (not a PDF)", job.name);
    tell(Told::Nobody { name: job.name });
}

/// Tests that use what's waiting, one at a time.
#[cfg(test)]
pub(crate) static TESTS: Mutex<()> = Mutex::new(());

/// What's waiting, taken (tests).
#[cfg(test)]
pub(crate) fn drain_waiting() -> Vec<Job> {
    WAITING.lock().unwrap().drain(..).collect()
}

/// Whether a printout is waiting.
pub fn any_waiting() -> bool {
    !WAITING.lock().unwrap().is_empty()
}

/// The printouts for one who takes them ([taker]: someone in control who
/// asked for them), or, with nobody, those that waited long enough given
/// up (and the person told).
pub fn take(taker: bool, now: Instant) -> Vec<Job> {
    if taker {
        // Still the account being viewed (a Linux service's seat can change
        // hands while one waits): another's is let go, unseen here.
        let viewed = platform::viewed_user();
        return take_for(viewed.as_deref());
    }
    let mut waiting = WAITING.lock().unwrap();
    let mut kept = VecDeque::new();
    for job in waiting.drain(..) {
        if now.duration_since(job.at) >= KEEP {
            logln!("printing: nobody took {} in {} s; let go", job.name, KEEP.as_secs());
            tell(Told::Nobody { name: job.name });
        } else {
            kept.push_back(job);
        }
    }
    *waiting = kept;
    Vec::new()
}

/// What's waiting, for one viewing [viewed]'s session.
fn take_for(viewed: Option<&str>) -> Vec<Job> {
    let mut waiting = WAITING.lock().unwrap();
    waiting
        .drain(..)
        .filter(|job| {
            let theirs = owners_match(&job.owner, viewed);
            if !theirs {
                logln!("printing: {} let go: it's from {:?}, and the session here is {viewed:?}'s now", job.name, job.owner);
            }
            theirs
        })
        .collect()
}

/// A printout that reached [by] (their full name), for Activity and the
/// person at the computer.
pub fn delivered(job: &Job, by: &str) {
    logln!("printing: {} sent to {by}", job.name);
    tell(Told::Sent { name: job.name.clone(), by: crate::chat::split_name(by).0 });
    let mut q = FOR_SERVER.lock().unwrap();
    if q.len() >= 500 {
        q.pop_front();
    }
    q.push_back(Printed { by: by.to_owned(), name: job.name.clone(), pages: job.pages });
}

/// A printout sent, for Activity.
#[derive(Debug, Clone, PartialEq)]
pub struct Printed {
    pub by: String,
    pub name: String,
    pub pages: Option<u32>,
}

static FOR_SERVER: Mutex<VecDeque<Printed>> = Mutex::new(VecDeque::new());

/// What's waiting for the server, oldest first, each let go once it went
/// (as crate::forward's).
pub fn send_to_server<E>(mut send: impl FnMut(&Printed) -> Result<(), E>) -> Result<(), E> {
    loop {
        let Some(next) = FOR_SERVER.lock().unwrap().front().cloned() else { return Ok(()) };
        send(&next)?;
        let mut q = FOR_SERVER.lock().unwrap();
        if q.front() == Some(&next) {
            q.pop_front();
        }
    }
}

/// What About says of Remote Printing to a viewer with [rights]: "on", or
/// why not ([why]).
pub fn verdict(rights: u8) -> String {
    use crate::joining::rights::{CONTROL, FILES};
    if rights & FILES == 0 || rights & CONTROL == 0 {
        return why::RIGHTS.into();
    }
    if !allowed() {
        return why::OFF.into();
    }
    match state() {
        State::Ready => "on".into(),
        State::Missing(w) => w.into(),
    }
}

/// Whether the printer is there, or why not.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum State {
    Ready,
    Missing(&'static str),
}

static SEEN: Mutex<Option<(Instant, State)>> = Mutex::new(None);

fn forget_state() {
    *SEEN.lock().unwrap() = None;
}

/// The printer's state, looked at no more than every few seconds.
pub fn state() -> State {
    let mut seen = SEEN.lock().unwrap();
    if let Some((at, s)) = *seen
        && at.elapsed() < Duration::from_secs(5)
    {
        return s;
    }
    let s = platform::state();
    *seen = Some((Instant::now(), s));
    s
}

/// Its words on the agent's settings page.
pub fn state_words() -> String {
    if !allowed() {
        return "Off: nothing printed here goes to anyone connected with Periscope.".into();
    }
    match state() {
        State::Ready => format!("Programs here print to the printer named {PRINTER}; each printout goes to whoever's in control with Periscope, as a PDF on their device."),
        State::Missing(why::CUPS) => "Remote Printing needs CUPS, the printing system, on this computer.".into(),
        State::Missing(why::SERVICE) => "Remote Printing needs Periscope Agent installed as a service for the whole computer (install-service).".into(),
        State::Missing(why::SETUP) => {
            if cfg!(target_os = "linux") {
                format!("The {PRINTER} printer isn't set up. Set it up once, as an administrator: sudo periscope-agent printer install")
            } else {
                format!("The {PRINTER} printer couldn't be added. The agent's log says why.")
            }
        }
        State::Missing(_) => "Remote Printing isn't available on this computer.".into(),
    }
}

static STARTED: AtomicBool = AtomicBool::new(false);

/// Set when Allow Remote Printing changed: viewers are told afresh.
pub static CHANGED: AtomicBool = AtomicBool::new(false);

/// Ready for printouts: the printer put in place (or taken away) as Allow
/// Remote Printing says, where this agent can, and what it prints
/// listened for.
pub fn start() {
    if STARTED.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::Builder::new()
        .name("printing".into())
        .spawn(|| {
            // The printer as the setting says, once what it prints can be
            // taken (on Windows, the port listened on first).
            platform::listen(|| {
                platform::sync(allowed());
                forget_state();
                CHANGED.store(true, Ordering::Relaxed);
            });
        })
        .expect("a thread for printing");
}

/// Allow Remote Printing changed at the computer: the printer follows,
/// where this agent can add and remove it.
pub fn setting_changed(on: bool) {
    // Off: what's waiting goes now, never to a viewer (and what's on its
    // way stops before it's sent; see crate::files).
    if !on {
        let gone: Vec<Job> = WAITING.lock().unwrap().drain(..).collect();
        for job in gone {
            refused_off(job);
        }
    }
    let done = std::thread::spawn(move || {
        platform::sync(on);
        // Looked at again, not as it was a moment ago.
        forget_state();
        CHANGED.store(true, Ordering::Relaxed);
    });
    // The settings page's answer says how the printer is now, when adding
    // or removing it is quick (it is, but for a spooler that hangs).
    let until = Instant::now() + Duration::from_secs(5);
    while !done.is_finished() && Instant::now() < until {
        std::thread::sleep(Duration::from_millis(20));
    }
}

/// `periscope-agent printer install|remove|status`.
pub fn command(what: Option<&str>) -> anyhow::Result<()> {
    match what {
        Some("install") => platform::install(),
        Some("remove") => platform::remove(),
        Some("status") | None => {
            println!("{}", state_words());
            Ok(())
        }
        Some(other) => anyhow::bail!("printer {other}? It's printer install, printer remove or printer status."),
    }
}

/// The service going (uninstall-service, as root or an administrator):
/// the printer goes with it, so nothing is left printing to nobody.
pub fn gone() {
    #[cfg(any(target_os = "linux", windows))]
    if let Err(e) = platform::take_down() {
        logln!("printing: the {PRINTER} printer couldn't be removed: {e:#}");
    }
}

/// The paper a printer here starts with: US Letter where it's the custom
/// ([locale] as LC_PAPER or LANG says it: "en_US.UTF-8"), A4 elsewhere.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub fn letter_paper(locale: &str) -> bool {
    let region = locale.split(['.', '@']).next().unwrap_or("").rsplit('_').next().unwrap_or("");
    ["US", "CA", "MX", "PH", "CL", "CO", "VE", "CR", "GT", "SV", "PR", "DO", "NI", "PA"].contains(&region)
}

#[cfg(target_os = "linux")]
mod platform {
    pub use super::linux::*;
}
#[cfg(windows)]
mod platform {
    pub use super::windows::*;
}
#[cfg(not(any(target_os = "linux", windows)))]
mod platform {
    use super::{State, why};
    pub fn state() -> State {
        State::Missing(why::OTHER)
    }
    pub fn sync(_on: bool) {}
    pub fn listen(ready: impl FnOnce()) {
        ready();
    }
    pub fn viewed_user() -> Option<String> {
        None
    }
    pub fn tell_owner(_owner: &str, _body: &str) {}
    pub fn install() -> anyhow::Result<()> {
        anyhow::bail!("Remote Printing isn't available on this system yet.")
    }
    pub fn remove() -> anyhow::Result<()> {
        Ok(())
    }
}

#[cfg(target_os = "linux")]
pub mod linux {
    //! CUPS: the queue, its backend, and the socket between it and the agent.

    use std::io::{BufRead, BufReader, Read, Write};
    use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
    use std::os::unix::net::{UnixListener, UnixStream};
    use std::path::{Path, PathBuf};
    use std::process::Command;
    use std::time::Duration;

    use anyhow::{Context as _, Result};
    use serde_json::{Value, json};

    use super::{MOST, PRINTER, State, why};

    /// The system service's socket (root's folder).
    pub const SYSTEM_SOCKET: &str = "/run/periscope-agent/print.sock";
    /// A person's own agent's socket, in their runtime folder.
    pub const USER_SOCKET: &str = "periscope-print.sock";
    /// The backend's name in CUPS' backend folder, and its scheme.
    pub const BACKEND: &str = "periscope";

    /// Where this agent listens.
    pub fn socket() -> PathBuf {
        if crate::hostd::system_mode() {
            return PathBuf::from(SYSTEM_SOCKET);
        }
        let runtime = std::env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            // SAFETY: getuid has no failure.
            .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::getuid() })));
        runtime.join(USER_SOCKET)
    }

    fn on_path(program: &str) -> Option<PathBuf> {
        let dirs = std::env::var_os("PATH").map(|p| std::env::split_paths(&p).collect::<Vec<_>>()).unwrap_or_default();
        dirs.into_iter()
            .chain(["/usr/sbin", "/usr/bin", "/usr/local/sbin", "/usr/local/bin", "/sbin"].map(PathBuf::from))
            .map(|d| d.join(program))
            .find(|p| p.is_file())
    }

    fn cups_here() -> bool {
        on_path("lpstat").is_some() || Path::new("/usr/sbin/cupsd").exists()
    }

    /// CUPS' backend folder: as cups-config says, or the first that's there.
    fn backend_dir() -> Option<PathBuf> {
        if let Some(cfg) = on_path("cups-config")
            && let Ok(out) = Command::new(cfg).arg("--serverbin").output()
        {
            let dir = PathBuf::from(String::from_utf8_lossy(&out.stdout).trim()).join("backend");
            if dir.is_dir() {
                return Some(dir);
            }
        }
        ["/usr/lib/cups/backend", "/usr/libexec/cups/backend", "/usr/lib64/cups/backend"].into_iter().map(PathBuf::from).find(|d| d.is_dir())
    }

    /// Whether CUPS has the queue, with this backend.
    fn queue_here() -> bool {
        let Some(lpstat) = on_path("lpstat") else { return false };
        Command::new(lpstat)
            .args(["-v", PRINTER])
            .env("LC_ALL", "C")
            .stderr(std::process::Stdio::null())
            .output()
            .is_ok_and(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).contains(&format!("{BACKEND}:")))
    }

    pub fn state() -> State {
        if !cups_here() {
            State::Missing(why::CUPS)
        } else if !queue_here() {
            State::Missing(why::SETUP)
        } else {
            State::Ready
        }
    }

    /// The system service keeps the queue as the setting says (and the
    /// backend the same build as itself); a person's own agent can't.
    pub fn sync(on: bool) {
        // SAFETY: geteuid has no failure.
        if !crate::hostd::system_mode() || unsafe { libc::geteuid() } != 0 || !cups_here() {
            return;
        }
        let done = if on { set_up() } else { take_down() };
        if let Err(e) = done {
            logln!("printing: the {PRINTER} printer couldn't be {}: {e:#}", if on { "set up" } else { "removed" });
        }
    }

    /// The printer's description, for CUPS (a PPD): it takes PDF, so CUPS
    /// makes a PDF of whatever is printed and hands that to the backend.
    pub fn ppd(letter: bool) -> String {
        let default = if letter { "Letter" } else { "A4" };
        let sizes = [("Letter", "US Letter", 612, 792), ("Legal", "US Legal", 612, 1008), ("A4", "A4", 595, 842), ("A5", "A5", 420, 595)];
        let mut p = String::from(
            "*PPD-Adobe: \"4.3\"\n*FormatVersion: \"4.3\"\n*FileVersion: \"1.0\"\n*LanguageVersion: English\n*LanguageEncoding: ISOLatin1\n\
             *PCFileName: \"PERISCOP.PPD\"\n*Manufacturer: \"Periscope\"\n*Product: \"(Periscope)\"\n*ModelName: \"Periscope Remote Printing\"\n\
             *ShortNickName: \"Periscope Remote Printing\"\n*NickName: \"Periscope Remote Printing\"\n*PSVersion: \"(3010.000) 0\"\n*LanguageLevel: \"3\"\n\
             *ColorDevice: True\n*DefaultColorSpace: RGB\n*FileSystem: False\n*Throughput: \"1\"\n*LandscapeOrientation: Plus90\n*TTRasterizer: Type42\n\
             *cupsVersion: 2.4\n*cupsFilter2: \"application/vnd.cups-pdf application/pdf 0 -\"\n",
        );
        for (key, ui) in [("PageSize", "Media Size"), ("PageRegion", "")] {
            p += &format!("*OpenUI *{key}{}: PickOne\n*OrderDependency: 10 AnySetup *{key}\n*Default{key}: {default}\n", if ui.is_empty() { String::new() } else { format!("/{ui}") });
            for (name, label, w, h) in sizes {
                p += &format!("*{key} {name}/{label}: \"<</PageSize[{w} {h}]/ImagingBBox null>>setpagedevice\"\n");
            }
            p += &format!("*CloseUI: *{key}\n");
        }
        p += &format!("*DefaultImageableArea: {default}\n");
        for (name, label, w, h) in sizes {
            p += &format!("*ImageableArea {name}/{label}: \"0 0 {w} {h}\"\n");
        }
        p += &format!("*DefaultPaperDimension: {default}\n");
        for (name, label, w, h) in sizes {
            p += &format!("*PaperDimension {name}/{label}: \"{w} {h}\"\n");
        }
        p += "*DefaultResolution: 300dpi\n";
        p
    }

    /// The backend in place (this program, root's, run by CUPS as root),
    /// and the queue on it.
    fn set_up() -> Result<()> {
        let dir = backend_dir().context("CUPS' backend folder isn't there (is cups-filters installed?)")?;
        let backend = dir.join(BACKEND);
        let me = std::env::current_exe()?;
        // The same build already (an update copies the new one).
        let same = std::fs::metadata(&backend).ok().zip(std::fs::metadata(&me).ok()).is_some_and(|(b, m)| {
            b.len() == m.len() && b.modified().ok() >= m.modified().ok() && b.permissions().mode() & 0o777 == 0o700
        });
        if !same && me != backend {
            let tmp = dir.join(format!(".{BACKEND}.new"));
            std::fs::copy(&me, &tmp)?;
            std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o700))?;
            std::fs::rename(&tmp, &backend)?;
            logln!("printing: CUPS' backend {} put in place", backend.display());
        }
        if queue_here() {
            return Ok(());
        }
        let locale = ["LC_ALL", "LC_PAPER", "LANG"].iter().find_map(|k| std::env::var(k).ok().filter(|v| !v.is_empty())).unwrap_or_default();
        // The description in a folder of root's own, made new here (never
        // one someone else made first, nor a link), for lpadmin to read.
        let dir = private_dir()?;
        let ppd = dir.join("periscope.ppd");
        let written = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&ppd)
            .and_then(|mut f| f.write_all(ppd_text(super::letter_paper(&locale)).as_bytes()));
        let out = written.map_err(anyhow::Error::from).and_then(|()| {
            let lpadmin = on_path("lpadmin").context("lpadmin isn't there")?;
            Ok(Command::new(lpadmin)
                .args(["-p", PRINTER, "-E", "-v", &format!("{BACKEND}:/"), "-P"])
                .arg(&ppd)
                .args(["-D", "Periscope Remote Printing", "-L", "Prints on the device of whoever's connected with Periscope"])
                .args(["-o", "printer-error-policy=abort-job", "-o", "printer-is-shared=false"])
                .env("LC_ALL", "C")
                .output()?)
        });
        let _ = std::fs::remove_dir_all(&dir);
        let out = out?;
        // Deprecation warnings (CUPS 2.5 on PPDs) aren't failures.
        anyhow::ensure!(out.status.success(), "lpadmin: {}", String::from_utf8_lossy(&out.stderr).trim());
        logln!("printing: the {PRINTER} printer is set up in CUPS");
        Ok(())
    }

    fn ppd_text(letter: bool) -> String {
        ppd(letter)
    }

    /// A new folder only its maker can open (0700), with a name nobody
    /// could have guessed to make first.
    pub fn private_dir() -> Result<PathBuf> {
        use std::os::unix::fs::DirBuilderExt;
        let mut raw = [0u8; 8];
        getrandom::getrandom(&mut raw).context("no randomness")?;
        let name: String = raw.iter().map(|b| format!("{b:02x}")).collect();
        let dir = std::env::temp_dir().join(format!("periscope-printer-{name}"));
        std::fs::DirBuilder::new().mode(0o700).create(&dir).with_context(|| format!("couldn't make {}", dir.display()))?;
        Ok(dir)
    }

    pub fn take_down() -> Result<()> {
        if queue_here()
            && let Some(lpadmin) = on_path("lpadmin")
        {
            let out = Command::new(lpadmin).args(["-x", PRINTER]).env("LC_ALL", "C").output()?;
            anyhow::ensure!(out.status.success(), "lpadmin: {}", String::from_utf8_lossy(&out.stderr).trim());
            logln!("printing: the {PRINTER} printer is removed from CUPS");
        }
        if let Some(dir) = backend_dir() {
            let _ = std::fs::remove_file(dir.join(BACKEND));
        }
        Ok(())
    }

    fn as_root(what: &str) -> Result<bool> {
        // SAFETY: geteuid has no failure.
        if unsafe { libc::geteuid() } == 0 {
            return Ok(false);
        }
        crate::hostd::again_as_root(&["printer".to_owned(), what.to_owned()])?;
        Ok(true)
    }

    /// `periscope-agent printer install`: the backend and queue, as root
    /// (sudo asks).
    pub fn install() -> Result<()> {
        anyhow::ensure!(cups_here(), "CUPS, the printing system, isn't installed on this computer. Install it (and cups-filters) first.");
        if as_root("install")? {
            return Ok(());
        }
        set_up()?;
        println!("The {PRINTER} printer is set up. What's printed to it goes to whoever's in control with Periscope.");
        Ok(())
    }

    pub fn remove() -> Result<()> {
        if !cups_here() {
            return Ok(());
        }
        if as_root("remove")? {
            return Ok(());
        }
        take_down()?;
        println!("The {PRINTER} printer is removed.");
        Ok(())
    }

    /// Printouts from the backend, one connection at a time: a line of
    /// JSON ({"title","size"}), the PDF, and the answer, a line of JSON
    /// ({"ok":true} or {"error"}). Only the person and root reach the
    /// socket: it's in their runtime folder (the system service's is
    /// root's alone).
    /// The account whose session is being viewed: the system service's,
    /// the one in front on the computer's screen (nobody at the sign-in
    /// screen); a person's own agent's, theirs.
    pub fn viewed_user() -> Option<String> {
        if crate::hostd::system_mode() {
            return crate::hostd::active_session().filter(|s| s.class != "greeter").map(|s| s.user).filter(|u| !u.is_empty());
        }
        // SAFETY: getpwuid's answer is read before anything else could change it.
        unsafe {
            let pw = libc::getpwuid(libc::getuid());
            (!pw.is_null() && !(*pw).pw_name.is_null()).then(|| std::ffi::CStr::from_ptr((*pw).pw_name).to_string_lossy().into_owned())
        }
    }

    /// One whose printout isn't taken is told by CUPS (the backend's
    /// answer is the job's error, in their print queue).
    pub fn tell_owner(_owner: &str, _body: &str) {}

    pub fn listen(ready: impl FnOnce()) {
        ready();
        let path = socket();
        if let Some(dir) = path.parent() {
            let _ = std::fs::create_dir_all(dir);
            if crate::hostd::system_mode() {
                let _ = std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700));
            }
        }
        let _ = std::fs::remove_file(&path);
        let listener = match UnixListener::bind(&path) {
            Ok(l) => l,
            Err(e) => {
                logln!("printing: can't listen at {}: {e}", path.display());
                return;
            }
        };
        let _ = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600));
        logln!("printing: listening for the {PRINTER} printer at {}", path.display());
        for conn in listener.incoming() {
            let Ok(mut conn) = conn else { continue };
            let _ = conn.set_read_timeout(Some(Duration::from_secs(60)));
            let answer = match take_job(&mut conn) {
                Ok(()) => json!({ "ok": true }),
                Err(e) => json!({ "error": e }),
            };
            let _ = conn.write_all(format!("{answer}\n").as_bytes());
        }
    }

    fn take_job(conn: &mut UnixStream) -> Result<(), String> {
        let mut reader = BufReader::new(conn);
        let mut head = String::new();
        reader.by_ref().take(64 * 1024).read_line(&mut head).map_err(|e| e.to_string())?;
        let head: Value = serde_json::from_str(&head).map_err(|_| "a printout's description was expected".to_owned())?;
        let size = head["size"].as_u64().ok_or("a printout's size was expected")? as usize;
        if size > MOST {
            return Err(format!("It's too big to send: the most is {}.", crate::files::amount(MOST as u64)));
        }
        let mut pdf = vec![0u8; size];
        reader.read_exact(&mut pdf).map_err(|e| format!("the printout was cut short: {e}"))?;
        super::arrived(head["title"].as_str().unwrap_or(""), head["user"].as_str().unwrap_or(""), pdf)
    }

    /// Whether this program was started by CUPS as its backend.
    pub fn is_backend() -> bool {
        std::env::current_exe().is_ok_and(|p| {
            p.file_name().is_some_and(|n| n == BACKEND) && p.parent().and_then(Path::file_name).is_some_and(|d| d == "backend")
        }) || std::env::var("DEVICE_URI").is_ok_and(|u| u.starts_with(&format!("{BACKEND}:")))
    }

    /// The uid of [user], as the system has it.
    fn uid_of(user: &str) -> Option<u32> {
        let name = std::ffi::CString::new(user).ok()?;
        let mut pwd: libc::passwd = unsafe { std::mem::zeroed() };
        let mut buf = vec![0 as libc::c_char; 16 * 1024];
        let mut found: *mut libc::passwd = std::ptr::null_mut();
        // SAFETY: the buffers are ours and their lengths given.
        let rc = unsafe { libc::getpwnam_r(name.as_ptr(), &mut pwd, buf.as_mut_ptr(), buf.len(), &mut found) };
        (rc == 0 && !found.is_null()).then_some(pwd.pw_uid)
    }

    /// Who's at the other end of [conn].
    fn peer_uid(conn: &UnixStream) -> Option<u32> {
        use std::os::fd::AsRawFd;
        let mut cred = libc::ucred { pid: 0, uid: 0, gid: 0 };
        let mut len = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
        // SAFETY: cred and len are ours, of the size said.
        let rc = unsafe { libc::getsockopt(conn.as_raw_fd(), libc::SOL_SOCKET, libc::SO_PEERCRED, (&raw mut cred).cast(), &mut len) };
        (rc == 0).then_some(cred.uid)
    }

    /// CUPS' backend (see `man backend`): with no arguments, says what it
    /// is; with a job (job-id user title copies options [file]), hands its
    /// PDF to the agent of the person who printed it, or the system
    /// service's, and says how it went. Never to anyone else's: whoever
    /// listens must be that person or root.
    pub fn backend(args: &[String]) -> i32 {
        const OK: i32 = 0;
        const FAILED: i32 = 1;
        const CANCEL: i32 = 5;
        if args.len() < 6 {
            if args.len() == 1 {
                println!("direct {BACKEND} \"Unknown\" \"Periscope Remote Printing\"");
                return OK;
            }
            eprintln!("Usage: {BACKEND} job-id user title copies options [file]");
            return FAILED;
        }
        let (user, title) = (&args[2], &args[3]);
        let mut pdf = Vec::new();
        let read = match args.get(6) {
            Some(file) => std::fs::File::open(file).and_then(|f| f.take(MOST as u64 + 1).read_to_end(&mut pdf)),
            None => std::io::stdin().take(MOST as u64 + 1).read_to_end(&mut pdf),
        };
        if let Err(e) = read {
            eprintln!("ERROR: Couldn't read the printout: {e}");
            return FAILED;
        }
        if pdf.len() > MOST {
            eprintln!("ERROR: The printout is too big to send to Periscope (the most is {}).", crate::files::amount(MOST as u64));
            return CANCEL;
        }
        // The person's own agent first, then the system service's (which
        // takes it only while that person's session is the one in front).
        let owner = uid_of(user);
        let mut places = Vec::new();
        if let Some(uid) = owner {
            places.push((PathBuf::from(format!("/run/user/{uid}/{USER_SOCKET}")), uid));
        }
        places.push((PathBuf::from(SYSTEM_SOCKET), 0));
        for (path, want) in places {
            let Ok(mut conn) = UnixStream::connect(&path) else { continue };
            if peer_uid(&conn) != Some(want) {
                eprintln!("DEBUG: {} isn't Periscope's (it's not {want}'s)", path.display());
                continue;
            }
            let _ = conn.set_read_timeout(Some(Duration::from_secs(60)));
            let head = json!({ "title": title, "user": user, "size": pdf.len() });
            if conn.write_all(format!("{head}\n").as_bytes()).and_then(|()| conn.write_all(&pdf)).is_err() {
                eprintln!("ERROR: Periscope didn't take the printout.");
                return FAILED;
            }
            let _ = conn.shutdown(std::net::Shutdown::Write);
            let mut answer = String::new();
            let _ = BufReader::new(conn).read_line(&mut answer);
            let answer: Value = serde_json::from_str(&answer).unwrap_or(Value::Null);
            if answer["ok"].as_bool() == Some(true) {
                eprintln!("INFO: Sent to Periscope");
                return OK;
            }
            eprintln!("ERROR: {}", answer["error"].as_str().unwrap_or("Periscope didn't take the printout."));
            return CANCEL;
        }
        eprintln!("ERROR: Periscope Agent isn't running for {user}, so there's nobody to print for.");
        CANCEL
    }
}

#[cfg(windows)]
pub mod windows {
    //! Microsoft Print To PDF on a Standard TCP/IP port (raw) to the
    //! agent's own loopback port. (A Local Port that's a named pipe isn't
    //! opened by today's spooler: it writes a local port as the person
    //! printing, and only to files.)

    use std::io::Read;
    use std::net::{Ipv4Addr, SocketAddr, TcpListener, TcpStream};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::time::Duration;

    use anyhow::Result;
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Graphics::Printing::{
        AddPrinterW, ClosePrinter, DELETE_PORT_DATA_1, DeletePrinter, EnumJobsW, JOB_INFO_1W, JOB_STATUS_PRINTING, OpenPrinterW, PORT_DATA_1,
        PRINTER_ACCESS_USE, PRINTER_ALL_ACCESS, PRINTER_CONTROL_PAUSE, PRINTER_CONTROL_RESUME, PRINTER_DEFAULTSW, PRINTER_HANDLE, PRINTER_INFO_2W,
        PROTOCOL_RAWTCP_TYPE, SERVER_ACCESS_ADMINISTER, SetPrinterW, XcvDataW,
    };
    use windows::core::{PCWSTR, PWSTR};

    use super::{MOST, PRINTER, State, why};
    use crate::win::wide;

    /// The printer's port, as Windows names it, and where it sends each
    /// job: the agent, on loopback.
    pub const PORT_NAME: &str = "PeriscopePrint";
    pub const PORT: u16 = 46810;
    const DRIVER: &str = "Microsoft Print To PDF";
    const TCP_MONITOR: &str = ",XcvMonitor Standard TCP/IP Port";

    fn service() -> bool {
        crate::win::paths::service_mode()
    }

    /// Set once this agent listens on [PORT]: until then (and whenever it
    /// isn't, the service sees to that) the printer is paused, so the
    /// spooler keeps each job rather than handing it to whatever else
    /// might listen there.
    static BOUND: AtomicBool = AtomicBool::new(false);

    /// The printer paused ([paused]), or printing again. Nothing when it
    /// isn't there.
    pub fn hold(paused: bool) {
        let Some(p) = open(PRINTER, PRINTER_ALL_ACCESS) else { return };
        // SAFETY: opened for all access just now.
        let done = unsafe { SetPrinterW(p.0, 0, None, if paused { PRINTER_CONTROL_PAUSE } else { PRINTER_CONTROL_RESUME }) };
        match done {
            Ok(()) => logln!("printing: the {PRINTER} printer is {}", if paused { "paused (nothing listens for it)" } else { "printing" }),
            Err(e) => logln!("printing: the {PRINTER} printer couldn't be {}: {e}", if paused { "paused" } else { "resumed" }),
        }
    }

    /// [PORT] on loopback, ours alone: SO_EXCLUSIVEADDRUSE, so no other
    /// program (whoever runs it) can listen there beside or after us.
    fn bind_alone() -> std::io::Result<TcpListener> {
        use std::os::windows::io::AsRawSocket;
        use windows::Win32::Networking::WinSock::{SO_EXCLUSIVEADDRUSE, SOCKET, SOL_SOCKET, setsockopt};
        let socket = socket2::Socket::new(socket2::Domain::IPV4, socket2::Type::STREAM, Some(socket2::Protocol::TCP))?;
        // SAFETY: the socket is ours; the value is an int, as Winsock asks.
        if unsafe { setsockopt(SOCKET(socket.as_raw_socket() as usize), SOL_SOCKET, SO_EXCLUSIVEADDRUSE, Some(&1i32.to_ne_bytes())) } != 0 {
            return Err(std::io::Error::last_os_error());
        }
        socket.bind(&SocketAddr::from((Ipv4Addr::LOCALHOST, PORT)).into())?;
        socket.listen(16)?;
        Ok(socket.into())
    }

    /// The account whose session this agent shows: the person signed in to
    /// the session the service's worker runs in (nobody at the sign-in
    /// screen).
    pub fn viewed_user() -> Option<String> {
        use windows::Win32::System::RemoteDesktop::ProcessIdToSessionId;
        let mut session = 0u32;
        // SAFETY: a plain query.
        unsafe { ProcessIdToSessionId(std::process::id(), &mut session) }.ok()?;
        Some(session_user(session)).filter(|u| !u.is_empty())
    }

    /// Who's signed in to [session] ("" when nobody is).
    fn session_user(session: u32) -> String {
        use windows::Win32::System::RemoteDesktop::{WTS_CURRENT_SERVER_HANDLE, WTSFreeMemory, WTSQuerySessionInformationW, WTSUserName};
        let mut buf = PWSTR::null();
        let mut len = 0u32;
        // SAFETY: Windows' own buffer, read once and freed.
        unsafe {
            if WTSQuerySessionInformationW(Some(WTS_CURRENT_SERVER_HANDLE), session, WTSUserName, &mut buf, &mut len).is_err() || buf.is_null() {
                return String::new();
            }
            let name = buf.to_string().unwrap_or_default();
            WTSFreeMemory(buf.0 as *mut _);
            name
        }
    }

    /// [body] said to [owner] in each session they're signed in to (a
    /// message there, as Windows shows one from a service), so whoever
    /// printed hears why nothing came of it.
    pub fn tell_owner(owner: &str, body: &str) {
        use windows::Win32::System::RemoteDesktop::{WTS_CURRENT_SERVER_HANDLE, WTS_SESSION_INFOW, WTSEnumerateSessionsW, WTSFreeMemory, WTSSendMessageW};
        use windows::Win32::UI::WindowsAndMessaging::{MB_ICONINFORMATION, MB_OK, MESSAGEBOX_RESULT};
        if owner.is_empty() {
            return;
        }
        let mut list: *mut WTS_SESSION_INFOW = std::ptr::null_mut();
        let mut count = 0u32;
        // SAFETY: Windows fills the list and its length; freed below.
        let sessions: Vec<u32> = unsafe {
            if WTSEnumerateSessionsW(Some(WTS_CURRENT_SERVER_HANDLE), 0, 1, &mut list, &mut count).is_err() || list.is_null() {
                return;
            }
            let ids = std::slice::from_raw_parts(list, count as usize).iter().map(|s| s.SessionId).collect();
            WTSFreeMemory(list.cast());
            ids
        };
        let (title, body) = (wide("Nobody to Print For"), wide(body));
        for session in sessions.into_iter().filter(|s| super::owners_match(owner, Some(&session_user(*s)))) {
            let mut answer = MESSAGEBOX_RESULT::default();
            // SAFETY: the strings outlive the call (lengths in bytes, without
            // their ends); it doesn't wait for an answer.
            let _ = unsafe {
                WTSSendMessageW(
                    Some(WTS_CURRENT_SERVER_HANDLE),
                    session,
                    PCWSTR(title.as_ptr()),
                    ((title.len() - 1) * 2) as u32,
                    PCWSTR(body.as_ptr()),
                    ((body.len() - 1) * 2) as u32,
                    MB_OK | MB_ICONINFORMATION,
                    60,
                    &mut answer,
                    false,
                )
            };
        }
    }

    struct Printer(PRINTER_HANDLE);
    impl Drop for Printer {
        fn drop(&mut self) {
            // SAFETY: opened by open() below.
            unsafe {
                let _ = ClosePrinter(self.0);
            }
        }
    }

    fn open(name: &str, access: windows::Win32::Graphics::Printing::PRINTER_ACCESS_RIGHTS) -> Option<Printer> {
        let name = wide(name);
        let defaults = PRINTER_DEFAULTSW { pDatatype: PWSTR::null(), pDevMode: std::ptr::null_mut(), DesiredAccess: access };
        let mut h = PRINTER_HANDLE::default();
        // SAFETY: name and defaults outlive the call; h is closed by Printer.
        unsafe { OpenPrinterW(PCWSTR(name.as_ptr()), &mut h, Some(&defaults)) }.ok()?;
        Some(Printer(h))
    }

    pub fn state() -> State {
        if !service() {
            return State::Missing(why::SERVICE);
        }
        if open(PRINTER, PRINTER_ACCESS_USE).is_some() { State::Ready } else { State::Missing(why::SETUP) }
    }

    /// The service keeps the printer as the setting says.
    pub fn sync(on: bool) {
        if !service() {
            return;
        }
        let done = if on { set_up() } else { take_down() };
        if let Err(e) = done {
            logln!("printing: the {PRINTER} printer couldn't be {}: {e:#}", if on { "added" } else { "removed" });
        }
    }

    fn copy_into(to: &mut [u16], from: &str) {
        for (d, c) in to.iter_mut().zip(from.encode_utf16().chain(std::iter::once(0))) {
            *d = c;
        }
    }

    /// Asks the Standard TCP/IP port monitor to do something with a port.
    fn tcp_monitor<T>(what: &str, data: &T) -> u32 {
        let Some(xcv) = open(TCP_MONITOR, SERVER_ACCESS_ADMINISTER) else { return u32::MAX };
        // SAFETY: data is a plain C struct, read for its own size.
        let bytes = unsafe { std::slice::from_raw_parts((data as *const T).cast::<u8>(), size_of::<T>()) };
        let (mut needed, mut status) = (0u32, 0u32);
        // SAFETY: the buffers are ours, their lengths given.
        let _ = unsafe { XcvDataW(HANDLE(xcv.0.Value), PCWSTR(wide(what).as_ptr()), Some(bytes), None, &mut needed, Some(&mut status)) };
        status
    }

    /// The port (raw, to 127.0.0.1:[PORT], without SNMP) and the printer on it.
    fn set_up() -> Result<()> {
        if open(PRINTER, PRINTER_ACCESS_USE).is_some() {
            return Ok(());
        }
        let mut data = PORT_DATA_1 { dwVersion: 1, dwProtocol: PROTOCOL_RAWTCP_TYPE, cbSize: size_of::<PORT_DATA_1>() as u32, dwPortNumber: PORT as u32, ..Default::default() };
        copy_into(&mut data.sztPortName, PORT_NAME);
        copy_into(&mut data.sztHostAddress, "127.0.0.1");
        let status = tcp_monitor("AddPort", &data);
        // ERROR_ALREADY_EXISTS (183) is fine: it's ours from before.
        if status != 0 && status != 183 {
            logln!("printing: the port {PORT_NAME} couldn't be added (error {status})");
        }
        let mut name = wide(PRINTER);
        let mut port = wide(PORT_NAME);
        let mut driver = wide(DRIVER);
        let mut processor = wide("winprint");
        let mut datatype = wide("RAW");
        let mut comment = wide("Prints on the device of whoever's connected with Periscope");
        let info = PRINTER_INFO_2W {
            pPrinterName: PWSTR(name.as_mut_ptr()),
            pPortName: PWSTR(port.as_mut_ptr()),
            pDriverName: PWSTR(driver.as_mut_ptr()),
            pPrintProcessor: PWSTR(processor.as_mut_ptr()),
            pDatatype: PWSTR(datatype.as_mut_ptr()),
            pComment: PWSTR(comment.as_mut_ptr()),
            Attributes: windows::Win32::Graphics::Printing::PRINTER_ATTRIBUTE_LOCAL,
            ..Default::default()
        };
        // SAFETY: info's strings outlive the call; the handle is closed.
        let h = unsafe { AddPrinterW(PCWSTR::null(), 2, (&raw const info).cast()) }?;
        // Paused at once while nothing of ours listens on its port.
        if !BOUND.load(Ordering::SeqCst) {
            // SAFETY: the printer just added, opened with all access.
            unsafe {
                let _ = SetPrinterW(PRINTER_HANDLE { Value: h.0 }, 0, None, PRINTER_CONTROL_PAUSE);
            }
        }
        // SAFETY: the printer just added.
        unsafe {
            let _ = ClosePrinter(PRINTER_HANDLE { Value: h.0 });
        }
        logln!("printing: the {PRINTER} printer is added ({DRIVER}, port {PORT_NAME} to 127.0.0.1:{PORT})");
        Ok(())
    }

    pub fn take_down() -> Result<()> {
        if let Some(p) = open(PRINTER, PRINTER_ALL_ACCESS) {
            // Its jobs first: a printer with a job still in it is only marked
            // for deletion, and stays (with its port) until that job ends.
            // SAFETY: opened for all access just now.
            unsafe {
                let _ = SetPrinterW(p.0, 0, None, windows::Win32::Graphics::Printing::PRINTER_CONTROL_PURGE);
                DeletePrinter(p.0)
            }?;
            logln!("printing: the {PRINTER} printer is removed");
        }
        let mut data = DELETE_PORT_DATA_1 { dwVersion: 1, ..Default::default() };
        copy_into(&mut data.psztPortName, PORT_NAME);
        let _ = tcp_monitor("DeletePort", &data);
        Ok(())
    }

    pub fn install() -> Result<()> {
        anyhow::ensure!(crate::win::system::installed(), "Remote Printing needs Periscope Agent installed as a service (install-service).");
        anyhow::ensure!(crate::win::system::elevated(), "Run it as an administrator.");
        set_up()?;
        println!("The {PRINTER} printer is added.");
        Ok(())
    }

    pub fn remove() -> Result<()> {
        anyhow::ensure!(crate::win::system::elevated(), "Run it as an administrator.");
        take_down()?;
        println!("The {PRINTER} printer is removed.");
        Ok(())
    }

    /// The job the spooler is printing now: its document's name and who
    /// printed it. The one marked printing, or the only one there; never a
    /// guess among several.
    fn printing_now() -> Option<(String, String)> {
        let p = open(PRINTER, PRINTER_ACCESS_USE)?;
        let (mut needed, mut count) = (0u32, 0u32);
        // SAFETY: asking the size first, then into a buffer of it.
        unsafe {
            let _ = EnumJobsW(p.0, 0, 64, 1, None, &mut needed, &mut count);
            if needed == 0 {
                return None;
            }
            let mut buf = vec![0u8; needed as usize];
            EnumJobsW(p.0, 0, 64, 1, Some(&mut buf), &mut needed, &mut count).ok()?;
            let jobs = std::slice::from_raw_parts(buf.as_ptr().cast::<JOB_INFO_1W>(), count as usize);
            let job = jobs.iter().find(|j| j.Status & JOB_STATUS_PRINTING != 0).or_else(|| (jobs.len() == 1).then(|| &jobs[0]))?;
            let text = |p: PWSTR| if p.is_null() { String::new() } else { p.to_string().unwrap_or_default() };
            Some((text(job.pDocument), text(job.pUserName)))
        }
    }

    /// The port, on loopback, ours alone ([bind_alone]); then the printer
    /// as the setting says ([ready]), printing again; then one job a
    /// connection, read to its end, then the next; only from the print
    /// spooler itself. While the port can't be had the printer stays
    /// paused, its jobs waiting in the spooler.
    pub fn listen(ready: impl FnOnce()) {
        if !service() {
            ready();
            return;
        }
        let listener = loop {
            match bind_alone() {
                Ok(l) => break l,
                Err(e) => {
                    hold(true);
                    logln!("printing: can't listen on 127.0.0.1:{PORT} ({e}); trying again in 30 s");
                    std::thread::sleep(Duration::from_secs(30));
                }
            }
        };
        BOUND.store(true, Ordering::SeqCst);
        logln!("printing: listening for the {PRINTER} printer on 127.0.0.1:{PORT}");
        ready();
        hold(false);
        for conn in listener.incoming() {
            let Ok(conn) = conn else { continue };
            let peer = conn.peer_addr().map(|a| a.port()).unwrap_or(0);
            if !from_spooler(peer) {
                logln!("printing: something other than the print spooler connected to 127.0.0.1:{PORT}; not taken");
                continue;
            }
            let (title, owner) = printing_now().unwrap_or_default();
            match read_all(conn) {
                Some(pdf) if !pdf.is_empty() => {
                    if let Err(e) = super::arrived(&title, &owner, pdf) {
                        logln!("printing: a printout wasn't taken: {e}");
                    }
                }
                Some(_) => {}
                None => logln!("printing: a printout was too big (the most is {}); dropped", crate::files::amount(MOST as u64)),
            }
        }
    }

    /// Whether the other end of a connection from [peer_port] is Windows'
    /// print spooler (System32\spoolsv.exe), not another program run by
    /// someone here.
    fn from_spooler(peer_port: u16) -> bool {
        use windows::Win32::System::Threading::{OpenProcess, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW};
        let Some(pid) = crate::win::session::loopback_peer_pid(peer_port, PORT) else { return false };
        // SAFETY: the process handle is closed below; the buffer outlives the call.
        let image = unsafe {
            let Ok(process) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else { return false };
            let mut buf = [0u16; 1024];
            let mut len = buf.len() as u32;
            let got = QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut len);
            let _ = CloseHandle(process);
            if got.is_err() {
                return false;
            }
            String::from_utf16_lossy(&buf[..len as usize])
        };
        let system = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        image.eq_ignore_ascii_case(&format!(r"{system}\System32\spoolsv.exe"))
    }

    /// What the spooler sent, to its end; None past [MOST] (the rest is
    /// read and let go, so the spooler finishes the job).
    fn read_all(mut conn: TcpStream) -> Option<Vec<u8>> {
        let _ = conn.set_read_timeout(Some(Duration::from_secs(120)));
        let mut all = Vec::new();
        let mut buf = vec![0u8; 64 * 1024];
        let mut too_big = false;
        loop {
            match conn.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => {
                    if all.len() + n > MOST {
                        too_big = true;
                        all = Vec::new();
                    }
                    if !too_big {
                        all.extend_from_slice(&buf[..n]);
                    }
                }
                Err(e) => {
                    // Cut short: nothing whole to send.
                    logln!("printing: reading a printout: {e}");
                    return Some(Vec::new());
                }
            }
        }
        (!too_big).then_some(all)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_title_is_a_file_name_ending_pdf() {
        assert_eq!(file_name("Report.docx"), "Report.pdf");
        assert_eq!(file_name("Report"), "Report.pdf");
        assert_eq!(file_name("Untitled - Notepad"), "Untitled - Notepad.pdf");
        assert_eq!(file_name(r"C:\Users\sam\Documents\Q3 plan.xlsx"), "Q3 plan.pdf");
        assert_eq!(file_name("/home/sam/notes.txt"), "notes.pdf");
        assert_eq!(file_name("a<b>c:d\"e|f?g*h"), "a b c d e f g h.pdf");
        assert_eq!(file_name("tab\there\nand  spaces"), "tab here and spaces.pdf");
        assert_eq!(file_name(""), "Printout.pdf");
        assert_eq!(file_name("..."), "Printout.pdf");
        assert_eq!(file_name(".bashrc"), "bashrc.pdf");
        assert_eq!(file_name("version 1.2.3 notes"), "version 1.2.3 notes.pdf");
        assert_eq!(file_name("https://example.com/page"), "page.pdf");
        let long = "x".repeat(300);
        assert_eq!(file_name(&long).chars().count(), 124);
        assert_eq!(file_name("Résumé.pdf"), "Résumé.pdf");
        // Windows' device names, and characters that hide or turn text.
        assert_eq!(file_name("CON"), "_CON.pdf");
        assert_eq!(file_name("nul.txt"), "_nul.pdf");
        assert_eq!(file_name("COM1"), "_COM1.pdf");
        assert_eq!(file_name("Console"), "Console.pdf");
        assert_eq!(file_name("Invoice\u{202e}fdp.exe"), "Invoicefdp.pdf");
        assert_eq!(file_name("zero\u{200b}width"), "zerowidth.pdf");
    }

    #[test]
    fn pages_are_counted_where_the_pdf_says() {
        let pdf = b"%PDF-1.7\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 >> endobj\n3 0 obj << /Type /Page /Parent 2 0 R >> endobj\n4 0 obj <</Type/Page/Parent 2 0 R>> endobj\n5 0 obj <</Type /Page\n/Parent 2 0 R>> endobj\n%%EOF";
        assert_eq!(pages(pdf), Some(3));
        // Packed in object streams: the tree's count alone, or nothing.
        assert_eq!(pages(b"%PDF-1.7\n2 0 obj << /Type /Pages /Count 12 /Kids [] >> endobj"), Some(12));
        assert_eq!(pages(b"%PDF-1.7\n1 0 obj << /Type /ObjStm /N 5 >> stream ... endstream"), None);
        assert_eq!(pages(b"%PDF-1.7\n<< /Type /PageLabel >>"), None);
    }

    #[test]
    fn a_pdf_is_known_by_its_header() {
        assert!(pdf_start(b"%PDF-1.4\n...").is_some());
        assert!(pdf_start(b"\x1b%-12345X%PDF-1.7").is_some());
        assert!(pdf_start(b"%!PS-Adobe-3.0").is_none());
        assert!(pdf_start(b"").is_none());
    }

    #[test]
    fn letter_where_its_the_custom() {
        assert!(letter_paper("en_US.UTF-8"));
        assert!(letter_paper("fr_CA.UTF-8"));
        assert!(letter_paper("es_MX"));
        assert!(!letter_paper("en_GB.UTF-8"));
        assert!(!letter_paper("de_DE.UTF-8@euro"));
        assert!(!letter_paper("C"));
        assert!(!letter_paper(""));
    }

    #[test]
    fn the_notifications_say_what_became_of_it() {
        assert_eq!(Told::Sent { name: "Report.pdf".into(), by: "Sam".into() }.words().1, "Report.pdf went to Sam's device.");
        assert_eq!(Told::Nobody { name: "Report.pdf".into() }.words().0, "Nobody to Print For");
        assert_eq!(Told::NotYours { name: "Report.pdf".into() }.words(), ("Nobody to Print For".into(), "Report.pdf wasn't printed: nobody connected with Periscope is viewing your session.".into()));
    }

    fn job(name: &str, owner: &str, at: Instant) -> Job {
        let mut j = Job::new(name.into(), owner.into(), b"%PDF-1.7".to_vec()).unwrap();
        j.at = at;
        j
    }

    #[test]
    fn printouts_wait_for_a_taker_then_go() {
        let _one = TESTS.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let t0 = Instant::now();
        WAITING.lock().unwrap().clear();
        let _ = told();
        WAITING.lock().unwrap().push_back(job("A.pdf", "sam", t0));
        WAITING.lock().unwrap().push_back(job("B.pdf", "sam", t0 + Duration::from_secs(10)));
        // Nobody yet: kept until KEEP has gone by, each in turn.
        assert!(take(false, t0 + Duration::from_secs(5)).is_empty());
        assert!(told().is_empty());
        assert!(take(false, t0 + KEEP).is_empty());
        assert_eq!(told(), vec![Told::Nobody { name: "A.pdf".into() }]);
        // Someone: whatever's still waiting, in order.
        let got = take_for(Some("sam"));
        assert_eq!(got.iter().map(|j| j.name.as_str()).collect::<Vec<_>>(), ["B.pdf"]);
        assert!(!any_waiting());
        // One put back goes first, with a fresh time; one behind it that
        // has waited long enough goes all the same.
        WAITING.lock().unwrap().push_back(job("C.pdf", "sam", t0));
        WAITING.lock().unwrap().push_front(job("D.pdf", "sam", t0 + KEEP));
        assert!(take(false, t0 + KEEP + Duration::from_secs(1)).is_empty());
        assert_eq!(told(), vec![Told::Nobody { name: "C.pdf".into() }]);
        assert_eq!(WAITING.lock().unwrap().iter().map(|j| j.name.clone()).collect::<Vec<_>>(), ["D.pdf"]);
        // Only the account whose session is viewed gets its printouts;
        // another's are let go, unseen (and not said here).
        WAITING.lock().unwrap().push_back(job("Mia's.pdf", "mia", t0));
        let got = take_for(Some("sam"));
        assert_eq!(got.iter().map(|j| j.name.as_str()).collect::<Vec<_>>(), ["D.pdf"]);
        assert!(told().is_empty());
        WAITING.lock().unwrap().push_back(job("E.pdf", "sam", t0));
        assert!(take_for(None).is_empty(), "nobody signed in: nobody's printouts");
        WAITING.lock().unwrap().clear();
    }

    #[test]
    fn whose_printout_it_is() {
        assert!(owners_match("sam", Some("sam")));
        assert!(!owners_match("mia", Some("sam")));
        assert!(!owners_match("", Some("sam")));
        assert!(!owners_match("sam", None));
        assert!(!owners_match("", Some("")));
        // Windows' account names don't care about case; Linux's do.
        assert_eq!(owners_match("Sam", Some("sam")), cfg!(windows));
    }

    #[test]
    fn printouts_held_here_have_a_budget() {
        // Others' tests hold a little; this asks for the rest and more.
        let big = Held::take(BUDGET / 2).expect("room for half");
        assert!(Held::take(BUDGET / 2 + 4096).is_none(), "past the budget");
        drop(big);
        let again = Held::take(BUDGET / 2).expect("given back when it went");
        drop(again);
        // Each job keys itself afresh, and keeps its key when sent again.
        let (a, b) = (job("A.pdf", "sam", Instant::now()), job("A.pdf", "sam", Instant::now()));
        assert_eq!(a.key.len(), 24);
        assert_ne!(a.key, b.key);
    }

    #[test]
    fn what_comes_before_a_pdfs_header_isnt_sent() {
        assert_eq!(pdf_start(b"\x1b%-12345X@PJL\n%PDF-1.7"), Some(14));
        assert_eq!(pdf_start(b"%PDF-1.4"), Some(0));
        assert_eq!(pdf_start(b"no pdf here"), None);
        let mut far = vec![b' '; 1100];
        far.extend_from_slice(b"%PDF-1.7");
        assert_eq!(pdf_start(&far), None, "only in its first kilobyte");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn the_ppd_takes_pdf_on_the_paper_of_the_place() {
        let us = linux::ppd(true);
        assert!(us.contains("*cupsFilter2: \"application/vnd.cups-pdf application/pdf 0 -\""));
        assert!(us.contains("*DefaultPageSize: Letter"));
        assert!(linux::ppd(false).contains("*DefaultPageSize: A4"));
    }
}
