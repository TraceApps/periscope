import 'package:flutter/services.dart';

import '../../../src/rust/api/rdp.dart' as rdp;
import '../../../src/rust/api/vnc.dart' as vnc;
import '../keysym.dart';
import '../scancode.dart';
import 'key_pacer.dart';
import '../keyboard_layouts.dart';

/// A key as both protocols need it: VNC sends what the key means (a keysym
/// from the logical key), RDP sends where it is (a scancode from the physical
/// key). Anything that synthesizes keys, like the special-keys bar, has to
/// supply both.
class RemoteKey {
  const RemoteKey(this.physical, this.logical);

  final PhysicalKeyboardKey physical;
  final LogicalKeyboardKey logical;

  @override
  bool operator ==(Object other) =>
      other is RemoteKey &&
      other.physical == physical &&
      other.logical == logical;

  @override
  int get hashCode => Object.hash(physical, logical);

  static const escape = RemoteKey(
    PhysicalKeyboardKey.escape,
    LogicalKeyboardKey.escape,
  );
  static const tab = RemoteKey(PhysicalKeyboardKey.tab, LogicalKeyboardKey.tab);
  static const enter = RemoteKey(
    PhysicalKeyboardKey.enter,
    LogicalKeyboardKey.enter,
  );
  static const backspace = RemoteKey(
    PhysicalKeyboardKey.backspace,
    LogicalKeyboardKey.backspace,
  );
  static const delete = RemoteKey(
    PhysicalKeyboardKey.delete,
    LogicalKeyboardKey.delete,
  );
  static const insert = RemoteKey(
    PhysicalKeyboardKey.insert,
    LogicalKeyboardKey.insert,
  );
  static const home = RemoteKey(
    PhysicalKeyboardKey.home,
    LogicalKeyboardKey.home,
  );
  static const end = RemoteKey(PhysicalKeyboardKey.end, LogicalKeyboardKey.end);
  static const pageUp = RemoteKey(
    PhysicalKeyboardKey.pageUp,
    LogicalKeyboardKey.pageUp,
  );
  static const pageDown = RemoteKey(
    PhysicalKeyboardKey.pageDown,
    LogicalKeyboardKey.pageDown,
  );
  static const arrowUp = RemoteKey(
    PhysicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowUp,
  );
  static const arrowDown = RemoteKey(
    PhysicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowDown,
  );
  static const arrowLeft = RemoteKey(
    PhysicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowLeft,
  );
  static const arrowRight = RemoteKey(
    PhysicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowRight,
  );
  static const printScreen = RemoteKey(
    PhysicalKeyboardKey.printScreen,
    LogicalKeyboardKey.printScreen,
  );
  static const control = RemoteKey(
    PhysicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlLeft,
  );
  static const alt = RemoteKey(
    PhysicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altLeft,
  );
  static const shift = RemoteKey(
    PhysicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftLeft,
  );
  static const meta = RemoteKey(
    PhysicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaLeft,
  );

  static const List<RemoteKey> functionKeys = <RemoteKey>[
    RemoteKey(PhysicalKeyboardKey.f1, LogicalKeyboardKey.f1),
    RemoteKey(PhysicalKeyboardKey.f2, LogicalKeyboardKey.f2),
    RemoteKey(PhysicalKeyboardKey.f3, LogicalKeyboardKey.f3),
    RemoteKey(PhysicalKeyboardKey.f4, LogicalKeyboardKey.f4),
    RemoteKey(PhysicalKeyboardKey.f5, LogicalKeyboardKey.f5),
    RemoteKey(PhysicalKeyboardKey.f6, LogicalKeyboardKey.f6),
    RemoteKey(PhysicalKeyboardKey.f7, LogicalKeyboardKey.f7),
    RemoteKey(PhysicalKeyboardKey.f8, LogicalKeyboardKey.f8),
    RemoteKey(PhysicalKeyboardKey.f9, LogicalKeyboardKey.f9),
    RemoteKey(PhysicalKeyboardKey.f10, LogicalKeyboardKey.f10),
    RemoteKey(PhysicalKeyboardKey.f11, LogicalKeyboardKey.f11),
    RemoteKey(PhysicalKeyboardKey.f12, LogicalKeyboardKey.f12),
  ];

