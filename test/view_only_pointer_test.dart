// View Only in a Periscope computer's session, the same in the app and the
// browser viewer: the mouse is a plain arrow, the computer's own pointer is
// drawn where the agent says it is, and nothing of the mouse reaches the
// computer (in the viewer, moves went on their own channel, around the
// hold on the rest of the input).
//
// Read from both sources, so a change to one that drops a rule fails here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final input = File('lib/features/session/input/session_input.dart').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();

  test('the app: an arrow, the agent\'s pointer drawn, no moves sent', () {
    expect(app, contains('cursor: _viewOnly || _remoteCursor.mode == RemoteCursorMode.system'));
    expect(app, contains('if (_mouseCaptured || _viewOnly) _drawAgentPointer();'));
    expect(app, contains('if (!_viewOnly) _mouseAt.value = local;'));
    expect(input, contains('if (!viewOnly) _sendPosition();'));
    // A captured mouse is let go, and its late answer draws nothing.
    expect(app, contains('unawaited(_captureMouse(false));'));
    expect(app, contains('if (got && !_isAgent && input != null && !_viewOnly)'));
  });

  test('the viewer: the same', () {
    expect(viewer, contains("pointerStyle(viewOnly ? 'default' : value)"));
    expect(viewer, contains('if (!captured() && !viewOnly) return;'));
    expect(viewer, contains('if (pointerShown && !captured() && !viewOnly)'));
    final sendMove = viewer.substring(viewer.indexOf('const sendMove = '));
    expect(sendMove.substring(0, sendMove.indexOf('};')), contains('if (viewOnly) return;'));
    // A captured mouse is let go, both ways View Only comes on.
    expect(RegExp(r'viewOnly = true;\s*letMouseGo\(\);').allMatches(viewer).length, 2);
  });
}
