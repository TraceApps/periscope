import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import '../../sessions/session_manager.dart';
import 'deploy_screen.dart';
import 'first_computer.dart' show WaitingBox;
import 'install_command.dart';
import 'manage_common.dart';
import '../../../core/widgets/choice_cards.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/dialog_motion.dart';

/// Whether Periscope Agent can be installed on this device: a Linux or
/// Windows computer, not a phone or tablet.
bool get _canBeThis =>
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.windows;

/// Which computer is being added, as the web console's Add Computer asks.
enum _Where { here, other, many }

/// Add Computer: which one, its group and how it's reached, then an install
/// link to run on it and a wait for it to join, as the web console's
/// (AddDevice.svelte). [another]: starts on Another Computer. [onMany] opens
/// Deploy where the app has it as a place; without, its page is opened here.
Future<void> showAddComputer(
  BuildContext context,
  PeriscopeServer server, {
  bool another = false,
  VoidCallback? onMany,
}) async {
  final next = await showPsDialog<Object>(
    context: context,
    builder: (_) => _AddComputer(server, another: another),
  );
  if (!context.mounted) return;
  if (next == _Where.many) {
    if (onMany != null) return onMany();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const DeployScreen()));
  } else if (next case final int id) {
    // Its desktop, as Connect on its page opens it.
    final sessions = AppScope.of(context).sessions;
    await server.refresh();
    final host = server.hosts
        .where((h) => h.id == '${PeriscopeServer.hostPrefix}$id')
        .firstOrNull;
    if (host != null) sessions.open(host, SessionKind.desktop);
  }
}

/// One action for several computers ([ids]); each is answered on its own,
/// and anything that didn't work is listed with why. Resolves to whether it
/// was sent.
///
/// [also]: what the same action already did to saved hosts on this device,
/// listed and counted with the computers' (with no [ids], [server] isn't
/// asked at all). [summary]: the notice when nothing failed, from how many
/// of them changed (a tag some already had); otherwise [done]. [wentFor]:
/// told the ids of the computers it went for (a bulk Wake watches them).
Future<bool> runBulk(
  BuildContext context,
  PeriscopeServer? server,
  List<int> ids,
  String action, {
  String? group,
  String? tag,
  bool uninstall = false,
  String? done,
  List<BulkResult> also = const <BulkResult>[],
  String Function(int changed, int total)? summary,
  void Function(List<int> ids)? wentFor,
}) async {
  final l = context.l10n;
  final results = <BulkResult>[...also];
  if (ids.isNotEmpty) {
    Map? result;
    final ok = await attempt(context, () async {
      result = await server!.api(
        'POST',
        '/devices/bulk',
        body: <String, Object>{
          'ids': ids,
          'action': action,
          'group': ?group,
          'tag': ?tag,
          if (action == 'remove') 'uninstall': uninstall,
        },
      ) as Map;
    });
    if (!ok || result == null || !context.mounted) return false;
    // The computers it went for, by id (a bulk Wake watches them).
    wentFor?.call(<int>[
      for (final r in (result!['results'] as List).cast<Map>())
        if (r['ok'] == true && r['id'] is int) r['id'] as int,
    ]);
    results.addAll(<BulkResult>[
      for (final r in (result!['results'] as List).cast<Map>())
        BulkResult(
          '${r['name']}',
          '${r['message']}',
          ok: r['ok'] == true,
          // A server from before it said: whatever went, changed.
          changed: r['ok'] == true && r['changed'] != false,
        ),
    ]);
  }
  final went = results.where((r) => r.ok).length;
  final failed = results.length - went;
  if (failed == 0) {
    final changed = results.where((r) => r.changed).length;
    ScaffoldMessenger.of(context)
        .toast(summary?.call(changed, went) ?? done ?? l.bulkAllDone(went));
    return true;
  }
  await showPsDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.bulkResultTitle(went, went + failed, failed)),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final r in results)
                Padding(
                  padding: const EdgeInsets.only(bottom: Tk.s2),
                  child: Text(
                    '${r.name}: ${r.message}',
                    style: r.ok
                        ? null
                        : TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(l.manageDone),
        ),
      ],
    ),
  );
  return true;
}

