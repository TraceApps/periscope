import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../app/place_back.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../periscope_server.dart';
import 'install_command.dart';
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
      appBar: AppBar(
        leading: placeBackButton(context),
        title: Text(l.manageDeploy),
      ),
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
              icon: b['sha256'] == null ? PsIcons.prohibit : PsIcons.package,
              iconColor: b['sha256'] == null ? colors.textFaint : null,
              title: '${b['label']}',
              subtitle: b['sha256'] == null
                  ? l.deployNoBuild
                  : l.deployBuildInfo(
                      formatBytes((b['size'] as num?)?.toInt() ?? 0),
                      agoText(context, (b['modified'] as num?)?.toInt()),
                    ),
            ),
        ],
      ),
      SettingsGroup(
        title: l.deployUpdates,
        children: <Widget>[
          if (devices.isEmpty)
            SettingsRow(icon: PsIcons.monitor, title: l.computersNone)
          else
            for (final d in devices)
              SettingsRow(
                icon: d['state'] == 'behind'
                    ? PsIcons.arrowCircleUp
                    : PsIcons.checkCircle,
                iconColor: d['state'] == 'behind' ? colors.accent : null,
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
              icon: PsIcons.arrowCircleUp,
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
            icon: PsIcons.plus,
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
      icon: revoked ? PsIcons.toggleLeft : PsIcons.barcode,
      title: '${k['name']}',
      // As the web console's: its group, how its computers are reached, how
      // many it has added, and until when it works.
      subtitle: <String>[
        '${k['group']}',
        k['access'] == 'ask' ? l.deviceAccessAsk : l.deviceAccessNow,
        max == null ? l.deployKeyUses(uses) : l.deployKeyUsesOf(uses, max),
        if (revoked)
          l.deployKeyOff
        else if (k['expires'] case final num expires)
          expires > DateTime.now().millisecondsSinceEpoch / 1000
              ? l.deployKeyExpires(untilText(context, expires.toInt()))
              : l.deployKeyRanOut
        else
          l.deployKeyNoEnd,
      ].join(' · '),
      // What can be done with it, in words rather than two bare icons.
      below: revoked
          ? null
          : Wrap(
              spacing: Tk.s2,
              children: <Widget>[
                TextButton.icon(
                  icon: const Icon(PsIcons.terminal, size: 18),
                  label: Text(l.deployKeyShowCommand),
                  onPressed: () => unawaited(
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('${k['name']}'),
                        content: SizedBox(
                          width: 440,
                          child: SingleChildScrollView(
                            child: InstallCommandPicker(url: '${k['url']}'),
                          ),
                        ),
                        actions: <Widget>[
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: Text(l.manageDone),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(PsIcons.toggleLeft, size: 18),
                  label: Text(l.deployKeyRevoke),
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
                const SizedBox(height: Tk.s3),
                InstallCommandPicker(url: made['url'] as String),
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
        if (made == null)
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
