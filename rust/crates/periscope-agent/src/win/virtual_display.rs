//! A display made for the viewer, as KDE's agent can (see Linux's
//! virtual_display.rs): a monitor that isn't there, at the viewer's size
//! and refresh rate, from the Virtual Display Driver (display_driver.rs).
//!
//! Its device is turned on with the viewer's mode written to its settings,
//! and its monitor watched on its own (never among the monitors); turned
//! off again when the display goes, and Windows moves its windows back.
//! Changing a device takes an administrator, so only the service offers
//! it. A device someone keeps on for themselves is their monitor, shown
//! with the others, and this leaves it be.
//!
//! A computer with no monitor plugged in gets one too (see [headless]),
//! for as long as it has none, so there's a desktop to show.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use windows::Win32::Graphics::Gdi::{
    CDS_NORESET, CDS_SET_PRIMARY, CDS_TYPE, CDS_UPDATEREGISTRY, ChangeDisplaySettingsExW, DEVMODEW, DISP_CHANGE_SUCCESSFUL,
    DISPLAY_DEVICE_ATTACHED_TO_DESKTOP, DISPLAY_DEVICE_PRIMARY_DEVICE, DISPLAY_DEVICEW, DM_DISPLAYFREQUENCY, DM_PELSHEIGHT,
    DM_PELSWIDTH, DM_POSITION, ENUM_CURRENT_SETTINGS, EnumDisplayDevicesW, EnumDisplaySettingsW,
};
use windows::core::PCWSTR;

use super::display_driver;
use super::wide;
use crate::capture::{CursorSlot, Latest, Monitor};

/// The virtual display's node: apart from the monitors' (0, 1, ...).
const NODE: u32 = 0x7fff_0000;

/// This turned the driver's device on (for a viewer, or a computer with no
/// monitor), so it's this one's to turn off.
static OURS: AtomicBool = AtomicBool::new(false);
/// It's on for a computer with no monitor plugged in.
static HEADLESS: AtomicBool = AtomicBool::new(false);

/// Whether a virtual display can be made here: the service, with the
/// driver installed and its device off (or on for no one but this).
pub fn available() -> bool {
    super::paths::service_mode()
        && !HEADLESS.load(Ordering::Relaxed)
        && !crate::display_support::under_way()
        && display_driver::version().is_some()
        && (OURS.load(Ordering::Relaxed) || !display_driver::enabled())
}

/// A virtual display is on for a viewer now (not one for no monitor).
pub fn in_use() -> bool {
    OURS.load(Ordering::Relaxed) && !HEADLESS.load(Ordering::Relaxed)
}

pub struct VirtualDisplay {
    pub monitor: Monitor,
    pub asked: (u32, u32, u32),
    pub owner: String,
    /// Its monitor's name ("\\.\DISPLAY3").
    name: String,
    /// Its watching thread's, false to stop it.
    alive: Arc<AtomicBool>,
    /// Whether it's been made the primary display, and the one that was.
    primary: Option<bool>,
    was_primary: Option<String>,
}

impl VirtualDisplay {
    /// Makes one for a screen [width] x [height] pixels, shown [rate] times
    /// a second; its pointer goes to [cursor].
    pub fn new(width: u32, height: u32, _scale: f64, rate: u32, cursor: Arc<CursorSlot>) -> Result<Self> {
        if !available() {
            bail!("this computer can't make a display for the viewer");
        }
        // As the desktop's modes and video encoders take them.
        let (w, h) = (width.max(640) / 8 * 8, height.max(480) / 2 * 2);
        let rate = rate.clamp(30, 240);
        let name = turn_on(w, h, rate)?;
        let (x, y, mw, mh) = rect(&name).unwrap_or((0, 0, w, h));
        logln!("virtual display: {mw}x{mh} at {rate} Hz ({name})");
        super::capture::VIRTUAL_OUTPUTS.lock().unwrap().push(name.clone());
        let latest = Arc::new(Latest::default());
        let alive = Arc::new(AtomicBool::new(true));
        {
            let (name, latest, alive) = (name.clone(), latest.clone(), alive.clone());
            std::thread::Builder::new()
                .name("capture virtual".into())
                .spawn(move || super::capture::watch_named(name, NODE, latest, cursor, alive))?;
        }
        Ok(Self {
            monitor: Monitor { node: NODE, x, y, width: mw, height: mh, latest },
            asked: (width, height, rate),
            owner: String::new(),
            name,
            alive,
            primary: None,
            was_primary: None,
        })
    }