/// Remove [ids], after asking (and whether to uninstall their agents).
Future<bool> bulkRemove(
  BuildContext context,
  PeriscopeServer server,
  List<int> ids,
) async {
  final l = context.l10n;
  // Their agents uninstalled too, as the web console starts it.
  final uninstall = ValueNotifier<bool>(true);
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.bulkRemoveTitle(ids.length)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l.bulkRemoveBody),
          ValueListenableBuilder<bool>(
            valueListenable: uninstall,
            builder: (_, on, _) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: on,
              onChanged: (v) => uninstall.value = v ?? false,
              title: Text(l.bulkUninstall),
              subtitle: Text(l.bulkUninstallHint),
            ),
          ),
          const SizedBox(height: Tk.s3),
          // Which, as the web console lists them.
          PickedNames(<String>[
            for (final id in ids)
              for (final d in server.devices)
                if (d.id == id) d.name,
          ]),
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
          child: Text(l.bulkRemove),
        ),
      ],
    ),
  );
  final also = uninstall.value;
  uninstall.dispose();
  if (go != true || !context.mounted) return false;
  return runBulk(context, server, ids, 'remove', uninstall: also);
}

/// Ends the help session with computer [id] ([name]), after asking: it
/// goes from the server and Periscope closes there. Nothing to uninstall,
/// so not asked (the web console's RemoveDialog says the same).
Future<bool> endHelpSession(
  BuildContext context,
  PeriscopeServer server,
  int id,
  String name,
) async {
  final l = context.l10n;
  return confirmAndRun(
    context,
    title: l.computerEndHelpAsk(name),
    content: Text(l.computerEndHelpAskBody),
    action: l.sessionsEnd,
    run: () => server.api('DELETE', '/devices/$id'),
  );
}

/// Makes an install link and waits for the computer to join with it. Closes
/// with the computer's id for Connect, or [_Where.many] for Deploy.
class _AddComputer extends StatefulWidget {
  const _AddComputer(this.server, {required this.another});
  final PeriscopeServer server;
  final bool another;

  @override
  State<_AddComputer> createState() => _AddComputerState();
}

