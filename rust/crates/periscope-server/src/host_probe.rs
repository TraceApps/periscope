//! What a saved host runs and its MAC address, asked over the web terminal's
//! own SSH connection once it has signed in, as the app asks over its own
//! (lib/features/hosts/model/host_os.dart, lib/features/wake/mac_lookup.dart):
//! the same commands, read the same way. design/host-probe.json holds the
//! commands and the cases both test suites run.

use serde_json::{Value, json};

/// Run on anything POSIX; sections are marked, so a missing tool just
/// leaves its section empty (the app's osProbeCommand).
pub const OS_COMMAND: &str = concat!(
    r#"PATH="$PATH:/usr/sbin:/sbin:/usr/local/sbin"; export PATH; "#,
    "echo @@OSRELEASE; cat /etc/os-release 2>/dev/null; ",
    "echo @@UNAME; uname -srm 2>/dev/null; ",
    "echo @@SWVERS; sw_vers 2>/dev/null; ",
    "echo @@DEVICE; ",
    r#"if [ "$(uname -s)" != Darwin ]; then "#,
    r#"for k in productid firmver buildno extendno DD_BOARD; do "#,
    r#"echo "nvram.$k=$(nvram get $k 2>/dev/null)"; done; fi; "#,
    r#"[ -r /tmp/sysinfo/model ] && echo "model=$(cat /tmp/sysinfo/model)"; "#,
    r#"[ -r /etc/board.info ] && grep "^board.name=" /etc/board.info "#,
    r#"| sed "s/^board.name=/ubnt.board=/"; "#,
    r#"echo "ubnt.model=$(ubnt-device-info model 2>/dev/null)"; "#,
    r#"[ -d /opt/vyatta ] && echo edgeos=1; "#,
    r#"[ -r /etc/platform ] && echo "platform=$(cat /etc/platform)"; "#,
    r#"[ -r /etc/version ] && echo "etcversion=$(head -n1 /etc/version)"; "#,
    r#"echo "opnsense=$(opnsense-version 2>/dev/null)"; "#,
    r#"[ -r /etc.defaults/VERSION ] && "#,
    r#"sed -n 's/^\([a-z_]*\)="\(.*\)"$/syno.\1=\2/p' /etc.defaults/VERSION; "#,
    r#"[ -r /proc/sys/kernel/syno_hw_version ] && "#,
    r#"echo "syno.model=$(cat /proc/sys/kernel/syno_hw_version)"; "#,
    r#"echo "qnap.model=$(getcfg System Model 2>/dev/null)"; "#,
    r#"[ -d /home/pi/firewalla ] && echo firewalla=1; "#,
    "echo @@END",
);

/// Windows' own `ver`, for a machine whose shell isn't POSIX.
pub const WINDOWS_COMMAND: &str = "cmd /c ver";

/// The MAC of the interface holding the default route, on Linux (the app's
/// macCommand).
pub const MAC_COMMAND: &str = concat!(
    r#"d=$(ip route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}'); "#,
    r#"[ -n "$d" ] && cat "/sys/class/net/$d/address""#,
);

/// Where a terminal's shell is, for shells that don't report it (OSC 7): the
/// shell and this command are both children of the one sshd process
/// serving the connection, and the shell is the one with a terminal. Linux
/// only (/proc); elsewhere it prints nothing (the app's shellFolderCommand).
pub const FOLDER_COMMAND: &str = concat!(
    r#"p=$(ps -o pid=,tty= --ppid $PPID 2>/dev/null | awk '$2 != "?" {print $1; exit}'); "#,
    r#"[ -n "$p" ] && readlink "/proc/$p/cwd""#,
);

/// Reads [FOLDER_COMMAND]'s output: an absolute path, on one line.
pub fn parse_folder(out: &str) -> Option<String> {
    let path = out.trim();
    (path.starts_with('/') && !path.contains('\n')).then(|| path.to_owned())
}

