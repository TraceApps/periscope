//! The tray icon on Windows: who's connected, the chat, the settings, a
//! one-time code, uninstalling and quitting, as on Linux; and the agent's
//! notifications, as the icon's (see approve.rs). A click on one opens what
//! it's about.
//!
//! It runs in the agent itself, in the signed-in person's session.

use std::collections::VecDeque;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::{CreateBitmap, DeleteObject};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::Shell::{
    NIF_ICON, NIF_INFO, NIF_MESSAGE, NIF_SHOWTIP, NIF_TIP, NIIF_INFO, NIM_ADD, NIM_DELETE, NIM_MODIFY, NIM_SETVERSION,
    NIN_BALLOONUSERCLICK, NIN_SELECT, NOTIFYICON_VERSION_4, NOTIFYICONDATAW, Shell_NotifyIconW,
};
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::PCWSTR;

use super::wide;
use crate::access::{Access, ONE_TIME_FOR};
use crate::approve::Approvals;
use crate::settings::Status;

const WM_TRAY: u32 = WM_APP + 1;
const WM_NOTE: u32 = WM_APP + 2;
const TIMER: usize = 1;

const ID_CHAT: usize = 10;
const ID_SETTINGS: usize = 11;
const ID_CODE: usize = 12;
const ID_UNINSTALL: usize = 13;
const ID_QUIT: usize = 14;
/// A file on its way's Stop: this plus its place in the menu's list.
const ID_FILE: usize = 100;

/// The icons, as on Linux (icons/pixmaps, ARGB) but in the taskbar's own
/// color: light here, at the size Windows scales best from.
const IDLE: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-64-light.argb");
const ACTIVE: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-active-64-light.argb");
const RECORDING: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-recording-64-light.argb");
const ASKING: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-asking-64-light.argb");
const OFFLINE: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-offline-64-light.argb");
/// The same in graphite, for a light taskbar, where the light mark wouldn't show.
const IDLE_DARK: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-64-dark.argb");
const ACTIVE_DARK: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-active-64-dark.argb");
const RECORDING_DARK: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-recording-64-dark.argb");
const ASKING_DARK: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-asking-64-dark.argb");
const OFFLINE_DARK: &[u8] = include_bytes!("../../icons/pixmaps/periscope-agent-offline-64-dark.argb");

/// Whether Windows draws the taskbar light (Settings > Personalization >
/// Colors, read when the tray starts): the mark is graphite there.
fn light_taskbar() -> bool {
    use windows::Win32::System::Registry::{HKEY_CURRENT_USER, RRF_RT_REG_DWORD, RegGetValueW};
    let key = wide("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
    let name = wide("SystemUsesLightTheme");
    let mut value: u32 = 0;
    let mut size = std::mem::size_of::<u32>() as u32;
    // SAFETY: reads one DWORD into `value`, whose size `size` says.
    unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            PCWSTR(key.as_ptr()),
            PCWSTR(name.as_ptr()),
            RRF_RT_REG_DWORD,
            None,
            Some(&mut value as *mut u32 as *mut core::ffi::c_void),
            Some(&mut size),
        )
        .is_ok()
            && value == 1
    }
}
const SIZE: i32 = 64;

struct Note {
    title: String,
    body: String,
    open: Option<String>,
}

struct Shared {
    status: Arc<Mutex<Status>>,
    url: String,
    approvals: Option<Approvals>,
    shown: Mutex<Option<Status>>,
    notes: Mutex<VecDeque<Note>>,
    /// What the last notification opens when clicked.
    last_open: Mutex<Option<String>>,
    hwnd: Mutex<isize>,
    /// By state: idle, connected, recording, asking, offline.
    icons: [isize; 5],
}

static TRAY: OnceLock<Shared> = OnceLock::new();

