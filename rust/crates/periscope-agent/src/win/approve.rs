//! Asking whoever is at the computer, on Windows: a Yes/No box on their
//! screen (WTSSendMessage, which waits for the answer with a time limit),
//! on top of whatever they're doing. Nobody answering within a minute is a
//! no.
//!
//! Notices and chat messages are the tray icon's notifications, which a
//! click opens (the chat, for a message); with no tray (a help session in
//! its terminal), a box that needn't be answered.

use std::sync::mpsc::{Receiver, Sender, channel};

use anyhow::Result;
use windows::Win32::System::RemoteDesktop::{WTS_CURRENT_SERVER_HANDLE, WTS_CURRENT_SESSION, WTSSendMessageW};
use windows::Win32::UI::WindowsAndMessaging::{
    IDYES, MB_ICONINFORMATION, MB_ICONQUESTION, MB_OK, MB_SETFOREGROUND, MB_SYSTEMMODAL, MB_YESNO, MESSAGEBOX_RESULT,
    MESSAGEBOX_STYLE,
};
use windows::core::PCWSTR;

use super::wide;
use crate::joining::Answer;

/// How long a question waits for an answer, in seconds.
const WAIT: u32 = 60;

enum Question {
    Ask { title: String, body: String, answer: Sender<Answer> },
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
                    Question::Ask { title, body, answer } => {
                        std::thread::spawn(move || {
                            let yes = message(&title, &body, MB_YESNO | MB_ICONQUESTION, WAIT, true) == IDYES;
                            let _ = answer.send(if yes { Answer::Yes } else { Answer::No });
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
    pub fn ask(&self, title: String, body: String, code: Option<String>) -> Receiver<Answer> {
        let (answer, rx) = channel();
        let body = match code {
            Some(code) => format!("Code: {code}\n\n{body}"),
            None => body,
        };
        let _ = self.questions.send(Question::Ask { title, body, answer });
        rx
    }

    /// A chat message from [from]: a notification that opens the
    /// conversation ([open]) when clicked. There's no reply box in a
    /// Windows notification for a program like this, so replies are typed
    /// in the conversation.
    pub fn chat(&self, from: &str, text: &str, _reply: Box<dyn Fn(String) + Send + Sync>, open: Option<String>) {
        let _ = self.questions.send(Question::Tell { title: format!("Message from {from}"), body: text.to_owned(), open, boxed: true });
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
