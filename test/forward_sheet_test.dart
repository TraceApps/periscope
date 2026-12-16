import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/forward/forward_logic.dart';
import 'package:periscope/features/forward/forward_sheet.dart';
import 'package:periscope/l10n/l10n.dart';

/// A session's forwards without a session: what the bridge would do.
class FakeForwards implements ForwardBackend {
  FakeForwards([List<ForwardRow>? rows]) : rows = rows ?? <ForwardRow>[];

  final List<ForwardRow> rows;
  final List<(String, int, int)> added = <(String, int, int)>[];

  /// The computer's word for the next add, when it says no.
  String? refuse;

  @override
  Future<ForwardRow> add(String host, int port, int local) async {
    added.add((host, port, local));
    if (refuse case final why?) throw why;
    final row = ForwardRow(id: rows.length + 1, local: local, host: host, port: port);
    rows.add(row);
    return row;
  }

  @override
  void stop(int id) => rows.removeWhere((r) => r.id == id);

  @override
  List<ForwardRow> list() => List<ForwardRow>.of(rows);

  @override
  int freePort(int port) => port < 1024 ? 8000 + port : port;
}

/// Recent, in memory.
class MemoryRecents extends ForwardRecents {
  MemoryRecents([List<RecentForward>? start]) : _list = start ?? <RecentForward>[];

  List<RecentForward> _list;

  @override
  Future<List<RecentForward>> of(String computer) async => _list;

  @override
  Future<void> remember(String computer, RecentForward f) async => _list = rememberForward(_list, f);
}

Future<void> _open(
  WidgetTester tester,
  FakeForwards backend, {
  String? verdict = 'local',
  ForwardRecents? recents,
}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 640,
            child: PortForwardingPanel(
              backend: backend,
              host: 'DESK-OFFICE',
              computer: 'c1',
              verdict: verdict,
              recents: recents ?? MemoryRecents(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The panel polls every second: gone before the test ends.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

void main() {
  testWidgets('a forward to this computer, the local port the same as its own', (tester) async {
    final backend = FakeForwards();
    await _open(tester, backend);
    expect(find.text('No ports forwarded yet.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '8080'), '3000');
    await tester.tap(find.text('Start Forwarding'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(backend.added, <(String, int, int)>[('localhost', 3000, 3000)]);
    expect(find.text('127.0.0.1:3000'), findsNothing, reason: 'shown with its target in one line');
    expect(find.textContaining('localhost:3000'), findsWidgets);
    expect(find.text('Listening'), findsOneWidget);
    // A web port: Open in Browser, and Copy Address, and Stop.
    expect(find.byTooltip('Open in Browser'), findsOneWidget);
    expect(find.byTooltip('Copy Address'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop'));
    await tester.pump(const Duration(seconds: 1));
    expect(backend.rows, isEmpty);
    await _close(tester);
  });

  testWidgets('a port below 1024 here is taken from 8000 up; a refusal is said in words', (tester) async {
    final backend = FakeForwards()..refuse = 'in-use';
    await _open(tester, backend);
    await tester.enterText(find.widgetWithText(TextFormField, '8080'), '80');
    await tester.tap(find.text('Start Forwarding'));
    await tester.pump();
    expect(backend.added.single, ('localhost', 80, 8080));
    expect(find.text('Port 8080 is in use on this device. Choose another.'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('another computer only where the computer allows it', (tester) async {
    final backend = FakeForwards();
    await _open(tester, backend);
    expect(find.textContaining('Allow Forwarding to Other Computers'), findsOneWidget);
    await tester.tap(find.text('Another Computer'));
    await tester.pump();
    expect(find.textContaining('A name or address'), findsNothing, reason: 'not offered');
    await _close(tester);

    await _open(tester, backend, verdict: 'lan');
    expect(find.textContaining('Allow Forwarding to Other Computers'), findsNothing);
    await tester.tap(find.text('Another Computer'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'A name or address, as DESK-OFFICE reaches it'), '192.0.2.20');
    await tester.enterText(find.widgetWithText(TextFormField, '8080'), '5432');
    await tester.tap(find.text('Start Forwarding'));
    await tester.pump();
    expect(backend.added.single, ('192.0.2.20', 5432, 5432));
    await _close(tester);
  });

  testWidgets('a bad port is said before anything is asked', (tester) async {
    final backend = FakeForwards();
    await _open(tester, backend);
    await tester.enterText(find.widgetWithText(TextFormField, '8080'), '70000');
    await tester.tap(find.text('Start Forwarding'));
    await tester.pump();
    expect(find.text('A port from 1 to 65535.'), findsOneWidget);
    expect(backend.added, isEmpty);
    await _close(tester);
  });

  testWidgets('not offered: why, and nothing to add', (tester) async {
    await _open(tester, FakeForwards(), verdict: 'off');
    expect(find.textContaining('Port Forwarding is turned off on DESK-OFFICE'), findsOneWidget);
    expect(find.text('Start Forwarding'), findsNothing);
    await _close(tester);
    await _open(tester, FakeForwards(), verdict: null);
    expect(find.text('Update the agent on DESK-OFFICE for port forwarding.'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('Recent fills the form, never starts one', (tester) async {
    final backend = FakeForwards();
    await _open(tester, backend, recents: MemoryRecents(<RecentForward>[const RecentForward(host: 'localhost', port: 5432, local: 15432)]));
    await tester.pump();
    await tester.tap(find.text('localhost:5432'));
    await tester.pump();
    expect(backend.added, isEmpty);
    final typed = tester.widgetList<TextFormField>(find.byType(TextFormField)).map((f) => f.controller?.text).toList();
    expect(typed, containsAll(<String>['5432', '15432']));
    await _close(tester);
  });

  testWidgets('a stopped forward says why, and goes with Dismiss', (tester) async {
    final backend = FakeForwards(<ForwardRow>[
      const ForwardRow(id: 1, local: 8080, host: 'localhost', port: 8080, connections: 2, sent: 2048, received: 5 * 1024 * 1024),
      const ForwardRow(id: 2, local: 15432, host: '192.0.2.20', port: 5432, stopped: 'others'),
    ]);
    await _open(tester, backend, verdict: 'lan');
    expect(find.textContaining('2 connections'), findsOneWidget);
    expect(find.textContaining('Stopped: Forwarding to other computers is off'), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump(const Duration(seconds: 1));
    expect(backend.rows.length, 1);
    await _close(tester);
  });
}
