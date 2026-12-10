<!-- One file on its way, as every transfer list shows it (the file browser's
     Transfers, Shared Files; the app's TransferRow): its icon, its name over
     a bar, how far along or how it ended, and Cancel while it can stop.
     state: going, waiting, done, failed, canceled or stopped. -->
<script>
  import { t } from './i18n.js';
  import { bytes } from './health.js';
  import Icon from './Icon.svelte';

  let { name, state, done = 0, total = 0, why = '', upload = true, onCancel = null } = $props();
  const icon = $derived(state === 'failed' ? 'warning-circle' : state === 'canceled' || state === 'stopped' ? 'x-circle'
    : state === 'done' ? 'check-circle' : upload ? 'upload-simple' : 'download-simple');
  const amount = $derived(state === 'failed' ? t('filesFailed') : state === 'canceled' ? t('filesCanceled') : state === 'stopped' ? t('filesStopped')
    : state === 'waiting' ? t('filesWaiting') : bytes(done));
  const part = $derived(total ? Math.min(1, done / total) : state === 'done' ? 1 : 0);
</script>

<div class="transfer {state}" title={why || null}>
  <Icon name={icon} size={18} />
  <div class="what">
    <span class="name">{name}</span>
    <div class="meter" class:loadbar={!total && state === 'going'} aria-hidden="true">{#if total || state !== 'going'}<span style="width: {part * 100}%"></span>{/if}</div>
  </div>
  <span class="amount">{amount}</span>
  {#if onCancel && (state === 'going' || state === 'waiting')}
    <button class="stop" type="button" title={t('filesCancelTransfer', { name })} aria-label={t('filesCancelTransfer', { name })} onclick={onCancel}><Icon name="x" size={16} /></button>
  {/if}
</div>

<style>
  .transfer { display: flex; align-items: center; gap: var(--s2); min-height: 36px; color: var(--accent); }
  .transfer.done { color: var(--online); }
  .transfer.failed { color: var(--danger); }
  .transfer.canceled, .transfer.stopped { color: var(--text-3); }
  .what { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 4px; color: var(--text); }
  .name { font-size: var(--fs-meta); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .meter { height: 3px; border-radius: 2px; background: var(--high); overflow: hidden; }
  .meter.loadbar { height: 3px; }
  /* Where it has got to, as it arrives (the app's bar doesn't glide either). */
  .meter span { display: block; height: 100%; background: var(--accent-fill); }
  .done .meter span { background: var(--online); }
  .amount { font-size: var(--fs-meta); font-variant-numeric: tabular-nums; color: var(--text-3); white-space: nowrap; }
  .stop { display: inline-flex; align-items: center; justify-content: center; padding: var(--s1); border: 0; border-radius: var(--r-sm);
    background: none; color: var(--text-2); cursor: pointer; }
  .stop:hover { background: var(--high); color: var(--text); }
</style>
