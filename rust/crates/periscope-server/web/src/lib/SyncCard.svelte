<!-- Account > Synced Connections: what the server keeps of this person's
     saved connections (the apps' encrypted backup, which the server and this
     page can't read), and a way to delete it. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { ago } from './time.js';
  import { bytes } from './health.js';
  import { toast } from './toast.svelte.js';
  import Modal from './Modal.svelte';

  let info = $state(null);
  let error = $state('');
  let sure = $state(false);
  let busy = $state(false);

  async function load() {
    try {
      info = await api('GET', '/me/sync');
    } catch (e) {
      // Not offered by this server: nothing to show.
      if (e.status !== 404) error = e.message;
      info = null;
    }
  }
  $effect(() => { load(); });

  async function remove(close) {
    busy = true;
    error = '';
    try {
      await api('DELETE', '/me/sync');
      close?.();
      // What it means for the apps, as the app says it.
      toast(t('syncDeleted'));
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

</script>

{#if info || error}
  <section class="card" aria-labelledby="synced">
    <h2 id="synced">{t('syncTitle')}</h2>
    <p class="muted">{t('accountSyncBody')}</p>
    {#if info?.latest}
      <dl>
        <dt>{t('accountSyncLast')}</dt><dd>{t('accountSyncFrom', { when: ago(info.latest.at, false), device: info.latest.device || t('accountSyncSomeDevice') })}</dd>
        <dt>{t('accountSyncSize')}</dt><dd>{bytes(info.latest.size)}</dd>
        <dt>{t('accountSyncVersions')}</dt><dd>{t('accountSyncVersionsValue', { count: info.versions.length })}</dd>
      </dl>
      <div class="row"><button class="button small danger-text" type="button" onclick={() => (sure = true)}>{t('syncDelete')}</button></div>
    {:else if info}
      <p class="muted">{t('accountSyncNothing')}</p>
    {/if}
    {#if error && !sure}<p class="error" role="alert">{error}</p>{/if}
  </section>
{/if}

<!-- Asked in a dialog, as the app asks. -->
{#if sure}
  <Modal title={t('syncDelete')} onClose={() => { sure = false; error = ''; }}>
    {#snippet children()}
      <p>{t('syncDeleteSure')}</p>
      {#if error}<p class="error" role="alert">{error}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>{t('commonDelete')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 14px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  h2 { margin: 0; font-size: var(--fs-name); }
  dl { display: grid; grid-template-columns: max-content 1fr; gap: var(--s2) var(--s4); margin: 0; font-size: var(--fs-body); }
  dt { color: var(--text-3); }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
</style>
