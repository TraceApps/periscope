import 'package:flutter/material.dart';

import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../chat/chat_view.dart';

/// The conversation with whoever is at an agent's computer: the messages,
/// newest last, and a box to write in. Beside the picture on a wide window
/// (340 wide, the picture giving up the room), a sheet lifted above the
/// keyboard on a phone ([sheet]: with its handle); the browser viewer's
/// #chatPanel is the same.
class ChatPanel extends StatelessWidget {
  const ChatPanel({
    required this.title,
    required this.empty,
    required this.computer,
    required this.controller,
    required this.onSend,
    required this.onClose,
    this.draft,
    this.sheet = false,
    super.key,
  });

  /// The panel's width beside the picture.
  static const double width = 340;

  final String title;

  /// What's said before there's a message.
  final String empty;

  /// Who's written to when nobody there has said a name yet.
  final String computer;
  final ChatController controller;
  final bool Function(String text) onSend;
  final VoidCallback onClose;
  final TextEditingController? draft;
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Material(
      color: c.surface,
      child: Column(
        children: <Widget>[
          if (sheet)
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: Tk.s2, bottom: 2),
              decoration: BoxDecoration(
                color: c.borderStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              Tk.s4,
              sheet ? 0 : Tk.s2,
              Tk.s1,
              sheet ? Tk.s1 : Tk.s2,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l.sessionChatClose,
                  icon: const Icon(PsIcons.x, size: 20),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Divider(height: 1, color: c.border),
          Expanded(
            child: ChatThread(
              controller: controller,
              empty: empty,
              waiting: l.chatWaitingSomeone,
            ),
          ),
          Divider(height: 1, color: c.border),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s3, 10, Tk.s3, Tk.s3),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final theirs = controller.messages.where((m) => !m.mine);
                  return ChatComposer(
                    controller: controller,
                    hint: l.chatMessageTo(
                      theirs.isEmpty ? computer : theirs.last.from,
                    ),
                    text: draft,
                    autofocus: true,
                    onSend: onSend,
                    onEscape: onClose,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
