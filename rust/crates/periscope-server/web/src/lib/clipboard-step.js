// Keeping this device's clipboard in step with the computer's on the web
// desktop page (the agent viewer's `clip` follows the same rules): what's
// copied there is written here at once where the browser allows, and owed
// until a click where it doesn't.

const same = (a, b) => typeof a === 'string' && typeof b === 'string' && a.replace(/\r\n/g, '\n') === b.replace(/\r\n/g, '\n');

/**
 * write(text): this device's clipboard (a promise, rejecting when the
 * browser refuses); focused(): whether the page has focus now.
 */
export function clipboardStep({ write, focused }) {
  let last = null, owed = null;
  const put = async (text) => {
    try { await write(text); owed = null; } catch { owed = focused() ? text : null; }
  };
  return {
    /** Text was sent to the computer's clipboard. */
    sent(text) { last = text; owed = null; },
    /** The text last seen either way. */
    get last() { return last; },
    get owed() { return owed; },
    /** The computer says its clipboard holds [text]. An echo of what was
     *  just sent there isn't written back (it would turn a rich copy here,
     *  with its formatting or a picture, into plain text). Resolves once
     *  it's written or owed. */
    async fromComputer(text) {
      if (same(text, last)) return;
      last = text;
      await put(text);
    },
    /** A click on the page: the moment a browser that refused may allow. */
    async pressed() { if (owed != null) await put(owed); },
    /** The page lost focus: what's owed is dropped, since something newer
     *  may be copied here before it's back, and writing the older text
     *  over that would lose it. Copy the Computer's Clipboard still has it. */
    blurred() { owed = null; },
  };
}
