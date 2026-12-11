// What a chat shows on every side: the same cases as the web console's and
// the browser viewer's (design/chat-cases.json, web/tests/chat.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/chat/chat_logic.dart';

class _M implements ChatMark {
  _M(this.id, this.mine, [this.acked = false]);
  @override
  final String id;
  @override
  final bool mine;
  @override
  final bool acked;
}

void main() {
  final cases =
      jsonDecode(File('design/chat-cases.json').readAsStringSync())
          as Map<String, Object?>;
  List<List<Object?>> rows(String key) =>
      (cases[key]! as List).cast<List<Object?>>();

  test('the unread count goes up to 9, then 9+', () {
    for (final c in rows('badge')) {
      expect(badgeText(c[0]! as int), c[1], reason: '$c');
    }
  });

  test('Sending, Sent or Seen under the last own message', () {
    for (final c in rows('delivery')) {
      final list = <ChatMark>[
        for (final m in (c[0]! as List).cast<List<Object?>>())
          _M(m[0]! as String, m[1]! as bool, m[2]! as bool),
      ];
      expect(
        deliveryState(list, c[1] as String?, c[2]! as bool)?.name,
        c[3],
        reason: '$c',
      );
    }
  });

  test('the typing dots go 6 s after the last, on stopped and on a message',
      () {
    for (final c in rows('typingShown')) {
      var until = 0;
      for (final e in (c[0]! as List).cast<List<Object?>>()) {
        until = typingAfter(
          until,
          TypingEvent.values.byName(e[1]! as String),
          e[0]! as int,
        );
      }
      expect(typingShown(until, c[1]! as int), c[2], reason: '$c');
    }
  });

  test('typing is said at most every 3 s, stopped once', () {
    for (final c in rows('typingSend')) {
      TypingState state = (on: false, at: 0);
      final got = <bool?>[];
      for (final s in (c[0]! as List).cast<List<Object?>>()) {
        final r = typingToSend(state, s[1]! as String, s[0]! as int);
        state = r.state;
        got.add(r.send);
      }
      expect(got, c[1], reason: '$c');
    }
  });

  test('links are found, http and https only', () {
    for (final c in rows('links')) {
      final got = <List<String>>[
        for (final p in linkParts(c[0]! as String))
          p.href == null ? <String>['t', p.text] : <String>['a', p.text, p.href!],
      ];
      expect(got, c[1], reason: '$c');
    }
  });

  test('a name and time, without middle dots', () {
    for (final c in rows('meta')) {
      expect(metaLine(c[0]! as String, c[1]! as String), c[2]);
    }
    ({bool mine, String from, int at})? as(Object? x) {
      if (x == null) return null;
      final l = x as List<Object?>;
      return (mine: l[0]! as bool, from: l[1]! as String, at: l[2]! as int);
    }

    for (final c in rows('showMeta')) {
      expect(showMeta(as(c[0]), as(c[1])!), c[2], reason: '$c');
    }
  });

  test('Seen is said once for the newest of theirs', () {
    for (final c in rows('seenToSend')) {
      final list = <ChatMark>[
        for (final m in (c[0]! as List).cast<List<Object?>>())
          _M(m[0]! as String, m[1]! as bool),
      ];
      expect(seenToSend(list, c[1] as String?), c[2], reason: '$c');
    }
  });

  test("a chime unless chat's open in front, a notification whenever it "
      "isn't in front", () {
    for (final c in rows('alert')) {
      final got = chatAlert(
        open: c[0]! as bool,
        front: c[1]! as bool,
        sound: c[2]! as bool,
      );
      expect((got.chime, got.notify), (c[3], c[4]), reason: '$c');
    }
  });
}
