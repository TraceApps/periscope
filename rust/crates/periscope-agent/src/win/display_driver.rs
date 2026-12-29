//! The Virtual Display Driver (github.com/VirtualDrivers/Virtual-Display-Driver),
//! an Indirect Display driver that gives Windows monitors that aren't
//! there: what a virtual display for the viewer needs here (see
//! virtual_display.rs). Its device is one Windows makes up itself
//! (Root\MttVDD), installed as `devcon install` would: the device made,
//! then the driver put on it.
//!
//! It always has at least one monitor while its device is on, so the
//! device is turned on for a virtual display and off when it goes (and
//! stays off across restarts). Its monitors' modes come from its settings
//! file, vdd_settings.xml, read each time it starts: the viewer's size is
//! written there first.
//!
//! Someone who installed it themselves keeps their setup: its settings stay
//! where they put them, and a device they had on is left on.

use std::path::{Path, PathBuf};

use anyhow::{Context, Result, bail};
use windows::Win32::Devices::DeviceAndDriverInstallation::{
    CM_DEVNODE_STATUS_FLAGS, CM_Get_DevNode_Status, CM_PROB, CM_PROB_DISABLED, CR_SUCCESS, DICD_GENERATE_ID, DICS_DISABLE,
    DICS_ENABLE, DICS_FLAG_GLOBAL, DIF_PROPERTYCHANGE, DIF_REGISTERDEVICE, DIF_REMOVE, DIGCF_PRESENT, GUID_DEVCLASS_DISPLAY, HDEVINFO,
    INSTALLFLAG_FORCE, INSTALLFLAG_NONINTERACTIVE, SP_CLASSINSTALL_HEADER, SP_DEVINFO_DATA, SP_PROPCHANGE_PARAMS, SPDRP_DRIVER, SPDRP_HARDWAREID,
    SetupDiCallClassInstaller, SetupDiCreateDeviceInfoList, SetupDiCreateDeviceInfoW, SetupDiDestroyDeviceInfoList,
    SetupDiEnumDeviceInfo, SetupDiGetClassDevsW, SetupDiGetDeviceRegistryPropertyW, SetupDiSetClassInstallParamsW,
    SetupDiSetDeviceRegistryPropertyW, UpdateDriverForPlugAndPlayDevicesW,
};
use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;
use windows::core::PCWSTR;

use super::wide;

/// The device Windows makes up for it.
const HARDWARE_ID: &str = r"Root\MttVDD";
/// What its monitors' adapter is called (EnumDisplayDevices).
pub const ADAPTER_NAME: &str = "Virtual Display Driver";
/// Where it keeps where its settings are.
const SETTINGS_KEY: &str = r"SOFTWARE\MikeTheTech\VirtualDisplayDriver";
/// Its settings' folder when nothing says otherwise.
const DEFAULT_FOLDER: &str = r"C:\VirtualDisplayDriver";

/// A list of devices, let go when dropped.
struct DeviceList(HDEVINFO);

impl Drop for DeviceList {
    fn drop(&mut self) {
        // SAFETY: a list this made, destroyed once.
        unsafe {
            let _ = SetupDiDestroyDeviceInfoList(self.0);
        }
    }
}

/// The driver's devices (one, unless an install was cut short before):
/// the list they're in and their entries there.
struct Devices {
    list: DeviceList,
    infos: Vec<SP_DEVINFO_DATA>,
}

impl Devices {
    fn first(&self) -> Option<&SP_DEVINFO_DATA> {
        self.infos.first()
    }
}

