import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/keyboard_layouts.dart';
import 'package:periscope/features/session/scancode.dart';

KeyStroke? s(RemoteLayout l, String c) => strokeFor(l, c.runes.single);

void main() {
  test('every table fills its rows exactly; AltGr rows never overrun', () {
    final lengths = rowLengths();
    for (final e in tableRows().entries) {
      final [plain, shift, altGr] = e.value;
      for (var r = 0; r < 4; r++) {
        expect(
          plain[r].runes.length,
          lengths[r],
          reason: '${e.key} plain row $r',
        );
        expect(
          shift[r].runes.length,
          lengths[r],
          reason: '${e.key} shift row $r',
        );
        expect(
          altGr[r].runes.length,
          lessThanOrEqualTo(lengths[r]),
          reason: '${e.key} AltGr row $r',
        );
      }
    }
  });

  test('US matches the map typing has used all along', () {
    for (var rune = 0x20; rune < 0x7F; rune++) {
      final old = Scancode.forCharacterUs(rune);
      final now = strokeFor(RemoteLayout.us, rune);
      expect(
        now == null ? null : (now.scancode, now.shift),
        old,
        reason: 'char ${String.fromCharCode(rune)}',
      );
      expect(now?.altGr ?? false, isFalse);
    }
  });

  test('every layout types every letter and digit', () {
    const must =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ';
    for (final l in RemoteLayout.values) {
      for (final c in must.runes) {
        expect(
          strokeFor(l, c),
          isNotNull,
          reason: '$l ${String.fromCharCode(c)}',
        );
      }
    }
  });

  test('no two characters share a key and modifiers within a layout', () {
    for (final l in RemoteLayout.values) {
      final seen = <KeyStroke, int>{};
      for (var rune = 0x20; rune < 0x250; rune++) {
        final k = strokeFor(l, rune);
        if (k == null) continue;
        expect(
          seen[k],
          isNull,
          reason:
              '$l: ${String.fromCharCode(rune)} and '
              '${String.fromCharCode(seen[k] ?? 0x20)} both on $k',
        );
        seen[k] = rune;
      }
    }
  });

  test('German: y and z swap, AltGr for @ and braces', () {
    expect(s(RemoteLayout.german, 'z'), const KeyStroke(0x15));
    expect(s(RemoteLayout.german, 'y'), const KeyStroke(0x2C));
    expect(s(RemoteLayout.german, 'Z'), const KeyStroke(0x15, shift: true));
    expect(s(RemoteLayout.german, '@'), const KeyStroke(0x10, altGr: true));
    expect(s(RemoteLayout.german, '{'), const KeyStroke(0x08, altGr: true));
    expect(s(RemoteLayout.german, '\\'), const KeyStroke(0x0C, altGr: true));
    expect(s(RemoteLayout.german, 'ß'), const KeyStroke(0x0C));
    expect(s(RemoteLayout.german, 'ö'), const KeyStroke(0x27));
    expect(s(RemoteLayout.german, '€'), const KeyStroke(0x12, altGr: true));
    // A dead key cannot type its own character.
    expect(s(RemoteLayout.german, '^'), isNull);
  });

  test('French: AZERTY, digits on Shift, ^ only where it is not dead', () {
    expect(s(RemoteLayout.french, 'a'), const KeyStroke(0x10));
    expect(s(RemoteLayout.french, 'q'), const KeyStroke(0x1E));
    expect(s(RemoteLayout.french, 'm'), const KeyStroke(0x27));
    expect(s(RemoteLayout.french, '1'), const KeyStroke(0x02, shift: true));
    expect(s(RemoteLayout.french, 'é'), const KeyStroke(0x03));
    expect(s(RemoteLayout.french, '@'), const KeyStroke(0x0B, altGr: true));
    expect(s(RemoteLayout.french, '^'), const KeyStroke(0x0A, altGr: true));
    expect(s(RemoteLayout.french, 'ê'), isNull, reason: 'dead key plus e');
  });

  test('UK: " and @ swap, £ on Shift+3', () {
    expect(s(RemoteLayout.uk, '"'), const KeyStroke(0x03, shift: true));
    expect(s(RemoteLayout.uk, '@'), const KeyStroke(0x28, shift: true));
    expect(s(RemoteLayout.uk, '£'), const KeyStroke(0x04, shift: true));
    expect(s(RemoteLayout.uk, '#'), const KeyStroke(0x2B));
    expect(s(RemoteLayout.uk, '\\'), const KeyStroke(0x56));
  });

  test('guesses from the device locale', () {
    expect(RemoteLayout.guessFor(const Locale('en', 'US')), RemoteLayout.us);
    expect(RemoteLayout.guessFor(const Locale('en', 'GB')), RemoteLayout.uk);
    expect(
      RemoteLayout.guessFor(const Locale('de', 'DE')),
      RemoteLayout.german,
    );
    expect(
      RemoteLayout.guessFor(const Locale('de', 'CH')),
      RemoteLayout.swissGerman,
    );
    expect(RemoteLayout.guessFor(const Locale('fr', 'CA')), RemoteLayout.us);
    expect(RemoteLayout.guessFor(const Locale('nb')), RemoteLayout.norwegian);
    expect(RemoteLayout.guessFor(const Locale('ja', 'JP')), RemoteLayout.us);
  });
}
