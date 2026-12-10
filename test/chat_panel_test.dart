import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/chat/chat_view.dart';
import 'package:periscope/features/session/widgets/chat_panel.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final at = DateTime(2026, 9, 30, 21, 5);

  Future<List<String>> pump(
    WidgetTester tester,
    ChatController chat, {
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
            computer: 'Desk',
            controller: chat,
            onSend: (text) {
              sent.add(text);
              return true;
            },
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
    await pump(tester, ChatController());
    expect(find.text('Chat with Desk'), findsOneWidget);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(find.text('Message Desk'), findsOneWidget);
  });

  testWidgets('names and times without middle dots, Sending under the last', (
    tester,
  ) async {
    final chat = ChatController()
      ..add(ChatMessage(id: 'a', mine: false, from: 'Ann', text: 'Hello', at: at))
      ..add(ChatMessage(id: 'b', mine: true, from: '', text: 'One', at: at))
      ..add(ChatMessage(id: 'c', mine: true, from: '', text: 'Two', at: at));
    await pump(tester, chat);
    expect(find.text('Ann, 9:05 PM'), findsOneWidget);
    expect(find.text('You, 9:05 PM'), findsOneWidget);
    expect(find.textContaining(' · '), findsNothing);
    expect(find.text('Sending'), findsOneWidget);
    // Replying to whoever wrote.
    expect(find.text('Message Ann'), findsOneWidget);
    // An agent from before chat_live: acknowledged says nothing more.
    chat.acked('b');
    chat.acked('c');
    await tester.pump();
    expect(find.text('Sending'), findsNothing);
    expect(find.text('Sent'), findsNothing);
  });

  testWidgets('a live agent: Sent, then Seen, and typing dots', (tester) async {
    final typed = <bool>[];
    final seen = <String>[];
    var now = 0;
    final chat = ChatController(
      onTyping: typed.add,
      onSeen: seen.add,
      clock: () => now,
    )..live = true;
    chat.add(ChatMessage(id: 'a', mine: false, from: 'Ann', text: 'Hi', at: at));
    chat.add(ChatMessage(id: 'b', mine: true, from: '', text: 'Hey', at: at));
    await pump(tester, chat);
    expect(chat.unread, 1);
    chat.shown = true;
    expect(chat.unread, 0);
    expect(seen, <String>['a']);
    chat.acked('b');
    await tester.pump();
    expect(find.text('Sent'), findsOneWidget);
    chat.seen('b');
    await tester.pump();
    expect(find.text('Seen'), findsOneWidget);
    chat.typing(true);
    await tester.pump();
    expect(find.byType(TypingDots), findsOneWidget);
    now = 6000;
    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(TypingDots), findsNothing);
    // Typing here is said, and stopped once it's empty.
    await tester.enterText(find.byType(TextField), 'h');
    await tester.enterText(find.byType(TextField), '');
    expect(typed, <bool>[true, false]);
    // Theirs while it's in sight is Seen at once, once.
    chat.add(ChatMessage(id: 'c', mine: false, from: 'Ann', text: 'Ok', at: at));
    expect(seen, <String>['a', 'c']);
  });

  testWidgets('links show their address and copy is on a long press', (
    tester,
  ) async {
    final chat = ChatController()
      ..add(
        ChatMessage(
          id: 'a',
          mine: false,
          from: 'Ann',
          text: 'See docs.example.com/restart',
          at: at,
        ),
      );
    await pump(tester, chat);
    expect(find.text('See docs.example.com/restart', findRichText: true), findsOneWidget);
    await tester.longPress(find.byType(ChatBubble));
    await tester.pumpAndSettle();
    expect(find.text('Copy Text'), findsOneWidget);
  });

  testWidgets('Enter sends, Shift+Enter is a new line, blank is nothing', (
    tester,
  ) async {
    final sent = await pump(tester, ChatController());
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
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    expect(sent.last, 'And another');
  });

  testWidgets('Escape and the close button close it', (tester) async {
    var closed = 0;
    await pump(tester, ChatController(), onClose: () => closed++);
    await tester.tap(find.byTooltip('Close Chat'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 2);
  });
}
