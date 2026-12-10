// A folder's rows on every side: the same cases as the web console's and
// the browser viewer's (design/file-rows-cases.json, web/tests/file-rows.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/file_rows.dart';
import 'package:periscope/features/files/sftp_browser.dart';

void main() {
  final cases =
      jsonDecode(File('design/file-rows-cases.json').readAsStringSync())
          as Map<String, Object?>;
  FileSort sortOf(Object? j) {
    final m = j! as Map<String, Object?>;
    return FileSort(
      FileSortKey.values.byName(m['key']! as String),
      ascending: m['dir'] == 'asc',
    );
  }

  final entries = <RemoteEntry>[
    for (final e in (cases['entries']! as List).cast<List<Object?>>())
      RemoteEntry(
        name: e[0]! as String,
        path: '/x/${e[0]}',
        isDirectory: e[1]! as bool,
        isLink: false,
        size: e[2] as int?,
        modified: e[3] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((e[3]! as int) * 1000),
      ),
  ];

  test('folders first, then the column chosen, ties by name', () {
    for (final c in (cases['sort']! as List).cast<List<Object?>>()) {
      final sort = sortOf(c[0]);
      expect(
        sortRows(entries, sort).map((e) => e.name).toList(),
        c[1],
        reason: sort.text,
      );
    }
  });

  test('a header click turns its column around or starts another', () {
    for (final c in (cases['next']! as List).cast<List<Object?>>()) {
      final from = sortOf(c[0]);
      expect(
        from.next(FileSortKey.values.byName(c[1]! as String)),
        sortOf(c[2]),
        reason: '${from.text} + ${c[1]}',
      );
    }
  });

  test('a kept sort is read back, anything else is by name', () {
    for (final c in (cases['parse']! as List).cast<List<Object?>>()) {
      expect(FileSort.parse(c[0]! as String), sortOf(c[1]), reason: '${c[0]}');
      expect(FileSort.parse(sortOf(c[1]).text), sortOf(c[1]));
    }
  });

  test('a file has the icon of its kind', () {
    for (final c in (cases['icons']! as List).cast<List<Object?>>()) {
      expect(fileIconName(c[0]! as String), c[1], reason: '${c[0]}');
    }
  });

  test('a path breaks into steps that open, Windows paths too', () {
    for (final c in (cases['crumbs']! as List).cast<List<Object?>>()) {
      final got = crumbsOf(c[0]! as String);
      expect(got.sep, c[1], reason: '${c[0]}');
      expect(
        <List<String>>[
          for (final s in got.crumbs) <String>[s.label, s.to],
        ],
        c[2],
        reason: '${c[0]}',
      );
    }
  });

  test('a name joins its folder in the folder\'s own spelling', () {
    for (final c in (cases['join']! as List).cast<List<Object?>>()) {
      expect(
        SftpBrowser.join(c[0]! as String, c[1]! as String),
        c[2],
        reason: '${c[0]} + ${c[1]}',
      );
    }
  });

  test('a row says its size and age, a folder its age alone', () {
    String bytes(int n) => '$n B';
    String ago(DateTime d) => 'then';
    expect(rowMeta(entries[2], bytes: bytes, ago: ago), '3 B · then');
    expect(rowMeta(entries[0], bytes: bytes, ago: ago), 'then');
    expect(rowMeta(entries[6], bytes: bytes, ago: ago), '0 B');
  });
}
