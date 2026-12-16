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
      app.indexOf('List<PopupMenuEntry<int>> _monitorItems('),
    );
    expect(
      items.indexOf('l.sessionVirtualDisplay'),
      lessThan(items.indexOf('..._followItems(l)')),
    );
    expect(
      app,
      contains(
        'if (!_isAgent || _monitors.length < 2) return const <PopupMenuEntry<int>>[];',
      ),
    );
    final followItems = app.substring(
      app.indexOf('List<PopupMenuEntry<int>> _followItems('),
    );
    expect(
      followItems.indexOf('l.sessionFollowCursor'),
      lessThan(followItems.indexOf('l.sessionFollowFocus')),
    );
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
