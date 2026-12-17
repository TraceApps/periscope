//! A pen at the viewer as a pen here, not a mouse: drawing programs
//! (Krita, GIMP, Xournal++, Photoshop, OneNote) take its pressure, tilt,
//! eraser end and barrel button, as from a graphics tablet plugged in.
//!
//! - Linux (X11 and Wayland alike): a virtual tablet ("Periscope Pen")
//!   through the kernel's uinput, as the controllers are (gamepad.rs). The
//!   desktop maps a tablet that isn't a screen over the whole desktop, so
//!   the pen's place is reckoned across every monitor's rectangle. Needs
//!   write access to /dev/uinput: the system service has it, a signed-in
//!   user only where a rule gives it (Steam's, KDE Connect's, or the one in
//!   the docs).
//! - Windows (10 version 1809 and later): a synthetic pen
//!   (InjectSyntheticPointerInput), by the input thread (win/input.rs) on
//!   the desktop that has the input, as the mouse is.
//! - Elsewhere, or where the pen can't be made: the pen is the mouse, as it
//!   always was (its tip the left button; with the barrel button held as
//!   it touches, the right).
//!
//! A viewer sends its pen only where About::pen says so; otherwise its pen
//! goes as its mouse, from the viewer.

use periscope_stream::wire::InputEvent;
use periscope_stream::wire::pen::{BARREL, CONTACT, ERASER, IN_RANGE};

/// Whether a pen can be made here, or why not (About::pen_why).
pub fn possible() -> Result<(), &'static str> {
    #[cfg(target_os = "linux")]
    {
        if std::fs::OpenOptions::new().write(true).open("/dev/uinput").is_ok() {
            Ok(())
        } else {
            Err("uinput")
        }
    }
    #[cfg(windows)]
    {
        use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;
        let build: u32 = crate::win::machine::registry(HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber")
            .and_then(|b| b.parse().ok())
            .unwrap_or(0);
        // Synthetic pointers came with 1809 (build 17763).
        if build >= 17763 { Ok(()) } else { Err("windows") }
    }
    #[cfg(not(any(target_os = "linux", windows)))]
    {
        Err("other")
    }
}

/// What it takes for the pen to be one here, for the log.
pub const NEEDS: &str = "the agent can't open /dev/uinput: the system service can, or a udev rule gives the signed-in user it (see the docs)";

/// A pen as the mouse, where it can't be a pen: its place as the pointer's,
/// the tip touching as the left button, or the right one with the barrel
/// button held as it touched (as Windows has a pen's barrel button).
#[derive(Default, Debug)]
pub struct AsMouse {
    /// The button held down by the tip, by Linux's code.
    held: Option<i32>,
}

impl AsMouse {
    /// The mouse events for a pen sample at [x], [y] with [flags].
    pub fn events(&mut self, x: f64, y: f64, flags: u8) -> Vec<InputEvent> {
        let mut out = Vec::new();
        if flags & IN_RANGE != 0 {
            out.push(InputEvent::Move { x, y });
        }
        let touching = flags & CONTACT != 0;
        match (self.held, touching) {
            (None, true) => {
                let code = if flags & BARREL != 0 { periscope_stream::wire::BTN_RIGHT } else { periscope_stream::wire::BTN_LEFT };
                self.held = Some(code);
                out.push(InputEvent::Button { code, down: true });
            }
            (Some(code), false) => {
                self.held = None;
                out.push(InputEvent::Button { code, down: false });
            }
            _ => {}
        }
        out
    }

    /// Whether the tip holds a button down.
    pub fn holding(&self) -> bool {
        self.held.is_some()
    }

    /// Whatever the tip holds, let go (the viewer left mid-stroke).
    pub fn release(&mut self) -> Option<InputEvent> {
        self.held.take().map(|code| InputEvent::Button { code, down: false })
    }
}

/// A rectangle of the desktop, in its logical pixels: left, top, width,
/// height.
pub type Area = (i32, i32, i32, i32);

