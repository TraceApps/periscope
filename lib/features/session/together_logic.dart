// Together (several people on one computer): who's who, what each may do,
// the faces in the bar, and what's said as things happen among them. The
// same cases as the browser viewer's <together-logic> block
// (design/together-cases.json, test/together_logic_test.dart,
// web/tests/together.test.mjs). The agent decides (it drops what isn't
// someone's to do); this only shows it. The agent's lines: "W {people}",
// "U id x y" / "U id", "G {what happened}".

import 'dart:convert';

/// Someone on the computer, as the agent says it (wire::Person).
class TogetherPerson {
  const TogetherPerson({
    required this.id,
    required this.name,
    this.device,
    this.color = '#5fb4ff',
    this.control = false,
    this.guest = false,
    this.manage = false,
    this.active = false,
  });

  factory TogetherPerson.fromJson(Map<String, Object?> j) => TogetherPerson(
    id: (j['id'] as num?)?.toInt() ?? 0,
    name: j['name'] as String? ?? '',
    device: j['device'] as String?,
    color: j['color'] as String? ?? '#5fb4ff',
    control: j['control'] == true,
    guest: j['guest'] == true,
    manage: j['manage'] == true,
    active: j['active'] == true,
  );

  final int id;
  final String name;
  final String? device;

  /// Their color, "#rrggbb" (the one they draw in).
  final String color;

  /// They may control the computer (not a guest, nor a View Only share).
  final bool control;
  final bool guest;

  /// The computer's owner or an admin.
  final bool manage;

  /// Moving the mouse or typing right now (the green dot).
  final bool active;
}

/// Everyone on the computer, as this viewer is told it ("W").
class TogetherPeople {
  const TogetherPeople({
    required this.you,
    required this.control,
    required this.manage,
    required this.people,
    this.asks = const <int>[],
    this.shown,
    this.help = false,
  });

  factory TogetherPeople.fromJson(Map<String, Object?> j) => TogetherPeople(
    you: (j['you'] as num?)?.toInt() ?? 0,
    control: (j['control'] as num?)?.toInt(),
    manage: j['manage'] == true,
    people: <TogetherPerson>[
      for (final p in (j['people'] as List?) ?? const <Object?>[])
        if (p is Map) TogetherPerson.fromJson(p.cast<String, Object?>()),
    ],
    asks: <int>[
      for (final a in (j['asks'] as List?) ?? const <Object?>[])
        if (a is num) a.toInt(),
    ],
    shown: (j['shown'] as num?)?.toInt(),
    help: j['help'] == true,
  );

  final int you;
  final int? control;
  final bool manage;
  final List<TogetherPerson> people;
  final List<int> asks;
  final int? shown;

  /// A help session (Get Help on a computer): whoever's in control may hand
  /// it over to another helper, and leave.
  final bool help;

