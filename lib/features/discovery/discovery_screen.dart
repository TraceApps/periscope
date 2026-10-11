import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/host_editor.dart';
import '../hosts/ui/os_badge.dart';
import '../shortcuts/launcher_shortcuts.dart';
import 'network_scan.dart';
import 'tailscale.dart';
import '../../l10n/l10n.dart';

/// Finds hosts to add: on this network, and on the tailnet.
class DiscoveryScreen extends StatelessWidget {
  const DiscoveryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.discoveryTitle),
          // Half the width each on a phone; beside each other at the start
          // on a wide window, rather than a screen apart.
          bottom: TabBar(
            isScrollable:
                MediaQuery.sizeOf(context).width >= Breakpoints.medium,
            tabAlignment: MediaQuery.sizeOf(context).width >= Breakpoints.medium
                ? TabAlignment.start
                : TabAlignment.fill,
            tabs: <Widget>[
              Tab(text: context.l10n.discoveryThisNetwork),
              const Tab(text: 'Tailscale'),
            ],
          ),
        ),
        body: const TabBarView(
          children: <Widget>[_NetworkTab(), _TailscaleTab()],
        ),
      ),
    );
  }
}

/// Opens the editor pre-filled, so a found host is one tap from saved.
Future<void> _add(
  BuildContext context, {
  required String label,
  required String address,
  required Protocol protocol,
  required int port,
  String? mac,
}) async {
  await showHostEditor(
    context,
    template: Host(
      id: '',
      label: label,
      address: address,
      protocol: protocol,
      port: port,
      macAddress: mac,
    ),
  );
}

/// Rebuilds a tab as hosts are added, so found entries flip to "Added".
mixin _FollowsHosts<T extends StatefulWidget> on State<T> {
  Listenable? _hosts;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hosts = AppScope.of(context).hosts;
    if (!identical(hosts, _hosts)) {
      _hosts?.removeListener(_hostsChanged);
      _hosts = hosts..addListener(_hostsChanged);
    }
  }

  void _hostsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _hosts?.removeListener(_hostsChanged);
    super.dispose();
  }
}

/// The saved host at [address] over [protocol], if there is one.
Host? _saved(BuildContext context, String address, Protocol protocol) =>
    AppScope.of(context).hosts.hosts
        .where((h) => h.address == address && h.protocol == protocol)
        .firstOrNull;

/// Already saved: one tap connects, from the host list, which wakes it
/// first where it's asleep and so on.
Widget _connectChip(BuildContext context, Host host, {String? label}) =>
    ActionChip(
      avatar: const Icon(PsIcons.plugsConnected, size: 16),
      label: Text(label ?? context.l10n.commonConnect),
      onPressed: () {
        HostRequests.instance.add(HostRequestKind.connect, host.id);
        Navigator.of(context).popUntil((r) => r.isFirst);
      },
    );

class _NetworkTab extends StatefulWidget {
  const _NetworkTab();

  @override
  State<_NetworkTab> createState() => _NetworkTabState();
}

