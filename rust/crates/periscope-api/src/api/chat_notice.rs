//! A session's chat message as the desktop's own notification, while the
//! app isn't in front (lib/core/platform/chat_alerts.dart; Android has its
//! own, ChatAlerts.kt): who wrote and what, Open, and a reply box where the
//! desktop has one. Linux through the desktop's notification service
//! (org.freedesktop.Notifications, its inline reply on KDE Plasma, Open
//! elsewhere); Windows as a toast with a text box and Send. One per session
//! ([ChatNotice::key]), replaced as more come. Silent: the app plays its own
//! chime, as Play Sound allows.

use std::sync::Mutex;

use crate::frb_generated::StreamSink;

/// What a notification says.
#[derive(Debug, Clone)]
pub struct ChatNotice {
    /// The session's (its saved computer's id): replies and Open come back
    /// with it.
    pub key: String,
    /// Who wrote.
    pub from: String,
    pub text: String,
    /// Messages not yet read in that session, this one included.
    pub unread: u32,
    /// "3 new messages", said once there's more than one.
    pub summary: String,
    /// The reply box's hint ("Reply to Sam").
    pub reply: String,
    pub send: String,
    pub open: String,
}

/// What was done with a notification.
#[derive(Debug, Clone, PartialEq)]
pub enum ChatNoticeEvent {
    /// Open (or the notification itself) was clicked. [token] lets the
    /// window come forward on Wayland (xdg-activation), when given.
    Open { key: String, token: Option<String> },
    /// A reply typed in the notification.
    Reply { key: String, text: String },
}

static SINK: Mutex<Option<StreamSink<ChatNoticeEvent>>> = Mutex::new(None);
static NATIVE: Mutex<Option<fn(ChatNoticeEvent)>> = Mutex::new(None);

fn emit(event: ChatNoticeEvent) {
    if let Some(f) = *NATIVE.lock().unwrap() {
        f(event.clone());
    }
    if let Some(sink) = SINK.lock().unwrap().as_ref() {
        let _ = sink.add(event);
    }
}

/// The same events to a plain function, for examples/chat_notice.rs (the
/// notifications proven on a desktop without the app).
#[flutter_rust_bridge::frb(ignore)]
pub fn chat_notice_listen_native(f: fn(ChatNoticeEvent)) {
    *NATIVE.lock().unwrap() = Some(f);
}

/// Whether this desktop gets chat notifications from here.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_notice_supported() -> bool {
    cfg!(any(target_os = "linux", windows))
}

/// Delivers Open and replies to the app. Called once.
pub fn chat_notice_events(sink: StreamSink<ChatNoticeEvent>) -> anyhow::Result<()> {
    *SINK.lock().unwrap() = Some(sink);
    Ok(())
}

/// Shows [notice], in place of that session's last one.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_notice_show(notice: ChatNotice) {
    platform::send(Command::Show(notice));
}

/// Takes away session [key]'s notification, or every one without a key.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_notice_clear(key: Option<String>) {
    platform::send(Command::Clear(key));
}

#[derive(Debug)]
#[allow(dead_code)]
enum Command {
    Show(ChatNotice),
    Clear(Option<String>),
}

/// The heading and the line: one message says who wrote it over what they
/// said; more say how many over "who: what".
pub(crate) fn lines(n: &ChatNotice) -> (String, String) {
    if n.unread > 1 && !n.summary.is_empty() {
        (n.summary.clone(), format!("{}: {}", n.from, n.text))
    } else {
        (n.from.clone(), n.text.clone())
    }
}

/// Text for XML (a Windows toast) or a notification body that takes markup.
pub(crate) fn escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            // Control characters other than line breaks and tabs aren't
            // allowed in XML at all.
            c if (c as u32) < 0x20 && !matches!(c, '\n' | '\r' | '\t') => {}
            c => out.push(c),
        }
    }
    out
}

