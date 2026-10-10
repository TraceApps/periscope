import 'package:flutter/foundation.dart';

/// How an OS was found out, best first. A better source is never replaced
/// by a worse one.
enum OsSource {
  /// Told by Periscope's agent on the machine itself: as exact as SSH, and
  /// the desktop too.
  agent,

  /// Asked over SSH: exact name, version, kernel and architecture.
  ssh,

  /// Read from what the server says about itself before signing in (the SSH
  /// banner, the VNC protocol version): the family, sometimes the distro.
  hint;

  static OsSource fromName(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? OsSource.hint;
}

/// A system's name with its version, once: "Ubuntu 24.04.3 LTS" (whose
/// name already says 24.04), "Debian GNU/Linux 12", "Arch Linux". As the web
/// console's systemName (web/src/lib/os.js).
String systemName(String? name, String? version) {
  final n = name?.trim() ?? '';
  final v = version?.trim() ?? '';
  if (v.isEmpty || n.contains(v)) return n;
  return <String>[if (n.isNotEmpty) n, v].join(' ');
}

/// What a host runs.
@immutable
class HostOs {
  const HostOs({
    required this.id,
    required this.name,
    required this.source,
    required this.checked,
    this.version,
    this.kernel,
    this.arch,
    this.desktop,
  });

  /// Which logo: an os-release `ID` such as `arch` or `ubuntu`, or
  /// `windows`, `macos`, `freebsd`, or plain `linux`.
  final String id;

  /// As the system names itself: "Arch Linux", "Ubuntu 24.04.1 LTS",
  /// "Windows 11", "macOS 15.1".
  final String name;
  final String? version;

  /// "Linux 7.2.6-arch2-1", "Darwin 24.1.0", "10.0.22631".
  final String? kernel;
  final String? arch;

  /// "KDE Plasma 6.4.5 (Wayland)", when Periscope's agent said.
  final String? desktop;
  final OsSource source;
  final DateTime checked;

  HostOs withChecked(DateTime when) => HostOs(
    id: id,
    name: name,
    source: source,
    checked: when,
    version: version,
    kernel: kernel,
    arch: arch,
    desktop: desktop,
  );

  /// Whether [next] should replace this: a better or equal source, or this
  /// one only guessed a family [next] narrows down.
  bool supersededBy(HostOs next) {
    // Two guesses at the same system: the one that knows the version stays.
    if (next.source == source &&
        next.id == id &&
        version != null &&
        next.version == null) {
      return false;
    }
    return next.source.index <= source.index;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'version': ?version,
    'kernel': ?kernel,
    'arch': ?arch,
    'desktop': ?desktop,
    'source': source.name,
    'checked': checked.toUtc().toIso8601String(),
  };

