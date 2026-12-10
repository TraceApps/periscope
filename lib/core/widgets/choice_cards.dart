import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// One choice of [ChoiceCards]: its name and what it means.
class ChoiceCardOption<T> {
  const ChoiceCardOption(this.value, this.title, this.body);

  final T value;
  final String title;
  final String body;
}

/// A choice of two or three where each needs its explanation in view (an
/// invite's role, how a deploy key's computers are reached, the password
/// policy), as the web console's ChoiceCards: a legend, then a card per
/// choice with a radio mark, its name and a line on what it does; the
/// chosen one on the accent. Arrow keys move between them, as a radio
/// group's do.
class ChoiceCards<T> extends StatelessWidget {
  const ChoiceCards({
    required this.options,
    required this.value,
    required this.onChanged,
    this.legend,
    super.key,
  });

  final List<ChoiceCardOption<T>> options;
  final T value;

  /// Null: shown, but can't be changed.
  final ValueChanged<T>? onChanged;

  /// What's being chosen, above the cards (and the group's name).
  final String? legend;

  void _step(int by) {
    if (onChanged == null || options.isEmpty) return;
    final at = options.indexWhere((o) => o.value == value);
    onChanged!(options[(at + by + options.length) % options.length].value);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
      },
      child: Semantics(
        label: legend,
        container: true,
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (legend case final legend?) ...<Widget>[
              ExcludeSemantics(
                child: Text(
                  legend,
                  style: TypeRoles.meta.style(
                    c.textPrimary,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: Tk.s2),
            ],
            for (final (i, o) in options.indexed) ...<Widget>[
              if (i > 0) const SizedBox(height: Tk.s2),
              _Card<T>(
                option: o,
                selected: o.value == value,
                onTap: onChanged == null ? null : () => onChanged!(o.value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card<T> extends StatelessWidget {
  const _Card({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ChoiceCardOption<T> option;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.quick;
    final radius = BorderRadius.circular(Tk.radius);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      enabled: onTap != null,
      label: '${option.title}. ${option.body}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: AnimatedContainer(
            duration: motion,
            curve: Tk.ease,
            padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, 14, Tk.s3),
            decoration: BoxDecoration(
              color: selected ? c.accentMuted : c.surface,
              borderRadius: radius,
              border: Border.all(
                color: selected ? c.accent : c.borderStrong,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _Mark(on: selected),
                ),
                const SizedBox(width: Tk.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        option.title,
                        style: TypeRoles.body.style(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        option.body,
                        style: TypeRoles.meta.style(c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The radio mark: a ring, with the accent dot in it when chosen.
class _Mark extends StatelessWidget {
  const _Mark({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: on ? c.accent : c.borderHover, width: 1.5),
      ),
      alignment: Alignment.center,
      child: on
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.accent,
              ),
            )
          : null,
    );
  }
}
