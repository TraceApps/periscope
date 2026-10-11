// What the command bar chose for a computer, handed to the Computers page,
// which does it as the card's menu would: { verb, key } (key is d:ID for a
// computer, h:ID for a saved host), or { add } for a host to add (an
// address as typed, or '').
export const commandIntent = $state({ value: null });
