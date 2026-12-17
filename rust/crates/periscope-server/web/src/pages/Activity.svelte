<!-- What happened on the server (admins): newest first, a day at a time,
     narrowed to one kind of thing or to a name. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import { t } from '../lib/i18n.js';
  import { api } from '../lib/api.js';
  import { clock, span, dayHeading } from '../lib/time.js';
  import Icon from '../lib/Icon.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import Modal from '../lib/Modal.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import { describe, diffLines } from '../lib/events.js';
  import { activityExtras } from '../lib/admin-words.js';
  import ExportActivity from '../lib/ExportActivity.svelte';
  import { hasReport, openReports } from '../lib/help-report.js';
  import { hasRecording, openRecordings } from '../lib/recordings.js';

  const FILTERS = [
    { key: 'all', label: t('activityAll'), kinds: [] },
    {
      key: 'connections',
      label: t('activityConnections'),
      kinds: ['connect', 'connect_failed', 'session_start', 'session_end', 'session_ended', 'session_joined', 'control_asked', 'control_given', 'control_taken', 'control_released', 'viewer_removed', 'help_link_made', 'helper_invited', 'helper_invite_used', 'handed_over', 'help_link_canceled', 'help_started', 'help_ended', 'input_blocked', 'input_unblocked', 'privacy_started', 'privacy_ended', 'computer_locked', 'forward_started', 'forward_stopped', 'recording_saved', 'recording_missed', 'printed'],
    },
    { key: 'sign-ins', label: t('activitySignIns'), kinds: ['sign_in', 'sign_in_failed', 'sign_out', 'device_signed_out', 'devices_signed_out', 'password_changed', 'password_set', 'password_reset',
      'email_changed', 'two_step_on', 'two_step_off', 'two_step_reset', 'recovery_codes', 'sso_provider_added', 'sso_provider_changed', 'sso_provider_removed', 'sso_linked', 'sso_unlinked', 'password_login_on', 'password_login_off', 'reset_link_emailed'] },
    {
      key: 'computers',
      label: t('activityComputers'),
      kinds: ['device_added', 'device_rejoined', 'device_removed', 'device_left', 'device_shared', 'device_changed', 'wake_sent', 'host_wake_sent', 'host_power', 'computer_power', 'computer_power_failed', 'command_run', 'diagnostics_on', 'diagnostics_off', 'connection_notices', 'lock_on_disconnect', 'note_left', 'note_read', 'logs_fetched', 'install_link_made', 'deploy_key_made', 'deploy_key_revoked', 'agent_update', 'agent_updated', 'agent_update_failed', 'controller_support', 'controller_support_done', 'controller_support_failed', 'display_support', 'display_support_done', 'display_support_failed', 'share_link_made', 'share_link_revoked', 'file_downloaded', 'file_uploaded', 'folder_made', 'file_renamed', 'file_deleted', 'recording_viewed', 'recording_downloaded', 'recording_deleted'],
    },
    {
      key: 'people',
      label: t('activityPeople'),
      kinds: ['setup', 'server_renamed', 'password_policy', 'pictures_on', 'pictures_off', 'backup_made', 'backup_schedule', 'backup_deleted', 'backup_downloaded', 'backup_restored', 'backup_token_made', 'backup_token_off', 'backup_pulled', 'web_terminal_on', 'web_terminal_off', 'block_input_on', 'block_input_off', 'privacy_mode_on', 'privacy_mode_off', 'run_command_on', 'run_command_off', 'recording_on', 'recording_off', 'recordings_kept', 'recordings_pruned', 'terminal_opened', 'files_opened', 'remote_desktop_opened', 'email_settings_changed', 'email_test_sent', 'invite_made', 'invite_canceled', 'person_joined', 'person_removed', 'role_changed', 'reset_link_made', 'renamed'],
    },
  ];

  let filter = $state('all');
  let query = $state('');
  let events = $state(null);
  let more = $state(false);
  let loading = $state(false);
  let undoing = $state(null);
  let confirmUndo = $state(null);
  async function undo(e, close) {
    close();
    undoing = e.id;
    try {
      await api('POST', `/activity/${e.id}/undo`);
      error = '';
      toast(t('activityUndoneToast'));
      await load();
    } catch (err) {
      error = err.message;
    }
    undoing = null;
  }
  let error = $state('');
  let loadError = $state('');
  // Export: what the page shows now (its filter, search and person), all
  // of it, not only what's loaded.
  let exporting = $state(null);
  function openExport() {
    exporting = { kinds: FILTERS.find((f) => f.key === filter).kinds, q: query, person: person == null ? null : Number(person) };
  }

  // Only one person's, from their page's See All Activity: a chip clears it.
  const asked = new URLSearchParams(location.search);
  let person = $state(asked.get('person'));
  const personName = asked.get('name') ?? '';
  function clearPerson() {
    person = null;
    history.replaceState(null, '', '/activity');
    load();
  }

  // Which request is the newest: one that answers late (a Load More from
  // before the filter changed) is dropped, as the app's.
  let generation = 0;
  async function load(append = false) {
    const mine = ++generation;
    loading = true;
    try {
      const params = new URLSearchParams();
      const kinds = FILTERS.find((f) => f.key === filter).kinds;
      if (kinds.length) params.set('kinds', kinds.join(','));
      if (query.trim()) params.set('q', query.trim());
      if (person) params.set('person', person);
      if (append && events?.length) params.set('before', events[events.length - 1].id);
      const r = await api('GET', `/activity?${params}`);
      if (mine !== generation) return;
      events = append ? [...events, ...r.events] : r.events;
      more = r.more;
      loadError = '';
    } catch (e) {
      if (mine !== generation) return;
      loadError = e.message;
    }
    loading = false;
  }

  // Again whenever the filter or the search changes (the search once
  // typing pauses).
  let typing;
  $effect(() => {
    filter;
    const q = query;
    clearTimeout(typing);
    typing = setTimeout(() => load(), q ? 250 : 0);
    return () => clearTimeout(typing);
  });

  // (Not a parameter named t: that hid the words' t() and broke the page.)
  const day = (at) => dayHeading(at, { today: t('timeToday'), yesterday: t('timeYesterday') });
  const time = clock;

  const days = $derived.by(() => {
    const out = [];
    for (const e of events ?? []) {
      const d = day(e.at);
      if (out.at(-1)?.day !== d) out.push({ day: d, events: [] });
      const rows = out.at(-1).events;
      // The same thing again straight after (a run of sign-ins, say) is one
      // row with a count, unless it can be undone or has changes to show.
      const plain = !e.undoable && !e.undone && !hasReport(e) && !hasRecording(e) && diffLines(e).length === 0;
      const sig = plain ? `${e.kind}|${e.ip ?? ''}|${describe(e).text}` : null;
      const last = rows.at(-1);
      if (sig && last?.sig === sig) {
        last.count++;
        last.oldest = e.at;
      } else {
        rows.push({ e, sig, count: 1, oldest: e.at });
      }
    }
    return out;
  });
