// Follow Remote Cursor and Follow Remote Window Focus in a session: the
// Monitors menu has them under the monitors (as the browser viewer's,
// web tests/follow.test.mjs), a monitor picked by hand pauses following,
// following goes through the same switch a pick makes, and the settings
// are the app's Remote Desktop ones (as the web console's).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final app = File('lib/features/session/remote_session_screen.dart')
      .readAsStringSync();
  final settings = File('lib/features/settings/settings_screen.dart')
      .readAsStringSync();
  final store = File('lib/core/settings/settings_store.dart')
      .readAsStringSync();
  final card = File(
    'rust/crates/periscope-server/web/src/lib/RemoteDesktopCard.svelte',
  ).readAsStringSync();

  test('the switches come under the monitors, agent sessions only', () {
    final items = app.substring(
      app.indexOf('List<_MonitorRow?> _monitorRows('),
    );
    expect(
      items.indexOf('l.sessionVirtualDisplay'),
      lessThan(items.indexOf('..._followItems(l)')),
    );
    expect(
      app,
      contains(
        'if (!_isAgent || !followRowsShown(_followScreens)) return const <_MonitorRow?>[];',
      ),
    );
    // The viewer's icons, in its order, and the check on the right as
    // More's rows (watching: unchecked, with why).
    var at = -1;
    for (final icon in <String>[
      'PsIcons.squareSplitHorizontal',
      'PsIcons.rectangle,',
      'PsIcons.rectangleDashed',
    ]) {
      final i = items.indexOf(icon);
      expect(i, greaterThan(at), reason: icon);
      at = i;
    }
    expect(app, contains('checked: on && able == true && _choosesView,'));
    expect(app, contains('child: row.view(),'));
    final viewer = File(
      'rust/crates/periscope-agent/src/viewer.html',
    ).readAsStringSync();
    expect(
      viewer,
      contains(
        'checked: followOn[k] && able === true && together.choosesView,',
      ),
    );
    final followItems = app.substring(
      app.indexOf('List<_MonitorRow?> _followItems('),
    );
    expect(
      followItems.indexOf('l.sessionFollowCursor'),
      lessThan(followItems.indexOf('l.sessionFollowFocus')),
    );
    expect(
      followItems.indexOf('PsIcons.footprints'),
      lessThan(followItems.indexOf('PsIcons.browsers')),
    );
    expect(followItems.indexOf('PsIcons.footprints'), greaterThan(0));
  });

  test(
    'a pick by hand pauses following; following switches as a pick does',
    () {
      expect(
        app,
        contains(
          '        _follow.picked(_followClock.elapsedMilliseconds);\n'
          '        i == _virtualItem ? _pickVirtual() : _showMonitor(i < 0 ? null : i);',
        ),
      );
      expect(app, contains('if (to != null) _showMonitor(to);'));
      expect(app, contains('mayPick: _choosesView,'));
      // One count of screens for showing the rows and for following.
      expect(app, contains('screens: _followScreens,'));
      expect(
        app,
        contains(
          'case rust.BridgeEvent_AgentFollow(:final cursor, :final focus):\n'
          '        _follow.report(_followClock.elapsedMilliseconds, cursor, focus);\n'
          '        _followCheck();',
        ),
      );
    },
  );

  test("the Monitors menu says what's shown, whoever chose it", () {
    final together = File(
      'lib/features/session/session_together.dart',
    ).readAsStringSync();
    expect(
      together,
      contains(
        'if (_t._isAgent && _t._monitorShown != people.shown) {\n'
        '        _t._monitorShown = people.shown;',
      ),
    );
    final viewer = File(
      'rust/crates/periscope-agent/src/viewer.html',
    ).readAsStringSync();
    expect(
      viewer,
      contains(
        'if (shownScreen !== (people.shown ?? -1)) {\n'
        '          shownScreen = people.shown ?? -1;',
      ),
    );
  });

  test('only a move that goes ends the pause, as the viewer\'s sendMove', () {
    final input = File(
      'lib/features/session/input/session_input.dart',
    ).readAsStringSync();
    expect(
      input,
      contains(
        '    if (viewOnly) return;\n'
        '    onMoved?.call();\n'
        '    _sendPosition();',
      ),
    );
    expect(app, contains('input.onMoved = _follow.moved;'));
    // Not on any pointer motion (Draw, a pinch, View Only).
    final handlers = app.substring(
      app.indexOf('onPointerMove: (e) {'),
      app.indexOf('onPointerHover: (e) {') + 400,
    );
    expect(handlers, isNot(contains('_follow.moved()')));
    final viewer = File(
      'rust/crates/periscope-agent/src/viewer.html',
    ).readAsStringSync();
    expect(
      viewer,
      contains('  if (viewOnly) return;\n'
          '  // Moved here: a monitor picked by hand no longer holds following off.\n'
          '  followMoved(follow);'),
    );
  });

  test('why a switch is off, in the order the viewer says it', () {
    final hint = app.substring(app.indexOf('String? _followHint('));
    final order = <String>[
      'l.sessionFollowUpdate(_host.label)',
      'l.sessionFollowCursorCant',
      'togetherWatchingText(l, _together)',
      'l.sessionFollowOneMonitor',
    ];
    var at = -1;
    for (final o in order) {
      final i = hint.indexOf(o);
      expect(i, greaterThan(at), reason: o);
      at = i;
    }
  });

  test(
    'off by default, synced, in Remote Desktop after Show Stats on both sides',
    () {
      expect(
        store,
        contains("bool get followCursor => _get('followCursor', false);"),
      );
      expect(
        store,
        contains("bool get followFocus => _get('followFocus', false);"),
      );
      expect(store, contains("    'followCursor',\n    'followFocus',"));
      final stats = settings.indexOf('onChanged: s.setShowStats,');
      expect(
        settings.indexOf('onChanged: s.setFollowCursor,'),
        greaterThan(stats),
      );
      expect(
        settings.indexOf('onChanged: s.setFollowFocus,'),
        greaterThan(settings.indexOf('onChanged: s.setFollowCursor,')),
      );
      final webStats = card.indexOf("keep('periscope-viewer-stats'");
      expect(card.indexOf('KEYS.followCursor'), greaterThan(webStats));
      expect(
        card.indexOf('KEYS.followFocus'),
        greaterThan(card.indexOf('KEYS.followCursor')),
      );
      expect(settings, contains('icon: PsIcons.footprints'));
      expect(card, contains('<RowTile icon="footprints" />'));
      expect(settings, contains('icon: PsIcons.browsers'));
      expect(card, contains('<RowTile icon="browsers" />'));
    },
  );
}
