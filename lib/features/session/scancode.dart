import 'package:flutter/services.dart';

/// Maps physical keys to the PS/2 set 1 scancodes RDP carries.
///
/// RDP sends *where* a key is, not what it types, so the remote side applies
/// its own layout. That is why this keys off [PhysicalKeyboardKey] (a USB HID
/// usage) rather than the logical key or the character it produced. Extended
/// keys are encoded as `0xE0xx`, the form IronRDP's `Scancode::from_u16`
/// expects.
abstract final class Scancode {
  /// USB HID keyboard page (0x07) usage ID to set 1 scancode.
  static const Map<int, int> _byHidUsage = <int, int>{
    // Letters, A..Z.
    0x04: 0x1E, 0x05: 0x30, 0x06: 0x2E, 0x07: 0x20, 0x08: 0x12, 0x09: 0x21,
    0x0A: 0x22, 0x0B: 0x23, 0x0C: 0x17, 0x0D: 0x24, 0x0E: 0x25, 0x0F: 0x26,
    0x10: 0x32, 0x11: 0x31, 0x12: 0x18, 0x13: 0x19, 0x14: 0x10, 0x15: 0x13,
    0x16: 0x1F, 0x17: 0x14, 0x18: 0x16, 0x19: 0x2F, 0x1A: 0x11, 0x1B: 0x2D,
    0x1C: 0x15, 0x1D: 0x2C,
    // Digit row, 1..9 then 0.
    0x1E: 0x02, 0x1F: 0x03, 0x20: 0x04, 0x21: 0x05, 0x22: 0x06, 0x23: 0x07,
    0x24: 0x08, 0x25: 0x09, 0x26: 0x0A, 0x27: 0x0B,
    // Editing and punctuation.
    0x28: 0x1C, // Enter
    0x29: 0x01, // Escape
    0x2A: 0x0E, // Backspace
    0x2B: 0x0F, // Tab
    0x2C: 0x39, // Space
    0x2D: 0x0C, // Minus
    0x2E: 0x0D, // Equal
    0x2F: 0x1A, // Bracket left
    0x30: 0x1B, // Bracket right
    0x31: 0x2B, // Backslash
    0x32: 0x2B, // Non-US hash, same physical position on ISO boards
    0x33: 0x27, // Semicolon
    0x34: 0x28, // Quote
    0x35: 0x29, // Backquote
    0x36: 0x33, // Comma
    0x37: 0x34, // Period
    0x38: 0x35, // Slash
    0x39: 0x3A, // Caps lock
    // Function row.
    0x3A: 0x3B, 0x3B: 0x3C, 0x3C: 0x3D, 0x3D: 0x3E, 0x3E: 0x3F, 0x3F: 0x40,
    0x40: 0x41, 0x41: 0x42, 0x42: 0x43, 0x43: 0x44, 0x44: 0x57, 0x45: 0x58,
    // Navigation cluster, all extended.
    0x46: 0xE037, // Print screen
    0x47: 0x46, // Scroll lock
    0x49: 0xE052, // Insert
    0x4A: 0xE047, // Home
    0x4B: 0xE049, // Page up
    0x4C: 0xE053, // Delete
    0x4D: 0xE04F, // End
    0x4E: 0xE051, // Page down
    0x4F: 0xE04D, // Arrow right
    0x50: 0xE04B, // Arrow left
    0x51: 0xE050, // Arrow down
    0x52: 0xE048, // Arrow up
    // Numeric keypad.
    0x53: 0x45, // Num lock
    0x54: 0xE035, // Divide
    0x55: 0x37, // Multiply
    0x56: 0x4A, // Subtract
    0x57: 0x4E, // Add
    0x58: 0xE01C, // Enter
    0x59: 0x4F, 0x5A: 0x50, 0x5B: 0x51, 0x5C: 0x4B, 0x5D: 0x4C,
    0x5E: 0x4D, 0x5F: 0x47, 0x60: 0x48, 0x61: 0x49, 0x62: 0x52,
    0x63: 0x53, // Decimal
    0x64: 0x56, // Non-US backslash (ISO key left of Z)
    0x65: 0xE05D, // Context menu
    // Modifiers.
    0xE0: 0x1D, // Control left
    0xE1: 0x2A, // Shift left
    0xE2: 0x38, // Alt left
    0xE3: 0xE05B, // Meta left
    0xE4: 0xE01D, // Control right
    0xE5: 0x36, // Shift right
    0xE6: 0xE038, // Alt right
    0xE7: 0xE05C, // Meta right
  };

