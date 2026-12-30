import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../hosts/model/host.dart';
import '../periscope_server.dart';
import '../../../core/widgets/person_avatar.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

/// Who a folder of this person's hosts is shared with on the server's web
/// console: everyone, or chosen people. They open every host in it, now or
/// added later, with their own password. Resolves as [showShareHost] does.
Future<({bool everyone, int people})?> showShareFolder(
  BuildContext context,
  PeriscopeServer server,
  String folder,
) => showPsDialog<({bool everyone, int people})>(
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

/// Who one of this person's hosts is shared with, as the web console's
/// Share does: everyone, or chosen people, each opening it with their
/// own password. [host] must be on the server (mirrored from here); it is
/// found there by this app's id for it. Resolves to who it is now shared
/// with (everyone, or how many people), or null when nothing was saved.
Future<({bool everyone, int people})?> showShareHost(
  BuildContext context,
  PeriscopeServer server,
  Host host,
) {
  final path = '/hosts/mirror/${Uri.encodeComponent(host.id)}/shares';
  return showPsDialog<({bool everyone, int people})>(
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
      if (mounted) {
        Navigator.of(context)
            .pop((everyone: _everyone, people: _everyone ? 0 : _with.length));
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
    final people = _people;
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: DialogTitle(widget.title),
      content: DialogWidth(
        child: people == null
            ? Padding(
                padding: const EdgeInsets.all(Tk.s5),
                child: _error == null
                    ? const Center(child: PsSpinner())
                    : Text(_error!, style: TextStyle(color: error)),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(widget.body),
                    const SizedBox(height: Tk.s3),
                    SharePeopleList(
                      people: people,
                      chosen: <int, int>{for (final id in _with) id: 7},
                      everyone: _everyone,
                      onEveryone: (v) => setState(() => _everyone = v),
                      onPick: (id, on) =>
                          setState(() => on ? _with.add(id) : _with.remove(id)),
                      enabled: !_busy,
                    ),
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

/// The people in a Share sheet, the same for a computer, a host or a group
/// (and as the web console's): Everyone on This Server first where that
/// applies, a search once there are many, each person with their initial,
/// name and username, and for a computer what each may do (Control, Files,
/// Clipboard), summed up in words.
class SharePeopleList extends StatefulWidget {
  const SharePeopleList({
    required this.people,
    required this.chosen,
    required this.onPick,
    this.everyone,
    this.onEveryone,
    this.onRights,
    this.enabled = true,
    super.key,
  });

  final List<Map<String, Object?>> people;

  /// Who has it, by id, with what each may do (bits: 1 control, 2 files, 4
  /// clipboard; 7 for all).
  final Map<int, int> chosen;
  final void Function(int id, bool on) onPick;

  /// Everyone on this server: offered when not null.
  final bool? everyone;
  final ValueChanged<bool>? onEveryone;

  /// What each may do: offered when set (a computer's).
  final void Function(int id, int bits)? onRights;
  final bool enabled;

  @override
  State<SharePeopleList> createState() => _SharePeopleListState();
}

class _SharePeopleListState extends State<SharePeopleList> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _summary(AppLocalizations l, int bits) {
    if (bits == 7) return l.shareFullAccess;
    if (bits == 0) return l.shareViewOnly;
    return l.shareRightsOnly(
      <String>[
        if (bits & 1 != 0) l.rightControl,
        if (bits & 2 != 0) l.rightFiles,
        if (bits & 4 != 0) l.rightClipboard,
      ].join(', '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final q = _search.text.trim().toLowerCase();
    final shown = widget.people
        .where(
          (p) =>
              q.isEmpty ||
              '${p['name']} ${p['username']}'.toLowerCase().contains(q),
        )
        .toList();
    Widget avatar(Widget child) => CircleAvatar(
      radius: 16,
      backgroundColor: c.surfaceHigh,
      child: DefaultTextStyle.merge(
        style: t.labelLarge?.copyWith(color: c.accent),
        child: IconTheme.merge(
          data: IconThemeData(color: c.accent, size: 16),
          child: child,
        ),
      ),
    );
    final rights = widget.onRights;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.everyone case final everyone?) ...<Widget>[
          _PersonRow(
            value: everyone,
            onChanged: widget.enabled
                ? (v) => widget.onEveryone?.call(v)
                : null,
            avatar: avatar(const Icon(PsIcons.usersThree)),
            title: l.shareFolderEveryone,
          ),
          const Divider(height: 1),
        ],
        if (widget.everyone != true) ...<Widget>[
          if (widget.people.length > 6)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Tk.s2),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: l.shareSearch,
                  prefixIcon: const Icon(PsIcons.magnifyingGlass, size: 18),
                ),
              ),
            ),
          if (widget.people.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Tk.s3),
              // An admin can do something about it.
              child: Text(
                AppScope.of(context).server?.role == 'admin'
                    ? '${l.shareNobody} ${l.shareNobodyInvite}'
                    : l.shareNobody,
              ),
            ),
          for (final p in shown) ...<Widget>[
            // As the web's row: the box, their photo, who they are, and what
            // they may do at the end.
            _PersonRow(
              value: widget.chosen.containsKey((p['id'] as num).toInt()),
              onChanged: widget.enabled
                  ? (v) => widget.onPick((p['id'] as num).toInt(), v)
                  : null,
              avatar: PersonAvatar(
                name: '${p['name']}',
                id: (p['id'] as num?)?.toInt(),
                picture: (p['picture'] as num?)?.toInt(),
                radius: 16,
              ),
              title: '${p['name']}',
              subtitle: '${p['username']}',
              trailing:
                  rights != null &&
                      widget.chosen.containsKey((p['id'] as num).toInt())
                  // What they may do, in words: not a status color.
                  ? Text(
                      _summary(l, widget.chosen[(p['id'] as num).toInt()]!),
                      style: t.labelMedium?.copyWith(color: c.textSecondary),
                    )
                  : null,
            ),
            if (rights != null &&
                widget.chosen.containsKey((p['id'] as num).toInt()))
              Padding(
                // Under the name, past the box and the photo.
                padding: const EdgeInsets.only(left: 96, bottom: Tk.s2),
                child: Wrap(
                  spacing: Tk.s2,
                  children: <Widget>[
                    // Each with what it allows, as the web console's.
                    for (final (label, bit, hint) in <(String, int, String)>[
                      (l.rightControl, 1, l.shareRightControlHint),
                      (l.rightFiles, 2, l.shareRightFilesHint),
                      (l.rightClipboard, 4, l.shareRightClipboardHint),
                    ])
                      FilterChip(
                        tooltip: hint,
                        label: Text(label),
                        selected:
                            widget.chosen[(p['id'] as num).toInt()]! & bit != 0,
                        onSelected: widget.enabled
                            ? (v) {
                                final id = (p['id'] as num).toInt();
                                final bits = widget.chosen[id]!;
                                rights(id, v ? bits | bit : bits & ~bit);
                              }
                            : null,
                      ),
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }
}

/// One person to share with: the box, their photo, who they are, and
/// anything at the end, the whole row a tap (the web's row).
class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.value,
    required this.onChanged,
    required this.avatar,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget avatar;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final change = onChanged;
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(Tk.radius),
        onTap: change == null ? null : () => change(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Tk.s1),
          child: Row(
            children: <Widget>[
              Checkbox(
                value: value,
                onChanged: change == null ? null : (v) => change(v == true),
              ),
              const SizedBox(width: Tk.s1),
              avatar,
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: TypeRoles.body.style(c.textPrimary)),
                    if (subtitle case final sub?)
                      Text(sub, style: TypeRoles.meta.style(c.textSecondary)),
                  ],
                ),
              ),
              if (trailing case final end?) ...<Widget>[
                const SizedBox(width: Tk.s2),
                end,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
