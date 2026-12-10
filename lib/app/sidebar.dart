import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';
import '../core/widgets/periscope_mark.dart';
import '../features/hosts/model/host.dart';
import '../features/sessions/session_manager.dart';
import '../l10n/l10n.dart';
import '../core/widgets/settings_widgets.dart';

/// The sidebar's width, slim (icons) and opened out (icons and names).
const double sidebarSlimWidth = 76;
const double sidebarWideWidth = 248;

/// How the sidebar opens and closes: the move token on its ease, as the web
/// console's.
const Duration sidebarDuration = Tk.move;
const Curve sidebarCurve = Tk.ease;

/// One of the app's places, as the sidebar shows it.
class SidebarPlace {
  const SidebarPlace({required this.label, required this.icon});

  final String label;

  /// The place's icon, badges included, as selected or not.
  final Widget Function({required bool selected}) icon;
}

/// The navigation on a computer or an unfolded foldable, always beside the
/// app, as Fathom's is: slim with just the icons, or, from its top button
/// (or Ctrl+B), opened out with their names, the sessions open now under
/// Sessions, and favorite hosts to connect to. The width animates between
/// the two and the page beside it follows, so opening it feels like a
/// drawer rather than a jump; names are clipped, never wrapped, so they
/// appear smoothly as it widens.
class NavSidebar extends StatefulWidget {
  const NavSidebar({
    required this.expanded,
    required this.onToggle,

    required this.places,
    required this.selected,
    required this.onSelect,
    required this.sessionsIndex,
    required this.sessions,
    required this.selectedSession,
    required this.onOpenSession,
    required this.favorites,
    required this.onConnect,
    this.recent = const <Host>[],
    this.adminStart,
    this.footer,
    super.key,
  });

  /// Where the admin places start (Activity, People, Deploy, Server), under
  /// an Admin heading; null for a member or without a server.
  final int? adminStart;

  /// At the bottom: you, with Account, Settings and Sign Out in its menu.
  final Widget? footer;

  final bool expanded;
  final VoidCallback onToggle;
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

  /// Hosts connected to lately, besides the favorites.
  final List<Host> recent;

  @override
  State<NavSidebar> createState() => _NavSidebarState();
}

class _NavSidebarState extends State<NavSidebar> {
  /// The current place's highlight: one shape that slides to whichever
  /// place (or open session) is current, as the selector pills do (the web
  /// console's sidebar too), measured from the tile once it's laid out.
  final GlobalKey _list = GlobalKey();
  final GlobalKey _current = GlobalKey();
  Rect? _pill;

  /// Drawn where it first lands, then moved.
  bool _pillReady = false;

