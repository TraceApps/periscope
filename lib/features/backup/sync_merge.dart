import 'dart:convert';

import '../hosts/model/host.dart';
import '../keys/key_store.dart';
import '../terminal/snippets.dart';
import 'backup.dart';

/// Three-way merge of a person's connections, for syncing between devices.
///
/// [base] is what this device last synced (what both sides started from),
/// [local] is what is here now and [remote] is what the server has. Each host
/// (and key, and snippet) is judged by itself: what only one side changed
/// goes through, a delete goes through unless the other side edited it, and
/// the same one edited both ways keeps the server's copy with this device's
/// beside it, so nothing is lost.
/// A host edited differently here and on the server since they last agreed.
class HostConflict {
  const HostConflict(this.local, this.remote);
  final Host local;
  final Host remote;
}

/// With a [conflicts] list, a host edited both ways keeps the server's version
/// and is added to the list for someone to decide; without one, this device's
/// version is kept beside the server's.
///
/// After the server's data was restored from a backup, [base] is empty (what
/// this device last synced with isn't what's there): nothing counts as
/// deleted, and a host both sides hold differently is a conflict to review.
/// [removedBefore] are the deletes this device knew of before that: a host
/// only the server has, deleted on purpose after its last edit, stays deleted.
///
/// Hosts gone from the server all at once without word that they were deleted
/// (two or more, and at least half of this device's) are not deleted here:
/// they stay and go back up, and their names are added to [held].
/// [removedHere] are the hosts deleted on this device since the last sync,
/// which go up as deleted on purpose (a host deleted on purpose is never held).
Backup mergeBackups(
  Backup base,
  Backup local,
  Backup remote, {
  required bool withSecrets,
  DateTime? now,
  List<HostConflict>? conflicts,
  bool withSettings = false,
  List<String>? held,
  Set<String> removedHere = const <String>{},
  Map<String, int> removedBefore = const <String, int>{},
}) {
  final hosts = mergeById<Host>(
    {for (final h in base.hosts) h.id: h},
    {for (final h in local.hosts) h.id: h},
    {for (final h in remote.hosts) h.id: h},
    same: (a, b) => _hostKey(a) == _hostKey(b),
    // Keeping the more recent connection time costs nothing and the rest of
    // the host is equal when this is asked.
    pick: (l, r) =>
        (l.lastConnected ?? DateTime(0)).isAfter(r.lastConnected ?? DateTime(0))
        ? l
        : r,
  );
  // Only on the server, and new to this device's base, but deleted here on
  // purpose (since the last sync, or before a restore brought it back): it
  // stays deleted, unless it was edited after that.
  final marks = <String, int>{...removedBefore, ...base.removed};
  final baseIds = <String>{for (final h in base.hosts) h.id};
  final localIds = <String>{for (final h in local.hosts) h.id};
  for (final r in remote.hosts) {
    if (baseIds.contains(r.id) || localIds.contains(r.id)) continue;
    final edited = r.modified?.millisecondsSinceEpoch ?? 0;
    final at = marks[r.id];
    if (removedHere.contains(r.id) || (at != null && at > edited)) {
      hosts.items.remove(r.id);
    }
  }
  // Gone from the server while unedited here, and not said to be deleted.
  final gone = <String>[
    for (final b in base.hosts)
      if (!remote.removed.containsKey(b.id) &&
          !remote.hosts.any((r) => r.id == b.id))
        for (final l in local.hosts)
          if (l.id == b.id && _hostKey(l) == _hostKey(b)) l.id,
  ];
  if (gone.length >= 2 && gone.length * 2 >= local.hosts.length) {
    for (final id in gone) {
      hosts.items[id] = local.hosts.firstWhere((h) => h.id == id);
      hosts.fromLocal.add(id);
      held?.add(hosts.items[id]!.label);
    }
  }
  final snippets = mergeById<Snippet>(
    {for (final s in base.snippets) s.id: s},
    {for (final s in local.snippets) s.id: s},
    {for (final s in remote.snippets) s.id: s},
    same: (a, b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson()),
  );

  // This device's copy of a host both sides edited, beside the server's.
  final merged = <Host>[...hosts.items.values];
  for (final id in hosts.conflicts) {
    final mine = local.hosts.firstWhere((h) => h.id == id);
    if (conflicts != null) {
      conflicts.add(
        HostConflict(mine, remote.hosts.firstWhere((h) => h.id == id)),
      );
      continue;
    }
    merged.add(
      Host.fromJson(<String, Object?>{
        ...mine.toJson(),
        'id': '$id-local-${(now ?? DateTime.now()).millisecondsSinceEpoch}',
        'label': '${mine.label} (this device)',
      }),
    );
  }

  // A device that doesn't sync passwords and keys has none of them to judge:
  // what the server holds goes back up untouched, so the devices that do sync
  // them never read their absence as a deletion.
  var keys = remote.keys;
  var keyPems = remote.keyPems;
  var passwords = _forHosts(remote.passwords, merged);
  var passphrases = _forHosts(remote.passphrases, merged);
  var gateways = _forHosts(remote.gatewayPasswords, merged);
  if (withSecrets) {
    final k = mergeById<SshKey>(
      {for (final k in base.keys) k.id: k},
      {for (final k in local.keys) k.id: k},
      {for (final k in remote.keys) k.id: k},
      same: (a, b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson()),
    );
    keys = k.items.values.toList();
    keyPems = <String, String>{
      for (final e in k.items.keys)
        e:
            ?((k.fromLocal.contains(e)
                ? local.keyPems[e]
                : remote.keyPems[e]) ??
            local.keyPems[e] ??
            remote.keyPems[e]),
    };
    // A host's secrets travel with whichever side's copy of it was chosen
    // (the other's when the chosen one has none).
    Map<String, String> follow(
      Map<String, String> l,
      Map<String, String> r,
    ) => <String, String>{
      for (final id in hosts.items.keys)
        id: ?((hosts.fromLocal.contains(id) ? l[id] : r[id]) ?? l[id] ?? r[id]),
    };
    passwords = follow(local.passwords, remote.passwords);
    passphrases = follow(local.passphrases, remote.passphrases);
    gateways = follow(local.gatewayPasswords, remote.gatewayPasswords);
    // This device's copy of a conflicting host keeps its own secrets too.
    for (final h in merged) {
      final original = h.id.contains('-local-')
          ? h.id.split('-local-').first
          : null;
      if (original == null) continue;
      if (local.passwords[original] != null) {
        passwords = {...passwords, h.id: local.passwords[original]!};
      }
      if (local.passphrases[original] != null) {
        passphrases = {...passphrases, h.id: local.passphrases[original]!};
      }
      if (local.gatewayPasswords[original] != null) {
        gateways = {...gateways, h.id: local.gatewayPasswords[original]!};
      }
    }
  }
  return Backup(
    created: now ?? DateTime.now(),
    hosts: merged,
    keys: keys,
    keyPems: keyPems,
    passwords: passwords,
    passphrases: passphrases,
    gatewayPasswords: gateways,
    knownHosts: {...remote.knownHosts, ...local.knownHosts},
    knownCertificates: {
      ...remote.knownCertificates,
      ...local.knownCertificates,
    },
    snippets: snippets.items.values.toList(),
    // Settings not synced from here pass through as the server has them.
    settings: withSettings
        ? mergeSettings(local.settings, remote.settings)
        : remote.settings,
    removed: removedMarks(<String, int>{
      ...removedBefore,
      ...remote.removed,
    }, <String>{
      for (final id in removedHere)
        if (!merged.any((h) => h.id == id)) id,
    }, now: now),
  );
}

