import 'package:flutter/services.dart';

/// Maps Flutter keys to X11 keysyms, which is what RFB (and RDP's fallback
/// path) expects on the wire.
///
/// For printable characters the keysym *is* the Unicode codepoint for Latin-1,
/// and anything above that uses the 0x01000000 + codepoint form, so only the
/// non-printable keys need a table.
abstract final class Keysym {
  /// Named keys that have no character to derive a keysym from.
  static const Map<int, int> _named = <int, int>{
    0x00100000008: 0xFF08, // Backspace
    0x00100000009: 0xFF09, // Tab
    0x0010000000D: 0xFF0D, // Enter
    0x0010000001B: 0xFF1B, // Escape
    0x0010000007F: 0xFFFF, // Delete
    0x00100000104: 0xFF0D, // Numpad enter
    0x00100000301: 0xFF52, // Arrow up
    0x00100000302: 0xFF54, // Arrow down
    0x00100000303: 0xFF51, // Arrow left
    0x00100000304: 0xFF53, // Arrow right
    0x00100000305: 0xFF50, // Home
    0x00100000306: 0xFF57, // End
    0x00100000308: 0xFF55, // Page up
    0x00100000307: 0xFF56, // Page down
    0x00100000309: 0xFF63, // Insert
    0x00100000A: 0xFF0D, // Numpad enter alternate
  };

  /// Modifier and function keys, keyed by [LogicalKeyboardKey].
  static final Map<LogicalKeyboardKey, int> _special =
      <LogicalKeyboardKey, int>{
        LogicalKeyboardKey.backspace: 0xFF08,
        LogicalKeyboardKey.tab: 0xFF09,
        LogicalKeyboardKey.enter: 0xFF0D,
        LogicalKeyboardKey.numpadEnter: 0xFF0D,
        LogicalKeyboardKey.escape: 0xFF1B,
        LogicalKeyboardKey.delete: 0xFFFF,
        LogicalKeyboardKey.home: 0xFF50,
        LogicalKeyboardKey.arrowLeft: 0xFF51,
        LogicalKeyboardKey.arrowUp: 0xFF52,
        LogicalKeyboardKey.arrowRight: 0xFF53,
        LogicalKeyboardKey.arrowDown: 0xFF54,
        LogicalKeyboardKey.pageUp: 0xFF55,
        LogicalKeyboardKey.pageDown: 0xFF56,
        LogicalKeyboardKey.end: 0xFF57,
        LogicalKeyboardKey.insert: 0xFF63,
        LogicalKeyboardKey.f1: 0xFFBE,
        LogicalKeyboardKey.f2: 0xFFBF,
        LogicalKeyboardKey.f3: 0xFFC0,
        LogicalKeyboardKey.f4: 0xFFC1,
        LogicalKeyboardKey.f5: 0xFFC2,
        LogicalKeyboardKey.f6: 0xFFC3,
        LogicalKeyboardKey.f7: 0xFFC4,
        LogicalKeyboardKey.f8: 0xFFC5,
        LogicalKeyboardKey.f9: 0xFFC6,
        LogicalKeyboardKey.f10: 0xFFC7,
        LogicalKeyboardKey.f11: 0xFFC8,
        LogicalKeyboardKey.f12: 0xFFC9,
        LogicalKeyboardKey.shiftLeft: 0xFFE1,
        LogicalKeyboardKey.shiftRight: 0xFFE2,
        LogicalKeyboardKey.controlLeft: 0xFFE3,
        LogicalKeyboardKey.controlRight: 0xFFE4,
        LogicalKeyboardKey.altLeft: 0xFFE9,
        LogicalKeyboardKey.altRight: 0xFFEA,
        LogicalKeyboardKey.metaLeft: 0xFFEB,
        LogicalKeyboardKey.metaRight: 0xFFEC,
        LogicalKeyboardKey.capsLock: 0xFFE5,
      };

  /// Returns the keysym for [key], or null when there is nothing sensible to
  /// send. Sending a wrong keysym is worse than sending none: the remote end
  /// acts on it and the user cannot tell why.
  static int? forKey(LogicalKeyboardKey key) {
    final special = _special[key];
    if (special != null) return special;

    final named = _named[key.keyId];
    if (named != null) return named;

    final label = key.keyLabel;
    if (label.runes.length == 1) {
      // A letter key's label is its capital, but the keysym for the unshifted
      // key is the small letter. Sending the capital types one whether or not
      // shift is held.
      return forCodepoint(label.toLowerCase().runes.first);
    }
    return null;
  }

  /// The keysym that types [codepoint]. Latin-1 maps one to one; everything
  /// else uses the 0x01000000 + codepoint form.
  static int forCodepoint(int codepoint) {
    if (codepoint >= 0x20 && codepoint <= 0xFF) return codepoint;
    return switch (codepoint) {
      0x08 => 0xFF08, // BackSpace
      0x09 => 0xFF09, // Tab
      0x0A || 0x0D => 0xFF0D, // Return
      0x1B => 0xFF1B, // Escape
      _ => 0x01000000 + codepoint,
    };
  }

  /// RFB button mask: bit 0 left, bit 1 middle, bit 2 right, bits 3 and 4 are
  /// wheel up and down.
  static int buttonMask({
    bool left = false,
    bool middle = false,
    bool right = false,
    bool wheelUp = false,
    bool wheelDown = false,
  }) {
    var mask = 0;
    if (left) mask |= 1 << 0;
    if (middle) mask |= 1 << 1;
    if (right) mask |= 1 << 2;
    if (wheelUp) mask |= 1 << 3;
    if (wheelDown) mask |= 1 << 4;
    return mask;
  }
}
