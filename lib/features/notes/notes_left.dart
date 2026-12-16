// Notes Left, on a computer's page, as the web console's NotesLeft: the
// last few notes left for whoever uses it (each person sees their own; its
// owner and admins everyone's), each with how it's doing (Waiting for it,
// Delivered, Read, and when) and Delete while it's unread, asked first.
// Nothing shows until there's a note. Kept current while it's in sight.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/ps_icons.g.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/route_front.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../core/widgets/toast.dart';
import '../../l10n/l10n.dart';
import '../server/manage/manage_common.dart';
import '../server/periscope_server.dart';
import 'note_logic.dart';

/// Leaves [text] for whoever uses computer [id] through [server]: null
/// once it's kept, or the server's sentence for why not.
Future<String?> leaveNoteOn(
  PeriscopeServer server,
  int id,
  String text,
  String failed,
) async {
  try {
    await server.api(
      'POST',
      '/devices/$id/notes',
      body: <String, Object>{'text': text},
    );
    return null;
  } on ServerException catch (e) {
    return e.message.isEmpty ? failed : e.message;
  }
}

/// The list, loaded from [server] for computer [id] (named [host]); loaded
/// again when [bump] changes (a note just left). [onAgent]: the agent's
/// word on notes ('ok', 'update', 'cant'), for Leave a Note's dialog.
class NotesLeft extends StatefulWidget {
  const NotesLeft({
    required this.server,
    required this.id,
    required this.host,
    this.bump = 0,
    this.onAgent,
    super.key,
  });

  final PeriscopeServer server;
  final int id;
  final String host;
  final int bump;
  final ValueChanged<String>? onAgent;

  @override
  State<NotesLeft> createState() => _NotesLeftState();
}

class _NotesLeftState extends State<NotesLeft> {
  List<Map<String, Object?>> _notes = const <Map<String, Object?>>[];
  bool _failed = false;
  Timer? _every;
  int _ticks = 0;

  /// A reading skipped while out of sight: read at once when back.
  bool _missed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Every 10 s while in sight, as the web's (which waits in a hidden tab
    // and reads again when shown): not while the app is in the background
    // nor under another page, and at once when back.
    _every = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _ticks++;
      final state = WidgetsBinding.instance.lifecycleState;
      final shown =
          (state == null || state == AppLifecycleState.resumed) &&
          routeInFront(context);
      if (!shown) {
        if (_ticks % 10 == 0) _missed = true;
      } else if (_missed || _ticks % 10 == 0) {
        _missed = false;
        unawaited(_load());
      }
    });
  }

  @override
  void didUpdateWidget(NotesLeft old) {
    super.didUpdateWidget(old);
    if (old.bump != widget.bump || old.id != widget.id) unawaited(_load());
  }

  @override
  void dispose() {
    _every?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r =
          (await widget.server.api('GET', '/devices/${widget.id}/notes')
                  as Map)
              .cast<String, Object?>();
      if (!mounted) return;
      widget.onAgent?.call('${r['agent'] ?? 'ok'}');
      setState(() {
        _notes = (r['notes'] as List? ?? const <Object?>[])
            .map((n) => (n as Map).cast<String, Object?>())
            .toList();
        _failed = false;
      });
    } on ServerException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _delete(Map<String, Object?> note) async {
    final l = context.l10n;
    final go = await confirmAction(
      context,
      title: l.noteDeleteTitle,
      body: l.noteDeleteBody(widget.host),
      action: l.commonDelete,
      quote: '${note['text'] ?? ''}',
    );
    if (!go || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await widget.server.api(
        'DELETE',
        '/devices/${widget.id}/notes/${note['id']}',
      );
      messenger?.toast(l.noteDeleted);
    } on ServerException catch (e) {
      messenger?.toast(
        e.message.isEmpty ? l.noteDeleteFailed : e.message,
        error: true,
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => NotesLeftList(
    notes: _notes,
    host: widget.host,
    failed: _failed,
    onRetry: () => unawaited(_load()),
    onDelete: (n) => unawaited(_delete(n)),
  );
}

/// The list as shown: [notes] from the server, or that they [failed] to
/// load (Try Again: [onRetry]). Nothing at all while there are none.
class NotesLeftList extends StatelessWidget {
  const NotesLeftList({
    required this.notes,
    required this.host,
    required this.onDelete,
    this.failed = false,
    this.onRetry,
    super.key,
  });

  final List<Map<String, Object?>> notes;
  final String host;
  final bool failed;
  final VoidCallback? onRetry;
  final ValueChanged<Map<String, Object?>> onDelete;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    if (notes.isEmpty && !failed) return const SizedBox.shrink();
    return SettingsGroup(
      title: l.notesLeftTitle,
      children: <Widget>[
        if (failed)
          SettingsRow(
            icon: PsIcons.cloudSlash,
            title: l.notesLeftFailed,
            trailing: TextButton(
              onPressed: onRetry,
              child: Text(l.manageTryAgain),
            ),
          ),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.accentMuted,
                    borderRadius: BorderRadius.circular(Tk.radiusSm),
                  ),
                  child: Icon(PsIcons.notePencil, size: 18, color: c.accent),
                ),
                const SizedBox(width: Tk.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${n['text'] ?? ''}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(color: c.textPrimary),
                      ),
                      const SizedBox(height: Tk.s1),
                      Wrap(
                        spacing: Tk.s3,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            n['mine'] == true
                                ? l.noteFromYou(
                                    agoText(context, _int(n['created'])),
                                  )
                                : l.noteFrom(
                                    '${n['from'] ?? ''}',
                                    agoText(context, _int(n['created'])),
                                  ),
                            style: t.bodySmall?.copyWith(color: c.textFaint),
                          ),
                          _State(note: n, host: host),
                        ],
                      ),
                    ],
                  ),
                ),
                if (n['can_delete'] == true) ...<Widget>[
                  const SizedBox(width: Tk.s2),
                  TextButton(
                    onPressed: () => onDelete(n),
                    child: Text(l.commonDelete),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

int? _int(Object? v) => (v as num?)?.toInt();

/// How a note's doing: a dot (hollow while it waits, filled once it's at
/// the computer: brass delivered, green read) and the words.
class _State extends StatelessWidget {
  const _State({required this.note, required this.host});

  final Map<String, Object?> note;
  final String host;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final (color, filled, text) = switch (noteState(note)) {
      'read' => (
        c.reachable,
        true,
        l.noteRead(agoText(context, _int(note['read_at']))),
      ),
      'delivered' => (
        c.accent,
        true,
        l.noteDelivered(agoText(context, _int(note['delivered_at']))),
      ),
      _ => (c.textSecondary, false, l.noteWaiting(host)),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? color : null,
            border: filled ? null : Border.all(color: color, width: 1.5),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: t.bodySmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