    /// Another size or rate: made again, as its modes are the driver's,
    /// read as its device comes on.
    pub fn reshape(&mut self, _width: u32, _height: u32, _scale: f64, _rate: u32) -> bool {
        false
    }

    /// It's what the viewer's looking at in Game Mode: the primary display
    /// (games open there), and the one that was primary again after.
    pub fn set_primary(&mut self, shown: bool) {
        if self.primary == Some(shown) {
            return;
        }
        self.primary = Some(shown);
        if shown {
            self.was_primary = primary_name().filter(|n| *n != self.name);
            if let Err(e) = make_primary(&self.name) {
                logln!("virtual display: couldn't make it the primary display: {e:#}");
            }
        } else if let Some(old) = self.was_primary.take()
            && let Err(e) = make_primary(&old)
        {
            logln!("virtual display: couldn't give {old} back the primary display: {e:#}");
        }
    }

    /// The pointer to [x], [y] (fractions of it).
    pub fn point(&self, x: f64, y: f64) {
        let (mx, my, w, h) = rect(&self.name).unwrap_or((self.monitor.x, self.monitor.y, self.monitor.width, self.monitor.height));
        super::input::move_to(f64::from(mx) + x * f64::from(w), f64::from(my) + y * f64::from(h));
    }
}

impl Drop for VirtualDisplay {
    fn drop(&mut self) {
        self.alive.store(false, Ordering::Relaxed);
        if self.primary == Some(true)
            && let Some(old) = self.was_primary.take()
        {
            let _ = make_primary(&old);
        }
        super::capture::VIRTUAL_OUTPUTS.lock().unwrap().retain(|n| *n != self.name);
        if OURS.swap(false, Ordering::SeqCst) {
            match display_driver::set_enabled(false) {
                Ok(()) => logln!("virtual display: gone"),
                Err(e) => logln!("virtual display: couldn't take it away: {e:#}"),
            }
        }
    }
}

/// The driver's device on, set up for [w] x [h] at [rate]: its monitor's
/// name once it's on the desktop. Windows lays a new monitor out as it
/// likes (the primary display, the others' modes changed): the monitors are
/// put back as they were, with it to their right.
fn turn_on(w: u32, h: u32, rate: u32) -> Result<String> {
    let before = layout();
    display_driver::prepare(w, h, rate)?;
    if display_driver::turn_on()? {
        OURS.store(true, Ordering::SeqCst);
    }
    let start = Instant::now();
    loop {
        if let Some(name) = driver_monitor() {
            if let Err(e) = arrange(&before, &name, w, h, rate) {
                logln!("virtual display: couldn't put the monitors back as they were: {e:#}");
            }
            return Ok(name);
        }
        if start.elapsed() > Duration::from_secs(10) {
            if OURS.swap(false, Ordering::SeqCst) {
                let _ = display_driver::set_enabled(false);
            }
            bail!("the Virtual Display Driver's monitor didn't come up");
        }
        std::thread::sleep(Duration::from_millis(100));
    }
}

/// A computer with no monitor showing the desktop: the driver's turned on
/// for one at 1920x1080, where it's installed and this is the service.
/// Whether it was.
pub fn headless() -> Result<bool> {
    if !super::paths::service_mode() || display_driver::version().is_none() || HEADLESS.load(Ordering::Relaxed) {
        return Ok(false);
    }
    if display_driver::enabled() && !OURS.load(Ordering::Relaxed) {
        return Ok(false);
    }
    let name = turn_on(1920, 1080, 60)?;
    HEADLESS.store(true, Ordering::Relaxed);
    logln!("no monitor plugged in: showing a virtual one ({name})");
    Ok(true)
}

/// The monitors are [names]: a virtual one made for no monitor goes once
/// there's a real one beside it.
pub fn headless_done(names: &[String]) {
    if !HEADLESS.load(Ordering::Relaxed) {
        return;
    }
    let driver = driver_monitor();
    if names.iter().any(|n| Some(n) != driver.as_ref()) {
        HEADLESS.store(false, Ordering::Relaxed);
        if OURS.swap(false, Ordering::SeqCst) {
            logln!("a monitor is plugged in: the virtual one goes");
            let _ = display_driver::set_enabled(false);
        }
    }
}

