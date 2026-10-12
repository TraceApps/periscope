<!-- A load that failed: why, in the app's words, and a way to try again. -->
<script>
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  let { error, onRetry, busy = false } = $props();
</script>

<div class="load-error" role="alert">
  <span class="mark"><Icon name="warning-circle" size={20} /></span>
  <p>{t('manageLoadFailed', { error })}</p>
  {#if onRetry}
    <button class="button" type="button" disabled={busy} onclick={onRetry}><Icon name="arrow-counter-clockwise" size={18} />{t('manageTryAgain')}</button>
  {/if}
</div>

<style>
  .load-error { display: flex; align-items: center; gap: var(--s3); flex-wrap: wrap; margin: 0 0 var(--s4); padding: var(--s3) var(--s3) var(--s3) var(--s4);
    border: 1px solid color-mix(in srgb, var(--danger) 45%, var(--border)); border-radius: var(--r-md);
    background: var(--danger-muted); color: var(--danger); }
  .mark { display: inline-flex; flex: none; }
  p { flex: 1 1 220px; min-width: 0; font-size: var(--fs-body); overflow-wrap: anywhere; }
  .button { flex: none; }
</style>