/// Where [x], [y] (fractions of what the viewer sees) is as fractions of
/// the whole desktop, which is what a virtual tablet spans (between
/// monitors, on the nearest, as the pointer); None with none shown, or
/// when the screen shown isn't where [layout] says the desktop is.
/// [layout]: every output the desktop has, as it says (the virtual display
/// and monitors the capture leaves out among them); empty where it can't
/// say, and then the monitors captured and the virtual display are taken as
/// the whole desktop.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub fn on_desktop(
    monitors: &[crate::capture::Monitor],
    virtual_display: Option<&crate::capture::Monitor>,
    layout: &[Area],
    view: crate::capture::View,
    x: f64,
    y: f64,
) -> Option<(f64, f64)> {
    use crate::capture::{View, locate};
    let (m, mx, my) = match view {
        View::All => {
            let (node, mx, my) = locate(monitors, view, x, y)?;
            (monitors.iter().find(|m| m.node == node)?, mx, my)
        }
        View::One(i) => {
            let m = monitors.get(i).or(virtual_display.filter(|_| i == monitors.len()))?;
            let (_, mx, my) = locate(std::slice::from_ref(m), View::One(0), x, y)?;
            (m, mx, my)
        }
    };
    let area = |m: &crate::capture::Monitor| (m.x, m.y, m.width as i32, m.height as i32);
    let areas: Vec<Area> = if layout.is_empty() { monitors.iter().chain(virtual_display).map(area).collect() } else { layout.to_vec() };
    let left = areas.iter().map(|a| a.0).min()?;
    let top = areas.iter().map(|a| a.1).min()?;
    let right = areas.iter().map(|a| a.0 + a.2).max()?;
    let bottom = areas.iter().map(|a| a.1 + a.3).max()?;
    // A screen outside what the desktop says it is: the two disagree, and
    // the pen would land elsewhere (the mouse goes instead).
    if m.x < left || m.y < top || m.x + m.width as i32 > right || m.y + m.height as i32 > bottom {
        return None;
    }
    let px = f64::from(m.x) + mx;
    let py = f64::from(m.y) + my;
    Some((
        ((px - f64::from(left)) / f64::from((right - left - 1).max(1))).clamp(0.0, 1.0),
        ((py - f64::from(top)) / f64::from((bottom - top - 1).max(1))).clamp(0.0, 1.0),
    ))
}

/// A pen hovering with nothing new for this long has gone (a viewer that
/// never said it left): taken out of range, on every system.
pub const HOVER_GONE: std::time::Duration = std::time::Duration::from_secs(2);

/// One pen sample, as it reaches the device: where (fractions of the
/// desktop), its pressure (0 to 1024), tilt (degrees), and flags.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Sample {
    pub x: f64,
    pub y: f64,
    pub pressure: u16,
    pub tilt_x: i8,
    pub tilt_y: i8,
    pub twist: u16,
    pub flags: u8,
}

/// A viewer's pen: its last flags (to lift it when the viewer goes), and
/// on Linux its virtual tablet, made as the pen first comes near.
#[derive(Default)]
pub struct Pen {
    pub flags: u8,
    mouse: AsMouse,
    #[cfg(target_os = "linux")]
    tablet: Option<linux::Tablet>,
    /// The tablet couldn't be made: the pen is the mouse for this viewer.
    #[cfg(target_os = "linux")]
    refused: bool,
    /// The desktop's outputs as it says ([on_desktop]'s layout), read as
    /// the tablet's made and again when the virtual display comes or goes.
    #[cfg(target_os = "linux")]
    layout: Option<(Option<u32>, Vec<Area>)>,
}

