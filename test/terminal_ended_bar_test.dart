// An ended terminal stays on screen under this bar (the web terminal's
// .ended-bar says and offers the same, in the same order).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/terminal/terminal_ended_bar.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  Future<List<String>> show(WidgetTester tester, TerminalEndedBar bar, {double width = 900}) async {
    tester.view.physicalSize = Size(width, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: Column(children: <Widget>[bar])),
      ),
    );
    return find.byType(Text).evaluate().map((e) => (e.widget as Text).data!).toList();
  }

  testWidgets('what happened, then leaving first and Reconnect last', (tester) async {
    final pressed = <String>[];
    final words = await show(
      tester,
      TerminalEndedBar(
        detail: 'The session ended.',
        onReconnect: () => pressed.add('reconnect'),
        onClose: () => pressed.add('close'),
        onEdit: () => pressed.add('edit'),
      ),
    );
    expect(words, <String>['The session ended.', 'Back to Computers', 'Edit Host', 'Reconnect']);
    expect(find.widgetWithText(FilledButton, 'Reconnect'), findsOneWidget);
    await tester.tap(find.text('Reconnect'));
    await tester.tap(find.text('Back to Computers'));
    expect(pressed, <String>['reconnect', 'close']);
  });

  testWidgets('Details shows the technical words; Wake and Connect comes last', (tester) async {
    final words = await show(
      tester,
      TerminalEndedBar(
        detail: 'The connection was lost.',
        technical: 'SocketException: No route to host',
        onReconnect: () {},
        onClose: () {},
        onWakeAndConnect: () {},
      ),
    );
    expect(words, <String>['The connection was lost.', 'Details', 'Back to Computers', 'Reconnect', 'Wake and Connect']);
    expect(find.text('SocketException: No route to host'), findsNothing);
    await tester.tap(find.text('Details'));
    await tester.pump();
    expect(find.text('SocketException: No route to host'), findsOneWidget);
    expect(find.text('Hide Details'), findsOneWidget);
  });

  testWidgets('fits a phone without overflowing', (tester) async {
    await show(
      tester,
      TerminalEndedBar(
        detail: 'The connection was lost.',
        technical: 'x',
        onReconnect: () {},
        onClose: () {},
        onEdit: () {},
        onWakeAndConnect: () {},
      ),
      width: 360,
    );
    expect(tester.takeException(), isNull);
  });

  test('the terminal stays in sight once ended, in the app and on the web', () {
    final app = File('lib/features/terminal/ssh_screen.dart').readAsStringSync();
    // The ended page only before it was ever in; after, the bar over the terminal.
    expect(app, contains('child: _failure != null && !_everConnected'));
    expect(app, contains('TerminalEndedBar('));
    expect(app, contains('readOnly: _failure != null'));
    final web = File('rust/crates/periscope-server/web/src/pages/TerminalSession.svelte').readAsStringSync();
    expect(web, contains("class:hidden={stage !== 'terminal' && !endedInView}"));
    // Reconnect and Cancel let go of the connection, never the terminal.
    final again = web.substring(web.indexOf('function again()'), web.indexOf('function answer()'));
    expect(again, isNot(contains('close()')));
    final stop = web.substring(web.indexOf('function stopRetrying()'), web.indexOf('function again()'));
    expect(stop, isNot(contains('close()')));
    // The same ways on, leaving first and Reconnect last.
    final bar = web.substring(web.indexOf('class="ended-bar"'), web.indexOf('{#if reconnecting}<Reconnecting'));
    var at = 0;
    for (final key in <String>['sessionDetails', 'sessionBackToComputers', 'sessionChangeSignIn', 'sessionReconnect']) {
      final next = bar.indexOf("t('$key')", at);
      expect(next, isNot(-1), reason: key);
      at = next;
    }
  });
}
