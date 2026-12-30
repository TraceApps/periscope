/// Where session tabs go: moving them, and keeping them in groups.
///
/// The same rules as the web terminal's (web/src/lib/tab-order.js); both are
/// checked against test/fixtures/tab_order.json. A group's tabs are always
/// side by side.
library;

/// A tab and the group it's in, if any.
typedef TabPlace = ({String id, int? group});

/// The colors a group can have, by their accent preset's name.
const List<String> tabGroupColors = <String>[
  'Blue',
  'Mint',
  'Purple',
  'Orange',
  'Pink',
  'Yellow',
  'Red',
  'Graphite',
];

/// Moves tab [id] to the gap [to] (0 is before the first tab, the count is
/// after the last). Between two tabs of a group it joins it; beside its own
/// group it stays in it, unless it's taken [out]. [into] says which group's
/// edge it was put inside.
List<TabPlace> moveTab(
  List<TabPlace> tabs,
  String id,
  int to, {
  int? into,
  bool out = false,
}) {
  final from = tabs.indexWhere((t) => t.id == id);
  if (from < 0) return tabs;
  final own = tabs[from].group;
  final rest = <TabPlace>[...tabs]..removeAt(from);
  final at = (to > from ? to - 1 : to).clamp(0, rest.length);
  final before = at > 0 ? rest[at - 1].group : null;
  final after = at < rest.length ? rest[at].group : null;
  final alone = own != null && !rest.any((t) => t.group == own);
  final int? group;
  if (before != null && before == after) {
    group = before;
  } else if (out) {
    group = null;
  } else if (into != null && (before == into || after == into)) {
    group = into;
  } else if (own != null && (alone || before == own || after == own)) {
    group = own;
  } else {
    group = null;
  }
  return rest..insert(at, (id: id, group: group));
}

/// Moves a whole group to the gap [to]. It never lands inside another group:
/// it goes past the one it was dropped on.
List<TabPlace> moveGroup(List<TabPlace> tabs, int group, int to) {
  final from = tabs.indexWhere((t) => t.group == group);
  if (from < 0) return tabs;
  final block = tabs.where((t) => t.group == group).toList();
  final rest = tabs.where((t) => t.group != group).toList();
  var at = tabs.take(to).where((t) => t.group != group).length;
  final right = at > from;
  while (at > 0 &&
      at < rest.length &&
      rest[at].group != null &&
      rest[at - 1].group == rest[at].group) {
    at += right ? 1 : -1;
  }
  return rest..insertAll(at, block);
}

/// One step for tab [id], [by] -1 or 1: within its group, out of it at the
/// group's edge, and past a whole group it isn't in.
List<TabPlace> stepTab(List<TabPlace> tabs, String id, int by) {
  final i = tabs.indexWhere((t) => t.id == id);
  if (i < 0) return tabs;
  final own = tabs[i].group;
  if (own != null && tabs.where((t) => t.group == own).length == 1) {
    return stepGroup(tabs, own, by);
  }
  final next = i + by;
  final beside = next >= 0 && next < tabs.length ? tabs[next] : null;
  if (own != null && beside?.group != own) {
    return <TabPlace>[...tabs]..[i] = (id: id, group: null);
  }
  if (beside == null) return tabs;
  if (own == null && beside.group != null) {
    // The group steps past the tab instead: the same thing.
    return stepGroup(tabs, beside.group!, -by);
  }
  return <TabPlace>[...tabs]
    ..[i] = beside
    ..[next] = tabs[i];
}

/// One step for a whole group, past the tab or the group beside it.
List<TabPlace> stepGroup(List<TabPlace> tabs, int group, int by) {
  final first = tabs.indexWhere((t) => t.group == group);
  if (first < 0) return tabs;
  final last = tabs.lastIndexWhere((t) => t.group == group);
  final next = by < 0 ? first - 1 : last + 1;
  if (next < 0 || next >= tabs.length) return tabs;
  final beside = tabs[next].group;
  final far = beside == null
      ? next
      : by < 0
      ? tabs.indexWhere((t) => t.group == beside)
      : tabs.lastIndexWhere((t) => t.group == beside);
  return moveGroup(tabs, group, by < 0 ? far : far + 1);
}

/// Puts tab [id] in [group], after its last tab; a group nobody is in yet
/// starts where the tab is (or beside the group the tab was in).
List<TabPlace> addToGroup(List<TabPlace> tabs, String id, int group) {
  final free = removeFromGroup(tabs, id);
  final from = free.indexWhere((t) => t.id == id);
  if (from < 0) return tabs;
  if (tabs.any((t) => t.id == id && t.group == group)) return tabs;
  final rest = <TabPlace>[...free]..removeAt(from);
  final last = rest.lastIndexWhere((t) => t.group == group);
  return rest..insert(last < 0 ? from : last + 1, (id: id, group: group));
}

/// Takes tab [id] out of its group, to just after it.
List<TabPlace> removeFromGroup(List<TabPlace> tabs, String id) {
  final from = tabs.indexWhere((t) => t.id == id);
  if (from < 0 || tabs[from].group == null) return tabs;
  final own = tabs[from].group;
  final rest = <TabPlace>[...tabs]..removeAt(from);
  final last = rest.lastIndexWhere((t) => t.group == own);
  return rest..insert(last < 0 ? from : last + 1, (id: id, group: null));
}

/// The group goes, its tabs stay.
List<TabPlace> ungroup(List<TabPlace> tabs, int group) => <TabPlace>[
  for (final t in tabs) t.group == group ? (id: t.id, group: null) : t,
];

/// The first color no open group has.
String nextGroupColor(Iterable<String> used) => tabGroupColors.firstWhere(
  (c) => !used.contains(c),
  orElse: () => tabGroupColors[used.length % tabGroupColors.length],
);

/// One thing on the strip a drag can land by: a group's name ([tab] null)
/// or a tab. [index] is the gap before it, [first] whether it's the first of
/// its group on show.
typedef StripItem = ({
  double start,
  double end,
  int index,
  int? group,
  bool name,
  bool collapsed,
  bool first,
});

/// Where a drag at [x] would land: the gap [index], the group whose edge
/// it's inside or [out] of; [mark] is the item the line is drawn before (the
/// count: after the last), or [on] it, for a closed group's name.
typedef DropSpot = ({int index, int? into, bool out, int mark, bool on});

DropSpot dropSpot(List<StripItem> items, int count, double x) {
  for (final (i, it) in items.indexed) {
    if (it.name) {
      final width = it.end - it.start;
      final edge = it.start + width * (it.collapsed ? 0.3 : 0.5);
      if (x < edge) {
        return (index: it.index, into: null, out: true, mark: i, on: false);
      }
      if (it.collapsed && x < it.end) {
        return (index: count, into: it.group, out: false, mark: i, on: true);
      }
    } else if (x < (it.start + it.end) / 2) {
      return (
        index: it.index,
        into: it.first ? it.group : null,
        out: false,
        mark: i,
        on: false,
      );
    }
  }
  return (index: count, into: null, out: false, mark: items.length, on: false);
}