/// A Windows toast: the heading and the line, a text box with Send beside
/// it, and Open; silent (the app chimes itself). Clicking the toast is Open.
#[allow(dead_code)]
pub(crate) fn toast_xml(n: &ChatNotice) -> String {
    let (title, body) = lines(n);
    format!(
        concat!(
            r#"<toast launch="open" activationType="foreground">"#,
            r#"<visual><binding template="ToastGeneric"><text hint-maxLines="1">{title}</text><text>{body}</text></binding></visual>"#,
            r#"<actions><input id="reply" type="text" placeHolderContent="{reply}"/>"#,
            r#"<action content="{send}" arguments="reply" hint-inputId="reply" activationType="foreground"/>"#,
            r#"<action content="{open}" arguments="open" activationType="foreground"/></actions>"#,
            r#"<audio silent="true"/></toast>"#
        ),
        title = escape(&title),
        body = escape(&body),
        reply = escape(&n.reply),
        send = escape(&n.send),
        open = escape(&n.open),
    )
}

/// What a toast's activation means: its arguments ("reply", "open", or the
/// toast's own launch "open") and the reply box's text.
#[allow(dead_code)]
pub(crate) fn toast_event(key: &str, arguments: &str, reply: Option<String>) -> Option<ChatNoticeEvent> {
    match arguments {
        "reply" => {
            let text = reply?.trim().to_owned();
            (!text.is_empty()).then(|| ChatNoticeEvent::Reply { key: key.to_owned(), text })
        }
        _ => Some(ChatNoticeEvent::Open { key: key.to_owned(), token: None }),
    }
}

/// The actions a Linux notification offers: the notification itself and
/// Open open the chat; with [inline] (KDE Plasma), a reply box too.
#[allow(dead_code)]
pub(crate) fn linux_actions(n: &ChatNotice, inline: bool) -> Vec<String> {
    let mut actions = vec!["default".to_owned(), n.open.clone()];
    if inline {
        actions.extend(["inline-reply".to_owned(), n.reply.clone()]);
    }
    actions.extend(["open".to_owned(), n.open.clone()]);
    actions
}

#[cfg(target_os = "linux")]
mod platform {
    use std::collections::HashMap;
    use std::sync::Mutex;

