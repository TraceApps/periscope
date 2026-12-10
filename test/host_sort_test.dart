// Computers' order, the same cases as the web console's
// (design/host-sort-cases.json, web/tests/host-sort.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/data/host_sort.dart';

void main() {
  final cases =
      jsonDecode(File('design/host-sort-cases.json').readAsStringSync())
          as Map<String, Object?>;
  final machines = <SortKey>[
    for (final m in (cases['machines']! as List).cast<Map<String, Object?>>())
      SortKey(
        name: m['name']! as String,
        favorite: m['favorite']! as bool,
        recent: m['recent'] as int?,
        rank: m['rank']! as int,
        added: m['added']! as int,
      ),
  ];
  for (final MapEntry(:key, :value)
      in (cases['sorts']! as Map<String, Object?>).entries) {
    test('Computers by $key: favorites first, then $key, then by name', () {
      final sort = HostSort.values.byName(key);
      final got = [...machines]..sort((a, b) => compareMachines(a, b, sort));
      expect(got.map((m) => m.name).toList(), (value! as List).cast<String>());
    });
  }
}
