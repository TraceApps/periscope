import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../l10n/l10n.dart';
import 'session_manager.dart';
import 'tab_group_dialog.dart';
import 'tab_order.dart';

/// What's being dragged along the strip: a tab, or a whole group.
typedef _Dragged = ({String? tab, int? group});

/// The open sessions as tabs, which can be dragged into another order and
/// kept in named, colored groups, as a browser's. Everything a drag does is
/// in the menu too (a right click, a long press, or Shift+F10). The web
/// terminal's tabs work the same way.
class SessionTabStrip extends StatefulWidget {
  const SessionTabStrip({
    required this.selectedId,
    required this.manager,
    this.onHome,
    super.key,
  });

  /// Shown as a leading button when set.
  final VoidCallback? onHome;

  /// Null while the list of sessions is showing.
  final String? selectedId;
  final SessionManager manager;

  @override
  State<SessionTabStrip> createState() => _SessionTabStripState();
}

class _SessionTabStripState extends State<SessionTabStrip> {
  final Map<Object, GlobalKey> _keys = <Object, GlobalKey>{};
  final GlobalKey _row = GlobalKey();
  EdgeDraggingAutoScroller? _scroller;

  /// Where the drag began and is, and whether it has gone anywhere: a long
  /// press let go in place opens the menu instead.
  Offset? _began;
  Offset _at = Offset.zero;
  bool _moved = false;
  DropSpot? _spot;

  SessionManager get _m => widget.manager;

  static IconData _icon(SessionKind kind) => switch (kind) {
    SessionKind.desktop => PsIcons.screencast,
    SessionKind.terminal => PsIcons.terminal,
    SessionKind.files => PsIcons.folderOpen,
  };

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  /// What's on the strip, in order: a group's name before its tabs. A closed
  /// group keeps only the tab that's on screen.
  List<({TabGroup? name, OpenSession? tab, int index, bool first})> get _shown {
    final out = <({TabGroup? name, OpenSession? tab, int index, bool first})>[];
    int? last;
    var first = false;
    for (final (i, s) in _m.sessions.indexed) {
      final group = _m.groupOf(s.id);
      if (group != null && group.id != last) {
        out.add((name: group, tab: null, index: i, first: false));
        first = true;
      }
      last = group?.id;
      if (group != null && group.collapsed && s.id != widget.selectedId) {
        continue;
      }
      out.add((
        name: null,
        tab: s,
        index: i,
        first: group != null && first,
      ));
      first = false;
    }
    return out;
  }

  Object _id(({TabGroup? name, OpenSession? tab, int index, bool first}) i) =>
      i.name?.id ?? i.tab!.id;

  void _over(Offset at) {
    _at = at;
    final began = _began ??= at;
    if (!_moved && (at - began).distance > 8) _moved = true;
    if (!_moved) return;
    final items = <StripItem>[];
    for (final i in _shown) {
      final box =
          _keys[_id(i)]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final start = box.localToGlobal(Offset.zero).dx;
      items.add((
        start: start,
        end: start + box.size.width,
        index: i.index,
        group: i.name?.id ?? _m.groupOf(i.tab!.id)?.id,
        name: i.name != null,
        collapsed: i.name?.collapsed ?? false,
        first: i.first,
      ));
    }
    final spot = dropSpot(items, _m.sessions.length, at.dx);
    if (spot != _spot) setState(() => _spot = spot);
    // Near either end, more tabs come into view.
    final row = _row.currentContext;
    if (row == null) return;
    (_scroller ??= EdgeDraggingAutoScroller(
      Scrollable.of(row),
      velocityScalar: 20,
      onScrollViewScrolled: () {
        if (mounted && _began != null) _over(_at);
      },
    )).startAutoScrollIfNecessary(
      Rect.fromCenter(center: at, width: 56, height: 1),
    );
  }

  void _drop(_Dragged d) {
    final spot = _spot;
    if (!_moved || spot == null) return;
    if (d.group case final group?) {
      _m.arrange(moveGroup(_m.places, group, spot.index));
    } else if (spot.on) {
      _m.arrange(addToGroup(_m.places, d.tab!, spot.into!));
    } else {
      _m.arrange(
        moveTab(
          _m.places,
          d.tab!,
          spot.index,
          into: spot.into,
          out: spot.out,
        ),
      );
    }
  }

