import 'package:flutter/material.dart';

import '../../core/theme/ps_icons.g.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/page_parts.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_screen.dart' show accentName;
import 'tab_order.dart';

/// The color named [name] (one of [tabGroupColors]).
Color tabGroupColor(String name) => PsColors.accentPresetNames
    .firstWhere(
      (p) => p.$1 == name,
      orElse: () => PsColors.accentPresetNames.first,
    )
    .$2;

/// What's written on a group's color: they're all light, in every theme.
const Color tabGroupInk = Color(0xFF1C1505);

typedef TabGroupChoice = ({String name, String color});

/// A tab group's name and color, for a new one or one being edited.
class TabGroupDialog extends StatefulWidget {
  const TabGroupDialog({
    required this.title,
    required this.name,
    required this.color,
    super.key,
  });

  final String title;
  final String name;
  final String color;

  @override
  State<TabGroupDialog> createState() => _TabGroupDialogState();
}

class _TabGroupDialogState extends State<TabGroupDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
  late String _color = widget.color;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((name: name, color: _color));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(widget.title),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LabeledField(
                label: l.hostsGroupName,
                child: TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 40,
                  decoration: const InputDecoration(counterText: ''),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                ),
              ),
              const SizedBox(height: Tk.s4),
              Text(
                l.tabsGroupColor,
                style: TypeRoles.meta.style(
                  PsColors.of(context).textPrimary,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Tk.s1),
              Wrap(
                children: <Widget>[
                  for (final name in tabGroupColors)
                    _Pick(
                      color: tabGroupColor(name),
                      label: accentName(l, name),
                      selected: name == _color,
                      onTap: () => setState(() => _color = name),
                    ),
                ],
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
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: Text(l.editorSave),
        ),
      ],
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: Tk.minTap,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: selected
                  ? const Icon(PsIcons.check, size: 18, color: tabGroupInk)
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}
