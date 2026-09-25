import 'package:flutter/widgets.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/host_editor.dart';

/// The network's designated router, or null if none is set.
Host? currentWakeRouter(AppScope scope) {
  final id = scope.settings.wakeRouterId;
  if (id == null) return null;
  return scope.hosts.hosts.where((h) => h.id == id).firstOrNull;
}

/// A guess at the router's address: .1 of a host's /24. Only a starting
/// point for the form.
String routerAddressNear(String? hostAddress) {
  final p = (hostAddress ?? '').trim().split('.');
  if (p.length != 4 || p.any((x) => int.tryParse(x) == null)) return '';
  return '${p[0]}.${p[1]}.${p[2]}.1';
}

/// Adds the router as an SSH host (pre-filled, the user checks and saves it)
/// and marks it as the network's router. Returns it, or null if canceled.
/// [near] seeds the address guess.
Future<Host?> addWakeRouter(BuildContext context, {String? near}) async {
  final scope = AppScope.of(context);
  final l = context.l10n;
  final before = <String>{for (final h in scope.hosts.hosts) h.id};
  final added = await showHostEditor(
    context,
    template: Host(
      id: '',
      label: l.wakeRouterLabel,
      address: routerAddressNear(near),
      protocol: Protocol.ssh,
      port: 22,
      username: 'admin',
      notes: l.wakeRouterNote,
    ),
  );
  if (!added) return null;
  final router = scope.hosts.hosts
      .where((h) => !before.contains(h.id) && h.protocol.overSsh)
      .firstOrNull;
  if (router != null) await scope.settings.setWakeRouterId(router.id);
  return router;
}
