<!-- Account > Synced Connections: what the server keeps of this person's
     saved connections (the apps' encrypted backup, which the server and this
     page can't read), and a way to delete it. -->
<script>
  import { api } from './api.js';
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
    <h2 id="synced">Synced Connections</h2>
    <p class="muted">
      The Periscope apps can keep your saved connections here, encrypted with a sync passphrase only you know, to restore on a new device or keep your devices in step. This server can't read them. Turn it on in the app under Settings > Account.
    </p>
    {#if info?.latest}
      <dl>
        <dt>Last Synced</dt><dd>{ago(info.latest.at, false)} from {info.latest.device || 'a device'}</dd>
        <dt>Size</dt><dd>{kb(info.latest.size)}</dd>
        <dt>Versions Kept</dt><dd>{info.versions.length} (the last few, for undoing a bad sync)</dd>
      </dl>
      {#if sure}
        <p class="warn">Deletes every version. Your devices keep their own connections.</p>
        <div class="row">
          <button class="button small text" type="button" onclick={() => (sure = false)}>Cancel</button>
          <button class="button small danger" type="button" disabled={busy} onclick={remove}>Delete from the Server</button>
        </div>
      {:else}
        <div class="row"><button class="button small danger-text" type="button" onclick={() => (sure = true)}>Delete from the Server</button></div>
      {/if}
    {:else if info}
      <p class="muted">Nothing is kept for you yet.</p>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </section>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 14px; padding: 24px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); }
  h2 { margin: 0; font-size: 17px; }
  dl { display: grid; grid-template-columns: max-content 1fr; gap: 8px 16px; margin: 0; font-size: 14px; }
  dt { color: var(--text-3); }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .warn { margin: 0; color: var(--danger); font-size: 14px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; }
</style>
