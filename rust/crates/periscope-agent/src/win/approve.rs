//! Asking whoever is at the computer, on Windows: a task dialog on their
//! screen, on top of whatever they're doing, with the choices Linux's
//! notification has (Allow, Allow 10 Min, View Only, Deny). Nobody
//! answering within a minute is a no. Under the service, the worker draws
//! it as SYSTEM; Windows keeps the person's programs from clicking a
//! SYSTEM window (UIPI), as it does the system's own boxes. Where a task
//! dialog can't be shown, the system's Yes/No box (WTSSendMessage).
//!
//! Notices are the tray icon's notifications, which a click opens; with no
//! tray (a help session in its terminal), a box that needn't be answered.
//! Chat messages are on the chat card (crate::card); these only where it
//! can't be shown.

use std::sync::mpsc::{Receiver, Sender, channel};

use anyhow::Result;
use windows::Win32::Foundation::{HWND, LPARAM, S_OK, WPARAM};
use windows::Win32::System::RemoteDesktop::{WTS_CURRENT_SERVER_HANDLE, WTS_CURRENT_SESSION, WTSSendMessageW};
use windows::Win32::UI::Controls::{
    TASKDIALOG_BUTTON, TASKDIALOG_NOTIFICATIONS, TASKDIALOGCONFIG, TASKDIALOGCONFIG_0, TASKDIALOGCONFIG_1, TD_INFORMATION_ICON, TDE_FOOTER,
    TDF_ALLOW_DIALOG_CANCELLATION, TDF_CALLBACK_TIMER, TDF_USE_COMMAND_LINKS, TDM_CLICK_BUTTON, TDM_SET_ELEMENT_TEXT, TDN_CREATED,
    TDN_TIMER, TaskDialogIndirect,
};
use windows::Win32::UI::WindowsAndMessaging::{
    HWND_TOPMOST, IDYES, MB_ICONINFORMATION, MB_ICONQUESTION, MB_OK, MB_SETFOREGROUND, MB_SYSTEMMODAL, MB_YESNO, MESSAGEBOX_RESULT,
    MESSAGEBOX_STYLE, SWP_NOMOVE, SWP_NOSIZE, SendMessageW, SetForegroundWindow, SetWindowPos,
};
use windows::core::{HRESULT, PCWSTR};

use super::wide;
use crate::joining::Answer;

/// How long a question waits for an answer, in seconds.
const WAIT: u32 = 60;

enum Question {
    /// [watch]: about someone who may only watch (no View Only choice).
    Ask { title: String, body: String, answer: Sender<Answer>, watch: bool },
    /// [boxed]: shown in a box when there's no tray icon to show it.
    Tell { title: String, body: String, open: Option<String>, boxed: bool },
}

/// Where questions go; each is answered on its own receiver.
#[derive(Clone)]
pub struct Approvals {
    questions: Sender<Question>,
}

impl Approvals {
    pub fn start() -> Result<Self> {
        let (questions, rx) = channel::<Question>();
        std::thread::Builder::new().name("approvals".into()).spawn(move || {
            for q in rx {
                match q {
                    // Each on its own thread: a question waiting a minute
                    // for an answer holds nothing else up.
                    Question::Ask { title, body, answer, watch } => {
                        std::thread::spawn(move || {
                            let said = choose(&title, &body, watch).unwrap_or_else(|e| {
                                logln!("couldn't show the question ({e}), asking Yes or No");
                                let yes = message(&title, &body, MB_YESNO | MB_ICONQUESTION, WAIT, true) == IDYES;
                                if yes { Answer::Yes } else { Answer::No }
                            });
                            let _ = answer.send(said);
                        });
                    }
                    Question::Tell { title, body, open, boxed } => {
                        // The tray icon's, or the tray client's (the service has
                        // none of its own), or a box that needn't be answered.
                        if !super::tray::notify(&title, &body, open.clone())
                            && !crate::settings::queue_notice(crate::settings::Notice { title: title.clone(), body: body.clone(), open })
                            && boxed
                        {
                            std::thread::spawn(move || {
                                message(&title, &body, MB_OK | MB_ICONINFORMATION, WAIT, false);
                            });
                        }
                    }
                }
            }
        })?;
        Ok(Self { questions })
    }

