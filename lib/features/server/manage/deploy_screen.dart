import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../periscope_server.dart';
import 'manage_common.dart';

/// The agent builds the server holds, which computers are behind them (and
/// the button that brings them up), and the deploy keys scripts use to add
/// computers. Admins only.
class DeployScreen extends StatefulWidget {
  const DeployScreen({super.key});

  @override
  State<DeployScreen> createState() => _DeployScreenState();
}

class _DeployScreenState extends State<DeployScreen>
    with ServerLoader<DeployScreen, Map<String, Object?>> {
  PeriscopeServer get _server => AppScope.of(context).server!;

  List<Map<String, Object?>> _list(String key) => <Map<String, Object?>>[
    for (final e in (data![key] as List? ?? const <Object?>[]))
      (e as Map).cast<String, Object?>(),
  ];

  @override
  Future<Map<String, Object?>> fetch() async =>
      ((await _server.api('GET', '/deploy')) as Map).cast<String, Object?>();

  Future<void> _updateAll() async {
    final l = context.l10n;
    Map? sent;
    if (await attempt(context, () async {
          sent = await _server.api(
            'POST',
            '/deploy/update',
            body: const {},
          ) as Map;
        }) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l.deployUpdateSent((sent?['sent'] as num?)?.toInt() ?? 0),
          ),
        ),
      );
      await reload();
    }
  }

  Future<void> _newKey() async {
    await showDialog<void>(context: context, builder: (_) => _NewKey(_server));
    if (mounted) unawaited(reload());
  }

  Future<void> _revoke(Map<String, Object?> key) async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.deployKeyRevokeTitle('${key['name']}'),
      body: l.deployKeyRevokeBody,
      action: l.deployKeyRevoke,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/deploy/keys/${key['token']}'),
    )) {
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.manageDeploy)),
      body: data == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(children: _groups(l)),
    );
  }

  List<Widget> _groups(AppLocalizations l) {
    final colors = PsColors.of(context);
    final builds = _list('builds');
    final devices = _list('devices');
    final keys = _list('keys');
    final behind = devices
        .where((d) => d['state'] == 'behind' && d['online'] == true)
        .length;
    return <Widget>[
      SettingsGroup(
        title: l.deployBuilds,
        footer: l.deployBuildsBody,
        children: <Widget>[
          for (final b in builds)
            SettingsRow(
              icon: b['sha256'] == null
                  ? Icons.block_rounded
                  : Icons.inventory_2_outlined,
              iconColor: b['sha256'] == null ? colors.textFaint : null,
              title: '${b['label']}',
              subtitle: b['sha256'] == null
                  ? l.deployNoBuild
                  : l.deployBuildInfo(
                      formatBytes((b['size'] as num?)?.toInt() ?? 0),
                      whenText(context, (b['modified'] as num?)?.toInt()),
                    ),
            ),
        ],
      ),
      SettingsGroup(
        title: l.deployUpdates,
        children: <Widget>[
          if (devices.isEmpty)
            SettingsRow(
              icon: Icons.desktop_windows_outlined,
              title: l.computersNone,
            )
          else
            for (final d in devices)
              SettingsRow(
                icon: d['state'] == 'behind'
                    ? Icons.upgrade_rounded
                    : Icons.check_circle_outline_rounded,
                iconColor: d['state'] == 'behind' ? colors.sleeping : null,
                title: '${d['name']}',
                subtitle: l.deployComputerInfo(
                  '${d['label']}',
                  '${d['version'] ?? '?'}',
                ),
                trailing: Text(switch (d['state']) {
                  'current' => l.agentCurrent,
                  'behind' => l.agentBehind,
                  'no-build' => l.agentNoBuild,
                  _ => l.agentUnknown,
                }, style: Theme.of(context).textTheme.bodySmall),
              ),
          if (devices.isNotEmpty)
            SettingsLink(
              icon: Icons.upload_rounded,
              title: l.deployUpdateAll(behind),
              subtitle: behind == 0 ? l.deployUpdateNone : null,
              onTap: behind == 0 ? () {} : () => unawaited(_updateAll()),
            ),
        ],
      ),
      SettingsGroup(
        title: l.deployKeys,
        footer: l.deployKeysBody,
        children: <Widget>[
          for (final k in keys) _keyRow(l, k),
          SettingsLink(
            icon: Icons.add_rounded,
            title: l.deployKeyNew,
            onTap: () => unawaited(_newKey()),
          ),
        ],
      ),
    ];
  }

  Widget _keyRow(AppLocalizations l, Map<String, Object?> k) {
    final revoked = k['revoked'] == true;
    final max = (k['max_uses'] as num?)?.toInt();
    final uses = (k['uses'] as num?)?.toInt() ?? 0;
    return SettingsRow(
      icon: revoked ? Icons.key_off_outlined : Icons.key_rounded,
      title: '${k['name']}',
      subtitle: <String>[
        '${k['group']}',
        max == null ? l.deployKeyUses(uses) : l.deployKeyUsesOf(uses, max),
        if (revoked) l.deployKeyOff,
        if (!revoked && k['expires'] != null)
          l.deployKeyExpires(whenText(context, (k['expires'] as num).toInt())),
      ].join(' · '),
      trailing: revoked
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: l.deployKeyCopyCommand,
                  icon: const Icon(Icons.content_copy_rounded, size: 20),
                  onPressed: () =>
                      unawaited(copyText(context, '${k['command']}')),
                ),
                if (k['windows_command'] != null)
                  IconButton(
                    tooltip: l.deployKeyCopyWindowsCommand,
                    icon: const Icon(Icons.window_rounded, size: 20),
                    onPressed: () =>
                        unawaited(copyText(context, '${k['windows_command']}')),
                  ),
                IconButton(
                  tooltip: l.deployKeyRevoke,
                  icon: const Icon(Icons.block_rounded, size: 20),
                  onPressed: () => unawaited(_revoke(k)),
                ),
              ],
            ),
    );
  }
}

