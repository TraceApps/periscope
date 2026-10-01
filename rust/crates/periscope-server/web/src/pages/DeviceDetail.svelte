<!-- A computer's page: what it is and how it's doing, from its hardware and
     disks to its addresses and agent; who can reach it and how; notes about
     it; and, for whoever manages it, what's happened with it lately. Kept
     current while it's in sight. -->
<script>
  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import { describe } from '../lib/events.js';
  import Icon from '../lib/Icon.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import ShareDialog from '../lib/ShareDialog.svelte';
  import RemoveDialog from '../lib/RemoveDialog.svelte';

  let { id, user, onBack } = $props();
  let d = $state(null);
  let error = $state('');
  let sharing = $state(false);
  let removing = $state(false);
  let updating = $state(false);
  // The history's latest, or all of it.
  let allHistory = $state(false);

  async function load() {
    try {
      const next = await api('GET', `/devices/${id}`);
      // What's being typed stays as it is.
      if (d && notesDirty) next.notes = d.notes;
      d = next;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }

  $effect(() => {
    load();
    const every = setInterval(() => {
      if (!document.hidden) load();
    }, 5000);
    return () => clearInterval(every);
  });

  $effect(() => {
    if (d) document.title = `${d.name} · Devices`;
  });

  // Editing, a field at a time: the name, the group, the notes.
  let editing = $state(null);
  let draft = $state('');
  let saving = $state(false);
  let notesDirty = $state(false);

  function edit(field) {
    editing = field;
    draft = d[field] ?? '';
  }

  async function save(field, value) {
    saving = true;
    try {
      await api('PATCH', `/devices/${id}`, { [field]: value });
      d[field] = value;
      editing = null;
      if (field === 'notes') notesDirty = false;
      load();
    } catch (e) {
      error = e.message;
    }
    saving = false;
  }

  // Detailed logging, for an hour, and the agent's log.
  let diagnosing = $state(false);
  async function setDiagnostics(on) {
    diagnosing = true;
    try {
      const r = await api('POST', `/devices/${id}/diagnostics`, { on });
      d.diagnostics_until = r.until;
      load();
    } catch (e) {
      error = e.message;
    }
    diagnosing = false;
  }
  let fetchingLogs = $state(false);
  async function getLogs() {
    fetchingLogs = true;
    error = '';
    try {
      const res = await fetch(`/api/devices/${id}/logs`, { credentials: 'same-origin' });
      if (!res.ok) throw new Error((await res.json().catch(() => null))?.error ?? `${d.name} didn't send its log.`);
      const a = Object.assign(document.createElement('a'), {
        href: URL.createObjectURL(await res.blob()),
        download: `${d.name}-periscope-agent-${new Date().toLocaleDateString('sv')}.log`,
      });
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
      load();
    } catch (e) {
      error = e.message;
    }
    fetchingLogs = false;
  }
  const until = (t) => new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

  async function update() {
    updating = true;
    try {
      await api('POST', '/deploy/update', { devices: [d.id] });
    } catch (e) {
      error = e.message;
      updating = false;
    }
  }

  const m = $derived(d?.machine ?? {});
  // Its networks, each with its addresses (IPv4 and IPv6) and MAC address.
  const networks = $derived.by(() => {
    const out = [];
    for (const a of m.addresses ?? []) {
      let n = out.find((x) => x.name === a.network);
      if (!n) out.push((n = { name: a.network, kind: a.kind, mac: a.mac, addresses: [] }));
      n.addresses.push(a.address);
    }
    return out;
  });
  const kinds = { wired: 'Wired', wifi: 'Wi-Fi', vpn: 'VPN' };
  const bytes = (n) => {
    if (n == null) return '';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    let i = 0;
    let v = n;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return `${v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)} ${units[i]}`;
  };
  const uptime = (boot) => {
    const s = Math.max(0, Math.floor(Date.now() / 1000) - boot);
    const days = Math.floor(s / 86400);
    const h = Math.floor((s % 86400) / 3600);
    const min = Math.floor((s % 3600) / 60);
    if (days) return `${days} day${days === 1 ? '' : 's'}, ${h} h`;
    if (h) return `${h} h ${min} min`;
    return `${min} min`;
  };
  const used = (total, free) => (total ? Math.round(((total - free) / total) * 100) : 0);
  const agentLabel = {
    current: 'Up to date',
    behind: 'Update available',
    unknown: 'Not known yet',
    'no-build': 'No build on this server',
  };
  const when = (t) =>
    new Date(t * 1000).toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
</script>

<a class="back" href="/devices" onclick={(e) => { e.preventDefault(); onBack(); }}><Icon name="back" size={18} />Devices</a>

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if d}
  <div class="head">
    <OsBadge id={d.about?.id} size={56} />
    <div class="title">
      {#if editing === 'name'}
        <form class="inline" onsubmit={(e) => { e.preventDefault(); save('name', draft.trim()); }}>
          <input aria-label="Name" bind:value={draft} maxlength="64" required>
          <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
          <button class="button small" type="button" onclick={() => (editing = null)}>Cancel</button>
        </form>
      {:else}
        <h1>
          {d.name}
          {#if d.manage && !d.temporary}
            <button class="icon" type="button" aria-label="Rename {d.name}" title="Rename" onclick={() => edit('name')}><Icon name="edit" size={18} /></button>
          {/if}
        </h1>
      {/if}
      <div class="status">
        {#if d.online && d.viewer}
          <span class="dot" style="background: var(--accent)"></span><span style="color: var(--accent)">In use by {d.viewer}</span>
        {:else if d.online}
          <span class="dot" style="background: var(--online)"></span><span style="color: var(--online)">Online</span>
        {:else}
          <span class="dot" style="background: var(--offline)"></span><span class="muted">Offline, last seen {ago(d.last_seen, false).toLowerCase()}</span>
        {/if}
        {#if d.temporary}<span class="help-tag">Help session</span>{/if}
      </div>
    </div>
    <div class="head-actions">
      {#if d.manage && !d.temporary}
        <button class="button" type="button" onclick={() => (sharing = true)}><Icon name="share" size={18} />Share</button>
      {/if}
      {#if d.manage}
        <button class="button" type="button" onclick={() => (removing = true)}>
          <Icon name={d.temporary ? 'close' : 'trash'} size={18} />{d.temporary ? 'End Session' : 'Remove'}
        </button>
      {/if}
      {#if d.online}
        <a class="button primary" href="/connect/{d.id}" target="_blank" rel="noopener"><Icon name="devices" size={18} />Connect</a>
      {:else}
        <button class="button primary" type="button" disabled><Icon name="devices" size={18} />Connect</button>
      {/if}
    </div>
  </div>

  <div class="cards">
    <section class="card">
      <h2>System</h2>
      <dl>
        <dt>System</dt><dd>{[d.about?.name, d.about?.version].filter(Boolean).join(' ') || 'Not known yet'}</dd>
        {#if d.about?.desktop}<dt>Desktop</dt><dd>{d.about.desktop}{d.about.session ? ` (${d.about.session})` : ''}</dd>{/if}
        {#if d.about?.kernel}<dt>Kernel</dt><dd>{d.about.kernel}</dd>{/if}
        {#if d.about?.host}<dt>Computer Name</dt><dd>{d.about.host}</dd>{/if}
        {#if m.user}<dt>Signed In</dt><dd>{m.user}</dd>{/if}
        {#if m.boot && d.online}<dt>Up For</dt><dd>{uptime(m.boot)}</dd>{/if}
        {#if m.battery}<dt>Battery</dt><dd>{m.battery.level}%{m.battery.charging ? ', charging' : ''}</dd>{/if}
      </dl>
    </section>

    <section class="card">
      <h2>Hardware</h2>
      <dl>
        {#if m.model}<dt>Model</dt><dd>{m.model}</dd>{/if}
        {#if m.cpu}<dt>Processor</dt><dd>{m.cpu}{m.cores ? `, ${m.cores} threads` : ''}</dd>{/if}
        {#if d.about?.gpu}<dt>Graphics</dt><dd>{d.about.gpu}</dd>{/if}
        {#if d.about?.arch}<dt>Architecture</dt><dd>{d.about.arch}</dd>{/if}
        {#if m.memory}
          <dt>Memory</dt>
          <dd>
            {bytes(m.memory)}{m.memory_free != null ? `, ${bytes(m.memory_free)} free` : ''}
            {#if m.memory_free != null}<span class="bar" aria-hidden="true"><span style="width: {used(m.memory, m.memory_free)}%"></span></span>{/if}
          </dd>
        {/if}
        {#each m.disks ?? [] as disk (disk.path)}
          <!-- The agent adds the home folder's disk only when it's another one. -->
          <dt title={disk.path}>{disk.path === '/' ? 'System Disk' : 'Home Disk'}</dt>
          <dd>
            {bytes(disk.free)} free of {bytes(disk.size)}
            <span class="bar" class:full={used(disk.size, disk.free) >= 90} aria-hidden="true"><span style="width: {used(disk.size, disk.free)}%"></span></span>
          </dd>
        {/each}
      </dl>
      {#if !m.cpu && !m.memory}<p class="muted small">Shown once its agent is updated and online.</p>{/if}
    </section>

    <section class="card">
      <h2>Network</h2>
      <dl>
        {#if d.address}<dt>Connects From</dt><dd class="mono">{d.address}</dd>{/if}
        {#each networks as n (n.name)}
          <dt>{n.name}<span class="kind">{kinds[n.kind] ?? ''}</span></dt>
          <dd class="net">
            {#each n.addresses as a (a)}<span class="mono">{a}</span>{/each}
            {#if n.mac}<span class="mac">MAC <span class="mono">{n.mac}</span></span>{/if}
          </dd>
        {/each}
        <dt>Last Seen</dt><dd>{d.online ? 'Now' : when(d.last_seen)}</dd>
      </dl>
    </section>

    <section class="card">
      <h2>Periscope Agent</h2>
      <dl>
        {#if d.agent_version}<dt>Version</dt><dd>{d.agent_version}</dd>{/if}
        {#if d.agent}
          <dt>Build</dt>
          <dd>
            <span class:behind={d.agent === 'behind'}>{agentLabel[d.agent] ?? d.agent}</span>
            {#if d.agent === 'behind' && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={updating} onclick={update}>
                {updating ? `Updating${d.viewer ? ' after the session' : ''}…` : 'Update Agent'}
              </button>
            {/if}
          </dd>
        {/if}
        {#if d.about?.encoder}<dt>Picture</dt><dd>{d.about.encoder}</dd>{/if}
      </dl>
      <div class="can">
        {#each [['files', 'Files'], ['gamepads', 'Game controllers'], ['virtual_display', 'Virtual display']] as [key, label] (key)}
          <span class="chip" class:on={d.about?.[key]}><Icon name={d.about?.[key] ? 'check' : 'close'} size={14} />{label}</span>
        {/each}
      </div>
    </section>

    <section class="card">
      <h2>Access</h2>
      <dl>
        <dt>Owner</dt><dd>{d.owner}</dd>
        {#if !d.temporary}
          <dt>Shared With</dt><dd>{d.shared_names?.length ? d.shared_names.join(', ') : 'Nobody'}</dd>
          <dt>Group</dt>
          <dd>
            {#if editing === 'group'}
              <form class="inline" onsubmit={(e) => { e.preventDefault(); save('group', draft.trim()); }}>
                <input aria-label="Group" bind:value={draft} maxlength="40" required>
                <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
                <button class="button small" type="button" onclick={() => (editing = null)}>Cancel</button>
              </form>
            {:else}
              {d.group}
              {#if d.manage}<button class="icon" type="button" aria-label="Change group" title="Change group" onclick={() => edit('group')}><Icon name="edit" size={16} /></button>{/if}
            {/if}
          </dd>
          <dt>Connecting</dt>
          <dd>
            {#if d.manage}
              <div class="choice" role="group" aria-label="Connecting">
                <button type="button" class:on={d.access === 'unattended'} aria-pressed={d.access === 'unattended'}
                  onclick={() => d.access !== 'unattended' && save('access', 'unattended')}>Connect Right Away</button>
                <button type="button" class:on={d.access === 'ask'} aria-pressed={d.access === 'ask'}
                  onclick={() => d.access !== 'ask' && save('access', 'ask')}>Ask Every Time</button>
              </div>
              <span class="muted small">{d.access === 'ask' ? 'Someone at the computer lets each connection in.' : 'Nobody needs to be there.'}</span>
            {:else}
              {d.access === 'ask' ? 'Ask every time' : 'Right away'}
            {/if}
          </dd>
        {/if}
      </dl>
    </section>

    {#if d.manage || d.notes}
      <section class="card">
        <h2>Notes</h2>
        {#if d.manage}
          <textarea aria-label="Notes" rows="5" maxlength="4000" placeholder="Where it is, what it's for, what to know before connecting"
            bind:value={d.notes} oninput={() => (notesDirty = true)}></textarea>
          {#if notesDirty}
            <div class="note-actions">
              <button class="button small" type="button" onclick={() => { notesDirty = false; load(); }}>Cancel</button>
              <button class="button primary small" type="button" disabled={saving} onclick={() => save('notes', d.notes)}>Save</button>
            </div>
          {/if}
        {:else}
          <p class="notes">{d.notes}</p>
        {/if}
      </section>
    {/if}

    {#if d.manage && !d.temporary}
      <section class="card">
        <h2>Diagnostics</h2>
        <dl>
          <dt>Detailed Logging</dt>
          <dd>
            <div class="choice" role="group" aria-label="Detailed logging">
              <button type="button" class:on={!d.diagnostics_until} aria-pressed={!d.diagnostics_until} disabled={diagnosing}
                onclick={() => d.diagnostics_until && setDiagnostics(false)}>Off</button>
              <button type="button" class:on={!!d.diagnostics_until} aria-pressed={!!d.diagnostics_until} disabled={diagnosing}
                onclick={() => !d.diagnostics_until && setDiagnostics(true)}>On for an Hour</button>
            </div>
            <span class="muted small">{d.diagnostics_until
              ? `On until ${until(d.diagnostics_until)}, then off by itself.`
              : "Each second's numbers (picture, input, sound, network) in its log, for working out a problem."}</span>
          </dd>
          <dt>Log</dt>
          <dd>
            <button class="button small" type="button" disabled={!d.online || fetchingLogs} onclick={getLogs}>
              <Icon name="download" size={16} />{fetchingLogs ? 'Getting…' : 'Get Log'}
            </button>
            <span class="muted small">{d.online ? 'Its log from the last day, as a file.' : 'It can be fetched when it\'s online.'}</span>
          </dd>
        </dl>
      </section>
    {/if}

    {#if d.manage}
      <section class="card wide">
        <h2>History</h2>
        {#if d.history?.length}
          <ol class="history">
            {#each allHistory ? d.history : d.history.slice(0, 8) as e, i (i)}
              {@const say = describe({ ...e, actor: e.who, device: d.name })}
              <li class:warn={say.warn}>
                <Icon name={say.icon} size={16} />
                <span class="what">{say.text}</span>
                <time>{when(e.at)}</time>
              </li>
            {/each}
          </ol>
          {#if d.history.length > 8 && !allHistory}
            <button class="button small more" type="button" onclick={() => (allHistory = true)}>Show All ({d.history.length})</button>
          {/if}
        {:else}
          <p class="muted small">Nothing yet: connections, updates and changes show here.</p>
        {/if}
      </section>
    {/if}
  </div>
{:else if !error}
  <p class="muted">Loading…</p>
{/if}

{#if sharing && d}
  <ShareDialog device={d} {user} onClose={(saved) => { sharing = false; if (saved) load(); }} />
{/if}

{#if removing && d}
  <RemoveDialog device={d} onClose={(gone) => { removing = false; if (gone) onBack(); }} />
{/if}

<style>
  .back { display: inline-flex; align-items: center; gap: 6px; color: var(--text-2); text-decoration: none; font-weight: 500;
    margin-bottom: 20px; }
  .back:hover { color: var(--accent); }
  .head { display: flex; align-items: center; gap: 18px; margin-bottom: 28px; flex-wrap: wrap; }
  .title { display: flex; flex-direction: column; gap: 6px; flex-grow: 1; min-width: 0; }
  h1 { display: flex; align-items: center; gap: 6px; margin: 0; overflow-wrap: anywhere; }
  .status { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; font-weight: 500; }
  .dot { width: 8px; height: 8px; border-radius: 50%; }
  .head-actions { display: flex; gap: 10px; flex-wrap: wrap; }
  .help-tag { font-size: 11.5px; font-weight: 600; padding: 1px 7px; border-radius: 6px; background: var(--accent-muted); color: var(--accent); }
  .cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(340px, 1fr)); gap: 16px; }
  .card { border: 1px solid var(--border); border-radius: 14px; background: var(--surface); padding: 20px 22px; min-width: 0; }
  .card.wide { grid-column: 1 / -1; }
  h2 { font-size: 13px; font-weight: 600; letter-spacing: 0.6px; text-transform: uppercase; color: var(--text-3); margin: 0 0 14px; }
  dl { display: grid; grid-template-columns: minmax(96px, max-content) minmax(0, 1fr); gap: 10px 16px; margin: 0; font-size: 14px; }
  dt { color: var(--text-2); max-width: 150px; overflow-wrap: anywhere; }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; display: flex; flex-wrap: wrap; gap: 6px 8px; align-items: center; }
  dd > .bar, dd > .choice, dd > .muted, dd > .inline { flex-basis: 100%; }
  .mono { font-family: var(--mono); font-size: 13px; }
  .kind { display: block; font-size: 12px; color: var(--text-3); }
  dd.net { flex-direction: column; align-items: flex-start; gap: 2px; }
  .mac { font-size: 12.5px; color: var(--text-3); }
  .small { font-size: 13px; }
  .bar { display: block; width: 100%; max-width: 220px; height: 6px; border-radius: 3px; background: var(--high); overflow: hidden; }
  .bar > span { display: block; height: 100%; background: var(--accent); }
  .bar.full > span { background: var(--danger); }
  .behind { color: var(--asleep); font-weight: 600; }
  .can { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 16px; }
  .chip { display: inline-flex; align-items: center; gap: 5px; font-size: 12.5px; padding: 3px 9px; border-radius: 8px;
    background: var(--raised); color: var(--text-3); }
  .chip.on { color: var(--text); }
  .chip.on :global(svg) { color: var(--online); }
  .choice { display: flex; flex-wrap: wrap; gap: 4px; padding: 3px; border-radius: 10px; background: var(--raised); border: 1px solid var(--border); }
  .choice button { border: 0; background: transparent; color: var(--text-2); font: inherit; font-size: 13px; padding: 6px 10px;
    border-radius: 7px; cursor: pointer; white-space: nowrap; }
  .choice button.on { background: var(--accent-muted); color: var(--accent); font-weight: 600; }
  .inline { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
  .inline input { height: 36px; padding: 0 10px; border-radius: 9px; border: 1px solid var(--border-strong); background: var(--canvas);
    color: var(--text); font: inherit; min-width: 0; }
  textarea { width: 100%; box-sizing: border-box; padding: 10px 12px; border-radius: 10px; border: 1px solid var(--border-strong);
    background: var(--canvas); color: var(--text); font: inherit; font-size: 14px; resize: vertical; }
  .more { margin-top: 12px; }
  .note-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 10px; }
  .notes { white-space: pre-wrap; margin: 0; font-size: 14px; }
  .history { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; }
  .history li { display: grid; grid-template-columns: 20px 1fr auto; gap: 10px; align-items: center; padding: 9px 0;
    border-top: 1px solid var(--border); font-size: 14px; color: var(--text-2); }
  .history li:first-child { border-top: 0; }
  .history li.warn { color: var(--danger); }
  .history time { font-size: 12.5px; color: var(--text-3); white-space: nowrap; }
  .what { color: var(--text); }
  .icon { display: inline-flex; padding: 6px; border: 0; border-radius: 8px; background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .button.small { height: 32px; padding: 0 12px; font-size: 13px; border-radius: 8px; }

  @media (max-width: 760px) {
    .cards { grid-template-columns: 1fr; }
    .head-actions { width: 100%; }
    .history li { grid-template-columns: 20px 1fr; }
    .history time { grid-column: 2; }
  }
</style>
