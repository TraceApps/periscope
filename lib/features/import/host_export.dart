import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../core/platform/save_file.dart';
import '../../l10n/l10n.dart';
import '../backup/host_mirror.dart';
import '../hosts/model/host.dart';
import 'importers.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// [hosts] as a Periscope host list, the file the web console's Export Hosts
/// writes (see host-import.js there): each host with the app's field names
/// and the options as the server keeps them, so either side reads it back
/// whole. Never a password or key, and none of what belongs to this device
/// alone (jump hosts, tunnels, the key a host signs in with).
String exportHostsJson(List<Host> hosts, {DateTime? now}) {
  final created = DateTime.fromMillisecondsSinceEpoch(
    (now ?? DateTime.now()).millisecondsSinceEpoch,
    isUtc: true,
  );
  final list = <Object?>[for (final h in hosts) _entry(h)];
  return '${const JsonEncoder.withIndent('  ').convert(<String, Object?>{'format': periscopeHostsFormat, 'version': 1, 'created': created.toIso8601String(), 'hosts': list})}\n';
}

/// One host as the web console's export writes it: its fields from what the
/// server would keep of it.
Map<String, Object?> _entry(Host h) {
  final m = MirrorHost.of(h);
  final o = m.options;
  final rdp = h.protocol == Protocol.rdp;
  final desktop = rdp || h.protocol == Protocol.vnc;
  String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
  return <String, Object?>{
    'id': h.id,
    'label': m.label,
    'address': m.address,
    'protocol': m.protocol,
    'port': m.port,
    'username': text(m.username),
    'group': text(m.group),
    'tags': o['tags'] ?? const <String>[],
    'favorite': o['favorite'] == true,
    'notes': o['notes'],
    'macAddress': o['mac'],
    'authMode': rdp ? authFromWire(m.auth).name : AuthMode.auto.name,
    'quality': desktop ? o['quality'] : null,
    'resolution': desktop ? text(o['size']) : null,
    'gateway': rdp ? text(o['gateway']) : null,
    'gatewayUsername': rdp ? text(o['gateway_user']) : null,
    'playAudio': rdp ? o['sound'] : null,
    'shareFolder': rdp ? o['drive'] : null,
    'microphone': rdp ? o['microphone'] : null,
    'viewOnly': desktop && o['view_only'] == true,
    'wallpaper': desktop ? o['wallpaper'] : null,
    'animations': desktop ? o['animations'] : null,
    'visualStyles': desktop ? o['visual_styles'] : null,
    'fontSmoothing': desktop ? o['font_smoothing'] : null,
    'os': o['os'],
    'options': o,
  };
}

/// The name a host list is saved under, as the web console names it.
String hostListFileName([DateTime? now]) =>
    'periscope-hosts-${DateFormat('yyyy-MM-dd').format(now ?? DateTime.now())}.json';

/// Saves this device's own hosts as a Periscope host list, after saying
/// what stays out of it.
Future<void> exportHostsToFile(BuildContext context) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final hosts = <Host>[
    for (final h in scope.hosts.hosts)
      if (!h.fromServer && !h.sharedWithMe) h,
  ];
  if (hosts.isEmpty) {
    messenger.toast(l.exportHostsNone);
    return;
  }
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(PsIcons.trayArrowUp),
      title: DialogTitle(ctx.l10n.exportHosts),
      content: Text(ctx.l10n.exportHostsBody(hosts.length)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(ctx.l10n.exportHostsAction),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  try {
    final saved = await saveFileAs(
      utf8.encode(exportHostsJson(hosts)),
      hostListFileName(),
      mime: 'application/json',
      typeLabel: l.exportHostsFileType,
      extension: 'json',
    );
    if (saved == null) return;
    messenger.toast(l.exportHostsSaved(hosts.length));
  } catch (_) {
    messenger.toast(l.exportHostsFailed, error: true);
  }
}
