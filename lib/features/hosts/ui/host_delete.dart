import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../l10n/l10n.dart';
import '../../server/periscope_server.dart';
import '../model/host.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/dialog_motion.dart';

/// What leans on [host]: the saved hosts that connect through it (their
/// jump host), and the saved hosts and server computers ([devices]) woken
/// through it (their Wake Through), by name, in the list's order. After
/// it's deleted they'd fail with "tunnel host gone", or a wake that can't
/// find its way.
({List<String> connect, List<String> wake}) hostDependants(
  Iterable<Host> hosts,
  Host host, {
  Iterable<ServerDevice> devices = const <ServerDevice>[],
}) => (
  connect: <String>[
    for (final h in hosts)
      if (h.id != host.id && h.jumpHostId == host.id) h.label,
  ],
  wake: <String>[
    for (final h in hosts)
      if (h.id != host.id && h.wakeViaId == host.id) h.label,
    for (final d in devices)
      if (d.wakeVia == host.id) d.name,
  ],
);

/// Deletes [host] after asking: the one question and the one deletion,
/// wherever Delete is (the card's menu, the editor). The question names the
/// hosts that connect or wake through it. Its port forwards stop, and its
/// saved password and preview go with it. True if it was deleted.
Future<bool> deleteHostAsking(BuildContext context, Host host) async {
  final scope = AppScope.of(context);
  final l = context.l10n;
  final leaning = hostDependants(
    scope.hosts.hosts,
    host,
    devices: scope.server?.devices ?? const <ServerDevice>[],
  );
  // Said to go from the web console only where it's there (as Delete for
  // several says it).
  final synced =
      scope.settings.syncWeb &&
      (scope.server?.signedIn ?? false) &&
      (scope.shared?.isMirrored(host.id) ?? false);
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.hostsDeleteTitle(host.label)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(synced ? l.hostsDeleteBodyApp : l.hostsDeleteBody),
          if (leaning.connect.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              l.hostsDeleteJumpFor(
                andList(leaning.connect),
                leaning.connect.length,
              ),
            ),
          ],
          if (leaning.wake.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              l.hostsDeleteWakeFor(andList(leaning.wake), leaning.wake.length),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          style: dangerButtonStyle(ctx),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.commonDelete),
        ),
      ],
    ),
  );
  if (go != true) return false;
  await scope.tunnels.stopAll(host);
  await scope.vault.forget(host.id);
  await scope.previews.forget(host.id);
  await scope.hosts.remove(host.id);
  return true;
}