class _NewKey extends StatefulWidget {
  const _NewKey(this.server);
  final PeriscopeServer server;

  @override
  State<_NewKey> createState() => _NewKeyState();
}

class _NewKeyState extends State<_NewKey> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _group = TextEditingController(text: 'Home');
  final TextEditingController _uses = TextEditingController();
  final TextEditingController _days = TextEditingController();
  String _access = 'unattended';
  Map<String, Object?>? _made;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _group.dispose();
    _uses.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uses = int.tryParse(_uses.text.trim());
      final days = int.tryParse(_days.text.trim());
      final body = await widget.server.api(
        'POST',
        '/deploy/keys',
        body: <String, Object?>{
          'name': _name.text.trim(),
          'group': _group.text.trim(),
          'access': _access,
          'max_uses': uses,
          'days': days,
        },
      ) as Map;
      if (mounted) {
        setState(() {
          _made = body.cast<String, Object?>();
          _busy = false;
        });
      }
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final made = _made;
    return AlertDialog(
      title: Text(made == null ? l.deployKeyNew : l.deployKeyReady),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (made == null) ...<Widget>[
                TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 60,
                  decoration: InputDecoration(labelText: l.deployKeyName),
                ),
                TextField(
                  controller: _group,
                  maxLength: 40,
                  decoration: InputDecoration(labelText: l.deployKeyGroup),
                ),
                const SizedBox(height: Tk.s2),
                SegmentedButton<String>(
                  segments: <ButtonSegment<String>>[
                    ButtonSegment<String>(
                      value: 'unattended',
                      label: Text(l.deviceAccessNow),
                    ),
                    ButtonSegment<String>(
                      value: 'ask',
                      label: Text(l.deviceAccessAsk),
                    ),
                  ],
                  selected: <String>{_access},
                  onSelectionChanged: (v) => setState(() => _access = v.first),
                ),
                const SizedBox(height: Tk.s3),
                TextField(
                  controller: _uses,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.deployKeyMaxUses),
                ),
                TextField(
                  controller: _days,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: l.deployKeyDays),
                ),
              ] else ...<Widget>[
                Text(
                  l.deployKeyRunBody,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Tk.s2),
                Text(
                  l.addComputerLinux,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SelectableText(
                  made['command'] as String,
                  style: monoStyle(context, size: 12),
                ),
                if (made['windows_command'] != null) ...<Widget>[
                  const SizedBox(height: Tk.s2),
                  Text(
                    l.addComputerWindows,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  SelectableText(
                    made['windows_command'] as String,
                    style: monoStyle(context, size: 12),
                  ),
                ],
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        if (made != null) ...<Widget>[
          if (made['windows_command'] != null)
            TextButton(
              onPressed: () => unawaited(
                copyText(context, made['windows_command'] as String),
              ),
              child: Text(l.deployKeyCopyWindowsCommand),
            ),
          TextButton(
            onPressed: () =>
                unawaited(copyText(context, made['command'] as String)),
            child: Text(l.deployKeyCopyCommand),
          ),
        ] else
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
        FilledButton(
          onPressed: _busy || (made == null && _name.text.trim().isEmpty)
              ? null
              : made == null
              ? () => unawaited(_make())
              : () => Navigator.of(context).pop(),
          child: Text(made == null ? l.deployKeyMake : l.manageDone),
        ),
      ],
    );
  }
}
