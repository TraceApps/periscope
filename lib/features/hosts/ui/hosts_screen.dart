import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../model/host.dart';
import '../../discovery/discovery_screen.dart';
import '../../sessions/session_manager.dart';
import '../../tunnels/tunnels_screen.dart';
import '../../wake/wake_dialog.dart';
import 'host_editor.dart';
import 'host_tile.dart';

class HostsScreen extends StatefulWidget {
  const HostsScreen({super.key});

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  final Map<String, Reachability> _status = <String, Reachability>{};
  final TextEditingController _search = TextEditingController();
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (AppScope.of(context).settings.probeOnLaunch) _refresh();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final scope = AppScope.of(context);
    if (scope.hosts.hosts.isEmpty) return;
    setState(() => _probing = true);
    final results = await scope.probe.probeAll(scope.hosts.hosts);
    if (!mounted) return;
    setState(() {
      _status
        ..clear()
        ..addAll(results);
      _probing = false;
    });
  }

  /// Asks first when the user has turned that on. A machine waking on its own
  /// is surprising enough that some people want every wake to be deliberate.
  Future<bool> _confirmWake(Host host, {required bool thenConnect}) async {
    if (!AppScope.of(context).settings.confirmBeforeWake) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(thenConnect ? 'Wake and Connect?' : 'Wake Host?'),
        content: Text(
          thenConnect
              ? '${host.label} is not answering. Send a magic packet and '
                    'connect when it is up?'
              : 'Send a magic packet to ${host.label}?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(thenConnect ? 'Wake and Connect' : 'Wake'),
          ),
        ],
      ),
    );
    return go == true && mounted;
  }

  Future<void> _wake(Host host) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);

    if (!await _confirmWake(host, thenConnect: false)) return;

    final result = await scope.wake.wake(
      mac: host.macAddress!,
      address: host.address,
      // We cannot know the remote prefix, so assume a router is in the path.
      // Being honest about the ARP caveat is better than a false green tick.
      sameSubnet: false,
    );

    if (!mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              result.sent
                  ? 'Magic packet sent to ${host.label}'
                  : 'Could not send: ${result.error}',
            ),
            if (result.sent) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                result.targets.join('  '),
                style: monoStyle(context, size: 11),
              ),
              if (result.arpCaveat) ...<Widget>[
                const SizedBox(height: Tk.s1),
                Text(
                  'If nothing happens, the router\'s ARP entry has expired. '
                  'A static ARP entry for this host makes it reliable.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ],
        ),
        action: result.sent
            ? SnackBarAction(label: 'Recheck', onPressed: _refresh)
            : null,
      ),
    );
  }

  /// Makes sure a wakeable host is up before connecting to it. Returns false
  /// if the user gave up waiting.
  Future<bool> _ensureAwake(Host host) async {
    final scope = AppScope.of(context);
    // Waking goes to the host itself, which a tunnelled host cannot be
    // reached by directly.
    if (!host.canWake ||
        !scope.settings.wakeOnConnect ||
        host.jumpHostId != null) {
      return true;
    }
    // Trust a fresh "reachable"; anything else is worth a quick look, since
    // a probe of a host that is up returns in milliseconds.
    if (_status[host.id] == Reachability.reachable) return true;
    final state = await scope.probe.probe(host);
    if (!mounted) return false;
    setState(() => _status[host.id] = state);
    if (state == Reachability.reachable) return true;

    if (!await _confirmWake(host, thenConnect: true)) return false;
    if (!mounted) return false;
    final go = await wakeAndWaitFor(context, host);
    if (!mounted) return false;
    if (go) unawaited(_refreshOne(host));
    return go;
  }

  Future<void> _refreshOne(Host host) async {
    final state = await AppScope.of(context).probe.probe(host);
    if (mounted) setState(() => _status[host.id] = state);
  }

  Future<void> _connect(Host host) async {
    if (host.protocol == Protocol.ssh &&
        (host.username == null || host.username!.isEmpty)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Set a username on this host first')),
        );
      return;
    }

    if (!await _ensureAwake(host) || !mounted) return;

    AppScope.of(context).sessions.open(
      host,
      host.protocol == Protocol.ssh
          ? SessionKind.terminal
          : SessionKind.desktop,
    );
  }

  Future<void> _openFiles(Host host) async {
    if (!await _ensureAwake(host) || !mounted) return;
    AppScope.of(context).sessions.open(host, SessionKind.files);
  }

  List<Host> _filtered(List<Host> hosts) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return hosts;
    return hosts
        .where(
          (h) =>
              h.label.toLowerCase().contains(q) ||
              h.address.toLowerCase().contains(q) ||
              h.tags.any((t) => t.toLowerCase().contains(q)),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final c = PsColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Periscope'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Find Hosts',
            icon: const Icon(Icons.radar),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DiscoveryScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Recheck All Hosts',
            onPressed: _probing ? null : _refresh,
            icon: _probing
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.textSecondary,
                    ),
                  )
                : const Icon(Icons.refresh),
          ),
          const SizedBox(width: Tk.s1),
          Padding(
            padding: const EdgeInsets.only(right: Tk.s4),
            child: FilledButton.icon(
              onPressed: () async {
                if (await showHostEditor(context)) _refresh();
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Host'),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[scope.hosts, scope.tunnels]),
        builder: (context, _) {
          if (!scope.hosts.isLoaded) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = scope.hosts.hosts;
          if (all.isEmpty) return const _EmptyState();

          final hosts = _filtered(all);
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s4, Tk.s3),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Filter by name, address or tag',
                    prefixIcon: Icon(
                      Icons.search,
                      size: 18,
                      color: c.textFaint,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => setState(() => _search.clear()),
                          ),
                  ),
                ),
              ),
              Expanded(
                child: hosts.isEmpty
                    ? Center(
                        child: Text(
                          'No host matches "${_search.text.trim()}"',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            // One column on a phone, more as width allows.
                            // ~340px per tile keeps the endpoint readable
                            // without wrapping.
                            final columns = (constraints.maxWidth / 340)
                                .floor()
                                .clamp(1, 4);
                            return GridView.builder(
                              padding: const EdgeInsets.fromLTRB(
                                Tk.s4,
                                0,
                                Tk.s4,
                                Tk.s6,
                              ),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisSpacing: Tk.s3,
                                    crossAxisSpacing: Tk.s3,
                                    mainAxisExtent: 104,
                                  ),
                              itemCount: hosts.length,
                              itemBuilder: (context, i) {
                                final host = hosts[i];
                                return HostTile(
                                  host: host,
                                  status:
                                      _status[host.id] ?? Reachability.unknown,
                                  onConnect: () => _connect(host),
                                  onWake: () => _wake(host),
                                  onFiles: host.protocol == Protocol.ssh
                                      ? () => _openFiles(host)
                                      : null,
                                  onTunnels: host.protocol == Protocol.ssh
                                      ? () => Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                TunnelsScreen(hostId: host.id),
                                          ),
                                        )
                                      : null,
                                  activeTunnels: scope.tunnels.activeCount(
                                    host,
                                  ),
                                  onEdit: () async {
                                    if (await showHostEditor(
                                      context,
                                      existing: host,
                                    )) {
                                      _refresh();
                                    }
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(Tk.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.travel_explore_outlined, size: 40, color: c.textFaint),
              const SizedBox(height: Tk.s4),
              Text('No Hosts Yet', style: text.titleLarge),
              const SizedBox(height: Tk.s2),
              Text(
                'Add a machine to connect to. Give it a MAC address and '
                'Periscope can wake it before connecting.',
                textAlign: TextAlign.center,
                style: text.bodyMedium,
              ),
              const SizedBox(height: Tk.s5),
              FilledButton.icon(
                onPressed: () => showHostEditor(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Your First Host'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
