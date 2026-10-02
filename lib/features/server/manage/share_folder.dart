import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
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
  builder: (_) => _ShareFolder(server, folder),
);

class _ShareFolder extends StatefulWidget {
  const _ShareFolder(this.server, this.folder);
  final PeriscopeServer server;
  final String folder;

  @override
  State<_ShareFolder> createState() => _ShareFolderState();
}

class _ShareFolderState extends State<_ShareFolder> {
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
      final mine = await widget.server.api('GET', '/hosts') as Map;
      final me = widget.server.username;
      Map<String, Object?>? current;
      for (final f in (mine['folders'] as List? ?? const [])) {
        if (f is Map && f['name'] == widget.folder) {
          current = f.cast<String, Object?>();
        }
      }
      if (!mounted) return;
      setState(() {
        _people = <Map<String, Object?>>[
          for (final p in directory['people'] as List)
            if ((p as Map)['username'] != me) p.cast<String, Object?>(),
        ];
        _everyone = current?['shared'] == true;
        _with.addAll(
          ((current?['shared_with'] as List?) ?? const <Object?>[])
              .whereType<num>()
              .map((n) => n.toInt()),
        );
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
      await widget.server.api(
        'PUT',
        '/hosts-folders/share',
        body: <String, Object>{
          'name': widget.folder,
          'everyone': _everyone,
          'users': _everyone ? <int>[] : _with.toList(),
        },
      );
      if (mounted) Navigator.of(context).pop();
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
      title: Text(l.shareFolderTitle(widget.folder)),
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
                    Text(l.shareFolderBody),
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
