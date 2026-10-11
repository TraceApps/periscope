import 'package:intl/intl.dart';

import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../../hosts/model/host_os.dart' show systemName;

/// One line of About This Computer: a label, its value (or [lines] of
/// them), the part used ([share], a bar) and a word beside the label
/// ([tag]).
class AboutFact {
  const AboutFact(
    this.label,
    this.value, {
    this.lines,
    this.share,
    this.tag,
    this.mono = false,
    this.path,
    this.chart,
    this.ping = false,
    this.probe,
  });

  final String label;
  final String value;
  final List<String>? lines;
  final double? share;
  final String? tag;
  final bool mono;

  /// A disk's own path, shown on hover.
  final String? path;

  /// Response times, the last hour: (when, milliseconds or null).
  final List<(int, double?)>? chart;

  /// Ping goes with it.
  final bool ping;

  /// Check From the Network goes with it, for this address.
  final String? probe;
}

/// The address a computer is checked and woken at, as the server picks it:
/// its first wired IPv4 address, else its first Wi-Fi one (the web's
/// wakeAddress).
String? wakeAddress(Map<String, Object?> machine) {
  final v4 = RegExp(r'^\d+\.\d+\.\d+\.\d+$');
  final nets = <Map<Object?, Object?>>[
    for (final x in (machine['addresses'] as List? ?? const <Object?>[]))
      if (x is Map &&
          (x['kind'] == 'wired' || x['kind'] == 'wifi') &&
          v4.hasMatch('${x['address'] ?? ''}'))
        x,
  ];
  final wired = nets.where((x) => x['kind'] == 'wired').firstOrNull;
  return (wired ?? nets.firstOrNull)?['address'] as String?;
}

/// A response time's number: tenths under 10 ("0.3", "3.3"), whole above
/// ("24"), as the web's msNumber.
String msNumber(double ms) => ms < 10 ? ms.toStringAsFixed(1) : '${ms.round()}';

/// A response time in words: "0.3 ms", "24 ms", "No answer" (the web's
/// msText says the same).
String msText(double? ms, AppLocalizations l) =>
    ms == null ? l.deviceResponseNone : l.deviceResponseMs(msNumber(ms));

/// Ping's result in words: (summary, lost) ("Lowest 21 ms, average 24 ms,
/// highest 30 ms", "None lost"); a null summary when none came.
(String?, String) pingSummary(List<double?> replies, AppLocalizations l) {
  final got = replies.whereType<double>().toList();
  final lost = l.pingLost(replies.length - got.length, replies.length);
  if (got.isEmpty) return (null, lost);
  final average = got.reduce((a, b) => a + b) / got.length;
  final low = got.reduce((a, b) => a < b ? a : b);
  final high = got.reduce((a, b) => a > b ? a : b);
  return (
    l.pingSummary(msText(low, l), msText(average, l), msText(high, l)),
    lost,
  );
}

/// A titled group of facts: Software, Hardware, Storage, Network, Streaming.
class AboutSection {
  const AboutSection(this.key, this.title, this.facts);
  final String key;
  final String title;
  final List<AboutFact> facts;
}

/// The account a service runs as, which isn't a person signed in.
final _serviceAccount = RegExp(
  r'^(system|root|localsystem)$',
  caseSensitive: false,
);

/// Encoders by FFmpeg's name: what they're called, and whether the
/// graphics card does the work.
const _encoders = <String, (String, bool)>{
  'nvenc': ('NVIDIA NVENC', true),
  'amf': ('AMD AMF', true),
  'qsv': ('Intel Quick Sync', true),
  'vaapi': ('VA-API', true),
  'mf': ('Media Foundation', true),
  'mf_software': ('Media Foundation', false),
  'libopenh264': ('OpenH264', false),
  'libx264': ('x264', false),
};