  static final Map<String, RemoteKey> _byChar = _buildCharMap();

  static Map<String, RemoteKey> _buildCharMap() {
    const letters = 'abcdefghijklmnopqrstuvwxyz';
    final physicalLetters = <PhysicalKeyboardKey>[
      PhysicalKeyboardKey.keyA,
      PhysicalKeyboardKey.keyB,
      PhysicalKeyboardKey.keyC,
      PhysicalKeyboardKey.keyD,
      PhysicalKeyboardKey.keyE,
      PhysicalKeyboardKey.keyF,
      PhysicalKeyboardKey.keyG,
      PhysicalKeyboardKey.keyH,
      PhysicalKeyboardKey.keyI,
      PhysicalKeyboardKey.keyJ,
      PhysicalKeyboardKey.keyK,
      PhysicalKeyboardKey.keyL,
      PhysicalKeyboardKey.keyM,
      PhysicalKeyboardKey.keyN,
      PhysicalKeyboardKey.keyO,
      PhysicalKeyboardKey.keyP,
      PhysicalKeyboardKey.keyQ,
      PhysicalKeyboardKey.keyR,
      PhysicalKeyboardKey.keyS,
      PhysicalKeyboardKey.keyT,
      PhysicalKeyboardKey.keyU,
      PhysicalKeyboardKey.keyV,
      PhysicalKeyboardKey.keyW,
      PhysicalKeyboardKey.keyX,
      PhysicalKeyboardKey.keyY,
      PhysicalKeyboardKey.keyZ,
    ];
    final logicalLetters = <LogicalKeyboardKey>[
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyE,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyG,
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.keyI,
      LogicalKeyboardKey.keyJ,
      LogicalKeyboardKey.keyK,
      LogicalKeyboardKey.keyL,
      LogicalKeyboardKey.keyM,
      LogicalKeyboardKey.keyN,
      LogicalKeyboardKey.keyO,
      LogicalKeyboardKey.keyP,
      LogicalKeyboardKey.keyQ,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyT,
      LogicalKeyboardKey.keyU,
      LogicalKeyboardKey.keyV,
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.keyX,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.keyZ,
    ];
    final physicalDigits = <PhysicalKeyboardKey>[
      PhysicalKeyboardKey.digit0,
      PhysicalKeyboardKey.digit1,
      PhysicalKeyboardKey.digit2,
      PhysicalKeyboardKey.digit3,
      PhysicalKeyboardKey.digit4,
      PhysicalKeyboardKey.digit5,
      PhysicalKeyboardKey.digit6,
      PhysicalKeyboardKey.digit7,
      PhysicalKeyboardKey.digit8,
      PhysicalKeyboardKey.digit9,
    ];
    final logicalDigits = <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    return <String, RemoteKey>{
      for (var i = 0; i < letters.length; i++)
        letters[i]: RemoteKey(physicalLetters[i], logicalLetters[i]),
      for (var i = 0; i < 10; i++)
        '$i': RemoteKey(physicalDigits[i], logicalDigits[i]),
      ' ': const RemoteKey(PhysicalKeyboardKey.space, LogicalKeyboardKey.space),
    };
  }

  /// The key that types [char] on a US layout, for shortcuts like Ctrl+C typed
  /// on a soft keyboard. Only letters, digits and space: beyond those, layouts
  /// disagree about where a character lives and guessing would press the
  /// wrong key.
  static RemoteKey? forShortcutChar(String char) => _byChar[char.toLowerCase()];
}

/// Everything a session screen can send, independent of protocol.
///
/// Positions are in remote desktop pixels. Button bits follow RFB: bit 0 left,
/// bit 1 middle, bit 2 right.
abstract class SessionInput {
  SessionInput(this.textureId);

  final int textureId;

  int _buttons = 0;
  Offset _position = Offset.zero;

  /// Watching only: nothing goes to the remote. Keys go unhandled, so the
  /// app's own shortcuts still work. Switch it on only with nothing held,
  /// or the remote keeps it held.
  bool viewOnly = false;

  int get buttons => _buttons;
  Offset get position => _position;

  factory SessionInput.vnc(int textureId) = _VncInput;
  factory SessionInput.rdp(int textureId) = _RdpInput;

