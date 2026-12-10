<!-- The note from toast(): bottom left on a wide screen, across the bottom
     on a phone (over its tab bar), as the app's floating snackbar. Mounted
     once, by App. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  import { toasts, dismiss, hold } from './toast.svelte.js';
  import { calm, cubic } from './motion.js';

  // As the app's floating snackbar (Flutter's Material 3 SnackBar), frame
  // for frame: over 250 ms it's uncovered from its bottom edge up
  // (easeInOutQuart) while it fades in between 40% and 60% of the way
  // (easeInCirc); it leaves by that fade played backwards, whole, and a new
  // one comes only once the one before has gone.
  const SNACK = 250;
  const quart = cubic(0.77, 0, 0.175, 1);
  const circ = cubic(0.6, 0.04, 0.98, 0.335);
  const fade = (x) => circ(Math.min(1, Math.max(0, (x - 0.4) / 0.2)));
  const look = (x) => `clip-path: inset(${(1 - quart(x)) * 100}% 0 0 0); opacity: ${fade(x)}`;
  function snackIn() {
    if (calm()) return { duration: 0 };
    // Replacing one: still unseen while it goes, then in.
    if (!document.querySelector('.toast.leaving')) return { duration: SNACK, css: look };
    return { duration: 2 * SNACK, css: (x) => look(Math.max(0, 2 * x - 1)) };
  }
  function snackOut(node) {
    node.classList.add('leaving');
    if (calm()) return { duration: 0 };
    return { duration: SNACK, css: (x) => `opacity: ${fade(x)}` };
  }
</script>

<div class="toasts" aria-live="polite" aria-atomic="true">
  {#if toasts.current}
    {#key toasts.current.id}
      <div class="toast" class:error={toasts.current.error} role={toasts.current.error ? 'alert' : 'status'} in:snackIn|global out:snackOut|global
        onmouseenter={() => hold(true)} onmouseleave={() => hold(false)} onfocusin={() => hold(true)} onfocusout={() => hold(false)}>
        {#if toasts.current.error}<span class="mark"><Icon name="warning-circle" size={18} /></span>{/if}
        <span class="message">{toasts.current.message}</span>
        {#if toasts.current.action}
          {@const action = toasts.current.action}
          <button type="button" class="act" onclick={() => { dismiss(); action.run(); }}>{action.label}</button>
        {/if}
        <button type="button" class="close" aria-label={t('toastDismiss')} title={t('toastDismiss')} onclick={dismiss}><Icon name="x" size={16} /></button>
      </div>
    {/key}
  {/if}
</div>

<style>
  .toasts { position: fixed; left: 16px; bottom: 16px; z-index: 50; max-width: min(440px, calc(100vw - 32px)); pointer-events: none; display: grid; align-items: end; }
  .toasts > :global(*) { grid-area: 1 / 1; }
  .toast { display: flex; align-items: center; gap: 10px; padding: 6px 6px 6px var(--s4); min-height: 48px; border-radius: var(--r-md);
    background: var(--high); border: 1px solid var(--border-strong); color: var(--text); font-size: var(--fs-meta); font-weight: 500; line-height: 1.4;
    box-shadow: var(--shadow-md); pointer-events: auto; }
  /* Leaving, under the one arriving (grid: they share the place). */
  .toast.leaving { pointer-events: none; }
  .toast.error { border-color: color-mix(in srgb, var(--danger) 55%, var(--border-strong)); }
  .mark { display: inline-flex; color: var(--danger); }
  .message { flex: 1; min-width: 0; padding: var(--s2) 0; overflow-wrap: anywhere; }
  .act { flex: none; min-height: 36px; padding: 0 var(--s3); border: 0; border-radius: var(--r-sm); background: transparent; color: var(--accent);
    font: inherit; font-weight: 600; cursor: pointer; }
  .act:hover { background: var(--raised); }
  .close { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 36px; height: 36px; border: 0;
    border-radius: var(--r-sm); background: transparent; color: var(--text-2); cursor: pointer; }
  .close:hover { background: var(--raised); color: var(--text); }

  /* A phone: across the bottom, inside the gutters. */
  @media (max-width: 760px) {
    .toasts { left: 16px; right: 16px; bottom: calc(16px + env(safe-area-inset-bottom)); max-width: none; }
  }
</style>
