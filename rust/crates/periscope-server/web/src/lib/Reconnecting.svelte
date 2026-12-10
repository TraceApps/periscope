<!-- A dropped connection being made again, as the app's note says it:
     "Connection lost. Reconnecting in 4 s (2 of 3)", with Cancel and
     Reconnect Now, over the picture as it was (grayed by the page). at: when
     the next try starts (ms), 0 while one is under way. -->
<script>
  import { fadeIn, fadeOut } from './motion.js';
  import { onDestroy } from 'svelte';
  import { t } from './i18n.js';

  let { attempt, max = 3, at = 0, onCancel, onNow } = $props();
  let now = $state(Date.now());
  const tick = setInterval(() => (now = Date.now()), 250);
  onDestroy(() => clearInterval(tick));
  // Read afresh whenever the tick or the time asked for changes, so a new
  // wait never shows a second too many.
  const left = $derived(at ? Math.max(1, Math.ceil((at - Math.max(now, Date.now())) / 1000)) : 0);
</script>

<div class="reconnecting" role="status" in:fadeIn|global out:fadeOut|global>
  <p><span class="spinner small" aria-hidden="true"></span>
    <span>{left ? t('sessionReconnectingIn', { seconds: left, attempt, max }) : t('sessionReconnectingNow', { attempt, max })}</span></p>
  <div class="actions">
    <button class="button text small" type="button" onclick={onCancel}>{t('commonCancel')}</button>
    {#if left}<button class="button text small" type="button" onclick={onNow}>{t('sessionReconnectNow')}</button>{/if}
  </div>
</div>

<style>
  .reconnecting { position: absolute; left: 50%; top: 50%; transform: translate(-50%, -50%); z-index: 5; width: min(400px, calc(100% - 32px));
    display: flex; flex-direction: column; gap: var(--s2); padding: var(--s4) var(--s2) var(--s2) var(--s4); border-radius: var(--r-lg);
    background: color-mix(in srgb, var(--raised) 94%, transparent); border: 1px solid var(--border-strong); box-shadow: var(--shadow-lg); }
  p { display: flex; align-items: center; gap: var(--s3); margin: 0; padding-right: var(--s2); font-size: var(--fs-body); color: var(--text); }
  .actions { display: flex; justify-content: flex-end; gap: var(--s1); }
</style>
