import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../hosts/model/host.dart';
import '../periscope_server.dart';

/// Who a folder of this person's hosts is shared with on the server's web
/// console: everyone, or chosen people. They open every host in it, now or
/// added later, with their own password.
Future<void> showShareFolder(
  BuildContext context,
  PeriscopeServer server,
  String folder,
) => showDialog<void>(
  context: context,
  builder: (ctx) => _ShareDialog(
    server: server,
    title: ctx.l10n.shareFolderTitle(folder),
    body: ctx.l10n.shareFolderBody,
    current: () async {
      final mine = await server.api('GET', '/hosts') as Map;
      for (final f in (mine['folders'] as List? ?? const [])) {
        if (f is Map && f['name'] == folder) {
          return (f['shared'] == true, _ids(f['shared_with']));
        }
      }
      return (false, const <int>{});
    },
    save: (everyone, users) => server.api(
      'PUT',
      '/hosts-folders/share',
      body: <String, Object>{
        'name': folder,
        'everyone': everyone,
        'users': users,
      },
    ),
  ),
);

/// Who one of this person's hosts is shared with, as Edit > Share With does
/// in the web console: everyone, or chosen people, each opening it with their
/// own password. [host] must be on the server (mirrored from here); it is
/// found there by this app's id for it. Resolves to whether it is now shared
/// with anyone, or null when nothing was saved.
Future<bool?> showShareHost(
  BuildContext context,
  PeriscopeServer server,
  Host host,
) {
  final path = '/hosts/mirror/${Uri.encodeComponent(host.id)}/shares';
  return showDialog<bool>(
    context: context,
    builder: (ctx) => _ShareDialog(
      server: server,
      title: ctx.l10n.shareFolderTitle(host.label),
      body: ctx.l10n.shareHostBody,
      current: () async {
        final now = await server.api('GET', path) as Map;
        return (now['everyone'] == true, _ids(now['users']));
      },
      save: (everyone, users) => server.api(
        'PUT',
        path,
        body: <String, Object>{'everyone': everyone, 'users': users},
      ),
    ),
  );
}

Set<int> _ids(Object? list) => <int>{
  for (final n in (list as List? ?? const <Object?>[]))
    if (n is num) n.toInt(),
};

class _ShareDialog extends StatefulWidget {
  const _ShareDialog({
    required this.server,
    required this.title,
    required this.body,
    required this.current,
    required this.save,
  });
  final PeriscopeServer server;
  final String title;
  final String body;

  /// Whether it's shared with everyone now, and with whom.
  final Future<(bool, Set<int>)> Function() current;
  final Future<Object?> Function(bool everyone, List<int> users) save;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  List<Map<String, Object?>>? _people;
  final Set<int> _with = <int>{};
  bool _everyone = false;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final directory =
          await widget.server.api('GET', '/people/directory') as Map;
      final (everyone, people) = await widget.current();
      final me = widget.server.username;
      if (!mounted) return;
      setState(() {
        _people = <Map<String, Object?>>[
          for (final p in directory['people'] as List)
            if ((p as Map)['username'] != me) p.cast<String, Object?>(),
        ];
        _everyone = everyone;
        _with.addAll(people);
      });
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(_everyone, _everyone ? <int>[] : _with.toList());
      if (mounted) Navigator.of(context).pop(_everyone || _with.isNotEmpty);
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
    final people = _people;
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: people == null
            ? Padding(
                padding: const EdgeInsets.all(Tk.s5),
                child: _error == null
                    ? const Center(child: CircularProgressIndicator())
                    : Text(_error!, style: TextStyle(color: error)),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(widget.body),
                    const SizedBox(height: Tk.s3),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _everyone,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _everyone = v == true),
                      title: Text(l.shareFolderEveryone),
                    ),
                    if (!_everyone) ...<Widget>[
                      if (people.isEmpty) Text(l.shareNobody),
                      for (final p in people)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _with.contains((p['id'] as num).toInt()),
                          onChanged: _busy
                              ? null
                              : (v) => setState(() {
                                  final id = (p['id'] as num).toInt();
                                  v == true ? _with.add(id) : _with.remove(id);
                                }),
                          title: Text('${p['name']}'),
                          subtitle: Text('${p['username']}'),
                        ),
                    ],
                    if (_error != null)
                      Text(_error!, style: TextStyle(color: error)),
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: people == null || _busy ? null : () => unawaited(_save()),
          child: Text(l.manageSave),
        ),
      ],
    );
  }
}
