//! The tray icon: who's connected, the settings, a one-time code, and
//! quitting. Tucked away while nobody is connected; out in the open while
//! someone is, so it's plain when this screen is being watched.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use ksni::TrayMethods as _;
use ksni::menu::{MenuItem, StandardItem};

use crate::access::{Access, ONE_TIME_FOR};
use crate::approve::Approvals;
use crate::settings::Status;

struct Tray {
    status: Status,
    url: String,
    approvals: Option<Approvals>,
}

impl ksni::Tray for Tray {
    fn id(&self) -> String {
        "periscope-agent".into()
    }

    fn title(&self) -> String {
        "Periscope Agent".into()
    }

    fn icon_name(&self) -> String {
        if self.status.viewer.is_some() {
            "periscope-agent-active".into()
        } else {
            "periscope-agent".into()
        }
    }

    fn status(&self) -> ksni::Status {
        if self.status.viewer.is_some() {
            ksni::Status::Active
        } else {
            ksni::Status::Passive
        }
    }

    fn tool_tip(&self) -> ksni::ToolTip {
        ksni::ToolTip {
            title: "Periscope Agent".into(),
            description: self.line(),
            ..Default::default()
        }
    }

    fn activate(&mut self, _x: i32, _y: i32) {
        open(&self.url);
    }

    fn menu(&self) -> Vec<MenuItem<Self>> {
        vec![
            StandardItem {
                label: self.line(),
                enabled: false,
                ..Default::default()
            }
            .into(),
            MenuItem::Separator,
            StandardItem {
                label: "Settings…".into(),
                icon_name: "configure".into(),
                activate: Box::new(|t: &mut Self| open(&t.url)),
                ..Default::default()
            }
            .into(),
            StandardItem {
                label: "One-Time Code…".into(),
                icon_name: "password-show-on".into(),
                activate: Box::new(|t: &mut Self| {
                    let mut access = Access::load();
                    let code = access.new_one_time();
                    if access.save().is_ok()
                        && let Some(a) = &t.approvals
                    {
                        a.tell(
                            format!("One-Time Code: {code}"),
                            format!(
                                "It lets one connection in, within {} minutes. \
                                 Read it to whoever is connecting.",
                                ONE_TIME_FOR.as_secs() / 60
                            ),
                        );
                    }
                }),
                ..Default::default()
            }
            .into(),
            MenuItem::Separator,
            StandardItem {
                label: "Quit".into(),
                icon_name: "application-exit".into(),
                activate: Box::new(|_: &mut Self| std::process::exit(0)),
                ..Default::default()
            }
            .into(),
        ]
    }
}

impl Tray {
    fn line(&self) -> String {
        match &self.status.viewer {
            Some(name) => format!("{name} is connected"),
            None => "Nobody is connected".into(),
        }
    }
}

/// Opens [url] in the desktop's browser.
fn open(url: &str) {
    let _ = std::process::Command::new("xdg-open")
        .arg(url)
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
}

/// The tray's icons, drawn in the panel's own colour (Plasma recolours the
/// ColorScheme-Text class), and with a green dot while someone's watching.
const ICONS: [(&str, &str); 2] = [
    ("periscope-agent", include_str!("../icons/periscope-agent.svg")),
    ("periscope-agent-active", include_str!("../icons/periscope-agent-active.svg")),
];

/// Puts the icons where every desktop looks for an app's own: the user's
/// hicolor theme.
fn install_icons() {
    let dir = std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
        .join(".local/share/icons/hicolor/scalable/apps");
    if std::fs::create_dir_all(&dir).is_err() {
        return;
    }
    for (name, svg) in ICONS {
        let path = dir.join(format!("{name}.svg"));
        if std::fs::read_to_string(&path).ok().as_deref() != Some(svg) {
            let _ = std::fs::write(path, svg);
        }
    }
}

/// Starts the tray icon, following [status] as it changes.
pub fn start(status: Arc<Mutex<Status>>, url: String, approvals: Option<Approvals>) {
    install_icons();
    let _ = std::thread::Builder::new().name("tray".into()).spawn(move || {
        let runtime = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
            Ok(r) => r,
            Err(e) => return eprintln!("no tray icon: {e}"),
        };
        runtime.block_on(async move {
            let tray = Tray {
                status: status.lock().unwrap().clone(),
                url,
                approvals,
            };
            let handle = match tray.spawn().await {
                Ok(h) => h,
                Err(e) => return eprintln!("no tray icon: {e}"),
            };
            let mut shown = status.lock().unwrap().clone();
            loop {
                tokio::time::sleep(Duration::from_millis(500)).await;
                let now = status.lock().unwrap().clone();
                if now != shown {
                    shown = now.clone();
                    handle.update(|t| t.status = now).await;
                }
            }
        });
    });
}
