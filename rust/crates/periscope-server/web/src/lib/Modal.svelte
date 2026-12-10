<!-- A dialog over the page: a title, what it's about, and its buttons.
     Shown while it's in the page; closing (its X, Escape, or close() from
     a button) calls onClose, for the page to take it away. wide: room for
     a log or a list. held(): true while closing would lose something (an
     edited form); the X and Escape then call onHeld (to ask first) instead,
     and close(true) closes anyway. closeX: false for a dialog with its own
     Close (the wake beacon's), as the app's. phoneFull: the whole screen on a
     phone, as the app's host editor, with headAction (its Save) at the top
     right and the X at the top left. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';

  let { title, onClose, children, footer, wide = false, held = null, onHeld = () => {}, closeX = true, phoneFull = false, headAction } = $props();
  let dialog;
  const id = `modal-${Math.random().toString(36).slice(2)}`;
  const close = (anyway = false) => {
    if (anyway !== true && held?.()) onHeld();
    else dialog.close();
  };
  // Escape: held, it stays open and asks. Handled on the key itself: a
  // browser lets a dialog refuse its cancel event only once per click or
  // key the person gives it (Chrome's rule), so Escape, Escape on the
  // question, then Escape again would have closed it and lost the edits.
  // Not a key meant for a dialog opened over this one (its question).
  function keydown(e) {
    if (e.key !== 'Escape' || e.target?.closest?.('dialog') !== dialog || !held?.()) return;
    e.preventDefault();
    e.stopPropagation();
    onHeld();
  }
  // Any other way of asking to close it (a phone's back gesture).
  function cancel(e) {
    if (!held?.()) return;
    e.preventDefault();
    onHeld();
  }

  $effect(() => {
    dialog.showModal();
    // Land on the first field (or first footer button for a plain confirm),
    // not the X in the header that showModal() would otherwise focus.
    requestAnimationFrame(() => {
      // Closed again within the frame (a quick Escape): nothing to focus.
      if (!dialog) return;
      const pick =
        dialog.querySelector('.body [autofocus], .body input, .body select, .body textarea, .body [contenteditable="true"], .body button') ??
        dialog.querySelector('footer button');
      pick?.focus();
    });
  });
</script>

<dialog bind:this={dialog} class:wide class:phone-full={phoneFull} onclose={onClose} oncancel={cancel} onkeydown={keydown} aria-labelledby={id}>
  <header>
    <h2 {id}>{title}</h2>
    {#if headAction}<div class="head-action">{@render headAction(close)}</div>{/if}
    {#if closeX}<button class="x" type="button" aria-label={t('commonClose')} onclick={() => close()}><Icon name="x" /></button>{/if}
  </header>
  <div class="body">{@render children(close)}</div>
  {#if footer}<footer>{@render footer(close)}</footer>{/if}
</dialog>

<style>
  dialog { width: min(520px, calc(100vw / var(--zoom, 1) - 32px)); padding: 0; border: 1px solid var(--border-strong); border-radius: var(--r-lg);
    background: var(--raised); color: var(--text); }
  dialog.wide { width: min(1000px, calc(100vw / var(--zoom, 1) - 32px)); }
  dialog::backdrop { background: rgb(3 5 8 / 0.7); }
  header { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); padding: 20px var(--s5) 0; }
  .x { display: inline-flex; align-items: center; justify-content: center; padding: var(--s2); margin-right: -8px; border: 0; border-radius: var(--r-sm); background: transparent;
    color: var(--text-2); cursor: pointer; }
  .x:hover { background: var(--high); color: var(--text); }
  .body { display: flex; flex-direction: column; gap: var(--s4); padding: var(--s4) var(--s5) 0; }
  footer { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; padding: var(--s5); }
  .body:last-child { padding-bottom: var(--s5); }
  .head-action { display: none; }
  /* A phone: the whole screen, its X at the top left and its main action
     (Save) at the top right, the header staying while the form scrolls. */
  @media (max-width: 760px) {
    dialog.phone-full { width: 100vw; max-width: none; height: 100dvh; max-height: none; margin: 0; border: 0; border-radius: 0;
      background: var(--canvas); }
    dialog.phone-full header { position: sticky; top: 0; z-index: 2; gap: var(--s2); padding: calc(6px + env(safe-area-inset-top)) var(--s3) 6px var(--s1);
      min-height: 56px; background: var(--canvas); border-bottom: 1px solid var(--border); }
    dialog.phone-full header h2 { flex: 1; min-width: 0; font-size: var(--fs-name); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    dialog.phone-full .x { order: -1; margin-right: 0; width: var(--min-tap); height: var(--min-tap); }
    dialog.phone-full .head-action { display: flex; }
    dialog.phone-full .body { padding: var(--s4) var(--s4) calc(var(--s5) + env(safe-area-inset-bottom)); }
  }
</style>