</script>

<PageHead title={t('manageActivity')} intro={t('activityIntro')}>
  {#snippet actions()}
    <button class="button label-wide" type="button" aria-label={t('reportsTitle')} title={t('reportsTitle')} onclick={() => openReports(null, '/activity')}><Icon name="notebook" size={18} /><span class="label">{t('reportsTitle')}</span></button>
    <button class="button label-wide" type="button" aria-label={t('recordingsTitle')} title={t('recordingsTitle')} onclick={() => openRecordings(null, '/activity')}><Icon name="video-camera" size={18} /><span class="label">{t('recordingsTitle')}</span></button>
    <button class="button label-wide" type="button" aria-label={t('activityExport')} title={t('activityExportTitle')} onclick={openExport}><Icon name="tray-arrow-up" size={18} /><span class="label">{t('activityExport')}</span></button>
  {/snippet}
</PageHead>

{#if exporting}<ExportActivity filter={exporting} person={exporting.person != null ? personName : null} onClose={() => (exporting = null)} />{/if}

<div class="tools">
  <label class="search">
    <span class="visually-hidden">{t('activitySearchLabel')}</span>
    <Icon name="magnifying-glass" size={18} />
    <input type="search" placeholder={t('activitySearch')} bind:value={query}>
  </label>
  <Segmented label={t('activityShow')} value={filter} onchange={(v) => (filter = v)} options={FILTERS.map((f) => ({ value: f.key, label: f.label }))} />
</div>

{#if person}
  <div class="only"><span class="chip"><Icon name="user" size={16} />{t('activityOnlyPerson', { name: personName })}
    <button type="button" class="x" aria-label={t('commonClear')} onclick={clearPerson}><Icon name="x" size={14} /></button></span></div>
{/if}

{#if loading && events}<div class="refetch loadbar" role="status" aria-label={t('activityLoading')}></div>{/if}

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={() => load()} busy={loading} />{/if}

{#if !events && !loadError}
  <Spinner />
{:else if events && !events.length}
  <Empty compact icon={query || filter !== 'all' ? 'magnifying-glass' : 'clock-counter-clockwise'} title={query || filter !== 'all' ? t('activityNoMatchTitle') : t('activityEmptyTitle')}>
    {query || filter !== 'all' ? t('activityNoMatchBody') : t('activityEmptyBody')}
    {#snippet action()}
      {#if query || filter !== 'all'}<button class="button" type="button" onclick={() => { query = ''; filter = 'all'; }}>{t('hostsClearFilters')}</button>{/if}
    {/snippet}
  </Empty>
{/if}

{#each days as d (d.day)}
  <section class="day" aria-label={d.day}>
    <h2>{d.day}</h2>
    <ol>
      {#each d.events as { e, count, oldest } (e.id)}
        {@const say = describe(e)}
        {@const xs = activityExtras(e, count > 1 ? span(oldest, e.at) : time(e.at))}
        <li class:warn={say.warn}>
          <span class="icon" aria-hidden="true"><Icon name={say.icon} size={17} /></span>
          <span class="text">{say.text}{#if count > 1}<span class="times">, {t('activityTimes', { count })}</span>{/if}
            {#each diffLines(e) as line (line)}<span class="diff">{line}</span>{/each}</span>
          <!-- Undo, then the extras in one order on every side: Undone,
               where from, the time (admin-words.js). -->
          <span class="meta">
            {#if e.undoable}<button class="button small" type="button" disabled={undoing === e.id} onclick={() => (confirmUndo = e)}>{t('activityUndo')}</button>{/if}
            {#if hasReport(e)}<button class="button small" type="button" onclick={() => openReports(e.device_id, '/activity')}>{t('reportView')}</button>{/if}
            {#if hasRecording(e)}<button class="button small" type="button" onclick={() => openRecordings(e.detail.recording, '/activity')}>{t('activityPlayRecording')}</button>{/if}
            {#each xs.slice(0, -1) as x (x)}<span class="ip">{x}</span>{/each}
            <time datetime={new Date(e.at * 1000).toISOString()}>{xs.at(-1)}</time>
          </span>
        </li>
      {/each}
    </ol>
  </section>
{/each}

{#if confirmUndo}
  <Modal title={t('activityUndoTitle')} onClose={() => (confirmUndo = null)}>
    {#snippet children()}
      <p>{describe(confirmUndo).text}</p>
      {#each diffLines(confirmUndo) as line (line)}<p class="muted">{line}</p>{/each}
      <p class="muted">{t('activityUndoBody')}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" onclick={() => undo(confirmUndo, close)}>{t('activityUndo')}</button>
    {/snippet}
  </Modal>
{/if}

{#if more}
  <div class="more"><button class="button" type="button" disabled={loading} onclick={() => load(true)}>{#if loading}<span class="spinner small" aria-hidden="true"></span>{/if}{t('activityMore')}</button></div>
{/if}

<style>
  .refetch { margin: -16px 0 var(--s4); }
  .only { margin: -12px 0 20px; }
  .chip { display: inline-flex; align-items: center; gap: var(--s2); min-height: 36px; padding: 0 6px 0 var(--s3); border-radius: 999px;
    border: 1px solid var(--border-strong); background: var(--surface); font-size: var(--fs-body); }
  .chip .x { display: inline-flex; align-items: center; justify-content: center; width: 28px; height: 28px; border: 0; border-radius: 50%;
    background: transparent; color: var(--text-2); cursor: pointer; }
  .chip .x:hover { background: var(--high); color: var(--text); }
  .tools { display: flex; align-items: center; gap: var(--s3); margin-bottom: var(--s5); flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; width: 340px; max-width: 100%; height: 44px; padding: 0 14px;
    border-radius: var(--r-md); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: var(--fs-body); }
  .diff { display: block; font-size: var(--fs-meta); color: var(--text-3); }
  .day { margin-bottom: var(--s5); }
  .day h2 { font-size: var(--fs-meta); font-weight: 600; color: var(--text-3); margin-bottom: var(--s2); }
  ol { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  li { display: flex; align-items: center; gap: var(--s3); min-height: 56px; padding: var(--s3) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  li:last-child { border-bottom: 0; }
  /* The icon in a tile, as the app's row. */
  .icon { display: inline-flex; align-items: center; justify-content: center; width: 30px; height: 30px; border-radius: var(--r-sm);
    background: var(--high); color: var(--text-2); flex-shrink: 0; }
  li.warn .icon { background: var(--danger-muted); color: var(--danger); }
  .text { flex-grow: 1; min-width: 0; }
  .meta { display: flex; align-items: center; gap: 14px; flex-shrink: 0; font-size: var(--fs-meta); color: var(--text-2);
    font-variant-numeric: tabular-nums; }
  .ip { font-size: var(--fs-meta); font-variant-numeric: tabular-nums; color: var(--text-3); }
  .times { color: var(--text-3); }
  .more { display: flex; justify-content: center; margin: var(--s2) 0 var(--s5); }

  /* A phone: what happened, then the extras on a line under it, beside
     the tile (the app's two-line row). */
  @media (max-width: 700px) {
    .search { width: 100%; }
    li { display: grid; grid-template-columns: 30px minmax(0, 1fr); column-gap: var(--s3); row-gap: 2px; align-items: start; }
    .meta { grid-column: 2; flex-wrap: wrap; gap: var(--s1) var(--s2); }
    .meta .ip:not(:last-child)::after, .meta time:not(:last-child)::after { content: ','; }
    .meta .button { order: 9; margin-top: var(--s1); }
  }
</style>
