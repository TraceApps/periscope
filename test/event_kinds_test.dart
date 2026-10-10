// Every kind of Activity entry the server records reads as words in the app
// and the web console alike, never as its raw name ("Jay: pictures_on").
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The kinds the server records: the string literals given to
/// activity::record, leaving out the details' JSON.
Set<String> _serverKinds() {
  final kinds = <String>{};
  final sources = Directory('rust/crates/periscope-server/src')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.rs'));
  for (final file in sources) {
    final src = file.readAsStringSync();
    var at = 0;
    while (true) {
      final start = src.indexOf('activity::record(', at);
      if (start < 0) break;
      // The call, to its closing parenthesis.
      var depth = 0;
      var end = start + 'activity::record'.length;
      for (; end < src.length; end++) {
        if (src[end] == '(') depth++;
        if (src[end] == ')' && --depth == 0) break;
      }
      var call = src.substring(start + 'activity::record('.length, end);
      at = end;
      // Without the details: json!({ ... }) and what's inside it.
      final json = call.indexOf('json!(');
      if (json >= 0) {
        var d = 0;
        var e = json + 'json!'.length;
        for (; e < call.length; e++) {
          if (call[e] == '(') d++;
          if (call[e] == ')' && --d == 0) break;
        }
        call = call.substring(0, json) + call.substring(e + 1 > call.length ? call.length : e + 1);
      }
      for (final m in RegExp(r'"([a-z][a-z0-9_]*)"(?!\s*:)').allMatches(call)) {
        kinds.add(m.group(1)!);
      }
    }
  }
  return kinds;
}

Set<String> _cases(String path) => RegExp(r"case '([a-z0-9_]+)':")
    .allMatches(File(path).readAsStringSync())
    .map((m) => m.group(1)!)
    .toSet();

void main() {
  final server = _serverKinds();
  final app = _cases('lib/features/server/manage/events.dart');
  final web = _cases('rust/crates/periscope-server/web/src/lib/events.js');

  test('the server records kinds this test can find', () {
    expect(server, containsAll(<String>['alert_sent', 'web_terminal_on', 'share_link_made']));
    expect(server.length, greaterThan(40));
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
}
