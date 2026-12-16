import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'pill_choice.dart';

/// A group's heading, in Title Case as written and the quiet secondary
/// color: the accent is for what's live or chosen, never for labels. One
/// style for every page's headings (Settings, Edit Host, Files, the
/// sidebar, shortcuts).
TextStyle? sectionHeadingStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: PsColors.of(context).textSecondary, fontSize: 13);

/// A titled card of settings rows, divided.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    required this.children,
    this.title,
    this.footer,
    this.action,
    this.empty,
    super.key,
  });

  /// In place of the card, while there are no [children]: an [EmptyCard].
  final Widget? empty;

  final String? title;
  final String? footer;

  /// The group's own action beside its title (Update All, New Key), as the
  /// web console's section heads have it.
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null && action == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, 0, Tk.s1, Tk.s2),
              child: Text(title!, style: sectionHeadingStyle(context)),
            )
          else if (action != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, 0, 0, Tk.s2),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Tk.s3,
                runSpacing: Tk.s2,
                children: <Widget>[
                  if (title != null)
                    Text(title!, style: sectionHeadingStyle(context)),
                  action!,
                ],
              ),
            ),
          if (children.isEmpty && empty != null)
            empty!
          else
            Material(
              color: c.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Tk.radius),
                side: BorderSide(color: c.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < children.length; i++) ...<Widget>[
                    if (i > 0)
                      Divider(indent: Tk.s4 + 36, height: 1, color: c.border),
                    children[i],
                  ],
                ],
              ),
            ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s2, Tk.s1, 0),
              child: Text(footer!, style: t.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// The setting a search result points at, so its row can show itself.
class SettingsHighlight extends InheritedWidget {
  const SettingsHighlight({
    required this.title,
    required super.child,
    super.key,
  });

  /// The title of the row to show, or null for none.
  final String? title;

  static String? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsHighlight>()?.title;

  @override
  bool updateShouldNotify(SettingsHighlight old) => old.title != title;
}

/// Scrolls a row into view and washes it with the accent, fading out.
class _Flash extends StatefulWidget {
  const _Flash({required this.child});

  final Widget child;

  @override
  State<_Flash> createState() => _FlashState();
}

class _FlashState extends State<_Flash> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 350),
        curve: Tk.ease,
      );
      if (mounted) unawaited(_fade.forward());
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = PsColors.of(context).accent;
    // With less motion it stays lit for the same time, then goes at once.
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _fade,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: accent.withValues(
            alpha: still
                ? (_fade.value < 1 ? 0.22 : 0)
                : 0.22 * (1 - Curves.easeIn.transform(_fade.value)),
          ),
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// The icon at the start of a settings row, in a soft tile.
class _RowIcon extends StatelessWidget {
  const _RowIcon(this.icon, [this.color, this.leading]);

  final IconData icon;
  final Color? color;

  /// Drawn in place of [icon], for a brand logo.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: c.surfaceHigh,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      child: leading ?? Icon(icon, size: 17, color: color ?? c.textSecondary),
    );
  }
}

/// A settings row: icon, title, optional explanation, and whatever control
/// sits at the end.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.below,
    this.iconColor,
    this.leading,
    this.badge,
    this.titleFamily,
    super.key,
  });

  final IconData icon;

  /// The title's typeface, where it isn't the UI's (a command, in mono).
  final String? titleFamily;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// A small pill after the title (This Device, Off), as the web console's
  /// chips beside a name.
  final Widget? badge;

  /// A logo shown in the icon's tile instead of [icon].
  final Widget? leading;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// For a row that reports a state: green for fine, red for a failure.
  final Color? iconColor;

  /// A control too wide for the end of the row, shown under the text.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final row = _row(context);
    // Found by Settings search: scrolled to and lit up for a moment.
    return SettingsHighlight.of(context) == title ? _Flash(child: row) : row;
  }

  Widget _title(TextTheme t, PsColors c) => Text(
    title,
    style: t.bodyLarge?.copyWith(
      fontWeight: FontWeight.w500,
      color: c.textPrimary,
      height: 1.3,
      fontFamily: titleFamily,
    ),
  );

  Widget _row(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                _RowIcon(icon, iconColor, leading),
                const SizedBox(width: Tk.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (badge == null)
                        _title(t, c)
                      else
                        Wrap(
                          spacing: Tk.s2,
                          runSpacing: Tk.s1,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[_title(t, c), badge!],
                        ),
                      if (subtitle != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: t.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: Tk.s3),
                  trailing!,
                ],
              ],
            ),
            if (below != null) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Padding(
                padding: const EdgeInsets.only(left: 30 + Tk.s3),
                child: below!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;

  /// Null when it can't be changed here (set on the server, say): shown, but
  /// greyed out.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return SettingsRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: change == null ? null : () => change(!value),
      trailing: Switch(value: value, onChanged: change),
    );
  }
}

/// One of a few options. Short option sets sit in a segmented control under
/// the title; longer ones open a menu from the end of the row.
class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    if (options.length <= 3) {
      return SettingsRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        below: Align(
          alignment: Alignment.centerLeft,
          child: PillChoice<T>(
            options: <PillOption<T>>[
              for (final e in options.entries) PillOption<T>(e.key, e.value),
            ],
            value: value,
            onChanged: (s) => onChanged(s),
          ),
        ),
      );
    }
    return SettingsRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: PopupMenuButton<T>(
        popUpAnimationStyle: AnimationStyle.noAnimation,
        initialValue: value,
        onSelected: onChanged,
        tooltip: title,
        itemBuilder: (_) => <PopupMenuEntry<T>>[
          for (final e in options.entries)
            CheckedPopupMenuItem<T>(
              value: e.key,
              checked: e.key == value,
              child: Text(e.value),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Tk.s1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                options[value] ?? '',
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: c.accent),
              ),
              Icon(PsIcons.caretUpDown, size: 18, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsSlider extends StatelessWidget {
  const SettingsSlider({
    required this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.label,
    this.divisions,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double) label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return SettingsRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Text(
        label(value),
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: c.accent),
      ),
      below: SliderTheme(
        data: SliderTheme.of(context)
            .copyWith(overlayShape: SliderComponentShape.noOverlay),
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class SettingsLink extends StatelessWidget {
  const SettingsLink({
    required this.icon,
    required this.title,
    this.onTap,
    this.subtitle,
    this.value,
    this.badge,
    this.leading,
    this.titleFamily,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final String? titleFamily;

  /// A small marker (a pill) shown before the value and the chevron.
  final Widget? badge;

  /// A short current value shown before the chevron.
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return SettingsRow(
      icon: icon,
      leading: leading,
      title: title,
      titleFamily: titleFamily,
      subtitle: subtitle,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ?badge,
          if (value != null)
            Text(
              value!,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: c.textFaint),
            ),
          if (onTap != null) Icon(PsIcons.caretRight, color: c.textFaint),
        ],
      ),
    );
  }
}
