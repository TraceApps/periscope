import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/ps_select.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../periscope_server.dart';
import 'install_command.dart';
import 'manage_common.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';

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

  /// Updates [ids] (every computer behind, without), as the web console's.
  Future<void> _updateAll([List<int>? ids]) async {
    final l = context.l10n;
    Map? sent;
    if (await attempt(context, () async {
          sent = await _server.api(
            'POST',
            '/deploy/update',
            body: ids == null ? const {} : <String, Object?>{'devices': ids},
          ) as Map;
        }) &&
        mounted) {
      ScaffoldMessenger.of(context)
          .toast(l.deployUpdateSent((sent?['sent'] as num?)?.toInt() ?? 0));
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
      done: l.deployKeyRevoked('${key['name']}'),
    )) {
      await reload();
    }
  }

  /// Turned-off keys, shown or kept out of the way (the web's too).
  bool _showRevoked = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(title: l.manageDeploy, intro: l.deployIntro),
        children: data == null
            ? <Widget>[
                FullWidth(
                  child: LoadState(
                    error: loadError,
                    padded: false,
                    onRetry: () => unawaited(reload()),
                  ),
                ),
              ]
            : _groups(l),
      ),
    );
  }

  List<Widget> _groups(AppLocalizations l) {
    final colors = PsColors.of(context);
    final builds = _list('builds');
    final devices = _list('devices');
    final allKeys = _list('keys');
    final revokedCount = allKeys.where((k) => k['revoked'] == true).length;
    final keys = allKeys
        .where((k) => _showRevoked || k['revoked'] != true)
        .toList();
    final behind = devices
        .where((d) => d['state'] == 'behind' && d['online'] == true)
        .length;
    // Up to date only when every one is on this server's build: one with
    // no build here to compare (or not known yet) isn't (it read "0 of 1
    // ... on this server's build" beside "Every computer is up to date").
    final allCurrent =
        devices.isNotEmpty && devices.every((d) => d['state'] == 'current');
    final current = devices.where((d) => d['state'] == 'current').length;
    return <Widget>[
      // As the web console's: how many are on the newest build, the builds
      // here (each with its hash), then each computer.
      SettingsGroup(
        title: l.deployUpdates,
        footer: l.deployOnBuild(current, devices.length),
        // Update All at the top, beside the heading, as the web's; up to
        // date only when all are on its build, offline ones too.
        action: Wrap(
          spacing: Tk.s3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            if (allCurrent)
              Text(
                l.deployUpdateNone,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.textSecondary),
              ),
            FilledButton.icon(
              onPressed: behind == 0 ? null : () => unawaited(_updateAll()),
              icon: const Icon(PsIcons.arrowCircleUp, size: 18),
              label: Text(l.deployUpdateAll(behind)),
            ),
          ],
        ),
        children: <Widget>[
          for (final b in builds)
            SettingsRow(
              icon: b['sha256'] == null ? PsIcons.prohibit : PsIcons.package,
              iconColor: b['sha256'] == null ? colors.textFaint : null,
              title: '${b['label']}',
              subtitle: b['sha256'] == null
                  ? l.deployNoBuild
                  // Built on a date, as the web's says it.
                  : '${l.deployBuildHash(_short('${b['sha256']}'))} · '
                        '${l.deployBuildInfo(formatBytes((b['size'] as num?)?.toInt() ?? 0), _date((b['modified'] as num?)?.toInt()))}',
            ),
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
                subtitle: <String>[
                  l.deployComputerInfo(
                    '${d['label']}',
                    '${d['version'] ?? '?'}',
                  ),
                  switch (d['state']) {
                    'current' => l.agentCurrent,
                    'behind' => l.agentBehind,
                    'no-build' => l.agentNoBuild,
                    _ => l.agentUnknown,
                  },
                  // When it happens, as the web says it.
                  if (d['online'] != true)
                    l.deployNoteOffline
                  else if (d['state'] == 'behind' && d['in_use'] == true)
                    l.deployNoteAfterSession,
                ].join(' · '),
                // Each one updated on its own, as the web's rows.
                trailing: d['state'] == 'behind'
                    ? TextButton(
                        onPressed: d['online'] == true
                            ? () => unawaited(
                                _updateAll(<int>[(d['id'] as num).toInt()]),
                              )
                            : null,
                        child: Text(l.deployUpdateOne),
                      )
                    : null,
              ),
        ],
      ),
      SettingsGroup(
        title: l.deployKeys,
        footer: l.deployKeysBody,
        // New Key beside the heading, as the web's.
        action: OutlinedButton.icon(
          onPressed: () => unawaited(_newKey()),
          icon: const Icon(PsIcons.plus, size: 18),
          label: Text(l.deployKeyNew),
        ),
        children: <Widget>[
          if (allKeys.isEmpty)
            SettingsRow(
              icon: PsIcons.barcode,
              title: l.deployKeysNoneTitle,
              subtitle: l.deployKeysNoneBody,
            ),
          for (final k in keys) _keyRow(l, k),
          if (revokedCount > 0)
            SettingsLink(
              icon: _showRevoked ? PsIcons.eyeSlash : PsIcons.eye,
              title: _showRevoked
                  ? l.deployKeysHideOff(revokedCount)
                  : l.deployKeysShowOff(revokedCount),
              onTap: () => setState(() => _showRevoked = !_showRevoked),
            ),
        ],
      ),
    ];
  }

  /// The day a build was made: "Oct 21, 2026", as the web's Deploy.
  String _date(int? unix) => unix == null
      ? context.l10n.manageNever
      : DateFormat.yMMMd(Localizations.localeOf(context).toString())
            .format(DateTime.fromMillisecondsSinceEpoch(unix * 1000));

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
      // Its command right there to copy (as the web's), then Turn Off.
      below: revoked
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                InstallCommandPicker(url: '${k['url']}'),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(PsIcons.toggleLeft, size: 18),
                    label: Text(l.deployKeyRevoke),
                    onPressed: () => unawaited(_revoke(k)),
                  ),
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

  /// How long it works: 1, 7 or 30 days, or until turned off (null), as
  /// the web console's choice.
  int? _days = 30;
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
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uses = int.tryParse(_uses.text.trim());
      final days = _days;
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
      title: DialogTitle(made == null ? l.deployKeyNew : l.deployKeyReady),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (made == null) ...<Widget>[
                LabeledField(
                  label: l.deployKeyName,
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    maxLength: 60,
                    decoration: InputDecoration(),
                  ),
                ),
                LabeledField(
                  label: l.deployKeyGroup,
                  child: TextField(
                    controller: _group,
                    maxLength: 40,
                    decoration: InputDecoration(),
                  ),
                ),
                const SizedBox(height: Tk.s2),
                PillChoice<String>(
                  options: <PillOption<String>>[
                    PillOption<String>('unattended', l.deviceAccessNow),
                    PillOption<String>('ask', l.deviceAccessAsk),
                  ],
                  value: _access,
                  onChanged: (v) => setState(() => _access = v),
                ),
                const SizedBox(height: Tk.s3),
                LabeledField(
                  label: l.deployKeyMaxUses,
                  child: TextField(
                    controller: _uses,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(hintText: l.shareLinkAnyNumber),
                  ),
                ),
                LabeledField(
                  label: l.deployKeyWorksFor,
                  child: PsSelect<int>(
                    value: _days ?? 0,
                    decoration: InputDecoration(),
                    options: <(int, String)>[
                      (1, l.deployKeyDaysOption(1)),
                      (7, l.deployKeyDaysOption(7)),
                      (30, l.deployKeyDaysOption(30)),
                      (0, l.deployKeyUntilOff),
                    ],
                    onChanged: (v) => setState(() => _days = v == 0 ? null : v),
                  ),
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

/// A hash's first eight characters, as the web console shows a build's.
String _short(String sha) => sha.length > 8 ? sha.substring(0, 8) : sha;