  void _measure() {
    if (!mounted) return;
    final list = _list.currentContext?.findRenderObject() as RenderBox?;
    final tile = _current.currentContext?.findRenderObject() as RenderBox?;
    Rect? next;
    if (list != null && tile != null && tile.hasSize) {
      final at = tile.localToGlobal(Offset.zero, ancestor: list);
      // The tile's own bottom margin isn't part of its pill.
      next = Rect.fromLTWH(at.dx, at.dy, tile.size.width, tile.size.height - 4);
    }
    if (next != _pill) {
      setState(() {
        _pillReady = _pill != null && next != null;
        _pill = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final expanded = w.expanded;
    final places = w.places;
    final selected = w.selected;
    final selectedSession = w.selectedSession;
    final adminStart = w.adminStart;
    final sessionsIndex = w.sessionsIndex;
    final sessions = w.sessions;
    final favorites = w.favorites;
    final recent = w.recent;
    final onSelect = w.onSelect;
    final onOpenSession = w.onOpenSession;
    final onConnect = w.onConnect;
    final onToggle = w.onToggle;
    final footer = w.footer;
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final motion = !MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return AnimatedContainer(
      duration: motion ? sidebarDuration : Duration.zero,
      curve: sidebarCurve,
      width: expanded ? sidebarWideWidth : sidebarSlimWidth,
      // What doesn't fit yet, mid-animation, is cut off rather than wrapped.
      clipBehavior: Clip.hardEdge,
      // On the surface color, as the web console's: it reads as apart from
      // the page without leaning on its rule.
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.border)),
      ),
      // Laid out at the width it's heading for, and revealed or covered as
      // the sidebar's edge moves, so nothing reflows mid-animation.
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: expanded ? sidebarWideWidth : sidebarSlimWidth,
        maxWidth: expanded ? sidebarWideWidth : sidebarSlimWidth,
        child: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Periscope's mark and name, and the button that closes it;
              // slim, just the button.
              SizedBox(
                height: 60,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, Tk.s2, 0),
                        child: Row(
                          children: <Widget>[
                            const PeriscopeMark(size: 28),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Periscope',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.clip,
                                style: t.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: l.navCollapse,
                              icon: const Icon(PsIcons.textOutdent),
                              onPressed: onToggle,
                            ),
                          ],
                        ),
                      )
                    : Center(
                        child: IconButton(
                          tooltip: l.navExpand,
                          icon: const Icon(PsIcons.list),
                          onPressed: onToggle,
                        ),
                      ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, Tk.s4),
                  child: Stack(
                    key: _list,
                    children: <Widget>[
                      if (_pill case final pill?)
                        AnimatedPositioned(
                          duration: motion && _pillReady
                              ? Tk.move
                              : Duration.zero,
                          curve: Tk.ease,
                          left: pill.left,
                          top: pill.top,
                          width: pill.width,
                          height: pill.height,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.accentMuted,
                                borderRadius: BorderRadius.circular(Tk.radius),
                              ),
                            ),
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final (i, p) in places.indexed) ...<Widget>[
                            if (i == adminStart)
                              expanded
                                  ? _heading(context, l.navAdmin)
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: Tk.s3,
                                        vertical: Tk.s3,
                                      ),
                                      child: Divider(
                                        height: 1,
                                        color: c.border,
                                      ),
                                    ),
                            _NavTile(
                              key: i == selected && selectedSession == null
                                  ? _current
                                  : null,
                              icon: p.icon(selected: i == selected),
                              label: p.label,
                              expanded: expanded,
                              selected:
                                  i == selected && selectedSession == null,
                              onTap: () => onSelect(i),
                            ),
                            // What's open, under Sessions: one click to any of them,
                            // slim or not.
                            if (i == sessionsIndex)
                              for (final s in sessions)
                                _NavTile(
                                  key: s.id == selectedSession
                                      ? _current
                                      : null,
                                  icon: Icon(_kindIcon(s.kind), size: 18),
                                  label: s.host.label,
                                  expanded: expanded,
                                  selected: s.id == selectedSession,
                                  small: true,
                                  onTap: () => onOpenSession(s),
                                ),
                          ],
                          if (expanded && favorites.isNotEmpty) ...<Widget>[
                            _heading(context, l.navFavorites),
                            for (final h in favorites)
                              _NavTile(
                                icon: Icon(
                                  PsIcons.starFill,
                                  size: 18,
                                  color: c.accent,
                                ),
                                label: h.label,
                                expanded: true,
                                small: true,
                                tooltip: l.shortcutConnect(h.label),
                                onTap: () => onConnect(h),
                              ),
                          ],
                          if (expanded && recent.isNotEmpty) ...<Widget>[
                            _heading(context, l.navRecent),
                            for (final h in recent)
                              _NavTile(
                                icon: Icon(
                                  PsIcons.clock,
                                  size: 18,
                                  color: c.textSecondary,
                                ),
                                label: h.label,
                                expanded: true,
                                small: true,
                                tooltip: l.shortcutConnect(h.label),
                                onTap: () => onConnect(h),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (footer != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    10,
                    Tk.s2,
                    10,
                    Tk.s3 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: footer,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s5, Tk.s2, Tk.s2),
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      style: sectionHeadingStyle(context),
    ),
  );

  IconData _kindIcon(SessionKind kind) => switch (kind) {
    SessionKind.desktop => PsIcons.screencast,
    SessionKind.terminal => PsIcons.terminal,
    SessionKind.files => PsIcons.folderOpen,
  };
}

/// A place (or an open session, or a favorite) in the sidebar: a rounded
/// pill, lit when selected and on hover; just the icon when slim, with its
/// name as a tooltip.
class _NavTile extends StatefulWidget {
  const _NavTile({
    super.key,
    required this.icon,
    required this.label,
    required this.expanded,
    required this.onTap,
    this.selected = false,
    this.small = false,
    this.tooltip,
  });

  final Widget icon;
  final String label;
  final bool expanded;
  final VoidCallback onTap;
  final bool selected;

  /// Something under a place, rather than a place.
  final bool small;
  final String? tooltip;

  @override
  State<_NavTile> createState() => _NavTileState();
}

class _NavTileState extends State<_NavTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final selected = widget.selected;
    final fgTo = selected
        ? c.accent
        : _hover
        ? c.textPrimary
        : c.textSecondary;
    // The selected one's highlight is the sidebar's, sliding to it.
    final bg = selected
        ? Colors.transparent
        : _hover
        ? c.textPrimary.withValues(alpha: 0.06)
        : Colors.transparent;
    final height = widget.small ? 38.0 : 44.0;
    final quick = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.quick;
    // Under the pointer, its wash and its words light together over the
    // quick token, as the web console's.
    final tile = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fgTo),
      duration: quick,
      curve: Tk.ease,
      builder: (context, fgNow, _) {
        final fg = fgNow ?? fgTo;
        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Semantics(
            button: true,
            selected: selected,
            label: widget.label,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: quick,
                curve: Tk.ease,
                height: height,
                margin: const EdgeInsets.only(bottom: 4),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(Tk.radius),
                ),
                child: widget.expanded
                    ? Row(
                        children: <Widget>[
                          SizedBox(width: widget.small ? 22 : 16),
                          IconTheme.merge(
                            data: IconThemeData(color: fg, size: 22),
                            child: widget.icon,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style:
                                  (widget.small ? t.bodyMedium : t.titleSmall)
                                      ?.copyWith(
                                        color: fg,
                                        fontWeight: selected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                            ),
                          ),
                        ],
                      )
                    : Center(
                        child: IconTheme.merge(
                          data: IconThemeData(color: fg, size: 22),
                          child: widget.icon,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
    // Slim, the name shows on hover; opened out, it's already there.
    final tip = widget.tooltip ?? (widget.expanded ? null : widget.label);
    return tip == null
        ? tile
        : Tooltip(
            message: tip,
            waitDuration: const Duration(milliseconds: 400),
            child: tile,
          );
  }
}
