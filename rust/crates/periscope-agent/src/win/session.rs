//! Who's at the computer. The agent runs as the signed-in person, in their
//! own session (started with them, see service.rs), so what it does is
//! theirs: the browser it opens, the files it saves.

use windows::Win32::Foundation::HWND;
use windows::Win32::System::WindowsProgramming::GetUserNameW;
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
use windows::core::{PCWSTR, PWSTR};

use super::{from_wide, wide};

/// The signed-in person's username.
pub fn user_name() -> Option<String> {
    let mut buf = [0u16; 257];
    let mut len = buf.len() as u32;
    // SAFETY: the buffer's length is given.
    unsafe { GetUserNameW(Some(PWSTR(buf.as_mut_ptr())), &mut len) }.ok()?;
    Some(from_wide(&buf)).filter(|n| !n.is_empty())
}

/// Opens [url] in their default browser.
pub fn open_url(url: &str) {
    if !(url.starts_with("http://") || url.starts_with("https://")) {
        return;
    }
    let (verb, target) = (wide("open"), wide(url));
    // SAFETY: plain strings that outlive the call.
    unsafe {
        ShellExecuteW(Some(HWND::default()), PCWSTR(verb.as_ptr()), PCWSTR(target.as_ptr()), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL);
    }
}

/// The person signed in at the console, as a token, if anyone is (nobody is
/// at the sign-in screen). For the SYSTEM service only: it's allowed to ask.
pub struct PersonToken(pub(crate) windows::Win32::Foundation::HANDLE);

// SAFETY: a token handle can be used from any thread.
unsafe impl Send for PersonToken {}

impl Drop for PersonToken {
    fn drop(&mut self) {
        // SAFETY: a handle this owns.
        let _ = unsafe { windows::Win32::Foundation::CloseHandle(self.0) };
    }
}

/// Who's signed in and active: the person at the console, else one
/// connected by Remote Desktop, or "" when nobody is (the sign-in screen).
/// For the computer's page, from the service.
pub fn console_user_name() -> String {
    use windows::Win32::System::RemoteDesktop::{
        WTS_CONNECTSTATE_CLASS, WTS_CURRENT_SERVER_HANDLE, WTS_SESSION_INFOW, WTSActive, WTSEnumerateSessionsW, WTSFreeMemory,
        WTSGetActiveConsoleSessionId, WTSQuerySessionInformationW, WTSUserName,
    };
    let name_of = |session: u32| -> String {
        let mut buf = PWSTR::null();
        let mut len = 0u32;
        // SAFETY: the buffer is Windows' own, read once and freed.
        unsafe {
            if WTSQuerySessionInformationW(Some(WTS_CURRENT_SERVER_HANDLE), session, WTSUserName, &mut buf, &mut len).is_err() || buf.is_null() {
                return String::new();
            }
            let name = buf.to_string().unwrap_or_default();
            WTSFreeMemory(buf.0 as *mut _);
            name
        }
    };
    // SAFETY: a plain query.
    let console = unsafe { WTSGetActiveConsoleSessionId() };
    if console != u32::MAX {
        let name = name_of(console);
        if !name.is_empty() {
            return name;
        }
    }
    // Nobody at the console: someone in an active Remote Desktop session.
    let mut list: *mut WTS_SESSION_INFOW = std::ptr::null_mut();
    let mut count = 0u32;
    // SAFETY: Windows fills the list and its length; it's freed below.
    unsafe {
        if WTSEnumerateSessionsW(Some(WTS_CURRENT_SERVER_HANDLE), 0, 1, &mut list, &mut count).is_err() || list.is_null() {
            return String::new();
        }
        let sessions = std::slice::from_raw_parts(list, count as usize);
        let found = sessions
            .iter()
            .filter(|s| s.State == WTS_CONNECTSTATE_CLASS(WTSActive.0) && s.SessionId != console)
            .map(|s| name_of(s.SessionId))
            .find(|n| !n.is_empty())
            .unwrap_or_default();
        WTSFreeMemory(list as *mut _);
        found
    }
}

pub fn console_person() -> Option<PersonToken> {
    use windows::Win32::Foundation::HANDLE;
    use windows::Win32::System::RemoteDesktop::{WTSGetActiveConsoleSessionId, WTSQueryUserToken};
    // SAFETY: plain queries; the token is owned by the result.
    unsafe {
        let session = WTSGetActiveConsoleSessionId();
        if session == u32::MAX {
            return None;
        }
        let mut token = HANDLE::default();
        WTSQueryUserToken(session, &mut token).ok()?;
        Some(PersonToken(token))
    }
}

/// While held, this thread acts as that person: what it opens is what they
/// could open, and what it makes is theirs. Ended when dropped.
pub struct Impersonating;

impl Impersonating {
    pub fn person(token: &PersonToken) -> Option<Self> {
        // SAFETY: the token is a valid primary token.
        unsafe { windows::Win32::Security::ImpersonateLoggedOnUser(token.0).ok()? };
        Some(Self)
    }
}

impl Drop for Impersonating {
    fn drop(&mut self) {
        // SAFETY: ends this thread's impersonation.
        let _ = unsafe { windows::Win32::Security::RevertToSelf() };
    }
}

