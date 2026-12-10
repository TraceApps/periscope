import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'install_command.dart';
import 'manage_common.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

/// Add Computer: an install link to run on it, and a wait for it to join.
Future<void> showAddComputer(BuildContext context, PeriscopeServer server) =>
    showPsDialog<void>(context: context, builder: (_) => _AddComputer(server));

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
  final go = await showPsDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(l.computerEndHelpAsk(name)),
      content: Text(l.computerEndHelpAskBody),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          style: dangerButtonStyle(ctx),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l.sessionsEnd),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  return attempt(context, () => server.api('DELETE', '/devices/$id'));
}

/// Makes an install link and waits for the computer to join with it.
class _AddComputer extends StatefulWidget {
  const _AddComputer(this.server);
  final PeriscopeServer server;

  @override
  State<_AddComputer> createState() => _AddComputerState();
}

class _AddComputerState extends State<_AddComputer> {
  final TextEditingController _group = TextEditingController(text: 'Home');
  String _access = 'unattended';
  Map<String, Object?>? _link;
  String? _joined;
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
        const Duration(seconds: 3),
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
        setState(() => _joined = body['joined'] as String);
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
      _joined = null;
      _expired = false;
      _error = null;
    });
  }

  Widget _command(BuildContext context, String title, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.bodySmall),
          ),
          TextButton(
            onPressed: () => unawaited(copyText(context, text)),
            child: Text(context.l10n.manageCopy),
          ),
        ],
      ),
      SelectableText(text, style: monoStyle(context, size: 12)),
      const SizedBox(height: Tk.s3),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final link = _link;
    final url = link?['url'] as String?;
    return AlertDialog(
      title: DialogTitle(l.computersAdd),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.addComputerBody),
              const SizedBox(height: Tk.s4),
              if (link == null) ...<Widget>[
                LabeledField(
                  label: l.addComputerGroup,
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
              ] else ...<Widget>[
                InstallCommandPicker(url: url!),
                const SizedBox(height: Tk.s3),
                _command(context, l.addComputerLink, url),
                Text(
                  l.addComputerExpires,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Tk.s3),
                Row(
                  children: <Widget>[
                    if (_joined == null && !_expired)
                      const SizedBox.square(
                        dimension: 16,
                        child: PsSpinner(strokeWidth: 2),
                      )
                    else
                      Icon(
                        _expired
                            ? PsIcons.clockCountdown
                            : PsIcons.checkCircleFill,
                        size: 18,
                        color: _expired
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    const SizedBox(width: Tk.s2),
                    Expanded(
                      child: Text(
                        _expired
                            ? l.addComputerExpired
                            : _joined == null
                            ? l.addComputerWaiting
                            : l.addComputerJoined(_joined!),
                      ),
                    ),
                  ],
                ),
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
        if (link == null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
        if (_expired)
          FilledButton(
            onPressed: _makeAnother,
            child: Text(l.addComputerMakeNew),
          )
        else
          FilledButton(
            onPressed: _busy
                ? null
                : link == null
                ? () => unawaited(_make())
                : () => Navigator.of(context).pop(),
            child: Text(link == null ? l.addComputerMake : l.manageDone),
          ),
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