  /// HID usage page for keyboards, as it appears in the upper bits of
  /// [PhysicalKeyboardKey.usbHidUsage].
  static const int _keyboardPage = 0x00070000;

  /// Returns the scancode for [key], or null for keys with no set 1 code.
  ///
  /// A key with no mapping is dropped rather than approximated. Sending the
  /// wrong scancode is worse than sending none, because the remote end acts
  /// on it and the user cannot tell why.
  /// The key as a QEMU extended key event's XT keycode, for VNC servers
  /// that take keys by position: one byte as it is, an 0xE0-prefixed key
  /// with the high bit set (0xE04D is 0xCD). Print Screen and Pause have
  /// fixed values of their own. Null when there's no such key.
  static int? qemu(PhysicalKeyboardKey key) {
    if (key == PhysicalKeyboardKey.printScreen) return 0x54;
    if (key == PhysicalKeyboardKey.pause) return 0xC6;
    final code = forKey(key);
    if (code == null) return null;
    if (code < 0x80) return code;
    if (code & 0xFF00 == 0xE000 && code & 0xFF < 0x80) {
      return 0x80 | code & 0x7F;
    }
    return null;
  }

  static int? forKey(PhysicalKeyboardKey key) {
    final usage = key.usbHidUsage;
    if (usage & 0xFFFF0000 != _keyboardPage) return null;
    return _byHidUsage[usage & 0xFFFF];
  }

  /// Left Shift.
  static const int shift = 0x2A;

  /// The key and Shift state that type [rune] on a US keyboard, or null for
  /// a character that has no key there.
  ///
  /// Soft keyboard text goes to RDP servers as these ordinary key presses,
  /// as other clients send it. Unicode key events are the alternative, but
  /// krdp (KDE's server) mishandles their releases: the letter stays held
  /// and the desktop repeats it.
  static (int, bool)? forCharacterUs(int rune) {
    final c = String.fromCharCode(rune);
    final upper = rune >= 0x41 && rune <= 0x5A;
    final letter = _usLetters[upper ? c.toLowerCase() : c];
    if (letter != null) return (letter, upper);
    return _usPlain[c] ?? _usShifted[c];
  }

  static const Map<String, int> _usLetters = <String, int>{
    'q': 0x10,
    'w': 0x11,
    'e': 0x12,
    'r': 0x13,
    't': 0x14,
    'y': 0x15,
    'u': 0x16,
    'i': 0x17,
    'o': 0x18,
    'p': 0x19,
    'a': 0x1E,
    's': 0x1F,
    'd': 0x20,
    'f': 0x21,
    'g': 0x22,
    'h': 0x23,
    'j': 0x24,
    'k': 0x25,
    'l': 0x26,
    'z': 0x2C,
    'x': 0x2D,
    'c': 0x2E,
    'v': 0x2F,
    'b': 0x30,
    'n': 0x31,
    'm': 0x32,
  };

  static const Map<String, (int, bool)> _usPlain = <String, (int, bool)>{
    '1': (0x02, false),
    '2': (0x03, false),
    '3': (0x04, false),
    '4': (0x05, false),
    '5': (0x06, false),
    '6': (0x07, false),
    '7': (0x08, false),
    '8': (0x09, false),
    '9': (0x0A, false),
    '0': (0x0B, false),
    '-': (0x0C, false),
    '=': (0x0D, false),
    '[': (0x1A, false),
    ']': (0x1B, false),
    ';': (0x27, false),
    "'": (0x28, false),
    '`': (0x29, false),
    r'\': (0x2B, false),
    ',': (0x33, false),
    '.': (0x34, false),
    '/': (0x35, false),
    ' ': (0x39, false),
    '\t': (0x0F, false),
  };

  static const Map<String, (int, bool)> _usShifted = <String, (int, bool)>{
    '!': (0x02, true),
    '@': (0x03, true),
    '#': (0x04, true),
    r'$': (0x05, true),
    '%': (0x06, true),
    '^': (0x07, true),
    '&': (0x08, true),
    '*': (0x09, true),
    '(': (0x0A, true),
    ')': (0x0B, true),
    '_': (0x0C, true),
    '+': (0x0D, true),
    '{': (0x1A, true),
    '}': (0x1B, true),
    ':': (0x27, true),
    '"': (0x28, true),
    '~': (0x29, true),
    '|': (0x2B, true),
    '<': (0x33, true),
    '>': (0x34, true),
    '?': (0x35, true),
  };
}
