// Where session tabs go: moving them, and keeping them in groups. The same
// rules as the app's (lib/features/sessions/tab_order.dart); both are checked
// against test/fixtures/tab_order.json. A tab is { id, group } (group null
// for none), and a group's tabs are always side by side.

/** The colors a group can have, by their accent preset's name. */
export const TAB_GROUP_COLORS = ['Blue', 'Mint', 'Purple', 'Orange', 'Pink', 'Yellow', 'Red', 'Graphite'];

const firstOf = (tabs, group) => tabs.findIndex((t) => t.group === group);
const lastOf = (tabs, group) => tabs.findLastIndex((t) => t.group === group);
const without = (tabs, at) => tabs.filter((_, i) => i !== at);

/** Moves tab [id] to the gap [to] (0 is before the first tab, the count is
 *  after the last). Between two tabs of a group it joins it; beside its own
 *  group it stays in it, unless it's taken [out]. [into] says which group's
 *  edge it was put inside. */
export function moveTab(tabs, id, to, { into = null, out = false } = {}) {
  const from = tabs.findIndex((t) => t.id === id);
  if (from < 0) return tabs;
  const own = tabs[from].group;
  const rest = without(tabs, from);
  const at = Math.min(Math.max(to > from ? to - 1 : to, 0), rest.length);
  const before = rest[at - 1]?.group ?? null;
  const after = rest[at]?.group ?? null;
  const alone = own !== null && !rest.some((t) => t.group === own);
  let group = null;
  if (before !== null && before === after) group = before;
  else if (out) group = null;
  else if (into !== null && (before === into || after === into)) group = into;
  else if (own !== null && (alone || before === own || after === own)) group = own;
  return rest.toSpliced(at, 0, { id, group });
}

/** Moves a whole group to the gap [to]. It never lands inside another group:
 *  it goes past the one it was dropped on. */
export function moveGroup(tabs, group, to) {
  const from = firstOf(tabs, group);
  if (from < 0) return tabs;
  const block = tabs.filter((t) => t.group === group);
  const rest = tabs.filter((t) => t.group !== group);
  let at = tabs.slice(0, to).filter((t) => t.group !== group).length;
  const right = at > from;
  while (at > 0 && at < rest.length && rest[at].group !== null && rest[at - 1].group === rest[at].group) at += right ? 1 : -1;
  return rest.toSpliced(at, 0, ...block);
}

/** One step for tab [id], [by] -1 or 1: within its group, out of it at the
 *  group's edge, and past a whole group it isn't in. */
export function stepTab(tabs, id, by) {
  const i = tabs.findIndex((t) => t.id === id);
  if (i < 0) return tabs;
  const own = tabs[i].group;
  if (own !== null && tabs.filter((t) => t.group === own).length === 1) return stepGroup(tabs, own, by);
  const beside = tabs[i + by];
  if (own !== null && beside?.group !== own) return tabs.with(i, { id, group: null });
  if (!beside) return tabs;
  // The group steps past the tab instead: the same thing.
  if (own === null && beside.group !== null) return stepGroup(tabs, beside.group, -by);
  return tabs.with(i, beside).with(i + by, tabs[i]);
}

/** One step for a whole group, past the tab or the group beside it. */
export function stepGroup(tabs, group, by) {
  const first = firstOf(tabs, group);
  if (first < 0) return tabs;
  const next = by < 0 ? first - 1 : lastOf(tabs, group) + 1;
  if (next < 0 || next >= tabs.length) return tabs;
  const beside = tabs[next].group;
  const far = beside === null ? next : by < 0 ? firstOf(tabs, beside) : lastOf(tabs, beside);
  return moveGroup(tabs, group, by < 0 ? far : far + 1);
}

/** Puts tab [id] in [group], after its last tab; a group nobody is in yet
 *  starts where the tab is (or beside the group the tab was in). */
export function addToGroup(tabs, id, group) {
  const free = removeFromGroup(tabs, id);
  const from = free.findIndex((t) => t.id === id);
  if (from < 0 || tabs.some((t) => t.id === id && t.group === group)) return tabs;
  const rest = without(free, from);
  const last = lastOf(rest, group);
  return rest.toSpliced(last < 0 ? from : last + 1, 0, { id, group });
}

/** Takes tab [id] out of its group, to just after it. */
export function removeFromGroup(tabs, id) {
  const from = tabs.findIndex((t) => t.id === id);
  if (from < 0 || tabs[from].group === null) return tabs;
  const own = tabs[from].group;
  const rest = without(tabs, from);
  const last = lastOf(rest, own);
  return rest.toSpliced(last < 0 ? from : last + 1, 0, { id, group: null });
}

/** The group goes, its tabs stay. */
export const ungroup = (tabs, group) => tabs.map((t) => (t.group === group ? { id: t.id, group: null } : t));

/** The first color no open group has. */
export const nextGroupColor = (used) => TAB_GROUP_COLORS.find((c) => !used.includes(c)) ?? TAB_GROUP_COLORS[used.length % TAB_GROUP_COLORS.length];

/** Where a drag at [x] would land. [items] are what's on the strip, in order:
 *  { start, end, index, group, name, collapsed, first }, a group's name or a
 *  tab, index the gap before it, first whether it's the first of its group on
 *  show. Answers the gap index, the group whose edge it's inside (into) or
 *  out of, and mark, the item the line is drawn before (the count: after the
 *  last), or on it, for a closed group's name. */
export function dropSpot(items, count, x) {
  for (const [i, it] of items.entries()) {
    if (it.name) {
      const edge = it.start + (it.end - it.start) * (it.collapsed ? 0.3 : 0.5);
      if (x < edge) return { index: it.index, into: null, out: true, mark: i, on: false };
      if (it.collapsed && x < it.end) return { index: count, into: it.group, out: false, mark: i, on: true };
    } else if (x < (it.start + it.end) / 2) {
      return { index: it.index, into: it.first ? it.group : null, out: false, mark: i, on: false };
    }
  }
  return { index: count, into: null, out: false, mark: items.length, on: false };
}
