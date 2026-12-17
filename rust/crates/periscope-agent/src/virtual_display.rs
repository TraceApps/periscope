//! A display that isn't there: a monitor KDE makes for as long as the
//! viewer wants it, at the viewer's size and refresh rate, so a phone or a
//! laptop gets a desktop shaped like its own screen (and a game its whole
//! screen) rather than a squeezed copy of the computer's monitors.
//!
//! It's KWin's own screencast protocol (zkde_screencast_unstable_v1), as
//! KDE's remote desktop (krdp) uses: the portal's virtual screen is always
//! 1920x1080. KWin lets only programs it's been told of use it, and those
//! are the ones whose app menu entry names it (X-KDE-Wayland-Interfaces,
//! see [crate::launcher]), matched by the program's path. The pointer on it
//! goes through KWin's input protocol (org_kde_kwin_fake_input), where the
//! desktop's portal can't reach a screen it didn't share.
//!
//! It's made at the screen's own pixels, as a monitor is, long side across,
//! and then set up with kscreen-doctor, as display settings would: its
//! scale (KWin makes it at 1x), a mode for a refresh rate over 60, and
//! turned to stand upright for a phone held that way. KWin remembers each
//! of those from the last time, so all three are set every time.
//!
//! While it's what the viewer is looking at, it's the primary display, as
//! game streaming hosts make theirs: games, Steam and new windows open on
//! the primary display, not beside whatever launched them. The monitor that
//! was primary is again when the viewer looks elsewhere or leaves.
//!
//! A phone turned asks for the other shape: the display turns, as a monitor
//! turned on its side would, and its windows stay on it.
//!
//! It goes when it's dropped, and KWin moves its windows to the monitors.

use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::Arc;
use std::time::Duration;

use anyhow::{Context, Result, bail};
use wayland_client::protocol::{wl_output, wl_registry};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy as _, QueueHandle};
use wayland_protocols::xdg::xdg_output::zv1::client::{zxdg_output_manager_v1, zxdg_output_v1};
use wayland_protocols_plasma::fake_input::client::org_kde_kwin_fake_input::OrgKdeKwinFakeInput;
use wayland_protocols_plasma::screencast::v1::client::{
    zkde_screencast_stream_unstable_v1 as stream, zkde_screencast_unstable_v1::ZkdeScreencastUnstableV1,
};

use crate::capture::{CursorSlot, Latest, Monitor};

/// What KWin calls it: its outputs are named "Virtual-" and this.
const NAME: &str = "Periscope";

/// The pointer's image beside the picture, as the monitors' is.
const POINTER_METADATA: u32 = 4;

/// Whether a virtual display can be made here: a KDE desktop that lets
/// this program use its screencast and input protocols.
pub fn available() -> bool {
    let Ok(conn) = Connection::connect_to_env() else { return false };
    let mut queue = conn.new_event_queue();
    let mut state = State::default();
    conn.display().get_registry(&queue.handle(), ());
    queue.roundtrip(&mut state).is_ok() && state.screencast.is_some() && state.fake_input.is_some()
}

/// A display for a screen: its mode (the screen's own pixels, long side
/// across), its scale, and whether it stands upright (a phone held so).
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Shape {
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub upright: bool,
}

/// The display for a screen [width] x [height] pixels at [scale] (its
/// device pixel ratio): its own pixels, shown at the scale its own apps
/// are, but never a desktop smaller than 1280x720, where apps wouldn't fit.
/// Scales go in quarters, as display settings offer them. Widths are a
/// multiple of 8 and heights even, as the desktop's modes and video
/// encoders take them.
pub fn shape_for(width: u32, height: u32, scale: f64) -> Shape {
    let (w, h) = (width.max(640), height.max(480));
    let (long, short) = (w.max(h), w.min(h));
    let fits = scale.min(f64::from(long) / 1280.0).min(f64::from(short) / 720.0);
    Shape {
        width: long / 8 * 8,
        height: short / 2 * 2,
        scale: ((fits * 4.0).floor() / 4.0).max(1.0),
        upright: h > w,
    }
}

/// A virtual display, while it's kept.
pub struct VirtualDisplay {
    /// It as a monitor: its PipeWire node, where it sits on the desktop and
    /// its size there (logical pixels), and its frames.
    pub monitor: Monitor,
    /// The size asked for (the viewer's pixels) and the rate.
    pub asked: (u32, u32, u32),
    /// Its mode, scale and way up: a screen turned is the same display
    /// turned.
    shape: Shape,
    rate: u32,
    /// Whether it's been made the primary display (None: not yet said;
    /// the desktop may have remembered it as that from before).
    primary: Option<bool>,
    /// The viewer it was made for (its fingerprint): another viewer gets
    /// one of its own.
    pub owner: String,
    commands: Option<Sender<Command>>,
    /// The thread keeping it, which takes it away when it ends.
    thread: Option<std::thread::JoinHandle<()>>,
    quit: Option<pipewire::channel::Sender<()>>,
}

