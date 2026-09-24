import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/host_editor.dart';
import 'network_scan.dart';
import 'tailscale.dart';

/// Finds hosts to add: on this network, and on the tailnet.
class DiscoveryScreen extends StatelessWidget {
  const DiscoveryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Find Hosts'),
          bottom: const TabBar(
            tabs: <Widget>[
              Tab(text: 'This Network'),
              Tab(text: 'Tailscale'),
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

bool _alreadyAdded(BuildContext context, String address, Protocol protocol) =>
    AppScope.of(context).hosts.hosts
        .any((h) => h.address == address && h.protocol == protocol);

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
    unawaited(_scan());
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

    return Column(
      children: <Widget>[
        if (_scanning) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s1),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _scanning
                      ? 'Looking for SSH, RDP and VNC servers nearby'
                      : '${found.length} ${found.length == 1 ? 'host' : 'hosts'} found',
                  style: t.bodyMedium?.copyWith(color: c.textSecondary),
                ),
              ),
              TextButton.icon(
                onPressed: _scanning ? null : _scan,
                icon: const Icon(Icons.radar, size: 18),
                label: const Text('Scan Again'),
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
                      'Nothing answered. Hosts that are asleep, behind a '
                      'firewall, or on another network will not show up here.',
                      textAlign: TextAlign.center,
                      style: t.bodyMedium?.copyWith(color: c.textSecondary),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    Tk.s4,
                    Tk.s1,
                    Tk.s4,
                    Tk.s6,
                  ),
                  itemCount: found.length,
                  separatorBuilder: (_, _) => const SizedBox(height: Tk.s2),
                  itemBuilder: (context, i) => _FoundTile(host: found[i]),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(host.label, style: t.titleSmall),
            const SizedBox(height: 2),
            Text(
              host.mac == null
                  ? host.address
                  : '${host.address}  ·  ${host.mac}',
              style: monoStyle(context, size: 11.5, color: c.textFaint),
            ),
            const SizedBox(height: Tk.s2),
            Wrap(
              spacing: Tk.s2,
              runSpacing: Tk.s2,
              children: <Widget>[
                for (final s in services)
                  _alreadyAdded(context, host.address, s.protocol)
                      ? Chip(
                          avatar: const Icon(Icons.check, size: 16),
                          label: Text('${s.protocol.label} Added'),
                        )
                      : ActionChip(
                          avatar: const Icon(Icons.add, size: 16),
                          label: Text(
                            s.port == s.protocol.defaultPort
                                ? 'Add ${s.protocol.label}'
                                : 'Add ${s.protocol.label} :${s.port}',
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
        _source = 'From the Tailscale client on this device.';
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
        _source = 'From the Tailscale API.';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is TailscaleApiException
            ? e.message
            : 'Could not reach Tailscale: $e';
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
      return ListView(
        padding: const EdgeInsets.all(Tk.s5),
        children: <Widget>[
          Text('Connect to Your Tailnet', style: t.titleMedium),
          const SizedBox(height: Tk.s2),
          Text(
            Platform.isAndroid || Platform.isIOS
                ? 'The Tailscale app does not share its device list, so '
                      'Periscope asks the Tailscale API instead. Create an '
                      'access token in the admin console under Settings, Keys, '
                      'and paste it here. It is kept in the system keychain.'
                : 'The tailscale command is not available here, so Periscope '
                      'asks the Tailscale API instead. Create an access token '
                      'in the admin console under Settings, Keys, and paste it '
                      'here. It is kept in the system keychain.',
            style: t.bodyMedium?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Tk.s4),
          PasswordField(
            controller: _token,
            labelText: 'API Access Token',
            hintText: 'tskey-api-...',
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
              child: const Text('Load Devices'),
            ),
          ),
        ],
      );
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s1),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(_source, style: t.bodySmall)),
              if (_source.contains('API'))
                TextButton(
                  onPressed: _forgetToken,
                  child: const Text('Forget Token'),
                ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh),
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
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s1, Tk.s4, Tk.s6),
            itemCount: devices.length,
            separatorBuilder: (_, _) => const SizedBox(height: Tk.s2),
            itemBuilder: (context, i) {
              final d = devices[i];
              final protocol = d.likelyProtocol;
              final added = _alreadyAdded(context, d.address, protocol);
              return Card(
                child: ListTile(
                  leading: Icon(
                    Icons.circle,
                    size: 10,
                    color: d.online ? c.reachable : c.textFaint,
                  ),
                  title: Text(d.name),
                  subtitle: Text(
                    '${d.address}  ·  ${d.os.isEmpty ? 'unknown' : d.os}',
                    style: monoStyle(context, size: 11.5, color: c.textFaint),
                  ),
                  trailing: added
                      ? const Chip(
                          avatar: Icon(Icons.check, size: 16),
                          label: Text('Added'),
                        )
                      : ActionChip(
                          avatar: const Icon(Icons.add, size: 16),
                          label: Text('Add ${protocol.label}'),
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
        ),
      ],
    );
  }
}
