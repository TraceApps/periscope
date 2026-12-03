// Get Help's Android side can't run in tests (no device here), so what it
// must do when a session ends is checked in its source: however it ends
// (Stop, the system's own control, Periscope swiped away), nothing of it is
// left on, and Android always gets its foreground service in time.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _dir = 'android/app/src/main/kotlin/app/periscope/periscope';

String _body(String source, String start) {
  final at = source.indexOf(start);
  expect(at, isNonNegative, reason: '$start is not there');
  var depth = 0;
  for (var i = source.indexOf('{', at); i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}' && --depth == 0) return source.substring(at, i + 1);
  }
  fail('$start never ends');
}

void main() {
  final service = File('$_dir/HelpCaptureService.kt').readAsStringSync();
  final alerts = File('$_dir/HelpAlerts.kt').readAsStringSync();

  test('the session ending leaves control off, no pointer and no notifications', () {
    final end = _body(service, 'private fun endSession()');
    for (final call in <String>['HelpControl.instance?.done()', 'HelpPointer.remove()', 'HelpAlerts.clear(this)', 'HelpCapture.stop()']) {
      expect(end, contains(call));
    }
  });

  test('swiped away from Recents: the session in Rust ends, and everything with it', () {
    final removed = _body(service, 'override fun onTaskRemoved');
    expect(removed, contains('HelpCapture.nativeHelpStop()'));
    expect(removed, contains('endSession()'));
  });

  test('kept in the foreground at once, whatever the service finds', () {
    final keep = _body(service, 'if (intent?.action == ACTION_KEEP)');
    // Every way through starts the foreground before anything else.
    expect(RegExp('startForeground|waiting\\(\\)').allMatches(keep).length, greaterThanOrEqualTo(3));
    expect(keep, contains('stopSelf()'));
  });

  test("a reply after the session ended is said not to have gone", () {
    final receive = _body(alerts, 'override fun onReceive');
    expect(receive, contains('HelpAlerts.onReply'));
    expect(receive, contains('HelpAlerts.ended(context)'));
  });
}
