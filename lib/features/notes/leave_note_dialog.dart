// Leave a Note's dialog, from a session's More and a computer's page, as
// the web console's NoteDialog and the browser viewer's: what it is, the
// note (its count, and why not when it's too long), Cancel then Leave Note.
// An agent from before notes is said ([gapKey]); the server keeps the note
// until it's updated.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../core/widgets/page_parts.dart';
import '../../l10n/l10n.dart';
import 'note_logic.dart';

/// Asks for a note for whoever uses [host] and leaves it with [leave]
/// (null once it's left, or why it couldn't be, said in the dialog with
/// the note kept). True once it's left.
Future<bool> showLeaveNote(
  BuildContext context, {
  required String host,
  required Future<String?> Function(String text) leave,
  String? gapKey,
}) async =>
    await showPsDialog<bool>(
      context: context,
      // Not closed by a tap beside it: the note would go (the web's and the
      // viewer's don't either).
      barrierDismissible: false,
      builder: (_) =>
          LeaveNoteDialog(host: host, leave: leave, gapKey: gapKey),
    ) ??
    false;

class LeaveNoteDialog extends StatefulWidget {
  const LeaveNoteDialog({
    required this.host,
    required this.leave,
    this.gapKey,
    super.key,
  });

  final String host;
  final Future<String?> Function(String text) leave;
  final String? gapKey;

  @override
  State<LeaveNoteDialog> createState() => _LeaveNoteDialogState();
}

class _LeaveNoteDialogState extends State<LeaveNoteDialog> {
  final TextEditingController _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy || noteCheck(_text.text) != 'ok') return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final why = await widget.leave(_text.text.trim());
    if (!mounted) return;
    if (why == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = why;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final state = noteCheck(_text.text);
    final long = state == 'long';
    final error = long ? l.noteTooLong(noteMost) : _error;
    return AlertDialog(
      title: DialogTitle(l.noteLeave),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l.noteDialogBody(widget.host),
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
            if (widget.gapKey case final key?) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s3,
                  vertical: Tk.s2,
                ),
                decoration: BoxDecoration(
                  color: c.accentMuted,
                  borderRadius: BorderRadius.circular(Tk.radiusSm),
                ),
                child: Text(
                  noteGapText(l, key, widget.host),
                  style: t.bodySmall?.copyWith(color: c.textPrimary),
                ),
              ),
            ],
            const SizedBox(height: Tk.s4),
            CallbackShortcuts(
              // Ctrl+Enter leaves it; Enter is a new line (the web's too).
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    () => unawaited(_go()),
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    () => unawaited(_go()),
              },
              child: TextField(
                controller: _text,
                autofocus: true,
                minLines: 5,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: l.noteHint,
                  // A note too long is said under it, with the count.
                  enabledBorder: long
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Tk.radius),
                          borderSide: BorderSide(color: c.danger),
                        )
                      : null,
                  focusedBorder: long
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Tk.radius),
                          borderSide: BorderSide(color: c.danger, width: 1.5),
                        )
                      : null,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: error == null
                      ? const SizedBox.shrink()
                      : Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: t.bodySmall?.copyWith(color: c.danger),
                          ),
                        ),
                ),
                const SizedBox(width: Tk.s3),
                Text(
                  l.noteCounter(noteLength(_text.text), noteMost),
                  style: t.bodySmall?.copyWith(
                    color: long ? c.danger : c.textFaint,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: state == 'ok' && !_busy ? () => unawaited(_go()) : null,
          child: Text(l.noteSend),
        ),
      ],
    );
  }
}
