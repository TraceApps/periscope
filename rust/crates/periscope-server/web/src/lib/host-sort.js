// How Computers orders what it lists, as the app's (lib/features/hosts/data/
// host_sort.dart), against the same cases (design/host-sort-cases.json).
// Each machine: { name, favorite, recent, rank, added }. recent: seconds it
// was last used or seen (a big number for one that's on now), null for
// never; rank: 0 online, 1 asleep, 2 not known yet, 3 offline; added: the
// order it came in. Favorites first, then the sort, then by name, then as
// added, so both sides list the same machines in the same order.
const byName = (a, b) => {
  const x = a.name.toLowerCase(), y = b.name.toLowerCase();
  return x < y ? -1 : x > y ? 1 : 0;
};

export function compareMachines(a, b, sort) {
  if (a.favorite !== b.favorite) return a.favorite ? -1 : 1;
  let by = 0;
  if (sort === 'name') by = byName(a, b);
  else if (sort === 'recent') {
    // Never used goes last.
    if (a.recent == null || b.recent == null) by = a.recent == null ? (b.recent == null ? 0 : 1) : -1;
    else by = b.recent - a.recent;
  } else if (sort === 'status') by = a.rank - b.rank;
  else if (sort === 'added') by = a.added - b.added;
  return by || byName(a, b) || a.added - b.added;
}

export const sortMachines = (list, sort) => [...list].sort((a, b) => compareMachines(a, b, sort));