  TogetherPerson? byId(int? id) {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Something among the people on the computer ("G").
class TogetherGoings {
  const TogetherGoings({
    required this.e,
    this.id,
    this.who = '',
    this.by,
    this.what,
  });

  factory TogetherGoings.fromJson(Map<String, Object?> j) => TogetherGoings(
    e: j['e'] as String? ?? '',
    id: (j['id'] as num?)?.toInt(),
    who: j['who'] as String? ?? '',
    by: j['by'] as String?,
    what: j['what'] as String?,
  );

  final String e;
  final int? id;
  final String who;
  final String? by;
  final String? what;
}

/// One of the agent's lines, read: people, a pointer, or what happened.
sealed class TogetherLine {}

class TogetherPeopleLine extends TogetherLine {
  TogetherPeopleLine(this.people);
  final TogetherPeople people;
}

class TogetherPointerLine extends TogetherLine {
  TogetherPointerLine(this.id, this.at);
  final int id;

  /// Where (fractions of the picture), or null: their pointer went.
  final (double, double)? at;
}

class TogetherGoingsLine extends TogetherLine {
  TogetherGoingsLine(this.g);
  final TogetherGoings g;
}

TogetherLine? togetherParse(String line) {
  Map<String, Object?>? json(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map ? v.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  if (line.startsWith('W ')) {
    final p = json(line.substring(2));
    if (p == null || p['people'] is! List) return null;
    return TogetherPeopleLine(TogetherPeople.fromJson(p));
  }
  if (line.startsWith('U ')) {
    final parts = line.substring(2).split(' ');
    if (!RegExp(r'^\d+$').hasMatch(parts[0])) return null;
    final id = int.parse(parts[0]);
    if (parts.length < 2) return TogetherPointerLine(id, null);
    final x = double.tryParse(parts[1]);
    final y = parts.length > 2 ? double.tryParse(parts[2]) : null;
    if (x == null || y == null || !x.isFinite || !y.isFinite) return null;
    return TogetherPointerLine(id, (x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)));
  }
  if (line.startsWith('G ')) {
    final g = json(line.substring(2));
    return g != null && g['e'] is String
        ? TogetherGoingsLine(TogetherGoings.fromJson(g))
        : null;
  }
  return null;
}

/// One letter for a face: the first of the name ("G" for a nameless one).
String togetherInitial(String name) {
  final n = name.trim();
  return n.isEmpty ? 'G' : String.fromCharCodes(n.runes.take(1)).toUpperCase();
}

class TogetherFace {
  const TogetherFace({
    required this.id,
    required this.initial,
    required this.color,
    required this.you,
    required this.control,
    required this.active,
  });

  final int id;
  final String initial;
  final String color;
  final bool you;
  final bool control;
  final bool active;
}

/// The faces in the bar: whoever's in control first, then the rest in the
/// order they came (this viewer among them); three at most, and how many
/// more. None while one person is on.
({List<TogetherFace> faces, int more, int count}) togetherFaces(
  TogetherPeople? p,
) {
  if (p == null || p.people.length < 2) {
    return (faces: const <TogetherFace>[], more: 0, count: p?.people.length ?? 0);
  }
  final sorted = <TogetherPerson>[
    ...p.people.where((x) => x.id == p.control),
    ...p.people.where((x) => x.id != p.control),
  ];
  return (
    faces: <TogetherFace>[
      for (final x in sorted.take(3))
        TogetherFace(
          id: x.id,
          initial: togetherInitial(x.name),
          color: x.color,
          you: x.id == p.you,
          control: x.id == p.control,
          active: x.active,
        ),
    ],
    more: sorted.length > 3 ? sorted.length - 3 : 0,
    count: sorted.length,
  );
}

/// This viewer: 'control', 'watching' (someone else in control, or
/// nobody) or 'alone' (the only one on, or an agent from before Together),
/// and who's in control.
({String state, String? controller, int count}) togetherBar(
  TogetherPeople? p,
) {
  if (p == null || p.people.length < 2) {
    return (state: 'alone', controller: null, count: p?.people.length ?? 0);
  }
  return (
    state: p.control == p.you ? 'control' : 'watching',
    controller: p.byId(p.control)?.name,
    count: p.people.length,
  );
}

/// Why this viewer's input doesn't reach the computer, while watching: an
/// ARB key and its words.
({String key, Map<String, String> args})? togetherWatchingWhy(
  TogetherPeople? p,
) {
  final b = togetherBar(p);
  if (b.state != 'watching') return null;
  return b.controller != null
      ? (key: 'togetherWatchingWhy', args: <String, String>{'name': b.controller!})
      : (key: 'togetherWatchingNobody', args: const <String, String>{});
}

/// A row of the people sheet.
class TogetherRow {
  const TogetherRow({
    required this.person,
    required this.label,
    required this.actions,
  });

  final TogetherPerson person;

  /// 'you', 'control' or 'watching'.
  final String label;

  /// What this viewer may do there: 'ask', 'asked', 'take', 'release',
  /// 'give', 'remove' (the agent's rules, together.rs Room::may).
  final List<String> actions;
}

/// The sheet's rows: whoever's in control first, then this viewer, then the
/// rest in the order they came.
List<TogetherRow> togetherRows(TogetherPeople? p) {
  if (p == null) return const <TogetherRow>[];
  int rank(TogetherPerson x) =>
      x.id == p.control ? 0 : (x.id == p.you ? 1 : 2);
  final sorted = <TogetherPerson>[...p.people];
  // A stable sort: the order they came within each rank.
  final order = <int, int>{for (var i = 0; i < sorted.length; i++) sorted[i].id: i};
  sorted.sort((a, b) {
    final r = rank(a) - rank(b);
    return r != 0 ? r : order[a.id]! - order[b.id]!;
  });
  final iControl = p.control == p.you;
  return <TogetherRow>[
    for (final x in sorted)
      TogetherRow(
        person: x,
        label: x.id == p.you ? 'you' : (x.id == p.control ? 'control' : 'watching'),
        actions: <String>[
          if (x.id == p.you) ...<String>[
            if (iControl && p.people.length > 1) 'release',
            if (!iControl && x.control)
              p.control == null || p.manage
                  ? 'take'
                  : (p.asks.contains(p.you) ? 'asked' : 'ask'),
          ] else ...<String>[
            if ((iControl || p.manage) && x.control && x.id != p.control) 'give',
            if (p.help && iControl && x.control) 'hand',
            if ((iControl || p.manage) && (!x.manage || p.manage)) 'remove',
          ],
        ],
      ),
  ];
}

/// Who asked for control that the one in control is to answer now: the
/// oldest ask still waiting.
({int id, String name})? togetherAsking(TogetherPeople? p) {
  if (p == null || p.control != p.you) return null;
  for (final id in p.asks) {
    final x = p.byId(id);
    if (x != null) return (id: id, name: x.name);
  }
  return null;
}

/// What's said as something happens ([g]), to this viewer ([you]) with
/// [was] in control before it: an ARB key and its words, or null.
({String key, Map<String, String> args})? togetherNotice(
  TogetherGoings g,
  int you,
  int? was,
) {
  final who = g.who;
  final by = g.by ?? '';
  ({String key, Map<String, String> args}) n(String key, [Map<String, String> args = const <String, String>{}]) =>
      (key: key, args: args);
  return switch (g.e) {
    'joined' => n('togetherJoined', <String, String>{'who': who}),
    'left' => n('togetherLeft', <String, String>{'who': who}),
    'nobody' => n('togetherLeftNobody', <String, String>{'who': who}),
    'given' when g.id == you => n('togetherGivenYou', <String, String>{'by': by}),
    'given' when was == you => n('togetherGivenAway', <String, String>{'who': who}),
    'given' => n('togetherGiven', <String, String>{'by': by, 'who': who}),
    'taken' when g.id == you => n('togetherTakenYou'),
    'taken' when was == you => n('togetherTakenFromYou', <String, String>{'who': who}),
    'taken' => n('togetherTaken', <String, String>{'who': who}),
    'released' when g.id == you => n('togetherReleasedYou'),
    'released' => n('togetherReleased', <String, String>{'who': who}),
    'declined' => n('togetherDeclined', <String, String>{'by': who}),
    'unanswered' => n('togetherUnanswered'),
    'removed' => n('togetherRemoved', <String, String>{'by': by, 'who': who}),
    'handed' => g.id == you
        ? n('togetherHandedYou', <String, String>{'by': by})
        : n('togetherHanded', <String, String>{'by': by, 'who': who}),
    'local' => n(
      g.what == 'keyboard' ? 'togetherLocalKeyboard' : 'togetherLocalMouse',
      <String, String>{'who': who},
    ),
    _ => null,
  };
}

/// A notice waiting to be said, and when it came (ms).
class TogetherPending {
  const TogetherPending(this.key, this.args, this.at);
  final String key;
  final Map<String, String> args;
  final int at;
}

/// Notices close together ([togetherGroupMs]) are said once: those who
/// joined (or left) in one line, and the rest as they come, the newest of
/// each kind. [names] words several names as one (see [togetherNames]).
const int togetherGroupMs = 2000;

List<({String key, Map<String, String> args})> togetherGroup(
  List<TogetherPending> pending, {
  String Function(List<String> names)? names,
}) {
  final join = names ?? togetherNames;
  final out = <({String key, Map<String, String> args, int at, List<String> names})>[];
  for (final n in pending) {
    final last = out.isEmpty ? null : out.last;
    final close = last != null && last.key == n.key && n.at - last.at <= togetherGroupMs;
    if (close && (n.key == 'togetherJoined' || n.key == 'togetherLeft')) {
      out[out.length - 1] = (key: last.key, args: last.args, at: n.at, names: <String>[...last.names, n.args['who'] ?? '']);
    } else if (close) {
      out[out.length - 1] = (key: n.key, args: n.args, at: n.at, names: <String>[n.args['who'] ?? '']);
    } else {
      out.add((key: n.key, args: n.args, at: n.at, names: <String>[n.args['who'] ?? '']));
    }
  }
  return <({String key, Map<String, String> args})>[
    for (final n in out)
      (
        key: n.key,
        args: n.names.length > 1
            ? <String, String>{...n.args, 'who': join(n.names)}
            : n.args,
      ),
  ];
}

/// How long a notice is kept to be grouped with the next: notices
/// [togetherGroupMs] apart chain ("Jodie, Guest and 1 more joined"), for
/// this long at most.
const int togetherKeepMs = togetherGroupMs * 4;

/// What's said now, as notices come ([pending], the newest last, [now] in
/// ms): the newest grouped with those just before it. Drops from [pending]
/// what's older than [togetherKeepMs]; null when nothing's left.
({String key, Map<String, String> args})? togetherSay(
  List<TogetherPending> pending,
  int now, {
  String Function(List<String> names)? names,
}) {
  pending.removeWhere((n) => now - n.at > togetherKeepMs);
  if (pending.isEmpty) return null;
  return togetherGroup(pending, names: names).last;
}

/// Several names as one: "Sam and Jodie", "Sam, Jodie and 2 more" (in
/// [two] and [many], the ARB's togetherNamesTwo and togetherNamesMany).
String togetherNames(
  List<String> names, {
  String Function(String a, String b)? two,
  String Function(String a, String b, int n)? many,
}) {
  if (names.length < 2) return names.isEmpty ? '' : names.first;
  if (names.length == 2) {
    return (two ?? (a, b) => '$a and $b')(names[0], names[1]);
  }
  return (many ?? (a, b, n) => '$a, $b and $n more')(
    names[0],
    names[1],
    names.length - 2,
  );
}

/// How far a still pointer has faded (the agent's stage/pointers.rs too):
/// 1 while it moved in the last 5 s, then gone over 0.4 s.
const int togetherStillMs = 5000;
const int togetherFadeMs = 400;

double togetherPointerAlpha(int at, int now) {
  final still = now - at;
  if (still <= togetherStillMs) return 1;
  if (still >= togetherStillMs + togetherFadeMs) return 0;
  return 1 - (still - togetherStillMs) / togetherFadeMs;
}

/// The In Use question, from the agent's Busy flags (1 the same browser or
/// app, 2 wait for room, 4 may join, 8 may take over: its owner or an
/// admin; 16 a phone or browser being helped, which takes one helper):
/// its words ('join', 'full', 'tab', 'takeover', 'wait' or 'one') and
/// buttons ('cancel', 'take', 'join', or 'anyway' for an agent from before
/// Together, whose taking over ends the other session).
({String body, List<String> buttons}) togetherInUse(int flags) {
  final same = flags & 1 == 1;
  final locked = flags & 2 == 2;
  final joinable = flags & 4 == 4;
  final manage = flags & 8 == 8;
  // A phone or browser being helped: one helper at a time.
  if (flags & 16 == 16 && !same && !locked) {
    return (body: 'one', buttons: const <String>['cancel', 'anyway']);
  }
  if (locked) return (body: joinable ? 'full' : 'wait', buttons: const <String>['cancel']);
  if (!joinable) {
    return (body: same ? 'tab' : 'takeover', buttons: const <String>['cancel', 'anyway']);
  }
  return (
    body: 'join',
    buttons: manage
        ? const <String>['cancel', 'take', 'join']
        : const <String>['cancel', 'join'],
  );
}

/// Invite in the people sheet: a link made and copied ([make]: this person
/// manages the server's computer), shown off with why ([none]: a server's
/// computer they don't manage), or not there at all ([hidden]: not through
/// a server, or signed out of it). In a help session ([help]) it's Invite
/// a Helper, made by a helper there ([helper]: the agent's "manage" for
/// this viewer).
enum TogetherInvite { hidden, none, make }

TogetherInvite togetherInvite({
  required bool fromServer,
  required bool signedIn,
  required bool manage,
  required bool temporary,
  bool help = false,
  bool helper = false,
}) {
  if (!fromServer || !signedIn) return TogetherInvite.hidden;
  if (help) return helper ? TogetherInvite.make : TogetherInvite.none;
  return manage && !temporary ? TogetherInvite.make : TogetherInvite.none;
}

/// This viewer's pointer while watching goes 30 a second at most.
const int togetherPointMs = 33;

/// A pointer move at [now] (ms), the last sent at [last] (null: none yet):
/// 0 to send it now, else how long to wait before sending the newest place,
/// so where it stops always goes.
int togetherPointWait(int? last, int now, {int everyMs = togetherPointMs}) {
  if (last == null) return 0;
  final wait = everyMs - (now - last);
  return wait > 0 ? wait : 0;
}
