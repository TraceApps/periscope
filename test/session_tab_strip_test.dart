import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/sessions/session_manager.dart';
import 'package:periscope/features/sessions/tab_strip.dart';
import 'package:periscope/l10n/l10n.dart';

/// Session tabs moved and grouped by hand, as a person would.
void main() {
  Host host(String name) => Host(
    id: name,
    label: name,
    address: '192.0.2.1',
    protocol: Protocol.ssh,
    port: 22,
  );

  Future<SessionManager> pump(
    WidgetTester tester, {
    List<String> names = const <String>['Alpha', 'Bravo', 'Charlie', 'Delta'],
    double width = 900,
  }) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final m = SessionManager();
    for (final n in names) {
      m.open(host(n), SessionKind.terminal);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Align(
          alignment: Alignment.topCenter,
          child: ListenableBuilder(
            listenable: m,
            builder: (_, _) =>
                SessionTabStrip(selectedId: m.selectedId, manager: m),
          ),
        ),
      ),
    );
    return m;
  }

  String order(SessionManager m) => <String>[
    for (final s in m.sessions)
      '${s.host.label[0]}${m.groupOf(s.id)?.name ?? ''}',
  ].join(' ');

  Future<void> drag(
    WidgetTester tester,
    Finder what,
    Offset to, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final from = tester.getCenter(what);
    final g = await tester.startGesture(from, kind: kind);
    if (kind == PointerDeviceKind.touch) {
      await tester.pump(const Duration(milliseconds: 600));
    }
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  Offset leftOf(WidgetTester t, String name) =>
      t.getTopLeft(find.text(name)) + const Offset(2, 8);
  Offset rightOf(WidgetTester t, String name) =>
      t.getTopRight(find.text(name)) + const Offset(20, 8);

  Future<void> menu(WidgetTester tester, String on, String pick) async {
    await tester.tap(find.text(on), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text(pick));
    await tester.pumpAndSettle();
  }

  testWidgets('a mouse drags a tab to a new place', (tester) async {
    final m = await pump(tester);
    final on = m.selectedId;
    await drag(tester, find.text('Alpha'), rightOf(tester, 'Charlie'));
    expect(order(m), 'B C A D');
    expect(m.selectedId, on, reason: 'moving a tab opens nothing');
    await drag(tester, find.text('Delta'), leftOf(tester, 'Bravo'));
    expect(order(m), 'D B C A');
  });

  testWidgets('by touch a long press drags, and held still it is the menu', (
    tester,
  ) async {
    final m = await pump(tester);
    await drag(
      tester,
      find.text('Alpha'),
      rightOf(tester, 'Bravo'),
      kind: PointerDeviceKind.touch,
    );
    expect(order(m), 'B A C D');
    await tester.longPress(find.text('Charlie'));
    await tester.pumpAndSettle();
    expect(find.text('Move Left'), findsOneWidget);
    await tester.tap(find.text('Move Left'));
    await tester.pumpAndSettle();
    expect(order(m), 'B C A D');
  });

  testWidgets('a group: named, joined, put away, moved, ungrouped', (
    tester,
  ) async {
    final m = await pump(tester);
    await tester.tap(find.text('Alpha'));
    await menu(tester, 'Bravo', 'New Group');
    await tester.enterText(find.byType(TextField), 'Work');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(order(m), 'A BWork C D');

    await menu(tester, 'Delta', 'Add to Work');
    expect(order(m), 'A BWork DWork C');

    // Put away: only its name and how many, until it's opened again.
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();
    expect(find.text('Bravo'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    // Dropped on its name, a tab joins it.
    await drag(tester, find.text('Charlie'), rightOf(tester, 'Work'));
    expect(order(m), 'A BWork DWork CWork');
    // Its tab on screen stays in sight.
    m.select(m.sessions[2].id);
    await tester.pumpAndSettle();
    expect(find.text('Delta'), findsOneWidget);
    expect(find.text('Bravo'), findsNothing);
    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();

    await drag(tester, find.text('Work'), leftOf(tester, 'Alpha'));
    expect(order(m), 'BWork DWork CWork A');
    await menu(tester, 'Work', 'Ungroup Tabs');
    expect(order(m), 'B D C A');
    expect(m.groups, isEmpty);
  });

  testWidgets('dragged out of its group, a tab leaves it', (tester) async {
    final m = await pump(tester);
    final group = m.newGroup(m.sessions[0].id, name: 'W', color: 'Mint');
    m.arrange(<({String id, int? group})>[
      for (final (i, t) in m.places.indexed)
        (id: t.id, group: i < 2 ? group.id : null),
    ]);
    await tester.pumpAndSettle();
    expect(order(m), 'AW BW C D');
    await drag(tester, find.text('Bravo'), rightOf(tester, 'Delta'));
    expect(order(m), 'AW C D B');
    // Its last tab closed, the group is gone.
    m.close(m.sessions.first.id);
    expect(m.groups, isEmpty);
  });

  testWidgets('Shift+F10 opens the menu of the tab with the keyboard', (
    tester,
  ) async {
    final m = await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('Move Left'), findsNothing, reason: 'the first tab');
    await tester.tap(find.text('Move Right'));
    await tester.pumpAndSettle();
    expect(order(m), 'B A C D');
  });

  testWidgets('a drag held at the end scrolls to the rest', (tester) async {
    final m = await pump(
      tester,
      width: 380,
      names: <String>['Alpha', for (var i = 0; i < 9; i++) 'Host $i'],
    );
    final g = await tester.startGesture(
      tester.getCenter(find.text('Alpha')),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    await g.moveTo(const Offset(378, 20));
    for (var i = 0; i < 400; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(m.sessions.last.host.label, 'Alpha');
  });
}