enum Command {
    /// The pointer to here on the desktop (logical pixels).
    Pointer(f64, f64),
    /// Where it is on the desktop now, and its size there.
    Place(Sender<Result<Named>>),
    /// It's what the viewer's looking at, or not: the primary display then
    /// (see [VirtualDisplay::set_primary]). Done there, in turn, as it
    /// takes kscreen-doctor a moment.
    Primary(bool),
}

impl VirtualDisplay {
    /// Makes one for a screen [width] x [height] pixels at [scale], shown
    /// [rate] times a second; its pointer goes to [cursor].
    pub fn new(screen_width: u32, screen_height: u32, scale: f64, rate: u32, cursor: Arc<CursorSlot>) -> Result<Self> {
        let shape = shape_for(screen_width, screen_height, scale);
        let (made_tx, made_rx) = channel::<Result<(u32, Named)>>();
        let (commands, commands_rx) = channel();
        let (w, h) = (shape.width, shape.height);
        let thread = std::thread::Builder::new()
            .name("virtual display".into())
            .spawn(move || {
                if let Err(e) = run(w, h, &made_tx, commands_rx) {
                    let _ = made_tx.send(Err(e));
                }
            })?;
        let (node, placed) = made_rx
            .recv_timeout(Duration::from_secs(5))
            .context("the desktop didn't make the virtual display")??;
        let latest = Arc::new(Latest::default());
        let monitor = Monitor { node, x: placed.x, y: placed.y, width: w, height: h, latest: latest.clone() };
        let mut display = Self {
            monitor,
            asked: (screen_width, screen_height, rate),
            shape,
            rate,
            primary: None,
            owner: String::new(),
            commands: Some(commands),
            thread: Some(thread),
            quit: None,
        };
        // Set up as asked (the desktop brings back what it had last time),
        // and where that leaves it on the desktop.
        display.set_up();
        let (quit, quit_rx) = pipewire::channel::channel::<()>();
        std::thread::Builder::new().name("pipewire virtual".into()).spawn(move || {
            if let Err(e) = crate::capture::run_pipewire(None, vec![(node, latest)], cursor, quit_rx, Arc::new(std::sync::atomic::AtomicBool::new(true))) {
                logln!("virtual display capture stopped: {e:#}");
            }
        })?;
        display.quit = Some(quit);
        let m = &display.monitor;
        logln!(
            "virtual display: {w}x{h} at {}x{}, up to {rate} Hz, {}x{} on the desktop at {},{}, node {node}",
            shape.scale,
            if shape.upright { ", upright" } else { "" },
            m.width,
            m.height,
            m.x,
            m.y,
        );
        Ok(display)
    }

    /// Its mode, scale and way up, as [shape] and [rate] say, and where
    /// that leaves it on the desktop.
    fn set_up(&mut self) {
        let Shape { width, height, scale, upright } = self.shape;
        let output = format!("output.Virtual-{NAME}");
        // A rate over 60 is a mode of its own (KWin makes it at 60 Hz).
        if self.rate > 61 && !doctor(&[format!("{output}.addCustomMode.{width}.{height}.{}.full", self.rate * 1000)]) {
            logln!("virtual display stays at 60 Hz");
        }
        let mut settings = vec![
            format!("{output}.scale.{scale}"),
            format!("{output}.rotation.{}", if upright { "left" } else { "none" }),
        ];
        match mode_id(width, height, self.rate) {
            Some(id) => settings.insert(0, format!("{output}.mode.{id}")),
            None => logln!("virtual display: no {width}x{height} mode to pick"),
        }
        doctor(&settings);
        let (tx, rx) = channel();
        self.send(Command::Place(tx));
        if let Ok(Ok(placed)) = rx.recv_timeout(Duration::from_secs(2))
            && placed.width > 0
            && placed.height > 0
        {
            let m = &mut self.monitor;
            (m.x, m.y, m.width, m.height) = (placed.x, placed.y, placed.width as u32, placed.height as u32);
        }
    }

