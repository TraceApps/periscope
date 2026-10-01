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

    // Also as pixels, for panels that don't find the named icon (or were
    // started before it was put in place): teal, which reads on dark and
    // light panels alike, as the named one does after Plasma recolors it.
    fn icon_pixmap(&self) -> Vec<ksni::Icon> {
        let active = self.status.viewer.is_some();
        PIXMAPS
            .iter()
            .filter(|(is_active, ..)| *is_active == active)
            .map(|(_, size, data)| ksni::Icon {
                width: *size,
                height: *size,
                data: data.to_vec(),
            })
            .collect()
    }

    // Where the named icons are (install_icons), for panels that look only
    // in the places they're told.
    fn icon_theme_path(&self) -> String {
        std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
            .join(".local/share/icons")
            .display()
            .to_string()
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
            // Someone's connected: a word with them.
            StandardItem {
                label: "Chat…".into(),
                icon_name: "dialog-messages".into(),
                visible: self.status.viewer.is_some(),
                activate: Box::new(|t: &mut Self| open(&format!("{}#chat", t.url))),
                ..Default::default()
            }
            .into(),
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
            StandardItem {
                label: "Uninstall…".into(),
                icon_name: "edit-delete".into(),
                activate: Box::new(|t: &mut Self| open(&format!("{}#uninstall", t.url))),
                ..Default::default()
            }
            .into(),
            MenuItem::Separator,
            StandardItem {
                label: "Quit".into(),
                icon_name: "application-exit".into(),
                activate: Box::new(|t: &mut Self| {
                    // Said, so nobody wonders why it can't be reached.
                    if let Some(a) = &t.approvals {
                        a.tell(
                            "Periscope Agent Is Off".into(),
                            "Nobody can connect to this computer until it's on again. Start Periscope Agent from \
                             your app menu, or it starts when you next log in."
                                .into(),
                        );
                        std::thread::sleep(Duration::from_millis(400));
                    }
                    std::process::exit(0)
                }),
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
pub(crate) fn open(url: &str) {
    let _ = std::process::Command::new("xdg-open")
        .arg(url)
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
}

/// The tray's icons, drawn in the panel's own color where Plasma recolors
/// the ColorScheme-Text class, and teal where it doesn't (a dark default
/// was invisible on a dark panel), with a green dot while someone's
/// watching.
const ICONS: [(&str, &str); 2] = [
    ("periscope-agent", include_str!("../icons/periscope-agent.svg")),
    ("periscope-agent-active", include_str!("../icons/periscope-agent-active.svg")),
];

/// The icons as pixels (ARGB, from icons/*.svg in teal, see icons/pixmaps):
/// whether it's the someone's-connected one, its size, its pixels.
const PIXMAPS: [(bool, i32, &[u8]); 6] = [
    (false, 22, include_bytes!("../icons/pixmaps/periscope-agent-22.argb")),
    (false, 44, include_bytes!("../icons/pixmaps/periscope-agent-44.argb")),
    (false, 64, include_bytes!("../icons/pixmaps/periscope-agent-64.argb")),
    (true, 22, include_bytes!("../icons/pixmaps/periscope-agent-active-22.argb")),
    (true, 44, include_bytes!("../icons/pixmaps/periscope-agent-active-44.argb")),
    (true, 64, include_bytes!("../icons/pixmaps/periscope-agent-active-64.argb")),
];

/// Puts the icons where every desktop looks for an app's own: the user's
/// hicolor theme.
pub fn install_icons() {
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

/// The icons [install_icons] put down, gone (uninstalling).
pub fn remove_icons() {
    let dir = std::path::PathBuf::from(std::env::var("HOME").unwrap_or_default())
        .join(".local/share/icons/hicolor/scalable/apps");
    for (name, _) in ICONS {
        let _ = std::fs::remove_file(dir.join(format!("{name}.svg")));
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
