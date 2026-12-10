import 'package:flutter/material.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import '../core/theme/theme.dart';
import '../core/theme/tokens.dart';
import '../l10n/l10n.dart';
import '../core/widgets/settings_widgets.dart';
import '../core/widgets/dialog_motion.dart';

/// Every keyboard shortcut, in one place (Ctrl+/).
Future<void> showKeyboardShortcuts(BuildContext context) {
  final l = context.l10n;
  final groups = <(String, List<(String, String)>)>[
    (
      l.shortcutsApp,
      <(String, String)>[
        ('Ctrl+K', l.shortcutsCommandBar),
        ('Ctrl+F', l.shortcutsSearch),
        ('Enter', l.shortcutsConnectFirst),
        ('Ctrl+N', l.shortcutsAddHost),
        ('Ctrl+1 … 3', l.shortcutsSections),
        ('Ctrl+,', l.shortcutsSettings),
        ('Ctrl+B', l.shortcutsSidebar),
        ('Ctrl+/', l.shortcutsThisList),
      ],
    ),
    (
      l.shortcutsRemoteDesktop,
      <(String, String)>[
        ('F11', l.shortcutsFullScreen),
        ('Ctrl+Alt+Home', l.shortcutsGiveBackKeys),
        ('Ctrl+Alt+End', l.shortcutsCtrlAltDel),
      ],
    ),
    (
      l.shortcutsTerminal,
      <(String, String)>[
        ('Ctrl+Shift+F', l.shortcutsFind),
        ('Enter / Shift+Enter', l.shortcutsFindNext),
      ],
    ),
  ];
  return showPsDialog<void>(
    context: context,
    builder: (context) {
      final c = PsColors.of(context);
      final t = Theme.of(context).textTheme;
      return AlertDialog(
        title: Text(l.shortcutsTitle),
        content: DialogWidth(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final (title, rows) in groups) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s3, bottom: Tk.s2),
                    child: Text(title, style: sectionHeadingStyle(context)),
                  ),
                  for (final (keys, what) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: <Widget>[
                          Expanded(child: Text(what, style: t.bodyMedium)),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Tk.s2,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.mono,
                              borderRadius: BorderRadius.circular(Tk.radiusSm),
                              border: Border.all(color: c.border),
                            ),
                            child: Text(
                              keys,
                              style: monoStyle(context, size: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonClose),
          ),
        ],
      );
    },
  );
}
