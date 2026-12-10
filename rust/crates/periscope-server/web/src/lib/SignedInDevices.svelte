<!-- Account > Signed-In Devices: every sign-in of yours, with what the
     server knows of it, and End for one or for all the others (the app's
     Account has the same group). -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { toast } from './toast.svelte.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { deviceName, deviceLines, deviceIcon, shownSignIns } from './signed-in.js';

  let sessions = $state(null);
  let error = $state('');
  let busy = $state(false);
  // What's being asked about: one sign-in, or 'others'.
  let ending = $state(null);

  async function load() {
    error = '';
    try {
      sessions = (await api('GET', '/me/sessions')).sessions;
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  const others = $derived((sessions ?? []).filter((s) => !s.current));
  // This device and the most recent few, the rest behind Show All.
  let all = $state(false);
  const shown = $derived(shownSignIns(sessions, all));

  async function end(close) {
    const what = ending;
    busy = true;
    try {
      if (what === 'others') {
        const r = await api('DELETE', '/me/sessions');
        toast(t('accountDevicesEnded', { count: r.ended }));
      } else {
        await api('DELETE', `/me/sessions/${what.id}`);
        toast(t('accountDeviceEnded', { device: deviceName(what) }));
      }
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
    close?.();
    await load();
  }
</script>

<!-- Under Account's Signed-In Devices heading. -->
<section class="card panel" aria-label={t('accountDevices')}>
  <p class="muted">{t('accountDevicesBody')}</p>
  {#if sessions}
    <ul class="list">
      {#each shown as s (s.id)}
        <li>
          <span class="mark"><Icon name={deviceIcon(s)} size={20} /></span>
          <span class="what">
            <span class="name"><b>{deviceName(s)}</b>{#if s.current}<span class="chip">{t('accountDeviceThis')}</span>{/if}</span>
            {#each deviceLines(s) as line (line)}<span class="sub">{line}</span>{/each}
          </span>
          {#if !s.current}
            <button class="button small" type="button" disabled={busy} onclick={() => (ending = s)}>{t('accountDeviceEnd')}</button>
          {/if}
        </li>
      {/each}
    </ul>
    {#if others.length || shown.length < sessions.length}
      <div class="end">
        {#if shown.length < sessions.length}
          <button class="button small text" type="button" onclick={() => (all = true)}>{t('deviceShowAll', { count: sessions.length })}</button>
        {/if}
        {#if others.length}
          <button class="button small all-others" type="button" disabled={busy} onclick={() => (ending = 'others')}>{t('accountDeviceEndAll')}</button>
        {/if}
      </div>
    {/if}
  {:else if error}
    <LoadError {error} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

{#if ending}
  <Modal title={ending === 'others' ? t('accountDeviceEndAllTitle') : t('accountDeviceEndTitle')} onClose={() => (ending = null)}>
    {#snippet children()}
      <p>{ending === 'others' ? t('accountDeviceEndAllBody') : t('accountDeviceEndBody', { device: deviceName(ending) })}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => end(close)}>{ending === 'others' ? t('accountDeviceEndAll') : t('accountDeviceEnd')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; gap: var(--s3); padding: 10px 14px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .mark { display: inline-flex; color: var(--text-2); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1; min-width: 0; }
  .name { display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap; }
  .sub { color: var(--text-2); font-size: var(--fs-meta); overflow-wrap: anywhere; }
  .chip { padding: 1px 8px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; }
  .end { display: flex; justify-content: space-between; align-items: center; gap: var(--s2); flex-wrap: wrap; }
  .end .all-others { margin-left: auto; }
</style>