/// How long a host deleted on purpose is remembered as such.
const removedKept = Duration(days: 90);

/// [before] with [ids] added as deleted now, and those older than
/// [removedKept] forgotten.
Map<String, int> removedMarks(
  Map<String, int> before,
  Set<String> ids, {
  DateTime? now,
}) {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final cut = at - removedKept.inMilliseconds;
  return <String, int>{
    for (final e in before.entries)
      if (e.value >= cut) e.key: e.value,
    for (final id in ids) id: at,
  };
}

/// [secrets] (by host id) for the hosts in [hosts] only.
Map<String, String> _forHosts(Map<String, String> secrets, List<Host> hosts) {
  final ids = <String>{for (final h in hosts) h.id};
  return <String, String>{
    for (final e in secrets.entries)
      if (ids.contains(e.key)) e.key: e.value,
  };
}

/// [mine] as it goes to the server from a device that doesn't sync passwords
/// and keys (or settings): what [server] holds of those is carried through
/// unchanged, so other devices keep them. [server] is what this device last
/// synced, which is the server's copy when only this device changed.
///
/// What it says was deleted on purpose is [server]'s marks with [removedHere]
/// (the hosts deleted on this device, gone from [mine]) added: never fewer.
Backup carryThrough(
  Backup mine,
  Backup server, {
  required bool withSecrets,
  required bool withSettings,
  Set<String> removedHere = const <String>{},
  DateTime? now,
}) {
  final removed = removedMarks(server.removed, <String>{
    for (final id in removedHere)
      if (!mine.hosts.any((h) => h.id == id)) id,
  }, now: now);
  return Backup(
    created: mine.created,
    hosts: mine.hosts,
    keys: withSecrets ? mine.keys : server.keys,
    keyPems: withSecrets ? mine.keyPems : server.keyPems,
    passwords: withSecrets
        ? mine.passwords
        : _forHosts(server.passwords, mine.hosts),
    passphrases: withSecrets
        ? mine.passphrases
        : _forHosts(server.passphrases, mine.hosts),
    gatewayPasswords: withSecrets
        ? mine.gatewayPasswords
        : _forHosts(server.gatewayPasswords, mine.hosts),
    knownHosts: mine.knownHosts,
    knownCertificates: mine.knownCertificates,
    settings: withSettings ? mine.settings : server.settings,
    snippets: mine.snippets,
    removed: removed,
  );
}

