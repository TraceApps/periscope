import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/modifier_latch.dart';
import 'package:periscope/features/session/input/session_input.dart';
import 'package:periscope/features/session/keysym.dart';
import 'package:periscope/features/session/widgets/soft_keyboard.dart';

void main() {
  group('Keysym', () {
    test('letter keys send the small letter, not the capital', () {
      // A capital keysym types a capital whether or not shift is held, which
      // made every VNC letter come out upper case.
      expect(Keysym.forKey(LogicalKeyboardKey.keyA), 0x61);
      expect(Keysym.forKey(LogicalKeyboardKey.keyZ), 0x7A);
    });

    test('codepoints: Latin-1 direct, the rest in the Unicode range', () {
      expect(Keysym.forCodepoint(0x41), 0x41);
      expect(Keysym.forCodepoint(0xE9), 0xE9);
      expect(Keysym.forCodepoint(0x20AC), 0x010020AC);
    });

    test('control characters map to their named keys', () {
      expect(Keysym.forCodepoint(0x0A), 0xFF0D);
      expect(Keysym.forCodepoint(0x08), 0xFF08);
      expect(Keysym.forCodepoint(0x09), 0xFF09);
    });
  });

  group('RemoteKey', () {
    test('shortcut characters resolve to their US key', () {
      expect(
        RemoteKey.forShortcutChar('c')!.physical,
        PhysicalKeyboardKey.keyC,
      );
      expect(
        RemoteKey.forShortcutChar('C')!.physical,
        PhysicalKeyboardKey.keyC,
      );
      expect(
        RemoteKey.forShortcutChar('7')!.physical,
        PhysicalKeyboardKey.digit7,
      );
    });

    test('characters whose key moves between layouts are not guessed', () {
      expect(RemoteKey.forShortcutChar('/'), isNull);
      expect(RemoteKey.forShortcutChar('é'), isNull);
    });
  });

  group('SoftKeyboardEdit', () {
    const s = SoftKeyboardCapture.sentinel;

    test('typing appends', () {
      final e = SoftKeyboardEdit.diff(s, '${s}a');
      expect(e.backspaces, 0);
      expect(e.inserted, 'a');
    });

    test('backspace removes a sentinel character', () {
      final e = SoftKeyboardEdit.diff(s, s.substring(1));
      expect(e.backspaces, 1);
      expect(e.inserted, '');
    });

    test('a replacement is deletions then insertion', () {
      final e = SoftKeyboardEdit.diff('${s}teh', '${s}the');
      expect(e.backspaces, 2);
      expect(e.inserted, 'he');
    });
  });

  group('ModifierLatch', () {
    late List<String> sent;
    late ModifierLatch latch;

    setUp(() {
      sent = <String>[];
      latch = ModifierLatch((key, {required down}) {
        sent.add('${key.logical.keyLabel} ${down ? 'down' : 'up'}');
      });
    });

    test('cycles off, once, locked, off and holds the key while latched', () {
      latch.cycle(RemoteKey.control);
      expect(latch.stateOf(RemoteKey.control), LatchState.once);
      latch.cycle(RemoteKey.control);
      expect(latch.stateOf(RemoteKey.control), LatchState.locked);
      latch.cycle(RemoteKey.control);
      expect(latch.stateOf(RemoteKey.control), LatchState.off);
      // One press and one release for the whole cycle, not one per step.
      expect(sent, <String>['Control Left down', 'Control Left up']);
    });

    test('once lets go after the next key; locked stays', () {
      latch
        ..cycle(RemoteKey.control)
        ..cycle(RemoteKey.shift)
        ..cycle(RemoteKey.shift)
        ..consumeOnce();
      expect(latch.isHeld(RemoteKey.control), isFalse);
      expect(latch.isHeld(RemoteKey.shift), isTrue);
      expect(sent.last, 'Control Left up');
    });

    test('changing sender releases everything on the old one', () {
      latch
        ..cycle(RemoteKey.alt)
        ..cycle(RemoteKey.alt)
        ..sender = null;
      expect(latch.any, isFalse);
      expect(sent.last, 'Alt Left up');
    });
  });

  testWidgets('soft keyboard capture reports typing, backspace and enter', (
    tester,
  ) async {
    final events = <String>[];
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SoftKeyboardCapture(
            focusNode: focus,
            onText: (t) => events.add('text $t'),
            onBackspace: () => events.add('backspace'),
            onEnter: () => events.add('enter'),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();

    const s = SoftKeyboardCapture.sentinel;
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '${s}hi',
        selection: TextSelection.collapsed(offset: 6),
      ),
    );
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '   ',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();

    expect(events, <String>['text hi', 'backspace', 'enter']);
  });
}
