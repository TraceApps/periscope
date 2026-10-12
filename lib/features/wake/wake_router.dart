import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/host_editor.dart';
import '../terminal/ssh_client_service.dart';
import '../terminal/ssh_connect_flow.dart';
import 'router_networks.dart';

/// The routers machines wake through, with their saved hosts, in order (the
/// first is the default). Routers whose host has been deleted are left out.
List<(WakeRouterEntry, Host)> currentWakeRouters(
  AppScope scope,
) => <(WakeRouterEntry, Host)>[
  for (final r in scope.settings.wakeRouters)
    if (scope.hosts.hosts.where((h) => h.id == r.id).firstOrNull case final h?)
      (r, h),
];

/// A guess at the router's address: .1 of a host's /24. Only a starting
/// point for the form.
String routerAddressNear(String? hostAddress) {
  final p = (hostAddress ?? '').trim().split('.');
  if (p.length != 4 || p.any((x) => int.tryParse(x) == null)) return '';
  return '${p[0]}.${p[1]}.${p[2]}.1';
}

/// Adds a router: one of the saved SSH hosts, or a new one (pre-filled, the
/// user checks and saves it). Then reads the networks it serves from it.
/// Returns it, or null if canceled. [near] seeds the address guess.
Future<Host?> addWakeRouter(BuildContext context, {String? near}) async {
  final scope = AppScope.of(context);
  final l = context.l10n;
  final routers = <String>{for (final r in scope.settings.wakeRouters) r.id};
  final existing = scope.hosts.hosts
      .where((h) => h.protocol == Protocol.ssh && !routers.contains(h.id))
      .toList();
  Host? router;
  if (existing.isNotEmpty) {
    // A router already saved as an SSH host needn't be entered again.
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.wakeRouterAddTitle),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            child: ListTile(
              leading: const Icon(PsIcons.plus),
              title: Text(l.wakeRouterAddNew),
            ),
          ),
          for (final h in existing)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(h.id),
              child: ListTile(
                leading: const Icon(PsIcons.wifiHigh),
                title: Text(h.label),
                subtitle: Text(h.endpoint),
              ),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return null;
    router = existing.where((h) => h.id == picked).firstOrNull;
  }
  if (router == null) {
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
    router = scope.hosts.hosts
        .where((h) => !before.contains(h.id) && h.protocol.overSsh)
        .firstOrNull;
  }
  if (router == null) return null;
  await scope.settings.setWakeRouters(<WakeRouterEntry>[
    ...scope.settings.wakeRouters.where((r) => r.id != router!.id),
    WakeRouterEntry(router.id),
  ]);
  if (context.mounted) await detectRouterNetworks(context, router);
  return router;
}

/// Reads the networks [router] has interfaces on, over SSH, and keeps them.
/// Says what it found, or that it couldn't.
Future<void> detectRouterNetworks(BuildContext context, Host router) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l = context.l10n;
  final client = await openSshClient(context, router);
  if (client == null) return;
  // Connecting and reading the interfaces can take several seconds: say so
  // while it happens, and clear it before the result.
  // Shown at once (an earlier result would queue it), and cleared below
  // by hiding what's current, which is this.
  messenger?.clearSnackBars();
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(minutes: 1),
      content: Row(
        children: <Widget>[
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Tk.s3),
          Expanded(child: Text(l.wakeRouterReading(router.label))),
        ],
      ),
    ),
  );
  List<RouterInterface> interfaces;
  try {
    final out = await client
        .run(routerInterfacesCommand())
        .timeout(const Duration(seconds: 10));
    interfaces = parseRouterInterfaces(terminalDecoder.convert(out));
  } catch (e) {
    debugPrint('ROUTER ${router.label}: no interface list ($e)');
    interfaces = const <RouterInterface>[];
  } finally {
    client.close();
    messenger?.hideCurrentSnackBar();
  }
  debugPrint('ROUTER ${router.label}: interfaces ${interfaces.join(', ')}');
  final nets = lanNetworks(interfaces);
  if (nets.isNotEmpty) {
    await _setNetworks(scope.settings, router.id, nets, manual: false);
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        nets.isEmpty
            ? l.wakeRouterNoNetworks(router.label)
            : l.wakeRouterNetworksFound(
                router.label,
                nets.map((n) => '$n').join(', '),
              ),
      ),
    ),
  );
}

