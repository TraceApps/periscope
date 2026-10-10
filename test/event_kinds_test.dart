// Every kind of Activity entry the server records reads as words in the app
// and the web console alike, never as its raw name ("Jay: pictures_on").
//
// The server keeps the list (activity::KINDS) and refuses, in debug builds
// and its tests, to record a kind that isn't on it; this test holds both
// sides' words to that list.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The server's list of kinds (activity::KINDS).
Set<String> _serverKinds() {
  final src = File(
    'rust/crates/periscope-server/src/activity.rs',
  ).readAsStringSync();
  final start = src.indexOf('pub const KINDS: &[&str] = &[');
  if (start < 0) throw StateError('activity::KINDS is gone');
  final end = src.indexOf('];', start);
  return RegExp(
    r'"([a-z][a-z0-9_]*)"',
  ).allMatches(src.substring(start, end)).map((m) => m.group(1)!).toSet();
}

/// Kinds written straight into an activity::record call: each must be on the
/// list too (the debug check catches the rest when they're recorded).
Set<String> _literalKinds() {
  final kinds = <String>{};
  final sources = Directory('rust/crates/periscope-server/src')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.rs'));
  for (final file in sources) {
    final src = file.readAsStringSync();
    for (final m in RegExp(
      r'(?:activity::)?record\(\s*&[^,]+,\s*Actor::[^,]+,\s*"([a-z][a-z0-9_]*)"',
    ).allMatches(src)) {
      kinds.add(m.group(1)!);
    }
  }
  return kinds;
}

Set<String> _cases(String path) => RegExp(r"case '([a-z0-9_]+)':")
    .allMatches(File(path).readAsStringSync())
    .map((m) => m.group(1)!)
    .toSet();

/// An Activity filter's kinds, by its key: the app's map entries.
Map<String, Set<String>> _appFilters() {
  final src = File('lib/features/server/manage/activity_screen.dart').readAsStringSync();
  final out = <String, Set<String>>{};
  for (final m in RegExp(r"'([a-z-]+)': <String>\[([^\]]*)\]").allMatches(src)) {
    out[m.group(1)!] = RegExp(r"'([a-z0-9_]+)'").allMatches(m.group(2)!).map((k) => k.group(1)!).toSet();
  }
  return out;
}

/// The same for the web console's filter list.
Map<String, Set<String>> _webFilters() {
  final src = File('rust/crates/periscope-server/web/src/pages/Activity.svelte').readAsStringSync();
  final out = <String, Set<String>>{};
  for (final m in RegExp(r"key: '([a-z-]+)',[^\]]*?kinds: \[([^\]]*)\]", dotAll: true).allMatches(src)) {
    out[m.group(1)!] = RegExp(r"'([a-z0-9_]+)'").allMatches(m.group(2)!).map((k) => k.group(1)!).toSet();
  }
  return out;
}

void main() {
  final server = _serverKinds();
  final app = _cases('lib/features/server/manage/events.dart');
  final web = _cases('rust/crates/periscope-server/web/src/lib/events.js');

  test('the server lists its kinds', () {
    expect(
      server,
      containsAll(<String>['connect', 'pictures_on', 'change_undone']),
    );
  });

  test('kinds written into a record call are on the list', () {
    final literal = _literalKinds();
    expect(literal.length, greaterThan(30));
    expect(literal.difference(server), isEmpty);
  });

  test('the app has words for every kind the server records', () {
    expect(server.difference(app), isEmpty);
  });

  test('the web console has words for every kind the server records', () {
    expect(server.difference(web), isEmpty);
  });

  test('the app and the web console describe the same kinds', () {
    expect(app.difference(web), isEmpty);
    expect(web.difference(app), isEmpty);
  });

  test('Activity filters hold the same kinds in the app and the web console', () {
    final app = _appFilters()..remove('all');
    final web = _webFilters()..remove('all');
    expect(app.keys.toSet(), web.keys.toSet());
    expect(app.length, greaterThanOrEqualTo(4));
    for (final key in web.keys) {
      expect(app[key], web[key], reason: key);
    }
  });
}