  /// A move went to the remote (a mouse, a touch trackpad, a tap), for
  /// Follow Remote Cursor: a monitor picked by hand no longer holds
  /// following off. Not for what's held back (View Only, Draw).
  void Function()? onMoved;

  void moveTo(Offset remote) {
    _position = remote;
    if (viewOnly) return;
    onMoved?.call();
    _sendPosition();
  }

  /// A captured mouse moved by [dx], [dy] (its own movement, unscaled):
  /// the pointer moved by as much within [desktop]. RDP sends the movement
  /// itself, where the server takes it.
  void moveBy(double dx, double dy, Size desktop) => moveTo(_movedBy(dx, dy, desktop));

  Offset _movedBy(double dx, double dy, Size desktop) => Offset(
    (_position.dx + dx).clamp(0, desktop.width < 1 ? 0 : desktop.width - 1).toDouble(),
    (_position.dy + dy).clamp(0, desktop.height < 1 ? 0 : desktop.height - 1).toDouble(),
  );

  /// Applies a whole button mask, sending only what changed.
  void setButtons(int mask) {
    if (viewOnly) return;
    final previous = _buttons;
    _buttons = mask;
    _sendButtons(previous, mask);
  }

  void press(int bit) => setButtons(_buttons | (1 << bit));
  void release(int bit) => setButtons(_buttons & ~(1 << bit));

  void click(int bit) {
    press(bit);
    release(bit);
  }

  /// Wheel motion in notches; fractions are allowed where the protocol can
  /// carry them. Positive [dy] scrolls up (away from the user).
  void wheel({double dy = 0, double dx = 0});

  void key(RemoteKey key, {required bool down});

  /// A key event from a physical keyboard.
  bool keyEvent(KeyEvent event);

  /// Typed text with no key behind it, such as a soft keyboard produces.
  void text(String text);

  /// Whether RDP text goes as Unicode characters rather than the key
  /// presses that type it on a US keyboard. Read at every send, so a change
  /// in Settings applies at once.
  bool Function() unicodeText = () => false;

  /// The remote's keyboard layout, which decides the keys typed text goes
  /// as over RDP.
  RemoteLayout Function() layout = () => RemoteLayout.us;

  /// Offers text to the remote clipboard.
  void clipboard(String text);

  void tap(RemoteKey k) {
    key(k, down: true);
    key(k, down: false);
  }

  /// [event]'s key pressed and released, for a key event that stands for a
  /// whole keystroke (an on-screen keyboard's Backspace, say). Returns
  /// whether the key could be sent.
  bool tapEvent(KeyEvent event) {
    if (!keyEvent(event)) return false;
    keyEvent(
      KeyUpEvent(
        physicalKey: event.physicalKey,
        logicalKey: event.logicalKey,
        timeStamp: event.timeStamp,
      ),
    );
    return true;
  }

  /// Presses [modifiers] in order, taps [key], releases them in reverse.
  void chord(List<RemoteKey> modifiers, RemoteKey k) {
    for (final m in modifiers) {
      key(m, down: true);
    }
    tap(k);
    for (final m in modifiers.reversed) {
      key(m, down: false);
    }
  }

  void _sendPosition();
  void _sendButtons(int previous, int now);
}

int _clampCoord(double v) => v.round().clamp(0, 0xFFFF);

class _VncInput extends SessionInput {
  _VncInput(super.textureId);

  double _wheelY = 0;
  double _wheelX = 0;

  @override
  void _sendPosition() => _pointer(_buttons);

  @override
  void _sendButtons(int previous, int now) => _pointer(now);

  void _pointer(int mask) {
    _send(
      () => vnc.sendPointer(
        textureId: textureId,
        x: _clampCoord(_position.dx),
        y: _clampCoord(_position.dy),
        buttons: mask,
      ),
    );
  }

  @override
  void wheel({double dy = 0, double dx = 0}) {
    if (viewOnly) return;
    // RFB has no wheel message: a notch is a click of button 4 (up), 5
    // (down), 6 (left) or 7 (right), so fractions accumulate until whole.
    _wheelY += dy;
    _wheelX += dx;
    while (_wheelY.abs() >= 1) {
      final up = _wheelY > 0;
      _notch(up ? 3 : 4);
      _wheelY += up ? -1 : 1;
    }
    while (_wheelX.abs() >= 1) {
      final right = _wheelX > 0;
      _notch(right ? 6 : 5);
      _wheelX += right ? -1 : 1;
    }
  }

