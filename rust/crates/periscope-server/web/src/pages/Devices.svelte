<!-- The computers this person can reach, live: refreshed every few seconds
     while the page is in sight. -->
<script>
  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import Icon from '../lib/Icon.svelte';
  import { updateStatus } from '../lib/updates.js';
  import OsBadge from '../lib/OsBadge.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import AddDevice from './AddDevice.svelte';
  import HelpSomeone from './HelpSomeone.svelte';
  import ShareDialog from '../lib/ShareDialog.svelte';
  import RemoveDialog from '../lib/RemoveDialog.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import BulkDialog from '../lib/BulkDialog.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { deviceUp } from '../lib/wake.js';
  import Hosts from './Hosts.svelte';
  import { has, matches, parse, tagToken, toggle } from '../lib/filter.js';
  import { notForShortcuts } from '../lib/shortcuts.js';
  import { openSession, sessionTarget } from '../lib/pwa.js';
  import { systemName } from '../lib/os.js';

  let { user, onOpen, onOpenHost, gateway = false } = $props();
  let devices = $state(null);
  let error = $state('');
  let adding = $state(false);
  let helping = $state(false);
  let query = $state('');
  let searchBox = $state();
  // The tags on your saved hosts (from Hosts below), beside the computers' own.
  let hostTags = $state([]);
  // / goes to the search, as the app's Ctrl+K.
  $effect(() => {
    const key = (e) => {
      if (e.key !== '/' || notForShortcuts(e) || !searchBox) return;
      e.preventDefault();
      searchBox.focus();
      searchBox.select();
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  });
  // The computer being shared, or removed, while that's open.
  let sharing = $state(null);
  let removing = $state(null);
  // Agents told to update, by computer: they restart once nobody's using them.
  let updating = $state({});

  // "Updating…" until the agent says something, then what it says; if it
  // never does (it restarted at once, or went back to the old build), the
  // button is there again.
  const updatingAt = {};
  $effect(() => {
    for (const d of devices ?? []) {
      if (updating[d.id] && ((!d.update && Date.now() - (updatingAt[d.id] ?? 0) > 12000) || d.agent !== 'behind')) {
        updating = { ...updating, [d.id]: false };
      }
    }
  });

  async function update(d) {
    updating = { ...updating, [d.id]: true };
    updatingAt[d.id] = Date.now();
    try {
      await api('POST', '/deploy/update', { devices: [d.id] });
    } catch (e) {
      toast(e.message, { error: true });
      updating = { ...updating, [d.id]: false };
    }
  }

  let show = $state('all');
  // Computers just sent a wake, by when: "Waking…" until they answer, or
  // a minute and a half pass.
  let woke = $state({});
  // A wake under way (see WakeFlow): the computer, while its router's
  // sign-in is asked for and the dialog waits for it.
  let flow = $state(null);
  function wake(d) {
    flow = d;
  }
  // Connect once it's up; closed while it still waits, the list watches on.
  function flowDone(result) {
    const d = flow;
    flow = null;
    if (result === 'waiting') watch(d);
    else if (result === 'awake' || result === 'connect') {
      load();
      if (result === 'connect') openSession(`/connect/${d.id}`);
    }
  }
  // After a wake whose dialog was closed early, checks on the computer every couple of seconds until its
  // agent is back (then says so, with Connect) or a minute and a half goes by
  // (then says it hasn't, with Wake Again), as the saved hosts do.
  async function watch(d) {
    const since = Date.now();
    woke = { ...woke, [d.id]: since };
    let up = false;
    while (Date.now() - since < 90_000 && woke[d.id] === since) {
      await new Promise((ok) => setTimeout(ok, 2000));
      up = await deviceUp(d.id);
      if (up) break;
    }
    if (woke[d.id] !== since) return;
    woke = { ...woke, [d.id]: 0 };
    load();
    if (up) toast(`${d.name} is awake`, { action: { label: 'Connect', run: () => openSession(`/connect/${d.id}`) } });
    else toast(`${d.name} hasn't answered yet. It may still be starting, or the wake didn't reach it.`, { ms: 10000, action: { label: 'Wake Again', run: () => wake(d) } });
  }
  const waking = (d) => !d.online && woke[d.id] && Date.now() - woke[d.id] < 90_000;
  // Reachability as the app's StatusDot shows it: in use counts as online;
  // asleep is its own state wherever the server says so.
  const reach = (d) => (d.online ? 'online' : d.asleep || d.status === 'asleep' ? 'asleep' : 'offline');
  // Computers selected, for doing one thing to all of them (the bar below).
  let picked = $state({});
  let bulk = $state(null);

  async function load() {
    try {
      devices = (await api('GET', '/devices')).devices;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }

  // Quicker while an update is under way, so each step shows.
  const updateRunning = $derived((devices ?? []).some((d) => d.update && d.update.state !== 'failed'));
  $effect(() => {
    load();
    const every = setInterval(() => {
      if (!document.hidden) load();
    }, updateRunning ? 1000 : 5000);
    return () => clearInterval(every);
  });

  const system = (d) => systemName(d.about) || 'Unknown system';
  const detail = (d) => [d.about?.desktop, d.about?.gpu].filter(Boolean).join(' · ');
  const parsed = $derived(parse(query));
  const shown = $derived(
    (devices ?? []).filter((d) => {
      if (!matches(d, parsed, system(d))) return false;
      if (show === 'online') return d.online;
      if (show === 'in-use') return d.online && d.viewer;
      if (show === 'offline') return !d.online;
      return true;
    }),
  );
  // Every tag in use, for the chips above the list, and every group, for Move.
  const allTags = $derived([...new Set((devices ?? []).flatMap((d) => d.tags ?? []))].sort());
  // The chips: every tag on a computer or a saved host, one chip each.
  const chipTags = $derived([...new Set([...allTags, ...(gateway ? hostTags : [])])].sort((a, b) => a.localeCompare(b)));
  const allGroups = $derived([...new Set((devices ?? []).map((d) => d.group))].sort((a, b) => a.localeCompare(b)));
  // What can be ticked: the ones this person manages.
  const tickable = $derived(shown.filter((d) => d.manage));
  const chosen = $derived((devices ?? []).filter((d) => picked[d.id] && d.manage));
  const allChosen = $derived(tickable.length > 0 && tickable.every((d) => picked[d.id]));
  function pickAll(on) {
    const next = { ...picked };
    for (const d of tickable) next[d.id] = on;
    picked = next;
  }
  const summary = $derived.by(() => {
    if (!devices) return '';
    if (!devices.length) return 'No computers yet.';
    const online = devices.filter((d) => d.online).length;
    const inUse = devices.filter((d) => d.online && d.viewer).length;
    const n = devices.length;
    return [`${n} computer${n === 1 ? '' : 's'}`, `${online} online`, inUse ? `${inUse} in use` : null]
      .filter(Boolean)
      .join(' · ');
  });
</script>

<div class="head">
  <div class="title">
    <h1>Computers</h1>
    <p class="muted">{summary}</p>
  </div>
  <div class="head-actions">
    <button class="button" type="button" onclick={() => (helping = true)}><Icon name="people" size={18} />Help Someone</button>
    <button class="button primary" type="button" onclick={() => (adding = true)}><Icon name="plus" size={18} />Add Computer</button>
  </div>
</div>

{#if error && devices}<LoadError {error} onRetry={load} />{/if}

{#if !devices}
  {#if error}<LoadError {error} onRetry={load} />{:else}<Spinner />{/if}
{:else}
  {#if devices.length || gateway}
    <div class="tools">
      <label class="search">
        <span class="visually-hidden">Search computers{gateway ? ' and hosts' : ''}</span>
        <Icon name="search" size={18} />
        <input type="search" placeholder={gateway ? 'Search computers and hosts' : 'Search computers'} bind:this={searchBox} aria-keyshortcuts="/"
          title="Words match name, system, person, group and tags. Narrow with tag:, group:, os:, owner:, status: (online, offline, in-use, shared, mine) or agent: (old, current). Put - before one to turn it around. Press / to search."
          bind:value={query}>
      </label>
      {#if devices.length}
        <Segmented label="Show" value={show} onchange={(v) => (show = v)}
          options={[{ value: 'all', label: 'All' }, { value: 'online', label: 'Online' }, { value: 'in-use', label: 'In Use' }, { value: 'offline', label: 'Offline' }]} />
      {/if}
    </div>

    {#if chipTags.length}
      <div class="chips" role="group" aria-label="Tags">
        {#each chipTags as t (t)}
          <button type="button" class="chip" class:on={has(query, tagToken(t))} aria-pressed={has(query, tagToken(t))}
            onclick={() => (query = toggle(query, tagToken(t)))}>{t}</button>
        {/each}
      </div>
    {/if}
  {/if}

  {#if devices.length === 0}
  <Empty title="No Computers Yet">
    Add a computer and it shows up here: its system, whether it's on, who's using it, and a Connect button that
    works from anywhere.
    {#snippet action()}
      <button class="button primary" type="button" onclick={() => (adding = true)}><Icon name="plus" size={18} />Add Your First Computer</button>
    {/snippet}
  </Empty>
  {:else}
  <div class="table" role="table" aria-label="Computers">
    <div class="row header" role="row">
      <span role="columnheader" class="pick">
        {#if tickable.length}
          <input type="checkbox" aria-label="Select every computer shown" checked={allChosen} onchange={(e) => pickAll(e.currentTarget.checked)}>
        {/if}
      </span>
      <span role="columnheader">Computer</span><span role="columnheader">System</span><span role="columnheader">Group</span>
      <span role="columnheader">Status</span><span role="columnheader">Last Seen</span><span role="columnheader"><span class="visually-hidden">Actions</span></span>
    </div>
    {#each shown as d (d.id)}
      <div class="row" class:picked={picked[d.id] && d.manage} role="row" data-device={d.id}>
        <span class="pick" role="cell">
          {#if d.manage}
            <input type="checkbox" aria-label="Select {d.name}" checked={!!picked[d.id]}
              onchange={(e) => (picked = { ...picked, [d.id]: e.currentTarget.checked })}>
          {/if}
        </span>
        <div class="device" role="cell">
          {#if d.picture}
            <a class="thumb" href="/devices/{d.id}" tabindex="-1" aria-hidden="true" onclick={(e) => { e.preventDefault(); onOpen(d.id); }}>
              <img src="/api/devices/{d.id}/picture?t={d.picture}" alt="" width="96" height="54" loading="lazy" decoding="async">
              <span class="os"><OsBadge id={d.about?.id} kernel={d.about?.kernel} size={22} /></span>
            </a>
          {:else}
            <OsBadge id={d.about?.id} kernel={d.about?.kernel} name={system(d)} />
          {/if}
          <div class="stack">
            <a class="name" href="/devices/{d.id}" onclick={(e) => { e.preventDefault(); onOpen(d.id); }}>{d.name}</a>
            <span class="sub">
              {#if d.temporary}<span class="tag-pill accent">Help Session</span> for {d.owner}{:else if !d.mine}Shared with you by {d.owner}{:else if d.shared_with}{d.owner} · shared with {d.shared_with}{:else}{d.owner}{/if}
            </span>
            {#if d.tags?.length}
              <span class="row-tags">{#each d.tags as t (t)}<button type="button" class="tag-pill" class:accent={has(query, tagToken(t))}
                aria-pressed={has(query, tagToken(t))} title="Show Only {t}" onclick={() => (query = toggle(query, tagToken(t)))}>{t}</button>{/each}</span>
            {/if}
            {#if d.agent === 'behind'}
              <!-- Its agent is older than the server's: an admin updates it here
                   (it restarts once nobody's using it); anyone sees it. -->
              {#if updateStatus(d.update)?.failed}
                <button class="agent-tag" type="button" title="{updateStatus(d.update).detail} Click to try again."
                  onclick={() => update(d)}><Icon name="deploy" size={14} />Update failed: try again</button>
              {:else if updateStatus(d.update)}
                <span class="agent-tag">{updateStatus(d.update).text}</span>
              {:else if updating[d.id]}
                <span class="agent-tag">Updating{d.viewer ? ' after the session' : ''}…</span>
              {:else if user.role === 'admin' && d.online}
                <button class="agent-tag" type="button" title="Update Periscope Agent{d.agent_version ? ` (now ${d.agent_version})` : ''}"
                  onclick={() => update(d)}><Icon name="deploy" size={14} />Update Agent</button>
              {:else}
                <span class="agent-tag" title={d.online ? 'An admin can update it' : 'It can be updated when it\'s online'}>Update available</span>
              {/if}
            {/if}
          </div>
        </div>
        <div class="stack" role="cell">
          <span>{system(d)}</span>
          <span class="sub">{detail(d)}</span>
        </div>
        <span class="sub" role="cell">{d.group}</span>
        <div class="status" role="cell">
          {#if d.online && d.viewer}
            <StatusDot status="online" announce={false} /><span class="online">In Use</span>
            <span class="sub">by {d.viewer}</span>
          {:else if d.online}
            <StatusDot status="online" announce={false} /><span class="online">Online</span>
          {:else if waking(d)}
            <StatusDot status="asleep" pulse announce={false} /><span class="asleep">Waking…</span>
          {:else if reach(d) === 'asleep'}
            <StatusDot status="asleep" announce={false} /><span class="asleep">Asleep</span>
            {#if d.can_wake}<span class="sub can">Can Wake</span>{/if}
          {:else}
            <StatusDot status="offline" announce={false} /><span class="sub">Offline</span>
            {#if d.can_wake}<span class="sub can">Can Wake</span>{/if}
          {/if}
        </div>
        <span class="sub" role="cell">{ago(d.last_seen, d.online)}</span>
        <div class="actions" role="cell">
          {#if d.online}
            <!-- In a tab of its own, so the devices stay here (in place in the installed app on a phone). -->
            <a class="button small" class:primary={!d.viewer} href="/connect/{d.id}" target={sessionTarget()} rel="noopener">Connect</a>
          {:else if d.can_wake && d.manage && !waking(d)}
            <button class="button small" type="button" title="Wake It Over Its Network" disabled={flow?.id === d.id} onclick={() => wake(d)}><Icon name="bolt" size={16} />Wake</button>
          {:else}
            <button class="button small" type="button" disabled>{waking(d) ? 'Waking…' : 'Connect'}</button>
          {/if}
          {#if d.manage && d.temporary}
            <button class="icon danger" type="button" aria-label="End help session with {d.name}" title="End Help Session"
              onclick={() => (removing = d)}><Icon name="close" size={18} /></button>
          {:else if d.manage}
            <button class="icon" type="button" aria-label="Share {d.name}" title="Share"
              onclick={() => (sharing = d)}><Icon name="share" size={18} /></button>
            <button class="icon danger" type="button" aria-label="Remove {d.name}" title="Remove"
              onclick={() => (removing = d)}><Icon name="trash" size={18} /></button>
          {/if}
        </div>
      </div>
    {:else}
      <div class="none"><Empty compact icon="search" title="No Computers Match">Try other words, or show them all.</Empty></div>
    {/each}
  </div>
  {/if}
{/if}

{#if chosen.length}
  <div class="bar" role="toolbar" aria-label="Actions for the {chosen.length} selected">
    <span class="count"><b>{chosen.length}</b> selected</span>
    <button class="button small" type="button" onclick={() => (bulk = 'wake')}><Icon name="bolt" size={16} />Wake</button>
    <button class="button small" type="button" onclick={() => (bulk = 'move')}><Icon name="folder" size={16} />Move</button>
    <button class="button small" type="button" onclick={() => (bulk = 'tag_add')}><Icon name="tag" size={16} />Add Tag</button>
    <button class="button small" type="button" onclick={() => (bulk = 'tag_remove')}>Remove Tag</button>
    {#if user.role === 'admin'}
      <button class="button small" type="button" onclick={() => (bulk = 'update')}><Icon name="deploy" size={16} />Update Agent</button>
    {/if}
    <button class="button small danger-text" type="button" onclick={() => (bulk = 'remove')}><Icon name="trash" size={16} />Remove</button>
    <button class="icon clear" type="button" aria-label="Clear the selection" title="Clear" onclick={() => (picked = {})}><Icon name="close" size={18} /></button>
  </div>
{/if}

{#if gateway}
  <!-- In Use is only ever a computer with the agent: no saved hosts then. -->
  {#if show !== 'in-use'}<Hosts {user} onOpen={onOpenHost} bind:query {show} onTags={(t) => (hostTags = t)} />{/if}
{/if}

{#if bulk}
  <BulkDialog action={bulk} devices={chosen} groups={allGroups} tags={bulk === 'tag_remove' ? [...new Set(chosen.flatMap((d) => d.tags ?? []))].sort() : allTags}
    onClose={(done) => { bulk = null; if (done) { picked = {}; load(); } }} />
{/if}

{#if flow}
  <WakeFlow host={{ id: flow.id, label: flow.name }} path={`/devices/${flow.id}/wake`} onDone={flowDone} />
{/if}

{#if sharing}
  <ShareDialog device={sharing} {user} onClose={(saved) => { sharing = null; if (saved) load(); }} />
{/if}

{#if removing}
  <RemoveDialog device={removing} onClose={(gone) => { if (gone) devices = devices.filter((x) => x.id !== removing.id); removing = null; }} />
{/if}

{#if helping}
  <HelpSomeone onClose={() => { helping = false; load(); }} />
{/if}

{#if adding}
  <AddDevice {user} onClose={() => { adding = false; load(); }} />
{/if}

<style>
  .head { display: flex; align-items: flex-end; justify-content: space-between; gap: 24px; margin-bottom: 24px; flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; }
  .head-actions { display: flex; gap: 10px; flex-wrap: wrap; }
  .agent-tag { align-self: flex-start; display: inline-flex; align-items: center; gap: 4px; margin-top: 2px; font: inherit;
    font-size: 11.5px; font-weight: 600; padding: 1px 7px; border-radius: 6px; border: 0; background: color-mix(in srgb, var(--asleep) 14%, transparent);
    color: var(--asleep); }
  button.agent-tag { cursor: pointer; }
  button.agent-tag:hover { filter: brightness(1.15); }
  .tools { display: flex; align-items: center; gap: 12px; margin-bottom: 20px; flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; width: 340px; max-width: 100%; height: 44px; padding: 0 14px;
    border-radius: var(--radius); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: 14px; }
  .table { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 28px minmax(210px, 2.6fr) minmax(0, 1.8fr) minmax(0, 0.8fr) minmax(0, 1.5fr) minmax(84px, 0.9fr) 190px; align-items: center; gap: 16px;
    min-height: 76px; padding: 0 20px; border-bottom: 1px solid var(--border); font-size: 14px; }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; font-size: 12px; font-weight: 600; letter-spacing: 0.4px; text-transform: uppercase; color: var(--text-3); }
  .device { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .thumb { position: relative; flex: none; display: block; width: 96px; height: 54px; border-radius: 6px; overflow: hidden; background: var(--high); border: 1px solid var(--border); }
  .thumb img { display: block; width: 100%; height: 100%; object-fit: cover; }
  /* The system's logo over the corner, as the app's host cards have it. */
  .thumb .os { position: absolute; right: 3px; bottom: 3px; display: inline-flex; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-size: 15px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: inherit; text-decoration: none; }
  .name:hover { color: var(--accent); }
  .sub { font-size: 13px; color: var(--text-2); }
  .status { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; font-weight: 500; }
  .online { color: var(--online); }
  .asleep { color: var(--asleep); }
  .can { font-size: 11.5px; padding: 1px 7px; border-radius: 6px; background: var(--high); color: var(--text-2); }
  .actions { display: flex; justify-content: flex-end; align-items: center; gap: 4px; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 8px; border: 0; border-radius: var(--radius-sm); background: transparent;
    color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .icon.danger:hover { color: var(--danger); }
  .icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .button.small { height: 36px; padding: 0 16px; font-size: 14px; border-radius: 9px; }
  .none { padding: 12px; }
  .none :global(.empty) { margin: 0; border: 0; }
  .pick { display: flex; align-items: center; }
  .pick input { width: 17px; height: 17px; margin: 0; accent-color: var(--accent); cursor: pointer; }
  .row.picked { background: var(--accent-muted); }
  .chips { display: flex; flex-wrap: wrap; gap: 6px; margin: -6px 0 16px; }
  /* Filter chips, as the app's: radius 8, raised, accent when on. */
  .chip { display: inline-flex; align-items: center; gap: 4px; min-height: 32px; padding: 0 10px; border-radius: var(--radius-sm);
    border: 1px solid var(--border); background: var(--raised); color: var(--text); font: inherit; font-size: 12.5px; font-weight: 500; cursor: pointer; }
  .chip:hover { border-color: var(--border-strong); }
  .chip.on { background: var(--accent-muted); border-color: color-mix(in srgb, var(--accent) 40%, transparent); color: var(--accent); font-weight: 600; }
  .row-tags { display: flex; flex-wrap: wrap; gap: 4px; margin-top: 2px; }
  .row-tags .tag-pill { border: 0; font-family: inherit; cursor: pointer; }
  .row-tags .tag-pill:hover { color: var(--text); }
  /* Over the list's end, so it's in reach however far down you are. */
  .bar { position: sticky; bottom: 16px; z-index: 5; display: flex; align-items: center; gap: 8px; flex-wrap: wrap;
    width: fit-content; max-width: 100%; margin: 18px auto 0; padding: 8px 10px 8px 16px; border-radius: var(--radius-lg);
    background: var(--raised); border: 1px solid var(--border-strong); box-shadow: 0 8px 30px rgb(0 0 0 / 0.35); }
  /* On a phone, above the tab bar rather than over it. */
  @media (max-width: 760px) {
    .bar { bottom: calc(84px + env(safe-area-inset-bottom)); }
  }
  .count { margin-right: 6px; font-size: 14px; color: var(--text-2); }
  .count b { color: var(--text); }
  .clear { margin-left: 2px; }

  @media (max-width: 900px) {
    .row.header { display: none; }
    /* A card: the pick box beside the name, then the status and the
       buttons each on a line of their own, so a name has the room it needs. */
    .row { grid-template-columns: 24px minmax(0, 1fr); grid-template-areas: 'pick device' 'pick status' 'pick actions';
      align-items: start; padding: 14px 16px; gap: 8px 12px; }
    .row > :nth-child(3), .row > :nth-child(4), .row > :nth-child(6) { display: none; }
    .pick { grid-area: pick; padding-top: 4px; }
    .device { grid-area: device; }
    .status { grid-area: status; }
    .actions { grid-area: actions; justify-content: flex-start; flex-wrap: wrap; }
  }
</style>