/// How the picture is encoded, from the encoders the agent last used
/// ("h264_nvenc", "hevc_nvenc"): "H.264 and H.265 on the graphics card
/// (NVIDIA NVENC)". An agent from before says it in its own words. The web
/// console's encoderText (web/src/lib/facts.js) says the same.
String? encoderText(Map<String, Object?> about, AppLocalizations l) {
  final used = about['video_encoder'];
  if (used is! List || used.isEmpty) {
    final own = about['encoder'];
    return own is String && own.isNotEmpty ? own : null;
  }
  final groups = <(String, bool, List<String>)>[];
  for (final name in used.map((u) => '$u')) {
    final m = RegExp(r'^(h264|hevc)_(.+)$').firstMatch(name);
    final codec = m?[1] == 'hevc' ? 'H.265' : 'H.264';
    final (via, card) = _encoders[m?[2]] ?? (m?[2] ?? name, false);
    var i = groups.indexWhere((g) => g.$1 == via && g.$2 == card);
    if (i < 0) {
      groups.add((via, card, <String>[]));
      i = groups.length - 1;
    }
    if (!groups[i].$3.contains(codec)) groups[i].$3.add(codec);
  }
  return groups
      .map(
        (g) => g.$2
            ? l.deviceEncoderHardware(andList(g.$3), g.$1)
            : l.deviceEncoderSoftware(andList(g.$3), g.$1),
      )
      .join('; ');
}

/// Whether [ip] is an address the internet sees (not a home, office or
/// carrier network's own).
bool isPublicAddress(String? ip) {
  if (ip == null || ip.isEmpty) return false;
  if (ip.contains(':')) {
    return !RegExp(
      r'^(::1$|f[cd]|fe[89ab])',
      caseSensitive: false,
    ).hasMatch(ip);
  }
  final p = ip.split('.').map((x) => int.tryParse(x) ?? -1).toList();
  if (p.length != 4 || p.any((x) => x < 0 || x > 255)) return false;
  final (a, b) = (p[0], p[1]);
  return !(a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b < 32) ||
      (a == 192 && b == 168) ||
      (a == 100 && b >= 64 && b < 128) ||
      (a == 169 && b == 254));
}

