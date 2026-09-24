import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/scancode.dart';

void main() {
  group('scancode', () {
    test('letters map to their set 1 positions', () {
      expect(Scancode.forKey(PhysicalKeyboardKey.keyA), 0x1E);
      expect(Scancode.forKey(PhysicalKeyboardKey.keyQ), 0x10);
      expect(Scancode.forKey(PhysicalKeyboardKey.keyZ), 0x2C);
    });

    test('the digit row runs 1..9 then 0', () {
      expect(Scancode.forKey(PhysicalKeyboardKey.digit1), 0x02);
      expect(Scancode.forKey(PhysicalKeyboardKey.digit9), 0x0A);
      expect(Scancode.forKey(PhysicalKeyboardKey.digit0), 0x0B);
    });

    test('navigation keys are extended', () {
      // Without the 0xE0 prefix the arrow keys become numeric keypad keys.
      expect(Scancode.forKey(PhysicalKeyboardKey.arrowUp), 0xE048);
      expect(Scancode.forKey(PhysicalKeyboardKey.arrowLeft), 0xE04B);
      expect(Scancode.forKey(PhysicalKeyboardKey.delete), 0xE053);
      expect(Scancode.forKey(PhysicalKeyboardKey.home), 0xE047);
    });

    test('left and right modifiers are distinct', () {
      expect(Scancode.forKey(PhysicalKeyboardKey.controlLeft), 0x1D);
      expect(Scancode.forKey(PhysicalKeyboardKey.controlRight), 0xE01D);
      expect(Scancode.forKey(PhysicalKeyboardKey.altLeft), 0x38);
      expect(Scancode.forKey(PhysicalKeyboardKey.altRight), 0xE038);
      expect(Scancode.forKey(PhysicalKeyboardKey.metaLeft), 0xE05B);
    });

    test('essential editing keys are present', () {
      expect(Scancode.forKey(PhysicalKeyboardKey.enter), 0x1C);
      expect(Scancode.forKey(PhysicalKeyboardKey.escape), 0x01);
      expect(Scancode.forKey(PhysicalKeyboardKey.backspace), 0x0E);
      expect(Scancode.forKey(PhysicalKeyboardKey.tab), 0x0F);
      expect(Scancode.forKey(PhysicalKeyboardKey.space), 0x39);
    });

    test('F11 and F12 break the F1-F10 sequence', () {
      // F1..F10 are contiguous from 0x3B, but F11 and F12 were added later
      // and live at 0x57 and 0x58. An off-by-one table gets these wrong.
      expect(Scancode.forKey(PhysicalKeyboardKey.f1), 0x3B);
      expect(Scancode.forKey(PhysicalKeyboardKey.f10), 0x44);
      expect(Scancode.forKey(PhysicalKeyboardKey.f11), 0x57);
      expect(Scancode.forKey(PhysicalKeyboardKey.f12), 0x58);
    });

    test('keys outside the keyboard usage page are dropped', () {
      // Consumer-page keys such as media controls have no set 1 scancode.
      expect(Scancode.forKey(PhysicalKeyboardKey.mediaPlayPause), isNull);
    });
  });

  group('typing text on a US layout', () {
    (int, bool)? of(String c) => Scancode.forCharacterUs(c.runes.single);

    test('letters, with Shift for capitals', () {
      expect(of('a'), (0x1E, false));
      expect(of('A'), (0x1E, true));
      expect(of('l'), (0x26, false));
      expect(of('Z'), (0x2C, true));
    });

    test('digits, their shifted symbols, and punctuation', () {
      expect(of('1'), (0x02, false));
      expect(of('!'), (0x02, true));
      expect(of('0'), (0x0B, false));
      expect(of(')'), (0x0B, true));
      expect(of('@'), (0x03, true));
      expect(of(' '), (0x39, false));
      expect(of('\\'), (0x2B, false));
      expect(of('|'), (0x2B, true));
      expect(of('?'), (0x35, true));
    });

    test('characters with no US key are left to Unicode', () {
      expect(of('é'), isNull);
      expect(of('€'), isNull);
      expect(of('日'), isNull);
    });
  });
}