    use anyhow::{Context, Result};
    use futures_util::StreamExt;
    use tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel};
    use zbus::zvariant::Value;

    use super::{ChatNotice, ChatNoticeEvent, Command, emit, escape, lines, linux_actions};

    /// The app's id: the desktop entry and the icon an installed app has.
    const APP_ID: &str = "app.periscope.remote";

    static WORKER: Mutex<Option<UnboundedSender<Command>>> = Mutex::new(None);

    /// Hands [command] to the thread that talks to the notification service,
    /// started on first use (again if it stopped, say the bus went away).
    pub(super) fn send(command: Command) {
        let mut worker = WORKER.lock().unwrap();
        let command = match worker.as_ref() {
            Some(w) => match w.send(command) {
                Ok(()) => return,
                Err(e) => e.0,
            },
            // Nothing shown yet, so nothing to clear.
            None if matches!(command, Command::Clear(_)) => return,
            None => command,
        };
        let (tx, rx) = unbounded_channel();
        let _ = tx.send(command);
        *worker = Some(tx);
        std::thread::Builder::new()
            .name("chat-notice".into())
            .spawn(move || {
                let runtime = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
                    Ok(r) => r,
                    Err(e) => return log::warn!("chat notifications: {e}"),
                };
                if let Err(e) = runtime.block_on(run(rx)) {
                    log::warn!("chat notifications: {e:#}");
                }
            })
            .ok();
    }

    /// The bundle's icon beside the app, or the installed one by name.
    fn icon() -> String {
        std::env::current_exe()
            .ok()
            .and_then(|exe| exe.parent().map(|d| d.join("data/app_icon.png")))
            .filter(|p| p.exists())
            .map(|p| format!("file://{}", p.display()))
            .unwrap_or_else(|| APP_ID.to_owned())
    }

    async fn run(mut commands: UnboundedReceiver<Command>) -> Result<()> {
        let conn = zbus::Connection::session().await.context("no session bus")?;
        let proxy = zbus::Proxy::new(
            &conn,
            "org.freedesktop.Notifications",
            "/org/freedesktop/Notifications",
            "org.freedesktop.Notifications",
        )
        .await?;
        let mut replies = proxy.receive_signal("NotificationReplied").await?;
        let mut actions = proxy.receive_signal("ActionInvoked").await?;
        let mut tokens = proxy.receive_signal("ActivationToken").await?;
        let mut closed = proxy.receive_signal("NotificationClosed").await?;
        let icon = icon();
        // Each session's notification, and the token sent before an action.
        let mut shown: HashMap<String, u32> = HashMap::new();
        let mut token: Option<(u32, String)> = None;
        let key_of = |shown: &HashMap<String, u32>, id: u32| shown.iter().find(|(_, v)| **v == id).map(|(k, _)| k.clone());
        loop {
            tokio::select! {
                command = commands.recv() => match command {
                    None => return Ok(()),
                    Some(Command::Show(n)) => {
                        let id = show(&proxy, &icon, shown.get(&n.key).copied().unwrap_or(0), &n).await?;
                        shown.insert(n.key, id);
                    }
                    Some(Command::Clear(key)) => {
                        let gone: Vec<String> = shown.keys().filter(|k| key.as_ref().is_none_or(|key| key == *k)).cloned().collect();
                        for k in gone {
                            if let Some(id) = shown.remove(&k) {
                                let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                            }
                        }
                    }
                },
                Some(m) = replies.next() => {
                    let (id, text): (u32, String) = m.body().deserialize()?;
                    if let Some(key) = key_of(&shown, id) {
                        let text = text.trim().to_owned();
                        if !text.is_empty() {
                            emit(ChatNoticeEvent::Reply { key: key.clone(), text });
                        }
                        // Answered: it goes, as on Android.
                        shown.remove(&key);
                        let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                    }
                }
                Some(m) = tokens.next() => {
                    let (id, t): (u32, String) = m.body().deserialize()?;
                    token = Some((id, t));
                }
                Some(m) = actions.next() => {
                    let (id, action): (u32, String) = m.body().deserialize()?;
                    if let Some(key) = key_of(&shown, id) && (action == "open" || action == "default") {
                        let t = token.take().filter(|(n, _)| *n == id).map(|(_, t)| t);
                        emit(ChatNoticeEvent::Open { key: key.clone(), token: t });
                        shown.remove(&key);
                        let _: Result<(), _> = proxy.call("CloseNotification", &(id,)).await;
                    }
                }
                Some(m) = closed.next() => {
                    let (id, _reason): (u32, u32) = m.body().deserialize()?;
                    shown.retain(|_, v| *v != id);
                }
            }
        }
    }

    async fn show(proxy: &zbus::Proxy<'_>, icon: &str, replaces: u32, n: &ChatNotice) -> Result<u32> {
        let caps: Vec<String> = proxy.call("GetCapabilities", &()).await.unwrap_or_default();
        let inline = caps.iter().any(|c| c == "inline-reply");
        let (title, body) = lines(n);
        let body = if caps.iter().any(|c| c == "body-markup") { escape(&body) } else { body };
        let mut hints: HashMap<&str, Value> = HashMap::new();
        hints.insert("urgency", Value::U8(1));
        hints.insert("category", Value::from("im.received"));
        hints.insert("desktop-entry", Value::from(APP_ID));
        // The app's own chime plays (or not, as Play Sound says).
        hints.insert("suppress-sound", Value::Bool(true));
        hints.insert("x-kde-reply-placeholder-text", Value::from(n.reply.as_str()));
        hints.insert("x-kde-reply-submit-button-text", Value::from(n.send.as_str()));
        let actions = linux_actions(n, inline);
        let id: u32 = proxy
            .call("Notify", &("Periscope", replaces, icon, title.as_str(), body.as_str(), actions, hints, -1i32))
            .await
            .context("the desktop has no notifications")?;
        Ok(id)
    }
}

#[cfg(windows)]
mod platform {
    use std::collections::HashMap;
    use std::sync::Mutex;
    use std::sync::mpsc::{Receiver, Sender, channel};

