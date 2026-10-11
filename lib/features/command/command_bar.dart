import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';

/// One line in the command bar: what it does, under a heading.
class CommandEntry {
  const CommandEntry({
    required this.icon,
    required this.title,
    required this.section,
    required this.run,
    this.subtitle,
    this.glyph,
  });

  final IconData icon;

  /// Drawn in place of [icon] (an agent computer's mark).
  final Widget Function(double size, Color color)? glyph;
  final String title;
  final String? subtitle;

  /// The heading it sits under (Recent, Computers, Go To).
  final String section;
  final VoidCallback run;
}

/// What the Computers screen offers the bar for a query: its computers,
/// with what can be done to each (see matchCommand). Set while that
/// screen is up; the bar works without it, with places only.
List<CommandEntry> Function(BuildContext context, String query)?
commandComputers;

/// The command bar (Ctrl+K), as the web console's: type a computer's name,
/// address or tag to connect, a verb first to do something else ("wake
/// kitchen", "files media"), or a place to go to. Enter does the one
/// that's lit; the arrows move it.
Future<void> showCommandBar(
  BuildContext context, {
  required List<CommandEntry> Function(String query) places,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: Colors.black.withValues(alpha: 0.45),
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : Tk.quick,
  pageBuilder: (context, _, _) => _CommandBar(places: places),
  transitionBuilder: (context, animation, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Tk.ease),
    child: child,
  ),
);

class _CommandBar extends StatefulWidget {
  const _CommandBar({required this.places});
  final List<CommandEntry> Function(String query) places;

  @override
  State<_CommandBar> createState() => _CommandBarState();
}

class _CommandBarState extends State<_CommandBar> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _field = FocusNode();
  final ScrollController _scroll = ScrollController();
  int _lit = 0;

  @override
  void dispose() {
    _query.dispose();
    _field.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<CommandEntry> get _entries {
    final q = _query.text;
    return <CommandEntry>[
      ...?commandComputers?.call(context, q),
      ...widget.places(q),
    ];
  }

  void _run(CommandEntry e) {
    Navigator.of(context).pop();
    // After the bar has gone, so what it opens isn't under it.
    WidgetsBinding.instance.addPostFrameCallback((_) => e.run());
  }

  KeyEventResult _key(FocusNode _, KeyEvent e, int count) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (count == 0) return KeyEventResult.ignored;
    final down = e.logicalKey == LogicalKeyboardKey.arrowDown;
    final up = e.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!down && !up) return KeyEventResult.ignored;
    setState(() => _lit = (_lit + (down ? 1 : -1)) % count);
    if (_lit < 0) _lit += count;
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final entries = _entries;
    if (_lit >= entries.length) _lit = 0;
    final width = MediaQuery.sizeOf(context).width;
    return SafeArea(
      child: Align(
        alignment: const Alignment(0, -0.7),
        child: Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: BorderRadius.circular(Tk.radiusLg),
              border: Border.all(color: c.borderStrong),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 32,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: width < 680 ? width - Tk.s4 * 2 : 640,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Focus(
                      onKeyEvent: (node, e) => _key(node, e, entries.length),
                      child: TextField(
                        controller: _query,
                        focusNode: _field,
                        autofocus: true,
                        autocorrect: false,
                        textInputAction: TextInputAction.go,
                        style: t.titleMedium,
                        decoration: InputDecoration(
                          hintText: l.commandBarHint,
                          prefixIcon: const Icon(PsIcons.magnifyingGlass),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: Tk.s4,
                          ),
                        ),
                        onChanged: (_) => setState(() => _lit = 0),
                        onSubmitted: (_) {
                          if (entries.isNotEmpty) _run(entries[_lit]);
                        },
                      ),
                    ),
                    Divider(height: 1, color: c.border),
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(Tk.s5),
                        child: Text(
                          l.commandBarNothing,
                          style: t.bodyMedium?.copyWith(color: c.textSecondary),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.builder(
                          controller: _scroll,
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: Tk.s2),
                          itemCount: entries.length,
                          itemBuilder: (context, i) => _row(
                            context,
                            entries[i],
                            lit: i == _lit,
                            heading:
                                i == 0 ||
                                    entries[i - 1].section != entries[i].section
                                ? entries[i].section
                                : null,
                          ),
                        ),
                      ),
                    Divider(height: 1, color: c.border),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Tk.s4,
                        vertical: Tk.s2,
                      ),
                      child: Text(
                        l.commandBarKeys,
                        style: t.bodySmall?.copyWith(color: c.textFaint),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    CommandEntry e, {
    required bool lit,
    String? heading,
  }) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (heading != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s1),
            child: Text(
              heading,
              style: t.labelMedium?.copyWith(color: c.textFaint),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
          child: Material(
            color: lit ? c.accentMuted : Colors.transparent,
            borderRadius: BorderRadius.circular(Tk.radius),
            child: InkWell(
              borderRadius: BorderRadius.circular(Tk.radius),
              onTap: () => _run(e),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s3,
                  vertical: 10,
                ),
                child: Row(
                  children: <Widget>[
                    e.glyph?.call(20, lit ? c.accent : c.textSecondary) ??
                        Icon(
                          e.icon,
                          size: 20,
                          color: lit ? c.accent : c.textSecondary,
                        ),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Text(
                        e.title,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyLarge?.copyWith(
                          color: lit ? c.accent : c.textPrimary,
                          fontWeight: lit ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                    if (e.subtitle case final s?) ...<Widget>[
                      const SizedBox(width: Tk.s3),
                      // The name first: the address gets what's left, at most
                      // under half the line.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width < 680
                              ? MediaQuery.sizeOf(context).width * 0.4
                              : 260,
                        ),
                        child: Text(
                          s,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: t.bodySmall?.copyWith(color: c.textFaint),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the bar without waiting on it, as a shortcut does.
void openCommandBar(
  BuildContext context, {
  required List<CommandEntry> Function(String query) places,
}) => unawaited(showCommandBar(context, places: places));
