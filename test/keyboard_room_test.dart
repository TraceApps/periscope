// A phone's keyboard up in a session: the desktop gets only the room above
// it (and above the key row), so every part of it can still be zoomed and
// panned to, in the app, the web console's RDP and VNC page and the agent's
// browser viewer. The viewer once kept the whole window, so with the
// keyboard up the part under it (and, as Chrome scrolled the page to its
// typing field, the top) could not be reached.
//
// Read from the sources, so a change to one that drops a rule fails here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
  final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();

  test('the app: the body gives way to the keyboard, the desktop takes what is left', () {
    expect(app, isNot(contains('resizeToAvoidBottomInset: false')));
    expect(app, contains('_viewport.resize(area: constraints.biggest);'));
  });

  test("the web console's page: the viewer ends above the keyboard", () {
    expect(web, contains("style:bottom={kbOverlay ? `\${kbOverlay}px` : null}"));
    expect(web, contains('.kb-capture { position: absolute; top: 0;'));
  });

  test('the agent viewer: the picture ends above the keyboard and the key row', () {
    // Typed into at the top, so the browser doesn't scroll the page up.
    expect(viewer, contains('#softkb { position: fixed; left: 0; top: 0;'));
    final place = viewer.substring(viewer.indexOf('function placeKeyBar() {'));
    final body = place.substring(0, place.indexOf('\n}\n'));
    expect(body, contains("video.style.height = below ? `calc(100% - \${below}px)` : '';"));
    expect(body, contains('clampView();'));
    // Chrome's gesture bar, which it stops counting with the keyboard up.
    expect(body, contains('else if (!inset) covered += placeKeyBar.barInset || 0;'));
    expect(viewer, contains("new ResizeObserver(() => placeKeyBar()).observe(document.getElementById('keybar'));"));
    // Only the keyboard, not the page zoomed by a pinch, takes the room.
    expect(body, contains('const up = hidden > 0 && keyboardShown() && !(vv.scale > 1.01);'));
    // Zoomed, what's on screen stays put as the room changes, at Actual
    // Size too, and the cursor stays in sight.
    expect(body, contains('view.y += (before.oy - after.oy) * view.s;'));
    expect(body, contains('if (view.actual) keepActual();'));
    expect(body, contains('ensureVisible();'));
    // No fixed key row allowance under it: the room is measured.
    expect(viewer, isNot(contains('body.keys video {')));
    // A swipe on the key row or the toolbar doesn't slide the page.
    expect(viewer, contains('#keybar { touch-action: pan-x; }'));
    expect(viewer, contains('#bar, #tab { touch-action: none; }'));
    // A trackpad cursor keeps the view to what can be seen.
    expect(viewer, contains('const bottom = video.clientHeight || innerHeight;'));
  });
}