impl Pen {
    /// A pen sample from the viewer ([ev] is an [InputEvent::Pen]), for the
    /// desktop shown as [monitors] and [view]; what goes to the input
    /// thread instead is sent on [tx] (Windows' pen, or the mouse).
    pub fn take(
        &mut self,
        ev: InputEvent,
        #[allow(unused_variables)] monitors: &[crate::capture::Monitor],
        #[allow(unused_variables)] virtual_display: Option<&crate::capture::Monitor>,
        #[allow(unused_variables)] view: crate::capture::View,
        tx: &tokio::sync::mpsc::UnboundedSender<InputEvent>,
    ) {
        let InputEvent::Pen { x, y, pressure, tilt_x, tilt_y, twist, flags } = ev else { return };
        self.flags = flags;
        #[cfg(windows)]
        {
            let _ = (x, y, pressure, tilt_x, tilt_y, twist);
            let _ = tx.send(ev);
        }
        #[cfg(target_os = "linux")]
        {
            // The desktop's outputs, as it says them: again once the
            // virtual display has come or gone.
            let key = virtual_display.map(|m| m.node);
            if flags != 0 && self.layout.as_ref().is_none_or(|(k, _)| *k != key) {
                self.layout = Some((key, crate::virtual_display::layout().unwrap_or_default()));
            }
            let layout = self.layout.as_ref().map_or(&[][..], |(_, l)| l.as_slice());
            // On a screen shown: the tablet, once there is one.
            if !self.refused
                && !self.mouse.holding()
                && let Some((dx, dy)) = on_desktop(monitors, virtual_display, layout, view, x, y)
            {
                if self.tablet.is_none() && flags != 0 {
                    match linux::Tablet::make() {
                        Ok(t) => {
                            logln!("pen: a virtual tablet for the viewer's pen");
                            self.tablet = Some(t);
                        }
                        Err(e) => {
                            logln!("pen: no virtual tablet ({e}), so the pen is the mouse");
                            self.refused = true;
                        }
                    }
                }
                if let Some(t) = &mut self.tablet {
                    t.feed(Sample { x: dx, y: dy, pressure, tilt_x, tilt_y, twist, flags });
                    return;
                }
                if !self.refused {
                    return;
                }
            }
            // Lifted off a stroke the tablet has: out of its range first.
            if let Some(t) = &mut self.tablet
                && t.flags() != 0
            {
                t.feed(Sample::default());
            }
            for m in self.mouse.events(x, y, flags) {
                let _ = tx.send(m);
            }
        }
        #[cfg(not(any(target_os = "linux", windows)))]
        for m in self.mouse.events(x, y, flags) {
            let _ = tx.send(m);
        }
    }

    /// Anything held let go and the pen taken out of range (the viewer
    /// left, isn't in control any more, or can't be seen): Linux's tablet
    /// goes with it (made again as the pen next comes near), so a viewer
    /// who once had control in Together doesn't keep a device here.
    pub fn lift(&mut self, tx: Option<&tokio::sync::mpsc::UnboundedSender<InputEvent>>) {
        #[cfg(target_os = "linux")]
        if let Some(mut t) = self.tablet.take()
            && t.flags() != 0
        {
            t.feed(Sample::default());
        }
        if let Some(tx) = tx {
            #[cfg(windows)]
            if self.flags != 0 {
                let _ = tx.send(InputEvent::Pen { x: 0.0, y: 0.0, pressure: 0, tilt_x: 0, tilt_y: 0, twist: 0, flags: 0 });
            }
            if let Some(up) = self.mouse.release() {
                let _ = tx.send(up);
            }
        }
        self.flags = 0;
    }

    /// Nothing near, held or made: nothing to lift.
    pub fn idle(&self) -> bool {
        #[cfg(target_os = "linux")]
        if self.tablet.is_some() {
            return false;
        }
        self.flags == 0 && !self.mouse.holding()
    }

    /// The tip (or the eraser) touching, as last said.
    pub fn touching(&self) -> bool {
        self.flags & CONTACT != 0
    }
}