    /// Asks, with a [code] to check against the other end's: the answer
    /// arrives on the receiver (No for no answer).
    pub fn ask(&self, title: String, body: String, code: Option<String>, watch: bool) -> Receiver<Answer> {
        let (answer, rx) = channel();
        let body = match code {
            Some(code) => format!("Code: {code}\n\n{body}"),
            None => body,
        };
        let _ = self.questions.send(Question::Ask { title, body, answer, watch });
        rx
    }

    /// Chat messages ([title] and [body] from chat::State::note), where
    /// the chat card can't be seen: a notification that opens the
    /// conversation when clicked (the card, or [open], the chat page, where
    /// there's none). There's no reply box in a Windows notification for a
    /// program like this, so replies are typed in the conversation.
    pub fn chat(&self, title: String, body: String, _reply: Box<dyn Fn(String) + Send + Sync>, open: Option<String>) {
        let _ = self.questions.send(Question::Tell { title, body, open, boxed: true });
    }

    /// As [tell]: Windows' notifications go by themselves, so how long
    /// isn't asked of them.
    pub fn tell_for(&self, title: String, body: String, _stays: std::time::Duration) {
        self.tell(title, body);
    }

    /// Shows a notice at the computer.
    pub fn tell(&self, title: String, body: String) {
        let _ = self.questions.send(Question::Tell { title, body, open: None, boxed: true });
    }

    /// Files started on their way ([body] says which): each has its Stop
    /// in the tray icon's menu (a Windows notification has no buttons for a
    /// program like this), so that's said.
    pub fn files(&self, body: String, several: bool) {
        // The way to stop it first: a notification's text is cut at 256
        // characters, which a long file name can reach.
        let body = format!(
            "To stop {}, right-click Periscope Agent's icon in the taskbar. {body}",
            if several { "them" } else { "it" }
        );
        let _ = self.questions.send(Question::Tell { title: "Files on Their Way".into(), body, open: None, boxed: false });
    }

    /// A notice only where notifications go (the tray icon's), never a box
    /// to close: one that's fine to miss (who connected).
    pub fn note(&self, title: String, body: String) {
        let _ = self.questions.send(Question::Tell { title, body, open: None, boxed: false });
    }
}

// The question's buttons (and what each means), in Linux's order.
const ALLOW: i32 = 101;
const TEN: i32 = 102;
const VIEW: i32 = 103;
const DENY: i32 = 104;

/// The question as a task dialog: the person's choice, or No when nobody
/// answers within WAIT seconds (or it's closed). Err when it can't be
/// shown at all.
fn choose(title: &str, body: &str, watch: bool) -> windows::core::Result<Answer> {
    // The question as the heading; the code and who's asking under it.
    let (window, heading, content) = (wide("Periscope Agent"), wide(title), wide(body));
    let footer = wide(&left(WAIT));
    // Someone who may only watch isn't offered View Only, and Allow says
    // what it gives them.
    let labels: Vec<(i32, &str)> = if watch {
        vec![
            (ALLOW, "Allow\nThey can watch this computer, and can't use it."),
            (TEN, "Allow 10 Min\nAnd let them back in without asking for 10 minutes."),
            (DENY, "Deny"),
        ]
    } else {
        vec![
            (ALLOW, "Allow\nThey can see and use this computer."),
            (TEN, "Allow 10 Min\nAnd let them back in without asking for 10 minutes."),
            (VIEW, "View Only\nThey can watch, but not use the mouse, keyboard, files or clipboard."),
            (DENY, "Deny"),
        ]
    };
    let texts: Vec<Vec<u16>> = labels.iter().map(|(_, t)| wide(t)).collect();
    let buttons: Vec<TASKDIALOG_BUTTON> =
        labels.iter().zip(&texts).map(|((id, _), t)| TASKDIALOG_BUTTON { nButtonID: *id, pszButtonText: PCWSTR(t.as_ptr()) }).collect();
    let config = TASKDIALOGCONFIG {
        cbSize: std::mem::size_of::<TASKDIALOGCONFIG>() as u32,
        // Closing it (or Esc) is Deny; the timer counts down to that.
        dwFlags: TDF_ALLOW_DIALOG_CANCELLATION | TDF_CALLBACK_TIMER | TDF_USE_COMMAND_LINKS,
        pszWindowTitle: PCWSTR(window.as_ptr()),
        Anonymous1: TASKDIALOGCONFIG_0 { pszMainIcon: TD_INFORMATION_ICON },
        pszMainInstruction: PCWSTR(heading.as_ptr()),
        pszContent: PCWSTR(content.as_ptr()),
        cButtons: buttons.len() as u32,
        pButtons: buttons.as_ptr(),
        // Enter alone never lets anyone in.
        nDefaultButton: DENY,
        Anonymous2: TASKDIALOGCONFIG_1::default(),
        pszFooter: PCWSTR(footer.as_ptr()),
        pfCallback: Some(on_event),
        ..Default::default()
    };
    let mut pressed = 0i32;
    // SAFETY: everything the config points at lives until it returns.
    unsafe { TaskDialogIndirect(&config, Some(&mut pressed), None, None)? };
    Ok(match pressed {
        ALLOW => Answer::Yes,
        TEN => Answer::TenMinutes,
        VIEW => Answer::ViewOnly,
        _ => Answer::No,
    })
}

