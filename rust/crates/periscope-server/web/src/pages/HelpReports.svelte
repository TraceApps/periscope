<!-- Session Reports: every help session's report, newest first, for the
     helpers who were in it and admins (the server decides who sees which),
     as the app's help_reports_screen.dart lists them. Opened from Help
     Someone, and from Activity. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Icon from '../lib/Icon.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { duration } from '../lib/events.js';
  import { howEnded, helpersLine, reportWhen } from '../lib/help-report.js';

  let { onOpen, onBack = null, backLabel = '' } = $props();

  let reports = $state(null);
  let more = $state(false);
  let keepDays = $state(90);
  let loading = $state(false);
  let loadError = $state('');

  async function load(append = false) {
    loading = true;
    try {
      const before = append && reports?.length ? `?before=${reports.at(-1).id}` : '';
      const r = await api('GET', `/help-reports${before}`);
      reports = append ? [...reports, ...r.reports] : r.reports;
      more = r.more;
      keepDays = r.keep_days ?? 90;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
    loading = false;
  }
  $effect(() => { load(); });
</script>

<PageHead title={t('reportsTitle')} intro={t('reportsIntro', { days: keepDays })} back={onBack ? backLabel : null} backHref="/devices" {onBack} />

{#if loadError}<LoadError error={loadError} onRetry={() => load()} busy={loading} />{/if}

{#if !reports && !loadError}
  <Spinner />
{:else if reports && !reports.length}
  <Empty icon="notebook" title={t('reportsEmptyTitle')}>{t('reportsEmptyBody')}</Empty>
{:else if reports}
  <ul class="list">
    {#each reports as r (r.id)}
      <li>
        <a href="/help-reports/{r.id}" onclick={(e) => { e.preventDefault(); onOpen(r.id); }}>
          <span class="tile" class:warn={r.how === 'lost'} aria-hidden="true"><Icon name={r.how ? 'notebook' : 'headset'} size={17} /></span>
          <span class="text">
            <span class="name">{r.computer}{#if r.os}<span class="os">{r.os}</span>{/if}</span>
            <span class="meta">{helpersLine(r)}</span>
            <span class="meta">{howEnded(r)}</span>
            <span class="meta phone">{reportWhen(r.started)}, {duration(r.seconds ?? 0)}</span>
          </span>
          <span class="when">
            <time datetime={new Date(r.started * 1000).toISOString()}>{reportWhen(r.started)}</time>
            <span>{duration(r.seconds ?? 0)}</span>
          </span>
          <Icon name="caret-right" size={18} />
        </a>
      </li>
    {/each}
  </ul>
  {#if more}
    <div class="more"><button class="button" type="button" disabled={loading} onclick={() => load(true)}>{#if loading}<span class="spinner small" aria-hidden="true"></span>{/if}{t('activityMore')}</button></div>
  {/if}
{/if}

<style>
  .list { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  li { border-bottom: 1px solid var(--border); }
  li:last-child { border-bottom: 0; }
  a { display: flex; align-items: center; gap: var(--s3); min-height: 64px; padding: var(--s3) var(--s4); color: inherit; text-decoration: none;
    transition: background-color var(--quick) var(--ease); }
  a:hover { background: var(--high); color: inherit; }
  a:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  a > :global(svg:last-child) { color: var(--text-3); flex: none; }
  .tile { display: inline-flex; align-items: center; justify-content: center; width: 30px; height: 30px; flex: none; border-radius: var(--r-sm);
    background: var(--high); color: var(--text-2); }
  .tile.warn { background: var(--danger-muted); color: var(--danger); }
  .text { display: flex; flex-direction: column; gap: 1px; flex: 1; min-width: 0; }
  .name { font-weight: 600; overflow-wrap: anywhere; }
  .os { margin-left: var(--s2); font-weight: 400; font-size: var(--fs-meta); color: var(--text-3); }
  .meta { font-size: var(--fs-meta); color: var(--text-2); }
  .when { display: flex; flex-direction: column; align-items: flex-end; gap: 1px; flex: none; font-size: var(--fs-meta); color: var(--text-2);
    font-variant-numeric: tabular-nums; text-align: right; }
  .more { display: flex; justify-content: center; margin: var(--s4) 0 var(--s5); }
  .phone { display: none; }
  /* A phone: when and how long under the rest, not beside it. */
  @media (max-width: 560px) {
    .when { display: none; }
    .phone { display: block; }
  }
</style>