/// This tray is the service's client (no agent of its own in this process):
/// no one-time code or uninstall here, and Quit only closes the icon.
static CLIENT: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The tray of the signed-in person for a Periscope Agent running as a
/// service (`periscope-agent tray`, started at sign-in): the icon follows who is
/// connected, notices appear as its notifications, Settings opens the
/// service's page (administrators only, as always). Runs until Quit.
///
/// [replacing]: started by one of an older build, which is quitting: its
/// place is waited for.
pub fn run_client(port: u16, replacing: bool) -> windows::core::Result<()> {
    use windows::Win32::Foundation::{CloseHandle, ERROR_ALREADY_EXISTS, GetLastError};
    use windows::Win32::System::Threading::CreateMutexW;
    // This program as it is now, before an update can move it aside.
    let mine = crate::update::build().to_owned();
    // One per person.
    // SAFETY: a named mutex held for this process's life.
    unsafe {
        let name = wide("Local\\PeriscopeAgentTray");
        let mut tries = 0;
        loop {
            let held = CreateMutexW(None, true, PCWSTR(name.as_ptr()))?;
            if GetLastError() != ERROR_ALREADY_EXISTS {
                break;
            }
            let _ = CloseHandle(held);
            tries += 1;
            if !replacing || tries > 30 {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(200));
        }
    }
    CLIENT.store(true, std::sync::atomic::Ordering::Relaxed);
    let status = Arc::new(Mutex::new(Status::default()));
    start(status.clone(), format!("http://127.0.0.1:{port}/settings"), None);
    // The chat card, here in their session, for the service's conversation.
    crate::card::init_service(port);
    let url = format!("http://127.0.0.1:{port}/api/status");
    let agent = ureq::Agent::config_builder().timeout_global(Some(Duration::from_secs(3))).build().new_agent();
    let mut said = false;
    loop {
        match agent.get(&url).header("Host", &format!("127.0.0.1:{port}")).call() {
            Ok(mut r) => {
                said = false;
                if let Ok(body) = r.body_mut().read_json::<serde_json::Value>() {
                    *status.lock().unwrap() = Status {
                        viewer: body["viewer"].as_str().map(str::to_owned),
                        people: body["people"]
                            .as_array()
                            .into_iter()
                            .flatten()
                            .filter_map(|p| Some((p["name"].as_str()?.to_owned(), p["control"].as_bool().unwrap_or(false))))
                            .collect(),
                        screen: body["screen"].as_bool().unwrap_or(false),
                        recording: body["recording"].as_bool().unwrap_or(false),
                        recorded: body["recorded"].as_bool().unwrap_or(false),
                        asking: body["asking"].as_bool().unwrap_or(false),
                        server: body["server"].as_bool(),
                        files: body["files"]
                            .as_array()
                            .into_iter()
                            .flatten()
                            .filter_map(|f| Some((u32::try_from(f["key"].as_u64()?).ok()?, f["label"].as_str()?.to_owned())))
                            .collect(),
                        blocked: body["blocked"].as_bool().unwrap_or(false),
                    };
                    // The service was updated: this tray hands over to the
                    // new build (with its icons and words), then goes.
                    if let Some(build) = body["build"].as_str()
                        && !build.is_empty()
                        && !mine.is_empty()
                        && build != mine
                    {
                        logln!("tray: the service was updated; starting its new tray");
                        let started = std::process::Command::new(super::paths::system_exe())
                            .args(["tray", &port.to_string(), "--replacing"])
                            .spawn();
                        if started.is_ok() {
                            remove();
                            crate::logs::exit(0);
                        }
                    }
                    for n in body["notes"].as_array().into_iter().flatten() {
                        notify(
                            n["title"].as_str().unwrap_or("Periscope Agent"),
                            n["body"].as_str().unwrap_or(""),
                            n["open"].as_str().map(str::to_owned),
                        );
                    }
                }
            }
            Err(_) => {
                // Uninstalled: this tray goes too (it would hold the
                // program's file, and show an icon for nothing).
                if super::system::service_gone() {
                    logln!("tray: Periscope Agent's service is gone, so this tray goes");
                    remove();
                    crate::logs::exit(0);
                }
                if !said {
                    logln!("the service isn't answering on port {port}");
                    said = true;
                }
                *status.lock().unwrap() = Status::default();
            }
        }
        std::thread::sleep(Duration::from_secs(1));
    }
}

/// Opens [url] in the browser of whoever is at the computer.
pub(crate) fn open(url: &str) {
    crate::os::open_url(url);
}

