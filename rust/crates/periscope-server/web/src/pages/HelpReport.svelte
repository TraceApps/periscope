<!-- One help session's Session Report, as the app's help_report_screen.dart
     shows it: the summary, who was in it, everything in time order (the
     chat as messages, the rest as Activity rows), and the computer's
     Technical Log folded away, with Copy and Download. Export as text, CSV
     or JSON; Print gives a clean page (no sidebar, no buttons). Wording is
     help-report.js's, the same as the app's. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Icon from '../lib/Icon.svelte';
  import MenuButton from '../lib/MenuButton.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { clock } from '../lib/time.js';
  import { toast } from '../lib/toast.svelte.js';
  import { localDay } from '../lib/activity-export.js';
  import { facts, sourceNote, countsLine, clipboardLine, stretch, item, reportText, reportCsv, reportJson, reportFileName, reportWhen } from '../lib/help-report.js';

  let { id, onBack, backLabel } = $props();

  let r = $state(null);
  let loadError = $state('');
  let busy = $state(false);

  async function load() {
    busy = true;
    try {
      r = await api('GET', `/help-reports/${id}`);
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
    busy = false;
  }
  $effect(() => { load(); });

  // Still going, or the computer's part on its way: looked at again now
  // and then while it's open and in view.
  $effect(() => {
    if (!r || (r.source !== 'live' && r.source !== 'waiting')) return;
    const every = setInterval(() => { if (document.visibilityState === 'visible') load(); }, 10_000);
    return () => clearInterval(every);
  });

  function save(text, name, type) {
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([text], { type }));
    a.download = name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
  const day = $derived(r ? localDay(new Date(r.started * 1000)) : '');
  function exportAs(format) {
    if (format === 'csv') save(reportCsv(r), reportFileName(r, day, 'csv'), 'text/csv;charset=utf-8');
    else if (format === 'json') save(reportJson(r), reportFileName(r, day, 'json'), 'application/json');
    else save(reportText(r), reportFileName(r, day, 'text'), 'text/plain;charset=utf-8');
  }
  async function copyLog() {
    try {
      await navigator.clipboard.writeText(r.log);
      toast(t('reportLogCopied'));
    } catch {
      toast(t('reportLogCopyFailed'), { error: true });
    }
  }

  const notes = $derived(r ? [sourceNote(r), r.cut ? t('reportCut') : null].filter(Boolean) : []);
  const extras = $derived(r ? [countsLine(r), clipboardLine(r)].filter(Boolean) : []);
</script>

{#if !r}
  <PageHead back={backLabel} backHref="/help-reports" {onBack} title={t('reportTitle')} />
  {#if loadError}<LoadError error={loadError} onRetry={load} {busy} />{:else}<Spinner />{/if}
{:else}
  <PageHead back={backLabel} backHref="/help-reports" {onBack} title={r.computer} intro={`${t('reportTitle')}, ${reportWhen(r.started)}`}>
    {#snippet actions()}
      <MenuButton label={t('reportExport')} icon="tray-arrow-up" text={t('reportExport')} items={[
        { label: t('reportExportText'), icon: 'file-text', run: () => exportAs('text') },
        { label: t('reportExportCsv'), icon: 'rows', run: () => exportAs('csv') },
        { label: t('reportExportJson'), icon: 'code', run: () => exportAs('json') },
      ]} />
      <button class="button small label-wide" type="button" aria-label={t('reportPrint')} title={t('reportPrint')} onclick={() => print()}><Icon name="printer" size={18} /><span class="label">{t('reportPrint')}</span></button>
    {/snippet}
  </PageHead>

  {#if loadError}<LoadError error={loadError} onRetry={load} {busy} />{/if}

  {#each notes as note (note)}
    <p class="note" role="note"><Icon name="info" size={18} /><span>{note}</span></p>
  {/each}

  <section aria-labelledby="summary">
    <h2 id="summary">{t('reportSummary')}</h2>
    <dl class="facts">
      {#each facts(r, reportWhen) as [label, value] (label)}<dt>{label}</dt><dd>{value}</dd>{/each}
    </dl>
    {#each extras as line (line)}<p class="extra muted">{line}</p>{/each}
  </section>

  <section aria-labelledby="people">
    <h2 id="people">{t('reportPeople')}</h2>
    <ul class="list">
      {#each r.people as p (p.name)}
        <li>
          <span class="tile" aria-hidden="true"><Icon name="user" size={17} /></span>
          <span class="grow"><span class="strong">{p.name}</span>{#if p.invited}<span class="pill">{t('reportInvited')}</span>{/if}</span>
          <span class="meta">{stretch(p, clock)}</span>
        </li>
      {:else}
        <li class="none muted">{t('reportPeopleNone')}</li>
      {/each}
    </ul>
  </section>

  <section aria-labelledby="timeline">
    <h2 id="timeline">{t('reportTimeline')}</h2>
    <ol class="timeline">
      {#each r.timeline as e, i (i)}
        {@const said = item(e, clock)}
        <li class:warn={said.warn} class:chat={e.type === 'chat'} class:here={said.here}>
          <time datetime={new Date(e.at * 1000).toISOString()}>{clock(e.at)}</time>
          <span class="dot" aria-hidden="true"><Icon name={said.icon} size={15} /></span>
          {#if e.type === 'chat'}
            <span class="body"><span class="who">{said.who}</span><span class="bubble" class:picture={e.picture}>{said.message}</span></span>
          {:else}
            <span class="body"><span>{said.text}</span>{#if said.sub}<span class="sub">{said.sub}</span>{/if}</span>
          {/if}
        </li>
      {/each}
    </ol>
  </section>

  <section aria-labelledby="log" class="log-section">
    <details class="log">
      <summary><Icon name="scroll" size={18} /><span id="log" class="grow">{t('reportTechnicalLog')}</span></summary>
      {#if r.log}
        <div class="log-actions">
          <button class="button small" type="button" onclick={copyLog}><Icon name="copy" size={16} />{t('reportLogCopy')}</button>
          <button class="button small" type="button" onclick={() => save(r.log, reportFileName(r, day, 'log'), 'text/plain;charset=utf-8')}><Icon name="download-simple" size={16} />{t('reportLogDownload')}</button>
        </div>
        <pre>{r.log}</pre>
      {:else}
        <p class="muted none">{t('reportLogNone')}</p>
      {/if}
    </details>
  </section>

  <p class="kept muted">{t('reportKeptUntil', { date: reportWhen(r.expires) })}</p>
{/if}

<style>
  section { margin-bottom: var(--s5); }
  h2 { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); margin: 0 var(--s1) var(--s2); }
  .note { display: flex; align-items: flex-start; gap: var(--s3); margin: 0 0 var(--s4); padding: var(--s3) var(--s4); border: 1px solid var(--border);
    border-radius: var(--r-md); background: var(--accent-muted); color: var(--text); font-size: var(--fs-body); }
  .note :global(svg) { flex: none; margin-top: 2px; color: var(--accent); }
  .facts { display: grid; grid-template-columns: 180px 1fr; margin: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .facts dt, .facts dd { margin: 0; padding: var(--s3) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .facts dt { color: var(--text-2); }
  .facts dd { overflow-wrap: anywhere; }
  .facts dt:last-of-type, .facts dd:last-of-type { border-bottom: 0; }
  .extra { margin: var(--s2) var(--s1) 0; font-size: var(--fs-body); }
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .list li { display: flex; align-items: center; gap: var(--s3); min-height: 52px; padding: var(--s2) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .list li:last-child { border-bottom: 0; }
  .list li.none { min-height: 48px; }
  .tile { display: inline-flex; align-items: center; justify-content: center; width: 30px; height: 30px; flex: none; border-radius: var(--r-sm);
    background: var(--high); color: var(--text-2); }
  .grow { flex: 1; min-width: 0; overflow-wrap: anywhere; }
  .strong { font-weight: 500; }
  .pill { margin-left: var(--s2); padding: 2px 8px; border-radius: 999px; background: var(--accent-muted); color: var(--accent); font-size: var(--fs-meta); font-weight: 600; white-space: nowrap; }
  .meta { font-size: var(--fs-meta); color: var(--text-2); font-variant-numeric: tabular-nums; text-align: right; }

  /* The timeline: the time, a dot on a line running down, then what
     happened; a message as a bubble under who said it (the person being
     helped's in the accent's tint). */
  .timeline { list-style: none; margin: 0; padding: var(--s3) var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .timeline li { position: relative; display: grid; grid-template-columns: 72px 30px minmax(0, 1fr); column-gap: var(--s3); align-items: start;
    padding: var(--s2) 0; font-size: var(--fs-body); }
  .timeline li::before { content: ''; position: absolute; left: calc(72px + var(--s3) + 14px); top: 0; bottom: 0; width: 2px; background: var(--border); }
  .timeline li:first-child::before { top: 50%; }
  .timeline li:last-child::before { bottom: 50%; }
  .timeline li:only-child::before { display: none; }
  .timeline time { padding-top: 5px; font-size: var(--fs-meta); color: var(--text-3); font-variant-numeric: tabular-nums; text-align: right; }
  .dot { position: relative; display: inline-flex; align-items: center; justify-content: center; width: 30px; height: 30px; border-radius: 50%;
    background: var(--high); color: var(--text-2); box-shadow: 0 0 0 4px var(--surface); }
  .warn .dot { background: var(--danger-muted); color: var(--danger); }
  .chat .dot { background: var(--accent-muted); color: var(--accent); }
  .body { display: flex; flex-direction: column; gap: 2px; padding-top: 5px; min-width: 0; overflow-wrap: anywhere; }
  .sub { font-size: var(--fs-meta); color: var(--text-2); }
  .warn .sub { color: var(--danger); }
  .who { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  .bubble { align-self: flex-start; max-width: 60ch; padding: var(--s2) var(--s3); border-radius: var(--r-md); border-top-left-radius: var(--r-sm);
    background: var(--high); white-space: pre-wrap; }
  .here .bubble { background: var(--accent-muted); }
  .bubble.picture { font-style: italic; color: var(--text-2); }

  .log { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .log summary { display: flex; align-items: center; gap: var(--s3); min-height: 52px; padding: 0 var(--s4); cursor: pointer; list-style: none; font-weight: 500; }
  .log summary:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .log-actions { display: flex; gap: var(--s2); padding: 0 var(--s4) var(--s3); }
  pre { margin: 0; max-height: 480px; overflow: auto; padding: var(--s3) var(--s4); border-top: 1px solid var(--border); background: var(--bg);
    font: 12.5px/1.5 var(--mono, ui-monospace, monospace); white-space: pre-wrap; overflow-wrap: anywhere; }
  .log .none { margin: 0; padding: 0 var(--s4) var(--s4); }
  .kept { font-size: var(--fs-meta); margin: 0 var(--s1) var(--s5); }

  @media (max-width: 560px) {
    .facts { grid-template-columns: 1fr; }
    .facts dt { padding-bottom: 0; border-bottom: 0; }
    .timeline { padding: var(--s2) var(--s3); }
    .timeline li { grid-template-columns: 30px minmax(0, 1fr); }
    .timeline li::before { left: 14px; }
    .timeline time { grid-column: 2; grid-row: 1; padding: 0; text-align: left; }
    .timeline .dot { grid-row: 1 / span 2; }
    .timeline .body { grid-column: 2; padding-top: 0; }
  }

  /* Printed: the report alone, light, every part open, nothing to press. */
  @media print {
    :global(nav), :global(.skip), :global(.page-head .actions), :global(.page-head .back), .log-actions { display: none !important; }
    :global(main) { padding: 0 !important; margin: 0 !important; }
    .note, .facts, .list, .timeline, .log { break-inside: auto; background: none; }
    .timeline li { break-inside: avoid; }
    pre { max-height: none; overflow: visible; }
    .log summary::before { display: none; }
  }
</style>
