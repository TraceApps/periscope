// The keys the terminal keeps for itself, and the ones the shell must get:
// Ctrl+A (start of line, the tmux and screen prefix) and Ctrl+V were taken
// by the terminal widget's own Select All and Paste.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/terminal/ssh_client_service.dart';
import 'package:periscope/features/terminal/terminal_tool_bar.dart';
import 'package:xterm/xterm.dart';

void main() {
  Future<(Terminal, List<String>)> open(WidgetTester tester) async {
    final terminal = Terminal();
    final sent = <String>[];
    terminal.onOutput = sent.add;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalView(
            terminal,
            autofocus: true,
            shortcuts: terminalShortcuts(TargetPlatform.linux),
          ),
        ),
      ),
    );
    await tester.pump();
    return (terminal, sent);
  }

  Future<void> chord(
    WidgetTester tester,
    List<LogicalKeyboardKey> held,
    LogicalKeyboardKey key,
  ) async {
    for (final k in held) {
      await tester.sendKeyDownEvent(k);
    }
    await tester.sendKeyEvent(key);
    for (final k in held.reversed) {
      await tester.sendKeyUpEvent(k);
    }
    await tester.pump();
  }

  // The clipboard as the platform would hold it.
  void clipboard(WidgetTester tester, Map<String, String?> held) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, Object?>{'text': held['text']};
        }
        if (call.method == 'Clipboard.setData') {
          held['text'] = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  testWidgets('Ctrl+A reaches the shell as 0x01', (tester) async {
    final (_, sent) = await open(tester);
    await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyA);
    expect(sent, <String>['\x01']);
  });

  testWidgets('Ctrl+V reaches the shell as 0x16 and pastes nothing', (
    tester,
  ) async {
    clipboard(tester, <String, String?>{'text': 'rm -rf surprise'});
    final (_, sent) = await open(tester);
    await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyV);
    await tester.pump(const Duration(milliseconds: 50));
    expect(sent, <String>['\x16']);
  });

  testWidgets('Ctrl+Shift+V and Shift+Insert paste', (tester) async {
    clipboard(tester, <String, String?>{'text': 'uptime'});
    final (_, sent) = await open(tester);
    await chord(
      tester,
      [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft],
      LogicalKeyboardKey.keyV,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(sent, <String>['uptime']);
    sent.clear();
    await chord(tester, [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.insert);
    await tester.pump(const Duration(milliseconds: 50));
    expect(sent, <String>['uptime']);
  });

  testWidgets('Ctrl+Shift+A selects everything (Ctrl+A is the shell\'s); Ctrl+Insert and Ctrl+Shift+C copy it', (tester) async {
    final held = <String, String?>{'text': 'before'};
    clipboard(tester, held);
    final terminal = Terminal();
    final controller = TerminalController();
    final sent = <String>[];
    terminal.onOutput = sent.add;
    terminal.write('uptime output');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TerminalView(terminal, controller: controller, autofocus: true, shortcuts: terminalShortcuts(TargetPlatform.linux)),
        ),
      ),
    );
    await tester.pump();
    expect(controller.selection, isNull);
    await chord(tester, [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.keyA);
    expect(controller.selection, isNotNull, reason: 'selected');
    expect(sent, isEmpty, reason: 'nothing typed into the shell');
    await chord(tester, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.insert);
    await tester.pump(const Duration(milliseconds: 50));
    expect(held['text'], contains('uptime output'));
    held['text'] = 'before';
    await chord(tester, [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.keyC);
    await tester.pump(const Duration(milliseconds: 50));
    expect(held['text'], contains('uptime output'));
    expect(sent, isEmpty);
  });

  test('the terminal screen uses these shortcuts', () {
    // The screen itself needs a live SSH server to show its terminal.
    final source = File('lib/features/terminal/ssh_screen.dart').readAsStringSync();
    expect(source, contains('shortcuts: terminalShortcuts()'));
  });

  test('Apple keyboards copy, paste and select on Command only', () {
    for (final k in terminalShortcuts(TargetPlatform.macOS).keys) {
      expect((k as SingleActivator).meta, isTrue);
      expect(k.control, isFalse);
    }
  });

  test('the key bar\'s Ctrl with an arrow sends the modified key', () {
    // What TerminalKeyBar sends (keyInput with the held modifiers); the web
    // key row builds the same (tests/term-keys.test.mjs). (Alt with an
    // arrow differs: the terminal widget's key table sends Ctrl's code for
    // it, where the web sends xterm's own for Alt; see BACKLOG.)
    final terminal = Terminal();
    final sent = <String>[];
    terminal.onOutput = sent.add;
    terminal.keyInput(TerminalKey.arrowLeft, ctrl: true);
    terminal.keyInput(TerminalKey.arrowRight, ctrl: true);
    terminal.keyInput(TerminalKey.home, ctrl: true);
    terminal.keyInput(TerminalKey.end, ctrl: true);
    terminal.keyInput(TerminalKey.pageUp, ctrl: true);
    expect(sent, <String>['\x1b[1;5D', '\x1b[1;5C', '\x1b[1;5H', '\x1b[1;5F', '\x1b[5;5~']);
  });

  group('shell output split across packets', () {
    // Each character alone and in a line, cut at every byte.
    const samples = <String>['é', '€', '│', '日本語', '😀', 'a│b😀c é'];
    for (final text in samples) {
      test('"$text" comes out whole wherever it is cut', () {
        final bytes = utf8.encode(text);
        for (var cut = 0; cut <= bytes.length; cut++) {
          final decoder = TerminalStreamDecoder();
          final got =
              decoder.convert(bytes.sublist(0, cut)) +
              decoder.convert(bytes.sublist(cut));
          expect(got, text, reason: 'cut at byte $cut');
        }
      });
    }

    test('a byte at a time', () {
      const text = 'htop ┌─┐ 😀 ü';
      final decoder = TerminalStreamDecoder();
      final got = utf8.encode(text).map((b) => decoder.convert(<int>[b])).join();
      expect(got, text);
    });

    test('bytes that are not text still show, as U+FFFD', () {
      final decoder = TerminalStreamDecoder();
      expect(decoder.convert(<int>[0x61, 0xff, 0x62]), 'a\u{FFFD}b');
    });

    test('each stream has its own: one never finishes the other', () {
      final out = TerminalStreamDecoder();
      final err = TerminalStreamDecoder();
      final euro = utf8.encode('€');
      expect(out.convert(euro.sublist(0, 1)), '');
      expect(err.convert(utf8.encode('x')), 'x');
      expect(out.convert(euro.sublist(1)), '€');
    });
  });
}
