<!-- Server > Backups (admins): a copy of everything the server keeps, made
     on a schedule or now, the last few kept, each one downloadable, and any
     of them (or a file brought in) restorable. -->
<script>
  import { untrack } from 'svelte';
  import { t } from './i18n.js';
  import { bytes } from './health.js';
  import { api, sendFile, whenBack, passphraseHeader } from './api.js';
  import PassphrasePrompt from './PassphrasePrompt.svelte';
  import Segmented from './Segmented.svelte';
  import Modal from './Modal.svelte';
  import Copy from './Copy.svelte';
  import { ago } from './time.js';
  import { toast } from './toast.svelte.js';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import StrengthMeter from './StrengthMeter.svelte';
  import { generateKey, MIN_BACKUP_PASSPHRASE } from './recovery-key.js';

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
      toast(t('manageSaved'));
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
      toast(t('manageSaved'));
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
  async function finish(work, refused) {
    error = '';
    phase = t('bkRestoring');
    try {
      await work();
      phase = t('bkRestarting');
      if (await whenBack()) {
        location.assign('/');
      } else {
        phase = '';
        error = t('bkNotBack');
      }
    } catch (err) {
      phase = '';
      // Handled by the caller (a passphrase to ask for), or said here.
      if (!refused?.(err)) error = err.message;
    }
    progress = null;
  }

  function restore(name) {
    restoring = null;
    return finish(() => api('POST', `/backups/${name}/restore`));
  }

  let chosen = $state(null);
  // A file locked with a passphrase: asked for, then sent again with it
  // (and asked again, saying why, when it doesn't open it).
  let locked = $state(null);
  let lockError = $state('');
  function fromFile(file = chosen, passphrase = '') {
    chosen = null;
    locked = null;
    const headers = passphrase ? passphraseHeader(passphrase) : {};
    return finish(
      () => sendFile('PUT', '/backups/upload-restore', file, { headers, onProgress: (done, total) => (progress = { done, total }) }),
      (err) => {
        if (err.status !== 428) return false;
        locked = file;
        lockError = passphrase ? err.message : '';
        return true;
      },
    );
  }

  // Download: as it is, or locked with a passphrase on the way.
  let downloading = $state(null);
  let pass = $state('');
  let again = $state('');
  let fetching = $state(null);
  let generated = $state('');
  const mismatch = $derived(!!pass && !!again && pass !== again);
  // A locked file holds every password hash and sign-in secret: not with "a".
  const short = $derived(!!pass && [...pass].length < MIN_BACKUP_PASSPHRASE);
  function generate() {
    generated = generateKey();
    pass = generated;
    again = generated;
  }
  function saveAs(href, name) {
    const a = document.createElement('a');
    a.href = href;
    a.download = name;
    document.body.append(a);
    a.click();
    a.remove();
  }
  async function download(e) {
    e.preventDefault();
    const b = downloading;
    if (!pass) {
      downloading = null;
      saveAs(`/api/backups/${b.name}/download`, b.name);
      return;
    }
    if (pass !== again || short) return;
    // Cancel stops it.
    fetching = new AbortController();
    error = '';
    try {
      const res = await fetch(`/api/backups/${b.name}/download`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ passphrase: pass }),
        credentials: 'same-origin',
        signal: fetching.signal,
      });
      if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || t('serverAnswered', { code: res.status }));
      const url = URL.createObjectURL(await res.blob());
      saveAs(url, `${b.name}.age`);
      setTimeout(() => URL.revokeObjectURL(url), 10_000);
      downloading = null;
    } catch (err) {
      if (err.name !== 'AbortError') error = err.message;
      downloading = null;
    }
    fetching = null;
  }
  function closeDownload() {
    fetching?.abort();
    downloading = null;
  }
  function openDownload(b) {
    pass = '';
    again = '';
    generated = '';
    downloading = b;
  }

  // Copies elsewhere: a token for fetching a fresh backup from elsewhere,
  // shown once when made.
  let made = $state(null);
  let asking = $state(null);
  let tokenBusy = $state(false);
  async function tokenCall(method) {
    asking = null;
    if (tokenBusy) return;
    tokenBusy = true;
    error = '';
    try {
      const r = await api(method, '/backups/token');
      if (method === 'POST') made = r.token;
      await load();
    } catch (err) {
      error = err.message;
    }
    tokenBusy = false;
  }
  const makeToken = () => tokenCall('POST');
  const tokenOff = () => tokenCall('DELETE');
  const pullCommand = (token) => `curl -fsS -H "Authorization: Bearer ${token}" -o periscope-$(date +\\%F).db.gz ${location.origin}/api/backups/pull`;

  // In powers of 1024, as the app's formatBytes.
  const size = bytes;
  const when = (at) => new Date(at * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
  // The scheduled time is in the server's time zone; where this browser's
  // differs, it's said here too.
  const zone = $derived(info?.zone ?? 'UTC');
  const local = $derived.by(() => {
    const [h, m] = time.split(':').map(Number);
    if (Number.isNaN(h) || Number.isNaN(m) || !info) return '';
    const offset = info.offset ?? 0;
    if (offset === -new Date().getTimezoneOffset() * 60) return '';
    const d = new Date();
    return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), h, m) - offset * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  });
  // When the next one is made, in a sentence: "A backup every day at 03:00
  // Europe/Berlin (9:00 PM here). Next: Oct 12, 2026, 9:00 PM."
  const scheduleHint = $derived.by(() => {
    const at = local ? t('bkTimeValue', { time, zone, local }) : t('backupServerTimeIn', { time, zone });
    const every = schedule === 'daily' ? t('backupServerEveryDay', { at })
      : schedule === 'weekly' ? t('backupServerEverySunday', { at })
      : t('backupServerEveryMonth', { at });
    return info?.next ? `${every} ${t('backupServerNext', { when: when(info.next) })}` : every;
  });
  // A sentence with a value set apart inside it (bold, or in code): the
  // words before and after it, so the sentence stays one string.
  const MARK = '\u0001';
  const cut = (text) => text.split(MARK);
