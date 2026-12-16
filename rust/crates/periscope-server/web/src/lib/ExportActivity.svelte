<!-- Export Activity: which time and which format, then every matching
     entry fetched and saved as a file, with the count going up and Cancel
     while it works, and why it didn't with Try Again. The same dialog as
     the app's ExportActivityDialog (activity_export_dialog.dart).
     filter: { kinds, q, person, device } as the page asks for them. name:
     whose it is, when it's one computer's (computer) or person's (person). -->
<script>
  import Modal from './Modal.svelte';
  import Segmented from './Segmented.svelte';
  import Icon from './Icon.svelte';
  import { t } from './i18n.js';
  import { api } from './api.js';
  import { toast } from './toast.svelte.js';
  import { DEFAULT_RANGE, rangeSince, fetchAll, exportCsv, exportJson, exportFileName, localDay } from './activity-export.js';

  let { filter, computer = null, person = null, onClose } = $props();

  let range = $state(DEFAULT_RANGE);
  let format = $state('csv');
  let working = $state(false);
  let count = $state(0);
  let error = $state('');
  let none = $state(false);
  let stop = null;

  // Whose it is: a blank name is no name, as in the app.
  const named = (v) => (typeof v === 'string' && v.trim() ? v : null);
  const whose = $derived({ computer: named(computer), person: named(person) });
  const name = $derived(whose.computer ?? whose.person);
  const title = $derived(name ? t('activityExportFor', { name }) : t('activityExportTitle'));
  const body = $derived(whose.computer ? t('activityExportBodyComputer', { name: whose.computer }) : whose.person ? t('activityExportBodyPerson', { name: whose.person }) : t('activityExportBody'));

  async function run(close) {
    working = true;
    error = '';
    none = false;
    count = 0;
    stop = new AbortController();
    const signal = stop.signal;
    try {
      const since = rangeSince(range, Math.floor(Date.now() / 1000));
      const get = (query) => api('GET', `/activity?${new URLSearchParams(query)}`);
      const events = await fetchAll(get, filter, since, { signal, onProgress: (n) => (count = n) });
      if (!events.length) {
        none = true;
        working = false;
        return;
      }
      const file = exportFileName({ day: localDay(), computer: whose.computer, person: whose.person, format });
      const blob = format === 'json'
        ? new Blob([exportJson(events)], { type: 'application/json' })
        : new Blob([exportCsv(events)], { type: 'text/csv;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = Object.assign(document.createElement('a'), { href: url, download: file });
      document.body.append(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      toast(t('activityExportSaved', { name: file }));
      close(true);
    } catch (e) {
      if (e?.name === 'AbortError') return;
      // An older server, asked for a member's own computer: it lets only
      // admins see Activity at all.
      error = filter.device != null && e?.status === 403 ? t('activityExportOlderServer') : t('activityExportFailed', { error: e?.message ?? String(e) });
    }
    working = false;
  }

  function cancel(close) {
    stop?.abort();
    close(true);
  }

  const shown = (n) => n.toLocaleString();
</script>

<Modal {title} onClose={() => { stop?.abort(); onClose(); }}>
  {#snippet children()}
    <p class="muted">{body}</p>
    <div class="field" role="group" aria-label={t('activityExportRange')}>
      <span class="label">{t('activityExportRange')}</span>
      <Segmented label={t('activityExportRange')} value={range} disabled={working} fill onchange={(v) => { range = v; none = false; }}
        options={[{ value: 'week', label: t('activityExportWeek') }, { value: 'month', label: t('activityExportMonth') }, { value: 'all', label: t('activityExportAll') }]} />
    </div>
    <div class="field" role="group" aria-label={t('activityExportFormat')}>
      <span class="label">{t('activityExportFormat')}</span>
      <Segmented label={t('activityExportFormat')} value={format} disabled={working} fill onchange={(v) => (format = v)}
        options={[{ value: 'csv', label: t('activityExportCsv') }, { value: 'json', label: t('activityExportJson') }]} />
      <span class="hint">{format === 'json' ? t('activityExportJsonHint') : t('activityExportCsvHint')}</span>
    </div>
    {#if working}
      <div class="progress" role="status">
        <div class="loadbar" aria-hidden="true"></div>
        <span>{t('activityExporting', { count, shown: shown(count) })}</span>
      </div>
    {:else if none}
      <p class="note" role="status"><Icon name="magnifying-glass" size={18} />{t('activityExportNone')}</p>
    {:else if error}
      <p class="failed" role="alert"><Icon name="warning-circle" size={18} />{error}</p>
    {/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={() => cancel(close)}>{t('commonCancel')}</button>
    <button class="button primary" type="button" disabled={working} onclick={() => run(close)}>
      {#if working}<span class="spinner small" aria-hidden="true"></span>{:else}<Icon name={error ? 'arrow-counter-clockwise' : 'tray-arrow-up'} size={18} />{/if}
      {error ? t('commonTryAgain') : t('activityExport')}
    </button>
  {/snippet}
</Modal>

<style>
  .field { display: flex; flex-direction: column; gap: var(--s2); margin-top: var(--s4); }
  .label { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .progress { display: flex; flex-direction: column; gap: var(--s2); margin-top: var(--s4); font-size: var(--fs-body); color: var(--text-2);
    font-variant-numeric: tabular-nums; }
  .progress .loadbar { border-radius: 2px; }
  .note, .failed { display: flex; align-items: flex-start; gap: var(--s2); margin: var(--s4) 0 0; font-size: var(--fs-body); }
  .note { color: var(--text-2); }
  .failed { padding: var(--s3); border-radius: var(--r-md); background: var(--danger-muted); color: var(--danger); overflow-wrap: anywhere; }
  .note :global(svg), .failed :global(svg) { flex: none; margin-top: 2px; }
</style>
