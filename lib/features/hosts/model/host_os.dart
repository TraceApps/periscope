import 'package:flutter/foundation.dart';

/// How an OS was found out, best first. A better source is never replaced
/// by a worse one.
enum OsSource {
  /// Asked over SSH: exact name, version, kernel and architecture.
  ssh,

  /// Read from what the server says about itself before signing in (the SSH
  /// banner, the VNC protocol version): the family, sometimes the distro.
  hint;

  static OsSource fromName(String? name) =>
      values.where((v) => v.name == name).firstOrNull ?? OsSource.hint;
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
      other.source == source;

  @override
  int get hashCode => Object.hash(id, name, version, kernel, arch, source);
}

/// Run over SSH on anything POSIX. Sections are marked, so a missing tool
/// just leaves its section empty.
const String osProbeCommand =
    'echo @@OSRELEASE; cat /etc/os-release 2>/dev/null; '
    'echo @@UNAME; uname -srm 2>/dev/null; '
    'echo @@SWVERS; sw_vers 2>/dev/null; echo @@END';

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