class _AddComputerState extends State<_AddComputer> {
  final TextEditingController _group = TextEditingController(text: 'Home');
  late _Where _where = _canBeThis && !widget.another
      ? _Where.here
      : _Where.other;
  String _access = 'unattended';
  Map<String, Object?>? _link;
  String? _joined;
  int? _joinedId;
  String? _error;
  bool _busy = false;
  bool _expired = false;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    _group.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = await widget.server.api(
        'POST',
        '/join-links',
        body: <String, Object>{'group': _group.text.trim(), 'access': _access},
      ) as Map;
      if (!mounted) return;
      setState(() {
        _link = body.cast<String, Object?>();
        _busy = false;
      });
      _poll = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_check()),
      );
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _check() async {
    final token = _link?['token'];
    try {
      final body = await widget.server.api('GET', '/join-links/$token') as Map;
      // A reply about a link since replaced (Make a New Link) says nothing
      // about this one.
      if (!mounted || _link?['token'] != token) return;
      if (body['joined'] is String) {
        _poll?.cancel();
        setState(() {
          _joined = body['joined'] as String;
          _joinedId = (body['device'] as num?)?.toInt();
        });
      } else if (body['usable'] == false) {
        // The link ran out before anyone joined: stop waiting and say so.
        _poll?.cancel();
        setState(() => _expired = true);
      }
    } on ServerException {
      // Asked again in a moment.
    }
  }

  void _makeAnother() {
    _poll?.cancel();
    setState(() {
      _link = null;
      _expired = false;
      _error = null;
    });
  }

  /// The choices: which computer, its group, and how it's reached.
  List<Widget> _form(AppLocalizations l, PsColors c) => <Widget>[
    PillChoice<_Where>(
      fill: true,
      label: l.addComputerWhich,
      options: <PillOption<_Where>>[
        if (_canBeThis) PillOption<_Where>(_Where.here, l.addComputerThis),
        PillOption<_Where>(_Where.other, l.firstAnother),
        if (widget.server.role == 'admin')
          PillOption<_Where>(_Where.many, l.firstMany)
        else
          PillOption<_Where>(
            _Where.many,
            l.firstMany,
            note: l.addComputerAdminsOnly,
            enabled: false,
          ),
      ],
      value: _where,
      onChanged: (v) => setState(() => _where = v),
    ),
    const SizedBox(height: Tk.s4),
    if (_where == _Where.many)
      Text(
        l.addComputerManyBody,
        style: TypeRoles.body.style(c.textSecondary),
      )
    else ...<Widget>[
      LabeledField(
        label: l.addComputerGroup,
        child: TextField(
          controller: _group,
          maxLength: 40,
          decoration: InputDecoration(
            helperText: l.addComputerGroupHint,
            helperMaxLines: 2,
          ),
          onSubmitted: (_) => unawaited(_make()),
        ),
      ),
      const SizedBox(height: Tk.s4),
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
    ],
  ];

  /// A link to copy, under what it's for.
  Widget _copyLink(String title, String url) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.bodySmall),
          ),
          TextButton(
            onPressed: () => unawaited(copyText(context, url)),
            child: Text(context.l10n.manageCopy),
          ),
        ],
      ),
      SelectableText(url, style: monoStyle(context, size: 12)),
    ],
  );

  /// The link made: the command first on this computer, the link first for
  /// another; until when it works, and the wait for it to join.
  List<Widget> _made(
    AppLocalizations l,
    PsColors c,
    Map<String, Object?> link,
  ) {
    final url = link['url']! as String;
    return <Widget>[
      Text(
        _where == _Where.here ? l.addComputerRunHere : l.addComputerSendLink,
        style: TypeRoles.body.style(c.textSecondary),
      ),
      const SizedBox(height: Tk.s4),
      if (_where == _Where.here) ...<Widget>[
        InstallCommandPicker(url: url),
        const SizedBox(height: Tk.s4),
        _copyLink(l.addComputerOrOpenLink, url),
      ] else ...<Widget>[
        _copyLink(l.addComputerLink, url),
        const SizedBox(height: Tk.s4),
        InstallCommandPicker(url: url, label: l.addComputerOrRunThere),
      ],
      const SizedBox(height: Tk.s4),
      Text(
        l.addComputerWorksOnce(
          untilText(context, (link['expires']! as num).toInt()),
        ),
        style: TypeRoles.meta.style(c.textFaint),
      ),
      const SizedBox(height: Tk.s4),
      if (_expired)
        Semantics(
          liveRegion: true,
          child: Row(
            children: <Widget>[
              Icon(PsIcons.clockCountdown, size: 18, color: c.danger),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.addComputerExpired,
                  style: TypeRoles.body.style(c.danger),
                ),
              ),
            ],
          ),
        )
      else
        WaitingBox(text: l.addComputerWaiting),
    ];
  }

  /// It's in: who joined, and that its agent looks after itself now.
  List<Widget> _done(AppLocalizations l, PsColors c, String name) => <Widget>[
    Center(
      child: Container(
        padding: const EdgeInsets.all(Tk.s3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.accentMuted,
        ),
        child: Icon(PsIcons.checkCircle, size: 28, color: c.accent),
      ),
    ),
    const SizedBox(height: 10),
    Semantics(
      liveRegion: true,
      child: Text(
        l.addComputerJoined(name),
        textAlign: TextAlign.center,
        style: TypeRoles.body.style(c.textPrimary),
      ),
    ),
    const SizedBox(height: 10),
    Text(
      l.firstJoinedBody,
      textAlign: TextAlign.center,
      style: TypeRoles.body.style(c.textSecondary),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final link = _link;
    final joined = _joined;
    void close([Object? next]) => Navigator.of(context).pop(next);
    return AlertDialog(
      title: DialogTitle(joined == null ? l.computersAdd : l.addComputerAdded),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (joined != null)
                ..._done(l, c, joined)
              else if (link != null)
                ..._made(l, c, link)
              else
                ..._form(l, c),
              if (_error case final error?) ...<Widget>[
                const SizedBox(height: Tk.s3),
                DialogError(error),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        if (joined != null) ...<Widget>[
          TextButton(onPressed: close, child: Text(l.manageDone)),
          if (_joinedId case final id?)
            FilledButton(
              onPressed: () => close(id),
              child: Text(l.commonConnect),
            ),
        ] else if (link != null) ...<Widget>[
          OutlinedButton(onPressed: close, child: Text(l.commonClose)),
          if (_expired)
            FilledButton(
              onPressed: _makeAnother,
              child: Text(l.addComputerMakeNew),
            ),
        ] else ...<Widget>[
          TextButton(onPressed: close, child: Text(l.commonCancel)),
          if (_where == _Where.many)
            FilledButton(
              onPressed: () => close(_Where.many),
              child: Text(l.addComputerOpenDeploy),
            )
          else
            FilledButton.icon(
              onPressed: _busy ? null : () => unawaited(_make()),
              icon: const Icon(PsIcons.monitorArrowUp, size: 18),
              label: Text(l.addComputerMake),
            ),
        ],
      ],
    );
  }
}

/// How a bulk action went for one computer or host.
@immutable
class BulkResult {
  const BulkResult(
    this.name,
    this.message, {
    required this.ok,
    required this.changed,
  });
  final String name;
  final String message;
  final bool ok;

  /// It went, and something is different for it (not a tag it had already).
  final bool changed;
}
