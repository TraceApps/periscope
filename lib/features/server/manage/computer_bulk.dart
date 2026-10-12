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

/// Add Computer: an install link to run on it, and a wait for it to join.
Future<void> showAddComputer(BuildContext context, PeriscopeServer server) =>
    showDialog<void>(context: context, builder: (_) => _AddComputer(server));

/// [typed] as a tag is kept, a computer's and a saved host's alike, as the
/// server keeps a computer's (devices.rs clean_tags): lowercase, without a
/// leading #, anything but letters, digits, dashes and dots made a dash, at
/// most 24, no dash at either end. Empty if nothing's left.
String cleanTag(String typed) {
  var t = typed.trim();
  while (t.startsWith('#')) {
    t = t.substring(1);
  }
  final kept = t
      .toLowerCase()
      .runes
      .map((r) {
        final c = String.fromCharCode(r);
        final letterOrDigit = RegExp(
          r'^[\p{L}\p{N}]$',
          unicode: true,
        ).hasMatch(c);
        return letterOrDigit || c == '-' || c == '.' ? c : '-';
      })
      .take(24)
      .join();
  return kept.replaceAll(RegExp(r'^-+|-+$'), '');
}

/// One action for several computers ([ids]); each is answered on its own,
/// and anything that didn't work is listed with why. Resolves to whether it
/// was sent.
Future<bool> runBulk(
  BuildContext context,
  PeriscopeServer server,
  List<int> ids,
  String action, {
  String? group,
  String? tag,
  bool uninstall = false,
  String? done,
}) async {
  final l = context.l10n;
  Map? result;
  final ok = await attempt(context, () async {
    result = await server.api(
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
  final failed = (result!['failed'] as num?)?.toInt() ?? 0;
  if (failed == 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(done ?? l.bulkAllDone((result!['ok'] as num).toInt())),
      ),
    );
    return true;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        l.bulkResultTitle(
          (result!['ok'] as num).toInt(),
          (result!['ok'] as num).toInt() + failed,
          failed,
        ),
      ),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final r in result!['results'] as List)
                Padding(
                  padding: const EdgeInsets.only(bottom: Tk.s2),
                  child: Text(
                    '${(r as Map)['name']}: ${r['message']}',
                    style: r['ok'] == true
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

/// Move [ids] to a group, asked for.
Future<bool> bulkMove(
  BuildContext context,
  PeriscopeServer server,
  List<int> ids,
) async {
  final l = context.l10n;
  final group = await askText(
    context,
    title: l.bulkMoveTitle,
    label: l.deviceGroup,
    maxLength: 40,
  );
  if (group == null || !context.mounted) return false;
  return runBulk(context, server, ids, 'move', group: group);
}

/// Tag (or untag) [ids], with a tag asked for.
Future<bool> bulkTag(
  BuildContext context,
  PeriscopeServer server,
  List<int> ids, {
  required bool add,
}) async {
  final l = context.l10n;
  final tag = await askText(
    context,
    title: add ? l.bulkTagTitle : l.bulkUntagTitle,
    label: l.deviceTagLabel,
    maxLength: 24,
  );
  if (tag == null || !context.mounted) return false;
  return runBulk(
    context,
    server,
    ids,
    add ? 'tag_add' : 'tag_remove',
    tag: tag,
  );
}

/// Remove [ids], after asking (and whether to uninstall their agents).
Future<bool> bulkRemove(
  BuildContext context,
  PeriscopeServer server,
  List<int> ids,
) async {
  final l = context.l10n;
  final uninstall = ValueNotifier<bool>(false);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.bulkRemoveTitle(ids.length)),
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
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.computerEndHelpAsk(name)),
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
      title: Text(l.computersAdd),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.addComputerBody),
              const SizedBox(height: Tk.s4),
              if (link == null) ...<Widget>[
                TextField(
                  controller: _group,
                  maxLength: 40,
                  decoration: InputDecoration(labelText: l.addComputerGroup),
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
                        child: CircularProgressIndicator(strokeWidth: 2),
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