/// The installed devices, if there are any.
fn devices() -> Option<Devices> {
    // SAFETY: the display devices Windows made up, read and let go.
    unsafe {
        let list = DeviceList(SetupDiGetClassDevsW(Some(&GUID_DEVCLASS_DISPLAY), PCWSTR(wide("ROOT").as_ptr()), None, DIGCF_PRESENT).ok()?);
        let mut infos = Vec::new();
        for index in 0.. {
            let mut info = SP_DEVINFO_DATA { cbSize: size_of::<SP_DEVINFO_DATA>() as u32, ..Default::default() };
            if SetupDiEnumDeviceInfo(list.0, index, &mut info).is_err() {
                break;
            }
            let ids = property(&list, &info, SPDRP_HARDWAREID).unwrap_or_default();
            if ids.split('\0').any(|id| id.eq_ignore_ascii_case(HARDWARE_ID)) {
                infos.push(info);
            }
        }
        (!infos.is_empty()).then_some(Devices { list, infos })
    }
}

/// A device's text property (several, a multi-string, joined by NULs).
fn property(list: &DeviceList, info: &SP_DEVINFO_DATA, which: windows::Win32::Devices::DeviceAndDriverInstallation::SETUP_DI_REGISTRY_PROPERTY) -> Option<String> {
    let mut buf = vec![0u8; 2048];
    let mut needed = 0u32;
    // SAFETY: into a buffer of the size given.
    unsafe { SetupDiGetDeviceRegistryPropertyW(list.0, info, which, None, Some(&mut buf), Some(&mut needed)).ok()? };
    let wide: Vec<u16> = buf[..(needed as usize).min(buf.len())].chunks_exact(2).map(|b| u16::from_le_bytes([b[0], b[1]])).collect();
    Some(String::from_utf16_lossy(&wide).trim_end_matches('\0').to_owned())
}

/// The installed driver's version (its INF's DriverVer), if it's installed.
pub fn version() -> Option<String> {
    let d = devices()?;
    let key = property(&d.list, d.first()?, SPDRP_DRIVER)?;
    crate::machine::registry(HKEY_LOCAL_MACHINE, &format!(r"SYSTEM\CurrentControlSet\Control\Class\{key}"), "DriverVersion")
}

/// Whether its device is on (its monitors there).
pub fn enabled() -> bool {
    let Some(d) = devices() else { return false };
    d.infos.iter().any(|info| {
        let mut status = CM_DEVNODE_STATUS_FLAGS(0);
        let mut problem = CM_PROB(0);
        // SAFETY: a device of the list just read.
        let r = unsafe { CM_Get_DevNode_Status(&mut status, &mut problem, info.DevInst, 0) };
        r == CR_SUCCESS && problem != CM_PROB_DISABLED
    })
}

/// Turns its device on or off, for good (across restarts) until changed.
pub fn set_enabled(on: bool) -> Result<()> {
    let d = devices().context("the Virtual Display Driver isn't installed")?;
    for info in &d.infos {
        change_state(&d.list, info, on)?;
    }
    Ok(())
}

fn change_state(list: &DeviceList, info: &SP_DEVINFO_DATA, on: bool) -> Result<()> {
    let params = SP_PROPCHANGE_PARAMS {
        ClassInstallHeader: SP_CLASSINSTALL_HEADER { cbSize: size_of::<SP_CLASSINSTALL_HEADER>() as u32, InstallFunction: DIF_PROPERTYCHANGE },
        StateChange: if on { DICS_ENABLE } else { DICS_DISABLE },
        Scope: DICS_FLAG_GLOBAL,
        HwProfile: 0,
    };
    // SAFETY: the parameters' header heads the struct, sized as it is.
    unsafe {
        SetupDiSetClassInstallParamsW(list.0, Some(info), Some(&params.ClassInstallHeader), size_of::<SP_PROPCHANGE_PARAMS>() as u32)
            .context("couldn't ask for the display driver's device to change")?;
        SetupDiCallClassInstaller(DIF_PROPERTYCHANGE, list.0, Some(info))
            .with_context(|| format!("couldn't turn the display driver's device {}", if on { "on" } else { "off" }))?;
    }
    Ok(())
}

/// What Windows says when it would ask whoever installs the driver whether
/// to trust its publisher, and mustn't (the install is told to ask nothing:
/// the service's worker is in the signed-in person's session, where Windows
/// would otherwise put its question in front of them).
const TRUST_NOT_ESTABLISHED: u32 = 0xE000_0242;