  static HostOs? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    return HostOs(
      id: id,
      name: name,
      version: json['version'] as String?,
      kernel: json['kernel'] as String?,
      arch: json['arch'] as String?,
      desktop: json['desktop'] as String?,
      source: OsSource.fromName(json['source'] as String?),
      checked:
          DateTime.tryParse('${json['checked']}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HostOs &&
      other.id == id &&
      other.name == name &&
      other.version == version &&
      other.kernel == kernel &&
      other.arch == arch &&
      other.desktop == desktop &&
      other.source == source;

  @override
  int get hashCode =>
      Object.hash(id, name, version, kernel, arch, desktop, source);
}

/// Run over SSH on anything POSIX. Sections are marked, so a missing tool
/// just leaves its section empty.
const String osProbeCommand =
    // Admin tools live in the sbin folders, which an SSH command's search
    // path often leaves out (a router's especially).
    r'PATH="$PATH:/usr/sbin:/sbin:/usr/local/sbin"; export PATH; '
    'echo @@OSRELEASE; cat /etc/os-release 2>/dev/null; '
    'echo @@UNAME; uname -srm 2>/dev/null; '
    'echo @@SWVERS; sw_vers 2>/dev/null; '
    // Routers and NAS boxes say who made them in their own places. Each tool
    // is simply run, not looked up with `command -v` (a router's BusyBox
    // shell may lack it): a missing one prints an empty value.
    'echo @@DEVICE; '
    r'if [ "$(uname -s)" != Darwin ]; then '
    r'for k in productid firmver buildno extendno DD_BOARD; do '
    r'echo "nvram.$k=$(nvram get $k 2>/dev/null)"; done; fi; '
    r'[ -r /tmp/sysinfo/model ] && echo "model=$(cat /tmp/sysinfo/model)"; '
    r'[ -r /etc/board.info ] && grep "^board.name=" /etc/board.info '
    r'| sed "s/^board.name=/ubnt.board=/"; '
    r'echo "ubnt.model=$(ubnt-device-info model 2>/dev/null)"; '
    r'[ -d /opt/vyatta ] && echo edgeos=1; '
    r'[ -r /etc/platform ] && echo "platform=$(cat /etc/platform)"; '
    r'[ -r /etc/version ] && echo "etcversion=$(head -n1 /etc/version)"; '
    r'echo "opnsense=$(opnsense-version 2>/dev/null)"; '
    r'[ -r /etc.defaults/VERSION ] && '
    r'''sed -n 's/^\([a-z_]*\)="\(.*\)"$/syno.\1=\2/p' /etc.defaults/VERSION; '''
    r'[ -r /proc/sys/kernel/syno_hw_version ] && '
    r'echo "syno.model=$(cat /proc/sys/kernel/syno_hw_version)"; '
    r'echo "qnap.model=$(getcfg System Model 2>/dev/null)"; '
    r'[ -d /home/pi/firewalla ] && echo firewalla=1; '
    'echo @@END';

/// Reads [osProbeCommand]'s output, or null if it didn't run (a Windows
/// shell, say).
HostOs? parseOsProbe(String out, {DateTime? now}) {
  if (!out.contains('@@UNAME')) return null;
  String section(String name) {
    final start = out.indexOf('@@$name');
    if (start < 0) return '';
    final from = out.indexOf('\n', start);
    if (from < 0) return '';
    final end = out.indexOf('@@', from);
    return out.substring(from + 1, end < 0 ? out.length : end).trim();
  }

  final release = <String, String>{};
  for (final line in section('OSRELEASE').split('\n')) {
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 &&
        (value.startsWith('"') || value.startsWith("'")) &&
        value.endsWith(value[0])) {
      value = value.substring(1, value.length - 1);
    }
    release[line.substring(0, eq).trim()] = value;
  }
  final uname = section('UNAME').split(RegExp(r'\s+'));
  final sw = <String, String>{};
  for (final line in section('SWVERS').split('\n')) {
    final colon = line.indexOf(':');
    if (colon > 0) {
      sw[line.substring(0, colon).trim()] = line.substring(colon + 1).trim();
    }
  }

  final kernel = uname.length >= 2 ? '${uname[0]} ${uname[1]}' : null;
  final arch = uname.length >= 3 ? uname.last : null;
  final checked = now ?? DateTime.now();

  final device = <String, String>{};
  for (final line in section('DEVICE').split('\n')) {
    final eq = line.indexOf('=');
    if (eq > 0) {
      device[line.substring(0, eq).trim()] = line.substring(eq + 1).trim();
    }
  }
  final box = _deviceOs(device, release, kernel, arch, checked);
  if (box != null) return box;

  final product = sw['ProductName'];
  if (product != null && product.isNotEmpty) {
    final version = sw['ProductVersion'];
    return HostOs(
      id: 'macos',
      name: version == null ? product : '$product $version',
      version: version,
      kernel: kernel,
      arch: arch,
      source: OsSource.ssh,
      checked: checked,
    );
  }
  final id = release['ID'];
  if (id != null && id.isNotEmpty) {
    return HostOs(
      id: id.toLowerCase(),
      name:
          release['PRETTY_NAME'] ??
          [release['NAME'] ?? id, ?release['VERSION']].join(' '),
      version: release['VERSION_ID'] ?? release['BUILD_ID'],
      kernel: kernel,
      arch: arch,
      source: OsSource.ssh,
      checked: checked,
    );
  }
  if (uname.isNotEmpty && uname.first.isNotEmpty) {
    final system = uname.first;
    return HostOs(
      id: switch (system.toLowerCase()) {
        'linux' => 'linux',
        'darwin' => 'macos',
        'freebsd' => 'freebsd',
        'openbsd' => 'openbsd',
        _ => system.toLowerCase(),
      },
      name: system == 'Darwin' ? 'macOS' : system,
      kernel: kernel,
      arch: arch,
      source: OsSource.ssh,
      checked: checked,
    );
  }
  return null;
}

/// A router or NAS, from what [osProbeCommand]'s @@DEVICE section found: its
/// maker, model and firmware. Null for an ordinary machine.
HostOs? _deviceOs(
  Map<String, String> r,
  Map<String, String> release,
  String? kernel,
  String? arch,
  DateTime checked,
) {
  String? v(String k) {
    final x = r[k]?.trim();
    return x == null || x.isEmpty ? null : x;
  }

  HostOs os(String id, String name, {String? version}) => HostOs(
    id: id,
    name: name,
    version: version,
    kernel: kernel,
    arch: arch,
    source: OsSource.ssh,
    checked: checked,
  );

  final ddwrt = v('nvram.DD_BOARD');
  if (ddwrt != null) return os('ddwrt', 'DD-WRT ($ddwrt)');
  final asus = v('nvram.productid');
  final firmver = v('nvram.firmver');
  if (asus != null && firmver != null) {
    final build = [firmver, ?v('nvram.buildno')].join('.');
    final ext = v('nvram.extendno');
    return os(
      'asus',
      'ASUS $asus',
      version: ext == null ? build : '${build}_$ext',
    );
  }
  if ((v('platform') ?? '').toLowerCase().contains('pfsense')) {
    final ver = v('etcversion');
    return os(
      'pfsense',
      ver == null ? 'pfSense' : 'pfSense $ver',
      version: ver,
    );
  }
  final opn = v('opnsense');
  if (opn != null) {
    final name = opn.startsWith('OPNsense') ? opn : 'OPNsense $opn';
    return os('opnsense', name, version: name.split(' ').skip(1).firstOrNull);
  }
  final ubnt = v('ubnt.model') ?? v('ubnt.board');
  if (ubnt != null || r.containsKey('edgeos')) {
    return os('ubiquiti', 'Ubiquiti ${ubnt ?? 'EdgeRouter'}');
  }
  final syno = v('syno.os_name');
  if (syno != null) {
    final ver = v('syno.productversion');
    return os(
      'synology',
      [
        'Synology',
        ?v('syno.model'),
        '($syno${ver == null ? '' : ' $ver'})',
      ].join(' '),
      version: ver,
    );
  }
  final qnap = v('qnap.model');
  if (qnap != null) return os('qnap', 'QNAP $qnap');
  if (r.containsKey('firewalla')) return os('firewalla', 'Firewalla');

  // OpenWrt and its forks on a known maker's hardware: the maker's logo, and
  // both named ("TP-Link Archer C7 v5 (OpenWrt 23.05.4)").
  final model = v('model');
  final rid = release['ID']?.toLowerCase();
  if (model != null && (rid == null || rid == 'openwrt' || rid == 'turrisos')) {
    final osName = release['PRETTY_NAME'] ?? 'OpenWrt';
    return os(
      _makerOf(model) ?? rid ?? 'openwrt',
      '$model ($osName)',
      version: release['VERSION_ID'],
    );
  }
  return null;
}

/// The logo id for the maker a router model starts with, if it is one
/// Periscope has a logo for.
String? _makerOf(String model) {
  final m = model.toLowerCase();
  const makers = <String, String>{
    'tp-link': 'tplink',
    'tplink': 'tplink',
    'netgear': 'netgear',
    'linksys': 'linksys',
    'gl.inet': 'gldotinet',
    'gl-inet': 'gldotinet',
    'glinet': 'gldotinet',
    'xiaomi': 'xiaomi',
    'asus': 'asus',
    'ubiquiti': 'ubiquiti',
    'huawei': 'huawei',
    'cisco': 'cisco',
    'avm': 'avm',
    'fritz': 'avm',
    'mikrotik': 'mikrotik',
    'fortinet': 'fortinet',
  };
  for (final e in makers.entries) {
    if (m.startsWith(e.key)) return e.value;
  }
  return null;
}

/// Reads `ver` on Windows: "Microsoft Windows [Version 10.0.22631.4317]".
/// Build 22000 and up is Windows 11, which still calls itself 10.0.
HostOs? parseWindowsVer(String out, {DateTime? now}) {
  final m = RegExp(r'Windows \[Version (\d+)\.(\d+)\.(\d+)(?:\.(\d+))?\]')
      .firstMatch(out);
  if (m == null) return null;
  final major = int.parse(m.group(1)!);
  final build = int.parse(m.group(3)!);
  final name = major == 10
      ? (build >= 22000 ? 'Windows 11' : 'Windows 10')
      : 'Windows';
  final full = [m.group(1), m.group(2), m.group(3), ?m.group(4)].join('.');
  return HostOs(
    id: 'windows',
    name: name,
    version: 'build $build',
    kernel: full,
    source: OsSource.ssh,
    checked: now ?? DateTime.now(),
  );
}

/// What an SSH server's banner gives away before signing in, e.g.
/// "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.5". Many say nothing beyond
/// OpenSSH (Arch's doesn't), and then this is null.
HostOs? osFromSshBanner(String banner, {DateTime? now}) {
  final b = banner.toLowerCase();
  final checked = now ?? DateTime.now();
  HostOs hint(String id, String name) =>
      HostOs(id: id, name: name, source: OsSource.hint, checked: checked);
  if (b.contains('ubuntu')) return hint('ubuntu', 'Ubuntu');
  if (b.contains('raspbian')) return hint('raspbian', 'Raspberry Pi OS');
  if (b.contains('debian')) return hint('debian', 'Debian');
  if (b.contains('freebsd')) return hint('freebsd', 'FreeBSD');
  if (b.contains('for_windows')) return hint('windows', 'Windows');
  // Network gear whose SSH server names its maker.
  if (b.contains('rosssh')) return hint('mikrotik', 'MikroTik RouterOS');
  if (b.contains('cisco')) return hint('cisco', 'Cisco');
  if (b.contains('huawei')) return hint('huawei', 'Huawei');
  return null;
}

/// What an RDP server says it runs, from its capabilities (see
/// periscope-rdp's platform.rs): krdp and other FreeRDP servers say Unix,
/// which on a desktop is almost always Linux. [windowsBuild], from the NTLM
/// challenge on an NLA connection, tells Windows 10 from 11.
HostOs? osFromRdpPlatform(String platform, {int? windowsBuild, DateTime? now}) {
  final checked = now ?? DateTime.now();
  return switch (platform) {
    'windows' => HostOs(
      id: 'windows',
      name: windowsBuild == null
          ? 'Windows'
          : (windowsBuild >= 22000 ? 'Windows 11' : 'Windows 10'),
      version: windowsBuild == null ? null : 'build $windowsBuild',
      source: OsSource.hint,
      checked: checked,
    ),
    'unix' => HostOs(
      id: 'linux',
      name: 'Linux',
      source: OsSource.hint,
      checked: checked,
    ),
    'mac' => HostOs(
      id: 'macos',
      name: 'macOS',
      source: OsSource.hint,
      checked: checked,
    ),
    _ => null,
  };
}

/// A VNC server's protocol version as a hint: only macOS says 3.889.
HostOs? osFromRfbVersion(String version, {DateTime? now}) =>
    version.contains('003.889')
    ? HostOs(
        id: 'macos',
        name: 'macOS',
        source: OsSource.hint,
        checked: now ?? DateTime.now(),
      )
    : null;
