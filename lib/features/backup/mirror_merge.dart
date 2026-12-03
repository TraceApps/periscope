import 'dart:convert';
import 'dart:io';

import 'host_mirror.dart';

/// Who a value came from.
enum Side { device, web }

/// One thing the mirror did that someone may want to know about, kept in a
/// short history (see [MirrorLog]).
class MirrorNote {
  const MirrorNote({
    required this.at,
    required this.kind,
    required this.hostId,
    required this.host,
    this.fields = const <String>[],
    this.field,
    this.kept,
    this.keptValue,
    this.otherValue,
    this.keptAt = 0,
    this.otherAt = 0,
    this.undone = false,
  });

  /// `in` and `out` (fields changed on the web console, or here), `clash` (the
  /// same field changed in both places; [kept] says which won), `added` (a host that
  /// appeared on the [kept] side), `removed` (one the [kept] side deleted),
  /// `kept` (a host deleted on one side but edited on the [kept] one, so it stays).
  final DateTime at;
  final String kind;
  final String hostId;
  final String host;

  /// For `in` and `out`: what changed.
  final List<String> fields;

  /// For `clash`: the field, the side that won, what each held and when each
  /// was edited (Unix seconds, 0 if not known).
  final String? field;
  final Side? kept;
  final Object? keptValue;
  final Object? otherValue;
  final int keptAt;
  final int otherAt;

  /// A clash someone has since turned around.
  final bool undone;

  /// Why the winner won: its edit is the newer, or the two can't be told
  /// apart and the web console, as the one copy every device shares, wins.
  bool get byTime => keptAt > otherAt && otherAt > 0;

  MirrorNote asUndone() => MirrorNote(
    at: at,
    kind: kind,
    hostId: hostId,
    host: host,
    fields: fields,
    field: field,
    kept: kept,
    keptValue: keptValue,
    otherValue: otherValue,
    keptAt: keptAt,
    otherAt: otherAt,
    undone: true,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'at': at.toUtc().toIso8601String(),
    'kind': kind,
    'hostId': hostId,
    'host': host,
    if (fields.isNotEmpty) 'fields': fields,
    'field': ?field,
    'kept': ?kept?.name,
    if (kind == 'clash') ...<String, Object?>{
      'keptValue': keptValue,
      'otherValue': otherValue,
      'keptAt': keptAt,
      'otherAt': otherAt,
    },
    if (undone) 'undone': true,
  };

  static MirrorNote? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}')?.toLocal();
    if (at == null || j['kind'] is! String) return null;
    return MirrorNote(
      at: at,
      kind: j['kind']! as String,
      hostId: '${j['hostId']}',
      host: '${j['host']}',
      fields: <String>[
        for (final f in (j['fields'] as List?) ?? const <Object?>[]) '$f',
      ],
      field: j['field'] as String?,
      kept: Side.values.where((s) => s.name == j['kept']).firstOrNull,
      keptValue: j['keptValue'],
      otherValue: j['otherValue'],
      keptAt: (j['keptAt'] as num?)?.toInt() ?? 0,
      otherAt: (j['otherAt'] as num?)?.toInt() ?? 0,
      undone: j['undone'] == true,
    );
  }
}

/// The last things the mirror did, newest first, in a file beside its base.
class MirrorLog {
  const MirrorLog(this.file);
  final File file;

  static const keep = 100;

  List<MirrorNote> read() {
    try {
      if (!file.existsSync()) return const <MirrorNote>[];
      return <MirrorNote>[
        for (final j in jsonDecode(file.readAsStringSync()) as List)
          ?MirrorNote.fromJson(j),
      ];
    } on Object {
      return const <MirrorNote>[];
    }
  }

  Future<void> add(List<MirrorNote> notes) async {
    if (notes.isEmpty) return;
    await _write(<MirrorNote>[...notes.reversed, ...read()]);
  }

  /// Replaces [old] with [now] (a clash turned around).
  Future<void> replace(MirrorNote old, MirrorNote now) async {
    await _write(<MirrorNote>[
      for (final n in read())
        if (n.at == old.at && n.hostId == old.hostId && n.field == old.field)
          now
        else
          n,
    ]);
  }

  Future<void> clear() async {
    if (file.existsSync()) await file.delete();
  }

  Future<void> _write(List<MirrorNote> notes) async {
    await file.writeAsString(
      jsonEncode(<Object?>[for (final n in notes.take(keep)) n.toJson()]),
    );
  }
}

/// What the merge decided.
class MirrorMerge {
  const MirrorMerge(this.hosts, this.notes);
  final Map<String, MirrorHost> hosts;

  /// What changed on each side and which edit won a clash, by host id.
  final List<MirrorNote> notes;
}

/// The fields a mirrored host is judged by, one by one: its name, where it is,
/// and each option the two sides keep.
Map<String, Object?> fieldsOf(MirrorHost h) => <String, Object?>{
  'label': h.label,
  'protocol': h.protocol,
  'address': h.address,
  'port': h.port,
  'username': h.username,
  'group': h.group,
  'auth': h.auth,
  for (final e in h.options.entries)
    if (e.key != 'os') e.key: e.value,
};