    /// Another shape or rate for it, for a screen [width] x [height] at
    /// [scale]: the same display turned (a phone turned), or with another
    /// rate, so its windows stay. False when it's another display's shape
    /// altogether: it's made again instead.
    pub fn reshape(&mut self, width: u32, height: u32, scale: f64, rate: u32) -> bool {
        let shape = shape_for(width, height, scale);
        if (shape.width, shape.height) != (self.shape.width, self.shape.height)
            || (shape.scale - self.shape.scale).abs() > f64::EPSILON
        {
            return false;
        }
        (self.shape, self.rate) = (shape, rate);
        self.set_up();
        self.asked = (width, height, rate);
        logln!(
            "virtual display now {}x{} on the desktop{}, up to {rate} Hz",
            self.monitor.width,
            self.monitor.height,
            if shape.upright { ", upright" } else { "" },
        );
        true
    }

    /// Makes it the primary display while it's [shown], and gives that back
    /// to the monitor next in line (the one that had it: others keep their
    /// order when it's put first) when it isn't.
    pub fn set_primary(&mut self, shown: bool) {
        if self.primary == Some(shown) {
            return;
        }
        self.primary = Some(shown);
        self.send(Command::Primary(shown));
    }

    fn send(&self, command: Command) {
        if let Some(commands) = &self.commands {
            let _ = commands.send(command);
        }
    }

    /// The pointer to [x], [y] across and down it (fractions).
    pub fn point(&self, x: f64, y: f64) {
        let m = &self.monitor;
        let px = f64::from(m.x) + (x * f64::from(m.width)).clamp(0.0, f64::from(m.width) - 1.0);
        let py = f64::from(m.y) + (y * f64::from(m.height)).clamp(0.0, f64::from(m.height) - 1.0);
        self.send(Command::Pointer(px, py));
    }
}

impl Drop for VirtualDisplay {
    fn drop(&mut self) {
        // The monitor that was primary is again, before the display goes (so
        // the desktop remembers it that way): the desktop may have it as the
        // primary display from last time, so this is said even when it
        // wasn't made that here.
        self.primary = None;
        self.set_primary(false);
        if let Some(quit) = self.quit.take() {
            let _ = quit.send(());
        }
        // Without its commands its thread ends, taking the display away;
        // waited for, so one made after never meets it (they're named
        // alike).
        self.commands = None;
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
        logln!("virtual display removed");
    }
}

/// Makes the display the primary one ([shown]), or gives that back to the
/// monitor next in line (the one that had it: others keep their order when
/// it's put first).
fn primary(shown: bool) {
    let ours = format!("Virtual-{NAME}");
    let order = display_order();
    let first = order.first().map(String::as_str);
    if shown {
        if first != Some(ours.as_str()) && doctor(&[format!("output.{ours}.priority.1")]) {
            logln!("virtual display is the primary display");
        }
    } else if first == Some(ours.as_str())
        && let Some(next) = order.iter().find(|name| **name != ours)
        && doctor(&[format!("output.{next}.priority.1")])
    {
        logln!("{next} is the primary display again");
    }
}

/// Every output the desktop has, where it puts each (logical pixels: left,
/// top, width, height), the monitors a capture left out and the virtual
/// display among them: what a tablet that isn't a screen spans (see
/// crate::pen). None where the desktop doesn't say (no Wayland, or no
/// xdg-output).
pub fn layout() -> Option<Vec<crate::pen::Area>> {
    let conn = Connection::connect_to_env().ok()?;
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let mut state = State::default();
    conn.display().get_registry(&qh, ());
    queue.roundtrip(&mut state).ok()?;
    let manager = state.xdg_output.clone()?;
    for (i, output) in state.outputs.iter().enumerate() {
        manager.get_xdg_output(output, &qh, i);
    }
    queue.roundtrip(&mut state).ok()?;
    let areas: Vec<crate::pen::Area> = state.named.iter().filter(|n| n.width > 0 && n.height > 0).map(|n| (n.x, n.y, n.width, n.height)).collect();
    (!areas.is_empty()).then_some(areas)
}