/// A disk's name: Windows by letter and volume name, Linux by its label as
/// a file manager names it (the one the system is on tagged System);
/// without a label, the system's disk, the home folder's, or the folder
/// it's at (the web's diskName says the same).
String diskName(AppLocalizations l, Map<Object?, Object?> disk) {
  final path = '${disk['path'] ?? ''}';
  final label = '${disk['label'] ?? ''}'.trim();
  final letter = RegExp(r'^([A-Za-z]:)[\\/]?$').firstMatch(path);
  if (letter != null) {
    return '${letter[1]!.toUpperCase()}${label.isEmpty ? '' : ' $label'}';
  }
  if (label.isNotEmpty) return label;
  if (path == '/') return l.deviceDiskSystem;
  if (path == '/home' || path.startsWith('/home/')) return l.deviceDiskHome;
  final parts = path.split('/').where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

/// How long it's been up since [boot] (seconds since 1970).
String uptimeText(int boot, AppLocalizations l, {DateTime? now}) {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final s = (at - boot).clamp(0, 1 << 40);
  final days = s ~/ 86400;
  final hours = s % 86400 ~/ 3600;
  final minutes = s % 3600 ~/ 60;
  if (days > 0) return l.deviceUptimeDays(days, hours);
  if (hours > 0) return l.deviceUptimeHours(hours, minutes);
  return l.deviceUptimeMinutes(minutes);
}

/// A moment (seconds since 1970) as "Oct 11, 6:34 AM", with the year when
/// it isn't this one's.
String momentText(int at, AppLocalizations l, {DateTime? now}) {
  final when = DateTime.fromMillisecondsSinceEpoch(at * 1000);
  final year = when.year == (now ?? DateTime.now()).year;
  final day =
      (year ? DateFormat.MMMd(l.localeName) : DateFormat.yMMMd(l.localeName))
          .format(when);
  // A plain space before AM, as the web says it (intl puts a narrow one).
  final time = DateFormat.jm(l.localeName)
      .format(when)
      .replaceAll('\u202f', ' ');
  return '$day, $time';
}

/// [d] (a computer from /api/devices/{id}) as titled groups of facts, as
/// the web console's aboutSections (web/src/lib/facts.js) has them.
List<AboutSection> aboutSections(
  Map<String, Object?> d,
  AppLocalizations l, {
  DateTime? now,
}) {
  final a = (d['about'] as Map?)?.cast<String, Object?>() ?? const {};
  final m = (d['machine'] as Map?)?.cast<String, Object?>() ?? const {};
  String? text(Map<String, Object?> from, String key) {
    final v = from[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  int? n(Object? v) => (v as num?)?.toInt();
  double? used(int total, int free) =>
      total > 0 ? (1 - free / total).clamp(0, 1).toDouble() : null;
  final online = d['online'] == true;

  final system = systemName(text(a, 'name'), text(a, 'version'));
  final software = <AboutFact>[
    AboutFact(l.deviceSystem, system.isEmpty ? l.computerNotKnown : system),
  ];
  if (text(a, 'desktop') case final desktop?) {
    software.add(
      AboutFact(
        l.deviceDesktop,
        text(a, 'session') == null ? desktop : '$desktop (${a['session']})',
      ),
    );
  }
  if (text(a, 'kernel') case final kernel?) {
    final build = a['id'] == 'windows'
        ? RegExp(r'^Windows build (.+)$').firstMatch(kernel)
        : null;
    software.add(
      build != null
          ? AboutFact(l.deviceBuild, build[1]!)
          : AboutFact(l.deviceKernel, kernel),
    );
  }
  if (text(a, 'host') case final host?) {
    software.add(AboutFact(l.deviceComputerName, host));
  }
  if (m.containsKey('signed_in')) {
    software.add(
      AboutFact(
        l.deviceSignedInUser,
        text(m, 'signed_in') ?? l.deviceSignedInNobody,
      ),
    );
  } else if (text(m, 'user') case final user?
      when !_serviceAccount.hasMatch(user)) {
    software.add(AboutFact(l.deviceSignedInUser, user));
  }
  if (n(m['boot']) case final boot? when boot > 0 && online) {
    software.add(AboutFact(l.deviceUptime, uptimeText(boot, l, now: now)));
  }

  final hardware = <AboutFact>[];
  if (text(m, 'model') case final model?) {
    hardware.add(AboutFact(l.deviceModel, model));
  }
  if (text(m, 'cpu') case final cpu?) {
    hardware.add(
      AboutFact(
        l.deviceProcessor,
        n(m['cores']) == null ? cpu : '$cpu, ${l.deviceCores(n(m['cores'])!)}',
      ),
    );
  }
  if (text(a, 'arch') case final arch?) {
    hardware.add(AboutFact(l.deviceArchitecture, arch));
  }
  if (text(a, 'gpu') case final gpu?) {
    hardware.add(AboutFact(l.deviceGraphics, gpu));
  }
  if (n(m['memory']) case final memory? when memory > 0) {
    final free = n(m['memory_free']);
    hardware.add(
      free == null
          ? AboutFact(l.deviceMemory, formatBytes(memory))
          : AboutFact(
              l.deviceMemory,
              l.deviceMemoryUsed(formatBytes(free), formatBytes(memory)),
              share: used(memory, free),
            ),
    );
  }
  if ((m['battery'] as Map?)?.cast<String, Object?>() case final battery?) {
    hardware.add(
      AboutFact(
        l.deviceBattery,
        battery['charging'] == true
            ? l.deviceBatteryCharging('${battery['level']}')
            : l.deviceBatteryLevel('${battery['level']}'),
      ),
    );
  }

  final disks =
      <Map<Object?, Object?>>[
        for (final x in (m['disks'] as List? ?? const <Object?>[])) x as Map,
      ]..sort((x, y) {
        // The system's first, then by path, as the web sorts them.
        final system =
            (y['system'] == true ? 1 : 0) - (x['system'] == true ? 1 : 0);
        return system != 0
            ? system
            : '${x['path'] ?? ''}'.compareTo('${y['path'] ?? ''}');
      });
  final storage = <AboutFact>[
    for (final disk in disks)
      AboutFact(
        diskName(l, disk),
        l.deviceMemoryUsed(
          formatBytes(n(disk['free']) ?? 0),
          formatBytes(n(disk['size']) ?? 0),
        ),
        share: used(n(disk['size']) ?? 0, n(disk['free']) ?? 0),
        tag: disk['system'] == true ? l.deviceDiskSystemBadge : null,
        path: '${disk['path'] ?? ''}',
      ),
  ];

  final network = <AboutFact>[];
  final nets = <(String, String?, String?, List<String>)>[];
  for (final x in (m['addresses'] as List? ?? const <Object?>[])) {
    final addr = (x as Map).cast<String, Object?>();
    final name = '${addr['network']}';
    var i = nets.indexWhere((y) => y.$1 == name);
    if (i < 0) {
      nets.add((
        name,
        addr['kind'] as String?,
        addr['mac'] as String?,
        <String>[],
      ));
      i = nets.length - 1;
    }
    nets[i].$4.add('${addr['address']}');
  }
  String? kind(String? k) => switch (k) {
    'wired' => l.deviceNetWired,
    'wifi' => l.deviceNetWifi,
    'vpn' => l.deviceNetVpn,
    'virtual' => l.deviceNetVirtual,
    _ => null,
  };
  for (final net in nets) {
    network.add(
      AboutFact(
        net.$1,
        net.$4.isEmpty ? '' : net.$4.first,
        lines: <String>[...net.$4, if (net.$3 != null) 'MAC ${net.$3}'],
        tag: kind(net.$2),
        mono: true,
      ),
    );
  }
  // How quickly it answers the server: the latest, and the last hour.
  final latency = <(int, double?)>[
    if (online)
      for (final x in (d['latency'] as List? ?? const <Object?>[]))
        ((((x as List)[0]) as num).toInt(), (x[1] as num?)?.toDouble()),
  ];
  if (latency.isNotEmpty) {
    final latest = latency.reversed.where((x) => x.$2 != null).firstOrNull;
    network.add(
      AboutFact(
        l.deviceResponseTime,
        msText(latest?.$2, l),
        chart: latency,
        ping: true,
      ),
    );
  }
  // Offline here: something on its network can check whether it's there,
  // for whoever may wake it (the others just see it isn't connected).
  if (!online) {
    if (wakeAddress(m) case final address?) {
      network.add(
        AboutFact(
          l.deviceResponseTime,
          l.deviceResponseOffline,
          probe: d['manage'] == true ? address : null,
        ),
      );
    }
  }
  if (text(d, 'address') case final address?) {
    network.add(
      AboutFact(
        isPublicAddress(address) ? l.devicePublicAddress : l.deviceConnectsFrom,
        address,
        mono: true,
      ),
    );
  }
  final seen = n(d['last_seen']);
  network.add(
    AboutFact(
      l.deviceLastSeen,
      online
          ? l.computerNow
          : seen != null && seen > 0
          ? momentText(seen, l, now: now)
          : l.manageNever,
    ),
  );

  final streaming = <AboutFact>[
    if (encoderText(a, l) case final encoder?)
      AboutFact(l.deviceVideoEncoder, encoder),
  ];

  return <AboutSection>[
    AboutSection('software', l.computerSectionSoftware, software),
    AboutSection('hardware', l.computerSectionHardware, hardware),
    AboutSection('storage', l.computerSectionStorage, storage),
    AboutSection('network', l.computerSectionNetwork, network),
    AboutSection('streaming', l.computerSectionStreaming, streaming),
  ].where((s) => s.facts.isNotEmpty).toList();
}
