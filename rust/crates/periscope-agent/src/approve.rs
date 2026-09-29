//! Asking whoever is at the computer: a desktop notification with Allow and
//! Deny, through the freedesktop notification service that KDE, GNOME and
//! the rest provide. Nobody answering within a minute is a no.

use std::collections::HashMap;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::Duration;

use anyhow::{Context, Result};
use futures_util::StreamExt as _;
use zbus::zvariant::Value;

/// How long a question waits for an answer.
const WAIT: Duration = Duration::from_secs(60);

struct Question {
    title: String,
    body: String,
    /// None for a notice with nothing to answer.
    answer: Option<Sender<bool>>,
}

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
                    let conn = match zbus::Connection::session().await {
                        Ok(c) => c,
                        Err(e) => {
                            eprintln!("no desktop session to ask in: {e}");
                            // Every question is a no.
                            while let Some(q) = rx.recv().await {
                                if let Some(a) = q.answer {
                                    let _ = a.send(false);
                                }
                            }
                            return;
                        }
                    };
                    while let Some(q) = rx.recv().await {
                        let conn = conn.clone();
                        tokio::spawn(async move {
                            let Some(answer) = q.answer else {
                                if let Err(e) = tell(&conn, &q.title, &q.body).await {
                                    eprintln!("couldn't tell the computer: {e:#}");
                                }
                                return;
                            };
                            let yes = ask(&conn, &q.title, &q.body).await.unwrap_or_else(|e| {
                                eprintln!("couldn't ask at the computer: {e:#}");
                                false
                            });
                            let _ = answer.send(yes);
                        });
                    }
                });
            })?;
        Ok(Self { questions })
    }

    /// Asks; the answer arrives on the receiver (false for no answer).
    pub fn ask(&self, title: String, body: String) -> Receiver<bool> {
        let (answer, rx) = channel();
        let _ = self.questions.send(Question {
            title,
            body,
            answer: Some(answer),
        });
        rx
    }

    /// Shows a notice at the computer, for [WAIT].
    pub fn tell(&self, title: String, body: String) {
        let _ = self.questions.send(Question {
            title,
            body,
            answer: None,
        });
    }
}

async fn tell(conn: &zbus::Connection, title: &str, body: &str) -> Result<()> {
    let proxy = zbus::Proxy::new(
        conn,
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications",
    )
    .await?;
    let mut hints: HashMap<&str, Value> = HashMap::new();
    hints.insert("urgency", Value::U8(2));
    let _: u32 = proxy
        .call(
            "Notify",
            &(
                "Periscope Agent",
                0u32,
                "preferences-desktop-remote-desktop",
                title,
                body,
                Vec::<&str>::new(),
                hints,
                WAIT.as_millis() as i32,
            ),
        )
        .await
        .context("the desktop has no notifications")?;
    Ok(())
}

async fn ask(conn: &zbus::Connection, title: &str, body: &str) -> Result<bool> {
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
                "preferences-desktop-remote-desktop",
                title,
                body,
                vec!["allow", "Allow", "deny", "Deny"],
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
                    return Ok(key == "allow");
                }
            }
            Some(m) = closed.next() => {
                let (n, _reason): (u32, u32) = m.body().deserialize()?;
                if n == id {
                    return Ok(false);
                }
            }
            () = &mut deadline => {
                let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                return Ok(false);
            }
        }
    }
}
