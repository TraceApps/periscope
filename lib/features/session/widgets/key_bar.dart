import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/edge_fade.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../input/modifier_latch.dart';
import '../input/session_input.dart';
import '../../../l10n/l10n.dart';

/// The keys a phone keyboard does not have, in one scrollable row.
///
/// Modifiers are sticky (see [ModifierLatch]); everything else is a single
/// tap. Grouped by what people reach for together, most used first, so the
/// common case needs no scrolling.
class KeyBar extends StatelessWidget {
  const KeyBar({
    required this.latch,
    required this.onKey,
    required this.onChord,
    required this.onToggleKeyboard,
    required this.keyboardVisible,
    required this.metaLabel,
    super.key,
  });

  final ModifierLatch latch;
  final ValueChanged<RemoteKey> onKey;

  /// A fixed combination such as Ctrl+Alt+Del, sent as one gesture regardless
  /// of what is latched.
  final void Function(List<RemoteKey> modifiers, RemoteKey key) onChord;

  final VoidCallback onToggleKeyboard;
  final bool keyboardVisible;

  /// "Win", "Cmd" or "Super", as the computer calls its system key.
  final String metaLabel;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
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
              listenable: latch,
              builder: (context, _) => ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s2,
                  vertical: Tk.s2,
                ),
                children: <Widget>[
                  _Cap(
                    tooltip: keyboardVisible
                        ? context.l10n.keyBarHideKeyboard
                        : context.l10n.keyBarShowKeyboard,
                    icon: keyboardVisible
                        ? PsIcons.keyboardFill
                        : PsIcons.keyboard,
                    onTap: onToggleKeyboard,
                  ),
                  const _Gap(),
                  _Cap(
                    label: context.l10n.keyCapEsc,
                    onTap: () => onKey(RemoteKey.escape),
                  ),
                  _Cap(
                    label: context.l10n.keyCapTab,
                    onTap: () => onKey(RemoteKey.tab),
                  ),
                  const _Gap(),
                  for (final (key, label) in <(RemoteKey, String)>[
                    (RemoteKey.control, context.l10n.keyCapCtrl),
                    (RemoteKey.alt, context.l10n.keyCapAlt),
                    (RemoteKey.shift, context.l10n.keyCapShift),
                    (RemoteKey.meta, metaLabel),
                  ])
                    _Cap(
                      label: label,
                      latch: latch.stateOf(key),
                      isModifier: true,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        latch.cycle(key);
                      },
                    ),
                  const _Gap(),
                  _Cap(
                    tooltip: context.l10n.keyLeft,
                    icon: PsIcons.arrowFatLeft,
                    onTap: () => onKey(RemoteKey.arrowLeft),
                  ),
                  _Cap(
                    tooltip: context.l10n.keyUp,
                    icon: PsIcons.arrowFatUp,
                    onTap: () => onKey(RemoteKey.arrowUp),
                  ),
                  _Cap(
                    tooltip: context.l10n.keyDown,
                    icon: PsIcons.arrowFatDown,
                    onTap: () => onKey(RemoteKey.arrowDown),
                  ),
                  _Cap(
                    tooltip: context.l10n.keyRight,
                    icon: PsIcons.arrowFatRight,
                    onTap: () => onKey(RemoteKey.arrowRight),
                  ),
                  const _Gap(),
                  _Cap(
                    label: context.l10n.keyCapHome,
                    onTap: () => onKey(RemoteKey.home),
                  ),
                  _Cap(
                    label: context.l10n.keyCapEnd,
                    onTap: () => onKey(RemoteKey.end),
                  ),
                  _Cap(
                    label: context.l10n.keyCapPageUp,
                    onTap: () => onKey(RemoteKey.pageUp),
                  ),
                  _Cap(
                    label: context.l10n.keyCapPageDown,
                    onTap: () => onKey(RemoteKey.pageDown),
                  ),
                  _Cap(
                    label: context.l10n.keyCapInsert,
                    onTap: () => onKey(RemoteKey.insert),
                  ),
                  _Cap(
                    label: context.l10n.keyCapDelete,
                    onTap: () => onKey(RemoteKey.delete),
                  ),
                  const _Gap(),
                  for (var i = 0; i < RemoteKey.functionKeys.length; i++)
                    _Cap(
                      label: context.l10n.keyCapFunction(i + 1),
                      onTap: () => onKey(RemoteKey.functionKeys[i]),
                    ),
                  const _Gap(),
                  _Cap(
                    label: context.l10n.keyCapPrintScreen,
                    onTap: () => onKey(RemoteKey.printScreen),
                  ),
                  _Cap(
                    label: context.l10n.keyCapCtrlAltDel,
                    onTap: () => onChord(const <RemoteKey>[
                      RemoteKey.control,
                      RemoteKey.alt,
                    ], RemoteKey.delete),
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
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: Tk.s2),
      child: VerticalDivider(width: 1, thickness: 1, color: c.border),
    );
  }
}

class _Cap extends StatelessWidget {
  const _Cap({
    required this.onTap,
    this.label,
    this.icon,
    this.tooltip,
    this.latch = LatchState.off,
    this.isModifier = false,
  });

  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final String? tooltip;
  final LatchState latch;
  final bool isModifier;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final locked = latch == LatchState.locked;
    final once = latch == LatchState.once;
    final fg = locked ? c.onAccent : (once ? c.accent : c.textPrimary);
    final bg = locked ? c.accentFill : c.surfaceRaised;
    final border = latch == LatchState.off ? c.border : c.accent;

    final cap = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          side: BorderSide(color: border),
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
                        // The interface's face: monospace is for text that's
                        // compared, not keys.
                        style: TextStyle(
                          fontFamily: uiFont,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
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
      toggled: isModifier ? latch != LatchState.off : null,
      label: label ?? tooltip,
      child: cap,
    );
    final tip = tooltip;
    return tip == null ? semantic : Tooltip(message: tip, child: semantic);
  }
}
