// Together on every side: the same cases as the browser viewer's
// (design/together-cases.json, web/tests/together.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:periscope/features/session/together_logic.dart';
import 'package:periscope/features/session/together_words.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final cases =
      jsonDecode(File('design/together-cases.json').readAsStringSync())
          as Map<String, Object?>;
  final arb =
      jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();
  final rooms = (cases['rooms']! as Map).cast<String, Object?>();
  TogetherPeople room(Object? k) =>
      TogetherPeople.fromJson((rooms[k]! as Map).cast<String, Object?>());

  test('the faces in the bar', () {
    for (final c in rows('faces')) {
      final got = togetherFaces(room(c[0]));
      expect(<String, Object?>{
        'faces': <Map<String, Object?>>[
          for (final f in got.faces)
            <String, Object?>{
              'id': f.id,
              'initial': f.initial,
              'color': f.color,
              'you': f.you,
              'control': f.control,
              'active': f.active,
            },
        ],
        'more': got.more,
        'count': got.count,
      }, c[1], reason: '${c[0]}');
    }
  });

  test('in control, watching or alone', () {
    for (final c in rows('bar')) {
      final got = togetherBar(room(c[0]));
      expect(<String, Object?>{
        'state': got.state,
        'controller': got.controller,
        'count': got.count,
      }, c[1], reason: '${c[0]}');
    }
    for (final c in rows('why')) {
      final got = togetherWatchingWhy(room(c[0]));
      expect(
        got == null
            ? null
            : <String, Object?>{'key': got.key, 'args': got.args},
        c[1],
        reason: '${c[0]}',
      );
    }
  });

  test("the people sheet: who's where, and what this viewer may do", () {
    for (final c in rows('rows')) {
      expect(<Map<String, Object?>>[
        for (final r in togetherRows(room(c[0])))
          <String, Object?>{
            'id': r.person.id,
            'label': r.label,
            'actions': r.actions,
          },
      ], c[1], reason: '${c[0]}');
    }
    for (final c in rows('asking')) {
      final got = togetherAsking(room(c[0]));
      expect(
        got == null ? null : <String, Object?>{'id': got.id, 'name': got.name},
        c[1],
        reason: '${c[0]}',
      );
    }
  });

  test("the agent's W, U and G lines", () {
    for (final c in rows('parse')) {
      final got = togetherParse(c[0]! as String);
      final want = c[1] as Map<String, Object?>?;
      if (want == null) {
        expect(got, isNull, reason: '${c[0]}');
        continue;
      }
      switch (got) {
        case TogetherPeopleLine(:final people):
          expect(want['kind'], 'people');
          final w = (want['people']! as Map).cast<String, Object?>();
          expect(people.you, w['you']);
          expect(people.control, w['control']);
          expect(people.people.map((p) => p.name).toList(), <Object?>[
            for (final p in w['people']! as List) (p as Map)['name'],
          ]);
        case TogetherPointerLine(:final id, :final at):
          expect(want['kind'], 'pointer');
          expect(id, want['id']);
          final w = want['at'] as List?;
          expect(at == null ? null : <double>[at.$1, at.$2], w == null ? null : <double>[for (final n in w) (n as num).toDouble()]);
        case TogetherGoingsLine(:final g):
          expect(want['kind'], 'goings');
          final w = (want['g']! as Map).cast<String, Object?>();
          expect(<Object?>[g.e, g.id, g.who, g.by], <Object?>[w['e'], w['id'], w['who'], w['by']]);
        case null:
          fail('${c[0]}: not read');
      }
    }
  });

  test("what's said, and said once when close together", () {
    for (final c in rows('notice')) {
      final g = TogetherGoings.fromJson((c[0]! as Map).cast<String, Object?>());
      final got = togetherNotice(g, c[1]! as int, c[2] as int?);
      expect(
        got == null ? null : <String, Object?>{'key': got.key, 'args': got.args},
        c[3],
        reason: '${c[0]}',
      );
      if (got != null) expect(arb[got.key], isNotNull, reason: got.key);
    }
    for (final c in rows('group')) {
      final pending = <TogetherPending>[
        for (final p in c[0]! as List)
          TogetherPending(
            (p as Map)['key']! as String,
            (p['args']! as Map).cast<String, String>(),
            p['at']! as int,
          ),
      ];
      expect(<Map<String, Object?>>[
        for (final n in togetherGroup(pending))
          <String, Object?>{'key': n.key, 'args': n.args},
      ], c[1], reason: '${c[0]}');
    }
    for (final c in rows('names')) {
      expect(togetherNames((c[0]! as List).cast<String>()), c[1]);
    }
  });

  test('a named pointer fades once still', () {
    for (final c in rows('alpha')) {
      expect(togetherPointerAlpha(0, c[0]! as int), closeTo((c[1]! as num).toDouble(), 1e-9));
    }
  });

  test('In Use: Join, and Take Over for its owner or an admin', () {
    for (final c in rows('inUse')) {
      final got = togetherInUse(c[0]! as int);
      expect(<String, Object?>{'body': got.body, 'buttons': got.buttons}, c[1], reason: '${c[0]}');
    }
  });

  // The words themselves, not only the keys: a key the app can't word says
  // nothing at all (the handed-over notices did).
  test('every notice and Watching key in words', () {
    final l = lookupAppLocalizations(const Locale('en'));
    final words = rows('words');
    for (final c in words) {
      expect(
        togetherText(l, c[0]! as String, (c[1]! as Map).cast<String, String>()),
        c[2],
        reason: '${c[0]}',
      );
    }
    final worded = <Object?>{for (final c in words) c[0]};
    for (final c in rows('notice')) {
      final want = c[3] as Map?;
      if (want != null) expect(worded, contains(want['key']));
    }
    for (final c in rows('why')) {
      final want = c[1] as Map?;
      if (want != null) expect(worded, contains(want['key']));
    }
  });

  test("what's said now: grouped, chained, kept 8 s at most", () {
    for (final c in rows('say')) {
      final pending = <TogetherPending>[
        for (final p in c[0]! as List)
          TogetherPending(
            (p as Map)['key']! as String,
            (p['args']! as Map).cast<String, String>(),
            p['at']! as int,
          ),
      ];
      final got = togetherSay(pending, c[1]! as int);
      final want = (c[2]! as Map).cast<String, Object?>();
      expect(
        got == null ? null : <String, Object?>{'key': got.key, 'args': got.args},
        want['say'],
        reason: '${c[0]}',
      );
      expect(pending.length, want['kept'], reason: '${c[0]}');
    }
  });

  test('Invite: made, shown off, or not there signed out', () {
    for (final c in rows('invite')) {
      final w = (c[0]! as Map).cast<String, Object?>();
      final got = togetherInvite(
        fromServer: w['fromServer']! as bool,
        signedIn: w['signedIn']! as bool,
        manage: w['manage']! as bool,
        temporary: w['temporary']! as bool,
        help: w['help']! as bool,
        helper: w['helper']! as bool,
      );
      expect(got.name, c[1], reason: '$w');
    }
  });

  test("the pointer's trailing send", () {
    for (final c in rows('pointWait')) {
      expect(togetherPointWait(c[0] as int?, c[1]! as int), c[2], reason: '$c');
    }
  });
}
