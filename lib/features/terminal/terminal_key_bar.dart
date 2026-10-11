import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../core/widgets/edge_fade.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';

/// Ctrl and Alt, as the key bar holds them: off, for the next key only, or
/// until tapped again.
enum TermLatch { off, once, locked }

/// Ctrl and Alt for a terminal, which the phone keyboard lacks. Typed
/// characters pass through [apply] on their way to the shell.
class TerminalModifiers extends ChangeNotifier {
  TermLatch ctrl = TermLatch.off;
  TermLatch alt = TermLatch.off;

  void cycleCtrl() {
    ctrl = _next(ctrl);
    notifyListeners();
  }

  void cycleAlt() {
    alt = _next(alt);
    notifyListeners();
  }

  static TermLatch _next(TermLatch s) => switch (s) {
    TermLatch.off => TermLatch.once,
    TermLatch.once => TermLatch.locked,
    TermLatch.locked => TermLatch.off,
  };

  bool get _ctrl => ctrl != TermLatch.off;
  bool get _alt => alt != TermLatch.off;

  /// Lets go of a modifier held for one key.
  void used() {
    var changed = false;
    if (ctrl == TermLatch.once) {
      ctrl = TermLatch.off;
      changed = true;
    }
    if (alt == TermLatch.once) {
      alt = TermLatch.off;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// [data] as the shell should get it with the held modifiers: Ctrl turns a
  /// letter into its control character (Ctrl+C is 0x03), Alt prefixes Esc.
  /// Only single typed characters are changed; a pasted block or a key's
  /// escape sequence passes as is.
  String apply(String data) {
    if ((!_ctrl && !_alt) || data.runes.length != 1) return data;
    var out = data;
    final code = data.toLowerCase().codeUnitAt(0);
    if (_ctrl) {
      if (code >= 0x61 && code <= 0x7a) {
        out = String.fromCharCode(code - 0x60);
      } else if (code >= 0x5b && code <= 0x5f) {
        out = String.fromCharCode(code - 0x40);
      } else if (code == 0x20) {
        out = '\x00';
      }
    }
    if (_alt) out = '\x1b$out';
    used();
    return out;
  }
}

/// The keys a phone keyboard does not have, for a terminal: Esc, Tab, Ctrl
/// and Alt (sticky), arrows, and the symbols shells lean on.
class TerminalKeyBar extends StatelessWidget {
  const TerminalKeyBar({
    required this.terminal,
    required this.modifiers,
    required this.onSnippets,
    super.key,
  });

  final Terminal terminal;
  final TerminalModifiers modifiers;
  final VoidCallback onSnippets;

  void _key(TerminalKey key) {
    HapticFeedback.selectionClick();
    terminal.keyInput(
      key,
      ctrl: modifiers.ctrl != TermLatch.off,
      alt: modifiers.alt != TermLatch.off,
    );
    modifiers.used();
  }

  void _text(String s) {
    HapticFeedback.selectionClick();
    terminal.textInput(s);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          // Caps a thumb can hit: 44 tall.
          height: 60,
          child: EdgeFade(
            child: ListenableBuilder(
              listenable: modifiers,
              builder: (context, _) => ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s2,
                  vertical: Tk.s2,
                ),
                children: <Widget>[
                  _Cap(
                    icon: PsIcons.notepad,
                    tooltip: l.snippetsTitle,
                    onTap: onSnippets,
                  ),
                  const _Gap(),
                  _Cap(
                    label: l.keyCapEsc,
                    onTap: () => _key(TerminalKey.escape),
                  ),
                  _Cap(label: l.keyCapTab, onTap: () => _key(TerminalKey.tab)),
                  _Cap(
                    label: l.keyCapCtrl,
                    latch: modifiers.ctrl,
                    onTap: modifiers.cycleCtrl,
                  ),
                  _Cap(
                    label: l.keyCapAlt,
                    latch: modifiers.alt,
                    onTap: modifiers.cycleAlt,
                  ),
                  const _Gap(),
                  _Cap(
                    icon: PsIcons.arrowFatLeft,
                    tooltip: l.keyLeft,
                    onTap: () => _key(TerminalKey.arrowLeft),
                  ),
                  _Cap(
                    icon: PsIcons.arrowFatUp,
                    tooltip: l.keyUp,
                    onTap: () => _key(TerminalKey.arrowUp),
                  ),
                  _Cap(
                    icon: PsIcons.arrowFatDown,
                    tooltip: l.keyDown,
                    onTap: () => _key(TerminalKey.arrowDown),
                  ),
                  _Cap(
                    icon: PsIcons.arrowFatRight,
                    tooltip: l.keyRight,
                    onTap: () => _key(TerminalKey.arrowRight),
                  ),
                  const _Gap(),
                  for (final s in const <String>['|', '/', '~', '-', r'$', '*'])
                    _Cap(label: s, onTap: () => _text(s)),
                  const _Gap(),
                  _Cap(
                    label: l.keyCapHome,
                    onTap: () => _key(TerminalKey.home),
                  ),
                  _Cap(label: l.keyCapEnd, onTap: () => _key(TerminalKey.end)),
                  _Cap(
                    label: l.keyCapPageUp,
                    onTap: () => _key(TerminalKey.pageUp),
                  ),
                  _Cap(
                    label: l.keyCapPageDown,
                    onTap: () => _key(TerminalKey.pageDown),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: Tk.s2),
    child: VerticalDivider(
      width: 1,
      thickness: 1,
      color: PsColors.of(context).border,
    ),
  );
}

class _Cap extends StatelessWidget {
  const _Cap({
    required this.onTap,
    this.label,
    this.icon,
    this.tooltip,
    this.latch,
  });

  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final String? tooltip;

  /// Set for Ctrl and Alt.
  final TermLatch? latch;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final locked = latch == TermLatch.locked;
    final once = latch == TermLatch.once;
    final fg = locked ? c.onAccent : (once ? c.accent : c.textPrimary);
    final cap = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: locked ? c.accentFill : c.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          side: BorderSide(
            color: latch == null || latch == TermLatch.off
                ? c.border
                : c.accent,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: Tk.minTap - 4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s3),
              child: Center(
                child: icon != null
                    ? Icon(icon, size: 20, color: fg)
                    : Text(
                        label!,
                        style: monoStyle(
                          context,
                          size: 13,
                          weight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    final semantic = Semantics(
      button: true,
      toggled: latch == null ? null : latch != TermLatch.off,
      label: label ?? tooltip,
      child: cap,
    );
    return tooltip == null
        ? semantic
        : Tooltip(message: tooltip, child: semantic);
  }
}
