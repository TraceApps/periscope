<!-- What happened on the server (admins): newest first, a day at a time,
     narrowed to one kind of thing or to a name. -->
<script>
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import { describe } from '../lib/events.js';

  const FILTERS = [
    { key: 'all', label: 'All', kinds: [] },
    {
      key: 'connections',
      label: 'Connections',
      kinds: ['connect', 'connect_failed', 'session_start', 'session_end', 'help_link_made', 'help_started', 'help_ended'],
    },
    { key: 'sign-ins', label: 'Sign-Ins', kinds: ['sign_in', 'sign_in_failed', 'sign_out', 'password_changed', 'password_reset',
      'two_step_on', 'two_step_off', 'two_step_reset', 'recovery_codes'] },
    {
      key: 'computers',
      label: 'Computers',
      kinds: ['device_added', 'device_rejoined', 'device_removed', 'device_left', 'device_shared', 'device_changed', 'diagnostics_on', 'diagnostics_off', 'logs_fetched', 'install_link_made', 'deploy_key_made', 'deploy_key_revoked', 'agent_update'],
    },
    {
      key: 'people',
      label: 'People',
      kinds: ['setup', 'server_renamed', 'password_policy', 'invite_made', 'invite_canceled', 'person_joined', 'person_removed', 'role_changed', 'reset_link_made', 'renamed'],
    },
  ];

  let filter = $state('all');
  let query = $state('');
  let events = $state(null);
  let more = $state(false);
  let loading = $state(false);
  let error = $state('');

  async function load(append = false) {
    loading = true;
    try {
      const params = new URLSearchParams();
      const kinds = FILTERS.find((f) => f.key === filter).kinds;
      if (kinds.length) params.set('kinds', kinds.join(','));
      if (query.trim()) params.set('q', query.trim());
      if (append && events?.length) params.set('before', events[events.length - 1].id);
      const r = await api('GET', `/activity?${params}`);
      events = append ? [...events, ...r.events] : r.events;
      more = r.more;
      error = '';
    } catch (e) {
      error = e.message;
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

  const day = (t) => {
    const date = new Date(t * 1000);
    const today = new Date();
    const yesterday = new Date(Date.now() - 86400000);
    const same = (a, b) => a.toDateString() === b.toDateString();
    if (same(date, today)) return 'Today';
    if (same(date, yesterday)) return 'Yesterday';
    return date.toLocaleDateString([], { weekday: 'long', month: 'long', day: 'numeric' });
  };
  const time = (t) => new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

  const days = $derived.by(() => {
    const out = [];
    for (const e of events ?? []) {
      const d = day(e.at);
      if (out.at(-1)?.day !== d) out.push({ day: d, events: [] });
      out.at(-1).events.push(e);
    }
    return out;
  });
</script>

<div class="head">
  <h1>Activity</h1>
  <p class="muted">Sign-ins, connections, computers and people, for the last 90 days.</p>
</div>

<div class="tools">
  <label class="search">
    <span class="visually-hidden">Search activity</span>
    <Icon name="search" size={18} />
    <input type="search" placeholder="Search by person, computer or address" bind:value={query}>
  </label>
  <div class="filters" role="group" aria-label="Show">
    {#each FILTERS as f (f.key)}
      <button type="button" class:on={filter === f.key} aria-pressed={filter === f.key} onclick={() => (filter = f.key)}>{f.label}</button>
    {/each}
  </div>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if events && !events.length}
  <p class="muted none">{query || filter !== 'all' ? 'Nothing matches.' : 'Nothing yet.'}</p>
{/if}

{#each days as d (d.day)}
  <section class="day" aria-label={d.day}>
    <h2>{d.day}</h2>
    <ol>
      {#each d.events as e (e.id)}
        {@const say = describe(e)}
        <li class:warn={say.warn}>
          <span class="icon" aria-hidden="true"><Icon name={say.icon} size={18} /></span>
          <span class="text">{say.text}</span>
          <span class="meta">
            {#if e.ip}<span class="ip">{e.ip}</span>{/if}
            <time datetime={new Date(e.at * 1000).toISOString()}>{time(e.at)}</time>
          </span>
        </li>
      {/each}
    </ol>
  </section>
{/each}

{#if more}
  <div class="more"><button class="button" type="button" disabled={loading} onclick={() => load(true)}>Show Older</button></div>
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: 24px; }
  .tools { display: flex; align-items: center; gap: 12px; margin-bottom: 24px; flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; width: 340px; max-width: 100%; height: 44px; padding: 0 14px;
    border-radius: var(--radius); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: 14px; }
  .filters { display: flex; gap: 6px; padding: 4px; border-radius: 12px; background: var(--surface); border: 1px solid var(--border);
    overflow-x: auto; max-width: 100%; }
  .filters button { flex-shrink: 0; height: 36px; padding: 0 14px; border-radius: 8px; border: 0; background: transparent;
    color: var(--text-2); font-size: 14px; font-weight: 500; cursor: pointer; }
  .filters button.on { background: var(--high); color: var(--text); font-weight: 600; }
  .day { margin-bottom: 24px; }
  .day h2 { font-size: 13px; font-weight: 600; letter-spacing: 0.4px; text-transform: uppercase; color: var(--text-3); margin-bottom: 8px; }
  ol { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); overflow: hidden; }
  li { display: flex; align-items: center; gap: 14px; min-height: 56px; padding: 10px 18px; border-bottom: 1px solid var(--border); font-size: 14px; }
  li:last-child { border-bottom: 0; }
  .icon { display: inline-flex; padding: 8px; border-radius: 9px; background: var(--raised); color: var(--text-2); flex-shrink: 0; }
  li.warn .icon { background: var(--danger-muted); color: var(--danger); }
  .text { flex-grow: 1; min-width: 0; }
  .meta { display: flex; align-items: center; gap: 14px; flex-shrink: 0; font-size: 13px; color: var(--text-2);
    font-variant-numeric: tabular-nums; }
  .ip { font-family: var(--mono); font-size: 12.5px; color: var(--text-3); }
  .none { padding: 24px 0; }
  .more { display: flex; justify-content: center; margin: 8px 0 24px; }

  @media (max-width: 700px) {
    li { flex-wrap: wrap; align-items: flex-start; }
    .text { flex-basis: calc(100% - 60px); }
    .meta { margin-left: 50px; }
  }
</style>
