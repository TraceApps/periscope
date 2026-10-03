import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'computer_screen.dart';
import 'manage_common.dart';

/// A computer in the list, as the server describes it.
class Computer {
  Computer(this.json);
  final Map<String, Object?> json;

  int get id => (json['id'] as num).toInt();
  String get name => json['name'] as String? ?? '';
  String get owner => json['owner'] as String? ?? '';
  String get group => json['group'] as String? ?? '';
  List<String> get tags =>
      (json['tags'] as List? ?? const <Object?>[]).cast<String>();
  bool get online => json['online'] == true;
  bool get mine => json['mine'] == true;
  bool get manage => json['manage'] == true;
  bool get temporary => json['temporary'] == true;
  String? get viewer => json['viewer'] as String?;
  String? get agent => json['agent'] as String?;
  String get os => (json['about'] as Map?)?['id'] as String? ?? '';
  int get lastSeen => (json['last_seen'] as num?)?.toInt() ?? 0;

  /// What the search box matches.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return <String>[
      name,
      group,
      owner,
      ...tags,
    ].any((v) => v.toLowerCase().contains(q));
  }
}

/// Every computer the account can reach, with what an owner or admin can do
/// to them: open one for its page, or select several to act on together.
class ComputersScreen extends StatefulWidget {
  const ComputersScreen({super.key});

  @override
  State<ComputersScreen> createState() => _ComputersScreenState();
}

