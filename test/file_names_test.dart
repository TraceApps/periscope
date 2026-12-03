import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/file_names.dart';

void main() {
  test('names stay one file in one folder', () {
    expect(safeFileName('report.pdf'), 'report.pdf');
    expect(safeFileName('../../.bashrc'), '.bashrc');
    expect(safeFileName('/etc/passwd'), 'passwd');
    expect(safeFileName(r'..\..\Windows\evil.dll'), 'evil.dll');
    expect(safeFileName('..'), 'file');
    expect(safeFileName(''), 'file');
    expect(safeFileName('a:b?.txt'), 'a_b_.txt');
    expect(safeFileName('dir/'), 'file');
  });

  // The browser viewer's safeFileName is held to the same cases
  // (web/tests/uploads.test.mjs).
  test('names from a computer are made safe as in the browser viewer', () {
    final cases =
        jsonDecode(File('design/file-name-cases.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final c in cases['safe'] as List) {
      final [name as String, saved as String] = c as List;
      expect(safeFileName(name), saved, reason: jsonEncode(name));
    }
  });

  // The same cases as the web console's tests/uploads.test.mjs.
  test('a name with a path separator is refused, as on the web', () {
    for (final bad in <String>['a/b', r'a\b', '/', r'\', '../x']) {
      expect(nameHasSeparator(bad), isTrue, reason: bad);
    }
    for (final ok in <String>['report.pdf', 'New Folder', '.hidden', 'a:b']) {
      expect(nameHasSeparator(ok), isFalse, reason: ok);
    }
  });

  test('a host label is one file name on every system', () {
    // A Quick Connect host is "address:port"; Windows refuses a colon.
    expect(labelFileName('192.0.2.5:3390'), '192.0.2.5_3390');
    expect(labelFileName('fe80::1'), 'fe80__1');
    // A slash keeps the whole label rather than cutting it short.
    expect(labelFileName('web/prod'), 'web-prod');
    expect(labelFileName(r'ops\db'), 'ops-db');
    expect(labelFileName('Desk'), 'Desk');
  });
}
