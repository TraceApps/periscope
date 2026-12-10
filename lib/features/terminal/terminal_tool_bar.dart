import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart' hide TerminalTheme;

import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'terminal_themes.dart';

/// The smallest and largest terminal text, as pinching and the web
/// terminal's A− and A+ allow.
const double terminalFontMin = 8;
const double terminalFontMax = 28;

/// The keys the terminal keeps for itself; every other key goes to the shell.
/// Copy, paste and Select All are Ctrl+Shift+C, Ctrl+Shift+V and
/// Ctrl+Shift+A, as in desktop terminals (Ctrl+Insert copies and
/// Shift+Insert pastes too), so Ctrl+A (start of line, the tmux and screen
/// prefix), Ctrl+C and Ctrl+V (quoted insert, vim's block select) reach the
/// host. On Apple keyboards they are on Command, which the shell never
/// uses. The web terminal keeps the same keys (term-keys.js).
Map<ShortcutActivator, Intent> terminalShortcuts([TargetPlatform? platform]) {
  const paste = PasteTextIntent(SelectionChangedCause.keyboard);
  switch (platform ?? defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.keyC, meta: true):
            CopySelectionTextIntent.copy,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): paste,
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
            const SelectAllTextIntent(SelectionChangedCause.keyboard),
      };
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
    case TargetPlatform.linux:
    case TargetPlatform.windows:
      return <ShortcutActivator, Intent>{
        const SingleActivator(
          LogicalKeyboardKey.keyC,
          control: true,
          shift: true,
        ): CopySelectionTextIntent.copy,
        const SingleActivator(
          LogicalKeyboardKey.keyV,
          control: true,
          shift: true,
        ): paste,
        const SingleActivator(LogicalKeyboardKey.insert, shift: true): paste,
        const SingleActivator(LogicalKeyboardKey.insert, control: true):
            CopySelectionTextIntent.copy,
        const SingleActivator(
          LogicalKeyboardKey.keyA,
          control: true,
          shift: true,
        ): const SelectAllTextIntent(SelectionChangedCause.keyboard),
      };
  }
}

/// Clears the screen and what scrolled off it, keeping the line the cursor
/// is on (the prompt) as the new first line, as the web terminal's Clear
/// Screen (xterm.js's clear) does. Only here: the shell isn't told.
void clearTerminal(Terminal terminal) {
  final buffer = terminal.buffer;
  final keep = buffer.currentLine;
  final x = buffer.cursorX;
  final copy = BufferLine(keep.length)..copyFrom(keep, 0, 0, keep.length);
  buffer.clear();
  final first = buffer.lines[0];
  first.copyFrom(copy, 0, 0, copy.length.clamp(0, first.length));
  buffer.setCursor(x, 0);
  terminal.notifyListeners();
}

/// The terminal's own tools, in the web terminal's order (its left group):
/// text size (A− and A+), Color Scheme, Copy Selection, Paste and Clear
/// Screen. Pinching and Settings still change the size and colors too.
class TerminalToolBar extends StatelessWidget {
  const TerminalToolBar({
    required this.fontSize,
    required this.onFontSize,
    required this.theme,
    required this.onTheme,
    required this.onCopy,
    required this.onPaste,
    required this.onClear,
    super.key,
  });

  final double fontSize;
  final ValueChanged<double> onFontSize;
  final TerminalTheme theme;
  final ValueChanged<TerminalTheme> onTheme;
  final VoidCallback onCopy;
  final VoidCallback onPaste;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final textStyle = TextStyle(
      fontFamily: uiFont,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: c.textSecondary,
    );
    Widget text(String label, String tooltip, VoidCallback? onPressed) =>
        Tooltip(
          message: tooltip,
          child: TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              minimumSize: const Size(40, 36),
              padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
              foregroundColor: c.textSecondary,
              textStyle: textStyle,
            ),
            child: Text(label, semanticsLabel: tooltip),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
      child: Row(
        children: <Widget>[
          text(
            l.terminalSmallerTextShort,
            l.terminalSmallerText,
            fontSize > terminalFontMin ? () => onFontSize(fontSize - 1) : null,
          ),
          text(
            l.terminalLargerTextShort,
            l.terminalLargerText,
            fontSize < terminalFontMax ? () => onFontSize(fontSize + 1) : null,
          ),
          // A picker showing the scheme in use, as the web's select does.
          PopupMenuButton<TerminalTheme>(
            popUpAnimationStyle: AnimationStyle.noAnimation,
            tooltip: l.terminalColorScheme,
            initialValue: theme,
            onSelected: onTheme,
            itemBuilder: (_) => <PopupMenuEntry<TerminalTheme>>[
              for (final t in TerminalTheme.values)
                CheckedPopupMenuItem<TerminalTheme>(
                  value: t,
                  checked: t == theme,
                  child: Text(terminalThemeName(t)),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s2,
                vertical: Tk.s2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(terminalThemeName(theme), style: textStyle),
                  Icon(
                    PsIcons.caretUpDown,
                    size: 20,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: l.terminalCopySelection,
            iconSize: 18,
            icon: const Icon(PsIcons.copy),
            onPressed: onCopy,
          ),
          text(l.terminalPaste, l.terminalPaste, onPaste),
          text(l.commonClear, l.terminalClearScreen, onClear),
        ],
      ),
    );
  }
}
