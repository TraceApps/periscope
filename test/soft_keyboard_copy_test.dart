import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The agent's browser viewer is one file, so it carries its own copy of the
/// web console's phone keyboard capture (soft-keyboard.js: what an edit
/// amounts to, composition, the refill). The two are the same code, renamed;
/// this keeps them so, since a fix made in one alone is how the viewer fell
/// behind before (doubled words with predictive typing).
void main() {
  /// Code lines only: no comments, no blank lines, no indentation.
  List<String> code(String source) {
    final noBlocks = source.replaceAll(RegExp(r'/\*\*.*?\*/', dotAll: true), '');
    return noBlocks
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('//'))
        .toList();
  }

  test('viewer.html carries soft-keyboard.js as it is', () {
    final js = File(
      'rust/crates/periscope-server/web/src/lib/soft-keyboard.js',
    ).readAsStringSync();
    final viewer = File(
      'rust/crates/periscope-agent/src/viewer.html',
    ).readAsStringSync();

    final from = js.indexOf('export function diff(');
    expect(from, greaterThan(0));
    final module = js
        .substring(from)
        .replaceAll('export function diff(', 'function softDiff(')
        .replaceAll('export function capture(', 'function captureKeyboard(')
        .replaceAll('diff(base, value)', 'softDiff(base, value)')
        .replaceAll('RESET_BEYOND', '2000');

    final start = viewer.indexOf('function softDiff(');
    final end = viewer.indexOf('captureKeyboard(softkb, {');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    expect(code(viewer.substring(start, end)), code(module));

    // The same spaces to delete into, and the same point to refill at.
    final sentinel = RegExp(r"SENTINEL = '( +)'");
    expect(
      sentinel.firstMatch(viewer)![1],
      sentinel.firstMatch(js)![1],
    );
    expect(js, contains('const RESET_BEYOND = 2000;'));
  });
}