/// [h] with [field] set to [value] (null clears an option).
MirrorHost withField(MirrorHost h, String field, Object? value) {
  switch (field) {
    case 'label':
      return h.copy(label: '$value');
    case 'protocol':
      return h.copy(protocol: '$value');
    case 'address':
      return h.copy(address: '$value');
    case 'port':
      return h.copy(port: (value as num?)?.toInt() ?? h.port);
    case 'username':
      return h.copy(username: '${value ?? ''}');
    case 'group':
      return h.copy(group: '${value ?? ''}');
    case 'auth':
      return h.copy(auth: '${value ?? 'auto'}');
  }
  return h.withOptions(<String, Object?>{
    for (final e in h.options.entries)
      if (e.key != field) e.key: e.value,
    field: ?value,
  });
}

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

/// Merges this device's hosts with the web console's, against what they
/// last agreed on ([base]), field by field.
///
/// A field only one side changed goes through, so a name changed here and
/// notes changed there both stay. A host deleted on one side is deleted, unless
/// the other edited it. Only when the same field was changed in both places
/// is there a winner: the newer edit of the host (each side knows when it
/// last edited it), or the web console's when that can't be told, since it is the
/// one copy every device shares. The loser is noted with both values, so
/// nothing is lost and it can be turned around.
///
/// [guard] holds back many hosts gone from the web at once (see below). It's
/// for a server that doesn't say its data epoch: one that does says a restore
/// by a new epoch (and the base is then set aside), so a bulk delete on the
/// web console is a delete.
MirrorMerge mergeMirror(
  Map<String, MirrorHost> base,
  Map<String, MirrorHost> local,
  Map<String, MirrorHost> remote, {
  DateTime? now,
  bool guard = true,
}) {
  final at = now ?? DateTime.now();
  final out = <String, MirrorHost>{};
  final notes = <MirrorNote>[];
  final goneFromWeb = <String>[];
  for (final id in <String>{...base.keys, ...local.keys, ...remote.keys}) {
    final b = base[id], l = local[id], r = remote[id];
    if (l == null && r == null) continue;
    if (l == null || r == null) {
      // On one side only: new there, or deleted on the other (which wins
      // only if this side hasn't edited it since they agreed).
      final onDevice = l != null;
      final h = (l ?? r)!;
      final edited = b != null && !h.sameAs(b);
      void note(String kind, Side side) => notes.add(
        MirrorNote(at: at, kind: kind, hostId: id, host: h.label, kept: side),
      );
      final here = onDevice ? Side.device : Side.web;
      if (b == null) {
        out[id] = h;
        note('added', here);
      } else if (edited) {
        out[id] = h;
        note('kept', here);
      } else if (onDevice) {
        // Gone from the web console while unedited here: held for the check below.
        goneFromWeb.add(id);
      } else {
        // Deleted here while unedited on the web: the web console's copy goes.
        note('removed', Side.device);
      }
      continue;
    }
    final mine = l, theirs = r;
    if (mine.sameAs(theirs)) {
      out[id] = mine;
      continue;
    }
    final bf = b == null ? const <String, Object?>{} : fieldsOf(b);
    final lf = fieldsOf(mine), rf = fieldsOf(theirs);
    var merged = theirs;
    final cameIn = <String>[], wentOut = <String>[];
    for (final f in <String>{...lf.keys, ...rf.keys}) {
      final bv = bf[f], lv = lf[f], rv = rf[f];
      if (_same(lv, rv)) continue;
      final here = b != null && _same(lv, bv);
      final there = b != null && _same(rv, bv);
      if (here) {
        // Changed on the web: it comes in (merged already starts there).
        cameIn.add(f);
      } else if (there) {
        merged = withField(merged, f, lv);
        wentOut.add(f);
      } else {
        // Changed in both places.
        final deviceNewer = mine.modified > theirs.modified;
        if (deviceNewer) merged = withField(merged, f, lv);
        notes.add(
          MirrorNote(
            at: at,
            kind: 'clash',
            hostId: id,
            host: mine.label,
            field: f,
            kept: deviceNewer ? Side.device : Side.web,
            keptValue: deviceNewer ? lv : rv,
            otherValue: deviceNewer ? rv : lv,
            keptAt: deviceNewer ? mine.modified : theirs.modified,
            otherAt: deviceNewer ? theirs.modified : mine.modified,
          ),
        );
      }
    }
    final newest = mine.modified > theirs.modified
        ? mine.modified
        : theirs.modified;
    out[id] = merged.copy(modified: newest);
    if (cameIn.isNotEmpty) {
      notes.add(
        MirrorNote(
          at: at,
          kind: 'in',
          hostId: id,
          host: merged.label,
          fields: cameIn,
        ),
      );
    }
    if (wentOut.isNotEmpty) {
      notes.add(
        MirrorNote(
          at: at,
          kind: 'out',
          hostId: id,
          host: merged.label,
          fields: wentOut,
        ),
      );
    }
  }
  // Many hosts gone from the web console at once is a server that was reset or
  // restored from an older backup, not that many deletions: they stay here (and
  // go back up to it), and it's said. A few really are deleted there.
  final flood =
      guard &&
      goneFromWeb.length >= 2 &&
      goneFromWeb.length * 2 >= local.length;
  if (flood) {
    for (final id in goneFromWeb) {
      out[id] = local[id]!;
    }
    notes.add(
      MirrorNote(
        at: at,
        kind: 'blocked',
        hostId: '',
        host: '',
        fields: <String>[for (final id in goneFromWeb) local[id]!.label],
      ),
    );
  } else {
    for (final id in goneFromWeb) {
      notes.add(
        MirrorNote(
          at: at,
          kind: 'removed',
          hostId: id,
          host: local[id]!.label,
          kept: Side.web,
        ),
      );
    }
  }
  return MirrorMerge(out, notes);
}
