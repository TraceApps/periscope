// The app, the web console and the browser viewer take their colors, radii,
// motion and type from one file (design/tokens.json). This fails when a
// generated file is out of date or a color pair misses its contrast minimum.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the generated tokens are up to date and every color pair reads', () {
    final r = Process.runSync('python3', <String>['tool/tokens.py', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  test('the generated icons are up to date', () {
    final r = Process.runSync('python3', <String>['tool/icons.py', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });
}
