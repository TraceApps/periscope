import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Menus open and close at once, as the web console's (and MenuAnchor's):
// every PopupMenuButton and showMenu says so, since the theme can't, and
// no Material dropdown (its own 300 ms route) is used in place of PsSelect.
void main() {
  test('every popup menu opens at once', () {
    final missing = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final s = f.readAsStringSync();
      for (final m in RegExp(r'(PopupMenuButton|showMenu)<[^>]*>\(').allMatches(s)) {
        final call = s.substring(m.end, (m.end + 200).clamp(0, s.length));
        if (!call.contains('popUpAnimationStyle: AnimationStyle.noAnimation')) {
          missing.add('${f.path}:${'\n'.allMatches(s.substring(0, m.start)).length + 1}');
        }
      }
      if (RegExp(r'\bDropdownButton(FormField)?<').hasMatch(s)) missing.add('${f.path}: DropdownButton');
    }
    expect(missing, isEmpty);
  });
}
