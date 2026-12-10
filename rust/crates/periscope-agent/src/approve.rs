//! Asking whoever is at the computer: a desktop notification with Allow and
//! Deny, through the freedesktop notification service that KDE, GNOME and
//! the rest provide. Nobody answering within a minute is a no.
//!
//! Chat messages come the same way where the chat card (crate::card) can't
//! be seen: with a reply box in the notification where the desktop has one
//! (KDE Plasma's inline reply), and Open for the conversation.

use std::collections::HashMap;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::Duration;

/// Periscope's own mark in brass (tray::install_icons puts it in the
/// person's icon theme), where it named a theme icon that most desktops
/// (KDE's Breeze among them) don't have.
const ICON: &str = "periscope-agent-notify";

use anyhow::{Context, Result};
use futures_util::StreamExt as _;
use zbus::zvariant::Value;

use crate::joining::Answer;

/// How long a question waits for an answer.
const WAIT: Duration = Duration::from_secs(60);

struct Question {
    title: String,
    body: String,
    /// A code to check, shown first and in bold where the desktop can.
    code: Option<String>,
    /// None for a notice with nothing to answer.
    answer: Option<Sender<Answer>>,
    /// A chat message, to reply to.
    chat: Option<ChatNote>,
    /// How long a notice stays up (a question waits for its answer instead).
    stays: Duration,
    /// Files on their way: a Stop in it, for all of them.
    files: bool,
    /// A question about someone who may only watch: no View Only choice
    /// (it's all they'd get).
    watch: bool,
}

/// How long an ordinary notice stays on screen. Critical notifications
/// ignore their timeout in KDE and stay until closed, so notices aren't.
const NOTICE: Duration = Duration::from_secs(10);

/// A chat message shown at the computer: a reply typed in its notification
/// goes to [reply]; Open opens the chat card, or [open] (the chat page)
/// where there's none.
struct ChatNote {
    reply: Box<dyn Fn(String) + Send + Sync>,
    open: Option<String>,
}

/// The last chat message's notification, replaced by the next, so they
/// don't pile up (the next counts them: "3 new messages").
static LAST_CHAT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
/// The same for files on their way.
static LAST_FILES: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);

/// Where questions go; each is answered on its own receiver.
#[derive(Clone)]
pub struct Approvals {
    questions: tokio::sync::mpsc::UnboundedSender<Question>,
}

impl Approvals {
    pub fn start() -> Result<Self> {
        let (questions, mut rx) = tokio::sync::mpsc::unbounded_channel::<Question>();
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        std::thread::Builder::new()
            .name("approvals".into())
            .spawn(move || {
                runtime.block_on(async move {
                    // A session bus that never answers is no session to ask in.
                    let connected = tokio::time::timeout(std::time::Duration::from_secs(10), zbus::Connection::session())
                        .await
                        .unwrap_or_else(|_| Err(zbus::Error::Failure("the session bus didn't answer".into())));
                    let conn = match connected {
                        Ok(c) => c,
                        Err(e) => {
                            logln!("no desktop session to ask in: {e}");
                            // Every question is a no.
                            while let Some(q) = rx.recv().await {
                                if let Some(a) = q.answer {
                                    let _ = a.send(Answer::No);
                                }
                            }
                            return;
                        }
                    };
                    while let Some(q) = rx.recv().await {
                        let conn = conn.clone();
                        tokio::spawn(async move {
                            if q.files {
                                if let Err(e) = files(&conn, &q.title, &q.body).await {
                                    logln!("couldn't tell of files on their way: {e:#}");
                                }
                                return;
                            }
                            if let Some(note) = q.chat {
                                if let Err(e) = chat(&conn, &q.title, &q.body, note).await {
                                    logln!("couldn't show a chat message: {e:#}");
                                }
                                return;
                            }
                            let Some(answer) = q.answer else {
                                if let Err(e) = tell(&conn, &q.title, &q.body, q.stays).await {
                                    logln!("couldn't tell the computer: {e:#}");
                                }
                                return;
                            };
                            let body = with_code(&conn, &q.body, q.code.as_deref()).await;
                            let said = ask(&conn, &q.title, &body, q.watch).await.unwrap_or_else(|e| {
                                logln!("couldn't ask at the computer: {e:#}");
                                Answer::No
                            });
                            let _ = answer.send(said);
                        });
                    }
                });
            })?;
        Ok(Self { questions })
    }

    /// Asks, with a [code] to check against the other end's: the answer
    /// arrives on the receiver (No for no answer).
    pub fn ask(&self, title: String, body: String, code: Option<String>, watch: bool) -> Receiver<Answer> {
        let (answer, rx) = channel();
        let _ = self.questions.send(Question {
            title,
            body,
            code,
            answer: Some(answer),
            chat: None,
            stays: WAIT,
            files: false,
            watch,
        });
        rx
    }