/// "Counts as Deny in 45 s".
fn left(secs: u32) -> String {
    format!("Counts as Deny in {secs} s if nobody answers.")
}

thread_local! {
    /// The countdown's text, while the dialog on this thread shows it.
    static FOOTER: std::cell::RefCell<Vec<u16>> = const { std::cell::RefCell::new(Vec::new()) };
}

/// The dialog's events: on top of everything as it opens, and the count
/// down to Deny.
unsafe extern "system" fn on_event(hwnd: HWND, event: TASKDIALOG_NOTIFICATIONS, wparam: WPARAM, _: LPARAM, _: isize) -> HRESULT {
    // SAFETY: the dialog's own window, while it's open.
    unsafe {
        if event == TDN_CREATED {
            let _ = SetWindowPos(hwnd, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
            let _ = SetForegroundWindow(hwnd);
        } else if event == TDN_TIMER {
            // Milliseconds since it opened (the timer isn't reset).
            let gone = (wparam.0 / 1000) as u32;
            if gone >= WAIT {
                SendMessageW(hwnd, TDM_CLICK_BUTTON.0 as u32, Some(WPARAM(DENY as usize)), Some(LPARAM(0)));
            } else {
                // Kept until the next one replaces it: the dialog may hold
                // on to the text it's given.
                let text = FOOTER.with(|f| {
                    let mut f = f.borrow_mut();
                    *f = wide(&left(WAIT - gone));
                    f.as_ptr()
                });
                SendMessageW(hwnd, TDM_SET_ELEMENT_TEXT.0 as u32, Some(WPARAM(TDE_FOOTER.0 as usize)), Some(LPARAM(text as isize)));
            }
        }
    }
    S_OK
}

/// A message box in this process's session: the button pressed, or 0 when
/// it timed out or couldn't be shown (or [wait] is false).
fn message(title: &str, body: &str, style: MESSAGEBOX_STYLE, timeout: u32, wait: bool) -> MESSAGEBOX_RESULT {
    let (t, b) = (wide(title), wide(body));
    let mut response = MESSAGEBOX_RESULT(0);
    // SAFETY: the strings outlive the call; lengths are in bytes, without
    // the ending zero.
    let shown = unsafe {
        WTSSendMessageW(
            Some(WTS_CURRENT_SERVER_HANDLE),
            WTS_CURRENT_SESSION,
            PCWSTR(t.as_ptr()),
            ((t.len() - 1) * 2) as u32,
            PCWSTR(b.as_ptr()),
            ((b.len() - 1) * 2) as u32,
            style | MB_SETFOREGROUND | MB_SYSTEMMODAL,
            timeout,
            &mut response,
            wait,
        )
    };
    if let Err(e) = shown {
        logln!("couldn't ask at the computer: {e}");
        return MESSAGEBOX_RESULT(0);
    }
    response
}