/// Installs the driver whose INF is at [inf] (its catalog beside it): its
/// device made if there's none yet, then the driver put on it (an older one
/// replaced). Whether Windows needs a restart to finish.
pub fn install(inf: &Path) -> Result<bool> {
    let made = devices().is_none();
    if made {
        // SAFETY: a new entry in a list of this one's, registered with
        // Windows, then let go with the list.
        unsafe {
            let list = DeviceList(SetupDiCreateDeviceInfoList(Some(&GUID_DEVCLASS_DISPLAY), None).context("couldn't start a device list")?);
            let mut info = SP_DEVINFO_DATA { cbSize: size_of::<SP_DEVINFO_DATA>() as u32, ..Default::default() };
            SetupDiCreateDeviceInfoW(
                list.0,
                PCWSTR(wide("Display").as_ptr()),
                &GUID_DEVCLASS_DISPLAY,
                PCWSTR::null(),
                None,
                DICD_GENERATE_ID,
                Some(&mut info),
            )
            .context("couldn't make the display driver's device")?;
            let ids: Vec<u8> = HARDWARE_ID.encode_utf16().chain([0, 0]).flat_map(u16::to_le_bytes).collect();
            SetupDiSetDeviceRegistryPropertyW(list.0, &mut info, SPDRP_HARDWAREID, Some(&ids)).context("couldn't name the display driver's device")?;
            SetupDiCallClassInstaller(DIF_REGISTERDEVICE, list.0, Some(&info)).context("couldn't register the display driver's device")?;
        }
    }
    let result = put_driver(inf).or_else(|e| {
        // Windows would ask someone to trust its publisher first: the
        // publisher of this driver (the zip's own, checked against its
        // checksum) is trusted, and it's tried again.
        if e.code().0 as u32 != TRUST_NOT_ESTABLISHED {
            return Err(anyhow::Error::new(e));
        }
        trust_publisher(&inf.with_file_name("mttvdd.cat"))?;
        put_driver(inf).map_err(anyhow::Error::new)
    });
    if result.is_err() && made {
        remove(0);
    }
    let reboot = result.context("Windows didn't install the display driver")?;
    // One device: any more (left by an install cut short) go.
    remove(1);
    Ok(reboot)
}

/// The driver at [inf] put on its device, asking nobody anything (it fails
/// instead): whether a restart is needed.
fn put_driver(inf: &Path) -> windows::core::Result<bool> {
    let mut reboot = windows::core::BOOL(0);
    let path = wide(&inf.to_string_lossy());
    // SAFETY: strings that outlive the call.
    unsafe {
        UpdateDriverForPlugAndPlayDevicesW(
            None,
            PCWSTR(wide(HARDWARE_ID).as_ptr()),
            PCWSTR(path.as_ptr()),
            INSTALLFLAG_FORCE | INSTALLFLAG_NONINTERACTIVE,
            Some(&mut reboot),
        )?
    };
    Ok(reboot.as_bool())
}

/// Takes away its devices past the first [keep].
fn remove(keep: usize) {
    if let Some(d) = devices() {
        for info in d.infos.iter().skip(keep) {
            // SAFETY: a device of the list just read.
            unsafe {
                let _ = SetupDiCallClassInstaller(DIF_REMOVE, d.list.0, Some(info));
            }
        }
    }
}

