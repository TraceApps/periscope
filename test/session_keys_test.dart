import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/input/modifier_latch.dart';
import 'package:periscope/features/session/input/session_input.dart';
import 'package:periscope/features/session/keysym.dart';
import 'package:periscope/features/session/scancode.dart';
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

    test('keys with no character still reach a VNC server', () {
      // The key bar's PrtSc sent nothing on VNC before these were mapped.
      expect(Keysym.forKey(LogicalKeyboardKey.printScreen), 0xFF61);
      expect(Keysym.forKey(LogicalKeyboardKey.numLock), 0xFF7F);
      expect(Keysym.forKey(LogicalKeyboardKey.contextMenu), 0xFF67);
      expect(Keysym.forKey(LogicalKeyboardKey.f13), 0xFFCA);
      expect(Keysym.forKey(LogicalKeyboardKey.f24), 0xFFD5);
      expect(Keysym.forKey(LogicalKeyboardKey.numpad7), 0xFFB7);
      expect(Keysym.forKey(LogicalKeyboardKey.audioVolumeUp), 0x1008FF13);
      // Not AltGr: the character it types goes whole.
      expect(Keysym.forKey(LogicalKeyboardKey.altGraph), isNull);
    });

    test('keys by position for QEMU key events, as the spec encodes them', () {
      expect(Scancode.qemu(PhysicalKeyboardKey.keyA), 0x1E);
      // 0xE0 0x4D, right arrow.
      expect(Scancode.qemu(PhysicalKeyboardKey.arrowRight), 0xCD);
      expect(Scancode.qemu(PhysicalKeyboardKey.printScreen), 0x54);
      expect(Scancode.qemu(PhysicalKeyboardKey.pause), 0xC6);
    });

    test('back and forward are buttons 8 and 9', () {
      expect(Keysym.buttonMask(back: true), 1 << 7);
      expect(Keysym.buttonMask(forward: true), 1 << 8);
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

  group('typedCharacters', () {
    test('an emoji is one character, not two broken halves', () {
      expect(typedCharacters('a\u{1F600}b').toList(), ['a', '\u{1F600}', 'b']);
      // What the old loop did: two lone surrogates.
      expect('\u{1F600}'.split(''), hasLength(2));
      expect(typedCharacters('\u{1F600}').single.runes.single, 0x1F600);
      expect(typedCharacters('').toList(), isEmpty);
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
    Future<void> ime(String text) async {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump();
    }

    await ime('${s}h');
    await ime('${s}hi');
    await ime('${s}h');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();

    expect(events, <String>['text h', 'text i', 'backspace', 'enter']);
  });

  // Resets used to drop letters: the field reset during a pause, and the
  // keyboard's next edit, landing before it saw the reset, was lost. A slow
  // "hello" on the emulator arrived as "helo".
  testWidgets('slow typing with pauses sends every letter once', (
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
            onText: (t) => events.add(t),
            onBackspace: () => events.add('<'),
            onEnter: () => events.add('enter'),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();

    const s = SoftKeyboardCapture.sentinel;
    for (final t in <String>['h', 'he', 'hel', 'hell', 'hello']) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: '$s$t',
          selection: TextSelection.collapsed(offset: s.length + t.length),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(events.join(), 'hello');
  });

  // Backspacing nearly empties the field, which resets it; the keyboard's
  // next edit may still build on the text from before the reset.
  testWidgets('an edit that misses the reset is sent once', (tester) async {
    final events = <String>[];
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SoftKeyboardCapture(
            focusNode: focus,
            onText: (t) => events.add(t),
            onBackspace: () => events.add('<'),
            onEnter: () => events.add('enter'),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();

    Future<void> ime(String text) async {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump();
    }

    // Down to one character: that edit's backspaces go, then the reset.
    await ime(' ');
    final sent = events.length;
    expect(events.every((e) => e == '<'), isTrue);
    // Built on the one character the keyboard still thinks is there.
    await ime(' x');
    // Then on the reset text, once it arrives.
    await ime('${SoftKeyboardCapture.sentinel}y');
    expect(events.sublist(sent), <String>['x', 'y']);
  });
}