    /// Chat messages at the computer ([title] and [body] from
    /// chat::State::note): a reply typed in the notification goes to
    /// [reply]; its Open opens the chat card, or [open] where there's none.
    pub fn chat(&self, title: String, body: String, reply: Box<dyn Fn(String) + Send + Sync>, open: Option<String>) {
        let _ = self.questions.send(Question {
            title,
            body,
            code: None,
            answer: None,
            chat: Some(ChatNote { reply, open }),
            stays: NOTICE,
            files: false,
            watch: false,
        });
    }

    /// Shows a notice at the computer for a few seconds.
    pub fn tell(&self, title: String, body: String) {
        self.tell_for(title, body, NOTICE);
    }

    /// A notice that's fine to miss (who connected): a notification, as
    /// every notice is here.
    pub fn note(&self, title: String, body: String) {
        self.tell(title, body);
    }

    /// Shows a notice that stays [stays] (a code to type, say).
    pub fn tell_for(&self, title: String, body: String, stays: Duration) {
        let _ = self.questions.send(Question {
            title,
            body,
            code: None,
            answer: None,
            chat: None,
            stays,
            files: false,
            watch: false,
        });
    }

    /// Files started on their way ([body] says which): with a Stop that
    /// stops them all (each has its own in the tray's menu).
    pub fn files(&self, body: String, _several: bool) {
        let _ = self.questions.send(Question {
            title: "Files on Their Way".into(),
            body,
            code: None,
            answer: None,
            chat: None,
            stays: NOTICE,
            files: true,
            watch: false,
        });
    }
}

/// [body] with [code] on a line of its own before it: in bold where the
/// desktop's notifications take markup (KDE's do), plain where not.
async fn with_code(conn: &zbus::Connection, body: &str, code: Option<&str>) -> String {
    let Some(code) = code else { return body.to_owned() };
    let markup = async {
        let proxy = zbus::Proxy::new(
            conn,
            "org.freedesktop.Notifications",
            "/org/freedesktop/Notifications",
            "org.freedesktop.Notifications",
        )
        .await
        .ok()?;
        let caps: Vec<String> = proxy.call("GetCapabilities", &()).await.ok()?;
        Some(caps.iter().any(|c| c == "body-markup"))
    }
    .await
    .unwrap_or(false);
    if markup {
        let escape = |s: &str| s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;");
        format!("<b>Code {}</b>\n{}", escape(code), escape(body))
    } else {
        format!("Code {code}\n{body}")
    }
}

async fn tell(conn: &zbus::Connection, title: &str, body: &str, stays: Duration) -> Result<()> {
    let proxy = zbus::Proxy::new(
        conn,
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
    )
    .await?;
    let mut hints: HashMap<&str, Value> = HashMap::new();
    // Normal, not critical: the desktop then lets it go by itself.
    hints.insert("urgency", Value::U8(1));
    let _: u32 = proxy
        .call(
            "Notify",
            &(
                "Periscope Agent",
                0u32,
                ICON,
                title,
                body,
                Vec::<&str>::new(),
                hints,
                stays.as_millis() as i32,
            ),
        )
        .await
        .context("the desktop has no notifications")?;
    Ok(())
}

/// Files on their way as a notification, in place of the last one, with
/// Stop; listened to until it's closed, or for ten minutes.
async fn files(conn: &zbus::Connection, title: &str, body: &str) -> Result<()> {
    use std::sync::atomic::Ordering;
    let proxy = zbus::Proxy::new(
        conn,
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
    )
    .await?;
    let mut actions = proxy.receive_signal("ActionInvoked").await?;
    let mut closed = proxy.receive_signal("NotificationClosed").await?;
    let mut hints: HashMap<&str, Value> = HashMap::new();
    hints.insert("urgency", Value::U8(1));
    let id: u32 = proxy
        .call(
            "Notify",
            &(
                "Periscope Agent",
                LAST_FILES.load(Ordering::Relaxed),
                ICON,
                title,
                body,
                vec!["stop", "Stop"],
                hints,
                NOTICE.as_millis() as i32,
            ),
        )
        .await
        .context("the desktop has no notifications")?;
    LAST_FILES.store(id, Ordering::Relaxed);
    let deadline = tokio::time::sleep(Duration::from_secs(600));
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            Some(m) = actions.next() => {
                let (n, key): (u32, String) = m.body().deserialize()?;
                if n == id && key == "stop" {
                    logln!("files on their way stopped at the computer");
                    crate::files::stop_all();
                    return Ok(());
                }
            }
            Some(m) = closed.next() => {
                let (n, _reason): (u32, u32) = m.body().deserialize()?;
                if n == id {
                    return Ok(());
                }
            }
            () = &mut deadline => return Ok(()),
        }
    }
}