/// Who signed the driver's catalog at [cat], added to the computer's
/// Trusted Publishers, as installing it by hand and saying "Always trust"
/// would: only the SignPath Foundation, which signs it (the catalog is the
/// one in the zip checked against its checksum).
fn trust_publisher(cat: &Path) -> Result<()> {
    use windows::Win32::Security::Cryptography::{
        CERT_NAME_SIMPLE_DISPLAY_TYPE, CERT_OPEN_STORE_FLAGS, CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED, CERT_QUERY_FORMAT_FLAG_ALL,
        CERT_QUERY_OBJECT_FILE, CERT_STORE_ADD_REPLACE_EXISTING, CERT_STORE_PROV_SYSTEM_W, CERT_SYSTEM_STORE_LOCAL_MACHINE,
        CertAddCertificateContextToStore, CertCloseStore, CertEnumCertificatesInStore, CertFreeCertificateContext,
        CertGetNameStringW, CertOpenStore, CryptQueryObject, HCERTSTORE,
    };
    const SIGNER: &str = "SignPath Foundation";
    let path = wide(&cat.to_string_lossy());
    // SAFETY: the catalog's certificates, gone through one by one (each
    // context handed back is freed by the next call, or here), then closed.
    unsafe {
        let mut store = HCERTSTORE::default();
        CryptQueryObject(
            CERT_QUERY_OBJECT_FILE,
            path.as_ptr().cast(),
            // As the signed message it is (asked for as anything, it's
            // read as the list inside, without its signers).
            CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED,
            CERT_QUERY_FORMAT_FLAG_ALL,
            0,
            None,
            None,
            None,
            Some(&mut store),
            None,
            None,
        )
        .context("couldn't read the driver's signature")?;
        let mut cert = CertEnumCertificatesInStore(store, None);
        while !cert.is_null() {
            let mut name = [0u16; 256];
            let len = CertGetNameStringW(cert, CERT_NAME_SIMPLE_DISPLAY_TYPE, 0, None, Some(&mut name));
            if String::from_utf16_lossy(&name[..(len as usize).saturating_sub(1)]) == SIGNER {
                break;
            }
            cert = CertEnumCertificatesInStore(store, Some(cert));
        }
        let result = (|| -> Result<()> {
            anyhow::ensure!(!cert.is_null(), "the driver isn't signed by the {SIGNER}, so it wasn't trusted");
            let publishers = CertOpenStore(
                CERT_STORE_PROV_SYSTEM_W,
                Default::default(),
                None,
                CERT_OPEN_STORE_FLAGS(CERT_SYSTEM_STORE_LOCAL_MACHINE),
                Some(wide("TrustedPublisher").as_ptr().cast()),
            )
            .context("couldn't open the computer's Trusted Publishers")?;
            let added = CertAddCertificateContextToStore(Some(publishers), cert, CERT_STORE_ADD_REPLACE_EXISTING, None);
            let _ = CertCloseStore(Some(publishers), 0);
            added.context("couldn't add the driver's publisher to Trusted Publishers")?;
            logln!("virtual displays: the {SIGNER} added to Trusted Publishers, as Windows asks before installing its driver");
            Ok(())
        })();
        if !cert.is_null() {
            let _ = CertFreeCertificateContext(Some(cert));
        }
        let _ = CertCloseStore(Some(store), 0);
        result
    }
}

/// Its settings' folder: where its registry entry says, or its own default.
fn settings_folder() -> PathBuf {
    crate::machine::registry(HKEY_LOCAL_MACHINE, SETTINGS_KEY, "VDDPATH").map_or_else(|| PathBuf::from(DEFAULT_FOLDER), PathBuf::from)
}

/// Where its settings are kept when they're the agent's.
fn own_folder() -> PathBuf {
    crate::os::config_dir().join("virtual-display")
}

/// Its settings kept with the agent's, when nobody has set them up before
/// (no registry entry, no default folder).
pub fn adopt_settings() -> Result<()> {
    if crate::machine::registry(HKEY_LOCAL_MACHINE, SETTINGS_KEY, "VDDPATH").is_some() || Path::new(DEFAULT_FOLDER).exists() {
        return Ok(());
    }
    let dir = own_folder();
    let_driver_read(&dir)?;
    write_settings(&dir, 1920, 1080, 60)?;
    set_registry(SETTINGS_KEY, "VDDPATH", &dir.to_string_lossy())
}

