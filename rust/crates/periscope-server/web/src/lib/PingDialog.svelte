<!-- Ping on a computer's page: ten pings through its connection to the
     server, each one's time as it comes, then the lowest, average and
     highest, and how many were lost. The app's Ping is the same. -->
<script>
  import { api } from './api.js';
  import { msNumber, msText, pingSummary } from './facts.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';

  let { device, onClose } = $props();

  let replies = $state(null);
  let error = $state('');
  let running = $state(false);

  async function run() {
    running = true;
    error = '';
    replies = null;
    try {
      replies = (await api('POST', `/devices/${device.id}/ping`)).replies;
    } catch (e) {
      error = e.message;
    }
    running = false;
  }
  run();

  const result = $derived(replies ? pingSummary(replies) : null);
  const top = $derived(Math.max(1, ...(replies ?? []).filter((r) => r != null)));
</script>

<Modal title={t('pingTitle', { name: device.name })} {onClose}>
  {#snippet children()}
    <p class="muted">{t('pingBody')}</p>
    {#if running}
      <Spinner label={t('pingRunning')} />
    {:else if error}
      <p class="error" role="alert">{error}</p>
    {:else if replies}
      <ol class="bars" aria-label={t('deviceResponseTime')}>
        {#each replies as r, i (i)}
          <li class:lost={r == null} title={msText(r)}>
            <span class="bar" style="height: {r == null ? 100 : Math.max(6, (r / top) * 100)}%"></span>
            <span class="ms">{r == null ? '' : msNumber(r)}</span>
          </li>
        {/each}
      </ol>
      <p class="summary" role="status">
        {#if result.summary}<b>{result.summary}</b>{:else}<b>{t('pingNoAnswers')}</b>{/if}
        <span class:bad={replies.some((r) => r == null)}>{result.lost}</span>
      </p>
    {/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button" type="button" onclick={close}>{t('commonClose')}</button>
    <button class="button primary" type="button" disabled={running} onclick={run}><Icon name="arrow-counter-clockwise" size={18} />{t('pingAgain')}</button>
  {/snippet}
</Modal>

<style>
  .bars { display: grid; grid-template-columns: repeat(10, minmax(0, 1fr)); gap: 6px; align-items: end; height: 120px; margin: 0; padding: 0; list-style: none; }
  .bars li { display: flex; flex-direction: column; justify-content: flex-end; align-items: center; gap: var(--s1); height: 100%; min-width: 0; }
  .bar { width: 100%; max-width: 22px; border-radius: 3px 3px 0 0; background: var(--online); }
  /* A lost one: the whole height, faint, as the app draws it. */
  .lost .bar { background: var(--danger); opacity: 0.35; }
  .ms { font-size: 11px; color: var(--text-3); white-space: nowrap; font-variant-numeric: tabular-nums; }
  .summary { display: flex; flex-direction: column; gap: var(--s1); font-size: var(--fs-body); margin: 0; }
  .bad { color: var(--danger); }
  .error { color: var(--danger); }
</style>
