import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';

/// A keyboard layout the remote computer may be using.
///
/// RDP carries key positions, not characters: the remote turns each
/// position into a character with its own layout. So to type "z" on a
/// German desktop, the key to press is the one US keyboards label "y".
/// Periscope has to know the remote's layout to pick the right key.
///
/// [lcid] is the Windows layout identifier, sent when connecting so a
/// Windows session starts with the same layout.
enum RemoteLayout {
  us(0x0409),
  uk(0x0809),
  german(0x0407),
  swissGerman(0x0807),
  french(0x040C),
  spanish(0x040A),
  italian(0x0410),
  portuguese(0x0816),
  swedish(0x041D),
  norwegian(0x0414),
  danish(0x0406);

  const RemoteLayout(this.lcid);
  final int lcid;

  static RemoteLayout? fromName(String? name) =>
      values.where((l) => l.name == name).firstOrNull;

  /// A guess from this device's language and region, for the default. A
  /// phone set to German is usually talking to a German keyboard layout.
  static RemoteLayout guessFor(Locale locale) {
    final lang = locale.languageCode;
    final country = locale.countryCode ?? '';
    if (country == 'CH' && (lang == 'de' || lang == 'gsw')) return swissGerman;
    return switch (lang) {
      'en' => country == 'GB' || country == 'IE' ? uk : us,
      'de' => german,
      'fr' => country == 'FR' || country.isEmpty ? french : us,
      'es' => country == 'ES' || country.isEmpty ? spanish : us,
      'it' => italian,
      'pt' => country == 'PT' ? portuguese : us,
      'sv' || 'fi' => swedish,
      'nb' || 'nn' || 'no' => norwegian,
      'da' => danish,
      _ => us,
    };
  }
}

/// How to type one character: a key, and the modifiers to hold for it.
@immutable
class KeyStroke {
  const KeyStroke(this.scancode, {this.shift = false, this.altGr = false});

  final int scancode;
  final bool shift;

  /// Right Alt, which on these layouts is AltGr.
  final bool altGr;

  @override
  bool operator ==(Object other) =>
      other is KeyStroke &&
      other.scancode == scancode &&
      other.shift == shift &&
      other.altGr == altGr;

  @override
  int get hashCode => Object.hash(scancode, shift, altGr);

  @override
  String toString() =>
      'KeyStroke(0x${scancode.toRadixString(16)}'
      '${shift ? ', shift' : ''}${altGr ? ', altGr' : ''})';
}

/// The key positions of the four rows of characters, left to right, as
/// set-1 scancodes. The last key of the home row is the one beside Enter
/// (US backslash, ISO "#"); the first of the bottom row is the ISO key
/// beside left Shift, which US keyboards lack.
const List<List<int>> _rows = <List<int>>[
  <int>[
    0x29,
    0x02,
    0x03,
    0x04,
    0x05,
    0x06,
    0x07,
    0x08,
    0x09,
    0x0A,
    0x0B,
    0x0C,
    0x0D,
  ],
  <int>[0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B],
  <int>[0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2B],
  <int>[0x56, 0x2C, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35],
];

/// One layout's characters, row by row, as the plain, Shift and AltGr
/// layers. A space means nothing is typed there by that key alone; that
/// includes dead keys (the French "^", say), which wait for another key
/// and so cannot type their character on their own. Characters reached
/// only through dead keys go as Unicode instead.
class _Table {
  const _Table(
    this.plain,
    this.shift, [
    this.altGr = const <String>['', '', '', ''],
  ]);
  final List<String> plain;
  final List<String> shift;
  final List<String> altGr;
}