/// Shows a notification from the tray icon; false when there's no icon to
/// show it from.
pub fn notify(title: &str, body: &str, open: Option<String>) -> bool {
    let Some(tray) = TRAY.get() else { return false };
    let hwnd = *tray.hwnd.lock().unwrap();
    if hwnd == 0 {
        return false;
    }
    tray.notes.lock().unwrap().push_back(Note { title: title.to_owned(), body: body.to_owned(), open });
    // SAFETY: a message to the tray's own window.
    unsafe {
        let _ = PostMessageW(Some(HWND(hwnd as *mut _)), WM_NOTE, WPARAM(0), LPARAM(0));
    }
    true
}

/// Starts the tray icon, following [status] as it changes. Not in the
/// service's worker, which is SYSTEM: an icon of its own would sit beside
/// the person's tray (`periscope-agent tray`), and its menu would open the
/// browser and windows as SYSTEM on their desktop. Its notices go to their
/// tray instead (see settings::queue_notice).
pub fn start(status: Arc<Mutex<Status>>, url: String, approvals: Option<Approvals>) {
    if super::paths::service_mode() && !CLIENT.load(std::sync::atomic::Ordering::Relaxed) {
        return;
    }
    let icons = if light_taskbar() {
        [icon(IDLE_DARK), icon(ACTIVE_DARK), icon(RECORDING_DARK), icon(ASKING_DARK), icon(OFFLINE_DARK)]
    } else {
        [icon(IDLE), icon(ACTIVE), icon(RECORDING), icon(ASKING), icon(OFFLINE)]
    };
    if TRAY
        .set(Shared {
            status,
            url,
            approvals,
            shown: Mutex::new(None),
            notes: Mutex::default(),
            last_open: Mutex::default(),
            hwnd: Mutex::new(0),
            icons,
        })
        .is_err()
    {
        return;
    }
    let _ = std::thread::Builder::new().name("tray".into()).spawn(|| {
        if let Err(e) = run() {
            logln!("no tray icon: {e}");
        }
    });
}