/// The agent's folder for them, made if need be: only administrators may
/// change it, and the driver (Local Service) may read it.
fn let_driver_read(dir: &Path) -> Result<()> {
    super::system::lock_down(dir)?;
    // S-1-5-19 is Local Service, S-1-5-32-545 the Users group.
    let status = std::process::Command::new("icacls")
        .arg(dir)
        .args(["/grant", "*S-1-5-19:(OI)(CI)RX", "/grant", "*S-1-5-32-545:(OI)(CI)RX"])
        .stdout(std::process::Stdio::null())
        .status()
        .context("couldn't run icacls")?;
    anyhow::ensure!(status.success(), "couldn't let the display driver read {}", dir.display());
    Ok(())
}

/// Writes a REG_SZ value under HKLM, making the key if need be.
fn set_registry(key: &str, name: &str, value: &str) -> Result<()> {
    use windows::Win32::System::Registry::{HKEY, KEY_WRITE, REG_OPTION_NON_VOLATILE, REG_SZ, RegCloseKey, RegCreateKeyExW, RegSetValueExW};
    let mut hkey = HKEY::default();
    let (key, name) = (wide(key), wide(name));
    let data: Vec<u8> = value.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect();
    // SAFETY: a key opened, written and closed here.
    unsafe {
        RegCreateKeyExW(HKEY_LOCAL_MACHINE, PCWSTR(key.as_ptr()), None, PCWSTR::null(), REG_OPTION_NON_VOLATILE, KEY_WRITE, None, &mut hkey, None)
            .ok()
            .context("couldn't write the display driver's registry entry")?;
        let r = RegSetValueExW(hkey, PCWSTR(name.as_ptr()), None, REG_SZ, Some(&data));
        let _ = RegCloseKey(hkey);
        r.ok().context("couldn't write the display driver's registry entry")
    }
}

/// Sets its next monitor up for [width] x [height] at [rate] a second: one
/// monitor, offered that mode (and the usual rates). Read as its device
/// comes on.
pub fn prepare(width: u32, height: u32, rate: u32) -> Result<()> {
    static READABLE: std::sync::Once = std::sync::Once::new();
    let dir = settings_folder();
    // The agent's folder goes when it's uninstalled, and the driver and its
    // registry entry stay: made again by an agent installed later, the driver
    // couldn't read it, and every display came out 1920x1080.
    if dir.as_os_str().eq_ignore_ascii_case(own_folder().as_os_str()) {
        READABLE.call_once(|| {
            if let Err(e) = let_driver_read(&dir) {
                logln!("virtual display: {e:#}");
            }
        });
    }
    write_settings(&dir, width, height, rate)
}

/// The settings file for one monitor of [width] x [height], at [rate] and
/// the usual rates; anything else in a file that's there already (its
/// GPU, its options) is kept.
fn write_settings(dir: &Path, width: u32, height: u32, rate: u32) -> Result<()> {
    let path = dir.join("vdd_settings.xml");
    let old = std::fs::read_to_string(&path).unwrap_or_default();
    std::fs::create_dir_all(dir).with_context(|| format!("couldn't make {}", dir.display()))?;
    std::fs::write(&path, settings_text(&old, width, height, rate)).with_context(|| format!("couldn't write {}", path.display()))
}

