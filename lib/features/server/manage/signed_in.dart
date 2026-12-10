import 'package:flutter/widgets.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../../core/format.dart';
import '../../../l10n/l10n.dart';

/// Signed-In Devices (Account): how one sign-in reads, as the server knows
/// it (`client`, `system`, `app`, `address`, `created`, `used`). The web
/// console's words, rule for rule (web/src/lib/signed-in.js), with the same
/// test.

/// "Firefox on Linux", "Periscope on Android", either alone when only one
/// is known, "Unknown device" for a sign-in from before these were kept.
String signedInName(AppLocalizations l, Map<String, Object?> s) {
  final client = s['client'] as String? ?? '';
  final system = s['system'] as String? ?? '';
  if (client.isNotEmpty && system.isNotEmpty) {
    return l.accountDeviceOn(client, system);
  }
  if (client.isNotEmpty) return client;
  if (system.isNotEmpty) return system;
  return l.accountDeviceUnknown;
}

/// The lines under it: when it was last used and from where, then when it
/// was made. What isn't known is left out.
List<String> signedInLines(
  AppLocalizations l,
  Map<String, Object?> s, {
  DateTime? now,
}) {
  String ago(num unix) => timeAgo(
    DateTime.fromMillisecondsSinceEpoch(unix.toInt() * 1000),
    l,
    now: now,
  );
  final used = s['used'] as num?;
  final created = s['created'] as num?;
  final address = s['address'] as String?;
  return <String>[
    if (used != null && used != 0)
      address != null && address.isNotEmpty
          ? l.accountDeviceUsedFrom(ago(used), address)
          : l.accountDeviceUsed(ago(used)),
    if (created != null && created != 0) l.accountDeviceMade(ago(created)),
  ];
}

/// A browser, or the app on a phone or a computer.
IconData signedInIcon(Map<String, Object?> s) {
  if (s['app'] != true) return PsIcons.browser;
  return s['system'] == 'Android' || s['system'] == 'iOS'
      ? PsIcons.deviceMobile
      : PsIcons.laptop;
}

/// How many sign-ins Signed-In Devices shows before Show All.
const int signInsShown = 5;

/// Signed-In Devices in the order it shows them: this device first, then
/// the most recently used; the first [signInsShown] of them unless [all].
/// The web console's shownSignIns, rule for rule.
List<Map<String, Object?>> shownSignIns(
  List<Map<String, Object?>> list, {
  bool all = false,
}) {
  num last(Map<String, Object?> s) =>
      (s['used'] as num?) ?? (s['created'] as num?) ?? 0;
  final sorted = <Map<String, Object?>>[...list]
    ..sort((a, b) {
      final here = (b['current'] == true ? 1 : 0) - (a['current'] == true ? 1 : 0);
      return here != 0 ? here : last(b).compareTo(last(a));
    });
  return all ? sorted : sorted.take(signInsShown).toList();
}