fn run() -> windows::core::Result<()> {
    let tray = TRAY.get().expect("set before the thread starts");
    // SAFETY: a window of this thread's, and its message loop.
    unsafe {
        let instance = GetModuleHandleW(None)?;
        let class = wide("PeriscopeAgentTray");
        let wc = WNDCLASSW {
            lpfnWndProc: Some(proc),
            hInstance: instance.into(),
            lpszClassName: PCWSTR(class.as_ptr()),
            ..Default::default()
        };
        RegisterClassW(&wc);
        let hwnd = CreateWindowExW(
            WINDOW_EX_STYLE(0),
            PCWSTR(class.as_ptr()),
            PCWSTR(class.as_ptr()),
            WINDOW_STYLE(0),
            0,
            0,
            0,
            0,
            None,
            None,
            Some(instance.into()),
            None,
        )?;
        let created = RegisterWindowMessageW(PCWSTR(wide("TaskbarCreated").as_ptr()));
        *tray.hwnd.lock().unwrap() = hwnd.0 as isize;
        add(hwnd);
        // Windows lists the icon once it's been added.
        let _ = std::thread::Builder::new().name("tray-shown".into()).spawn(|| {
            std::thread::sleep(Duration::from_secs(3));
            show_on_taskbar();
        });
        SetTimer(Some(hwnd), TIMER, 500, None);
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            if msg.message == created {
                // Explorer started again (it crashed, or was restarted):
                // the icon goes back.
                add(hwnd);
                continue;
            }
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    Ok(())
}

fn data(hwnd: HWND) -> NOTIFYICONDATAW {
    NOTIFYICONDATAW {
        cbSize: std::mem::size_of::<NOTIFYICONDATAW>() as u32,
        hWnd: hwnd,
        uID: 1,
        ..Default::default()
    }
}

fn copy(dst: &mut [u16], s: &str) {
    let w: Vec<u16> = s.encode_utf16().take(dst.len() - 1).collect();
    dst[..w.len()].copy_from_slice(&w);
    dst[w.len()] = 0;
}

/// The icon in the tray, as things are.
fn add(hwnd: HWND) {
    let tray = TRAY.get().unwrap();
    let status = tray.status.lock().unwrap().clone();
    let mut d = data(hwnd);
    d.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
    d.uCallbackMessage = WM_TRAY;
    d.hIcon = HICON(icon_for(&tray.icons, &status) as *mut _);
    copy(&mut d.szTip, &tip(&status));
    // SAFETY: the data describes this window's icon.
    unsafe {
        let _ = Shell_NotifyIconW(NIM_ADD, &d);
        d.Anonymous.uVersion = NOTIFYICON_VERSION_4;
        let _ = Shell_NotifyIconW(NIM_SETVERSION, &d);
    }
    *tray.shown.lock().unwrap() = Some(status);
}

fn tip(status: &Status) -> String {
    format!("Periscope Agent: {}", line(status))
}

/// The icon kept on the taskbar rather than under its arrow, where Windows
/// 11 puts a new one: it says when someone's watching this screen, which
/// is no use out of sight. Once, for an icon nobody has chosen for yet;
/// hidden by someone (in Settings, or by dragging it away) stays hidden.
fn show_on_taskbar() {
    use windows::Win32::System::Registry::{
        HKEY, HKEY_CURRENT_USER, KEY_READ, KEY_SET_VALUE, REG_DWORD, RRF_RT_ANY, RegCloseKey, RegEnumKeyExW, RegGetValueW, RegOpenKeyExW,
        RegSetValueExW,
    };
    use windows::core::PWSTR;
    const LIST: &str = r"Control Panel\NotifyIconSettings";
    let list = wide(LIST);
    let mut key = HKEY::default();
    // SAFETY: the person's own icon list, read and the one value set, the
    // keys closed.
    unsafe {
        if RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(list.as_ptr()), None, KEY_READ, &mut key).is_err() {
            return;
        }
        for index in 0.. {
            let mut name = [0u16; 64];
            let mut len = name.len() as u32;
            if RegEnumKeyExW(key, index, Some(PWSTR(name.as_mut_ptr())), &mut len, None, None, None, None).is_err() {
                break;
            }
            let entry = format!(r"{LIST}\{}", String::from_utf16_lossy(&name[..len as usize]));
            // Its program, by path (Program Files written as its folder id).
            let ours = crate::machine::registry(HKEY_CURRENT_USER, &entry, "ExecutablePath")
                .is_some_and(|p| p.to_lowercase().ends_with(r"\periscope agent\periscope-agent.exe"));
            if !ours {
                continue;
            }
            let path = wide(&entry);
            let value = wide("IsPromoted");
            let chosen = RegGetValueW(HKEY_CURRENT_USER, PCWSTR(path.as_ptr()), PCWSTR(value.as_ptr()), RRF_RT_ANY, None, None, None).is_ok();
            if chosen {
                continue;
            }
            let mut sub = HKEY::default();
            if RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(path.as_ptr()), None, KEY_SET_VALUE, &mut sub).is_ok() {
                let _ = RegSetValueExW(sub, PCWSTR(value.as_ptr()), None, REG_DWORD, Some(&1u32.to_le_bytes()));
                let _ = RegCloseKey(sub);
                logln!("tray: the icon kept on the taskbar");
            }
        }
        let _ = RegCloseKey(key);
    }
}

/// The icon for how things are (see Status::tray_state).
fn icon_for(icons: &[isize; 5], status: &Status) -> isize {
    use crate::settings::TrayState;
    icons[match status.tray_state() {
        TrayState::Idle => 0,
        TrayState::Connected => 1,
        TrayState::Recording => 2,
        TrayState::Asking => 3,
        TrayState::Offline => 4,
    }]
}

fn line(status: &Status) -> String {
    status.tray_line()
}

/// The icon and its tip brought up to date, when things changed.
fn refresh(hwnd: HWND) {
    let tray = TRAY.get().unwrap();
    let now = tray.status.lock().unwrap().clone();
    let mut shown = tray.shown.lock().unwrap();
    if shown.as_ref() == Some(&now) {
        return;
    }
    let mut d = data(hwnd);
    d.uFlags = NIF_ICON | NIF_TIP | NIF_SHOWTIP;
    d.hIcon = HICON(icon_for(&tray.icons, &now) as *mut _);
    copy(&mut d.szTip, &tip(&now));
    // SAFETY: as in add.
    unsafe {
        let _ = Shell_NotifyIconW(NIM_MODIFY, &d);
    }
    *shown = Some(now);
}

