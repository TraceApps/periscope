import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/ps_icons.g.dart';
import '../theme/tokens.dart';

/// A choice of one from a list, opening a raised, rounded menu (the app's
/// menu style) with the current one ticked, as the web console's Select
/// does: up and down (or Enter) to open it and move, Enter to pick, Escape
/// to close, a letter to jump to the next choice it starts. It shows the
/// [value] it's given and says a choice with [onChanged] (null: it can't be
/// changed). As a form field, [decoration] (its label, helper, icon); with
/// [inline], the value and a caret in the accent, for a setting's row.
class PsSelect<T> extends StatefulWidget {
  const PsSelect({
    required this.value,
    required this.options,
    required this.onChanged,
    this.decoration,
    this.inline = false,
    this.label,
    super.key,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final InputDecoration? decoration;
  final bool inline;

  /// What it chooses, for a screen reader (a form field says its label).
  final String? label;

  @override
  State<PsSelect<T>> createState() => _PsSelectState<T>();
}

class _PsSelectState<T> extends State<PsSelect<T>> {
  final MenuController _menu = MenuController();
  final FocusNode _focus = FocusNode();

  /// Each choice's, for moving to one by its first letter.
  final List<FocusNode> _items = <FocusNode>[];

  @override
  void dispose() {
    _focus.dispose();
    for (final n in _items) {
      n.dispose();
    }
    super.dispose();
  }

  List<FocusNode> _itemNodes() {
    while (_items.length < widget.options.length) {
      _items.add(FocusNode());
    }
    return _items;
  }

  /// The closed field: up, down, Enter or Space open it.
  KeyEventResult _fieldKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || widget.onChanged == null || _menu.isOpen) {
      return KeyEventResult.ignored;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown ||
        e.logicalKey == LogicalKeyboardKey.arrowUp) {
      _open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// In the open menu: a letter moves to the next choice it starts.
  KeyEventResult _menuKey(FocusNode _, KeyEvent e) {
    final ch = e.character;
    if (e is! KeyDownEvent || ch == null || ch.trim().isEmpty) {
      return KeyEventResult.ignored;
    }
    final nodes = _itemNodes();
    final from = nodes.indexWhere((n) => n.hasFocus);
    final n = widget.options.length;
    for (var step = 1; step <= n; step++) {
      final i = (from + step) % n;
      if (widget.options[i].$2.toLowerCase().startsWith(ch.toLowerCase())) {
        nodes[i].requestFocus();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _open() {
    _menu.open();
    // The current choice takes focus, as the web's does.
    final i = widget.options.indexWhere((o) => o.$1 == widget.value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_menu.isOpen) _itemNodes()[i < 0 ? 0 : i].requestFocus();
    });
  }

  String get _chosen {
    for (final (v, label) in widget.options) {
      if (v == widget.value) return label;
    }
    return '';
  }

  void _toggle() => _menu.isOpen ? _menu.close() : _open();

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final enabled = widget.onChanged != null;
    return LayoutBuilder(
      builder: (context, box) {
        // As wide as a form field, at least; a row's own takes what it needs.
        final width = widget.inline || !box.hasBoundedWidth
            ? 180.0
            : box.maxWidth;
        return MenuAnchor(
          controller: _menu,
          childFocusNode: _focus,
          style: MenuStyle(
            minimumSize: WidgetStatePropertyAll<Size>(Size(width, 0)),
            maximumSize: WidgetStatePropertyAll<Size>(
              Size(width > 420 ? width : 420, 360),
            ),
            padding: const WidgetStatePropertyAll<EdgeInsets>(
              EdgeInsets.all(Tk.s1),
            ),
            elevation: const WidgetStatePropertyAll<double>(3),
            shadowColor: WidgetStatePropertyAll<Color>(
              Colors.black.withValues(alpha: 0.25),
            ),
          ),
          alignmentOffset: const Offset(0, 4),
          onClose: () => setState(() {}),
          onOpen: () => setState(() {}),
          menuChildren: <Widget>[
            for (final (i, (v, label)) in widget.options.indexed)
              Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _menuKey,
                child: Semantics(
                  selected: v == widget.value,
                  child: MenuItemButton(
                    focusNode: _itemNodes()[i],
                    style: ButtonStyle(
                      minimumSize: const WidgetStatePropertyAll<Size>(
                        Size(0, 40),
                      ),
                      shape: WidgetStatePropertyAll<OutlinedBorder>(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Tk.radiusSm),
                        ),
                      ),
                    ),
                    leadingIcon: SizedBox(
                      width: 18,
                      child: v == widget.value
                          ? Icon(PsIcons.check, size: 16, color: c.accent)
                          : null,
                    ),
                    onPressed: enabled
                        ? () {
                            if (v != widget.value) widget.onChanged!(v);
                          }
                        : null,
                    // The field's width, less the tick and the padding.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: width > 64 ? width - 64 : 0,
                        maxWidth: width - 64 > 360 ? width - 64 : 360,
                      ),
                      child: Text(
                        label,
                        style: t.bodyMedium?.copyWith(
                          color: v == widget.value ? c.accent : c.textPrimary,
                          fontWeight: v == widget.value
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
          builder: (context, controller, _) {
            final caret = Icon(
              PsIcons.caretUpDown,
              size: 18,
              color: widget.inline ? c.accent : c.textFaint,
            );
            final text = Text(
              _chosen,
              overflow: TextOverflow.ellipsis,
              style: widget.inline
                  ? t.bodyMedium?.copyWith(
                      color: c.accent,
                      fontWeight: FontWeight.w600,
                    )
                  : t.bodyLarge?.copyWith(color: c.textPrimary),
            );
            final field = Semantics(
              button: true,
              enabled: enabled,
              expanded: controller.isOpen,
              label: widget.label ?? widget.decoration?.labelText,
              value: _chosen,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _fieldKey,
                child: InkWell(
                  focusNode: _focus,
                  onTap: enabled ? _toggle : null,
                  borderRadius: BorderRadius.circular(
                    widget.inline ? Tk.radiusSm : Tk.radius,
                  ),
                  child: widget.inline
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Tk.s2,
                            vertical: Tk.s2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Flexible(child: text),
                              const SizedBox(width: Tk.s1),
                              caret,
                            ],
                          ),
                        )
                      : InputDecorator(
                          isFocused: controller.isOpen,
                          decoration:
                              (widget.decoration ?? const InputDecoration())
                                  .copyWith(
                                    // Faded below, once, as the web's.
                                    suffixIcon: caret,
                                  ),
                          child: text,
                        ),
                ),
              ),
            );
            // Can't be changed: faded, as the web's is.
            return enabled ? field : Opacity(opacity: 0.55, child: field);
          },
        );
      },
    );
  }
}
