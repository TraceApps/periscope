//! A chat notification on this desktop, without the app: shows one (or more,
//! counted) and prints what's done with it (Open, a reply), for proving
//! api/chat_notice.rs where the app can't easily be driven (the Windows VM).
//! cargo run --example chat_notice -- [FROM] [TEXT] [COUNT] [SECONDS]
use std::time::Duration;

use periscope_api::api::chat_notice::{ChatNotice, ChatNoticeEvent, chat_notice_clear, chat_notice_listen_native, chat_notice_show};

fn heard(event: ChatNoticeEvent) {
    println!("{event:?}");
    if let Ok(path) = std::env::var("CHAT_NOTICE_LOG") {
        use std::io::Write;
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(f, "{event:?}");
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let from = args.first().cloned().unwrap_or_else(|| "Jodie Rivera".into());
    let text = args.get(1).cloned().unwrap_or_else(|| "Which printer?".into());
    let count: u32 = args.get(2).and_then(|n| n.parse().ok()).unwrap_or(1);
    let seconds: u64 = args.get(3).and_then(|n| n.parse().ok()).unwrap_or(120);
    chat_notice_listen_native(heard);
    for unread in 1..=count {
        chat_notice_show(ChatNotice {
            key: "rig".into(),
            from: from.clone(),
            text: if unread == count { text.clone() } else { format!("Message {unread}") },
            unread,
            summary: format!("{unread} new messages"),
            reply: format!("Reply to {from}"),
            send: "Send".into(),
            open: "Open".into(),
        });
        std::thread::sleep(Duration::from_millis(700));
    }
    println!("shown");
    std::thread::sleep(Duration::from_secs(seconds));
    chat_notice_clear(Some("rig".into()));
    std::thread::sleep(Duration::from_millis(500));
}