/// A chat message as a notification, in place of the last one (which it
/// counts): a reply box in it where the desktop has one, and Open for the
/// conversation. Listened to until it's closed, or for ten minutes.
async fn chat(conn: &zbus::Connection, title: &str, body: &str, note: ChatNote) -> Result<()> {
    use std::sync::atomic::Ordering;
    let proxy = zbus::Proxy::new(
        conn,
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
    )
    .await?;
    let caps: Vec<String> = proxy.call("GetCapabilities", &()).await.unwrap_or_default();
    let inline = caps.iter().any(|c| c == "inline-reply");
    let mut replies = proxy.receive_signal("NotificationReplied").await?;
    let mut actions = proxy.receive_signal("ActionInvoked").await?;
    let mut closed = proxy.receive_signal("NotificationClosed").await?;
    let mut hints: HashMap<&str, Value> = HashMap::new();
    hints.insert("urgency", Value::U8(1));
    hints.insert("x-kde-reply-placeholder-text", Value::from("Reply"));
    hints.insert("x-kde-reply-submit-button-text", Value::from("Send"));
    let mut buttons = Vec::new();
    if inline {
        buttons.extend(["inline-reply", "Reply"]);
    }
    buttons.extend(["open", "Open"]);
    let markup = caps.iter().any(|c| c == "body-markup");
    let body = if markup {
        body.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;")
    } else {
        body.to_owned()
    };
    let id: u32 = proxy
        .call(
            "Notify",
            &(
                "Periscope Agent",
                LAST_CHAT.load(Ordering::Relaxed),
                "dialog-messages",
                title,
                body,
                buttons,
                hints,
                -1i32,
            ),
        )
        .await
        .context("the desktop has no notifications")?;
    LAST_CHAT.store(id, Ordering::Relaxed);
    let deadline = tokio::time::sleep(Duration::from_secs(600));
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            Some(m) = replies.next() => {
                let (n, text): (u32, String) = m.body().deserialize()?;
                if n == id {
                    (note.reply)(text);
                    return Ok(());
                }
            }
            Some(m) = actions.next() => {
                let (n, key): (u32, String) = m.body().deserialize()?;
                if n == id && key == "open" {
                    if !crate::card::open()
                        && let Some(url) = &note.open
                    {
                        crate::tray::open(url);
                    }
                    return Ok(());
                }
            }
            Some(m) = closed.next() => {
                let (n, _reason): (u32, u32) = m.body().deserialize()?;
                if n == id {
                    return Ok(());
                }
            }
            () = &mut deadline => return Ok(()),
        }
    }
}

/// The choices under a question: View Only is left out for someone who
/// may only watch anyway.
fn choices(watch: bool) -> Vec<&'static str> {
    if watch {
        vec!["allow", "Allow", "ten", "Allow 10 Min", "deny", "Deny"]
    } else {
        vec!["allow", "Allow", "ten", "Allow 10 Min", "view", "View Only", "deny", "Deny"]
    }
}

async fn ask(conn: &zbus::Connection, title: &str, body: &str, watch: bool) -> Result<Answer> {
    let proxy = zbus::Proxy::new(
        conn,
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
    )
    .await?;
    let mut actions = proxy.receive_signal("ActionInvoked").await?;
    let mut closed = proxy.receive_signal("NotificationClosed").await?;
    let mut hints: HashMap<&str, Value> = HashMap::new();
    // Stays until answered, over whatever else is on screen.
    hints.insert("urgency", Value::U8(2));
    hints.insert("resident", Value::Bool(true));
    let id: u32 = proxy
        .call(
            "Notify",
            &(
                "Periscope Agent",
                0u32,
                ICON,
                title,
                body,
                choices(watch),
                hints,
                0i32,
            ),
        )
        .await
        .context("the desktop has no notifications")?;
    let deadline = tokio::time::sleep(WAIT);
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            Some(m) = actions.next() => {
                let (n, key): (u32, String) = m.body().deserialize()?;
                if n == id {
                    let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                    return Ok(match key.as_str() {
                        "allow" => Answer::Yes,
                        "ten" => Answer::TenMinutes,
                        "view" => Answer::ViewOnly,
                        _ => Answer::No,
                    });
                }
            }
            Some(m) = closed.next() => {
                let (n, _reason): (u32, u32) = m.body().deserialize()?;
                if n == id {
                    return Ok(Answer::No);
                }
            }
            () = &mut deadline => {
                let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                return Ok(Answer::No);
            }
        }
    }
}
