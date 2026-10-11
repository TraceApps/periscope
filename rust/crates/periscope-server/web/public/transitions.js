// Page-to-page view transitions (src/lib/lens.svelte.js) the browser gives
// up on (Back to a page, say) still navigated: nothing to report. Here, a
// plain script in <head>, so it's listening before the first frame, when
// pagereveal comes; the app's own code loads after that.
for (const type of ['pagereveal', 'pageswap']) {
  addEventListener(type, (e) => {
    e.viewTransition?.ready.catch(() => {});
    e.viewTransition?.finished.catch(() => {});
    e.viewTransition?.updateCallbackDone.catch(() => {});
  });
}
