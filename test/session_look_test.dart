// A remote desktop session looks and behaves the same in the app, the web
// console's desktop page (Screen.svelte) and the agent's browser viewer
// (viewer.html), parity17's R decisions: dark around the picture, a frosted
// bar (compact with a mouse, a finger's size on touch), a neutral tab, a
// faint dot before the first picture, notices as a pill below the bar, the
// browsers' Reconnecting card, Ctrl+Alt+End for Ctrl+Alt+Del, one arrow
// cursor, Details / Hide Details, "Special Keys", Power before Disconnect.
// The app's widgets are pumped; the browsers' sources are read.
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/session/widgets/cursor_arrow.g.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';
import 'package:periscope/l10n/l10n.dart';

Widget _app(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(brightness),
      home: Scaffold(body: child),
    );

void main() {
  final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();
  final appearance = File('rust/crates/periscope-server/web/src/lib/appearance.svelte.js').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();

  group('R1 dark around the picture', () {
    test('the app wraps every session in the dark theme', () {
      expect(app, contains('class RemoteSessionScreen extends StatelessWidget'));
      expect(app, contains('data: sessionTheme(context),'));
      expect(app, contains('Brightness.dark,\n    accent: settings.accent,'));
    });
    test('the web page goes dark while a session has it, the viewer always', () {
      expect(web, contains("sessionDark(stage !== 'form')"));
      expect(web, contains('onDestroy(() => sessionDark(false));'));
      expect(appearance, contains("const theme = sessionOn ? 'dark' : own;"));
      expect(viewer, contains("root.dataset.theme = 'dark';"));
      expect(viewer, isNot(contains('if (chosen) root.dataset.theme = a.theme;')));
      // Only a link that no longer works, with no session (no desktop)
      // under it, follows the person's own theme.
      expect(viewer, contains("if (window.PERISCOPE?.guest?.gone) {\n    if (chosen) root.dataset.theme = a.theme === 'light' ? 'light' : 'dark';"));
    });
  });

  group('R2 R3 R13 the bar', () {
    Future<void> pumpBar(WidgetTester t, {required bool touch, required bool live}) async {
      await t.pumpWidget(_app(Center(
        child: SessionToolbar(
          hostLabel: 'Desk',
          live: live,
          touch: touch,
          actions: <Widget>[
            IconButton(onPressed: () {}, icon: const Icon(Icons.fullscreen), tooltip: 'Full Screen'),
          ],
        ),
      )));
    }

    testWidgets('compact with a mouse, a finger\'s size on touch', (t) async {
      await pumpBar(t, touch: false, live: true);
      expect(t.getSize(find.byType(IconButton)), const Size.square(36));
      await pumpBar(t, touch: true, live: true);
      expect(t.getSize(find.byType(IconButton)), const Size.square(Tk.minTap));
    });

    testWidgets('frosted with 12 px corners, icons at full strength', (t) async {
      await pumpBar(t, touch: false, live: true);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final clip = t.widget<ClipRRect>(find.byType(ClipRRect).first);
      expect(clip.borderRadius, BorderRadius.circular(Tk.radius));
      final icon = t.widget<RichText>(find.descendant(of: find.byType(IconButton), matching: find.byType(RichText)));
      expect(icon.text.style?.color, PsColors.dark.textPrimary);
    });

    testWidgets('the dot is faint neutral grey before the first picture', (t) async {
      Color dot() => ((t.widget<Container>(find.byKey(const ValueKey<String>('session-bar-dot'))).decoration! as BoxDecoration).color)!;
      await pumpBar(t, touch: false, live: false);
      expect(dot(), PsColors.dark.textFaint);
      await pumpBar(t, touch: false, live: true);
      expect(dot(), PsColors.dark.reachable);
    });

    test('the browsers: frosted, 12 px, compact and touch sizes, the faint dot, 8 px down', () {
      for (final (side, src) in <(String, String)>[('web', web), ('viewer', viewer)]) {
        expect(src, contains('backdrop-filter: blur(14px)'), reason: side);
        expect(src, contains('color-mix(in srgb, var(--raised) 82%, transparent)'), reason: side);
      }
      expect(web, contains('.bar .icon { width: 36px; height: 36px; }'));
      expect(web, contains('.bar.touch .icon { width: var(--min-tap); height: var(--min-tap); }'));
      expect(viewer, contains('#bar .icon { width: 36px; height: 36px; }'));
      expect(viewer, contains('@media (pointer: coarse) { #bar .icon { width: var(--min-tap); height: var(--min-tap); }'));
      expect(web, contains('.bar .host i { flex: none; width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); }'));
      expect(viewer, contains('#bar .host i { flex: none; width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); }'));
      expect(web, contains('.bar { position: absolute; top: 8px;'));
    });
  });

  test('R4 the bar slides and fades on every side', () {
    expect(app, contains('AnimatedSlide('));
    expect(web, contains('transition:barSlide'));
    expect(viewer, contains('@starting-style { #bar { opacity: 0; transform: translate(-50%, -160%); } }'));
    expect(viewer, contains('display var(--move) allow-discrete'));
  });

  test('R5 R9 notices: a pill at 68 px below the top, 4 s, on every side', () {
    expect(app, contains('top: top + 60,'));
    expect(app, contains('child: SessionNoticeView(notices: _notices),'));
    expect(app, isNot(contains('ScaffoldMessenger.of(context)')));
    expect(web, contains('.notice { position: absolute; top: 68px;'));
    expect(web, contains('function say(text, ms = 4000) {'));
    expect(viewer, contains('#notice { position: fixed; top: calc(env(safe-area-inset-top, 0px) + 68px);'));
    expect(viewer, contains('noticeTimer = setTimeout(noticeHide, 4000);'));
    for (final panel in <String>['.rec { position: absolute; top: 68px;', '.perf { position: absolute; left: 12px; top: 68px;', '.minimap { position: absolute; right: 12px; top: 68px;', '.files { position: absolute; top: 68px;']) {
      expect(web, contains(panel));
    }
  });

  group('R9 the app\'s notices', () {
    testWidgets('a SnackBar said in a session shows as the pill, then goes after 4 s', (t) async {
      final notices = SessionNotices();
      await t.pumpWidget(_app(SessionNoticeView(notices: notices)));
      notices.showSnackBar(const SnackBar(content: Text('Screenshot saved.')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('session-notice')), findsOneWidget);
      expect(find.text('Screenshot saved.'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(find.text('Screenshot saved.'), findsNothing);
    });

    testWidgets('its action is there to press', (t) async {
      final notices = SessionNotices();
      var undone = 0;
      await t.pumpWidget(_app(SessionNoticeView(notices: notices)));
      notices.showSnackBar(SnackBar(content: const Text('Sent.'), action: SnackBarAction(label: 'Undo', onPressed: () => undone++)));
      await t.pumpAndSettle();
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(undone, 1);
      expect(find.text('Sent.'), findsNothing);
    });

    testWidgets('one that stays a long while has Dismiss, as the viewer\'s handoff card', (t) async {
      final notices = SessionNotices();
      var connected = 0;
      await t.pumpWidget(_app(SessionNoticeView(notices: notices)));
      notices.showSnackBar(SnackBar(
        content: const Text('Continue here?'),
        duration: const Duration(hours: 1),
        showCloseIcon: true,
        action: SnackBarAction(label: 'Connect', onPressed: () => connected++),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Dismiss'));
      await t.pumpAndSettle();
      expect(find.text('Continue here?'), findsNothing);
      expect(connected, 0);
      // A short one without it has no X.
      notices.showSnackBar(const SnackBar(content: Text('Saved.')));
      await t.pumpAndSettle();
      expect(find.byTooltip('Dismiss'), findsNothing);
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
    });

    testWidgets('said after the session closed, it goes to the app\'s messages', (t) async {
      late ScaffoldMessengerState messenger;
      await t.pumpWidget(_app(Builder(builder: (context) {
        messenger = ScaffoldMessenger.of(context);
        return const SizedBox.expand();
      })));
      final notices = SessionNotices()..fallback = messenger;
      notices.dispose();
      notices.showSnackBar(const SnackBar(content: Text('Saved to Downloads.')));
      await t.pumpAndSettle();
      expect(find.widgetWithText(SnackBar, 'Saved to Downloads.'), findsOneWidget);
    });
  });

  test('R6 one set and order on the bar', () {
    final wide = app.substring(app.indexOf('final phone = _isPhone && !_viewOnly'), app.indexOf('more,\n    ];'));
    var at = -1;
    for (final m in <String>['?qualityBtn', '?viewOnlyBtn', '?touchBtn', '...phone', '?monitorsBtn', 'fitBtn', 'FullScreenButton', '?keyboardBtn', 'keysBtn', 'pictureInpicture', '?chatBtn', '?micBtn']) {
      final i = wide.indexOf(m, at + 1);
      expect(i, greaterThan(at), reason: m);
      at = i;
    }
  });

  test('R7 More: under its button at the right, 44 px rows, 20 px icons, 15 px words; a sheet on a phone above the keys', () {
    expect(app, contains('static const double height = 44;'));
    // Faint where it's shown but not offered (Privacy Mode with why not).
    expect(app, contains('final color = row.enabled ? c.textPrimary : c.textFaint;'));
    expect(app, contains('Icon(row.icon, size: 20, color: color)'));
    expect(app, contains('style: TextStyle(fontSize: 15,'));
    expect(app, contains('math.max(r.left, right + 1)'));
    expect(app, contains('if (MediaQuery.sizeOf(context).width < 520) {'));
    expect(web, contains('class:sheet={!wide}'));
    expect(web, contains('bottom: var(--kb, 0px)'));
    expect(web, contains('menuAt = { top: Math.round(b.bottom - v.top + 8), right:'));
    expect(viewer, contains("const sheet = menu.id === 'moreMenu' && innerWidth < 520;"));
    expect(viewer, contains('menu.style.bottom = `\${innerHeight - floor}px`;'));
    expect(viewer, contains('.item svg { width: 20px; height: 20px; }'));
  });

  test('R8 the viewer\'s More has Power before Disconnect', () {
    final power = viewer.indexOf("{ label: 'Power', icon: 'plug-charging', act: () => openPower() }");
    expect(power, greaterThan(0));
    expect(viewer.indexOf("{ label: 'Disconnect', icon: 'plugs'"), greaterThan(power));
    expect(viewer, contains("fetch(`/api/devices/\${CONFIG.device}/power`, { method: 'POST'"));
  });

  group('R10 Reconnecting', () {
    testWidgets('the card: what\'s happening, Cancel, and Reconnect Now while it waits', (t) async {
      var cancelled = 0;
      var now = 0;
      await t.pumpWidget(_app(ReconnectingCard(text: 'Connection lost. Reconnecting in 4 s (2 of 3)', onCancel: () => cancelled++, onNow: () => now++)));
      await t.tap(find.text('Reconnect Now'));
      await t.tap(find.text('Cancel'));
      expect((cancelled, now), (1, 1));
      await t.pumpWidget(_app(ReconnectingCard(text: 'Connection lost. Reconnecting', onCancel: () {})));
      expect(find.text('Reconnect Now'), findsNothing);
    });
    test('an agent reconnecting in place: the picture grayed, the card with Cancel, as the browsers', () {
      expect(app, contains('text: l.sessionConnectionLostReconnecting,'));
      expect(app, contains('onCancel: _stopRetrying,'));
      expect(app, isNot(contains('context.l10n.sessionStageReconnecting,\n                                    style: const TextStyle(color: Colors.white),')));
    });
  });

  test('R11 Ctrl+Alt+End sends Ctrl+Alt+Del in both browsers', () {
    expect(web, contains('if (down && cadChord(e) && pictured)'));
    expect(viewer, contains("if (down && cadChord(e) && !viewOnly"));
  });

  group('R12 the tab', () {
    testWidgets('a neutral band sunk to a sliver, dropping on hover', (t) async {
      await t.pumpWidget(_app(Align(alignment: Alignment.topCenter, child: SessionBarTab(label: 'Show Toolbar', onOpen: () {}))));
      final band = find.byKey(const ValueKey<String>('session-bar-tab'));
      expect(t.getSize(band), const Size(76, 24));
      expect(((t.widget<Container>(band).decoration! as BoxDecoration).color), PsColors.dark.textPrimary.withValues(alpha: 0.55));
      expect(t.getRect(band).bottom, 9);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: t.getCenter(find.byType(SessionBarTab)));
      await t.pumpAndSettle();
      expect(t.getRect(band).bottom, closeTo(19, 0.01));
      await mouse.removePointer();
    });
    test('the browsers\' tab is the same neutral band', () {
      expect(viewer, contains('background: color-mix(in srgb, var(--text) 55%, transparent); transform: translateY(-15px);'));
      expect(viewer, isNot(contains('#tab.good::before')));
      expect(web, contains('background: color-mix(in srgb, var(--text) 55%, transparent); box-shadow: var(--shadow-sm); transform: translateY(-15px);'));
      expect(web, contains('.tab:hover::before, .tab:focus-visible::before { transform: translateY(-5px); }'));
    });
  });

  test('R14 one arrow, drawn once in design/ and generated for all three', () {
    final r = Process.runSync('python3', <String>['tool/cursor.py', '--check']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    const d = 'M1 1L1 21L6 16.5L9.5 24.5L12.5 23.2L9 15.5L15.5 15.5Z';
    expect(File('rust/crates/periscope-server/web/src/lib/cursor.g.js').readAsStringSync(), contains(d));
    expect(viewer, contains("path d='$d'"));
    expect(web, contains('<path d={ARROW.d}'));
    expect(cursorArrowPath().getBounds(), const Rect.fromLTRB(1, 1, 15.5, 24.5));
    expect(cursorArrowHotspot, const Offset(1, 1));
  });

  test('R15 the viewer\'s ended page: Details / Hide Details', () {
    expect(viewer, contains("btn.textContent = on ? 'Hide Details' : 'Details';"));
    expect(viewer, isNot(contains('<summary>Details</summary>')));
  });

  test('R16 the key row is "Special Keys" to a screen reader in both browsers', () {
    expect(viewer, contains('<div id="keybar" role="toolbar" aria-label="Special Keys"'));
    expect(web, contains("<div class=\"keybar\" role=\"toolbar\" aria-label={t('settingsShowKeyBar')}"));
    expect(File('lib/l10n/app_en.arb').readAsStringSync(), contains('"settingsShowKeyBar": "Special Keys"'));
  });

  test('R17 the quality dot is 6 px everywhere', () {
    expect(web, contains('.perf .dot { width: 6px; height: 6px;'));
    expect(viewer, contains('#stats .v i { width: 6px; height: 6px;'));
    expect(File('lib/features/session/widgets/stats_overlay.dart').readAsStringSync(), contains('width: 6,'));
  });
}