/// A known folder of the person signed in at the console (their Downloads,
/// their profile), for the service, whose own are SYSTEM's.
///
/// Asked for the token needs the service's own privileges, which a thread
/// acting as the person doesn't have, so what was found is kept: a worker
/// belongs to one console session, and with it one person.
pub fn person_folder(id: &windows::core::GUID) -> Option<std::path::PathBuf> {
    use std::collections::HashMap;
    use std::sync::{Mutex, OnceLock};
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{KF_FLAG_DEFAULT, SHGetKnownFolderPath};
    static KEPT: OnceLock<Mutex<HashMap<u128, std::path::PathBuf>>> = OnceLock::new();
    let kept = KEPT.get_or_init(Mutex::default);
    let key = id.to_u128();
    let found = console_person().and_then(|token| {
        // SAFETY: the path Windows allocates is copied, then freed.
        unsafe {
            SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, Some(token.0)).ok().and_then(|p| {
                let path = p.to_string().ok().map(std::path::PathBuf::from);
                CoTaskMemFree(Some(p.0.cast()));
                path
            })
        }
    });
    match found {
        Some(path) => {
            kept.lock().unwrap().insert(key, path.clone());
            Some(path)
        }
        None => kept.lock().unwrap().get(&key).cloned(),
    }
}

/// The process on the other end of a loopback connection to
/// [server_port], from [peer_port] (IPv4).
pub fn loopback_peer_pid(peer_port: u16, server_port: u16) -> Option<u32> {
    use windows::Win32::NetworkManagement::IpHelper::{GetExtendedTcpTable, MIB_TCPTABLE_OWNER_PID, TCP_TABLE_OWNER_PID_ALL};
    use windows::Win32::Networking::WinSock::AF_INET;
    // SAFETY: the table is read within the size Windows reported.
    unsafe {
        let mut size = 0u32;
        let _ = GetExtendedTcpTable(None, &mut size, false, AF_INET.0 as u32, TCP_TABLE_OWNER_PID_ALL, 0);
        let mut buf = vec![0u8; size as usize + 4096];
        size = buf.len() as u32;
        if GetExtendedTcpTable(Some(buf.as_mut_ptr().cast()), &mut size, false, AF_INET.0 as u32, TCP_TABLE_OWNER_PID_ALL, 0) != 0 {
            return None;
        }
        let table = &*(buf.as_ptr() as *const MIB_TCPTABLE_OWNER_PID);
        let rows = std::slice::from_raw_parts(table.table.as_ptr(), table.dwNumEntries as usize);
        // The client's end: its local port is the peer's, its remote the server's.
        rows.iter().find_map(|r| {
            let (local, remote) = (u16::from_be(r.dwLocalPort as u16), u16::from_be(r.dwRemotePort as u16));
            (local == peer_port && remote == server_port && r.dwLocalAddr == u32::from_le_bytes([127, 0, 0, 1])).then_some(r.dwOwningPid)
        })
    }
}

/// Whether the program on the other end of a loopback connection to
/// [server_port], from [peer_port], is run by an administrator (elevated,
/// or a member of Administrators whose token UAC has filtered). The
/// service's settings answer to nobody else: the page changes who may take
/// over this computer. IPv4 only; anything not found is a no, and so is
/// this agent's own connection.
pub fn loopback_peer_is_admin(peer_port: u16, server_port: u16) -> bool {
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Security::{
        CheckTokenMembership, CreateWellKnownSid, GetTokenInformation, PSID, TOKEN_ELEVATION, TOKEN_LINKED_TOKEN, TOKEN_QUERY,
        TokenElevation, TokenLinkedToken, WinBuiltinAdministratorsSid,
    };
    use windows::Win32::System::Threading::{OpenProcess, OpenProcessToken, PROCESS_QUERY_LIMITED_INFORMATION};
    let pid = loopback_peer_pid(peer_port, server_port);
    // SAFETY: handles opened here are closed here.
    unsafe {
        // Never this agent itself (a port forward connecting here for a
        // viewer), though it runs as SYSTEM.
        let Some(pid) = pid.filter(|p| *p != std::process::id()) else { return false };
        let Ok(process) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else { return false };
        let mut token = HANDLE::default();
        let opened = OpenProcessToken(process, TOKEN_QUERY, &mut token).is_ok();
        let _ = CloseHandle(process);
        if !opened {
            return false;
        }
        let mut admin = false;
        let mut elevation = TOKEN_ELEVATION::default();
        let mut len = 0u32;
        if GetTokenInformation(token, TokenElevation, Some((&mut elevation as *mut TOKEN_ELEVATION).cast()), size_of::<TOKEN_ELEVATION>() as u32, &mut len).is_ok()
            && elevation.TokenIsElevated != 0
        {
            admin = true;
        } else {
            // Not elevated: an administrator's filtered token has the
            // elevated one linked to it.
            let mut linked = TOKEN_LINKED_TOKEN::default();
            if GetTokenInformation(token, TokenLinkedToken, Some((&mut linked as *mut TOKEN_LINKED_TOKEN).cast()), size_of::<TOKEN_LINKED_TOKEN>() as u32, &mut len).is_ok() {
                let mut sid = [0u8; 68];
                let mut sid_len = sid.len() as u32;
                if CreateWellKnownSid(WinBuiltinAdministratorsSid, None, Some(PSID(sid.as_mut_ptr().cast())), &mut sid_len).is_ok() {
                    let mut member = windows::core::BOOL(0);
                    if CheckTokenMembership(Some(linked.LinkedToken), PSID(sid.as_mut_ptr().cast()), &mut member).is_ok() {
                        admin = member.as_bool();
                    }
                }
                let _ = CloseHandle(linked.LinkedToken);
            }
        }
        let _ = CloseHandle(token);
        admin
    }
}