/// What a host runs, as the app's HostOs reads it.
#[derive(Debug, Clone, PartialEq)]
pub struct Os {
    pub id: String,
    pub name: String,
    pub version: Option<String>,
    pub kernel: Option<String>,
    pub arch: Option<String>,
}

impl Os {
    /// As a saved host's options keep it, and the app mirrors it: its logo
    /// id and its name (no control characters, which the options' check
    /// refuses; 80 characters at most).
    pub fn saved(&self) -> Value {
        let name: String = self.name.chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
        json!({ "id": self.id, "name": name.trim().chars().take(80).collect::<String>() })
    }

    /// Whether an id fits a saved host's options (as the app checks before
    /// sending one).
    pub fn savable(&self) -> bool {
        (1..=40).contains(&self.id.len()) && self.id.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'.' | b'_' | b'-'))
    }
}

fn section<'a>(out: &'a str, name: &str) -> &'a str {
    let marker = format!("@@{name}");
    let Some(start) = out.find(&marker) else { return "" };
    let Some(nl) = out[start..].find('\n') else { return "" };
    let from = start + nl + 1;
    let end = out[from..].find("@@").map(|e| from + e).unwrap_or(out.len());
    out[from..end].trim()
}

fn pairs(text: &str, sep: char) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|line| {
            let at = line.find(sep)?;
            (at > 0).then(|| (line[..at].trim().to_owned(), line[at + 1..].trim().to_owned()))
        })
        .collect()
}

fn get<'a>(m: &'a [(String, String)], k: &str) -> Option<&'a str> {
    // The last one, as the app's map keeps.
    m.iter().rev().find(|(key, _)| key == k).map(|(_, v)| v.as_str())
}

/// Reads [OS_COMMAND]'s output, or None if it didn't run (a Windows shell).
pub fn parse_os_probe(out: &str) -> Option<Os> {
    if !out.contains("@@UNAME") {
        return None;
    }
    let release: Vec<(String, String)> = pairs(section(out, "OSRELEASE"), '=')
        .into_iter()
        .map(|(k, v)| {
            let quoted = v.len() >= 2 && (v.starts_with('"') || v.starts_with('\'')) && v.ends_with(&v[..1]);
            (k, if quoted { v[1..v.len() - 1].to_owned() } else { v })
        })
        .collect();
    let uname: Vec<&str> = section(out, "UNAME").split_whitespace().collect();
    let sw = pairs(section(out, "SWVERS"), ':');
    let kernel = (uname.len() >= 2).then(|| format!("{} {}", uname[0], uname[1]));
    let arch = (uname.len() >= 3).then(|| uname[uname.len() - 1].to_owned());
    let device = pairs(section(out, "DEVICE"), '=');
    if let Some(os) = device_os(&device, &release, &kernel, &arch) {
        return Some(os);
    }
    let os = |id: String, name: String, version: Option<String>| Os { id, name, version, kernel: kernel.clone(), arch: arch.clone() };
    if let Some(product) = get(&sw, "ProductName").filter(|p| !p.is_empty()) {
        let version = get(&sw, "ProductVersion").map(str::to_owned);
        let name = match &version {
            Some(v) => format!("{product} {v}"),
            None => product.to_owned(),
        };
        return Some(os("macos".into(), name, version));
    }
    if let Some(id) = get(&release, "ID").filter(|i| !i.is_empty()) {
        let name = match get(&release, "PRETTY_NAME") {
            Some(p) => p.to_owned(),
            None => [Some(get(&release, "NAME").unwrap_or(id)), get(&release, "VERSION")].into_iter().flatten().collect::<Vec<_>>().join(" "),
        };
        let version = get(&release, "VERSION_ID").or_else(|| get(&release, "BUILD_ID")).map(str::to_owned);
        return Some(os(id.to_lowercase(), name, version));
    }
    let system = *uname.first()?;
    if system.is_empty() {
        return None;
    }
    let id = match system.to_lowercase().as_str() {
        "darwin" => "macos".to_owned(),
        other => other.to_owned(),
    };
    Some(os(id, if system == "Darwin" { "macOS".into() } else { system.to_owned() }, None))
}

