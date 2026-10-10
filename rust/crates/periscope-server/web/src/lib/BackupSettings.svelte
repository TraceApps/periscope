<!-- Server > Backups (admins): a copy of everything the server keeps, made
     on a schedule or now, the last few kept, each one downloadable, and any
     of them (or a file brought in) restorable. -->
<script>
  import { untrack } from 'svelte';
  import { t } from './i18n.js';
  import { api, sendFile, whenBack } from './api.js';
  import Segmented from './Segmented.svelte';
  import Modal from './Modal.svelte';
  import { ago } from './time.js';
  import { toast } from './toast.svelte.js';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';

  let info = $state(null);
  let schedule = $state('off');
  let time = $state('03:00');
  let retention = $state(7);
  let error = $state('');
  let busy = $state(false);
  let making = $state(false);
  let restoring = $state(null);
  let deleting = $state(null);
  let phase = $state('');
  let progress = $state(null);
  let picker = $state();

  async function load() {
    try {
      // Edits not yet saved stay as typed when the list is refreshed.
      const dirty = info && (schedule !== info.schedule || time !== info.time || Number(retention) !== info.retention);
      info = await api('GET', '/backups');
      loadError = '';
      if (!dirty) {
        schedule = info.schedule;
        time = info.time;
        retention = info.retention;
      }
    } catch (e) {
      if (info) error = e.message;
      else loadError = e.message;
    }
  }
  let loadError = $state('');
  // Once, when it opens: load() reads what it then sets, so tracked it would
  // run again and again, and put back what's being typed.
  $effect(() => {
    untrack(load);
  });

  // A choice (the schedule) applies at once, with the time and number kept
  // as saved (not half-typed ones), and goes back if the server refuses it;
  // typed values (the time, how many to keep) with Save, which shows once
  // one changes.
  async function saveSchedule(v) {
    if (busy) return;
    const was = schedule;
    schedule = v;
    busy = true;
    error = '';
    try {
      await api('PUT', '/backups/schedule', { schedule: v, time: info.time, retention: info.retention });
      toast('Saved.');
      await load();
    } catch (err) {
      schedule = was;
      error = err.message;
    }
    busy = false;
  }

  async function save(e) {
    e.preventDefault();
    busy = true;
    error = '';
    try {
      await api('PUT', '/backups/schedule', { schedule, time, retention: Number(retention) });
      toast('Saved.');
      await load();
    } catch (err) {
      error = err.message;
    }
    busy = false;
  }

  async function now() {
    making = true;
    error = '';
    try {
      await api('POST', '/backups');
      await load();
    } catch (err) {
      error = err.message;
      await load();
    }
    making = false;
  }

  async function remove(name) {
    deleting = null;
    try {
      await api('DELETE', `/backups/${name}`);
      await load();
    } catch (err) {
      error = err.message;
    }
  }

  // Restoring: the server backs itself up, swaps the file in and restarts;
  // everyone signs in again.
  async function finish(work) {
    error = '';
    phase = 'Restoring. The server is backing itself up first, then restarting.';
    try {
      await work();
      phase = 'Restarting the server. This takes a few seconds.';
      if (await whenBack()) {
        location.assign('/');
      } else {
        phase = '';
        error = "The server hasn't come back. Start it again if it doesn't restart by itself, then reload this page.";
      }
    } catch (err) {
      phase = '';
      error = err.message;
    }
    progress = null;
  }

  function restore(name) {
    restoring = null;
    return finish(() => api('POST', `/backups/${name}/restore`));
  }

  let chosen = $state(null);
  function fromFile() {
    const file = chosen;
    chosen = null;
    return finish(() => sendFile('PUT', '/backups/upload-restore', file, { onProgress: (done, total) => (progress = { done, total }) }));
  }

  const size = (n) => (n > 1e9 ? `${(n / 1e9).toFixed(1)} GB` : n > 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1e3))} KB`);
  const when = (at) => new Date(at * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
  // The scheduled time is UTC (the server has no time zone of its own).
  const local = $derived.by(() => {
    const [h, m] = time.split(':').map(Number);
    if (Number.isNaN(h) || Number.isNaN(m)) return '';
    const d = new Date();
    return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), h, m)).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  });
  const cadence = { daily: 'every day', weekly: 'every Sunday', monthly: 'on the 1st of every month' };
</script>

<section class="card" aria-labelledby="backups">
  <h2 id="backups">{t('manageBackups')}</h2>
  <p class="muted">
    A copy of everything this server keeps: people, computers, hosts, settings and Activity, and each person's encrypted synced connections.
    A backup holds password hashes and sign-in secrets, so treat the files like the server itself.
  </p>
  {#if info?.locked}
    <p class="lock" role="status">The schedule is set by the server's environment (PERISCOPE_BACKUP_...), so it's shown here and can't be changed.</p>
  {/if}
  {#if phase}
    <p class="phase" role="status">{phase}</p>
    {#if progress}<progress max={progress.total} value={progress.done}></progress>{/if}
  {/if}
  {#if info}
    <form onsubmit={save}>
      <div class="field">
        <span class="label">Schedule</span>
        <Segmented small label="Schedule" value={schedule} disabled={info.locked} onchange={saveSchedule}
          options={[{ value: 'off', label: 'Off' }, { value: 'daily', label: 'Daily' }, { value: 'weekly', label: 'Weekly' }, { value: 'monthly', label: 'Monthly' }]} />
        {#if schedule !== 'off'}
          <span class="hint">A backup {cadence[schedule]} at {time} UTC{local ? ` (${local} here)` : ''}.{info.next ? ` Next: ${when(info.next)}.` : ''}</span>
        {/if}
      </div>
      {#if schedule !== 'off'}
        <div class="two">
          <div class="field">
            <label for="backup-time">Time (UTC)</label>
            <input id="backup-time" type="time" bind:value={time} disabled={info.locked} required>
          </div>
          <div class="field">
            <label for="backup-keep">Keep the Last</label>
            <input id="backup-keep" type="number" min="1" max="99" bind:value={retention} disabled={info.locked} required>
          </div>
        </div>
      {/if}
      <div class="end">
        {#if !info.locked && schedule !== 'off' && (time !== info.time || Number(retention) !== info.retention)}<button class="button primary" disabled={busy}>Save</button>{/if}
      </div>
    </form>

    {#if info.last_error}<p class="error" role="alert">The last backup failed: {info.last_error}</p>{/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}

    <div class="list-head">
      <h3>Kept Backups</h3>
      <div class="actions">
        <button class="button" type="button" disabled={!!phase} onclick={() => picker.click()}>{t('bkFromFile')}</button>
        <button class="button primary" type="button" disabled={making || !!phase} onclick={now}>{making ? 'Backing Up…' : 'Back Up Now'}</button>
      </div>
    </div>
    <input bind:this={picker} type="file" accept=".gz,.db,.sqlite,application/gzip" hidden
      onchange={(e) => { chosen = e.currentTarget.files[0] ?? null; e.currentTarget.value = ''; }}>
    {#if info.backups.length}
      <ul>
        {#each info.backups as b (b.name)}
          <li>
            <div class="what">
              <b>{when(b.at)}</b>
              <span class="hint">{ago(b.at)} · {size(b.size)}</span>
            </div>
            <div class="actions">
              <a class="button small" href={`/api/backups/${b.name}/download`} download>Download</a>
              <button class="button small" type="button" disabled={!!phase} onclick={() => (restoring = b)}>Restore</button>
              <button class="button small danger-text" type="button" disabled={!!phase} onclick={() => (deleting = b)}>Delete</button>
            </div>
          </li>
        {/each}
      </ul>
    {:else}
      <p class="muted">No backups yet. Back up now, or turn on a schedule.</p>
    {/if}
    <p class="hint">Kept in <span class="mono">{info.folder}</span>{info.folder.startsWith('/data') ? ', inside the data folder: a copy somewhere else (another disk or machine) is what protects you from losing the disk. Point PERISCOPE_BACKUP_PATH at one, or download them.' : '.'}</p>
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

{#if restoring}
  <Modal title="Restore This Backup?" onClose={() => (restoring = null)}>
    {#snippet children()}
      <p>Everything on the server goes back to how it was on <b>{when(restoring.at)}</b>: people, computers, hosts and settings. Anything changed since is lost, and everyone is signed out (computers reconnect by themselves).</p>
      <p class="muted">The server backs itself up first, so this can be undone by restoring that one. It restarts for a few seconds; it needs to be set to restart on its own (Docker's <span class="mono">unless-stopped</span>).</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" onclick={() => restore(restoring.name)}>Restore</button>
    {/snippet}
  </Modal>
{/if}

{#if chosen}
  <Modal title="Restore from This File?" onClose={() => (chosen = null)}>
    {#snippet children()}
      <p>Everything on the server is replaced with what's in <b>{chosen.name}</b> ({size(chosen.size)}). Anything changed since it was made is lost, and everyone is signed out.</p>
      <p class="muted">The server backs itself up first, checks the file before it does anything, and restarts for a few seconds.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" onclick={fromFile}>Restore</button>
    {/snippet}
  </Modal>
{/if}

{#if deleting}
  <Modal title="Delete This Backup?" onClose={() => (deleting = null)}>
    {#snippet children()}
      <p>The backup from <b>{when(deleting.at)}</b> is removed from the server for good.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button danger" type="button" onclick={() => remove(deleting.name)}>Delete</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .card { display: flex; flex-direction: column; gap: 16px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); }
  form { display: flex; flex-direction: column; gap: 16px; }
  .field { display: flex; flex-direction: column; gap: 8px; font-size: 13px; font-weight: 600; min-width: 0; }
  .two { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 16px; }
  .hint { display: block; font-size: 13px; font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); font-size: 14px; }
  .phase { margin: 0; padding: 12px 14px; border-radius: var(--r-md); background: var(--accent-muted); color: var(--text); font-size: 14px; }
  progress { width: 100%; }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .list-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; margin-top: 4px; }
  .list-head h3 { font-size: 15px; margin: 0; }
  .actions { display: flex; gap: 8px; flex-wrap: wrap; }
  ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; border: 1px solid var(--border); border-radius: var(--r-md); }
  li { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; padding: 12px 14px; }
  li + li { border-top: 1px solid var(--border); }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; font-size: 14px; }
  .button.small { height: 38px; padding: 0 14px; font-size: 14px; display: inline-flex; align-items: center; text-decoration: none; }
  .mono { font-family: var(--mono); font-size: 12.5px; overflow-wrap: anywhere; }
</style>