    use windows::Data::Xml::Dom::XmlDocument;
    use windows::Foundation::{IPropertyValue, TypedEventHandler};
    use windows::UI::Notifications::{ToastActivatedEventArgs, ToastNotification, ToastNotificationManager};
    use windows::Win32::System::Registry::{HKEY, HKEY_CURRENT_USER, KEY_WRITE, REG_OPTION_NON_VOLATILE, REG_SZ, RegCloseKey, RegCreateKeyExW, RegSetValueExW};
    use windows::core::{HSTRING, IInspectable, Interface, PCWSTR};

    use super::{ChatNotice, Command, emit, toast_event, toast_xml};

    /// The app's id for its notifications (Windows lists them under it, in
    /// Settings > Notifications, as "Periscope").
    const APP_ID: &str = "app.periscope.remote";
    const GROUP: &str = "chat";

    static WORKER: Mutex<Option<Sender<Command>>> = Mutex::new(None);

    pub(super) fn send(command: Command) {
        let mut worker = WORKER.lock().unwrap();
        let command = match worker.as_ref() {
            Some(w) => match w.send(command) {
                Ok(()) => return,
                Err(e) => e.0,
            },
            None => command,
        };
        let (tx, rx) = channel();
        let _ = tx.send(command);
        *worker = Some(tx);
        std::thread::Builder::new().name("chat-notice".into()).spawn(move || run(rx)).ok();
    }

    /// An unpackaged app shows toasts under an id it registers for itself:
    /// its name and icon (the bundle's data\app_icon.png), per user.
    fn register() -> windows::core::Result<()> {
        let icon = std::env::current_exe()
            .ok()
            .and_then(|exe| exe.parent().map(|d| d.join("data").join("app_icon.png")))
            .filter(|p| p.exists());
        let path = HSTRING::from(format!("Software\\Classes\\AppUserModelId\\{APP_ID}"));
        let mut key = HKEY::default();
        unsafe {
            RegCreateKeyExW(HKEY_CURRENT_USER, PCWSTR(path.as_ptr()), None, PCWSTR::null(), REG_OPTION_NON_VOLATILE, KEY_WRITE, None, &mut key, None).ok()?;
            let set = |name: &str, value: &str| {
                let name = HSTRING::from(name);
                let wide: Vec<u16> = value.encode_utf16().chain(std::iter::once(0)).collect();
                let bytes = std::slice::from_raw_parts(wide.as_ptr().cast::<u8>(), wide.len() * 2);
                let _ = RegSetValueExW(key, PCWSTR(name.as_ptr()), None, REG_SZ, Some(bytes));
            };
            set("DisplayName", "Periscope");
            if let Some(icon) = icon {
                set("IconUri", &icon.display().to_string());
            }
            let _ = RegCloseKey(key);
        }
        Ok(())
    }

    fn run(commands: Receiver<Command>) {
        unsafe {
            let _ = windows::Win32::System::Com::CoInitializeEx(None, windows::Win32::System::Com::COINIT_MULTITHREADED);
        }
        if let Err(e) = register() {
            log::warn!("chat notifications: couldn't register: {e}");
        }
        let id = HSTRING::from(APP_ID);
        let notifier = match ToastNotificationManager::CreateToastNotifierWithId(&id) {
            Ok(n) => n,
            Err(e) => return log::warn!("chat notifications: {e}"),
        };
        // Kept while shown: a toast's Activated comes through the object.
        let mut shown: HashMap<String, ToastNotification> = HashMap::new();
        while let Ok(command) = commands.recv() {
            match command {
                Command::Show(n) => match toast(&n) {
                    Ok(toast) => {
                        if let Err(e) = notifier.Show(&toast) {
                            log::warn!("chat notifications: {e}");
                        }
                        shown.insert(n.key, toast);
                    }
                    Err(e) => log::warn!("chat notifications: {e}"),
                },
                Command::Clear(key) => {
                    let Ok(history) = ToastNotificationManager::History() else { continue };
                    match key {
                        Some(key) => {
                            let _ = history.RemoveGroupedTagWithId(&tag(&key), &HSTRING::from(GROUP), &id);
                            shown.remove(&key);
                        }
                        None => {
                            let _ = history.RemoveGroupWithId(&HSTRING::from(GROUP), &id);
                            shown.clear();
                        }
                    }
                }
            }
        }
    }

