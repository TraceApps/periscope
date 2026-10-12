import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';

/// One chat message in an agent session: from here ([mine]) or from whoever
/// is at the computer. [pending] until the computer says it got it.
class ChatEntry {
  ChatEntry({
    required this.id,
    required this.mine,
    required this.from,
    required this.text,
    required this.at,
    this.pending = false,
  });

  final String id;
  final bool mine;
  final String from;
  final String text;
  final DateTime at;
  bool pending;
}

/// The conversation with whoever is at an agent's computer: the messages,
/// newest last, and a box to write in. Enter sends from a hardware
/// keyboard, Shift+Enter is a new line; a phone's keyboard has the Send
/// button. Shown beside the picture on a wide screen, as a sheet on a
/// phone (see RemoteSessionScreen).
class ChatPanel extends StatefulWidget {
  const ChatPanel({
    required this.title,
    required this.empty,
    required this.entries,
    required this.onSend,
    required this.onClose,
    super.key,
  });

  final String title;

  /// What's said before there's a message.
  final String empty;
  final ValueListenable<List<ChatEntry>> entries;
  final ValueChanged<String> onSend;
  final VoidCallback onClose;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _seen = widget.entries.value.length;
    widget.entries.addListener(_toEnd);
    widget.entries.addListener(_announce);
    _focus.onKeyEvent = (node, event) {
      // Enter sends; Shift+Enter is the new line.
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.enter &&
          !HardwareKeyboard.instance.isShiftPressed) {
        _send();
        return KeyEventResult.handled;
      }
      // Escape closes, as a panel's own close would.
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        widget.onClose();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _toEnd();
      _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.entries.removeListener(_toEnd);
    widget.entries.removeListener(_announce);
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// How many messages a screen reader has heard of.
  int _seen = 0;

  /// A message from the computer is read out as it arrives, as the
  /// viewer's chat list (aria-live) is; this side's own aren't.
  void _announce() {
    final all = widget.entries.value;
    for (final e in all.skip(_seen.clamp(0, all.length))) {
      if (!e.mine && mounted) {
        unawaited(
          SemanticsService.sendAnnouncement(
            View.of(context),
            '${e.from}: ${e.text}',
            Directionality.of(context),
          ),
        );
      }
    }
    _seen = all.length;
  }

  /// The newest message in sight, once it's laid out.
  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Material(
      color: c.surface,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s1, Tk.s2),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: l.sessionChatClose,
                  icon: const Icon(PsIcons.x),
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.border),
          Expanded(
            child: ValueListenableBuilder<List<ChatEntry>>(
              valueListenable: widget.entries,
              builder: (context, entries, _) => entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(Tk.s5),
                        child: Text(
                          widget.empty,
                          textAlign: TextAlign.center,
                          style: t.bodyMedium?.copyWith(color: c.textSecondary),
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: _scroll,
                      padding: const EdgeInsets.all(Tk.s3),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: Tk.s2),
                      itemBuilder: (context, i) => _Bubble(entry: entries[i]),
                    ),
            ),
          ),
          Divider(height: 1, color: c.border),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s2, Tk.s1, Tk.s2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 2000,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      textCapitalization: TextCapitalization.sentences,
                      keyboardType: TextInputType.multiline,
                      decoration: InputDecoration(
                        hintText: l.sessionChatHint,
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: l.sessionChatSend,
                    icon: Icon(PsIcons.paperPlaneRight, color: c.accent),
                    onPressed: _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.entry});

  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final time = TimeOfDay.fromDateTime(entry.at).format(context);
    return Align(
      alignment: entry.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Opacity(
          opacity: entry.pending ? 0.6 : 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: entry.mine ? c.accentMuted : c.surfaceHigh,
              borderRadius: BorderRadius.circular(Tk.radius),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s3,
                vertical: Tk.s2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${entry.mine ? l.sessionChatYou : entry.from} · '
                    '${entry.pending ? l.sessionChatSending : time}',
                    style: t.labelSmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  SelectableText(entry.text, style: t.bodyMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
