// Whether the window is a phone's width (the web console's 760, where the
// tab bar takes over from the sidebar): forms then open from rows, as the
// app's do on a phone, instead of sitting in their cards.
const query = typeof matchMedia === 'function' ? matchMedia('(max-width: 760px)') : null;

export const narrow = $state({ on: query?.matches ?? false });

query?.addEventListener('change', (e) => { narrow.on = e.matches; });