  void _notch(int bit) {
    _pointer(_buttons | (1 << bit));
    _pointer(_buttons);
  }

  @override
  void key(RemoteKey key, {required bool down}) {
    if (viewOnly) return;
    final keysym = Keysym.forKey(key.logical);
    if (keysym == null) return;
    _key(keysym, key.physical, down: down);
  }

  /// A keysym, with where the key is for servers that take that too (QEMU
  /// key events), so a virtual machine's own layout decides what it types.
  void _key(int keysym, PhysicalKeyboardKey? physical, {required bool down}) {
    final keycode = physical == null ? 0 : Scancode.qemu(physical) ?? 0;
    _send(
      () => vnc.sendKey(
        textureId: textureId,
        keysym: keysym,
        down: down,
        keycode: keycode,
      ),
    );
  }

  /// The keysym each held key went down as, so its release matches even if
  /// shift changed in between. Releasing a different keysym than was pressed
  /// leaves the server believing the key is still held.
  final Map<PhysicalKeyboardKey, int> _held = <PhysicalKeyboardKey, int>{};

  @override
  bool keyEvent(KeyEvent event) {
    if (viewOnly) return false;
    // RFB has no autorepeat of its own; the server repeats held keys.
    if (event is KeyRepeatEvent) return true;
    if (event is KeyUpEvent) {
      final keysym =
          _held.remove(event.physicalKey) ?? Keysym.forKey(event.logicalKey);
      if (keysym == null) return false;
      _key(keysym, event.physicalKey, down: false);
      return true;
    }
    // Prefer the character typed, which already reflects shift and the local
    // layout; fall back to the key itself for anything non-printing.
    final rune = _printableRune(event.character);
    final keysym = rune != null
        ? Keysym.forCodepoint(rune)
        : Keysym.forKey(event.logicalKey);
    if (keysym == null) return false;
    _held[event.physicalKey] = keysym;
    _key(keysym, event.physicalKey, down: true);
    return true;
  }

  static int? _printableRune(String? character) {
    if (character == null || character.runes.length != 1) return null;
    final rune = character.runes.first;
    // Control characters (Ctrl+C arrives as 0x03 on some platforms) and DEL
    // are better described by the key that produced them.
    if (rune < 0x20 || rune == 0x7F) return null;
    return rune;
  }

  @override
  void clipboard(String text) {
    if (viewOnly) return;
    _send(() => vnc.sendVncClipboard(textureId: textureId, text: text));
  }

  @override
  void text(String text) {
    if (viewOnly) return;
    for (final rune in text.runes) {
      // Text with no key behind it goes by what it is.
      final keysym = Keysym.forCodepoint(rune);
      _key(keysym, null, down: true);
      _key(keysym, null, down: false);
    }
  }
}

class _RdpInput extends SessionInput {
  _RdpInput(super.textureId);

  /// Every keyboard event goes through here, in order and spaced out; see
  /// [KeyPacer] for why sending them all at once left keys held down.
  final KeyPacer _keys = KeyPacer();

  void Function() _scancode(int code, {required bool down}) =>
      () => _send(
        () => rdp.sendRdpKey(textureId: textureId, scancode: code, down: down),
      );

  void Function() _releaseAgain(int code) =>
      () => _send(
        () => rdp.releaseRdpKeyAgain(textureId: textureId, scancode: code),
      );

  void Function() _unicode(int rune, {required bool down}) =>
      () => _send(
        () => rdp.sendRdpUnicode(
          textureId: textureId,
          codepoint: rune,
          down: down,
        ),
      );

  /// A captured mouse's movement short of a whole pixel, carried over.
  double _carryX = 0;
  double _carryY = 0;