const Map<RemoteLayout, _Table> _tables = <RemoteLayout, _Table>{
  RemoteLayout.us: _Table(
    <String>['`1234567890-=', 'qwertyuiop[]', "asdfghjkl;'\\", ' zxcvbnm,./'],
    <String>['~!@#\$%^&*()_+', 'QWERTYUIOP{}', 'ASDFGHJKL:"|', ' ZXCVBNM<>?'],
  ),
  RemoteLayout.uk: _Table(
    <String>['`1234567890-=', 'qwertyuiop[]', "asdfghjkl;'#", '\\zxcvbnm,./'],
    <String>['¬!"£\$%^&*()_+', 'QWERTYUIOP{}', 'ASDFGHJKL:@~', '|ZXCVBNM<>?'],
    <String>['¦   €        ', '  é   úíó   ', 'á           ', '           '],
  ),
  RemoteLayout.german: _Table(
    <String>[' 1234567890ß ', 'qwertzuiopü+', 'asdfghjklöä#', '<yxcvbnm,.-'],
    <String>['°!"§\$%&/()=? ', 'QWERTZUIOPÜ*', "ASDFGHJKLÖÄ'", '>YXCVBNM;:_'],
    <String>['  ²³   {[]}\\', '@ €        ~', '            ', '|      µ   '],
  ),
  RemoteLayout.swissGerman: _Table(
    <String>["§1234567890' ", 'qwertzuiopü ', 'asdfghjklöä\$', '<yxcvbnm,.-'],
    <String>['°+"*ç%&/()=? ', 'QWERTZUIOPè!', 'ASDFGHJKLéà£', '>YXCVBNM;:_'],
    <String>[' ¦@#   |¢    ', '  €       []', '          {}', '\\          '],
  ),
  RemoteLayout.french: _Table(
    <String>['²&é"\'(-è_çà)=', 'azertyuiop \$', 'qsdfghjklmù*', '<wxcvbn,;:!'],
    <String>[' 1234567890°+', 'AZERTYUIOP £', 'QSDFGHJKLM%µ', '>WXCVBN?./§'],
    <String>['   #{[| \\^@]}', '  €        ¤', '            ', '           '],
  ),
  RemoteLayout.spanish: _Table(
    <String>["º1234567890'¡", 'qwertyuiop +', 'asdfghjklñ ç', '<zxcvbnm,.-'],
    <String>['ª!"·\$%&/()=?¿', 'QWERTYUIOP *', 'ASDFGHJKLÑ Ç', '>ZXCVBNM;:_'],
    <String>['\\|@#~ ¬      ', '  €       []', '          {}', '           '],
  ),
  RemoteLayout.italian: _Table(
    <String>["\\1234567890'ì", 'qwertyuiopè+', 'asdfghjklòàù', '<zxcvbnm,.-'],
    <String>['|!"£\$%&/()=?^', 'QWERTYUIOPé*', 'ASDFGHJKLç°§', '>ZXCVBNM;:_'],
    <String>['             ', '  €       []', '         @# ', '           '],
  ),
  RemoteLayout.portuguese: _Table(
    <String>["\\1234567890'«", 'qwertyuiop+ ', 'asdfghjklçº ', '<zxcvbnm,.-'],
    <String>['|!"#\$%&/()=?»', 'QWERTYUIOP* ', 'ASDFGHJKLÇª ', '>ZXCVBNM;:_'],
    <String>['  @£§  {[]}  ', '  €         ', '            ', '           '],
  ),
  RemoteLayout.swedish: _Table(
    <String>['§1234567890+ ', 'qwertyuiopå ', "asdfghjklöä'", '<zxcvbnm,.-'],
    <String>['½!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLÖÄ*', '>ZXCVBNM;:_'],
    <String>['  @£\$€ {[]}\\ ', '  €         ', '            ', '|      µ   '],
  ),
  RemoteLayout.norwegian: _Table(
    <String>['|1234567890+\\', 'qwertyuiopå ', "asdfghjkløæ'", '<zxcvbnm,.-'],
    <String>['§!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLØÆ*', '>ZXCVBNM;:_'],
    <String>['  @£\$€ {[]}  ', '  €         ', '            ', '       µ   '],
  ),
  RemoteLayout.danish: _Table(
    <String>['½1234567890+ ', 'qwertyuiopå ', "asdfghjklæø'", '<zxcvbnm,.-'],
    <String>['§!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLÆØ*', '>ZXCVBNM;:_'],
    <String>['  @£\$€ {[]} |', '  €         ', '            ', '\\      µ   '],
  ),
};

/// Every character each layout can type, built once from [_tables].
final Map<RemoteLayout, Map<int, KeyStroke>> _maps = () {
  final maps = <RemoteLayout, Map<int, KeyStroke>>{};
  for (final entry in _tables.entries) {
    final t = entry.value;
    final map = <int, KeyStroke>{
      0x20: const KeyStroke(0x39),
      0x09: const KeyStroke(0x0F),
    };
    void layer(List<String> rows, {bool shift = false, bool altGr = false}) {
      for (var r = 0; r < rows.length; r++) {
        final chars = rows[r].runes.toList();
        for (var i = 0; i < chars.length && i < _rows[r].length; i++) {
          final c = chars[i];
          if (c == 0x20) continue;
          // The first way found wins: plain before Shift before AltGr.
          map.putIfAbsent(
            c,
            () => KeyStroke(_rows[r][i], shift: shift, altGr: altGr),
          );
        }
      }
    }

    layer(t.plain);
    layer(t.shift, shift: true);
    layer(t.altGr, altGr: true);
    maps[entry.key] = map;
  }
  return maps;
}();

/// The key and modifiers that type [rune] on [layout], or null when that
/// layout has no key for it (it then goes as a Unicode character).
KeyStroke? strokeFor(RemoteLayout layout, int rune) => _maps[layout]![rune];

/// Right Alt, extended; AltGr on the layouts that have it.
const int altGrScancode = 0xE038;

/// For tests: the rows each table must fill exactly.
@visibleForTesting
List<int> rowLengths() => <int>[for (final r in _rows) r.length];

@visibleForTesting
Map<RemoteLayout, List<List<String>>> tableRows() =>
    <RemoteLayout, List<List<String>>>{
      for (final e in _tables.entries)
        e.key: <List<String>>[e.value.plain, e.value.shift, e.value.altGr],
    };