/// The next waiting notification shown.
fn show_note(hwnd: HWND) {
    let tray = TRAY.get().unwrap();
    let Some(note) = tray.notes.lock().unwrap().pop_front() else { return };
    let mut d = data(hwnd);
    d.uFlags = NIF_INFO;
    copy(&mut d.szInfoTitle, &note.title);
    copy(&mut d.szInfo, &note.body);
    d.dwInfoFlags = NIIF_INFO;
    *tray.last_open.lock().unwrap() = note.open;
    // SAFETY: as in add.
    unsafe {
        let _ = Shell_NotifyIconW(NIM_MODIFY, &d);
    }
}

fn menu(hwnd: HWND) {
    let tray = TRAY.get().unwrap();
    let status = tray.status.lock().unwrap().clone();
    // A notice still showing would cover the menu (Files on Their Way says
    // to open it): taken down first, as Windows documents (NIF_INFO with no
    // text removes it).
    let mut quiet = data(hwnd);
    quiet.uFlags = NIF_INFO;
    // SAFETY: as in add.
    unsafe {
        let _ = Shell_NotifyIconW(NIM_MODIFY, &quiet);
    }
    // SAFETY: a menu made, shown and destroyed here.
    unsafe {
        let Ok(m) = CreatePopupMenu() else { return };
        let item = |flags: MENU_ITEM_FLAGS, id: usize, text: &str| {
            let w = wide(text);
            let _ = AppendMenuW(m, flags, id, PCWSTR(w.as_ptr()));
        };
        item(MF_STRING | MF_GRAYED, 0, &line(&status));
        let _ = AppendMenuW(m, MF_SEPARATOR, 0, PCWSTR::null());
        // Files on their way, each with its Stop (the viewer is told).
        if !status.files.is_empty() {
            item(MF_STRING | MF_GRAYED, 0, "Files on Their Way");
            for (i, (_, label)) in status.files.iter().enumerate() {
                // A file's & is a shortcut's mark to the menu.
                item(MF_STRING, ID_FILE + i, &label.replace('&', "&&"));
            }
            let _ = AppendMenuW(m, MF_SEPARATOR, 0, PCWSTR::null());
        }
        if status.viewer.is_some() {
            item(MF_STRING, ID_CHAT, "Chat…");
        }
        item(MF_STRING, ID_SETTINGS, "Settings…");
        if !CLIENT.load(std::sync::atomic::Ordering::Relaxed) {
            item(MF_STRING, ID_CODE, "One-Time Code…");
            item(MF_STRING, ID_UNINSTALL, "Uninstall…");
        }
        let _ = AppendMenuW(m, MF_SEPARATOR, 0, PCWSTR::null());
        item(MF_STRING, ID_QUIT, "Quit");
        let mut at = POINT::default();
        let _ = GetCursorPos(&mut at);
        // So the menu closes when clicked away from.
        let _ = SetForegroundWindow(hwnd);
        let chosen = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, at.x, at.y, None, hwnd, None);
        let _ = PostMessageW(Some(hwnd), WM_NULL, WPARAM(0), LPARAM(0));
        let _ = DestroyMenu(m);
        command(chosen.0 as usize, &status);
    }
}

/// The file on its way numbered [key] stopped: here, or by the service a
/// tray client stands for (it can't reach the service's files itself).
fn stop_file(key: u32) {
    let tray = TRAY.get().unwrap();
    if !CLIENT.load(std::sync::atomic::Ordering::Relaxed) {
        crate::files::stop(key);
        return;
    }
    let url = tray.url.replace("/settings", "/api/stop-file");
    let host = url.trim_start_matches("http://").split('/').next().unwrap_or_default().to_owned();
    std::thread::spawn(move || {
        let agent = ureq::Agent::config_builder().timeout_global(Some(Duration::from_secs(3))).build().new_agent();
        if let Err(e) = agent
            .post(&url)
            .header("Host", &host)
            .header("X-Periscope-Tray", "1")
            .send(serde_json::json!({ "key": key }).to_string())
        {
            logln!("tray: couldn't stop a file: {e}");
        }
    });
}