/// Makes the display and keeps it until [commands] ends: its node and place
/// go to [made].
fn run(
    w: u32,
    h: u32,
    made: &Sender<Result<(u32, Named)>>,
    commands: Receiver<Command>,
) -> Result<()> {
    let conn = Connection::connect_to_env().context("no Wayland desktop")?;
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let mut state = State::default();
    conn.display().get_registry(&qh, ());
    queue.roundtrip(&mut state)?;
    let (Some(screencast), Some(fake_input)) = (state.screencast.clone(), state.fake_input.clone()) else {
        bail!("the desktop doesn't let Periscope Agent make displays (KDE Plasma 6 only)");
    };
    let stream = if screencast.version() >= 4 {
        screencast.stream_virtual_output_with_description(
            NAME.into(),
            "Periscope".into(),
            w as i32,
            h as i32,
            // KWin makes it at 1x whatever this says: its scale is set after.
            1.0,
            POINTER_METADATA,
            &qh,
            (),
        )
    } else {
        screencast.stream_virtual_output(NAME.into(), w as i32, h as i32, 1.0, POINTER_METADATA, &qh, ())
    };
    while state.node.is_none() && state.failed.is_none() {
        queue.blocking_dispatch(&mut state)?;
    }
    if let Some(why) = state.failed.take() {
        bail!("the desktop wouldn't make the display: {why}");
    }
    let node = state.node.context("no display")?;
    let placed = place(&conn, &mut queue, &mut state)?;
    fake_input.authenticate("Periscope Agent".into(), "Pointer on its virtual display".into());
    conn.flush()?;
    let _ = made.send(Ok((node, placed)));
    loop {
        let first = match commands.recv_timeout(Duration::from_millis(200)) {
            Ok(c) => Some(c),
            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => None,
            Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => break,
        };
        // Of the pointer's places waiting, only the newest matters.
        let mut pointer = None;
        for command in first.into_iter().chain(std::iter::from_fn(|| commands.try_recv().ok())) {
            match command {
                Command::Pointer(px, py) => pointer = Some((px, py)),
                Command::Place(reply) => {
                    let _ = reply.send(place(&conn, &mut queue, &mut state));
                }
                Command::Primary(shown) => primary(shown),
            }
        }
        if let Some((px, py)) = pointer {
            fake_input.pointer_motion_absolute(px, py);
        }
        queue.dispatch_pending(&mut state)?;
        conn.flush()?;
        if state.closed {
            logln!("the desktop closed the virtual display");
            break;
        }
    }
    stream.close();
    // Answered once KWin has taken it away.
    queue.roundtrip(&mut state)?;
    Ok(())
}

/// Where KWin put the display on the desktop, and its size there.
fn place(conn: &Connection, queue: &mut EventQueue<State>, state: &mut State) -> Result<Named> {
    let qh = queue.handle();
    // A fresh look at the outputs, the new one among them.
    state.outputs.clear();
    state.named.clear();
    conn.display().get_registry(&qh, ());
    queue.roundtrip(state)?;
    let manager = state.xdg_output.clone().context("no output positions")?;
    for (i, output) in state.outputs.iter().enumerate() {
        manager.get_xdg_output(output, &qh, i);
    }
    queue.roundtrip(state)?;
    let want = format!("Virtual-{NAME}");
    let i = state
        .named
        .iter()
        .position(|n| n.name == want)
        .context("the virtual display isn't among the desktop's outputs")?;
    Ok(state.named.swap_remove(i))
}

/// kscreen-doctor's settings, together: whether it ran. It says what it
/// couldn't do but succeeds anyway, so what it said is logged, and what
/// the display became is read back after (see [VirtualDisplay::set_up]).
fn doctor(settings: &[String]) -> bool {
    match std::process::Command::new("kscreen-doctor").args(settings).output() {
        Ok(o) => {
            let said = String::from_utf8_lossy(&o.stderr);
            let said = said.trim();
            if !said.is_empty() {
                logln!("kscreen-doctor {}: {said}", settings.join(" "));
            }
            o.status.success()
        }
        Err(e) => {
            logln!("no kscreen-doctor ({e})");
            false
        }
    }
}

/// The display's mode [width] x [height] nearest [rate], by its id: names
/// are rounded ("2400x1080@120" is 119.93 Hz), ids aren't.
fn mode_id(width: u32, height: u32, rate: u32) -> Option<String> {
    let o = std::process::Command::new("kscreen-doctor").arg("-j").output().ok()?;
    let config: serde_json::Value = serde_json::from_slice(&o.stdout).ok()?;
    let ours = format!("Virtual-{NAME}");
    let output = config["outputs"].as_array()?.iter().find(|o| o["name"] == ours.as_str())?;
    output["modes"]
        .as_array()?
        .iter()
        .filter(|m| m["size"]["width"].as_u64() == Some(u64::from(width)) && m["size"]["height"].as_u64() == Some(u64::from(height)))
        .min_by(|a, b| {
            let off = |m: &serde_json::Value| (m["refreshRate"].as_f64().unwrap_or(0.0) - f64::from(rate)).abs();
            off(a).total_cmp(&off(b))
        })
        .and_then(|m| m["id"].as_str().map(str::to_owned))
}

