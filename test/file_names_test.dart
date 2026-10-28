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

  // The same cases as the web console's tests/uploads.test.mjs.
  test('a name with a path separator is refused, as on the web', () {
    for (final bad in <String>['a/b', r'a\b', '/', r'\', '../x']) {
      expect(nameHasSeparator(bad), isTrue, reason: bad);
    }
    for (final ok in <String>['report.pdf', 'New Folder', '.hidden', 'a:b']) {
      expect(nameHasSeparator(ok), isFalse, reason: ok);
    }
  });
}
