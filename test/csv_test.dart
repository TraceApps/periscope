// CSV as the web console's csv.js writes it (design/csv-cases.json,
// web/tests/csv.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/csv.dart';

void main() {
  final cases =
      jsonDecode(File('design/csv-cases.json').readAsStringSync())
          as Map<String, Object?>;

  test('a field: quoted when it has to be, and never a formula', () {
    for (final c in cases['fields']! as List) {
      expect(csvField((c as List)[0]), c[1], reason: jsonEncode(c[0]));
    }
  });

  test('a whole file: the byte order mark, then CRLF lines', () {
    for (final c in cases['documents']! as List) {
      final rows = <List<Object?>>[
        for (final r in (c as List)[0] as List) (r as List).cast<Object?>(),
      ];
      expect(csvDocument(rows), c[1], reason: jsonEncode(c[0]));
    }
  });
}