/// The newer choice of each setting, by the times kept under `_changed`; one
/// never changed (no time) loses to one that was, and this device's wins a tie.
Map<String, Object?> mergeSettings(
  Map<String, Object?>? local,
  Map<String, Object?>? remote,
) {
  if (remote == null) return local ?? <String, Object?>{};
  if (local == null) return remote;
  Map<String, Object?> at(Map<String, Object?> m) =>
      (m['_changed'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
  final lAt = at(local), rAt = at(remote);
  final values = <String, Object?>{};
  final stamps = <String, Object?>{};
  for (final k in <String>{...local.keys, ...remote.keys}) {
    if (k == '_changed') continue;
    final inLocal = local.containsKey(k), inRemote = remote.containsKey(k);
    final l = (lAt[k] as num?)?.toInt() ?? 0;
    final r = (rAt[k] as num?)?.toInt() ?? 0;
    final mine = inLocal && (!inRemote || l >= r);
    values[k] = mine ? local[k] : remote[k];
    stamps[k] = mine ? l : r;
  }
  return <String, Object?>{...values, '_changed': stamps};
}

/// What a host is, for telling edits from none: everything but when it was
/// last connected to, which changes with every connection.
String _hostKey(Host h) {
  final json = Map<String, Object?>.of(h.toJson())
    ..remove('lastConnected')
    ..remove('modified');
  return jsonEncode(json);
}

/// Whether anything worth syncing differs between [a] and [b].
bool differs(
  Backup a,
  Backup b, {
  required bool withSecrets,
  bool withSettings = false,
}) {
  String view(Backup x) => jsonEncode(<String, Object?>{
    'hosts': <Object?>[
      for (final h in [...x.hosts]..sort((p, q) => p.id.compareTo(q.id)))
        jsonDecode(_hostKey(h)),
    ],
    'snippets': <Object?>[
      for (final s in [...x.snippets]..sort((p, q) => p.id.compareTo(q.id)))
        s.toJson(),
    ],
    if (withSettings)
      'settings': <Object?>[
        for (final k in <String>[...?x.settings?.keys]..sort())
          if (k != '_changed') <Object?>[k, x.settings![k]],
      ],
    if (withSecrets) ...<String, Object?>{
      'keys': <Object?>[
        for (final k in [...x.keys]..sort((p, q) => p.id.compareTo(q.id)))
          k.toJson(),
      ],
      'keyPems': Map.fromEntries(
        x.keyPems.entries.toList()..sort((p, q) => p.key.compareTo(q.key)),
      ),
      'passwords': Map.fromEntries(
        x.passwords.entries.toList()..sort((p, q) => p.key.compareTo(q.key)),
      ),
      'passphrases': Map.fromEntries(
        x.passphrases.entries.toList()..sort((p, q) => p.key.compareTo(q.key)),
      ),
      'gateways': Map.fromEntries(
        x.gatewayPasswords.entries.toList()
          ..sort((p, q) => p.key.compareTo(q.key)),
      ),
    },
  });
  return view(a) != view(b);
}

class Merged<T> {
  Merged(this.items, this.fromLocal, this.conflicts);

  /// The result, by id.
  final Map<String, T> items;

  /// Ids whose entry came from this device's side.
  final Set<String> fromLocal;

  /// Ids edited on both sides differently: the server's is in [items].
  final List<String> conflicts;
}

Merged<T> mergeById<T>(
  Map<String, T> base,
  Map<String, T> local,
  Map<String, T> remote, {
  required bool Function(T, T) same,
  T Function(T local, T remote)? pick,
}) {
  final items = <String, T>{};
  final fromLocal = <String>{};
  final conflicts = <String>[];
  void keep(String id, T value, {required bool mine}) {
    items[id] = value;
    if (mine) fromLocal.add(id);
  }

  for (final id in <String>{...base.keys, ...local.keys, ...remote.keys}) {
    final b = base[id], l = local[id], r = remote[id];
    if (l == null && r == null) continue;
    if (b == null) {
      // New on one side, or on both (the same id: one device's import).
      if (l != null && r != null) {
        if (same(l, r)) {
          keep(id, pick?.call(l, r) ?? l, mine: true);
        } else {
          keep(id, r, mine: false);
          conflicts.add(id);
        }
      } else if (l != null) {
        keep(id, l, mine: true);
      } else {
        keep(id, r as T, mine: false);
      }
      continue;
    }
    if (l == null) {
      // Deleted here: gone, unless the server's copy was edited since.
      if (r != null && !same(r, b)) keep(id, r, mine: false);
      continue;
    }
    if (r == null) {
      if (!same(l, b)) keep(id, l, mine: true);
      continue;
    }
    if (same(l, b)) {
      keep(id, r, mine: false);
    } else if (same(l, r)) {
      keep(id, pick?.call(l, r) ?? l, mine: true);
    } else if (same(r, b)) {
      keep(id, l, mine: true);
    } else {
      keep(id, r, mine: false);
      conflicts.add(id);
    }
  }
  return Merged<T>(items, fromLocal, conflicts);
}
