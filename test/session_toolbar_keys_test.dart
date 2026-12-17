// The session toolbar from the keyboard, as the browser viewer's and the web
// console's (bar-keys.js): its buttons are a focus scope of their own, so
// Tab stays on them, and Escape puts the bar away (the session gives the
// keyboard back to the computer). Ctrl+Alt+Home opens it in all three; read
// from the sources below, as the bar order test does.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/remote_session_screen.dart';
import 'package:periscope/features/session/widgets/session_overlay.dart';

void main() {
  testWidgets('Tab stays on the bar and Escape puts it away', (tester) async {
    final scope = FocusScopeNode(debugLabel: 'bar');
    addTearDown(scope.dispose);
    final outside = FocusNode(debugLabel: 'desktop');
    addTearDown(outside.dispose);
    var escaped = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Focus(focusNode: outside, child: const SizedBox(width: 10, height: 10)),
              SessionToolbar(
                hostLabel: 'Studio',
                live: true,
                focus: scope,
                onEscape: () => escaped++,
                actions: <Widget>[
                  IconButton(onPressed: () {}, icon: const Icon(Icons.fullscreen), tooltip: 'Full Screen'),
                  IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert), tooltip: 'More'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final buttons = scope.traversalDescendants.toList();
    expect(buttons, hasLength(2));
    buttons.first.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(buttons[1].hasFocus, isTrue);
    // Round the end, not off the bar to the desktop.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(buttons.first.hasFocus, isTrue);
    expect(outside.hasFocus, isFalse);
    // Home and End: the first and the last, as the viewer's and the web's.
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(buttons.last.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(buttons.first.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(escaped, 1);
  });

  // Ctrl+Alt+Home puts the keyboard on the bar, which then stays; once the
  // keyboard leaves it (a click on the desktop), it folds 3 s later, as the
  // viewer's (leftBar) and the web console's (Screen.svelte) do.
  testWidgets('the bar folds 3 s after the keyboard leaves it', (tester) async {
    final scope = FocusScopeNode(debugLabel: 'bar');
    addTearDown(scope.dispose);
    final outside = FocusNode(debugLabel: 'desktop');
    addTearDown(outside.dispose);
    var folded = 0;
    var hovered = false;
    final fold = BarFold(bar: scope, canFold: () => !hovered, fold: () => folded++);
    addTearDown(fold.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Focus(focusNode: outside, child: const SizedBox(width: 10, height: 10)),
              SessionToolbar(
                hostLabel: 'Studio',
                live: true,
                focus: scope,
                actions: <Widget>[
                  IconButton(onPressed: () {}, icon: const Icon(Icons.fullscreen), tooltip: 'Full Screen'),
                  IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert), tooltip: 'More'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final buttons = scope.traversalDescendants.toList();
    // Ctrl+Alt+Home: held, the keyboard on its first button.
    fold.hold();
    buttons.first.requestFocus();
    await tester.pump();
    // The pointer passing over and away while the keyboard is on it: stays.
    fold.later();
    await tester.pump(const Duration(seconds: 4));
    expect(folded, 0);
    // Along the bar: still on it, still there.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(seconds: 4));
    expect(folded, 0);
    // A click on the desktop: gone 3 s later, not before.
    outside.requestFocus();
    await tester.pump(const Duration(seconds: 2));
    expect(folded, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(folded, 1);
    // Left with the pointer over it (or a menu open): it waits for that.
    buttons.first.requestFocus();
    await tester.pump();
    hovered = true;
    outside.requestFocus();
    await tester.pump(const Duration(seconds: 4));
    expect(folded, 1);
  });

  test('AltGr+Home is not the chord (Windows reports AltGr as Ctrl and Alt)', () {
    const l = LogicalKeyboardKey.controlLeft, ar = LogicalKeyboardKey.altRight, al = LogicalKeyboardKey.altLeft;
    expect(altGrHeld(<LogicalKeyboardKey>{l, ar}, windows: true), isTrue);
    expect(altGrHeld(<LogicalKeyboardKey>{l, al}, windows: true), isFalse);
    expect(altGrHeld(<LogicalKeyboardKey>{l, ar}, windows: false), isFalse);
    expect(altGrHeld(<LogicalKeyboardKey>{LogicalKeyboardKey.altGraph}, windows: false), isTrue);
  });

  test('a release whose press the remote never had is dropped', () {
    final held = <PhysicalKeyboardKey, LogicalKeyboardKey>{
      PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
    };
    KeyUpEvent up(PhysicalKeyboardKey p, LogicalKeyboardKey l) =>
        KeyUpEvent(physicalKey: p, logicalKey: l, timeStamp: Duration.zero);
    // Esc that put the toolbar away, Home of the chord that opened it.
    expect(releaseNotHeld(held, up(PhysicalKeyboardKey.escape, LogicalKeyboardKey.escape)), isTrue);
    expect(releaseNotHeld(held, up(PhysicalKeyboardKey.home, LogicalKeyboardKey.home)), isTrue);
    // A key that is down there goes up there.
    expect(releaseNotHeld(held, up(PhysicalKeyboardKey.keyA, LogicalKeyboardKey.keyA)), isFalse);
    expect(
      releaseNotHeld(held, const KeyDownEvent(physicalKey: PhysicalKeyboardKey.home, logicalKey: LogicalKeyboardKey.home, timeStamp: Duration.zero)),
      isFalse,
    );
  });

  test('a shortcut key held down: its repeats and release stay here', () {
    // Ctrl+Alt+End held: End's repeats would reach the computer as End
    // pressed again, with no release to follow (it's swallowed).
    final swallow = <PhysicalKeyboardKey>{PhysicalKeyboardKey.end};
    const repeat = KeyRepeatEvent(physicalKey: PhysicalKeyboardKey.end, logicalKey: LogicalKeyboardKey.end, timeStamp: Duration.zero);
    const up = KeyUpEvent(physicalKey: PhysicalKeyboardKey.end, logicalKey: LogicalKeyboardKey.end, timeStamp: Duration.zero);
    expect(shortcutKeyEvent(swallow, repeat), isTrue);
    expect(shortcutKeyEvent(swallow, repeat), isTrue);
    expect(shortcutKeyEvent(swallow, up), isTrue);
    expect(swallow, isEmpty);
    // Then End is the computer's again.
    expect(shortcutKeyEvent(swallow, repeat), isFalse);
    expect(shortcutKeyEvent(swallow, up), isFalse);
    final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
    expect(app, contains('if (shortcutKeyEvent(_swallowUp, event)) {'));
  });

  test('holding Ctrl+Alt+End sends Ctrl+Alt+Del once, on every side', () {
    final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();
    final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
    expect(web, contains('if (!viewOnly && !e.repeat) ctrlAltDel();'));
    expect(web, contains("if (down && e.repeat && cadEnd && (e.code === 'End' || e.key === 'End')) { e.preventDefault(); return; }"));
    expect(viewer, contains('if (down && e.repeat && pageKeys.has(e.code)) { e.preventDefault(); return; }'));
  });

  test('Ctrl+Alt+Home opens the bar with the keyboard on it, on every side', () {
    final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
    final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();
    final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
    // Home isn't swallowed by the chord: focus moves to the bar a frame
    // later, so its release would never take it off the list again, and
    // the next Home on the desktop would stick down on the computer.
    final chord = app.substring(app.indexOf('if (chord && event.logicalKey == LogicalKeyboardKey.home) {'));
    expect(chord.substring(0, chord.indexOf('return KeyEventResult.handled;')), isNot(contains('_swallowUp')));
    expect(app, contains('if (releaseNotHeld(_heldKeys, event)) {'));
    expect(app, contains('_barFromKeys();'));
    expect(app, contains('focus: _barScope,\n                                  onEscape: _barAway,'));
    expect(web, contains('if (down && toolbarChord(e) && pictured) { e.preventDefault(); barFromKeys(); return; }'));
    expect(web, contains("if (e.key === 'Escape') { e.preventDefault(); closeBar(); refocus(); return; }"));
    expect(viewer, contains('if (down && toolbarChord(e) && !document.body.classList.contains(\'stated\')) {'));
    // The docs say so.
    expect(File('docs/input.md').readAsStringSync(), contains('Ctrl+Alt+Home'));
  });
}