/// A router or NAS, from the probe's @@DEVICE section: its maker, model and
/// firmware (the app's _deviceOs). None for an ordinary machine.
fn device_os(r: &[(String, String)], release: &[(String, String)], kernel: &Option<String>, arch: &Option<String>) -> Option<Os> {
    let v = |k: &str| get(r, k).map(str::trim).filter(|x| !x.is_empty()).map(str::to_owned);
    let os = |id: &str, name: String, version: Option<String>| Some(Os { id: id.into(), name, version, kernel: kernel.clone(), arch: arch.clone() });
    if let Some(dd) = v("nvram.DD_BOARD") {
        return os("ddwrt", format!("DD-WRT ({dd})"), None);
    }
    if let (Some(asus), Some(firmver)) = (v("nvram.productid"), v("nvram.firmver")) {
        let build = [Some(firmver), v("nvram.buildno")].into_iter().flatten().collect::<Vec<_>>().join(".");
        let version = match v("nvram.extendno") {
            Some(ext) => format!("{build}_{ext}"),
            None => build,
        };
        return os("asus", format!("ASUS {asus}"), Some(version));
    }
    if v("platform").unwrap_or_default().to_lowercase().contains("pfsense") {
        let ver = v("etcversion");
        let name = ver.as_ref().map_or("pfSense".to_owned(), |x| format!("pfSense {x}"));
        return os("pfsense", name, ver);
    }
    if let Some(opn) = v("opnsense") {
        let name = if opn.starts_with("OPNsense") { opn } else { format!("OPNsense {opn}") };
        let version = name.split(' ').nth(1).map(str::to_owned);
        return os("opnsense", name, version);
    }
    let ubnt = v("ubnt.model").or_else(|| v("ubnt.board"));
    if ubnt.is_some() || get(r, "edgeos").is_some() {
        return os("ubiquiti", format!("Ubiquiti {}", ubnt.unwrap_or_else(|| "EdgeRouter".into())), None);
    }
    if let Some(syno) = v("syno.os_name") {
        let ver = v("syno.productversion");
        let inner = match &ver {
            Some(x) => format!("({syno} {x})"),
            None => format!("({syno})"),
        };
        let name = [Some("Synology".to_owned()), v("syno.model"), Some(inner)].into_iter().flatten().collect::<Vec<_>>().join(" ");
        return os("synology", name, ver);
    }
    if let Some(qnap) = v("qnap.model") {
        return os("qnap", format!("QNAP {qnap}"), None);
    }
    if get(r, "firewalla").is_some() {
        return os("firewalla", "Firewalla".into(), None);
    }
    // OpenWrt and its forks on a known maker's hardware.
    let model = v("model")?;
    let rid = get(release, "ID").map(str::to_lowercase);
    if rid.is_none() || matches!(rid.as_deref(), Some("openwrt" | "turrisos")) {
        let os_name = get(release, "PRETTY_NAME").unwrap_or("OpenWrt");
        let id = maker_of(&model).map(str::to_owned).or(rid).unwrap_or_else(|| "openwrt".into());
        return os(&id, format!("{model} ({os_name})"), get(release, "VERSION_ID").map(str::to_owned));
    }
    None
}

/// The logo id for the maker a router model starts with (the app's _makerOf).
fn maker_of(model: &str) -> Option<&'static str> {
    const MAKERS: [(&str, &str); 16] = [
        ("tp-link", "tplink"),
        ("tplink", "tplink"),
        ("netgear", "netgear"),
        ("linksys", "linksys"),
        ("gl.inet", "gldotinet"),
        ("gl-inet", "gldotinet"),
        ("glinet", "gldotinet"),
        ("xiaomi", "xiaomi"),
        ("asus", "asus"),
        ("ubiquiti", "ubiquiti"),
        ("huawei", "huawei"),
        ("cisco", "cisco"),
        ("avm", "avm"),
        ("fritz", "avm"),
        ("mikrotik", "mikrotik"),
        ("fortinet", "fortinet"),
    ];
    let m = model.to_lowercase();
    MAKERS.iter().find(|(k, _)| m.starts_with(k)).map(|(_, id)| *id)
}