  @override
  void moveBy(double dx, double dy, Size desktop) {
    // Where it's reckoned to be (where it's drawn, and where a server that
    // only takes places puts it, moved the same way).
    _position = _movedBy(dx, dy, desktop);
    if (viewOnly) return;
    _carryX += dx;
    _carryY += dy;
    final x = _carryX.truncate(), y = _carryY.truncate();
    _carryX -= x;
    _carryY -= y;
    if (x != 0 || y != 0) _send(() => rdp.sendRdpMoveBy(textureId: textureId, dx: x, dy: y));
  }

  @override
  void _sendPosition() {
    _send(
      () => rdp.sendRdpPointer(
        textureId: textureId,
        x: _clampCoord(_position.dx),
        y: _clampCoord(_position.dy),
      ),
    );
  }

  @override
  void _sendButtons(int previous, int now) {
    // Left, middle, right, then back and forward (RDP's X1 and X2).
    for (final (bit, button) in const <(int, int)>[
      (0, 0),
      (1, 1),
      (2, 2),
      (7, 3),
      (8, 4),
    ]) {
      final was = previous & (1 << bit) != 0;
      final isDown = now & (1 << bit) != 0;
      if (was != isDown) {
        _send(
          () => rdp.sendRdpButton(
            textureId: textureId,
            button: button,
            down: isDown,
          ),
        );
      }
    }
  }

  @override
  void wheel({double dy = 0, double dx = 0}) {
    if (viewOnly) return;
    // 120 units is one notch. RDP carries partial notches, which is what
    // makes two-finger scrolling smooth rather than stepped.
    int units(double notches) => (notches * 120).round().clamp(-255, 255);
    if (dy != 0) {
      final u = units(dy);
      if (u != 0) {
        _send(
          () =>
              rdp.sendRdpWheel(textureId: textureId, vertical: true, units: u),
        );
      }
    }
    if (dx != 0) {
      final u = units(dx);
      if (u != 0) {
        _send(
          () =>
              rdp.sendRdpWheel(textureId: textureId, vertical: false, units: u),
        );
      }
    }
  }

  @override
  void key(RemoteKey key, {required bool down}) {
    if (viewOnly) return;
    final scancode = Scancode.forKey(key.physical);
    if (scancode == null) return;
    _keys.add(_scancode(scancode, down: down));
  }

  @override
  bool tapEvent(KeyEvent event) {
    if (viewOnly) return false;
    final scancode = Scancode.forKey(event.physicalKey);
    if (scancode == null) return super.tapEvent(event);
    _keys.tap(
      _scancode(scancode, down: true),
      _scancode(scancode, down: false),
      again: _releaseAgain(scancode),
    );
    return true;
  }

  @override
  void tap(RemoteKey k) {
    if (viewOnly) return;
    final scancode = Scancode.forKey(k.physical);
    if (scancode == null) return;
    _keys.tap(
      _scancode(scancode, down: true),
      _scancode(scancode, down: false),
      again: _releaseAgain(scancode),
    );
  }

  @override
  bool keyEvent(KeyEvent event) {
    if (viewOnly) return false;
    final down = event is! KeyUpEvent;
    // RDP carries physical key positions and lets the remote apply its own
    // layout. Repeats go as further key-downs, which is what a real keyboard
    // sends.
    final byName = _physicalFor[event.logicalKey];
    final scancode =
        Scancode.forKey(event.physicalKey) ??
        (byName == null ? null : Scancode.forKey(byName));
    if (scancode != null) {
      _keys.add(_scancode(scancode, down: down));
      return true;
    }
    // No physical position: an injected key, or a keyboard whose events
    // carry no scan code. A character goes as the keys that type it on the
    // remote's layout, pressed and released at once, since its release will
    // not say what it released.
    if (!unicodeText()) {
      if (!down) return true;
      final rune = event.character?.runes.singleOrNull;
      final stroke = rune == null ? null : strokeFor(layout(), rune);
      if (stroke != null) {
        _typeStroke(stroke);
        return true;
      }
    }
    // Nothing on the layout types it: send the character itself.
    final text = event.character;
    if (text != null && text.isNotEmpty) {
      for (final rune in text.runes) {
        _keys.add(_unicode(rune, down: down));
      }
      return true;
    }
    return false;
  }

  @override
  void clipboard(String text) {
    if (viewOnly) return;
    _send(() => rdp.sendRdpClipboard(textureId: textureId, text: text));
  }

