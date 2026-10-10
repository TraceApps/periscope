import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'terminal_search.dart';

/// The find bar over a terminal: what to look for, how many matches, and
/// the way to the older and newer ones.
///
/// Enter goes to the next older match (the way back through the history
/// people are usually searching), Shift+Enter to the next newer one, and
/// Esc closes it.
class TerminalSearchBar extends StatelessWidget {
  const TerminalSearchBar({
    required this.search,
    required this.field,
    required this.focusNode,
    required this.onClose,
    super.key,
  });

  final TerminalSearch search;
  final TextEditingController field;
  final FocusNode focusNode;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return Material(
      color: c.surfaceRaised,
      elevation: 6,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(Tk.radius),
      child: Padding(
        padding: const EdgeInsets.only(left: Tk.s3, right: Tk.s1),
        child: ListenableBuilder(
          listenable: search,
          builder: (context, _) {
            final total = search.matches.length;
            final current = search.current;
            final count = field.text.isEmpty
                ? ''
                : total == 0
                ? l.terminalFindNone
                : l.terminalFindCount(current! + 1, total);
            return Row(
              children: <Widget>[
                Icon(PsIcons.magnifyingGlass, size: 19, color: c.textFaint),
                const SizedBox(width: Tk.s2),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.enter):
                          search.older,
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        shift: true,
                      ): search.newer,
                      const SingleActivator(LogicalKeyboardKey.escape): onClose,
                    },
                    child: TextField(
                      controller: field,
                      focusNode: focusNode,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.search,
                      style: monoStyle(context, size: 14),
                      decoration: InputDecoration(
                        hintText: l.terminalFindHint,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onChanged: search.search,
                      // A phone keyboard's search key: the next older match,
                      // keeping the keyboard up for the one after.
                      onSubmitted: (_) {
                        search.older();
                        focusNode.requestFocus();
                      },
                    ),
                  ),
                ),
                if (count.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
                    child: Text(
                      count,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: total == 0 ? c.danger : c.textSecondary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: l.terminalFindMatchCase,
                  isSelected: search.matchCase,
                  icon: const Icon(PsIcons.textAa),
                  onPressed: () =>
                      search.search(field.text, matchCase: !search.matchCase),
                ),
                IconButton(
                  tooltip: l.terminalFindOlder,
                  icon: const Icon(PsIcons.arrowUp, size: 20),
                  onPressed: total == 0 ? null : search.older,
                ),
                IconButton(
                  tooltip: l.terminalFindNewer,
                  icon: const Icon(PsIcons.arrowDown, size: 20),
                  onPressed: total == 0 ? null : search.newer,
                ),
                IconButton(
                  tooltip: l.terminalFindClose,
                  icon: const Icon(PsIcons.x, size: 20),
                  onPressed: onClose,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