/// Reads `ver` on Windows: "Microsoft Windows [Version 10.0.22631.4317]".
/// Build 22000 and up is Windows 11, which still calls itself 10.0.
pub fn parse_windows_ver(out: &str) -> Option<Os> {
    let at = out.find("Windows [Version ")? + "Windows [Version ".len();
    let rest = &out[at..];
    let inner = &rest[..rest.find(']')?];
    let parts: Vec<&str> = inner.split('.').collect();
    if !(3..=4).contains(&parts.len()) || !parts.iter().all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit())) {
        return None;
    }
    let major: u32 = parts[0].parse().ok()?;
    let build: u32 = parts[2].parse().ok()?;
    let name = if major == 10 { if build >= 22000 { "Windows 11" } else { "Windows 10" } } else { "Windows" };
    Some(Os { id: "windows".into(), name: name.into(), version: Some(format!("build {build}")), kernel: Some(inner.to_owned()), arch: None })
}

/// Reads [MAC_COMMAND]'s output: the MAC in the app's form (lower case,
/// colons), or None (none found, or a loopback's zeros).
pub fn parse_mac(out: &str) -> Option<String> {
    let hex: String = out.trim().chars().filter(char::is_ascii_hexdigit).collect::<String>().to_lowercase();
    if hex.len() != 12 {
        return None;
    }
    let mac = (0..12).step_by(2).map(|i| &hex[i..i + 2]).collect::<Vec<_>>().join(":");
    (mac != "00:00:00:00:00:00").then_some(mac)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_every_case_as_the_app_does() {
        let doc: Value = serde_json::from_str(include_str!("../../../../design/host-probe.json")).unwrap();
        assert_eq!(doc["commands"]["os"], OS_COMMAND, "the app's osProbeCommand");
        assert_eq!(doc["commands"]["mac"], MAC_COMMAND, "the app's macCommand");
        assert_eq!(doc["commands"]["windows"], WINDOWS_COMMAND);
        assert_eq!(doc["commands"]["folder"], FOLDER_COMMAND, "the app's shellFolderCommand");
        assert_eq!(parse_folder("/home/jay/My Files\n").as_deref(), Some("/home/jay/My Files"));
        assert_eq!(parse_folder(""), None);
        assert_eq!(parse_folder("/a\n/b"), None);
        for c in doc["cases"].as_array().unwrap() {
            let (name, input, expect) = (c["name"].as_str().unwrap(), c["input"].as_str().unwrap(), &c["expect"]);
            match c["kind"].as_str().unwrap() {
                "mac" => assert_eq!(parse_mac(input).map(Value::from).unwrap_or(Value::Null), *expect, "{name}"),
                kind => {
                    let os = if kind == "windows" { parse_windows_ver(input) } else { parse_os_probe(input) };
                    match (os, expect.as_object()) {
                        (None, None) => {}
                        (Some(os), Some(want)) => {
                            let got = json!({ "id": os.id, "name": os.name, "version": os.version, "kernel": os.kernel, "arch": os.arch });
                            for (k, v) in want {
                                assert_eq!(&got[k], v, "{name}: {k}");
                            }
                        }
                        (os, _) => panic!("{name}: got {os:?}, expected {expect}"),
                    }
                }
            }
        }
    }

    #[test]
    fn saved_as_the_app_mirrors_it() {
        let os = Os { id: "ubuntu".into(), name: "Ubuntu 24.04.1 LTS".into(), version: Some("24.04".into()), kernel: None, arch: None };
        assert_eq!(os.saved(), json!({ "id": "ubuntu", "name": "Ubuntu 24.04.1 LTS" }));
        assert!(os.savable());
        assert!(!Os { id: "Weird ID".into(), ..os }.savable());
    }
}