  @override
  void text(String text) {
    if (viewOnly) return;
    final layout = this.layout();
    for (final rune in text.runes) {
      final stroke = unicodeText() ? null : strokeFor(layout, rune);
      if (stroke == null) {
        _keys.tap(_unicode(rune, down: true), _unicode(rune, down: false));
        continue;
      }
      _typeStroke(stroke);
    }
  }

  /// One character's keys: modifiers down before the key and up after it,
  /// each with the same safety release as the key itself.
  void _typeStroke(KeyStroke stroke) {
    final modifiers = <int>[
      if (stroke.altGr) altGrScancode,
      if (stroke.shift) Scancode.shift,
    ];
    for (final m in modifiers) {
      _keys.add(_scancode(m, down: true));
    }
    _keys.tap(
      _scancode(stroke.scancode, down: true),
      _scancode(stroke.scancode, down: false),
      again: _releaseAgain(stroke.scancode),
    );
    for (final m in modifiers.reversed) {
      _keys.add(_scancode(m, down: false), again: _releaseAgain(m));
    }
  }

  /// Keys that type no character, by what they do, for events that do not
  /// say where they are.
  static final Map<LogicalKeyboardKey, PhysicalKeyboardKey> _physicalFor =
      <LogicalKeyboardKey, PhysicalKeyboardKey>{
        LogicalKeyboardKey.enter: PhysicalKeyboardKey.enter,
        LogicalKeyboardKey.numpadEnter: PhysicalKeyboardKey.numpadEnter,
        LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
        LogicalKeyboardKey.backspace: PhysicalKeyboardKey.backspace,
        LogicalKeyboardKey.tab: PhysicalKeyboardKey.tab,
        LogicalKeyboardKey.delete: PhysicalKeyboardKey.delete,
        LogicalKeyboardKey.insert: PhysicalKeyboardKey.insert,
        LogicalKeyboardKey.home: PhysicalKeyboardKey.home,
        LogicalKeyboardKey.end: PhysicalKeyboardKey.end,
        LogicalKeyboardKey.pageUp: PhysicalKeyboardKey.pageUp,
        LogicalKeyboardKey.pageDown: PhysicalKeyboardKey.pageDown,
        LogicalKeyboardKey.arrowUp: PhysicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowDown: PhysicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowRight: PhysicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.shiftLeft: PhysicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.shiftRight: PhysicalKeyboardKey.shiftRight,
        LogicalKeyboardKey.controlLeft: PhysicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.controlRight: PhysicalKeyboardKey.controlRight,
        LogicalKeyboardKey.altLeft: PhysicalKeyboardKey.altLeft,
        LogicalKeyboardKey.altRight: PhysicalKeyboardKey.altRight,
        LogicalKeyboardKey.metaLeft: PhysicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.metaRight: PhysicalKeyboardKey.metaRight,
        LogicalKeyboardKey.capsLock: PhysicalKeyboardKey.capsLock,
        LogicalKeyboardKey.f1: PhysicalKeyboardKey.f1,
        LogicalKeyboardKey.f2: PhysicalKeyboardKey.f2,
        LogicalKeyboardKey.f3: PhysicalKeyboardKey.f3,
        LogicalKeyboardKey.f4: PhysicalKeyboardKey.f4,
        LogicalKeyboardKey.f5: PhysicalKeyboardKey.f5,
        LogicalKeyboardKey.f6: PhysicalKeyboardKey.f6,
        LogicalKeyboardKey.f7: PhysicalKeyboardKey.f7,
        LogicalKeyboardKey.f8: PhysicalKeyboardKey.f8,
        LogicalKeyboardKey.f9: PhysicalKeyboardKey.f9,
        LogicalKeyboardKey.f10: PhysicalKeyboardKey.f10,
        LogicalKeyboardKey.f11: PhysicalKeyboardKey.f11,
        LogicalKeyboardKey.f12: PhysicalKeyboardKey.f12,
      };
}

/// Runs an input call. These are synchronous so a key's release can never
/// overtake its press; one that finds its session already closed (input
/// racing a disconnect) throws, and that is not worth reporting.
void _send(void Function() call) {
  try {
    call();
  } catch (_) {}
}
