<!-- Account > Synced Connections: what the server keeps of this person's
     saved connections (the apps' encrypted backup, which the server and this
     page can't read), and a way to delete it. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { ago } from './time.js';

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

  async function remove() {
    busy = true;
    error = '';
    try {
      await api('DELETE', '/me/sync');
      sure = false;
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  const kb = (n) => `${Math.max(1, Math.round(n / 1000))} KB`;
</script>

{#if info || error}
  <section class="card" aria-labelledby="synced">
    <h2 id="synced">{t('syncTitle')}</h2>
    <p class="muted">{t('accountSyncBody')}</p>
    {#if info?.latest}
      <dl>
        <dt>{t('accountSyncLast')}</dt><dd>{t('accountSyncFrom', { when: ago(info.latest.at, false), device: info.latest.device || t('accountSyncSomeDevice') })}</dd>
        <dt>{t('accountSyncSize')}</dt><dd>{kb(info.latest.size)}</dd>
        <dt>{t('accountSyncVersions')}</dt><dd>{t('accountSyncVersionsValue', { count: info.versions.length })}</dd>
      </dl>
      {#if sure}
        <p class="warn">{t('syncDeleteSure')}</p>
        <div class="row">
          <button class="button small text" type="button" onclick={() => (sure = false)}>{t('commonCancel')}</button>
          <button class="button small danger" type="button" disabled={busy} onclick={remove}>{t('syncDelete')}</button>
        </div>
      {:else}
        <div class="row"><button class="button small danger-text" type="button" onclick={() => (sure = true)}>{t('syncDelete')}</button></div>
      {/if}
    {:else if info}
      <p class="muted">{t('accountSyncNothing')}</p>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </section>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 14px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  h2 { margin: 0; font-size: var(--fs-name); }
  dl { display: grid; grid-template-columns: max-content 1fr; gap: var(--s2) var(--s4); margin: 0; font-size: var(--fs-body); }
  dt { color: var(--text-3); }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .warn { margin: 0; color: var(--danger); font-size: var(--fs-body); }
</style>
