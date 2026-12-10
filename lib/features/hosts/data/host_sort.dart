/// How Computers orders what it lists, as the web console's
/// (web/src/lib/host-sort.js), against the same cases
/// (design/host-sort-cases.json). Favorites first, then the sort, then by
/// name, then as added, so both sides list the same machines in the same
/// order.
library;

import '../../../core/settings/settings_store.dart';

/// What the order is decided on, for a computer and a saved host alike.
class SortKey {
  const SortKey({
    required this.name,
    required this.added,
    this.favorite = false,
    this.recent,
    this.rank = 2,
  });

  final String name;
  final bool favorite;

  /// Seconds since 1970 it was last used or seen (a big number for one
  /// that's on now); null for never.
  final int? recent;

  /// 0 online, 1 asleep, 2 not known yet, 3 offline.
  final int rank;

  /// The order it came in.
  final int added;
}

int _byName(SortKey a, SortKey b) =>
    a.name.toLowerCase().compareTo(b.name.toLowerCase());

int compareMachines(SortKey a, SortKey b, HostSort sort) {
  if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
  final by = switch (sort) {
    HostSort.name => _byName(a, b),
    // Never used goes last.
    HostSort.recent => switch ((a.recent, b.recent)) {
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
      (final x?, final y?) => y.compareTo(x),
    },
    HostSort.status => a.rank.compareTo(b.rank),
    HostSort.added => a.added.compareTo(b.added),
  };
  if (by != 0) return by;
  final name = _byName(a, b);
  return name != 0 ? name : a.added.compareTo(b.added);
}