</script>

<section class="card panel" aria-labelledby="backups">
  <h2 id="backups">{t('manageBackups')}</h2>
  <p class="muted">{t('bkIntro')}</p>
  {#if info?.locked}
    <p class="lock" role="status">{t('bkLocked')}</p>
  {/if}
  {#if phase}
    <p class="phase" role="status">{phase}</p>
    {#if progress}<progress max={progress.total} value={progress.done}></progress>{/if}
  {/if}
  {#if info}
    <form onsubmit={save}>
      <div class="field">
        <span class="label">{t('bkSchedule')}</span>
        <Segmented small label={t('bkSchedule')} value={schedule} disabled={info.locked} onchange={saveSchedule}
          options={[{ value: 'off', label: t('bkOff') }, { value: 'daily', label: t('bkDaily') }, { value: 'weekly', label: t('bkWeekly') }, { value: 'monthly', label: t('bkMonthly') }]} />
        {#if schedule !== 'off'}
          <span class="hint">{scheduleHint}</span>
        {/if}
      </div>
      {#if schedule !== 'off'}
        <div class="two">
          <div class="field">
            <label for="backup-time">{t('bkTime', { zone })}</label>
            <input id="backup-time" type="time" bind:value={time} disabled={info.locked} required>
          </div>
          <div class="field">
            <label for="backup-keep">{t('bkKeep')}</label>
            <input id="backup-keep" type="number" min="1" max="99" bind:value={retention} disabled={info.locked} required aria-describedby="backup-keep-hint">
            <span class="hint" id="backup-keep-hint">{t('bkKeepHint')}</span>
          </div>
        </div>
      {/if}
      <div class="end">
        {#if !info.locked && schedule !== 'off' && (time !== info.time || Number(retention) !== info.retention)}<button class="button primary" disabled={busy}>{t('manageSave')}</button>{/if}
      </div>
    </form>

    {#if info.last_error}<p class="error" role="alert">{t('bkFailed', { why: info.last_error })}</p>{/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}

    <div class="list-head">
      <h3>{t('bkKept')}</h3>
      <div class="actions">
        <button class="button" type="button" disabled={!!phase} onclick={() => picker.click()}>{t('bkFromFile')}</button>
        <button class="button primary" type="button" disabled={making || !!phase} onclick={now}>{making ? t('backupServerBackingUp') : t('bkNow')}</button>
      </div>
    </div>
    <input bind:this={picker} type="file" accept=".gz,.db,.sqlite,.age,application/gzip" hidden
      onchange={(e) => { chosen = e.currentTarget.files[0] ?? null; e.currentTarget.value = ''; }}>
    {#if info.backups.length}
      <ul>
        {#each info.backups as b (b.name)}
          <li>
            <div class="what">
              <b>{when(b.at)}</b>
              <span class="hint">{[t('bkRowInfo', { ago: ago(b.at), size: size(b.size) }), b.made === 'manual' ? t('bkMadeManual') : b.made === 'before_restore' ? t('bkMadeRestore') : null].filter(Boolean).join(', ')}</span>
            </div>
            <div class="actions">
              <button class="button small" type="button" disabled={!!phase} onclick={() => openDownload(b)}>{t('bkDownload')}</button>
              <button class="button small" type="button" disabled={!!phase} onclick={() => (restoring = b)}>{t('bkRestore')}</button>
              <button class="button small danger-text" type="button" disabled={!!phase} onclick={() => (deleting = b)}>{t('bkDelete')}</button>
            </div>
          </li>
        {/each}
      </ul>
    {:else}
      <p class="muted">{t('bkNone')}</p>
    {/if}
    <div class="list-head">
      <h3>{t('bkPull')}</h3>
      <div class="actions">
        {#if info.pull}
          <button class="button small" type="button" disabled={tokenBusy} onclick={() => (asking = 'remake')}>{t('bkPullRemake')}</button>
          <button class="button small danger-text" type="button" disabled={tokenBusy} onclick={() => (asking = 'off')}>{t('bkPullOff')}</button>
        {:else}
          <button class="button small" type="button" disabled={tokenBusy} onclick={makeToken}>{t('bkPullMake')}</button>
        {/if}
      </div>
    </div>
    <p class="hint">{t('bkPullIntro')}</p>
    {#if info.pull}
      <p class="hint">{info.pull.last ? t('bkPullUsed', { when: when(info.pull.since), ago: ago(info.pull.last) }) : t('bkPullUnused', { when: when(info.pull.since) })}</p>
    {/if}
    {@const [before, after] = cut(info.folder.startsWith('/data') ? t('backupServerFolderInData', { folder: MARK }) : t('backupServerFolder', { folder: MARK }))}
    <p class="hint">{before}<span class="mono">{info.folder}</span>{after}</p>
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

{#if restoring}
  <Modal title={t('bkRestoreTitle')} onClose={() => (restoring = null)}>
    {#snippet children()}
      {@const [before, after] = cut(t('bkRestoreBody', { when: MARK }))}
      <p>{before}<b>{when(restoring.at)}</b>{after}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => restore(restoring.name)}>{t('bkRestore')}</button>
    {/snippet}
  </Modal>
{/if}

{#if chosen}
  <Modal title={t('bkRestoreFileTitle')} onClose={() => (chosen = null)}>
    {#snippet children()}
      {@const [before, after] = cut(t('bkRestoreFileBody', { name: MARK, size: size(chosen.size) }))}
      <p>{before}<b>{chosen.name}</b>{after}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => fromFile()}>{t('bkRestore')}</button>
    {/snippet}
  </Modal>
{/if}

{#if locked}
  <PassphrasePrompt error={lockError} onSubmit={(p) => fromFile(locked, p)} onClose={() => ((locked = null), (lockError = ''))} />
{/if}

{#if downloading}
  <Modal title={t('bkDownloadTitle')} onClose={closeDownload}>
    {#snippet children()}
      <form id="download" class="lockform" onsubmit={download}>
        <p>{t('bkDownloadBody')}</p>
        <div class="field">
          <label for="download-pass">{t('bkPassphraseOptional')}</label>
          <input id="download-pass" type={generated && generated === pass ? 'text' : 'password'} autocomplete="new-password" bind:value={pass} aria-describedby="download-pass-hint">
          {#if pass}<span class="hint" id="download-pass-hint">{t('bkPassphraseShort', { n: MIN_BACKUP_PASSPHRASE })}</span>{/if}
          <StrengthMeter password={pass} />
          <div><button class="button small text" type="button" onclick={generate}>{t('syncGenerate')}</button></div>
          {#if generated && generated === pass}<p class="hint">{t('bkGeneratedNote')}</p>{/if}
        </div>
        {#if pass}
          <div class="field">
            <label for="download-again">{t('bkPassphraseAgain')}</label>
            <input id="download-again" type="password" autocomplete="new-password" bind:value={again} aria-invalid={mismatch}>
            {#if mismatch}<span class="error" role="alert">{t('bkPassphraseMismatch')}</span>{/if}
          </div>
        {/if}
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="submit" form="download" disabled={!!fetching || (!!pass && (pass !== again || short))}>{t('bkDownload')}</button>
    {/snippet}
  </Modal>
{/if}

{#if made}
  <Modal title={t('bkPullMadeTitle')} onClose={() => (made = null)}>
    {#snippet children()}
      <p>{t('bkPullMadeBody')}</p>
      <Copy label={t('bkPullCommand')} value={pullCommand(made)} />
    {/snippet}
    {#snippet footer(close)}
      <button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>
    {/snippet}
  </Modal>
{/if}

{#if asking}
  <Modal title={asking === 'off' ? t('bkPullOffTitle') : t('bkPullRemakeTitle')} onClose={() => (asking = null)}>
    {#snippet children()}
      <p>{asking === 'off' ? t('bkPullOffBody') : t('bkPullRemakeBody')}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      {#if asking === 'off'}
        <button class="button danger" type="button" onclick={tokenOff}>{t('bkPullOff')}</button>
      {:else}
        <button class="button primary" type="button" onclick={makeToken}>{t('bkPullRemake')}</button>
      {/if}
    {/snippet}
  </Modal>
{/if}

{#if deleting}
  <Modal title={t('bkDeleteTitle')} onClose={() => (deleting = null)}>
    {#snippet children()}
      {@const [before, after] = cut(t('bkDeleteBody', { when: MARK }))}
      <p>{before}<b>{when(deleting.at)}</b>{after}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" onclick={() => remove(deleting.name)}>{t('bkDelete')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  form { display: flex; flex-direction: column; gap: var(--s4); }
  .field { display: flex; flex-direction: column; gap: var(--s2); font-size: var(--fs-meta); font-weight: 600; min-width: 0; }
  .two { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: var(--s4); }
  .hint { display: block; font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .lock { margin: 0; padding: 10px 14px; border-radius: var(--r-md); background: var(--raised); color: var(--text-2); font-size: var(--fs-body); }
  .phase { margin: 0; padding: var(--s3) 14px; border-radius: var(--r-md); background: var(--accent-muted); color: var(--text); font-size: var(--fs-body); }
  progress { width: 100%; }
  .end { display: flex; justify-content: flex-end; align-items: center; gap: 10px; flex-wrap: wrap; }
  .list-head { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); flex-wrap: wrap; margin-top: var(--s1); }
  .list-head h3 { font-size: var(--fs-body); margin: 0; }
  .actions { display: flex; gap: var(--s2); flex-wrap: wrap; }
  ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; border: 1px solid var(--border); border-radius: var(--r-md); }
  li { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); flex-wrap: wrap; padding: var(--s3) 14px; }
  li + li { border-top: 1px solid var(--border); }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; font-size: var(--fs-body); }
  .button.small { height: 38px; padding: 0 14px; font-size: var(--fs-body); display: inline-flex; align-items: center; text-decoration: none; }
  .mono { font-family: var(--mono); font-size: var(--fs-meta); overflow-wrap: anywhere; }
  .lockform { display: flex; flex-direction: column; gap: var(--s3); }
  .lockform p { margin: 0; }
</style>