  void _done() {
    _scroller?.stopAutoScroll();
    _began = null;
    _moved = false;
    if (mounted) setState(() => _spot = null);
  }

  Widget _draggable({
    required _Dragged data,
    required Widget child,
    required String label,
    required void Function(Offset at) onHeld,
  }) {
    final c = PsColors.of(context);
    final feedback = Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 200),
        padding: const EdgeInsets.symmetric(
          horizontal: Tk.s3,
          vertical: Tk.s2,
        ),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          border: Border.all(color: c.accent),
          boxShadow: Tk.shadow(context, Elevation.md),
        ),
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    );
    Widget drag(Widget child, {required bool touch}) => _TabDraggable(
      touch: touch,
      data: data,
      feedback: feedback,
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      onDragStarted: () {
        // A mouse has already moved by the time it drags.
        _moved = !touch;
      },
      onDragEnd: (_) {
        final held = touch && !_moved ? _began : null;
        _done();
        if (held != null) onHeld(held);
      },
      child: child,
    );
    return drag(drag(child, touch: false), touch: true);
  }

  Future<void> _menu(Offset at, List<_Choice?> choices) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final danger = PsColors.of(context).danger;
    final run = await showMenu<VoidCallback>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<VoidCallback>>[
        for (final c in choices)
          if (c == null)
            const PopupMenuDivider()
          else
            PopupMenuItem<VoidCallback>(
              value: c.run,
              child: Text(
                c.label,
                overflow: TextOverflow.ellipsis,
                style: c.danger ? TextStyle(color: danger) : null,
              ),
            ),
      ],
    );
    if (mounted) run?.call();
  }

  void _tabMenu(OpenSession s, Offset at) {
    final l = context.l10n;
    final places = _m.places;
    final own = _m.groupOf(s.id);
    final others = <OpenSession>[
      for (final o in _m.sessions)
        if (o.id != s.id) o,
    ];
    final left = stepTab(places, s.id, -1);
    final right = stepTab(places, s.id, 1);
    final groups = _m.groups.where((g) => g.id != own?.id).toList();
    unawaited(
      _menu(at, <_Choice?>[
        if (left != places) _Choice(l.tabsMoveLeft, () => _m.arrange(left)),
        if (right != places) _Choice(l.tabsMoveRight, () => _m.arrange(right)),
        if (left != places || right != places) null,
        _Choice(l.hostNewGroup, () => _newGroup(s)),
        for (final g in groups)
          _Choice(
            l.tabsAddTo(g.name),
            () => _m.arrange(addToGroup(_m.places, s.id, g.id)),
          ),
        if (own != null)
          _Choice(
            l.tabsRemoveFromGroup,
            () => _m.arrange(removeFromGroup(_m.places, s.id)),
          ),
        null,
        if (others.isNotEmpty)
          _Choice(
            l.tabsCloseOthers,
            () => requestCloseSessions(context, others),
          ),
        _Choice(l.commonClose, () => requestCloseSession(context, s)),
      ]),
    );
  }

  void _groupMenu(TabGroup g, Offset at) {
    final l = context.l10n;
    final places = _m.places;
    final left = stepGroup(places, g.id, -1);
    final right = stepGroup(places, g.id, 1);
    unawaited(
      _menu(at, <_Choice?>[
        if (left != places) _Choice(l.tabsMoveLeft, () => _m.arrange(left)),
        if (right != places) _Choice(l.tabsMoveRight, () => _m.arrange(right)),
        if (left != places || right != places) null,
        _Choice(l.tabsGroupEdit, () => _editGroup(g)),
        _Choice(
          l.tabsUngroup,
          () => _m.arrange(ungroup(_m.places, g.id)),
        ),
        null,
        _Choice(
          l.tabsCloseGroup,
          () => requestCloseSessions(context, _m.tabsIn(g.id)),
          danger: true,
        ),
      ]),
    );
  }

  Future<void> _newGroup(OpenSession s) async {
    final names = <String>{for (final g in _m.groups) g.name};
    var n = 1;
    while (names.contains(context.l10n.tabsGroupDefault(n))) {
      n++;
    }
    final made = await showPsDialog<TabGroupChoice>(
      context: context,
      builder: (ctx) => TabGroupDialog(
        title: ctx.l10n.hostNewGroup,
        name: ctx.l10n.tabsGroupDefault(n),
        color: nextGroupColor(<String>[for (final g in _m.groups) g.color]),
      ),
    );
    // The session may have ended while it was asked.
    if (made == null || !_m.sessions.any((o) => o.id == s.id)) return;
    _m.newGroup(s.id, name: made.name, color: made.color);
  }

  Future<void> _editGroup(TabGroup g) async {
    final made = await showPsDialog<TabGroupChoice>(
      context: context,
      builder: (ctx) => TabGroupDialog(
        title: ctx.l10n.tabsGroupEdit,
        name: g.name,
        color: g.color,
      ),
    );
    if (made != null) _m.editGroup(g.id, name: made.name, color: made.color);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final shown = _shown;
    _keys.removeWhere((id, _) => !shown.any((i) => _id(i) == id));
    final spot = _spot;
    return Material(
      color: c.canvas,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: DragTarget<_Dragged>(
            onMove: (d) => _over(d.offset),
            onLeave: (_) {
              _scroller?.stopAutoScroll();
              setState(() => _spot = null);
            },
            onAcceptWithDetails: (d) => _drop(d.data),
            builder: (context, _, _) => SizedBox.expand(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
                child: Row(
                  key: _row,
                  children: <Widget>[
                    // On a phone, the way back to the computers (the tabs are
                    // put away in a session).
                    if (widget.onHome != null)
                      IconButton(
                        tooltip: l.navHosts,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(PsIcons.monitor, size: 20),
                        onPressed: widget.onHome,
                      ),
                    // The list of them, first, as a browser's first tab.
                    _Tab(
                      icon: PsIcons.stack,
                      label: l.navSessions,
                      selected: widget.selectedId == null,
                      onTap: _m.showOverview,
                    ),
                    for (final (n, i) in shown.indexed)
                      _Landing(
                        key: _keys.putIfAbsent(_id(i), GlobalKey.new),
                        before: spot != null && !spot.on && spot.mark == n,
                        after:
                            spot != null &&
                            spot.mark == shown.length &&
                            n == shown.length - 1,
                        child: i.name != null
                            ? _groupName(i.name!, on: spot?.on == true && spot?.mark == n)
                            : _sessionTab(i.tab!),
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

  Widget _sessionTab(OpenSession s) => _draggable(
    data: (tab: s.id, group: null),
    label: s.host.label,
    onHeld: (at) => _tabMenu(s, at),
    child: _Tab(
      icon: _icon(s.kind),
      label: s.host.label,
      selected: s.id == widget.selectedId,
      group: switch (_m.groupOf(s.id)) {
        final g? => tabGroupColor(g.color),
        null => null,
      },
      onTap: () => _m.select(s.id),
      onMenu: (at) => _tabMenu(s, at),
      onClose: () => requestCloseSession(context, s),
    ),
  );

  Widget _groupName(TabGroup g, {required bool on}) => _draggable(
    data: (tab: null, group: g.id),
    label: g.name,
    onHeld: (at) => _groupMenu(g, at),
    child: _GroupName(
      group: g,
      count: _m.tabsIn(g.id).length,
      landing: on,
      onTap: () => _m.editGroup(g.id, collapsed: !g.collapsed),
      onMenu: (at) => _groupMenu(g, at),
    ),
  );
}

class _Choice {
  const _Choice(this.label, this.run, {this.danger = false});
  final String label;
  final VoidCallback run;
  final bool danger;
}

/// Dragged at once with a mouse, and after a long press by touch, where a
/// swipe scrolls the strip: the two are nested, each for its own pointers.
class _TabDraggable extends Draggable<_Dragged> {
  const _TabDraggable({
    required this.touch,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.onDragStarted,
    super.onDragEnd,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy, maxSimultaneousDrags: 1);

  final bool touch;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => touch
      ? (DelayedMultiDragGestureRecognizer(
          supportedDevices: const <PointerDeviceKind>{
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
            PointerDeviceKind.unknown,
          },
        )..onStart = (at) {
            final drag = onStart(at);
            if (drag != null) unawaited(HapticFeedback.selectionClick());
            return drag;
          })
      : (HorizontalMultiDragGestureRecognizer(
          supportedDevices: const <PointerDeviceKind>{PointerDeviceKind.mouse},
        )..onStart = onStart);
}

/// The line a dragged tab would land at.
class _Landing extends StatelessWidget {
  const _Landing({
    required this.before,
    required this.after,
    required this.child,
    super.key,
  });

  final bool before;
  final bool after;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: PsColors.of(context).accent, width: 2);
    return Container(
      foregroundDecoration: BoxDecoration(
        border: Border(
          left: before ? line : BorderSide.none,
          right: after ? line : BorderSide.none,
        ),
      ),
      child: child,
    );
  }
}

/// Opens a tab's menu from every way in: a right click, Shift+F10 or the
/// Menu key, and a screen reader's long press.
class _MenuWays extends StatelessWidget {
  const _MenuWays({required this.onMenu, required this.child, this.onClose});

  final void Function(Offset at)? onMenu;
  final VoidCallback? onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final menu = onMenu;
    void below() {
      final box = context.findRenderObject()! as RenderBox;
      menu!(box.localToGlobal(Offset(0, box.size.height)));
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        if (menu != null) ...<ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): below,
          const SingleActivator(LogicalKeyboardKey.contextMenu): below,
        },
      },
      child: Semantics(
        onLongPress: menu == null ? null : below,
        child: GestureDetector(
          onSecondaryTapUp: menu == null
              ? null
              : (d) => menu(d.globalPosition),
          // Middle click closes, as in every browser.
          onTertiaryTapUp: onClose == null ? null : (_) => onClose!(),
          child: child,
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.group,
    this.onMenu,
    this.onClose,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Its group's color, as a line under it.
  final Color? group;
  final void Function(Offset at)? onMenu;

  /// Its x, and a middle click; the list of sessions has neither.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fg = selected ? c.textPrimary : c.textSecondary;
    return Container(
      // The group's line takes its room from the padding, so tabs in and out
      // of a group sit level.
      padding: EdgeInsets.fromLTRB(2, 5, 2, group == null ? 5 : 2),
      decoration: group == null
          ? null
          : BoxDecoration(
              border: Border(bottom: BorderSide(color: group!, width: 3)),
            ),
      child: _MenuWays(
        onMenu: onMenu,
        onClose: onClose,
        child: Material(
          color: selected ? c.surfaceRaised : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            side: BorderSide(
              color: selected ? c.borderStrong : Colors.transparent,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.only(
                left: Tk.s2,
                right: onClose == null ? Tk.s3 : 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 15, color: selected ? c.accent : fg),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: fg),
                    ),
                  ),
                  if (onClose case final close?)
                    IconButton(
                      tooltip: context.l10n.commonClose,
                      visualDensity: VisualDensity.compact,
                      iconSize: 14,
                      icon: Icon(PsIcons.x, color: fg),
                      onPressed: close,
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

/// A group's name, in its color, before its tabs: a tap puts them away or
/// brings them back. Put away, it says how many there are.
class _GroupName extends StatelessWidget {
  const _GroupName({
    required this.group,
    required this.count,
    required this.landing,
    required this.onTap,
    required this.onMenu,
  });

  final TabGroup group;
  final int count;

  /// A tab dragged here would join it.
  final bool landing;
  final VoidCallback onTap;
  final void Function(Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: tabGroupInk,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s1, vertical: 7),
      child: _MenuWays(
        onMenu: onMenu,
        child: Tooltip(
          message: group.collapsed
              ? l.hostsGroupExpand(group.name)
              : l.hostsGroupCollapse(group.name),
          // By touch, a long press is for dragging and the menu.
          triggerMode: TooltipTriggerMode.manual,
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            expanded: !group.collapsed,
            label: l.tabsGroupCount(group.name, count),
            excludeSemantics: true,
            onTap: onTap,
            child: Material(
              color: tabGroupColor(group.color),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Tk.radiusSm),
                side: landing
                    ? BorderSide(color: c.textPrimary, width: 2)
                    : BorderSide.none,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(Tk.radiusSm),
                focusColor: Colors.black26,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Tk.s2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          group.name,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                      ),
                      if (group.collapsed) ...<Widget>[
                        const SizedBox(width: 6),
                        Text('$count', style: style),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
