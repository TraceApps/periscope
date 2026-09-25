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
}
