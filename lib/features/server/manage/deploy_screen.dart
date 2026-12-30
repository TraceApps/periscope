import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/ps_select.dart';
import '../../../core/widgets/route_front.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;
import '../periscope_server.dart';
import '../../../core/theme/theme.dart';
import 'admin_words.dart';
import 'install_command.dart';
import 'manage_common.dart';
import '../../../core/widgets/choice_cards.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/dialog_motion.dart';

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

  Timer? _poll;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // Kept fresh while it's in sight, so an update is seen landing, as the
    // web console's Deploy.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_loading || !_inSight) return;
      _loading = true;
      unawaited(reload().whenComplete(() => _loading = false));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Whether anyone can see the page: not with the app in the background
  /// (a window that merely lost focus still counts), nor behind another
  /// place (its tickers off), another page or a dialog.
  bool get _inSight {
    if (!mounted) return false;
    final state = WidgetsBinding.instance.lifecycleState;
    final front =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    return front &&
        TickerMode.valuesOf(context).enabled &&
        routeInFront(context);
  }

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
    await showPsDialog<void>(context: context, builder: (_) => _NewKey(_server));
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
    // Two columns on a wide page, as the web console's: agent updates on
    // the left (the builds as tiles, then each computer), deploy keys on
    // the right.
    final updates = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionHead(
          title: l.deployUpdates,
          body: l.deployOnBuild(current, devices.length),
          // Update All at the top, beside the heading; up to date only
          // when all are on its build, offline ones too.
          action: Wrap(
            spacing: Tk.s3,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (allCurrent)
                Text(
                  l.deployUpdateNone,
                  style: TypeRoles.meta.style(colors.textSecondary),
                ),
              FilledButton.icon(
                onPressed: behind == 0 ? null : () => unawaited(_updateAll()),
                icon: const Icon(PsIcons.arrowCircleUp, size: 18),
                label: Text(l.deployUpdateAll(behind)),
              ),
            ],
          ),
        ),
        // The builds here, at a glance: a tile each.
        LayoutBuilder(
          builder: (context, box) {
            final per = box.maxWidth >= 440 ? 2 : 1;
            final w = (box.maxWidth - (per - 1) * Tk.s3) / per;
            return Wrap(
              spacing: Tk.s3,
              runSpacing: Tk.s3,
              children: <Widget>[
                for (final b in builds)
                  SizedBox(width: w, child: _buildTile(l, b)),
              ],
            );
          },
        ),
        const SizedBox(height: Tk.s4),
        SettingsGroup(
          empty: EmptyCard(
            compact: true,
            icon: PsIcons.monitor,
            title: l.computersNone,
          ),
          children: <Widget>[
            for (final d in devices)
              SettingsRow(
                icon: PsIcons.monitor,
                // The same OS badge as everywhere else.
                leading: serverOsBadge(
                  d['os'] as String?,
                  name: d['system'] as String?,
                  size: 30,
                ),
                title: '${d['name']}',
                subtitle: '${deployInfo(l, d)}, ${deployState(l, d)}',
                // Each one updated on its own, as the web's rows.
                trailing: d['state'] == 'behind'
                    ? OutlinedButton(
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
      ],
    );
    final keyList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SectionHead(
          title: l.deployKeys,
          body: l.deployKeysBody,
          action: OutlinedButton.icon(
            onPressed: () => unawaited(_newKey()),
            icon: const Icon(PsIcons.plus, size: 18),
            label: Text(l.deployKeyNew),
          ),
        ),
        if (keys.isEmpty)
          EmptyCard(
            compact: true,
            icon: PsIcons.barcode,
            title: l.deployKeysNoneTitle,
            body: l.deployKeysNoneBody,
          ),
        for (final k in keys) ...<Widget>[
          // Its own by its token: a refresh that adds or drops another keeps
          // the platform picked here.
          KeyedSubtree(
            key: ValueKey<Object?>(k['token']),
            child: _keyCard(l, k),
          ),
          const SizedBox(height: Tk.s3),
        ],
        if (revokedCount > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showRevoked = !_showRevoked),
              child: Text(
                _showRevoked
                    ? l.deployKeysHideOff(revokedCount)
                    : l.deployKeysShowOff(revokedCount),
              ),
            ),
          ),
      ],
    );
    return <Widget>[
      FullWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // A reload that failed: said over what's still there.
            if (loadError case final error?)
              LoadErrorBanner(
                error: error,
                onRetry: () => unawaited(reload()),
              ),
            LayoutBuilder(
              builder: (context, box) => box.maxWidth >= 960
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(child: updates),
                        const SizedBox(width: Tk.s6),
                        Expanded(child: keyList),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        updates,
                        const SizedBox(height: Tk.s6),
                        keyList,
                      ],
                    ),
            ),
          ],
        ),
      ),
    ];
  }

  /// A build the server holds: its kind, then its hash, size and date, or
  /// where to put the missing one.
  Widget _buildTile(AppLocalizations l, Map<String, Object?> b) {
    final c = PsColors.of(context);
    final meta = TypeRoles.meta.style(c.textSecondary);
    final missing = b['sha256'] == null;
    // The sentence with its file name set apart, kept one string.
    const mark = '\u0001';
    final parts = l.deployNoBuildPut(mark).split(mark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${b['label'] ?? b['arch']}',
            style: TypeRoles.body.style(c.textPrimary, weight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          if (missing)
            Text.rich(
              TextSpan(
                style: meta,
                children: <InlineSpan>[
                  TextSpan(text: parts.first),
                  TextSpan(
                    text: '${b['file']}',
                    style: monoStyle(context, size: 12.5, color: c.textSecondary),
                  ),
                  if (parts.length > 1) TextSpan(text: parts.last),
                ],
              ),
            )
          else
            Text(
              '${l.deployBuildHash(_short('${b['sha256']}'))}, '
              '${l.deployBuildInfo(formatBytes((b['size'] as num?)?.toInt() ?? 0), _date((b['modified'] as num?)?.toInt()))}',
              style: meta,
            ),
        ],
      ),
    );
  }

  /// The day a build was made: "Oct 21, 2026", as the web's Deploy.
  String _date(int? unix) => unix == null
      ? context.l10n.manageNever
      : DateFormat.yMMMd(Localizations.localeOf(context).toString())
            .format(DateTime.fromMillisecondsSinceEpoch(unix * 1000));

  /// A deploy key: its name and what it does, Turn Off at the top right,
  /// then its command to copy (as the web's).
  Widget _keyCard(AppLocalizations l, Map<String, Object?> k) {
    final c = PsColors.of(context);
    final revoked = k['revoked'] == true;
    final max = (k['max_uses'] as num?)?.toInt();
    final uses = (k['uses'] as num?)?.toInt() ?? 0;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${k['name']}',
                      style: TypeRoles.body.style(
                        c.textPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    // Its group, how its computers are reached, how many
                    // it has added, and until when it works.
                    Text(
                      <String>[
                        '${k['group']}',
                        k['access'] == 'ask'
                            ? l.deviceAccessAsk
                            : l.deviceAccessNow,
                        max == null
                            ? l.deployKeyUses(uses)
                            : l.deployKeyUsesOf(uses, max),
                        if (revoked)
                          l.deployKeyOff
                        else if (k['expires'] case final num expires)
                          expires > DateTime.now().millisecondsSinceEpoch / 1000
                              ? l.deployKeyExpires(
                                  untilText(context, expires.toInt()),
                                )
                              : l.deployKeyRanOut
                        else
                          l.deployKeyNoEnd,
                      ].join(', '),
                      style: TypeRoles.meta.style(c.textSecondary),
                    ),
                  ],
                ),
              ),
              if (!revoked) ...<Widget>[
                const SizedBox(width: Tk.s4),
                // A change of state: an outlined button.
                OutlinedButton(
                  onPressed: () => unawaited(_revoke(k)),
                  child: Text(l.deployKeyRevoke),
                ),
              ],
            ],
          ),
          if (!revoked) ...<Widget>[
            const SizedBox(height: 14),
            InstallCommandPicker(url: '${k['url']}'),
          ],
        ],
      ),
    );
    return revoked ? Opacity(opacity: 0.6, child: card) : card;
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
                    decoration: InputDecoration(
                      hintText: l.deployKeyNameHint,
                    ),
                  ),
                ),
                LabeledField(
                  label: l.deployKeyGroup,
                  child: TextField(
                    controller: _group,
                    // The server's limit for a group.
                    maxLength: 40,
                    decoration: InputDecoration(),
                  ),
                ),
                const SizedBox(height: Tk.s2),
                // Each with what it means, under its legend (the web's).
                ChoiceCards<String>(
                  legend: l.addComputerWhenConnects,
                  options: <ChoiceCardOption<String>>[
                    ChoiceCardOption<String>(
                      'unattended',
                      l.deviceAccessNow,
                      l.deviceAccessNowBody,
                    ),
                    ChoiceCardOption<String>(
                      'ask',
                      l.deviceAccessAsk,
                      l.deviceAccessAskBody,
                    ),
                  ],
                  value: _access,
                  onChanged: (v) => setState(() => _access = v),
                ),
                const SizedBox(height: Tk.s4),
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

/// A section's head, as the web console's: its title and a line on what
/// it is, and its action at the end.
class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.title, required this.body, this.action});
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: Tk.s4,
        runSpacing: Tk.s3,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(title, style: TypeRoles.title.style(c.textPrimary)),
                ),
                const SizedBox(height: Tk.s1),
                Text(body, style: TypeRoles.body.style(c.textSecondary)),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