class _NetworkTabState extends State<_NetworkTab>
    with AutomaticKeepAliveClientMixin, _FollowsHosts {
  NetworkScanner _scanner = NetworkScanner();
  bool _scanning = false;
  bool _scanned = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // After the first frame: the scan reads the saved hosts from the app,
    // which initState may not.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_scan());
    });
  }

  Future<void> _scan() async {
    if (_scanning) return;
    // Also knock on the ports saved hosts use: whoever moved RDP to 33892 on
    // one machine has usually done it on the others too.
    final custom = <int, Protocol>{
      for (final h in AppScope.of(context).hosts.hosts)
        if (!NetworkScanner.defaultPorts.contains(h.port)) h.port: h.protocol,
    };
    final scanner = NetworkScanner(
      ports: <int>[...NetworkScanner.defaultPorts, ...custom.keys],
      classify: (port) => custom[port] ?? protocolForPort(port),
    );
    setState(() {
      _scanner = scanner;
      _scanning = true;
    });
    void changed() {
      if (mounted) setState(() {});
    }

    await withMulticastLock(
      () => Future.wait(<Future<void>>[
        scanner.browse(onChange: changed),
        scanner.sweepLocal(onChange: changed),
      ]),
    );
    await scanner.resolveNames(onChange: changed);
    if (mounted) {
      setState(() {
        _scanning = false;
        _scanned = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final found = _scanner.found.where((h) => h.services.isNotEmpty).toList();

    // Nothing yet: the page says what it's doing, not an empty list.
    if (_scanning && found.isEmpty) {
      return Column(
        children: <Widget>[
          const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(Tk.s6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(PsIcons.binoculars, size: 48, color: c.accent),
                    const SizedBox(height: Tk.s4),
                    Text(
                      context.l10n.discoveryScanning,
                      textAlign: TextAlign.center,
                      style: t.bodyLarge?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: <Widget>[
        if (_scanning) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s1),
          child: Row(
            children: <Widget>[
              Expanded(
                // The count once there's something, with the bar above
                // saying it's still looking.
                child: Text(
                  _scanning && found.isEmpty
                      ? context.l10n.discoveryScanning
                      : context.l10n.discoveryFound(found.length),
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ),
              TextButton.icon(
                onPressed: _scanning ? null : _scan,
                icon: const Icon(PsIcons.binoculars, size: 18),
                label: Text(context.l10n.discoveryScanAgain),
              ),
            ],
          ),
        ),
        Expanded(
          child: found.isEmpty && _scanned
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Tk.s6),
                    child: Text(
                      context.l10n.discoveryNothing,
                      textAlign: TextAlign.center,
                      style: t.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ),
                )
              // Side by side on a wide window.
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    Tk.s4,
                    Tk.s1,
                    Tk.s5,
                    Tk.s6,
                  ),
                  child: BalancedColumns(
                    minColumnWidth: 420,
                    spacing: Tk.s3,
                    runSpacing: Tk.s2,
                    children: <Widget>[
                      for (final h in found) _FoundTile(host: h),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _FoundTile extends StatelessWidget {
  const _FoundTile({required this.host});

  final FoundHost host;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final services = host.services.toList()
      ..sort((a, b) => a.protocol.index.compareTo(b.protocol.index));
    // Saved here already, under any protocol: by its name, and what it runs
    // where that's known.
    final saved = AppScope.of(context).hosts.hosts
        .where((h) => h.address == host.address)
        .toList();
    final savedAs = saved.map((h) => h.label).firstOrNull;
    final os = saved.map((h) => h.os).nonNulls.firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (os != null) ...<Widget>[
                  OsBadge(os: os, size: 32),
                  const SizedBox(width: Tk.s3),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // An address with no name is the title itself, not
                      // said twice.
                      Text(host.name ?? host.address, style: t.titleSmall),
                      if (host.name != null || host.mac != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          <String>[
                            if (host.name != null) host.address,
                            ?host.mac,
                          ].join('  ·  '),
                          style: monoStyle(
                            context,
                            size: 12.5,
                            color: c.textFaint,
                          ),
                        ),
                      ],
                      if (savedAs != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.discoverySavedAs(savedAs),
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Tk.s2),
            Wrap(
              spacing: Tk.s2,
              runSpacing: Tk.s2,
              children: <Widget>[
                for (final s in services)
                  if (_saved(context, host.address, s.protocol)
                      case final saved?)
                    _connectChip(
                      context,
                      saved,
                      label: context.l10n.discoveryConnectProtocol(
                        s.protocol.label,
                      ),
                    )
                  else
                    ActionChip(
                      avatar: const Icon(PsIcons.plus, size: 16),
                      label: Text(
                        s.port == s.protocol.defaultPort
                            ? context.l10n.discoveryAdd(s.protocol.label)
                            : context.l10n.discoveryAddPort(
                                s.protocol.label,
                                '${s.port}',
                              ),
                      ),
                      onPressed: () => _add(
                        context,
                        label: host.name ?? host.address,
                        address: host.address,
                        protocol: s.protocol,
                        port: s.port,
                        mac: host.mac,
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TailscaleTab extends StatefulWidget {
  const _TailscaleTab();

  @override
  State<_TailscaleTab> createState() => _TailscaleTabState();
}

class _TailscaleTabState extends State<_TailscaleTab>
    with AutomaticKeepAliveClientMixin, _FollowsHosts {
  static const String _tokenKey = 'tailscale.api-token';

  List<TailnetDevice>? _devices;
  String? _error;
  bool _loading = true;
  String _source = '';
  bool _fromApi = false;
  final TextEditingController _token = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // The tailscale command first: no token needed on a machine running it.
    final local = await tailnetFromLocalCli();
    if (!mounted) return;
    if (local != null) {
      setState(() {
        _devices = local;
        _source = tr.discoveryFromClient;
        _fromApi = false;
        _loading = false;
      });
      return;
    }
    final saved = await AppScope.of(context).vault.secret(_tokenKey);
    if (!mounted) return;
    if (saved == null) {
      setState(() => _loading = false);
      return;
    }
    await _fetch(saved, save: false);
  }

  Future<void> _fetch(String token, {required bool save}) async {
    final vault = AppScope.of(context).vault;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final devices = await tailnetFromApi(token.trim());
      if (save) await vault.setSecret(_tokenKey, token.trim());
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _source = tr.discoveryFromApi;
        _fromApi = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is TailscaleApiException
            ? e.message
            : tr.discoveryTailscaleFailed('$e');
        _loading = false;
      });
    }
  }

  Future<void> _forgetToken() async {
    await AppScope.of(context).vault.setSecret(_tokenKey, null);
    if (mounted) {
      setState(() {
        _devices = null;
        _source = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    if (_loading) return const Center(child: CircularProgressIndicator());

    final devices = _devices;
    if (devices == null) {
      // A form: a readable width however wide the window.
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(Tk.s5),
            children: <Widget>[
              Text(context.l10n.discoveryTailnetTitle, style: t.titleMedium),
              const SizedBox(height: Tk.s2),
              Text(
                Platform.isAndroid || Platform.isIOS
                    ? context.l10n.discoveryTailnetMobile
                    : context.l10n.discoveryTailnetDesktop,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: Tk.s4),
              PasswordField(
                controller: _token,
                labelText: context.l10n.discoveryToken,
                hintText: 'tskey-api-…',
                onSubmitted: (v) => _fetch(v, save: true),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: Tk.s2),
                Text(_error!, style: t.bodySmall?.copyWith(color: c.danger)),
              ],
              const SizedBox(height: Tk.s3),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => _fetch(_token.text, save: true),
                  child: Text(context.l10n.discoveryLoad),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s1),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(_source, style: t.bodySmall)),
              if (_fromApi)
                TextButton(
                  onPressed: _forgetToken,
                  child: Text(context.l10n.discoveryForgetToken),
                ),
              IconButton(
                tooltip: context.l10n.filesRefresh,
                onPressed: _load,
                icon: const Icon(PsIcons.arrowClockwise),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
            child: Text(_error!, style: t.bodySmall?.copyWith(color: c.danger)),
          ),
        Expanded(
          // Side by side on a wide window.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s1, Tk.s5, Tk.s6),
            child: BalancedColumns(
              minColumnWidth: 420,
              spacing: Tk.s3,
              runSpacing: Tk.s2,
              children: <Widget>[
                for (var i = 0; i < devices.length; i++)
                  Builder(
                    builder: (context) {
                      final d = devices[i];
                      final protocol = d.likelyProtocol;
                      final saved = _saved(context, d.address, protocol);
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            PsIcons.circleFill,
                            size: 10,
                            color: d.online ? c.reachable : c.textFaint,
                          ),
                          title: Text(d.name),
                          subtitle: Text.rich(
                            TextSpan(
                              children: <InlineSpan>[
                                TextSpan(
                                  text: <String>[
                                    d.address,
                                    if (d.os.isNotEmpty) d.os,
                                  ].join('  ·  '),
                                  style: monoStyle(
                                    context,
                                    size: 12.5,
                                    color: c.textFaint,
                                  ),
                                ),
                                // Saved under another name here: which.
                                if (saved != null && saved.label != d.name)
                                  TextSpan(
                                    text:
                                        '\n${context.l10n.discoverySavedAs(saved.label)}',
                                  ),
                              ],
                            ),
                          ),
                          trailing: saved != null
                              ? _connectChip(context, saved)
                              : ActionChip(
                                  avatar: const Icon(PsIcons.plus, size: 16),
                                  label: Text(
                                    context.l10n.discoveryAdd(protocol.label),
                                  ),
                                  onPressed: () => _add(
                                    context,
                                    label: d.name,
                                    address: d.address,
                                    protocol: protocol,
                                    port: protocol.defaultPort,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