/// The displays in use, primary first.
fn display_order() -> Vec<String> {
    let Ok(o) = std::process::Command::new("kscreen-doctor").arg("-j").output() else { return Vec::new() };
    let Ok(config) = serde_json::from_slice::<serde_json::Value>(&o.stdout) else { return Vec::new() };
    let mut on: Vec<(u64, String)> = config["outputs"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|o| o["enabled"].as_bool() == Some(true))
        .filter_map(|o| Some((o["priority"].as_u64()?, o["name"].as_str()?.to_owned())))
        .collect();
    on.sort();
    on.into_iter().map(|(_, name)| name).collect()
}

#[derive(Default)]
struct State {
    screencast: Option<ZkdeScreencastUnstableV1>,
    fake_input: Option<OrgKdeKwinFakeInput>,
    xdg_output: Option<zxdg_output_manager_v1::ZxdgOutputManagerV1>,
    outputs: Vec<wl_output::WlOutput>,
    named: Vec<Named>,
    node: Option<u32>,
    failed: Option<String>,
    closed: bool,
}

#[derive(Default)]
struct Named {
    name: String,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
}

impl Dispatch<wl_registry::WlRegistry, ()> for State {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        let wl_registry::Event::Global { name, interface, version } = event else { return };
        match interface.as_str() {
            "zkde_screencast_unstable_v1" if state.screencast.is_none() => {
                state.screencast = Some(registry.bind(name, version.min(4), qh, ()));
            }
            "org_kde_kwin_fake_input" if state.fake_input.is_none() => {
                state.fake_input = Some(registry.bind(name, version.min(4), qh, ()));
            }
            "zxdg_output_manager_v1" if state.xdg_output.is_none() => {
                state.xdg_output = Some(registry.bind(name, version.min(3), qh, ()));
            }
            "wl_output" => state.outputs.push(registry.bind(name, version.min(4), qh, ())),
            _ => {}
        }
    }
}

impl Dispatch<zxdg_output_v1::ZxdgOutputV1, usize> for State {
    fn event(
        state: &mut Self,
        _: &zxdg_output_v1::ZxdgOutputV1,
        event: zxdg_output_v1::Event,
        i: &usize,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        while state.named.len() <= *i {
            state.named.push(Named::default());
        }
        match event {
            zxdg_output_v1::Event::Name { name } => state.named[*i].name = name,
            zxdg_output_v1::Event::LogicalPosition { x, y } => (state.named[*i].x, state.named[*i].y) = (x, y),
            zxdg_output_v1::Event::LogicalSize { width, height } => {
                (state.named[*i].width, state.named[*i].height) = (width, height);
            }
            _ => {}
        }
    }
}

impl Dispatch<stream::ZkdeScreencastStreamUnstableV1, ()> for State {
    fn event(
        state: &mut Self,
        _: &stream::ZkdeScreencastStreamUnstableV1,
        event: stream::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            stream::Event::Created { node } => state.node = Some(node),
            stream::Event::Failed { error } => state.failed = Some(error),
            stream::Event::Closed => state.closed = true,
            _ => {}
        }
    }
}

wayland_client::delegate_noop!(State: ignore ZkdeScreencastUnstableV1);
wayland_client::delegate_noop!(State: ignore OrgKdeKwinFakeInput);
wayland_client::delegate_noop!(State: ignore zxdg_output_manager_v1::ZxdgOutputManagerV1);
wayland_client::delegate_noop!(State: ignore wl_output::WlOutput);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_display_is_shaped_for_the_screen_its_shown_on() {
        let shape = |w, h, s| {
            let Shape { width, height, scale, upright } = shape_for(w, h, s);
            (width, height, scale, upright)
        };
        // A desktop monitor: its own pixels, unscaled.
        assert_eq!(shape(1920, 1080, 1.0), (1920, 1080, 1.0, false));
        // A phone (2.625x): its own pixels, at a scale that leaves a desktop
        // of at least 1280x720 (1600x720 here).
        assert_eq!(shape(2400, 1080, 2.625), (2400, 1080, 1.5, false));
        // Held upright: the same display, turned.
        assert_eq!(shape(1080, 2400, 2.625), (2400, 1080, 1.5, true));
        // A high-resolution laptop, at its own scale.
        assert_eq!(shape(2560, 1600, 2.0), (2560, 1600, 2.0, false));
        // A size a browser worked out from its scale: a width the desktop's
        // modes take (a multiple of 8), an even height.
        assert_eq!(shape(2343, 1083, 2.625), (2336, 1082, 1.5, false));
    }
}
