<!-- Recordings: sessions recorded by their computers and kept on the server
     (recordings.rs), newest first, for admins and each computer's owner
     (the server decides who sees which), as the app's recordings_screen.dart
     lists them. Filtered by computer and by person; opened from Activity
     and from Server > Features. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Icon from '../lib/Icon.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import Select from '../lib/Select.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { duration } from '../lib/events.js';
  import { bytes } from '../lib/health.js';
  import { notes, recordingPeople, listFilters } from '../lib/recordings.js';
  import { reportWhen } from '../lib/help-report.js';

  let { onOpen, onBack = null, backLabel = '' } = $props();

  let list = $state(null);
  let more = $state(false);
  let computers = $state([]);
  let people = $state([]);
  // How they're kept, as the server says: said once it has.
  let keepDays = $state(null);
  let mostGb = $state(null);
  let on = $state(true);
  // The filters start as the address has them (a computer's page opens
  // this kept to that computer) and stay in it, for reload and Back.
  const asked = new URLSearchParams(location.search);
  let device = $state(asked.get('device') ?? '');
  let person = $state(asked.get('person') ?? '');
  let loading = $state(false);
  let loadError = $state('');

  async function load(append = false) {
    loading = true;
    try {
      const q = new URLSearchParams();
      if (device) q.set('device', device);
      if (person) q.set('person', person);
      listFilters.query = q.size ? `?${q}` : '';
      if (!append && location.search !== listFilters.query) history.replaceState(history.state, '', `/recordings${listFilters.query}`);
      if (append && list?.length) q.set('before', list.at(-1).id);
      const s = q.toString();
      const r = await api('GET', `/recordings${s ? `?${s}` : ''}`);
      list = append ? [...list, ...r.recordings] : r.recordings;
      more = r.more;
      computers = r.computers ?? [];
      people = r.people ?? [];
      keepDays = r.keep_days ?? null;
      mostGb = r.most_gb ?? null;
      on = r.on !== false;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
    loading = false;
  }
  $effect(() => { load(); });

  // Some still on their way from their computers: looked at again now and
  // then while the page is in view, for how far along they are.
  const arriving = $derived(!!list?.some((r) => r.state === 'arriving'));
  $effect(() => {
    if (!arriving) return;
    const every = setInterval(() => { if (document.visibilityState === 'visible' && !loading) load(); }, 10_000);
    return () => clearInterval(every);
  });

  function pick(which, v) {
    if (which === 'device') device = v;
    else person = v;
    list = null;
    load();
  }

  const filtered = $derived(!!device || !!person);
  const percent = (r) => (r.size ? Math.min(99, Math.floor(((r.received ?? 0) / r.size) * 100)) : 0);
  const icon = (r) => (r.state === 'empty' ? 'video-camera-slash' : 'video-camera');
  // How long and how big, where there's something to say (no "0 B").
  const facts = (r) => [r.seconds > 0 ? duration(r.seconds) : null, r.size > 0 ? bytes(r.size) : null].filter(Boolean);
</script>

<PageHead title={t('recordingsTitle')} intro={keepDays != null && mostGb != null ? t('recordingsIntro', { days: keepDays, space: `${mostGb} GB` }) : null} back={onBack ? backLabel : null} backHref="/activity" {onBack} />

{#if !on}<p class="note" role="note"><Icon name="info" size={18} /><span>{t('recordingsOff')}</span></p>{/if}

{#if computers.length > 1 || people.length > 1 || filtered}
  <div class="tools">
    <div class="filter">
      <span class="label">{t('recordingsComputer')}</span>
      <Select label={t('recordingsComputer')} value={device} onchange={(v) => pick('device', v)}
        options={[{ value: '', label: t('recordingsAllComputers') }, ...computers.map((c) => ({ value: String(c.id), label: c.name }))]} />
    </div>
    <div class="filter">
      <span class="label">{t('recordingsPerson')}</span>
      <Select label={t('recordingsPerson')} value={person} onchange={(v) => pick('person', v)}
        options={[{ value: '', label: t('recordingsEveryone') }, ...people.map((p) => ({ value: p, label: p }))]} />
    </div>
  </div>
{/if}

{#if loadError}<LoadError error={loadError} onRetry={() => load()} busy={loading} />{/if}

{#if !list && !loadError}
  <Spinner />
{:else if list && !list.length && filtered}
  <p class="none muted">{t('recordingsNoMatch')}</p>
{:else if list && !list.length}
  <Empty icon="video-camera" title={t('recordingsEmptyTitle')}>{t('recordingsEmptyBody')}</Empty>
{:else if list}
  <ul class="list">
    {#each list as r (r.id)}
      <li>
        <a href="/recordings/{r.id}" onclick={(e) => { e.preventDefault(); onOpen(r.id); }}>
          <span class="tile" class:warn={r.state === 'empty' || !!r.cut} aria-hidden="true"><Icon name={icon(r)} size={17} /></span>
          <span class="text">
            <span class="name">{r.computer}{#if r.os}<span class="os">{r.os}</span>{/if}{#if r.part > 1}<span class="chip">{t('recordingPart', { n: r.part })}</span>{/if}</span>
            {#if r.people?.length}<span class="meta">{recordingPeople(r)}</span>{/if}
            {#if r.state === 'arriving'}<span class="meta accent">{t('recordingArriving', { percent: percent(r) })}</span>{/if}
            {#each notes(r) as n (n)}<span class="meta warn">{n}</span>{/each}
            <span class="meta phone">{[reportWhen(r.started), ...facts(r)].join(', ')}</span>
          </span>
          <span class="when">
            <time datetime={new Date(r.started * 1000).toISOString()}>{reportWhen(r.started)}</time>
            {#if facts(r).length}<span>{facts(r).join(', ')}</span>{/if}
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
  .note { display: flex; align-items: flex-start; gap: var(--s3); margin: 0 0 var(--s4); padding: var(--s3) var(--s4); border: 1px solid var(--border);
    border-radius: var(--r-md); background: var(--accent-muted); color: var(--text); font-size: var(--fs-body); }
  .note :global(svg) { flex: none; margin-top: 2px; color: var(--accent); }
  .tools { display: flex; align-items: flex-end; gap: var(--s3); margin-bottom: var(--s4); flex-wrap: wrap; }
  .filter { display: flex; flex-direction: column; gap: var(--s1); width: 240px; max-width: 100%; }
  .filter .label { font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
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
  .chip { margin-left: var(--s2); padding: 1px 8px; border-radius: 999px; background: var(--high); color: var(--text-2); font-size: var(--fs-meta); font-weight: 600; white-space: nowrap; }
  .meta { font-size: var(--fs-meta); color: var(--text-2); }
  .meta.accent { color: var(--accent); }
  .meta.warn { color: var(--danger); }
  .when { display: flex; flex-direction: column; align-items: flex-end; gap: 1px; flex: none; font-size: var(--fs-meta); color: var(--text-2);
    font-variant-numeric: tabular-nums; text-align: right; }
  .none { margin: 0; padding: var(--s5) var(--s4); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); text-align: center; }
  .more { display: flex; justify-content: center; margin: var(--s4) 0 var(--s5); }
  .phone { display: none; }
  /* A phone: when, how long and how big under the rest, not beside it. */
  @media (max-width: 560px) {
    .when { display: none; }
    .phone { display: block; }
    .filter { width: 100%; }
  }
</style>