/// Keeps what a router's interfaces say about the networks it serves, as
/// read while waking through it, unless they were set by hand.
Future<void> rememberRouterNetworks(
  SettingsStore settings,
  String routerId,
  List<RouterInterface> interfaces,
) async {
  final entry = settings.wakeRouters.where((r) => r.id == routerId).firstOrNull;
  if (entry == null || entry.manual) return;
  final nets = lanNetworks(interfaces);
  if (nets.isEmpty || _sameNetworks(nets, entry.networks)) return;
  await _setNetworks(settings, routerId, nets, manual: false);
}

bool _sameNetworks(List<Ipv4Net> a, List<Ipv4Net> b) =>
    a.length == b.length && a.every(b.contains);

Future<void> _setNetworks(
  SettingsStore settings,
  String routerId,
  List<Ipv4Net> nets, {
  required bool manual,
}) => settings.setWakeRouters(<WakeRouterEntry>[
  for (final r in settings.wakeRouters)
    r.id == routerId ? r.copyWith(networks: nets, manual: manual) : r,
]);

/// Sets the networks a router serves by hand. Empty goes back to reading
/// them from the router.
Future<void> editRouterNetworks(
  BuildContext context,
  WakeRouterEntry entry,
  Host router,
) async {
  final settings = AppScope.of(context).settings;
  final text = await showDialog<String>(
    context: context,
    builder: (_) => _NetworksDialog(
      router: router,
      initial: entry.servedNetworks(router.address).join('\n'),
    ),
  );
  if (text == null) return;
  final nets = parseNetworkList(text) ?? const <Ipv4Net>[];
  await _setNetworks(settings, entry.id, nets, manual: nets.isNotEmpty);
}

/// Networks typed one per line (or separated by commas or spaces), or null
/// if any of them isn't one.
List<Ipv4Net>? parseNetworkList(String text) {
  final nets = <Ipv4Net>[];
  for (final part in text.split(RegExp(r'[\s,]+'))) {
    if (part.isEmpty) continue;
    final n = Ipv4Net.tryParse(part);
    if (n == null) return null;
    if (!nets.contains(n)) nets.add(n);
  }
  return nets;
}

/// Makes [id] the first router, the one machines on no listed network use.
Future<void> makeDefaultRouter(SettingsStore settings, String id) {
  final all = settings.wakeRouters;
  return settings.setWakeRouters(<WakeRouterEntry>[
    ...all.where((r) => r.id == id),
    ...all.where((r) => r.id != id),
  ]);
}

/// Stops using [id] as a router. Its saved host stays.
Future<void> removeRouter(SettingsStore settings, String id) => settings
    .setWakeRouters(settings.wakeRouters.where((r) => r.id != id).toList());

class _NetworksDialog extends StatefulWidget {
  const _NetworksDialog({required this.router, required this.initial});

  final Host router;
  final String initial;

  @override
  State<_NetworksDialog> createState() => _NetworksDialogState();
}

class _NetworksDialogState extends State<_NetworksDialog> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );
  bool _invalid = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (parseNetworkList(_text.text) == null) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.wakeRouterNetworksTitle(widget.router.label)),
      content: TextField(
        controller: _text,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        autocorrect: false,
        style: const TextStyle(fontFamily: monoFont),
        onChanged: (_) {
          if (_invalid) setState(() => _invalid = false);
        },
        decoration: InputDecoration(
          hintText: '192.168.1.0/24\n192.168.20.0/24',
          helperText: l.wakeRouterNetworksHelp,
          helperMaxLines: 3,
          errorText: _invalid ? l.wakeRouterNetworksInvalid : null,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(onPressed: _save, child: Text(l.editorSave)),
      ],
    );
  }
}
