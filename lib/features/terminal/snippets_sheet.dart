import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'snippets.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// The snippets: tap one to send it to [onSend]'s terminal, or manage them
/// when opened from Settings (no [onSend]).
Future<void> showSnippets(
  BuildContext context, {
  ValueChanged<Snippet>? onSend,
}) => showModalBottomSheet<void>(
  context: context,
  sheetAnimationStyle: psSheetStyle(context),
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (_) => _Snippets(onSend: onSend),
);

class _Snippets extends StatefulWidget {
  const _Snippets({this.onSend});

  final ValueChanged<Snippet>? onSend;

  @override
  State<_Snippets> createState() => _SnippetsState();
}

class _SnippetsState extends State<_Snippets> {
  ValueChanged<Snippet>? get onSend => widget.onSend;

  /// The one just deleted and where it was: said in the sheet for a while
  /// with Undo (a snackbar would sit behind the sheet), since a snippet of
  /// several lines is real work to lose to a slip. The web console's
  /// dialog does the same.
  (Snippet, int)? _deleted;
  Timer? _forget;

  @override
  void dispose() {
    _forget?.cancel();
    super.dispose();
  }

  void _delete(SnippetStore store, Snippet s) {
    final at = store.snippets.indexWhere((x) => x.id == s.id);
    if (at < 0) return;
    unawaited(store.remove(s.id));
    _forget?.cancel();
    _forget = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _deleted = null);
    });
    setState(() => _deleted = (s, at));
  }

  void _undo(SnippetStore store) {
    final deleted = _deleted;
    if (deleted == null) return;
    _forget?.cancel();
    unawaited(store.putBack(deleted.$1, deleted.$2));
    setState(() => _deleted = null);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).snippets;
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    if (store == null) return const SizedBox.shrink();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.6,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final snippets = store.snippets;
          return Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(PsIcons.notepad, color: c.accent),
                    const SizedBox(width: Tk.s2),
                    Expanded(child: Text(l.snippetsTitle, style: t.titleLarge)),
                    TextButton.icon(
                      onPressed: () => _edit(context, store, null),
                      icon: const Icon(PsIcons.plus, size: 18),
                      label: Text(l.snippetsNew),
                    ),
                  ],
                ),
                const SizedBox(height: Tk.s1),
                Text(
                  onSend == null ? l.snippetsManageBody : l.snippetsSendBody,
                  style: t.bodyMedium,
                ),
                if (_deleted case (final gone, _))
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s2),
                    child: Semantics(
                      liveRegion: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surfaceHigh,
                          borderRadius: BorderRadius.circular(Tk.radius),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(left: Tk.s3),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  l.snippetsDeleted(gone.name),
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyMedium,
                                ),
                              ),
                              TextButton(
                                onPressed: () => _undo(store),
                                child: Text(l.commonUndo),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: Tk.s3),
                Expanded(
                  child: snippets.isEmpty
                      ? Center(
                          child: Text(
                            l.snippetsEmpty,
                            textAlign: TextAlign.center,
                            style: t.bodyMedium?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: snippets.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: c.border),
                          itemBuilder: (context, i) {
                            final s = snippets[i];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                s.run
                                    ? PsIcons.arrowElbowDownLeft
                                    : PsIcons.textAlignLeft,
                                color: c.accent,
                              ),
                              title: Text(s.name),
                              subtitle: Text(
                                s.command,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(
                                  context,
                                  size: 12,
                                  color: c.textSecondary,
                                ),
                              ),
                              onTap: onSend == null
                                  ? () => _edit(context, store, s)
                                  : () {
                                      Navigator.of(context).pop();
                                      onSend!(s);
                                    },
                              trailing: PopupMenuButton<String>(
                                popUpAnimationStyle: AnimationStyle.noAnimation,
                                tooltip: l.commonMore,
                                onSelected: (v) {
                                  if (v == 'edit') _edit(context, store, s);
                                  if (v == 'delete') _delete(store, s);
                                },
                                itemBuilder: (_) => <PopupMenuEntry<String>>[
                                  PopupMenuItem<String>(
                                    value: 'edit',
                                    child: Text(l.commonEdit),
                                  ),
                                  PopupMenuItem<String>(
                                    value: 'delete',
                                    child: Text(
                                      l.commonDelete,
                                      style: TextStyle(
                                        color: PsColors.of(context).danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    SnippetStore store,
    Snippet? existing,
  ) async {
    final result = await showPsDialog<(String, String, bool)>(
      context: context,
      builder: (_) => _SnippetEditor(existing: existing),
    );
    if (result == null) return;
    final (name, command, run) = result;
    if (existing == null) {
      await store.add(name, command, run: run);
    } else {
      await store.update(
        existing.copyWith(name: name, command: command, run: run),
      );
    }
  }
}

class _SnippetEditor extends StatefulWidget {
  const _SnippetEditor({this.existing});

  final Snippet? existing;

  @override
  State<_SnippetEditor> createState() => _SnippetEditorState();
}

class _SnippetEditorState extends State<_SnippetEditor> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _command = TextEditingController(
    text: widget.existing?.command ?? '',
  );
  late bool _run = widget.existing?.run ?? true;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _command.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _command.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ready =
        _name.text.trim().isNotEmpty && _command.text.trim().isNotEmpty;
    return AlertDialog(
      title: DialogTitle(widget.existing == null ? l.snippetsNew : l.snippetsEdit),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              LabeledField(label: l.snippetsName, child: TextField(
                controller: _name,
                autofocus: widget.existing == null,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(),
              )),
              const SizedBox(height: Tk.s3),
              LabeledField(label: l.snippetsCommand, child: TextField(
                controller: _command,
                autocorrect: false,
                enableSuggestions: false,
                minLines: 2,
                maxLines: 6,
                style: monoStyle(context, size: 14),
                decoration: InputDecoration(
                  hintText: l.snippetsCommandHint,
                ),
              )),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.snippetsRun),
                subtitle: Text(l.snippetsRunBody),
                value: _run,
                onChanged: (v) => setState(() => _run = v),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: ready
              ? () =>
                    Navigator.of(context)
                        .pop((_name.text.trim(), _command.text, _run))
              : null,
          child: Text(l.editorSave),
        ),
      ],
    );
  }
}
