<!-- A computer's page: what it is and how it's doing, from its hardware and
     disks to its addresses and agent; who can reach it and how; notes about
     it; and, for whoever manages it, what's happened with it lately. Kept
     current while it's in sight. -->
<script>
  // A disk's name, as the app's computer page has it (diskName in
  // computer_screen.dart): Windows by letter and volume name, the one Windows
  // is on marked; Linux the system's disk, and the home folder's when it's
  // another one.
  function diskName(disk) {
    const letter = /^([A-Za-z]:)[\\/]?$/.exec(disk.path ?? '');
    if (letter) return `${letter[1].toUpperCase()}${disk.label ? ` ${disk.label}` : ''}${disk.system ? ' (System)' : ''}`;
    return disk.path === '/' ? 'System Disk' : 'Home Disk';
  }

  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import { describe } from '../lib/events.js';
  import Icon from '../lib/Icon.svelte';
  import { updateStatus, controllerSupportStatus, displaySupportStatus } from '../lib/updates.js';
  import ShareLinks from '../lib/ShareLinks.svelte';
  import FileBrowser from '../lib/FileBrowser.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import ShareDialog from '../lib/ShareDialog.svelte';
  import RemoveDialog from '../lib/RemoveDialog.svelte';
  import AgentLogDialog from '../lib/AgentLogDialog.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { deviceUp } from '../lib/wake.js';
  import { openSession, sessionTarget } from '../lib/pwa.js';

  let { id, user, onBack } = $props();
  let d = $state(null);
  let error = $state('');
  let loadError = $state('');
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
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }

  // Quicker while an update is under way, so each step shows.
  const updateRunning = $derived(
    (!!d?.update && d.update.state !== 'failed') ||
      !!controllerSupportStatus(d?.controller_support, d?.name)?.running ||
      !!displaySupportStatus(d?.display_support)?.running,
  );
  $effect(() => {
    load();
    const every = setInterval(() => {
      if (!document.hidden) load();
    }, updateRunning ? 1000 : 5000);
    return () => clearInterval(every);
  });

  $effect(() => {
    if (d) document.title = `${d.name} · Computers`;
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
      error = '';
      if (field === 'notes') {
        notesDirty = false;
        toast('Notes saved.');
      }
      load();
    } catch (e) {
      error = e.message;
    }
    saving = false;
  }

  // Tags: chips to take off, and a box to put one on.
  let tagDraft = $state('');
  async function addTag(e) {
    e.preventDefault();
    const t = tagDraft.trim();
    if (!t) return;
    tagDraft = '';
    await save('tags', [...(d.tags ?? []), t]);
  }
  const dropTag = (t) => save('tags', (d.tags ?? []).filter((x) => x !== t));

  // Detailed logging, for an hour or kept on, and the agent's log.
  let diagnosing = $state(false);
  const diagnostics = $derived(d?.diagnostics_keep ? 'keep' : d?.diagnostics_until ? 'hour' : 'off');
  // A wake: in WakeFlow's dialog (which signs in to its router if that's
  // needed) until its agent is back; closed early, watched, as on the list.
  let wakeFlow = $state(false);
  let waking = $state(false);
  const canWake = $derived(!d?.online && d?.manage && (m.addresses ?? []).some((a) => a.mac && (a.kind === 'wired' || a.kind === 'wifi')));

  function wake() {
    wakeFlow = true;
  }

  // Wake Through: the SSH host of this person's that sends its wake-up (a
  // router, say), theirs alone, as on a saved host. Offered once it has
  // reported a MAC to wake it by, whether it's on or not.
  const canPickVia = $derived(d?.manage && (m.addresses ?? []).some((a) => a.mac && (a.kind === 'wired' || a.kind === 'wifi')));
  let viaHosts = $state(null);
  let viaAsked = false;
  let savingVia = $state(false);
  $effect(() => {
    if (canPickVia && !viaAsked) {
      viaAsked = true;
      api('GET', '/hosts')
        .then((r) => (viaHosts = (r.hosts ?? []).filter((x) => x.mine && x.protocol === 'ssh' && x.client)))
        .catch(() => (viaHosts = []));
    }
  });

  async function setWakeVia(value) {
    savingVia = true;
    try {
      const r = await api('PUT', `/devices/${id}/wake-via`, { via: value || null });
      d.wake_via = r.wake_via ?? null;
      toast('Saved.');
    } catch (e) {
      toast(e.message, { error: true });
    }
    savingVia = false;
    load();
  }

  async function wakeDone(result) {
    wakeFlow = false;
    if (result === 'awake' || result === 'connect') {
      load();
      if (result === 'connect') openSession(`/connect/${id}`);
    }
    if (result !== 'waiting') return;
    waking = true;
    const name = d.name;
    const since = Date.now();
    let up = false;
    while (Date.now() - since < 90_000) {
      await new Promise((ok) => setTimeout(ok, 2000));
      up = await deviceUp(id);
      if (up) break;
    }
    waking = false;
    load();
    if (up) toast(`${name} is awake`, { action: { label: 'Connect', run: () => openSession(`/connect/${id}`) } });
    else toast(`${name} hasn't answered yet. It may still be starting, or the wake didn't reach it.`, { ms: 10000, action: { label: 'Wake Again', run: wake } });
  }

  // Whether whoever's at the computer is told who connects and leaves: its
  // agent keeps it (the app's computer page has the same).
  let noticing = $state(false);
  async function setConnectionNotices(on) {
    noticing = true;
    try {
      await api('POST', `/devices/${id}/connection-notices`, { on });
      d.about.connection_notices = on;
      setTimeout(load, 1500);
    } catch (e) {
      toast(e.message, { error: true });
    }
    noticing = false;
  }

  async function setDiagnostics(choice) {
    diagnosing = true;
    try {
      const r = await api('POST', `/devices/${id}/diagnostics`, { on: choice !== 'off', keep: choice === 'keep' });
      d.diagnostics_until = r.until;
      d.diagnostics_keep = !!r.keep;
      load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    diagnosing = false;
  }
  // The agent's log, in a viewer (fetched once there, to copy or download).
  let readingLog = $state(false);
  const until = (t) => new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

  // "Updating…" until the agent says something, then what it says; if it
  // never does (it restarted at once, or went back to the old build), the
  // button is there again.
  let updatingAt = 0;
  $effect(() => {
    if (updating && d && !d.update && Date.now() - updatingAt > 12000) updating = false;
    if (updating && d && d.agent !== 'behind') updating = false;
  });

  // Controller support (the driver game controllers need on Windows),
  // installed or updated only when asked here.
  let askingControllers = $state(false);
  let askingDisplays = $state(false);
  let askingUpgrade = $state(false);

  // Upgrade to Full Access: this person's agent becomes the service, once
  // someone at the computer approves Windows' prompt (the app's computer
  // page has the same).
  async function upgradeAgent() {
    askingUpgrade = true;
    try {
      await api('POST', `/devices/${d.id}/upgrade`);
      toast('Asked it to upgrade to full access.');
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    askingUpgrade = false;
  }
  const upgradeUnderWay = $derived(['sent', 'asking'].includes(d?.upgrade?.state));
  async function installControllers() {
    askingControllers = true;
    try {
      await api('POST', `/devices/${d.id}/controller-support`);
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    askingControllers = false;
  }

  // The virtual display driver (Windows), the same way.
  async function installDisplays() {
    askingDisplays = true;
    try {
      await api('POST', `/devices/${d.id}/display-support`);
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    askingDisplays = false;
  }

  async function update() {
    updating = true;
    updatingAt = Date.now();
    try {
      await api('POST', '/deploy/update', { devices: [d.id] });
    } catch (e) {
      toast(e.message, { error: true });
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
  const kinds = { wired: 'Wired', wifi: 'Wi-Fi', vpn: 'VPN', virtual: 'Virtual' };
  const bytes = (n) => {
    if (n == null) return '';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    let i = 0;
    let v = n;
    while (v >= 1000 && i < units.length - 1) {
      v /= 1000;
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

<a class="back" href="/devices" onclick={(e) => { e.preventDefault(); onBack(); }}><Icon name="back" size={18} />Computers</a>

{#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if d}
  <div class="head">
    <OsBadge id={d.about?.id} kernel={d.about?.kernel} name={[d.about?.name, d.about?.version].filter(Boolean).join(' ')} size={56} />
    <div class="title">
      {#if editing === 'name'}
        <form class="inline" onsubmit={(e) => { e.preventDefault(); save('name', draft.trim()); }}>
          <input aria-label="Name" bind:value={draft} maxlength="64" required>
          <button class="button small text" type="button" onclick={() => (editing = null)}>Cancel</button>
          <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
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
          <StatusDot status="online" announce={false} /><span class="online">In use by {d.viewer}</span>
        {:else if d.online}
          <StatusDot status="online" announce={false} /><span class="online">Online</span>
        {:else if d.asleep || d.status === 'asleep'}
          <StatusDot status="asleep" announce={false} /><span class="asleep">Asleep, <span class="muted">last seen {ago(d.last_seen, false).toLowerCase()}</span></span>
        {:else}
          <StatusDot status="offline" announce={false} /><span class="muted">Offline, last seen {ago(d.last_seen, false).toLowerCase()}</span>
        {/if}
        {#if d.temporary}<span class="tag-pill accent">Help Session</span>{/if}
      </div>
    </div>
    <div class="head-actions">
      {#if d.manage && !d.temporary}
        <button class="button" type="button" onclick={() => (sharing = true)}><Icon name="share" size={18} />Share</button>
      {/if}
      {#if d.manage}
        <button class="button danger-text" type="button" onclick={() => (removing = true)}>
          <Icon name={d.temporary ? 'close' : 'trash'} size={18} />{d.temporary ? 'End Session' : 'Remove'}
        </button>
      {/if}
      {#if d.online}
        <a class="button primary" href="/connect/{d.id}" target={sessionTarget()} rel="noopener"><Icon name="devices" size={18} />Connect</a>
      {:else}
        {#if canWake}
          <button class="button" type="button" disabled={waking || wakeFlow} onclick={wake}><Icon name="bolt" size={18} />{waking ? 'Waking…' : 'Wake'}</button>
        {/if}
        <button class="button primary" type="button" disabled><Icon name="devices" size={18} />Connect</button>
      {/if}
    </div>
  </div>

  <div class="cards">
    {#if d.online && d.access === 'unattended' && !d.temporary}<FileBrowser id={d.id} name={d.name} />{/if}
    {#if d.picture}
      <section class="card picture">
        <h2>Latest Picture</h2>
        <span class="shot"><img src="/api/devices/{d.id}/picture?t={d.picture}" alt="The last picture of {d.name}'s screen" width="320" loading="lazy"><span class="os"><OsBadge id={d.about?.id} kernel={d.about?.kernel} size={32} /></span></span>
        <span class="muted small">{ago(d.picture, false)}</span>
      </section>
    {/if}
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
        {#if m.cpu}<dt>Processor</dt><dd>{m.cpu}{m.cores ? `, ${m.cores} cores` : ''}</dd>{/if}
        {#if d.about?.gpu}<dt>Graphics</dt><dd>{d.about.gpu}</dd>{/if}
        {#if d.about?.arch}<dt>Architecture</dt><dd>{d.about.arch}</dd>{/if}
        {#if m.memory}
          <dt>Memory</dt>
          <dd>
            {m.memory_free != null ? `${bytes(m.memory_free)} free of ${bytes(m.memory)}` : bytes(m.memory)}
            {#if m.memory_free != null}<span class="bar" aria-hidden="true"><span style="width: {used(m.memory, m.memory_free)}%"></span></span>{/if}
          </dd>
        {/if}
        {#each m.disks ?? [] as disk (disk.path)}
          <dt title={disk.path}>{diskName(disk)}</dt>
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
      {#if canPickVia}
        <div class="field wake-via"><label for="d-wake-via">Wake Through</label>
          {#key `${d.wake_via}|${viaHosts?.length}`}
            <select id="d-wake-via" value={d.wake_via ?? ''} disabled={savingVia} onchange={(e) => setWakeVia(e.currentTarget.value)}>
              <option value="">Automatic (a Periscope agent computer on its network, this server, or your Wake Routers)</option>
              {#each viaHosts ?? [] as x (x.id)}<option value={x.client}>{x.label}</option>{/each}
              {#if d.wake_via && viaHosts && !viaHosts.some((x) => x.client === d.wake_via)}<option value={d.wake_via}>A host that is no longer here</option>{/if}
            </select>
          {/key}
          <span class="field-hint">A router or another SSH host on its network wakes it (the same setting as in the app). You type that host's sign-in when you press Wake; it isn't saved.</span></div>
      {/if}
    </section>

    <section class="card">
      <h2>Periscope Agent</h2>
      <dl>
        {#if d.agent_version}<dt>Version</dt><dd>{d.agent_version}</dd>{/if}
        {#if d.runs_as === 'service' || d.runs_as === 'person'}
          <!-- The app's computer page says the same (deviceRunsAs). -->
          <dt>Runs As</dt>
          <dd class="upd">
            <span class:behind={d.runs_as === 'person'}>{d.runs_as === 'service' ? 'Service: from startup, including the sign-in and lock screens and admin prompts.' : 'This Person: limited, only while someone is signed in, with no sign-in screen, lock screen or admin prompts.'}</span>
            {#if d.runs_as === 'person'}
              {#if d.about?.id === 'windows' && user.role === 'admin' && d.online}
                <button class="button small" type="button" disabled={askingUpgrade || upgradeUnderWay} onclick={upgradeAgent}>
                  {upgradeUnderWay ? 'Waiting for Approval…' : d.upgrade?.state === 'failed' ? 'Try Again' : 'Upgrade to Full Access'}
                </button>
              {:else if d.about?.id && d.about.id !== 'windows'}
                <span class="muted small">To upgrade, run <code>periscope-agent install-service</code> in a terminal at the computer.</span>
              {/if}
              {#if upgradeUnderWay}
                <span class="muted small">Someone at {d.name} approves it in Windows' prompt. The computer then reconnects as the service.</span>
              {:else if d.upgrade?.state === 'failed'}
                <span class="muted small">Couldn't upgrade{d.upgrade.detail ? `: ${d.upgrade.detail}` : ''}.</span>
              {/if}
            {/if}
          </dd>
        {/if}
        {#if d.agent}
          <dt>Build</dt>
          <dd>
            <span class:behind={d.agent === 'behind'}>{agentLabel[d.agent] ?? d.agent}</span>
            {#if d.agent === 'behind' && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={updating && !updateStatus(d.update)?.failed} onclick={update}>
                {updateStatus(d.update)?.failed ? 'Try Again' : updating ? `Updating${d.viewer ? ' after the session' : ''}…` : 'Update Agent'}
              </button>
            {/if}
          </dd>
          {#if updateStatus(d.update) && d.agent === 'behind'}
            {@const u = updateStatus(d.update)}
            <dt>Update</dt>
            <dd class="upd" class:failed={u.failed}>
              <span>{u.text}</span>
              {#if u.percent != null}<span class="bar" aria-hidden="true"><span style="width: {u.percent}%"></span></span>{/if}
              {#if u.failed && u.detail}<span class="muted small">{u.detail}</span>{/if}
            </dd>
          {/if}
        {/if}
        {#if d.about?.id === 'windows'}
          {@const cs = controllerSupportStatus(d.controller_support, d.name)}
          <dt>Controller Support</dt>
          <dd>
            <span>{d.about.gamepad_driver ? `ViGEmBus ${d.about.gamepad_driver}` : d.about.gamepads ? 'Installed' : 'Not installed'}</span>
            {#if d.about.gamepad_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingControllers || cs?.running} onclick={installControllers}>
                {cs?.failed ? 'Try Again' : d.about.gamepad_driver_action === 'update' ? 'Update Controller Support' : 'Install Controller Support'}
              </button>
            {/if}
          </dd>
          {#if cs}
            <dt></dt>
            <dd class="upd" class:failed={cs.failed}>
              <span>{cs.text}</span>
              {#if cs.detail}<span class="muted small">{cs.detail}</span>{/if}
            </dd>
          {/if}
          {@const ds = displaySupportStatus(d.display_support)}
          <dt>Virtual Display</dt>
          <dd>
            <span class:behind={!d.about.display_driver && d.runs_as === 'person'}>{d.about.display_driver ? `Virtual Display Driver ${d.about.display_driver}` : d.runs_as === 'person' ? 'Needs Full Access' : 'Not installed'}</span>
            {#if d.about.display_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingDisplays || ds?.running} onclick={installDisplays}>
                {ds?.failed ? 'Try Again' : d.about.display_driver_action === 'update' ? 'Update Virtual Display' : 'Install Virtual Display'}
              </button>
            {/if}
          </dd>
          {#if ds}
            <dt></dt>
            <dd class="upd" class:failed={ds.failed}>
              <span>{ds.text}</span>
              {#if ds.detail}<span class="muted small">{ds.detail}</span>{/if}
            </dd>
          {/if}
        {/if}
        {#if d.about?.encoder}<dt>Picture</dt><dd>{d.about.encoder}</dd>{/if}
      </dl>
      <div class="can">
        {#each [['files', 'Files'], ['gamepads', 'Game Controllers'], ['virtual_display', 'Virtual Display']] as [key, label] (key)}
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
                <button class="button small text" type="button" onclick={() => (editing = null)}>Cancel</button>
                <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
              </form>
            {:else}
              {d.group}
              {#if d.manage}<button class="icon" type="button" aria-label="Change Group" title="Change Group" onclick={() => edit('group')}><Icon name="edit" size={16} /></button>{/if}
            {/if}
          </dd>
          <dt>Tags</dt>
          <dd class="tags">
            {#each d.tags ?? [] as t (t)}
              <span class="tag-pill tag">{t}{#if d.manage}<button type="button" aria-label="Remove {t}" title="Remove Tag" onclick={() => dropTag(t)}><Icon name="close" size={12} /></button>{/if}</span>
            {/each}
            {#if d.manage}
              <form class="tag-add" onsubmit={addTag}>
                <input aria-label="Add a Tag" placeholder={d.tags?.length ? 'Add' : 'Add a tag: office, laptop'} bind:value={tagDraft} maxlength="24" disabled={saving}>
              </form>
            {:else if !d.tags?.length}
              None
            {/if}
          </dd>
          {#if d.manage}
            <dt>Offline Alerts</dt>
            <dd>
              <Segmented small label="Offline Alerts" value={!!d.watch} onchange={(v) => save('watch', v)}
                options={[{ value: false, label: 'Off' }, { value: true, label: 'Alert Me' }]} />
              <span class="muted small">{d.watch ? 'A message goes out if it stays offline for a while, and when it\'s back (Settings > Notifications).' : 'No message if it goes offline.'}</span>
            </dd>
          {/if}
          <dt>Connecting</dt>
          <dd>
            {#if d.manage}
              <Segmented small label="Connecting" value={d.access} onchange={(v) => save('access', v)}
                options={[{ value: 'unattended', label: 'Connect Right Away' }, { value: 'ask', label: 'Ask Every Time' }]} />
              <span class="muted small">{d.access === 'ask' ? 'Someone at the computer lets each connection in.' : 'Nobody needs to be there.'}</span>
            {:else}
              {d.access === 'ask' ? 'Ask Every Time' : 'Connect Right Away'}
            {/if}
          </dd>
          {#if d.manage && d.about?.connection_notices != null}
            <dt>Connection Notices</dt>
            <dd>
              <Segmented small label="Connection Notices" value={d.about.connection_notices} disabled={noticing || !d.online}
                onchange={setConnectionNotices} options={[{ value: false, label: 'Off' }, { value: true, label: 'Notify' }]} />
              <span class="muted small">{!d.online
                ? 'It can be changed when it\'s online.'
                : d.about.connection_notices
                  ? 'Whoever\'s at the computer gets a notification when someone connects and leaves.'
                  : 'No notification. Its tray icon still shows who\'s connected.'}</span>
            </dd>
          {/if}
        {/if}
      </dl>
    </section>

    {#if d.manage || d.notes}
      {#if d.manage}<ShareLinks id={d.id} name={d.name} />{/if}
      <section class="card">
        <h2>Notes</h2>
        {#if d.manage}
          <textarea aria-label="Notes" rows="5" maxlength="4000" placeholder="Where it is, what it's for, what to know before connecting"
            bind:value={d.notes} oninput={() => (notesDirty = true)}></textarea>
          {#if notesDirty}
            <div class="note-actions">
              <button class="button small text" type="button" onclick={() => { notesDirty = false; load(); }}>Cancel</button>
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
            <Segmented small label="Detailed Logging" value={diagnostics} disabled={diagnosing} onchange={setDiagnostics}
              options={[{ value: 'off', label: 'Off' }, { value: 'hour', label: 'For an Hour' }, { value: 'keep', label: 'Keep On' }]} />
            <span class="muted small">{diagnostics === 'keep'
              ? `On until turned off. ${d.about?.id === 'windows' ? 'Kept to the last 10 MB.' : 'The system journal limits its size.'}`
              : diagnostics === 'hour'
                ? `On until ${until(d.diagnostics_until)}, then off by itself.`
                : "Each second's numbers (picture, input, sound, network) in its log, for working out a problem."}</span>
          </dd>
          <dt>Log</dt>
          <dd>
            <button class="button small" type="button" disabled={!d.online} onclick={() => (readingLog = true)}>
              <Icon name="article" size={16} />Get Logs
            </button>
            <span class="muted small">{d.online ? 'Its logs, one for each session, to read, copy or download.' : 'It can be fetched when it\'s online.'}</span>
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
{:else if !loadError}
  <Spinner />
{/if}

{#if wakeFlow && d}
  <WakeFlow host={{ id: d.id, label: d.name }} path={`/devices/${d.id}/wake`} onDone={wakeDone} />
{/if}

{#if sharing && d}
  <ShareDialog device={d} {user} onClose={(saved) => { sharing = false; if (saved) load(); }} />
{/if}

{#if readingLog && d}
  <AgentLogDialog device={d} onClose={() => { readingLog = false; load(); }} />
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
  .status .online { color: var(--online); }
  .status .asleep { color: var(--asleep); }
  .head-actions { display: flex; gap: 10px; flex-wrap: wrap; }
  .cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(340px, 1fr)); gap: 16px; }
  .card { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); padding: 20px 22px; min-width: 0; }
  .card.wide { grid-column: 1 / -1; }
  h2 { font-size: 13px; font-weight: 600; letter-spacing: 0.6px; text-transform: uppercase; color: var(--text-3); margin: 0 0 14px; }
  dl { display: grid; grid-template-columns: minmax(96px, max-content) minmax(0, 1fr); gap: 10px 16px; margin: 0; font-size: 14px; }
  dt { color: var(--text-2); max-width: 150px; overflow-wrap: anywhere; }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; display: flex; flex-wrap: wrap; gap: 6px 8px; align-items: center; }
  dd > .bar, dd > .muted, dd > .inline { flex-basis: 100%; }
  .mono { font-family: var(--mono); font-size: 13px; }
  .kind { display: block; font-size: 12px; color: var(--text-3); }
  dd.net { flex-direction: column; align-items: flex-start; gap: 2px; }
  .mac { font-size: 12.5px; color: var(--text-3); }
  .wake-via { margin-top: 18px; }
  .wake-via select { width: 100%; min-width: 0; text-overflow: ellipsis; }
  .field-hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .small { font-size: 13px; }
  .bar { display: block; width: 100%; max-width: 220px; height: 6px; border-radius: 3px; background: var(--high); overflow: hidden; }
  .bar > span { display: block; height: 100%; background: var(--accent); }
  .shot { position: relative; display: block; max-width: 480px; }
  .shot .os { position: absolute; right: 10px; bottom: 18px; display: inline-flex; }
  .picture img { display: block; width: 100%; max-width: 480px; height: auto; border-radius: 8px; border: 1px solid var(--border); margin-bottom: 8px; }
  .upd { flex-direction: column; flex-wrap: nowrap; align-items: flex-start; gap: 6px; }
  /* In a column the 100% basis of the row layout would be a height. */
  .upd > .bar { flex: none; }
  .upd.failed > span:first-child { color: var(--danger); font-weight: 600; }
  .bar.full > span { background: var(--danger); }
  .behind { color: var(--asleep); font-weight: 600; }
  .can { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 16px; }
  .chip { display: inline-flex; align-items: center; gap: 5px; font-size: 12.5px; padding: 3px 9px; border-radius: 8px;
    background: var(--raised); color: var(--text-3); }
  .chip.on { color: var(--text); }
  .chip.on :global(svg) { color: var(--online); }
  .tags { gap: 6px; }
  /* Tags as the app's: square-ish pills, with a way to take one off. */
  .tag { font-size: 12.5px; padding: 2px 3px 2px 8px; }
  .tag:not(:has(button)) { padding-right: 8px; }
  .tag button { display: inline-flex; align-items: center; justify-content: center; padding: 3px; border: 0; border-radius: 4px;
    background: transparent; color: inherit; cursor: pointer; }
  .tag button:hover { background: var(--border-strong); color: var(--text); }
  .tag-add input { height: 30px; width: 190px; max-width: 100%; padding: 0 10px; border-radius: var(--radius-sm); border: 1px dashed var(--border-strong);
    background: var(--field); color: var(--text); font: inherit; font-size: 13px; }
  .tag-add input:focus { border-style: solid; outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .inline { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
  .inline input { height: 36px; padding: 0 10px; border-radius: var(--radius-sm); border: 1px solid var(--border); background: var(--field);
    color: var(--text); font: inherit; min-width: 0; }
  textarea { width: 100%; box-sizing: border-box; padding: 10px 12px; border-radius: var(--radius); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font: inherit; font-size: 14px; resize: vertical; }
  .inline input:focus, textarea:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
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
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 6px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .button.small { height: 32px; padding: 0 12px; font-size: 13px; border-radius: 8px; }

  @media (max-width: 760px) {
    .cards { grid-template-columns: 1fr; }
    .head-actions { width: 100%; }
    .history li { grid-template-columns: 20px 1fr; }
    .history time { grid-column: 2; }
  }
</style>
