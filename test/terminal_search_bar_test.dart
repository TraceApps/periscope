import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/terminal/terminal_search.dart';
import 'package:periscope/features/terminal/terminal_search_bar.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:xterm/xterm.dart';

void main() {
  testWidgets('type, step with Enter and Shift+Enter, close with Esc', (
    t,
  ) async {
    final terminal = Terminal(maxLines: 100)..resize(40, 10);
    terminal.write('error one\r\nok\r\nerror two\r\nerror three\r\n');
    final controller = TerminalController();
    final search = TerminalSearch(terminal: terminal, controller: controller);
    final field = TextEditingController();
    final focus = FocusNode();
    var closed = 0;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: TerminalSearchBar(
            search: search,
            field: field,
            focusNode: focus,
            onClose: () => closed++,
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), 'error');
    await t.pump();
    expect(find.text('3 of 3'), findsOneWidget, reason: 'the newest first');

    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(find.text('2 of 3'), findsOneWidget);

    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(find.text('3 of 3'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'nowhere');
    await t.pump();
    expect(find.text('No Matches'), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);

    search.dispose();
    controller.dispose();
    field.dispose();
    focus.dispose();
  });
}
