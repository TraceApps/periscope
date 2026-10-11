import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/command/command_query.dart';

/// The same cases the web console's bar is held to (design/command-cases.json).
void main() {
  final cases =
      jsonDecode(File('design/command-cases.json').readAsStringSync()) as Map;
  final targets = <CommandTarget>[
    for (final t in (cases['targets'] as List).cast<Map>())
      CommandTarget(
        id: t['id'] as String,
        name: t['name'] as String,
        address: t['address'] as String? ?? '',
        tags: (t['tags'] as List? ?? const <Object?>[]).cast<String>(),
        group: t['group'] as String? ?? '',
        canConnect: t['canConnect'] as bool? ?? true,
        canWake: t['canWake'] as bool? ?? false,
        canFiles: t['canFiles'] as bool? ?? false,
        hasPage: t['hasPage'] as bool? ?? false,
        canShare: t['canShare'] as bool? ?? false,
        lastUsed: t['lastUsed'] as int? ?? 0,
      ),
  ];

  for (final c in (cases['cases'] as List).cast<Map>()) {
    final q = c['q'] as String;
    final expected = (c['expect'] as List).cast<String>();
    test(
      '"$q" finds ${expected.isEmpty ? 'nothing' : expected.join(', ')}',
      () {
        final got = matchCommand(q, targets)
            .take(expected.isEmpty ? 99 : expected.length)
            .map((m) => '${m.verb.name}:${m.target.id}')
            .toList();
        expect(got, expected);
      },
    );
  }

  final addresses = cases['addresses'] as Map;
  test('addresses are told from searches', () {
    for (final a in (addresses['yes'] as List).cast<String>()) {
      expect(looksLikeAddress(a), isTrue, reason: a);
    }
    for (final a in (addresses['no'] as List).cast<String>()) {
      expect(looksLikeAddress(a), isFalse, reason: a);
    }
  });
}
