<!-- A computer's page, as the app's: its name and how it's doing, the ways
     in (Connect, or Wake and Connect; Files; Share), About This Computer as a
     fact sheet, its settings as one list, its agent, who can reach it, its
     history, and Remove apart at the end. Kept current while it's in sight. -->
<script>
  import { t } from '../lib/i18n.js';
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
  import { systemName } from '../lib/os.js';

  let { id, user, onBack, onOpenFiles } = $props();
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

  // A control that didn't save goes back to what's saved: d didn't change,
  // so nothing else would put it back.
  function undo(el, value) {
    if (!el) return;
    if (el.type === 'checkbox') el.checked = !!value;
    else el.value = value ?? '';
  }

  // [el]: the control it came from, put back if the save fails.
  async function save(field, value, el = null) {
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
      undo(el, d[field]);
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
  // The server's word on it, as the app takes it.
  const canWake = $derived(!d?.online && d?.manage && !!d?.can_wake);
  // Asleep, as the list says it: off, and the server can wake it.
  const asleep = $derived(!d?.online && !!d?.can_wake);

  // "Offline, last seen 16 min ago", in the app's words.
  const seen = (status) => d?.last_seen ? t('computerStatusSeen', { status, when: ago(d.last_seen, false).toLowerCase() }) : status;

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

  // Wake and Connect: up (or Connect Anyway), it connects.
  async function wakeDone(result) {
    wakeFlow = false;
    if (result === 'awake' || result === 'connect' || result === 'up' || result === 'anyway') {
      load();
      if (result !== 'awake') openSession(`/connect/${id}`);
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
  async function setConnectionNotices(on, el = null) {
    noticing = true;
    try {
      await api('POST', `/devices/${id}/connection-notices`, { on });
      d.about.connection_notices = on;
      setTimeout(load, 1500);
    } catch (e) {
      toast(e.message, { error: true });
      undo(el, !on);
    }
    noticing = false;
  }

  async function setDiagnostics(choice, el = null) {
    diagnosing = true;
    try {
      const r = await api('POST', `/devices/${id}/diagnostics`, { on: choice !== 'off', keep: choice === 'keep' });
      d.diagnostics_until = r.until;
      d.diagnostics_keep = !!r.keep;
      load();
    } catch (e) {
      toast(e.message, { error: true });
      undo(el, diagnostics);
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

<a class="back" href="/devices" onclick={(e) => { e.preventDefault(); onBack(); }}><Icon name="arrow-left" size={18} />{t('navHosts')}</a>

{#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if d}
  <!-- Its name and how it's doing, then the ways in. -->
  <header class="hero">
    <OsBadge id={d.about?.id} kernel={d.about?.kernel} name={systemName(d.about)} size={56} />
    <div class="title">
      {#if editing === 'name'}
        <form class="inline" onsubmit={(e) => { e.preventDefault(); save('name', draft.trim()); }}>
          <input aria-label="Name" bind:value={draft} maxlength="64" required>
          <button class="button small text" type="button" onclick={() => (editing = null)}>{t('commonCancel')}</button>
          <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
        </form>
      {:else}
        <h1>
          {d.name}
          {#if d.manage && !d.temporary}
            <button class="icon" type="button" aria-label="Rename {d.name}" title="Rename" onclick={() => edit('name')}><Icon name="pencil-simple" size={18} /></button>
          {/if}
        </h1>
      {/if}
      <div class="status">
        {#if d.online && d.viewer}
          <StatusDot status="in-use" announce={false} /><span class="online">{t('computerInUse', { who: d.viewer })}</span>
        {:else if d.online}
          <StatusDot status="online" announce={false} /><span class="online">{t('statusOnline')}</span>
        {:else if waking}
          <StatusDot status="asleep" pulse announce={false} /><span class="asleep">{t('statusWaking')}</span>
        {:else if asleep}
          <StatusDot status="asleep" announce={false} /><span class="asleep">{seen(t('statusAsleep'))}</span>
        {:else}
          <StatusDot status="offline" announce={false} /><span class="muted">{seen(t('statusOffline'))}</span>
        {/if}
        {#if d.temporary}<span class="tag-pill accent">Help Session</span>{/if}
      </div>
    </div>
  </header>

  <div class="doors">
    {#if d.online}
      <a class="button primary" href="/connect/{d.id}" target={sessionTarget()} rel="noopener"><Icon name="plugs-connected" size={18} />{t('commonConnect')}</a>
    {:else if canWake}
      <button class="button primary" type="button" disabled={waking || wakeFlow} onclick={wake}><Icon name="lightning" size={18} />Wake and Connect</button>
    {:else}
      <button class="button primary" type="button" disabled title="It's offline"><Icon name="plugs-connected" size={18} />{t('commonConnect')}</button>
    {/if}
    {#if d.online && d.about?.files && d.access === 'unattended' && !d.temporary}
      <button class="button" type="button" onclick={onOpenFiles}><Icon name="folder-open" size={18} />{t('navFiles')}</button>
    {/if}
    {#if d.manage && !d.temporary}
      <button class="button" type="button" onclick={() => (sharing = true)}><Icon name="share-network" size={18} />{t('commonShare')}</button>
    {/if}
  </div>

  <!-- What it is: a fact sheet, two columns where there's room. -->
  <section>
    <h2>About This Computer</h2>
    <dl class="facts">
      <div><dt>System</dt><dd>{systemName(d.about) || 'Not known yet'}</dd></div>
      {#if d.about?.desktop}<div><dt>Desktop</dt><dd>{d.about.desktop}{d.about.session ? ` (${d.about.session})` : ''}</dd></div>{/if}
      {#if d.about?.kernel}<div><dt>Kernel</dt><dd>{d.about.kernel}</dd></div>{/if}
      {#if d.about?.host}<div><dt>Computer Name</dt><dd>{d.about.host}</dd></div>{/if}
      {#if m.user}<div><dt>Signed In</dt><dd>{m.user}</dd></div>{/if}
      {#if m.boot && d.online}<div><dt>Up For</dt><dd>{uptime(m.boot)}</dd></div>{/if}
      {#if m.battery}<div><dt>Battery</dt><dd>{m.battery.level}%{m.battery.charging ? ', charging' : ''}</dd></div>{/if}
      {#if m.model}<div><dt>Model</dt><dd>{m.model}</dd></div>{/if}
      {#if m.cpu}<div><dt>Processor</dt><dd>{m.cpu}{m.cores ? `, ${m.cores} cores` : ''}</dd></div>{/if}
      {#if d.about?.gpu}<div><dt>Graphics</dt><dd>{d.about.gpu}</dd></div>{/if}
      {#if d.about?.arch}<div><dt>Architecture</dt><dd>{d.about.arch}</dd></div>{/if}
      {#if m.memory}
        <div><dt>Memory</dt>
          <dd>
            {m.memory_free != null ? `${bytes(m.memory_free)} free of ${bytes(m.memory)}` : bytes(m.memory)}
            {#if m.memory_free != null}<span class="bar" aria-hidden="true"><span style="width: {used(m.memory, m.memory_free)}%"></span></span>{/if}
          </dd></div>
      {/if}
      {#each m.disks ?? [] as disk (disk.path)}
        <div><dt title={disk.path}>{diskName(disk)}</dt>
          <dd>
            {bytes(disk.free)} free of {bytes(disk.size)}
            <span class="bar" class:full={used(disk.size, disk.free) >= 90} aria-hidden="true"><span style="width: {used(disk.size, disk.free)}%"></span></span>
          </dd></div>
      {/each}
      {#if d.address}<div><dt>Connects From</dt><dd class="mono">{d.address}</dd></div>{/if}
      {#each networks as n (n.name)}
        <div><dt>{n.name}{#if kinds[n.kind]}<span class="kind">{kinds[n.kind]}</span>{/if}</dt>
          <dd class="net">
            {#each n.addresses as a (a)}<span class="mono">{a}</span>{/each}
            {#if n.mac}<span class="mac">MAC <span class="mono">{n.mac}</span></span>{/if}
          </dd></div>
      {/each}
      <div><dt>Last Seen</dt><dd>{d.online ? 'Now' : when(d.last_seen)}</dd></div>
      {#if d.about?.encoder}<div><dt>Picture</dt><dd>{d.about.encoder}</dd></div>{/if}
    </dl>
    {#if !m.cpu && !m.memory}<p class="muted small">Its hardware shows once its agent is updated and online.</p>{/if}
  </section>

  <!-- How it's reached and kept: one list. -->
  {#if !d.temporary}
    <section>
      <h2>Settings</h2>
      <div class="rows">
        <div class="row">
          <span class="label">Group</span>
          <span class="value">
            {#if editing === 'group'}
              <form class="inline" onsubmit={(e) => { e.preventDefault(); save('group', draft.trim()); }}>
                <input aria-label="Group" bind:value={draft} maxlength="40" required>
                <button class="button small text" type="button" onclick={() => (editing = null)}>{t('commonCancel')}</button>
                <button class="button primary small" disabled={saving || !draft.trim()}>Save</button>
              </form>
            {:else}
              {d.group}
              {#if d.manage}<button class="icon" type="button" aria-label="Change Group" title="Change Group" onclick={() => edit('group')}><Icon name="squares-four" size={16} /></button>{/if}
            {/if}
          </span>
        </div>
        <div class="row">
          <span class="label">Tags</span>
          <span class="value tags">
            {#each d.tags ?? [] as tg (tg)}
              <span class="tag-pill tag">{tg}{#if d.manage}<button type="button" aria-label="Remove {tg}" title="Remove Tag" onclick={() => dropTag(tg)}><Icon name="minus-circle" size={12} /></button>{/if}</span>
            {/each}
            {#if d.manage}
              <form class="tag-add" onsubmit={addTag}>
                <input aria-label="Add a Tag" placeholder={d.tags?.length ? 'Add' : 'Add a tag: office, laptop'} bind:value={tagDraft} maxlength="24" disabled={saving}>
              </form>
            {:else if !d.tags?.length}
              None
            {/if}
          </span>
        </div>
        <div class="row">
          <span class="label">Connecting</span>
          <span class="value">
            {#if d.manage}
              <select aria-label="Connecting" value={d.access} onchange={(e) => save('access', e.currentTarget.value, e.currentTarget)}>
                <option value="unattended">Connect Right Away</option>
                <option value="ask">Ask Every Time</option>
              </select>
            {:else}
              {d.access === 'ask' ? 'Ask Every Time' : 'Connect Right Away'}
            {/if}
          </span>
          <span class="hint">{d.access === 'ask' ? 'Someone at the computer lets each connection in.' : 'Nobody needs to be there.'}</span>
        </div>
        {#if d.manage}
          <div class="row">
            <span class="label">Offline Alerts</span>
            <span class="value"><label class="switch"><input type="checkbox" class="toggle" role="switch" checked={!!d.watch} onchange={(e) => save('watch', e.currentTarget.checked, e.currentTarget)}><span class="visually-hidden">Offline Alerts</span></label></span>
            <span class="hint">{d.watch ? `A message goes out if it stays offline for a while, and when it's back${user.role === 'admin' ? ' (Server > Notifications)' : ''}.` : 'No message if it goes offline.'}</span>
          </div>
        {/if}
        {#if d.manage && d.about?.connection_notices != null}
          <div class="row">
            <span class="label">Connection Notices</span>
            <span class="value"><label class="switch"><input type="checkbox" class="toggle" role="switch" checked={d.about.connection_notices} disabled={noticing || !d.online}
              onchange={(e) => setConnectionNotices(e.currentTarget.checked, e.currentTarget)}><span class="visually-hidden">Connection Notices</span></label></span>
            <span class="hint">{!d.online
              ? "It can be changed when it's online."
              : d.about.connection_notices
                ? "Whoever's at the computer gets a notification when someone connects and leaves."
                : "No notification. Its tray icon still shows who's connected."}</span>
          </div>
        {/if}
        {#if canPickVia}
          <div class="row">
            <label class="label" for="d-wake-via">Wake Through</label>
            <span class="value">
              {#key `${d.wake_via}|${viaHosts?.length}`}
                <select id="d-wake-via" value={d.wake_via ?? ''} disabled={savingVia} onchange={(e) => setWakeVia(e.currentTarget.value)}>
                  <option value="">Automatic</option>
                  {#each viaHosts ?? [] as x (x.id)}<option value={x.client}>{x.label}</option>{/each}
                  {#if d.wake_via && viaHosts && !viaHosts.some((x) => x.client === d.wake_via)}<option value={d.wake_via}>A host that is no longer here</option>{/if}
                </select>
              {/key}
            </span>
            <span class="hint">Automatic is a Periscope computer on its network, this server, or your Wake Routers. A router or another SSH host on its network can wake it instead: you type that host's sign-in when you press Wake; it isn't saved.</span>
          </div>
        {/if}
        {#if d.manage}
          <div class="row">
            <span class="label">Detailed Logging</span>
            <span class="value">
              <select aria-label="Detailed Logging" value={diagnostics} disabled={diagnosing} onchange={(e) => setDiagnostics(e.currentTarget.value, e.currentTarget)}>
                <option value="off">Off</option>
                <option value="hour">For an Hour</option>
                <option value="keep">Keep On</option>
              </select>
            </span>
            <span class="hint">{diagnostics === 'keep'
              ? `On until turned off. ${d.about?.id === 'windows' ? 'Kept to the last 10 MB.' : 'The system journal limits its size.'}`
              : diagnostics === 'hour'
                ? `On until ${until(d.diagnostics_until)}, then off by itself.`
                : "Each second's numbers (picture, input, sound, network) in its log, for working out a problem."}</span>
          </div>
          <div class="row">
            <span class="label">Logs</span>
            <span class="value"><button class="button small" type="button" disabled={!d.online} onclick={() => (readingLog = true)}><Icon name="scroll" size={16} />Get Logs</button></span>
            <span class="hint">{d.online ? 'Its logs, one for each session, to read, copy or download.' : "They can be fetched when it's online."}</span>
          </div>
        {/if}
        {#if d.manage || d.notes}
          <div class="row notes-row">
            <span class="label">Notes</span>
            {#if d.manage}
              <textarea aria-label="Notes" rows="3" maxlength="4000" placeholder="Where it is, what it's for, what to know before connecting"
                bind:value={d.notes} oninput={() => (notesDirty = true)}></textarea>
              {#if notesDirty}
                <div class="note-actions">
                  <button class="button small text" type="button" onclick={() => { notesDirty = false; load(); }}>{t('commonCancel')}</button>
                  <button class="button primary small" type="button" disabled={saving} onclick={() => save('notes', d.notes)}>Save</button>
                </div>
              {/if}
            {:else}
              <p class="notes">{d.notes}</p>
            {/if}
          </div>
        {/if}
      </div>
    </section>

    {#if d.manage}<ShareLinks id={d.id} name={d.name} />{/if}
  {/if}

  <section>
    <h2>Periscope Agent</h2>
    <dl class="facts">
      {#if d.agent_version}<div><dt>Version</dt><dd>{d.agent_version}</dd></div>{/if}
      {#if d.agent}
        <div><dt>Build</dt>
          <dd>
            <span class:behind={d.agent === 'behind'}>{agentLabel[d.agent] ?? d.agent}</span>
            {#if d.agent === 'behind' && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={updating && !updateStatus(d.update)?.failed} onclick={update}>
                {updateStatus(d.update)?.failed ? 'Try Again' : updating ? `Updating${d.viewer ? ' after the session' : ''}…` : t('bulkUpdate')}
              </button>
            {/if}
          </dd></div>
        {#if updateStatus(d.update) && d.agent === 'behind'}
          {@const u = updateStatus(d.update)}
          <div><dt>Update</dt>
            <dd class="upd" class:failed={u.failed}>
              <span>{u.text}</span>
              {#if u.percent != null}<span class="bar" aria-hidden="true"><span style="width: {u.percent}%"></span></span>{/if}
              {#if u.failed && u.detail}<span class="muted small">{u.detail}</span>{/if}
            </dd></div>
        {/if}
      {/if}
      {#if d.runs_as === 'service' || d.runs_as === 'person'}
        <!-- The app's computer page says the same (deviceRunsAs). -->
        <div class="span"><dt>Runs As</dt>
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
          </dd></div>
      {/if}
      {#if d.about?.id === 'windows'}
        {@const cs = controllerSupportStatus(d.controller_support, d.name)}
        {@const ds = displaySupportStatus(d.display_support)}
        <div><dt>Controller Support</dt>
          <dd class="upd">
            <span>{d.about.gamepad_driver ? `ViGEmBus ${d.about.gamepad_driver}` : d.about.gamepads ? 'Installed' : 'Not installed'}</span>
            {#if d.about.gamepad_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingControllers || cs?.running} onclick={installControllers}>
                {cs?.failed ? 'Try Again' : d.about.gamepad_driver_action === 'update' ? 'Update Controller Support' : 'Install Controller Support'}
              </button>
            {/if}
            {#if cs}<span class:failed={cs.failed}>{cs.text}</span>{#if cs.detail}<span class="muted small">{cs.detail}</span>{/if}{/if}
          </dd></div>
        <div><dt>Virtual Display</dt>
          <dd class="upd">
            <span class:behind={!d.about.display_driver && d.runs_as === 'person'}>{d.about.display_driver ? `Virtual Display Driver ${d.about.display_driver}` : d.runs_as === 'person' ? 'Needs Full Access' : 'Not installed'}</span>
            {#if d.about.display_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingDisplays || ds?.running} onclick={installDisplays}>
                {ds?.failed ? 'Try Again' : d.about.display_driver_action === 'update' ? 'Update Virtual Display' : 'Install Virtual Display'}
              </button>
            {/if}
            {#if ds}<span class:failed={ds.failed}>{ds.text}</span>{#if ds.detail}<span class="muted small">{ds.detail}</span>{/if}{/if}
          </dd></div>
      {/if}
      <div class="span"><dt>It Can</dt>
        <dd class="can">
          {#each [['files', 'Files'], ['gamepads', 'Game Controllers'], ['virtual_display', 'Virtual Display']] as [key, label] (key)}
            <span class="chip" class:on={d.about?.[key]}><Icon name={d.about?.[key] ? 'check' : 'prohibit'} size={14} />{label}</span>
          {/each}
        </dd></div>
    </dl>
  </section>

  <section>
    <h2>Access</h2>
    <dl class="facts">
      <div><dt>Owner</dt><dd>{d.owner}</dd></div>
      {#if !d.temporary}
        <div><dt>Shared With</dt><dd>{d.shared_names?.length ? d.shared_names.join(', ') : 'Nobody'}</dd></div>
      {/if}
    </dl>
  </section>

  {#if d.manage}
    <section>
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

    <!-- Apart, at the end, alone: nothing everyday sits beside it. -->
    <section class="danger-zone">
      <h2>{d.temporary ? 'End This Help Session' : 'Remove This Computer'}</h2>
      <div class="dz">
        <p class="muted small">{d.temporary
          ? 'It goes from the list, and nobody can connect to it again.'
          : "It goes from the server and from everyone's list. Its agent can be uninstalled too."}</p>
        <button class="button danger" type="button" onclick={() => (removing = true)}>
          <Icon name={d.temporary ? 'phone-disconnect' : 'minus-circle'} size={18} />{d.temporary ? 'End Help Session' : t('bulkRemove')}
        </button>
      </div>
    </section>
  {/if}
{:else if !loadError}
  <Spinner />
{/if}

{#if wakeFlow && d}
  <WakeFlow host={{ id: d.id, label: d.name }} path={`/devices/${d.id}/wake`} mode="connect" onDone={wakeDone} />
{/if}

{#if sharing && d}
  <ShareDialog device={d} admin={user.role === 'admin'} onClose={(saved) => { sharing = false; if (saved) load(); }} />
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
  .hero { display: flex; align-items: center; gap: 18px; margin-bottom: 18px; min-width: 0; }
  .title { display: flex; flex-direction: column; gap: 6px; flex-grow: 1; min-width: 0; }
  h1 { display: flex; align-items: center; gap: 6px; margin: 0; overflow-wrap: anywhere; }
  .status { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; font-weight: 600; }
  .status .online { color: var(--online); }
  .status .asleep { color: var(--asleep); }
  .doors { display: flex; gap: 10px; flex-wrap: wrap; padding-bottom: 24px; margin-bottom: 8px; border-bottom: 1px solid var(--border); }
  section { max-width: 980px; margin-top: 28px; }
  h2 { font-size: 17px; font-weight: 700; margin: 0 0 12px; }
  /* The fact sheet: label above value, two columns where there's room. */
  .facts { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 380px), 1fr)); gap: 0 32px; margin: 0; }
  .facts > div { display: grid; grid-template-columns: minmax(110px, 140px) minmax(0, 1fr); gap: 12px; padding: 10px 0;
    border-bottom: 1px solid var(--border); font-size: 14px; }
  .facts > div.span { grid-column: 1 / -1; }
  dt { color: var(--text-2); overflow-wrap: anywhere; }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; display: flex; flex-wrap: wrap; gap: 6px 8px; align-items: center; font-variant-numeric: tabular-nums; }
  dd > .bar, dd > .muted { flex-basis: 100%; }
  .mono { font-family: var(--mono); font-size: 13px; }
  .kind { display: block; font-size: 12px; color: var(--text-3); }
  dd.net { flex-direction: column; align-items: flex-start; gap: 2px; }
  .mac { font-size: 12.5px; color: var(--text-3); }
  .small { font-size: 13px; }
  .bar { display: block; width: 100%; max-width: 220px; height: 6px; border-radius: 3px; background: var(--high); overflow: hidden; }
  .bar > span { display: block; height: 100%; background: var(--accent-fill); }
  .bar.full > span { background: var(--danger); }
  .upd { flex-direction: column; flex-wrap: nowrap; align-items: flex-start; gap: 6px; }
  /* In a column the 100% basis of the row layout would be a height. */
  .upd > .bar { flex: none; }
  .upd.failed > span:first-child, .failed { color: var(--danger); font-weight: 600; }
  .behind { color: var(--accent); font-weight: 600; }
  .can { gap: 8px; }
  .chip { display: inline-flex; align-items: center; gap: 5px; font-size: 12.5px; padding: 3px 9px; border-radius: var(--r-sm);
    background: var(--raised); color: var(--text-3); }
  .chip.on { color: var(--text); }
  .chip.on :global(svg) { color: var(--online); }
  /* Settings: one quiet list, the control at the end of its row. */
  .rows { border-top: 1px solid var(--border); }
  .row { display: grid; grid-template-columns: minmax(140px, 200px) minmax(0, 1fr); gap: 4px 16px; align-items: center; padding: 12px 0;
    border-bottom: 1px solid var(--border); font-size: 14px; }
  .row .label { font-weight: 600; }
  .row .value { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; justify-self: end; min-width: 0; }
  .row .hint { grid-column: 1 / -1; font-size: 13px; color: var(--text-2); }
  .row select { height: 36px; max-width: 100%; min-width: 0; text-overflow: ellipsis; }
  .notes-row { grid-template-columns: 1fr; }
  .tags { gap: 6px; justify-content: flex-end; }
  /* Tags as the app's: square-ish pills, with a way to take one off. */
  .tag { font-size: 12.5px; padding: 2px 3px 2px 8px; }
  .tag:not(:has(button)) { padding-right: 8px; }
  .tag button { display: inline-flex; align-items: center; justify-content: center; padding: 3px; border: 0; border-radius: 4px;
    background: transparent; color: inherit; cursor: pointer; }
  .tag button:hover { background: var(--border-strong); color: var(--text); }
  .tag-add input { height: 30px; width: 190px; max-width: 100%; padding: 0 10px; border-radius: var(--r-sm); border: 1px dashed var(--border-strong);
    background: var(--field); color: var(--text); font: inherit; font-size: 13px; }
  .tag-add input:focus { border-style: solid; outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .switch { display: inline-flex; }
  .inline { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
  .inline input { height: 36px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border); background: var(--field);
    color: var(--text); font: inherit; min-width: 0; }
  textarea { width: 100%; box-sizing: border-box; padding: 10px 12px; border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font: inherit; font-size: 14px; resize: vertical; }
  .inline input:focus, textarea:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .more { margin-top: 12px; }
  .note-actions { display: flex; justify-content: flex-end; gap: 8px; }
  .notes { white-space: pre-wrap; margin: 0; font-size: 14px; }
  .history { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; border-top: 1px solid var(--border); }
  .history li { display: grid; grid-template-columns: 20px 1fr auto; gap: 10px; align-items: center; padding: 9px 0;
    border-bottom: 1px solid var(--border); font-size: 14px; color: var(--text-2); }
  .history li.warn { color: var(--danger); }
  .history time { font-size: 12.5px; color: var(--text-3); white-space: nowrap; }
  .what { color: var(--text); }
  .danger-zone { margin-top: 40px; }
  .danger-zone h2 { color: var(--danger); }
  .dz { display: flex; align-items: center; gap: 16px; flex-wrap: wrap; justify-content: space-between; padding: 14px 16px;
    border: 1px solid color-mix(in srgb, var(--danger) 45%, var(--border)); border-radius: var(--r-md); }
  .dz p { margin: 0; flex: 1 1 260px; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 6px; border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .button.small { height: 32px; padding: 0 12px; font-size: 13px; border-radius: var(--r-sm); }

  @media (max-width: 760px) {
    .doors > :global(*) { flex: 1 1 auto; justify-content: center; }
    .row { grid-template-columns: 1fr; }
    .row .value { justify-self: start; }
    .tags { justify-content: flex-start; }
    .history li { grid-template-columns: 20px 1fr; }
    .history time { grid-column: 2; }
  }
</style>