class _ComputersScreenState extends State<ComputersScreen>
    with ServerLoader<ComputersScreen, List<Computer>> {
  final TextEditingController _search = TextEditingController();
  final Set<int> _picked = <int>{};
  Timer? _every;

  PeriscopeServer get _server => AppScope.of(context).server!;
  bool get _selecting => _picked.isNotEmpty;

  @override
  Future<List<Computer>> fetch() async {
    final body = await _server.api('GET', '/devices') as Map;
    return <Computer>[
      for (final d in body['devices'] as List)
        Computer((d as Map).cast<String, Object?>()),
    ];
  }

  @override
  void initState() {
    super.initState();
    // Who's online changes; the list follows while it's in front.
    _every = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(reload()),
    );
  }

  @override
  void dispose() {
    _every?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _open(Computer c) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ComputerScreen(c.id)));
    if (mounted) unawaited(reload());
  }

  void _toggle(Computer c) => setState(() {
    if (!_picked.remove(c.id)) _picked.add(c.id);
  });

  Future<void> _add() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _AddComputer(_server),
    );
    if (mounted) unawaited(reload());
  }

  /// One action for every picked computer; each is answered on its own.
  Future<void> _bulk(
    String action, {
    String? group,
    String? tag,
    bool uninstall = false,
  }) async {
    final l = context.l10n;
    final ids = _picked.toList();
    Map? result;
    final ok = await attempt(context, () async {
      result = await _server.api(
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
    if (!ok || result == null || !mounted) return;
    final failed = (result!['failed'] as num?)?.toInt() ?? 0;
    setState(_picked.clear);
    unawaited(reload());
    if (failed == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.bulkAllDone((result!['ok'] as num).toInt()))),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.bulkResultTitle(
            (result!['ok'] as num).toInt(),
            (result!['ok'] as num).toInt() + failed,
            failed,
          )),
        content: SizedBox(
          width: 400,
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
  }

  Future<void> _move() async {
    final l = context.l10n;
    final group = await askText(
      context,
      title: l.bulkMoveTitle,
      label: l.deviceGroup,
      maxLength: 40,
    );
    if (group != null) await _bulk('move', group: group);
  }

  Future<void> _tag(bool add) async {
    final l = context.l10n;
    final tag = await askText(
      context,
      title: add ? l.bulkTagTitle : l.bulkUntagTitle,
      label: l.deviceTagLabel,
      maxLength: 24,
    );
    if (tag != null) await _bulk(add ? 'tag_add' : 'tag_remove', tag: tag);
  }

  Future<void> _remove() async {
    final l = context.l10n;
    final uninstall = ValueNotifier<bool>(false);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.bulkRemoveTitle(_picked.length)),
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
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.bulkRemove),
          ),
        ],
      ),
    );
    if (go == true) await _bulk('remove', uninstall: uninstall.value);
    uninstall.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final all = data;
    final admin = _server.role == 'admin';
    final shown = all?.where((c) => c.matches(_search.text)).toList();
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_picked.clear);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _selecting
              ? IconButton(
                  tooltip: l.computersClearSelection,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(_picked.clear),
                )
              : null,
          title: Text(
            _selecting
                ? l.computersSelected(_picked.length)
                : l.manageComputers,
          ),
          actions: <Widget>[
            if (_selecting) ...<Widget>[
              IconButton(
                tooltip: l.bulkWake,
                icon: const Icon(Icons.bolt_rounded),
                onPressed: () => unawaited(_bulk('wake')),
              ),
              IconButton(
                tooltip: l.bulkMove,
                icon: const Icon(Icons.drive_file_move_outlined),
                onPressed: () => unawaited(_move()),
              ),
              PopupMenuButton<String>(
                tooltip: l.commonMore,
                onSelected: (v) => switch (v) {
                  'tag' => unawaited(_tag(true)),
                  'untag' => unawaited(_tag(false)),
                  'update' => unawaited(_bulk('update')),
                  _ => unawaited(_remove()),
                },
                itemBuilder: (_) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'tag', child: Text(l.bulkTag)),
                  PopupMenuItem<String>(
                    value: 'untag',
                    child: Text(l.bulkUntag),
                  ),
                  if (admin)
                    PopupMenuItem<String>(
                      value: 'update',
                      child: Text(l.bulkUpdate),
                    ),
                  PopupMenuItem<String>(
                    value: 'remove',
                    child: Text(l.bulkRemove),
                  ),
                ],
              ),
            ] else
              IconButton(
                tooltip: l.computersAdd,
                icon: const Icon(Icons.add_rounded),
                onPressed: () => unawaited(_add()),
              ),
          ],
        ),
        body: all == null
            ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
            : AdaptivePage(
                intro: Padding(
                  padding: const EdgeInsets.only(bottom: Tk.s4),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: l.computersSearch,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                children: <Widget>[
                  if (all.isEmpty)
                    SettingsGroup(
                      children: <Widget>[
                        SettingsRow(
                          icon: Icons.desktop_windows_outlined,
                          title: l.computersNone,
                          subtitle: l.computersNoneBody,
                        ),
                      ],
                    )
                  else if (shown!.isEmpty)
                    SettingsGroup(
                      children: <Widget>[
                        SettingsRow(
                          icon: Icons.search_off_rounded,
                          title: l.computersNoMatch,
                        ),
                      ],
                    )
                  else
                    SettingsGroup(
                      children: <Widget>[
                        for (final c in shown) _row(context, l, c),
                      ],
                    ),
                ],
              ),
      ),
    );
  }

  Widget _row(BuildContext context, AppLocalizations l, Computer c) {
    final colors = PsColors.of(context);
    final picked = _picked.contains(c.id);
    final status = c.online
        ? (c.viewer != null ? l.computerInUse(c.viewer!) : l.computerOnline)
        : l.computerOffline;
    final bits = <String>[
      status,
      if (c.group.isNotEmpty) c.group,
      if (c.temporary) l.computerHelpSession,
      if (!c.mine && c.owner.isNotEmpty) l.computerSharedBy(c.owner),
      ...c.tags.map((t) => '#$t'),
    ];
    return SettingsRow(
      icon: picked
          ? Icons.check_circle_rounded
          : c.online
          ? Icons.desktop_windows_rounded
          : Icons.desktop_windows_outlined,
      iconColor: picked
          ? colors.accent
          : c.online
          ? colors.reachable
          : null,
      title: c.name,
      subtitle: bits.join(' · '),
      trailing: c.agent == 'behind'
          ? Icon(Icons.upgrade_rounded, size: 20, color: colors.sleeping)
          : null,
      onTap: () => _selecting ? _toggle(c) : unawaited(_open(c)),
      onLongPress: c.manage ? () => _toggle(c) : null,
    );
  }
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
      if (body['joined'] is String && mounted) {
        _poll?.cancel();
        setState(() => _joined = body['joined'] as String);
      }
    } on ServerException {
      // Asked again in a moment.
    }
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
      content: SizedBox(
        width: 440,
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
                _command(
                  context,
                  l.addComputerLinux,
                  link['command'] as String,
                ),
                _command(
                  context,
                  l.addComputerWindows,
                  'irm $url/install.ps1 | iex',
                ),
                _command(
                  context,
                  l.addComputerWindowsService,
                  'irm $url/install-service.ps1 | iex',
                ),
                _command(context, l.addComputerLink, url!),
                Text(
                  l.addComputerExpires,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Tk.s3),
                Row(
                  children: <Widget>[
                    if (_joined == null)
                      const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(Icons.check_circle_rounded, size: 18),
                    const SizedBox(width: Tk.s2),
                    Expanded(
                      child: Text(
                        _joined == null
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
