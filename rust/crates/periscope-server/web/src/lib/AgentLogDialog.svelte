<!-- A computer's agent logs (Diagnostics on its page): the list (one for each
     session, one for the time between sessions), fetched once when it opens
     (and again with Refresh); picking one reads it, newest at the bottom,
     with a filter box, Save (a download) and Copy from the same text, as the Server
     Log has them and the app's computer page shows them. Each log is small
     enough to read whole (256 KB at most). -->
<script>
  import { onMount, tick } from 'svelte';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { toast } from './toast.svelte.js';
  import { logTitle, logDetail, logFileName } from './logs.js';
  import { t } from './i18n.js';

  let { device, onClose } = $props();

  let logs = $state(null);
  let listError = $state('');
  // The log being read, and its text.
  let log = $state(null);
  let text = $state(null);
  let loadError = $state('');
  let busy = $state(false);
  let query = $state('');
  let box = $state(null);
  // Each fetch's number: an answer to one superseded (another log opened,
  // or back to the list) is dropped.
  let asked = 0;

  async function fail(res) {
    throw new Error((await res.json().catch(() => null))?.error ?? t('agentLogNotSent', { name: device.name }));
  }

  async function loadList() {
    const mine = ++asked;
    busy = true;
    listError = '';
    try {
      const res = await fetch(`/api/devices/${device.id}/logs?list=true`, { credentials: 'same-origin', cache: 'no-store' });
      if (!res.ok) await fail(res);
      const listed = (await res.json()).logs ?? [];
      if (mine === asked) logs = listed;
    } catch (e) {
      if (mine === asked) listError = e.message;
    }
    if (mine === asked) busy = false;
  }

  async function loadLog() {
    const mine = ++asked;
    busy = true;
    loadError = '';
    try {
      const res = await fetch(`/api/devices/${device.id}/logs?log=${encodeURIComponent(log.id)}`, { credentials: 'same-origin', cache: 'no-store' });
      if (!res.ok) await fail(res);
      const read = await res.text();
      if (mine !== asked) return;
      text = read;
      // Newest at the bottom, in view.
      await tick();
      if (box) box.scrollTop = box.scrollHeight;
    } catch (e) {
      if (mine === asked) loadError = e.message;
    }
    if (mine === asked) busy = false;
  }

  function open(which) {
    log = which;
    text = null;
    query = '';
    loadLog();
  }

  function back() {
    asked++;
    log = null;
    text = null;
    loadError = '';
    busy = false;
  }

  // Once on opening, not on every refresh of the page behind (which hands
  // the dialog a new device every few seconds).
  onMount(loadList);

  // Split and lowered once per log, not on every key in the filter.
  const lines = $derived((text ?? '').split('\n').filter((l) => l !== ''));
  const lowered = $derived(lines.map((l) => l.toLowerCase()));
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    return q ? lines.filter((_, i) => lowered[i].includes(q)) : lines;
  });

  async function copy() {
    try {
      await navigator.clipboard.writeText(shown.join('\n') + '\n');
      toast(t('serverLogCopied'));
    } catch {
      toast(t('serverLogCopyFailedWeb'), { error: true });
    }
  }

  function download() {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([shown.join('\n') + '\n'], { type: 'text/plain' }));
    a.download = logFileName(device.name, log);
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
</script>

<Modal title={log ? logTitle(log) : t('agentLogsTitle')} wide onClose={() => onClose()}>
  {#snippet children()}
    {#if !log}
      <p class="muted">{t('agentLogsIntro', { name: device.name })}</p>
      {#if listError}
        <LoadError error={listError} onRetry={loadList} {busy} />
      {:else if logs === null}
        <Spinner />
      {:else if !logs.length}
        <p class="none">{t('agentLogsNone')}</p>
      {:else}
        <ul class="logs">
          {#each logs as l (l.id)}
            <li>
              <button type="button" onclick={() => open(l)}>
                <Icon name={l.kind === 'session' ? 'screencast' : 'scroll'} size={20} />
                <span class="what"><b>{logTitle(l)}</b><span>{logDetail(l)}</span></span>
                {#if l.kind === 'session' && !l.ended}<span class="now">{t('agentLogNow')}</span>{/if}
              </button>
            </li>
          {/each}
        </ul>
      {/if}
    {:else}
      <p class="muted">{t('agentLogReadIntro', { detail: logDetail(log) })}</p>
      <label class="search">
        <span class="visually-hidden">{t('serverLogFilter')}</span>
        <Icon name="magnifying-glass" size={18} />
        <input type="search" placeholder={t('serverLogFilter')} bind:value={query}>
      </label>
      {#if loadError}
        <LoadError error={loadError} onRetry={loadLog} {busy} />
      {:else if text === null}
        <Spinner />
      {:else}
        <!-- Focusable so it scrolls from the keyboard. -->
        <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
        <pre class="log" bind:this={box} tabindex="0" aria-label={t('agentLogTitle')}>{#if shown.length}{shown.join('\n')}{:else}<span class="none">{query.trim() ? t('serverLogNoMatch') : t('agentLogNone')}</span>{/if}</pre>
        <span class="hint">{t('serverLogLines', { count: shown.length })}</span>
      {/if}
    {/if}
  {/snippet}
  {#snippet footer()}
    {#if !log}
      <button class="button text" type="button" disabled={busy} onclick={loadList}><Icon name="arrow-clockwise" size={18} />{t('serverLogRefresh')}</button>
    {:else}
      <button class="button text back" type="button" onclick={back}><Icon name="arrow-left" size={18} />{t('agentLogAllLogs')}</button>
      <button class="button text" type="button" disabled={busy} onclick={loadLog}><Icon name="arrow-clockwise" size={18} />{t('serverLogRefresh')}</button>
      <!-- Copy is what asking for help needs: the main one, last (the app's the same). -->
      <button class="button" type="button" disabled={!shown.length} onclick={download}><Icon name="download-simple" size={18} />{t('serverLogSave')}</button>
      <button class="button primary" type="button" disabled={!shown.length} onclick={copy}><Icon name="copy" size={18} />{t('serverLogCopy')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .search { display: flex; align-items: center; gap: 10px; max-width: 420px; height: 44px; padding: 0 14px;
    border-radius: var(--r-md); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: var(--fs-body); }
  .log { margin: 0; height: min(460px, 55vh); overflow: auto; padding: var(--s3) 14px; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); font-family: var(--mono); font-size: var(--fs-caption); line-height: 1.55; white-space: pre-wrap; overflow-wrap: anywhere; }
  .log:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .none { color: var(--text-3); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); margin-top: -8px; }
  .logs { list-style: none; margin: 0; padding: 0; max-height: min(460px, 55vh); overflow: auto; border: 1px solid var(--border); border-radius: var(--r-md); }
  .logs li + li { border-top: 1px solid var(--border); }
  .logs button { display: flex; align-items: center; gap: 14px; width: 100%; min-height: 56px; padding: var(--s2) 14px; border: 0; background: transparent;
    color: var(--text-2); font: inherit; text-align: left; cursor: pointer; }
  .logs button:hover { background: var(--high); }
  .logs button:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .what { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex-grow: 1; }
  .what b { color: var(--text); font-weight: 600; font-size: var(--fs-body); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .what span { font-size: var(--fs-meta); color: var(--text-3); }
  .now { font-size: var(--fs-caption); font-weight: 600; color: var(--online); }
  .back { margin-right: auto; }
</style>
