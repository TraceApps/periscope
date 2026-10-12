<!-- The note from toast(): bottom left on a wide screen, across the bottom
     on a phone (over its tab bar), as the app's floating snackbar. Mounted
     once, by App. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  import { toasts, dismiss, hold } from './toast.svelte.js';
</script>

<div class="toasts" aria-live="polite" aria-atomic="true">
  {#if toasts.current}
    {#key toasts.current.id}
      <div class="toast" class:error={toasts.current.error} role={toasts.current.error ? 'alert' : 'status'}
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
  .toasts { position: fixed; left: 16px; bottom: 16px; z-index: 50; max-width: min(440px, calc(100vw - 32px)); pointer-events: none; }
  .toast { display: flex; align-items: center; gap: 10px; padding: 6px 6px 6px var(--s4); min-height: 48px; border-radius: var(--r-md);
    background: var(--high); border: 1px solid var(--border-strong); color: var(--text); font-size: var(--fs-meta); font-weight: 500; line-height: 1.4;
    box-shadow: var(--shadow-md); pointer-events: auto; animation: rise var(--move) var(--ease); }
  .toast.error { border-color: color-mix(in srgb, var(--danger) 55%, var(--border-strong)); }
  .mark { display: inline-flex; color: var(--danger); }
  .message { flex: 1; min-width: 0; padding: var(--s2) 0; overflow-wrap: anywhere; }
  .act { flex: none; min-height: 36px; padding: 0 var(--s3); border: 0; border-radius: var(--r-sm); background: transparent; color: var(--accent);
    font: inherit; font-weight: 600; cursor: pointer; }
  .act:hover { background: var(--raised); }
  .close { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 36px; height: 36px; border: 0;
    border-radius: var(--r-sm); background: transparent; color: var(--text-2); cursor: pointer; }
  .close:hover { background: var(--raised); color: var(--text); }
  @keyframes rise { from { opacity: 0; transform: translateY(8px); } }
  @media (prefers-reduced-motion: reduce) { .toast { animation: none; } }

  /* A phone: across the bottom, inside the gutters. */
  @media (max-width: 760px) {
    .toasts { left: 16px; right: 16px; bottom: calc(16px + env(safe-area-inset-bottom)); max-width: none; }
  }
</style>