/// [old] (a settings file, or nothing) with one monitor, the mode asked
/// for, and refresh rates that include [rate].
pub(crate) fn settings_text(old: &str, width: u32, height: u32, rate: u32) -> String {
    let mut rates = vec![60, 90, 120, 144, 165, 240];
    if !rates.contains(&rate) {
        rates.push(rate);
        rates.sort_unstable();
    }
    let monitors = "<monitors>\n        <count>1</count>\n    </monitors>".to_owned();
    let global = format!(
        "<global>\n{}\n    </global>",
        rates.iter().map(|r| format!("        <g_refresh_rate>{r}</g_refresh_rate>")).collect::<Vec<_>>().join("\n")
    );
    let resolutions = format!(
        "<resolutions>\n        <resolution>\n            <width>{width}</width>\n            <height>{height}</height>\n            <refresh_rate>{rate}</refresh_rate>\n        </resolution>\n    </resolutions>"
    );
    // Someone's own file: only these parts of it change. Its GPU, its
    // options and whatever a newer driver has (HDR, the pointer) stay.
    if let Some(end) = old.rfind("</vdd_settings>") {
        let mut text = old[..end].trim_end().to_owned();
        for (tag, part) in [("monitors", &monitors), ("global", &global), ("resolutions", &resolutions)] {
            let (open, close) = (format!("<{tag}>"), format!("</{tag}>"));
            match (text.find(&open), text.find(&close)) {
                (Some(a), Some(b)) if a < b => text.replace_range(a..b + close.len(), part),
                _ => text.push_str(&format!("\n    {part}")),
            }
        }
        return format!("{text}\n</vdd_settings>\n");
    }
    let gpu = "<gpu>\n        <friendlyname>default</friendlyname>\n    </gpu>";
    let options = "<options>\n        <CustomEdid>false</CustomEdid>\n        <PreventSpoof>false</PreventSpoof>\n        <EdidCeaOverride>false</EdidCeaOverride>\n        <HardwareCursor>true</HardwareCursor>\n        <SDR10bit>false</SDR10bit>\n        <HDRPlus>false</HDRPlus>\n        <logging>false</logging>\n        <debuglogging>false</debuglogging>\n    </options>";
    format!("<?xml version='1.0' encoding='utf-8'?>\n<vdd_settings>\n    {monitors}\n    {gpu}\n    {global}\n    {resolutions}\n    {options}\n</vdd_settings>\n")
}

/// Turns it on (for a virtual display) when it's installed and off, and
/// says whether this turned it on: one that someone had on already is
/// theirs, and left on.
pub fn turn_on() -> Result<bool> {
    if devices().is_none() {
        bail!("the Virtual Display Driver isn't installed");
    }
    if enabled() {
        return Ok(false);
    }
    set_enabled(true)?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_have_the_mode_and_keep_the_rest() {
        let old = "<vdd_settings><gpu><friendlyname>NVIDIA</friendlyname></gpu><options><logging>true</logging></options></vdd_settings>";
        let text = settings_text(old, 2400, 1080, 120);
        assert!(text.contains("<count>1</count>"));
        assert!(text.contains("<width>2400</width>") && text.contains("<height>1080</height>"));
        assert!(text.contains("<friendlyname>NVIDIA</friendlyname>"));
        assert!(text.contains("<logging>true</logging>"));
        // A newer driver's file, whose options are in parts of their own.
        let newer = "<?xml version='1.0'?>\n<vdd_settings>\n<monitors>\n<count>3</count>\n</monitors>\n<global><g_refresh_rate>50</g_refresh_rate></global>\n<cursor><HardwareCursor>false</HardwareCursor></cursor>\n<hdr_advanced><enabled>true</enabled></hdr_advanced>\n</vdd_settings>";
        let text = settings_text(newer, 2400, 1080, 120);
        assert!(text.contains("<count>1</count>") && !text.contains("<count>3</count>") && !text.contains(">50<"));
        assert!(text.contains("<width>2400</width>"));
        assert!(text.contains("<cursor><HardwareCursor>false</HardwareCursor></cursor>"));
        assert!(text.contains("<hdr_advanced><enabled>true</enabled></hdr_advanced>"));
        // Written again, it's the same: nothing piles up.
        assert_eq!(settings_text(&text, 2400, 1080, 120), text);
        assert!(text.trim_end().ends_with("</vdd_settings>") && text.matches("</vdd_settings>").count() == 1);
        let text = settings_text("", 1280, 720, 75);
        assert!(text.contains("<g_refresh_rate>75</g_refresh_rate>"));
        assert!(text.contains("<HardwareCursor>true</HardwareCursor>"));
    }
}
