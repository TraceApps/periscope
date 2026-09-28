import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';
import '../features/hosts/model/host.dart';
import '../features/sessions/session_manager.dart';
import '../l10n/l10n.dart';

/// How wide the expanded sidebar is.
const double sidebarWidth = 240;

/// One of the app's places, as the sidebar shows it.
class SidebarPlace {
  const SidebarPlace({required this.label, required this.icon});

  final String label;

  /// The place's icon, badges included, as selected or not.
  final Widget Function({required bool selected}) icon;
}

/// The navigation on a computer or an unfolded foldable, opened out: the
/// places with their names, and under them what's worth a click from
/// anywhere: the sessions open now (straight to one) and favorite hosts
/// (connect). Collapses back to the icon rail from its top button.
class Sidebar extends StatelessWidget {
  const Sidebar({
    required this.places,
    required this.selected,
    required this.onSelect,
    required this.sessionsIndex,
    required this.sessions,
    required this.selectedSession,
    required this.onOpenSession,
    required this.favorites,
    required this.onConnect,
    required this.onCollapse,
    super.key,
  });

  final List<SidebarPlace> places;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Which place the open sessions go under.
  final int sessionsIndex;
  final List<OpenSession> sessions;

  /// The session on screen, when the sessions are.
  final String? selectedSession;
  final ValueChanged<OpenSession> onOpenSession;
  final List<Host> favorites;
  final ValueChanged<Host> onConnect;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: sidebarWidth,
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s2, Tk.s2, Tk.s2, Tk.s1),
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: l.navCollapse,
                  icon: const Icon(Icons.menu_open_rounded),
                  onPressed: onCollapse,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Tk.s2, 0, Tk.s2, Tk.s4),
                children: <Widget>[
                  for (final (i, p) in places.indexed) ...<Widget>[
                    _Item(
                      icon: p.icon(selected: i == selected),
                      label: p.label,
                      selected: i == selected && selectedSession == null,
                      strong: true,
                      onTap: () => onSelect(i),
                    ),
                    // What's open, under Sessions: one click to any of them.
                    if (i == sessionsIndex)
                      for (final s in sessions)
                        _Item(
                          icon: Icon(_kindIcon(s.kind), size: 18),
                          label: s.host.label,
                          selected: s.id == selectedSession,
                          indent: true,
                          onTap: () => onOpenSession(s),
                        ),
                  ],
                  if (favorites.isNotEmpty) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Tk.s3,
                        Tk.s5,
                        Tk.s3,
                        Tk.s2,
                      ),
                      child: Text(
                        l.navFavorites.toUpperCase(),
                        style: t.labelSmall?.copyWith(
                          color: c.textFaint,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    for (final h in favorites)
                      _Item(
                        icon: Icon(
                          Icons.star_rounded,
                          size: 18,
                          color: c.accent,
                        ),
                        label: h.label,
                        tooltip: l.shortcutConnect(h.label),
                        onTap: () => onConnect(h),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _kindIcon(SessionKind kind) => switch (kind) {
    SessionKind.desktop => Icons.desktop_windows_outlined,
    SessionKind.terminal => Icons.terminal_rounded,
    SessionKind.files => Icons.folder_outlined,
  };
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.strong = false,
    this.indent = false,
    this.tooltip,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// A place, rather than something under one.
  final bool strong;
  final bool indent;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final item = Padding(
      padding: EdgeInsets.only(left: indent ? Tk.s5 : 0, bottom: 2),
      child: Material(
        color: selected ? c.accentMuted : Colors.transparent,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tk.radius),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: Tk.s3,
              vertical: strong ? 10 : 7,
            ),
            child: Row(
              children: <Widget>[
                IconTheme.merge(
                  data: IconThemeData(
                    color: selected ? c.accent : c.textSecondary,
                  ),
                  child: icon,
                ),
                const SizedBox(width: Tk.s3),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: (strong ? t.titleSmall : t.bodyMedium)?.copyWith(
                      color: selected ? c.textPrimary : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? item : Tooltip(message: tooltip, child: item);
  }
}
