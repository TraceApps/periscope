import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import 'edge_fade.dart';

/// One choice of a [PillChoice].
class PillOption<T> {
  const PillOption(
    this.value,
    this.label, {
    this.icon,
    this.enabled = true,
    this.note,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;

  /// A small tag under the label ("Admins" on one only admins can pick).
  final String? note;
}

/// One of a few choices side by side in an inset group, the chosen one on
/// a tinted pill with accent words, as the web console's Segmented. Used
/// for every choice of a few (a status filter, Deploy's options, Detailed
/// Logging, Activity's filter). Where the choices don't fit on one line it
/// scrolls sideways, its ends fading, rather than wrapping. [fill]: the
/// choices share the whole width equally (a form's choice of two or three).
/// Arrow keys move between them, as a radio group's do.
class PillChoice<T> extends StatelessWidget {
  const PillChoice({
    required this.options,
    required this.value,
    required this.onChanged,
    this.fill = false,
    this.label,
    super.key,
  });

  final List<PillOption<T>> options;
  final T value;

  /// Null: shown, but can't be changed.
  final ValueChanged<T>? onChanged;
  final bool fill;

  /// What the choice is, for a screen reader.
  final String? label;

  void _step(int by) {
    final open = options.where((o) => o.enabled).toList();
    if (open.isEmpty || onChanged == null) return;
    final at = open.indexWhere((o) => o.value == value);
    onChanged!(open[(at + by + open.length) % open.length].value);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final touch =
        Theme.of(context).platform == TargetPlatform.android ||
        Theme.of(context).platform == TargetPlatform.iOS;
    // Room under the labels where one has a tag there.
    final height =
        (touch ? Tk.minTap - 8 : 36.0) +
        (options.any((o) => o.note != null) ? 18 : 0);
    Widget segment(PillOption<T> o) => _Segment<T>(
      option: o,
      selected: o.value == value,
      height: height,
      fill: fill,
      onTap: onChanged == null || !o.enabled ? null : () => onChanged!(o.value),
    );
    final row = Row(
      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
      children: <Widget>[
        for (final (i, o) in options.indexed) ...<Widget>[
          if (i > 0) const SizedBox(width: Tk.s1),
          if (fill) Expanded(child: segment(o)) else segment(o),
        ],
      ],
    );
    final group = Container(
      padding: const EdgeInsets.all(Tk.s1),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: row,
    );
    final keyed = CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
      },
      child: Semantics(
        label: label,
        container: true,
        explicitChildNodes: true,
        child: group,
      ),
    );
    if (fill) return keyed;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: EdgeFade(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: keyed,
        ),
      ),
    );
  }
}

class _Segment<T> extends StatefulWidget {
  const _Segment({
    required this.option,
    required this.selected,
    required this.height,
    required this.fill,
    required this.onTap,
  });

  final PillOption<T> option;
  final bool selected;
  final double height;
  final bool fill;
  final VoidCallback? onTap;

  @override
  State<_Segment<T>> createState() => _SegmentState<T>();
}

class _SegmentState<T> extends State<_Segment<T>> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final on = widget.selected;
    final enabled = widget.onTap != null || on;
    final fg = on
        ? c.accent
        : !enabled
        ? c.textFaint.withValues(alpha: 0.6)
        : _hover
        ? c.textPrimary
        : c.textSecondary;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.quick;
    final text = Text(
      widget.option.label,
      maxLines: 1,
      softWrap: false,
      style: TypeRoles.body.style(
        fg,
        weight: on ? FontWeight.w600 : FontWeight.w500,
      ),
    );
    final note = widget.option.note;
    final words = note == null
        ? text
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              text,
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: c.border,
                  borderRadius: BorderRadius.circular(Tk.radiusSm),
                ),
                child: Text(
                  note,
                  style: TypeRoles.caption.style(
                    c.textSecondary,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
    return Semantics(
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      enabled: enabled,
      label: <String>[
        widget.option.label,
        ?widget.option.note,
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (h) => setState(() => _hover = h),
        borderRadius: BorderRadius.circular(Tk.radiusSm),
        child: AnimatedContainer(
          duration: motion,
          curve: Tk.ease,
          height: widget.height,
          padding: EdgeInsets.symmetric(horizontal: widget.fill ? Tk.s2 : 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? c.accentMuted : Colors.transparent,
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            border: Border.all(
              color: on ? c.accent.withValues(alpha: 0.35) : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (widget.option.icon case final icon?) ...<Widget>[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                // A shared width too narrow for a word shrinks it a little
                // rather than cutting it ("Everyt..." on a phone).
                child: widget.fill
                    ? FittedBox(fit: BoxFit.scaleDown, child: words)
                    : words,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
