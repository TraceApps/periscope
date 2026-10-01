import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/session/widgets/chat_panel.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  Future<List<String>> pump(
    WidgetTester tester,
    ValueNotifier<List<ChatEntry>> entries, {
    VoidCallback? onClose,
  }) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatPanel(
            title: 'Chat with Desk',
            empty: 'Nothing yet',
            entries: entries,
            onSend: sent.add,
            onClose: onClose ?? () {},
          ),
        ),
      ),
    );
    await tester.pump();
    return sent;
  }

  testWidgets('says what chat is for before there is a message', (
    tester,
  ) async {
    await pump(tester, ValueNotifier<List<ChatEntry>>(<ChatEntry>[]));
    expect(find.text('Chat with Desk'), findsOneWidget);
    expect(find.text('Nothing yet'), findsOneWidget);
  });

  testWidgets('shows both sides, and a message still on its way', (
    tester,
  ) async {
    final at = DateTime(2026, 9, 30, 21, 5);
    await pump(
      tester,
      ValueNotifier<List<ChatEntry>>(<ChatEntry>[
        ChatEntry(id: 'a', mine: false, from: 'Ann', text: 'Hello', at: at),
        ChatEntry(
          id: 'b',
          mine: true,
          from: '',
          text: 'Taking over now',
          at: at,
          pending: true,
        ),
      ]),
    );
    expect(find.text('Hello'), findsOneWidget);
    expect(find.textContaining('Ann · '), findsOneWidget);
    expect(find.text('Taking over now'), findsOneWidget);
    expect(find.text('You · Sending…'), findsOneWidget);
  });

  testWidgets('Enter sends, Shift+Enter is a new line, blank is nothing', (
    tester,
  ) async {
    final sent = await pump(
      tester,
      ValueNotifier<List<ChatEntry>>(<ChatEntry>[]),
    );
    await tester.enterText(find.byType(TextField), '   ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, isEmpty);

    await tester.enterText(find.byType(TextField), 'One more thing');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(sent, <String>['One more thing']);
    // Cleared for the next.
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );

    // Shift+Enter isn't a send.
    await tester.enterText(find.byType(TextField), 'First line');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(sent, <String>['One more thing']);

    // The Send button too.
    await tester.enterText(find.byType(TextField), 'And another');
    await tester.tap(find.byTooltip('Send'));
    expect(sent.last, 'And another');
  });

  testWidgets('Escape and the close button close it', (tester) async {
    var closed = 0;
    await pump(
      tester,
      ValueNotifier<List<ChatEntry>>(<ChatEntry>[]),
      onClose: () => closed++,
    );
    await tester.tap(find.byTooltip('Close Chat'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 2);
  });
}
