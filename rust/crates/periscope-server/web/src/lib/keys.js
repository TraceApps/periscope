// The browser's keys as a remote desktop wants them: PS/2 set 1 scancodes
// (extended ones as 0xE0xx) by KeyboardEvent.code, and X keysyms by key.

const CODES = {
  Escape: 0x01, Minus: 0x0c, Equal: 0x0d, Backspace: 0x0e, Tab: 0x0f, BracketLeft: 0x1a, BracketRight: 0x1b,
  Enter: 0x1c, ControlLeft: 0x1d, Semicolon: 0x27, Quote: 0x28, Backquote: 0x29, ShiftLeft: 0x2a, Backslash: 0x2b,
  Comma: 0x33, Period: 0x34, Slash: 0x35, ShiftRight: 0x36, NumpadMultiply: 0x37, AltLeft: 0x38, Space: 0x39,
  CapsLock: 0x3a, NumLock: 0x45, ScrollLock: 0x46, NumpadSubtract: 0x4a, NumpadAdd: 0x4e, NumpadDecimal: 0x53,
  IntlBackslash: 0x56, NumpadEnter: 0xe01c, ControlRight: 0xe01d, NumpadDivide: 0xe035, PrintScreen: 0xe037,
  AltRight: 0xe038, Home: 0xe047, ArrowUp: 0xe048, PageUp: 0xe049, ArrowLeft: 0xe04b, ArrowRight: 0xe04d,
  End: 0xe04f, ArrowDown: 0xe050, PageDown: 0xe051, Insert: 0xe052, Delete: 0xe053, MetaLeft: 0xe05b,
  MetaRight: 0xe05c, ContextMenu: 0xe05d,
};
'1234567890'.split('').forEach((d, i) => (CODES[`Digit${d}`] = 0x02 + i));
'QWERTYUIOP'.split('').forEach((c, i) => (CODES[`Key${c}`] = 0x10 + i));
'ASDFGHJKL'.split('').forEach((c, i) => (CODES[`Key${c}`] = 0x1e + i));
'ZXCVBNM'.split('').forEach((c, i) => (CODES[`Key${c}`] = 0x2c + i));
for (let i = 1; i <= 10; i++) CODES[`F${i}`] = 0x3a + i;
CODES.F11 = 0x57;
CODES.F12 = 0x58;
['7', '8', '9'].forEach((n, i) => (CODES[`Numpad${n}`] = 0x47 + i));
['4', '5', '6'].forEach((n, i) => (CODES[`Numpad${n}`] = 0x4b + i));
['1', '2', '3'].forEach((n, i) => (CODES[`Numpad${n}`] = 0x4f + i));
CODES.Numpad0 = 0x52;

const SYMS = {
  Backspace: 0xff08, Tab: 0xff09, Enter: 0xff0d, Escape: 0xff1b, Delete: 0xffff, Home: 0xff50, ArrowLeft: 0xff51,
  ArrowUp: 0xff52, ArrowRight: 0xff53, ArrowDown: 0xff54, PageUp: 0xff55, PageDown: 0xff56, End: 0xff57,
  Insert: 0xff63, ContextMenu: 0xff67, CapsLock: 0xffe5, NumLock: 0xff7f, ScrollLock: 0xff14, PrintScreen: 0xff61,
  Pause: 0xff13,
};
const SIDED = { Shift: [0xffe1, 0xffe2], Control: [0xffe3, 0xffe4], Alt: [0xffe9, 0xffea], Meta: [0xffeb, 0xffec] };

/** The scancode for a keyboard event (0 when unknown). */
export const scancode = (e) => CODES[e.code] ?? 0;

/** The X keysym for a keyboard event (0 when unknown). */
export function keysym(e) {
  const k = e.key;
  if (SYMS[k] != null) return SYMS[k];
  if (SIDED[k]) return SIDED[k][e.location === 2 ? 1 : 0];
  if (/^F\d{1,2}$/.test(k)) return 0xffbe + Number(k.slice(1)) - 1;
  if ([...k].length === 1) {
    const cp = k.codePointAt(0);
    return cp < 0x100 ? cp : 0x01000000 + cp;
  }
  return 0;
}