fn command(id: usize, status: &Status) {
    let tray = TRAY.get().unwrap();
    if let Some((key, _)) = id.checked_sub(ID_FILE).and_then(|i| status.files.get(i)) {
        return stop_file(*key);
    }
    match id {
        // The chat card; the chat page where there's none.
        ID_CHAT => {
            if !crate::card::open() {
                open(&tray.url.replace("/settings", "/chat"));
            }
        }
        ID_SETTINGS => open(&tray.url),
        ID_UNINSTALL => open(&format!("{}#uninstall", tray.url)),
        ID_CODE => {
            let mut access = Access::load();
            let code = access.new_one_time();
            if access.save().is_ok()
                && let Some(a) = &tray.approvals
            {
                a.tell(
                    format!("One-Time Code: {code}"),
                    format!(
                        "It lets one connection in, within {} minutes. Read it to whoever is connecting.",
                        ONE_TIME_FOR.as_secs() / 60
                    ),
                );
            }
        }
        ID_QUIT => {
            if CLIENT.load(std::sync::atomic::Ordering::Relaxed) {
                remove();
                crate::logs::exit(0)
            }
            if let Some(a) = &tray.approvals {
                a.tell(
                    "Periscope Agent Is Off".into(),
                    "Nobody can connect to this computer until it's on again. Start Periscope Agent from the Start \
                     menu, or it starts when you next sign in."
                        .into(),
                );
                std::thread::sleep(Duration::from_millis(600));
            }
            remove();
            crate::logs::exit(0)
        }
        _ => {}
    }
}

/// The icon taken out of the tray (quitting).
fn remove() {
    let Some(tray) = TRAY.get() else { return };
    let hwnd = *tray.hwnd.lock().unwrap();
    if hwnd != 0 {
        let d = data(HWND(hwnd as *mut _));
        // SAFETY: as in add.
        unsafe {
            let _ = Shell_NotifyIconW(NIM_DELETE, &d);
        }
    }
}

unsafe extern "system" fn proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_TRAY => {
            // With version 4, the event is the low word.
            let event = (lparam.0 & 0xffff) as u32;
            if event == WM_CONTEXTMENU || event == WM_RBUTTONUP {
                menu(hwnd);
            } else if event == NIN_SELECT || event == WM_LBUTTONUP {
                if let Some(t) = TRAY.get() {
                    open(&t.url);
                }
            } else if event == NIN_BALLOONUSERCLICK
                && let Some(t) = TRAY.get()
                && let Some(url) = t.last_open.lock().unwrap().take()
            {
                // A chat message's: the chat card, where there is one.
                if !(url.ends_with("/chat") && crate::card::open()) {
                    open(&url);
                }
            }
            LRESULT(0)
        }
        WM_NOTE => {
            show_note(hwnd);
            LRESULT(0)
        }
        WM_TIMER => {
            refresh(hwnd);
            LRESULT(0)
        }
        // SAFETY: the default handling of everything else.
        _ => unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) },
    }
}

/// An icon from ARGB pixels (as Linux's tray takes them).
fn icon(argb: &[u8]) -> isize {
    // Windows wants BGRA, a byte at a time.
    let bgra: Vec<u8> = argb.chunks_exact(4).flat_map(|p| [p[3], p[2], p[1], p[0]]).collect();
    let mask = vec![0u8; (SIZE * SIZE / 8) as usize];
    // SAFETY: bitmaps made from buffers of the right size, turned into an
    // icon (which copies them), then deleted.
    unsafe {
        let color = CreateBitmap(SIZE, SIZE, 1, 32, Some(bgra.as_ptr().cast()));
        let mono = CreateBitmap(SIZE, SIZE, 1, 1, Some(mask.as_ptr().cast()));
        let info = ICONINFO { fIcon: true.into(), xHotspot: 0, yHotspot: 0, hbmMask: mono, hbmColor: color };
        let made = CreateIconIndirect(&info).map(|i| i.0 as isize).unwrap_or(0);
        let _ = DeleteObject(color.into());
        let _ = DeleteObject(mono.into());
        made
    }
}
