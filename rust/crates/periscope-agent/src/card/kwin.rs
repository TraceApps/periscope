//! KDE Plasma on Wayland: an app can't place its own window or keep it
//! above others there, but KWin runs scripts. This one finds the chat card
//! (by its app id), keeps it above other windows, out of the task bar and
//! the window switcher, puts it bottom right, and keeps its bottom right
//! corner where it is when it changes size (the card to its pill and back).
//! The window is the card and the clear room for its shadow: the card
//! itself is what sits 16 points from the edges.

use anyhow::{Context as _, Result};

/// The card's app id (Wayland) and class (X11).
pub const APP_ID: &str = "periscope-agent-chat";

const SCRIPT: &str = r#"// Periscope Agent's chat card: bottom right, above other windows.
const MARGIN = 16;
// The shadow's room right of and below the card.
const ROOM_RIGHT = {ROOM_RIGHT}, ROOM_BOTTOM = {ROOM_BOTTOM};
function take(w) {
    if (!w || w.resourceClass != "periscope-agent-chat") return;
    w.keepAbove = true;
    w.skipTaskbar = true;
    w.skipPager = true;
    w.skipSwitcher = true;
    const a = workspace.clientArea(KWin.PlacementArea, w);
    const g = w.frameGeometry;
    let last = {x: a.x + a.width - g.width - MARGIN + ROOM_RIGHT, y: a.y + a.height - g.height - MARGIN + ROOM_BOTTOM, width: g.width, height: g.height};
    w.frameGeometry = last;
    w.frameGeometryChanged.connect(function () {
        const now = w.frameGeometry;
        if (now.width != last.width || now.height != last.height) {
            const right = last.x + last.width, bottom = last.y + last.height;
            last = {x: right - now.width, y: bottom - now.height, width: now.width, height: now.height};
            w.frameGeometry = last;
        } else {
            last = {x: now.x, y: now.y, width: now.width, height: now.height};
        }
    });
}
const added = workspace.windowAdded || workspace.clientAdded;
added.connect(take);
(workspace.windowList ? workspace.windowList() : workspace.clientList()).forEach(take);
"#;

const NAME: &str = "periscope-agent-chat-card";

/// The script, with the room for the card's shadow.
fn script() -> String {
    let [_, _, right, bottom] = super::ui::SHADOW_ROOM;
    SCRIPT.replace("{ROOM_RIGHT}", &right.to_string()).replace("{ROOM_BOTTOM}", &bottom.to_string())
}

/// Whether this is KDE Plasma on Wayland, where the script is needed.
pub fn wanted() -> bool {
    std::env::var_os("WAYLAND_DISPLAY").is_some()
        && std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|d| d.split(':').any(|d| d.eq_ignore_ascii_case("KDE")))
}

/// Loads and runs the script in this session's KWin (again, if an agent
/// before this one loaded it).
pub fn load() -> Result<()> {
    let dir = std::env::var_os("XDG_RUNTIME_DIR").map(std::path::PathBuf::from).unwrap_or_else(std::env::temp_dir);
    let path = dir.join(format!("{NAME}.js"));
    std::fs::write(&path, script()).context("couldn't write KWin's script")?;
    let path = path.display().to_string();
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build()?;
    runtime.block_on(async move {
        let conn = tokio::time::timeout(std::time::Duration::from_secs(5), zbus::Connection::session()).await.context("no session bus")??;
        let call = |path: String, iface: &'static str, method: &'static str, body: Vec<String>| {
            let conn = conn.clone();
            async move {
                let reply = match body.len() {
                    0 => conn.call_method(Some("org.kde.KWin"), path.as_str(), Some(iface), method, &()).await,
                    1 => conn.call_method(Some("org.kde.KWin"), path.as_str(), Some(iface), method, &(body[0].as_str(),)).await,
                    _ => conn.call_method(Some("org.kde.KWin"), path.as_str(), Some(iface), method, &(body[0].as_str(), body[1].as_str())).await,
                };
                reply.with_context(|| format!("KWin's {method}"))
            }
        };
        let loaded: bool = call("/Scripting".into(), "org.kde.kwin.Scripting", "isScriptLoaded", vec![NAME.into()]).await?.body().deserialize()?;
        if loaded {
            call("/Scripting".into(), "org.kde.kwin.Scripting", "unloadScript", vec![NAME.into()]).await?;
        }
        let id: i32 = call("/Scripting".into(), "org.kde.kwin.Scripting", "loadScript", vec![path, NAME.into()]).await?.body().deserialize()?;
        if id < 0 {
            anyhow::bail!("KWin didn't take the script");
        }
        // Plasma 6 names the object without its slash; 5 with.
        if call(format!("/Scripting/Script{id}"), "org.kde.kwin.Script", "run", vec![]).await.is_err() {
            call(format!("/{id}"), "org.kde.kwin.Script", "run", vec![]).await?;
        }
        Ok(())
    })
}
