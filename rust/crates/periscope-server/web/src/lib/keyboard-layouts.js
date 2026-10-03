// How to type a character over RDP, as the app's keyboard_layouts.dart: RDP
// carries key positions, not characters, and the remote turns each position
// into a character with its own layout. To type "z" on a German desktop, the
// key to press is the one US keyboards label "y". Text goes as those keys
// (KDE's krdp ignores Unicode key events), and as Unicode only when the layout
// has no key for it.

// Layouts by their Windows identifier (the host's "layout" option).
export const LAYOUTS = { 0x0409: 'us', 0x0809: 'uk', 0x0407: 'german', 0x0807: 'swissGerman', 0x040c: 'french', 0x040a: 'spanish',
  0x0410: 'italian', 0x0816: 'portuguese', 0x041d: 'swedish', 0x0414: 'norwegian', 0x0406: 'danish' };

/** A guess from the browser's language and region, for when the host doesn't
 *  say: a browser set to German is usually talking to a German layout. */
export function guessLayout(locale = (typeof navigator !== 'undefined' && navigator.language) || 'en-US') {
  const [lang = 'en', region = ''] = String(locale).replace('_', '-').split('-');
  const l = lang.toLowerCase(), c = region.toUpperCase();
  if (c === 'CH' && (l === 'de' || l === 'gsw')) return 'swissGerman';
  switch (l) {
    case 'en': return c === 'GB' || c === 'IE' ? 'uk' : 'us';
    case 'de': return 'german';
    case 'fr': return c === 'FR' || !c ? 'french' : 'us';
    case 'es': return c === 'ES' || !c ? 'spanish' : 'us';
    case 'it': return 'italian';
    case 'pt': return c === 'PT' ? 'portuguese' : 'us';
    case 'sv': case 'fi': return 'swedish';
    case 'nb': case 'nn': case 'no': return 'norwegian';
    case 'da': return 'danish';
    default: return 'us';
  }
}

// The key positions of the four rows of characters, left to right, as set-1
// scancodes. The last key of the home row is the one beside Enter (US
// backslash, ISO "#"); the first of the bottom row is the ISO key beside left
// Shift, which US keyboards lack.
const ROWS = [
  [0x29, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d],
  [0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b],
  [0x1e, 0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2b],
  [0x56, 0x2c, 0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35],
];

// Each layout's characters, row by row: plain, Shift and AltGr layers. A space
// means that key alone types nothing there (dead keys included).
const TABLES = {
  us: [['`1234567890-=', 'qwertyuiop[]', "asdfghjkl;'\\", ' zxcvbnm,./'], ['~!@#$%^&*()_+', 'QWERTYUIOP{}', 'ASDFGHJKL:"|', ' ZXCVBNM<>?']],
  uk: [['`1234567890-=', 'qwertyuiop[]', "asdfghjkl;'#", '\\zxcvbnm,./'], ['¬!"£$%^&*()_+', 'QWERTYUIOP{}', 'ASDFGHJKL:@~', '|ZXCVBNM<>?'],
    ['¦   €        ', '  é   úíó   ', 'á           ', '           ']],
  german: [[' 1234567890ß ', 'qwertzuiopü+', 'asdfghjklöä#', '<yxcvbnm,.-'], ['°!"§$%&/()=? ', 'QWERTZUIOPÜ*', "ASDFGHJKLÖÄ'", '>YXCVBNM;:_'],
    ['  ²³   {[]}\\', '@ €        ~', '            ', '|      µ   ']],
  swissGerman: [["§1234567890' ", 'qwertzuiopü ', 'asdfghjklöä$', '<yxcvbnm,.-'], ['°+"*ç%&/()=? ', 'QWERTZUIOPè!', 'ASDFGHJKLéà£', '>YXCVBNM;:_'],
    [' ¦@#   |¢    ', '  €       []', '          {}', '\\          ']],
  french: [['²&é"\'(-è_çà)=', 'azertyuiop $', 'qsdfghjklmù*', '<wxcvbn,;:!'], [' 1234567890°+', 'AZERTYUIOP £', 'QSDFGHJKLM%µ', '>WXCVBN?./§'],
    ['   #{[| \\^@]}', '  €        ¤', '            ', '           ']],
  spanish: [["º1234567890'¡", 'qwertyuiop +', 'asdfghjklñ ç', '<zxcvbnm,.-'], ['ª!"·$%&/()=?¿', 'QWERTYUIOP *', 'ASDFGHJKLÑ Ç', '>ZXCVBNM;:_'],
    ['\\|@#~ ¬      ', '  €       []', '          {}', '           ']],
  italian: [["\\1234567890'ì", 'qwertyuiopè+', 'asdfghjklòàù', '<zxcvbnm,.-'], ['|!"£$%&/()=?^', 'QWERTYUIOPé*', 'ASDFGHJKLç°§', '>ZXCVBNM;:_'],
    ['             ', '  €       []', '         @# ', '           ']],
  portuguese: [["\\1234567890'«", 'qwertyuiop+ ', 'asdfghjklçº ', '<zxcvbnm,.-'], ['|!"#$%&/()=?»', 'QWERTYUIOP* ', 'ASDFGHJKLÇª ', '>ZXCVBNM;:_'],
    ['  @£§  {[]}  ', '  €         ', '            ', '           ']],
  swedish: [['§1234567890+ ', 'qwertyuiopå ', "asdfghjklöä'", '<zxcvbnm,.-'], ['½!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLÖÄ*', '>ZXCVBNM;:_'],
    ['  @£$€ {[]}\\ ', '  €         ', '            ', '|      µ   ']],
  norwegian: [['|1234567890+\\', 'qwertyuiopå ', "asdfghjkløæ'", '<zxcvbnm,.-'], ['§!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLØÆ*', '>ZXCVBNM;:_'],
    ['  @£$€ {[]}  ', '  €         ', '            ', '       µ   ']],
  danish: [['½1234567890+ ', 'qwertyuiopå ', "asdfghjklæø'", '<zxcvbnm,.-'], ['§!"#¤%&/()=? ', 'QWERTYUIOPÅ ', 'ASDFGHJKLÆØ*', '>ZXCVBNM;:_'],
    ['  @£$€ {[]} |', '  €         ', '            ', '\\      µ   ']],
};

// Every character each layout can type, built once: the first way found wins,
// plain before Shift before AltGr.
const MAPS = {};
for (const [name, [plain, shift, altGr = []]] of Object.entries(TABLES)) {
  const map = new Map([[0x20, { code: 0x39 }], [0x09, { code: 0x0f }]]);
  const layer = (rows, mods) => rows.forEach((row, r) => {
    [...row].forEach((ch, i) => {
      const cp = ch.codePointAt(0);
      if (cp === 0x20 || i >= ROWS[r].length || map.has(cp)) return;
      map.set(cp, { code: ROWS[r][i], ...mods });
    });
  });
  layer(plain, {});
  layer(shift, { shift: true });
  layer(altGr, { altGr: true });
  MAPS[name] = map;
}

/** The key and modifiers that type [codepoint] on [layout] ({ code, shift?,
 *  altGr? }), or null when the layout has no key for it. */
export const strokeFor = (layout, codepoint) => MAPS[layout]?.get(codepoint) ?? null;

/** Right Alt, extended: AltGr on the layouts that have it. */
export const ALT_GR = 0xe038;
export const SHIFT = 0x2a;