    /// A tag is at most 64 characters.
    fn tag(key: &str) -> HSTRING {
        HSTRING::from(key.chars().take(64).collect::<String>())
    }

    fn toast(n: &ChatNotice) -> windows::core::Result<ToastNotification> {
        let xml = XmlDocument::new()?;
        xml.LoadXml(&HSTRING::from(toast_xml(n)))?;
        let toast = ToastNotification::CreateToastNotification(&xml)?;
        toast.SetTag(&tag(&n.key))?;
        toast.SetGroup(&HSTRING::from(GROUP))?;
        let key = n.key.clone();
        toast.Activated(&TypedEventHandler::<ToastNotification, IInspectable>::new(move |_, args| {
            let Some(args) = args.as_ref() else { return Ok(()) };
            let args: ToastActivatedEventArgs = args.cast()?;
            let arguments = args.Arguments()?.to_string();
            let reply = args
                .UserInput()
                .and_then(|input| input.Lookup(&HSTRING::from("reply")))
                .and_then(|v| v.cast::<IPropertyValue>())
                .and_then(|v| v.GetString())
                .map(|s| s.to_string())
                .ok();
            if let Some(event) = toast_event(&key, &arguments, reply) {
                emit(event);
            }
            Ok(())
        }))?;
        Ok(toast)
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod platform {
    use super::Command;

    pub(super) fn send(_: Command) {}
}

#[cfg(test)]
mod tests {
    use super::*;

    fn notice(unread: u32, text: &str) -> ChatNotice {
        ChatNotice {
            key: "h1".into(),
            from: "Sam".into(),
            text: text.into(),
            unread,
            summary: format!("{unread} new messages"),
            reply: "Reply to Sam".into(),
            send: "Send".into(),
            open: "Open".into(),
        }
    }

    #[test]
    fn one_message_says_who_over_what() {
        assert_eq!(lines(&notice(1, "Which printer?")), ("Sam".into(), "Which printer?".into()));
    }

    #[test]
    fn more_say_how_many_over_who_and_what() {
        assert_eq!(lines(&notice(3, "The one by the door")), ("3 new messages".into(), "Sam: The one by the door".into()));
    }

    #[test]
    fn a_toast_has_a_reply_box_send_and_open_and_is_silent() {
        let xml = toast_xml(&notice(1, "<b>hi</b> & \"bye\"\u{7}"));
        assert!(xml.contains(r#"<text>&lt;b&gt;hi&lt;/b&gt; &amp; &quot;bye&quot;</text>"#), "{xml}");
        assert!(xml.contains(r#"<input id="reply" type="text" placeHolderContent="Reply to Sam"/>"#));
        assert!(xml.contains(r#"<action content="Send" arguments="reply" hint-inputId="reply""#));
        assert!(xml.contains(r#"<action content="Open" arguments="open""#));
        assert!(xml.contains(r#"<toast launch="open""#));
        assert!(xml.contains(r#"<audio silent="true"/>"#));
    }

    #[test]
    fn a_toast_click_opens_and_send_replies_with_the_text() {
        assert_eq!(toast_event("h1", "open", None), Some(ChatNoticeEvent::Open { key: "h1".into(), token: None }));
        assert_eq!(toast_event("h1", "", None), Some(ChatNoticeEvent::Open { key: "h1".into(), token: None }));
        assert_eq!(toast_event("h1", "reply", Some(" On my way \n".into())), Some(ChatNoticeEvent::Reply { key: "h1".into(), text: "On my way".into() }));
        // Send with the box empty sends nothing.
        assert_eq!(toast_event("h1", "reply", Some("  ".into())), None);
        assert_eq!(toast_event("h1", "reply", None), None);
    }

    #[test]
    fn linux_offers_a_reply_box_only_where_the_desktop_has_one() {
        let n = notice(1, "hi");
        assert_eq!(linux_actions(&n, true), ["default", "Open", "inline-reply", "Reply to Sam", "open", "Open"]);
        assert_eq!(linux_actions(&n, false), ["default", "Open", "open", "Open"]);
    }
}