/// The driver's monitor on the desktop, by name, if it's there.
fn driver_monitor() -> Option<String> {
    for i in 0.. {
        let mut dd = DISPLAY_DEVICEW { cb: size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        // SAFETY: the display adapters, one at a time, into a sized struct.
        if !unsafe { EnumDisplayDevicesW(PCWSTR::null(), i, &mut dd, 0) }.as_bool() {
            return None;
        }
        if super::from_wide(&dd.DeviceString) == display_driver::ADAPTER_NAME && dd.StateFlags.0 & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP.0 != 0 {
            return Some(super::from_wide(&dd.DeviceName));
        }
    }
    None
}

/// The primary display's name.
fn primary_name() -> Option<String> {
    for i in 0.. {
        let mut dd = DISPLAY_DEVICEW { cb: size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        // SAFETY: as above.
        if !unsafe { EnumDisplayDevicesW(PCWSTR::null(), i, &mut dd, 0) }.as_bool() {
            return None;
        }
        if dd.StateFlags.0 & DISPLAY_DEVICE_PRIMARY_DEVICE.0 != 0 {
            return Some(super::from_wide(&dd.DeviceName));
        }
    }
    None
}

/// A display's current settings.
fn current(name: &str) -> Option<DEVMODEW> {
    let mut mode = DEVMODEW { dmSize: size_of::<DEVMODEW>() as u16, ..Default::default() };
    let n = wide(name);
    // SAFETY: into a sized struct.
    unsafe { EnumDisplaySettingsW(PCWSTR(n.as_ptr()), ENUM_CURRENT_SETTINGS, &mut mode) }.as_bool().then_some(mode)
}

/// Where a display is on the desktop and its size.
fn rect(name: &str) -> Option<(i32, i32, u32, u32)> {
    let mode = current(name)?;
    // SAFETY: a display's settings hold the position member.
    let p = unsafe { mode.Anonymous1.Anonymous2.dmPosition };
    Some((p.x, p.y, mode.dmPelsWidth, mode.dmPelsHeight))
}

fn change(name: &str, mode: &DEVMODEW, flags: CDS_TYPE) -> Result<()> {
    let n = wide(name);
    // SAFETY: a sized struct and a name that outlive the call.
    let r = unsafe { ChangeDisplaySettingsExW(PCWSTR(n.as_ptr()), Some(mode), None, flags, None) };
    if r != DISP_CHANGE_SUCCESSFUL {
        bail!("Windows refused the change to {name} ({})", r.0);
    }
    Ok(())
}

/// The displays on the desktop: each one's name, settings, and whether
/// it's the primary display.
fn layout() -> Vec<(String, DEVMODEW, bool)> {
    let mut list = Vec::new();
    for i in 0.. {
        let mut dd = DISPLAY_DEVICEW { cb: size_of::<DISPLAY_DEVICEW>() as u32, ..Default::default() };
        // SAFETY: as above.
        if !unsafe { EnumDisplayDevicesW(PCWSTR::null(), i, &mut dd, 0) }.as_bool() {
            break;
        }
        if dd.StateFlags.0 & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP.0 == 0 {
            continue;
        }
        let name = super::from_wide(&dd.DeviceName);
        if let Some(mode) = current(&name) {
            list.push((name, mode, dd.StateFlags.0 & DISPLAY_DEVICE_PRIMARY_DEVICE.0 != 0));
        }
    }
    list
}

/// The displays in [before] as they were (modes, places, the primary), and
/// [name] in [w] x [h] at [rate] to their right, at the top.
fn arrange(before: &[(String, DEVMODEW, bool)], name: &str, w: u32, h: u32, rate: u32) -> Result<()> {
    // Windows is still laying the new monitor out for a moment.
    std::thread::sleep(Duration::from_millis(500));
    let mut right = 0i32;
    for (display, mode, primary) in before {
        if display == name {
            continue;
        }
        let mut mode = *mode;
        // SAFETY: the position member, as read.
        let p = unsafe { mode.Anonymous1.Anonymous2.dmPosition };
        right = right.max(p.x + mode.dmPelsWidth as i32);
        mode.dmFields = DM_POSITION | DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
        let flags = if *primary { CDS_UPDATEREGISTRY | CDS_NORESET | CDS_SET_PRIMARY } else { CDS_UPDATEREGISTRY | CDS_NORESET };
        change(display, &mode, flags)?;
    }
    let mut mode = current(name).context("its settings couldn't be read")?;
    mode.dmPelsWidth = w;
    mode.dmPelsHeight = h;
    mode.dmDisplayFrequency = rate;
    mode.Anonymous1.Anonymous2.dmPosition.x = right;
    mode.Anonymous1.Anonymous2.dmPosition.y = 0;
    mode.dmFields = DM_POSITION | DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYFREQUENCY;
    change(name, &mode, CDS_UPDATEREGISTRY | CDS_NORESET)?;
    // SAFETY: no device and no mode: what's been set is applied.
    let r = unsafe { ChangeDisplaySettingsExW(PCWSTR::null(), None, None, CDS_TYPE(0), None) };
    if r != DISP_CHANGE_SUCCESSFUL {
        bail!("Windows didn't apply the layout ({})", r.0);
    }
    Ok(())
}

/// Makes [name] the primary display: it goes to 0,0 and every display
/// moves with it, as display settings do. The whole layout is set at once
/// (Windows refuses a primary display changed one display at a time) and
/// remembered for this set of monitors.
fn make_primary(name: &str) -> Result<()> {
    use windows::Win32::Devices::Display::{
        DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, DISPLAYCONFIG_DEVICE_INFO_HEADER, DISPLAYCONFIG_MODE_INFO, DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE,
        DISPLAYCONFIG_PATH_INFO, DISPLAYCONFIG_SOURCE_DEVICE_NAME, DisplayConfigGetDeviceInfo, GetDisplayConfigBufferSizes, QDC_ONLY_ACTIVE_PATHS,
        QueryDisplayConfig, SDC_ALLOW_CHANGES, SDC_APPLY, SDC_SAVE_TO_DATABASE, SDC_USE_SUPPLIED_DISPLAY_CONFIG, SetDisplayConfig,
    };
    // SAFETY: the active layout read into buffers of the sizes Windows
    // gave, changed, and handed back.
    unsafe {
        let (mut paths_len, mut modes_len) = (0u32, 0u32);
        GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &mut paths_len, &mut modes_len).ok().context("couldn't read the layout")?;
        let mut paths = vec![DISPLAYCONFIG_PATH_INFO::default(); paths_len as usize];
        let mut modes = vec![DISPLAYCONFIG_MODE_INFO::default(); modes_len as usize];
        QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &mut paths_len, paths.as_mut_ptr(), &mut modes_len, modes.as_mut_ptr(), None)
            .ok()
            .context("couldn't read the layout")?;
        paths.truncate(paths_len as usize);
        modes.truncate(modes_len as usize);
        let mut origin = None;
        for p in &paths {
            let mut source = DISPLAYCONFIG_SOURCE_DEVICE_NAME {
                header: DISPLAYCONFIG_DEVICE_INFO_HEADER {
                    r#type: DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME,
                    size: size_of::<DISPLAYCONFIG_SOURCE_DEVICE_NAME>() as u32,
                    adapterId: p.sourceInfo.adapterId,
                    id: p.sourceInfo.id,
                },
                ..Default::default()
            };
            if DisplayConfigGetDeviceInfo(&mut source.header) == 0 && super::from_wide(&source.viewGdiDeviceName) == name {
                let mode = modes.get(p.sourceInfo.Anonymous.modeInfoIdx as usize).context("its mode isn't in the layout")?;
                origin = Some(mode.Anonymous.sourceMode.position);
            }
        }
        let origin = origin.with_context(|| format!("{name} isn't in the layout"))?;
        for m in modes.iter_mut().filter(|m| m.infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE) {
            m.Anonymous.sourceMode.position.x -= origin.x;
            m.Anonymous.sourceMode.position.y -= origin.y;
        }
        let r = SetDisplayConfig(Some(&paths), Some(&modes), SDC_APPLY | SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_SAVE_TO_DATABASE | SDC_ALLOW_CHANGES);
        if r != 0 {
            bail!("Windows didn't take the new layout ({r})");
        }
    }
    Ok(())
}
