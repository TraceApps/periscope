import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/terminal/terminal_tool_bar.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:xterm/xterm.dart' hide TerminalTheme;

void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    double fontSize = 13,
    TerminalTheme theme = TerminalTheme.periscope,
  }) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TerminalToolBar(
            fontSize: fontSize,
            onFontSize: (v) => calls.add('size $v'),
            theme: theme,
            onTheme: (t) => calls.add('theme ${t.name}'),
            onCopy: () => calls.add('copy'),
            onPaste: () => calls.add('paste'),
            onClear: () => calls.add('clear'),
          ),
        ),
      ),
    );
    return calls;
  }

  testWidgets('the tools come in the web terminal\'s order', (tester) async {
    await pump(tester);
    final xs = <double>[
      tester.getCenter(find.byTooltip('Smaller Text')).dx,
      tester.getCenter(find.byTooltip('Larger Text')).dx,
      tester.getCenter(find.byTooltip('Color Scheme')).dx,
      tester.getCenter(find.byTooltip('Copy Selection')).dx,
      tester.getCenter(find.byTooltip('Paste')).dx,
      tester.getCenter(find.byTooltip('Clear Screen')).dx,
    ];
    expect(xs, List<double>.of(xs)..sort());
    // As the web's buttons read.
    expect(find.text('A−'), findsOneWidget);
    expect(find.text('A+'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.byIcon(PsIcons.copy), findsOneWidget);
  });

  testWidgets('A− and A+ step the size, within its bounds', (tester) async {
    var calls = await pump(tester);
    await tester.tap(find.text('A+'));
    await tester.tap(find.text('A−'));
    expect(calls, <String>['size 14.0', 'size 12.0']);

    calls = await pump(tester, fontSize: terminalFontMin);
    await tester.tap(find.text('A−'));
    expect(calls, isEmpty);
    calls = await pump(tester, fontSize: terminalFontMax);
    await tester.tap(find.text('A+'));
    expect(calls, isEmpty);
  });

  testWidgets('the color scheme picker shows the one in use and changes it', (
    tester,
  ) async {
    final calls = await pump(tester, theme: TerminalTheme.nord);
    expect(find.text('Nord'), findsOneWidget);
    await tester.tap(find.byTooltip('Color Scheme'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<TerminalTheme>,
        'Solarized Light',
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, <String>['theme solarizedLight']);
  });

  testWidgets('copy, paste and clear do theirs', (tester) async {
    final calls = await pump(tester);
    await tester.tap(find.byTooltip('Copy Selection'));
    await tester.tap(find.text('Paste'));
    await tester.tap(find.text('Clear'));
    expect(calls, <String>['copy', 'paste', 'clear']);
  });

  test('clearing keeps the prompt line as the first line', () {
    final terminal = Terminal(maxLines: 100);
    terminal.resize(40, 5);
    for (var i = 0; i < 12; i++) {
      terminal.write('line $i\r\n');
    }
    terminal.write(r'me@box:~$ ');
    clearTerminal(terminal);
    final buffer = terminal.buffer;
    expect(buffer.lines.length, 5);
    expect(buffer.lines[0].getText().trimRight(), r'me@box:~$');
    for (var i = 1; i < 5; i++) {
      expect(buffer.lines[i].getText().trim(), isEmpty);
    }
    expect(buffer.cursorY, 0);
    expect(buffer.cursorX, 10);
  });
}