/// The changes from [was] (flags) to [now], as the frames a tablet sends
/// (each ends with a sync), in evdev's terms: Linux's tablets and the
/// Windows pen's flags are both made from this.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub mod frames {
    use super::{BARREL, CONTACT, ERASER, IN_RANGE, Sample};

    /// The device's range across and down.
    pub const SPAN: i32 = 32767;

    /// An event: its type (1 a key, 3 an axis), code and value.
    pub type Ev = (u16, u16, i32);

    pub const KEY: u16 = 1;
    pub const ABS: u16 = 3;
    pub const MSC: u16 = 4;
    pub const MSC_TIMESTAMP: u16 = 0x05;
    pub const ABS_X: u16 = 0x00;
    pub const ABS_Y: u16 = 0x01;
    pub const ABS_PRESSURE: u16 = 0x18;
    pub const ABS_TILT_X: u16 = 0x1a;
    pub const ABS_TILT_Y: u16 = 0x1b;
    pub const BTN_TOOL_PEN: u16 = 0x140;
    pub const BTN_TOOL_RUBBER: u16 = 0x141;
    pub const BTN_TOUCH: u16 = 0x14a;
    pub const BTN_STYLUS: u16 = 0x14b;

    fn tool(flags: u8) -> u16 {
        if flags & ERASER != 0 { BTN_TOOL_RUBBER } else { BTN_TOOL_PEN }
    }

    /// The frames for [now] after [was]'s flags.
    pub fn between(was: u8, now: Sample) -> Vec<Vec<Ev>> {
        let mut out = Vec::new();
        let was_in = was & IN_RANGE != 0;
        let now_in = now.flags & IN_RANGE != 0;
        // The other end turned to the screen while near it: the one end
        // leaves before the other comes.
        let swapped = was_in && now_in && (was & ERASER) != (now.flags & ERASER);
        if was_in && (!now_in || swapped) {
            let mut f = Vec::new();
            if was & CONTACT != 0 {
                f.push((KEY, BTN_TOUCH, 0));
                f.push((ABS, ABS_PRESSURE, 0));
            }
            if was & BARREL != 0 {
                f.push((KEY, BTN_STYLUS, 0));
            }
            f.push((KEY, tool(was), 0));
            out.push(f);
            if !now_in {
                return out;
            }
        }
        if !now_in {
            return out;
        }
        let was = if swapped { 0 } else { was };
        let mut f = vec![
            (ABS, ABS_X, (now.x.clamp(0.0, 1.0) * f64::from(SPAN)).round() as i32),
            (ABS, ABS_Y, (now.y.clamp(0.0, 1.0) * f64::from(SPAN)).round() as i32),
            (ABS, ABS_TILT_X, i32::from(now.tilt_x)),
            (ABS, ABS_TILT_Y, i32::from(now.tilt_y)),
            (ABS, ABS_PRESSURE, if now.flags & CONTACT != 0 { i32::from(now.pressure.max(1)) } else { 0 }),
        ];
        if was & IN_RANGE == 0 {
            f.push((KEY, tool(now.flags), 1));
        }
        if (was ^ now.flags) & CONTACT != 0 {
            f.push((KEY, BTN_TOUCH, i32::from(now.flags & CONTACT != 0)));
        }
        if (was ^ now.flags) & BARREL != 0 {
            f.push((KEY, BTN_STYLUS, i32::from(now.flags & BARREL != 0)));
        }
        out.push(f);
        out
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
    use std::time::{Duration, Instant};

    use evdev::uinput::VirtualDevice;
    use evdev::{AbsInfo, AbsoluteAxisCode, AttributeSet, BusType, InputEvent, InputId, KeyCode, MiscCode, PropType, UinputAbsSetup};

    use super::frames::{self, SPAN};
    use super::{CONTACT, HOVER_GONE, IN_RANGE, Sample};

    /// How long a new tablet's samples wait: the desktop opens a device a
    /// moment after it appears, and what's sent before then is lost (the
    /// pen's first touch, say).
    const SETTLE: Duration = Duration::from_millis(250);

    /// The most samples held while it settles.
    const MOST_HELD: usize = 512;

    /// A pen near the screen is said to be every this often, as a real
    /// tablet's is: libinput takes a tablet that goes quiet for 50 ms as the
    /// pen gone (it has tablets that never say so), and a barrel button
    /// pressed after that went nowhere.
    const NEAR_EVERY: Duration = Duration::from_millis(20);

    /// The viewer's pen as a virtual tablet: written by a thread of its
    /// own, which keeps it near while it hovers and takes it away when
    /// it's dropped.
    pub struct Tablet {
        tx: Sender<Sample>,
        /// The last flags fed.
        was: u8,
    }

    impl Tablet {
        pub fn make() -> std::io::Result<Tablet> {
            let mut keys = AttributeSet::<KeyCode>::new();
            for k in [KeyCode::BTN_TOOL_PEN, KeyCode::BTN_TOOL_RUBBER, KeyCode::BTN_TOUCH, KeyCode::BTN_STYLUS] {
                keys.insert(k);
            }
            let mut props = AttributeSet::<PropType>::new();
            props.insert(PropType::POINTER);
            let mut misc = AttributeSet::<MiscCode>::new();
            misc.insert(MiscCode::MSC_TIMESTAMP);
            // About 330 mm square (100 units a millimeter), as a large tablet.
            let place = AbsInfo::new(0, 0, SPAN, 0, 0, 100);
            let pressure = AbsInfo::new(0, 0, i32::from(periscope_stream::wire::pen::PRESSURE_MOST), 0, 0, 0);
            // In degrees: 57 units a radian.
            let tilt = AbsInfo::new(0, -90, 90, 0, 0, 57);
            let mut builder = VirtualDevice::builder()?
                .name("Periscope Pen")
                .input_id(InputId::new(BusType::BUS_VIRTUAL, 0x5045, 0x0001, 1))
                .with_keys(&keys)?
                .with_properties(&props)?
                .with_msc(&misc)?;
            for (axis, info) in [
                (AbsoluteAxisCode::ABS_X, place),
                (AbsoluteAxisCode::ABS_Y, place),
                (AbsoluteAxisCode::ABS_PRESSURE, pressure),
                (AbsoluteAxisCode::ABS_TILT_X, tilt),
                (AbsoluteAxisCode::ABS_TILT_Y, tilt),
            ] {
                builder = builder.with_absolute_axis(&UinputAbsSetup::new(axis, info))?;
            }
            let mut device = builder.build()?;
            let wait_for = std::env::var_os("AGENT_PEN_WAIT_FOR").map(std::path::PathBuf::from);
            if let Some(w) = &wait_for {
                // A new device: waited for afresh. Where it is, for
                // whoever waits on it.
                let node = device.enumerate_dev_nodes_blocking().ok().and_then(|mut n| n.next()).and_then(Result::ok);
                let mut said = w.clone().into_os_string();
                said.push(".dev");
                let _ = std::fs::remove_file(w);
                let _ = std::fs::write(said, node.map(|p| p.display().to_string()).unwrap_or_default());
            }
            let (tx, rx) = channel();
            std::thread::Builder::new().name("pen".into()).spawn(move || write(device, &rx, wait_for))?;
            Ok(Tablet { tx, was: 0 })
        }

        pub fn flags(&self) -> u8 {
            self.was
        }

        pub fn feed(&mut self, s: Sample) {
            self.was = s.flags;
            let _ = self.tx.send(s);
        }
    }

    fn emit(device: &mut VirtualDevice, frame: &[frames::Ev]) {
        let events: Vec<InputEvent> = frame.iter().map(|&(t, c, v)| InputEvent::new(t, c, v)).collect();
        if let Err(e) = device.emit(&events)
            && let Some(skipped) = crate::logs::now_and_then("pen lost", Duration::from_secs(10))
        {
            logln!("pen: the tablet took nothing: {e}{}", crate::logs::more(skipped));
        }
    }

    /// The tablet's thread: the samples as they come, once it's settled
    /// (and, testing, once [wait_for] is there); the pen kept near while
    /// it hovers; out of range when it's been quiet too long or the viewer's
    /// gone.
    fn write(mut device: VirtualDevice, rx: &Receiver<Sample>, wait_for: Option<std::path::PathBuf>) {
        let made = Instant::now();
        let ready = || made.elapsed() >= SETTLE && wait_for.as_ref().is_none_or(|w| w.exists());
        let mut held: Vec<Sample> = Vec::new();
        let mut was = 0u8;
        let (mut fed, mut said) = (Instant::now(), Instant::now());
        let put = |device: &mut VirtualDevice, s: Sample, was: &mut u8| {
            for frame in frames::between(*was, s) {
                emit(device, &frame);
            }
            *was = s.flags;
        };
        loop {
            // Nothing near and nothing waiting: asleep until the next sample
            // (or the viewer's gone), not waking 100 times a second.
            let next = if was == 0 && held.is_empty() { rx.recv().map_err(|_| RecvTimeoutError::Disconnected) } else { rx.recv_timeout(NEAR_EVERY / 2) };
            if let Ok(s) = next {
                fed = Instant::now();
                if held.len() < MOST_HELD {
                    held.push(s);
                }
            }
            if !held.is_empty() {
                if ready() {
                    for s in held.drain(..) {
                        put(&mut device, s, &mut was);
                    }
                    said = Instant::now();
                } else if made.elapsed() > Duration::from_secs(10) {
                    // Waited for in vain: dropped rather than sent to
                    // whoever else has the device.
                    held.clear();
                }
            }
            if matches!(next, Err(RecvTimeoutError::Disconnected)) {
                if was != 0 && ready() {
                    put(&mut device, Sample::default(), &mut was);
                }
                return;
            }
            if was & IN_RANGE != 0 {
                if was & CONTACT == 0 && fed.elapsed() > HOVER_GONE {
                    put(&mut device, Sample::default(), &mut was);
                } else if said.elapsed() >= NEAR_EVERY {
                    let micros = made.elapsed().as_micros() as i32;
                    emit(&mut device, &[(frames::MSC, frames::MSC_TIMESTAMP, micros)]);
                    said = Instant::now();
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::frames::*;
    use super::*;

    fn s(x: f64, y: f64, pressure: u16, flags: u8) -> Sample {
        Sample { x, y, pressure, tilt_x: 10, tilt_y: -20, twist: 0, flags }
    }

    fn has(frame: &[Ev], ev: Ev) -> bool {
        frame.contains(&ev)
    }

    #[test]
    fn a_stroke_comes_near_touches_draws_lifts_and_leaves() {
        // Near: the pen in range, where it is, no pressure.
        let near = between(0, s(0.5, 0.25, 0, IN_RANGE));
        assert_eq!(near.len(), 1);
        assert!(has(&near[0], (KEY, BTN_TOOL_PEN, 1)));
        assert!(has(&near[0], (ABS, ABS_X, 16384)) && has(&near[0], (ABS, ABS_Y, 8192)));
        assert!(has(&near[0], (ABS, ABS_PRESSURE, 0)) && has(&near[0], (ABS, ABS_TILT_X, 10)) && has(&near[0], (ABS, ABS_TILT_Y, -20)));
        assert!(!near[0].iter().any(|e| e.1 == BTN_TOUCH));
        // Touching: down, with its pressure.
        let down = between(IN_RANGE, s(0.5, 0.25, 300, IN_RANGE | CONTACT));
        assert!(has(&down[0], (KEY, BTN_TOUCH, 1)) && has(&down[0], (ABS, ABS_PRESSURE, 300)));
        assert!(!down[0].iter().any(|e| e.1 == BTN_TOOL_PEN), "already near");
        // Drawing: only where and how hard.
        let drawn = between(IN_RANGE | CONTACT, s(0.6, 0.25, 700, IN_RANGE | CONTACT));
        assert!(has(&drawn[0], (ABS, ABS_PRESSURE, 700)) && !drawn[0].iter().any(|e| e.0 == KEY));
        // Touching with no pressure said still presses (some pens say 0).
        assert!(has(&between(IN_RANGE, s(0.5, 0.5, 0, IN_RANGE | CONTACT))[0], (ABS, ABS_PRESSURE, 1)));
        // Lifted: up, no pressure, still near.
        let up = between(IN_RANGE | CONTACT, s(0.6, 0.25, 0, IN_RANGE));
        assert!(has(&up[0], (KEY, BTN_TOUCH, 0)) && has(&up[0], (ABS, ABS_PRESSURE, 0)));
        // Gone: the tool leaves.
        let gone = between(IN_RANGE, Sample::default());
        assert_eq!(gone, vec![vec![(KEY, BTN_TOOL_PEN, 0)]]);
        // Gone mid-stroke (the viewer left): lifted and gone at once.
        let dropped = between(IN_RANGE | CONTACT | BARREL, Sample::default());
        assert_eq!(dropped, vec![vec![(KEY, BTN_TOUCH, 0), (ABS, ABS_PRESSURE, 0), (KEY, BTN_STYLUS, 0), (KEY, BTN_TOOL_PEN, 0)]]);
        // Nothing near, nothing said.
        assert!(between(0, Sample::default()).is_empty());
    }

    #[test]
    fn the_eraser_and_the_barrel_button() {
        // The eraser end, touching from out of range.
        let rub = between(0, s(0.1, 0.1, 512, IN_RANGE | CONTACT | ERASER));
        assert!(has(&rub[0], (KEY, BTN_TOOL_RUBBER, 1)) && has(&rub[0], (KEY, BTN_TOUCH, 1)));
        // Turned over while near: the pen leaves, the eraser comes.
        let turned = between(IN_RANGE, s(0.1, 0.1, 0, IN_RANGE | ERASER));
        assert_eq!(turned.len(), 2);
        assert_eq!(turned[0], vec![(KEY, BTN_TOOL_PEN, 0)]);
        assert!(has(&turned[1], (KEY, BTN_TOOL_RUBBER, 1)));
        // The barrel button, pressed and let go while hovering.
        assert!(has(&between(IN_RANGE, s(0.1, 0.1, 0, IN_RANGE | BARREL))[0], (KEY, BTN_STYLUS, 1)));
        assert!(has(&between(IN_RANGE | BARREL, s(0.1, 0.1, 0, IN_RANGE))[0], (KEY, BTN_STYLUS, 0)));
    }

    #[test]
    fn as_the_mouse_the_tip_clicks() {
        let mut m = AsMouse::default();
        use periscope_stream::wire::{BTN_LEFT, BTN_RIGHT};
        assert_eq!(m.events(0.5, 0.5, IN_RANGE), vec![InputEvent::Move { x: 0.5, y: 0.5 }]);
        assert_eq!(m.events(0.5, 0.5, IN_RANGE | CONTACT), vec![InputEvent::Move { x: 0.5, y: 0.5 }, InputEvent::Button { code: BTN_LEFT, down: true }]);
        assert_eq!(m.events(0.6, 0.5, IN_RANGE | CONTACT), vec![InputEvent::Move { x: 0.6, y: 0.5 }]);
        // The barrel button pressed mid-stroke changes nothing held.
        assert_eq!(m.events(0.6, 0.5, IN_RANGE | CONTACT | BARREL), vec![InputEvent::Move { x: 0.6, y: 0.5 }]);
        assert_eq!(m.events(0.6, 0.5, IN_RANGE), vec![InputEvent::Move { x: 0.6, y: 0.5 }, InputEvent::Button { code: BTN_LEFT, down: false }]);
        // Held as it touches: the right button.
        assert_eq!(m.events(0.6, 0.5, IN_RANGE | CONTACT | BARREL)[1], InputEvent::Button { code: BTN_RIGHT, down: true });
        assert_eq!(m.release(), Some(InputEvent::Button { code: BTN_RIGHT, down: false }));
        assert_eq!(m.release(), None);
        // Out of range: no move.
        assert!(m.events(0.6, 0.5, 0).is_empty());
    }

    #[test]
    fn the_pen_is_placed_across_the_whole_desktop() {
        use crate::capture::{Monitor, View};
        use std::sync::Arc;
        let monitor = |node, x, y, width, height| Monitor { node, x, y, width, height, latest: Arc::default() };
        // As the rig's: 1920x1080 at 0,0 and 1280x1024 to its right.
        let monitors = [monitor(1, 0, 0, 1920, 1080), monitor(2, 1920, 0, 1280, 1024)];
        // The middle of the right one, shown alone: 2560, 512 of 3200 x 1080.
        let (x, y) = on_desktop(&monitors, None, &[], View::One(1), 0.5, 0.5).unwrap();
        assert!((x * 3199.0 - 2560.0).abs() < 0.01 && (y * 1079.0 - 512.0).abs() < 0.01, "{x} {y}");
        // The left one's far corner, shown alone.
        let (x, y) = on_desktop(&monitors, None, &[], View::One(0), 1.0, 1.0).unwrap();
        assert!(x < 1920.0 / 3199.0 && (y - 1.0).abs() < 0.01, "{x} {y}");
        // Both shown: the same fractions.
        let (x, y) = on_desktop(&monitors, None, &[], View::All, 0.8, 0.474).unwrap();
        assert!((x - 0.8 * 3200.0 / 3199.0).abs() < 0.001 && (y - 0.474 * 1080.0 / 1079.0).abs() < 0.001, "{x} {y}");
        // Off every monitor (below the shorter right one): on the nearest,
        // at its edge, as the pointer is.
        let (x, y) = on_desktop(&monitors, None, &[], View::All, 0.9, 0.99).unwrap();
        assert!(x > 1920.0 / 3199.0 && (y * 1079.0 - 1023.0).abs() < 0.01, "{x} {y}");
    }

    #[test]
    fn the_virtual_display_and_monitors_left_out_are_part_of_the_desktop() {
        use crate::capture::{Monitor, View};
        use std::sync::Arc;
        let monitor = |node, x, y, width, height| Monitor { node, x, y, width, height, latest: Arc::default() };
        let monitors = [monitor(1, 0, 0, 1920, 1080), monitor(2, 1920, 0, 1280, 1024)];
        // A virtual display KDE put to the right of both: 1600x720 at 3200,0.
        let virt = monitor(9, 3200, 0, 1600, 720);
        // Shown alone, its middle: 4000, 360 of a 4800 x 1080 desktop.
        let (x, y) = on_desktop(&monitors, Some(&virt), &[], View::One(2), 0.5, 0.5).unwrap();
        assert!((x * 4799.0 - 4000.0).abs() < 0.01 && (y * 1079.0 - 360.0).abs() < 0.01, "{x} {y}");
        // A monitor shown: the desktop is wider by the display, so its
        // place across is too (2560 of 4800, not of 3200).
        let (x, _) = on_desktop(&monitors, Some(&virt), &[], View::One(1), 0.5, 0.5).unwrap();
        assert!((x * 4799.0 - 2560.0).abs() < 0.01, "{x}");
        // No virtual display: View::One past the monitors is nothing.
        assert_eq!(on_desktop(&monitors, None, &[], View::One(2), 0.5, 0.5), None);
        // A portal share of the right monitor only, the desktop saying it
        // has both: placed by the whole layout, not by the one shared.
        let shared = [monitor(2, 1920, 0, 1280, 1024)];
        let layout = [(0, 0, 1920, 1080), (1920, 0, 1280, 1024)];
        let (x, y) = on_desktop(&shared, None, &layout, View::All, 0.5, 0.5).unwrap();
        assert!((x * 3199.0 - 2560.0).abs() < 0.01 && (y * 1079.0 - 512.0).abs() < 0.01, "{x} {y}");
        // Taken as the whole desktop, it'd have been the middle: wrong.
        let (x, _) = on_desktop(&shared, None, &[], View::All, 0.5, 0.5).unwrap();
        assert!((x - 0.5).abs() < 0.01);
        // A screen the layout doesn't have room for (the two disagree):
        // none, so the pen goes as the mouse.
        assert_eq!(on_desktop(&shared, None, &[(0, 0, 1920, 1080)], View::All, 0.5, 0.5), None);
    }
}
