<!-- A computer's page, as the app's: its name and how it's doing, the ways
     in (Connect, or Wake and Connect; Files; Share), About This Computer as a
     fact sheet, its settings as one list, its agent, who can reach it, its
     history, and Remove apart at the end. Kept current while it's in sight. -->
<script>
  import Select from '../lib/Select.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import PageHead from '../lib/PageHead.svelte';
  import { t } from '../lib/i18n.js';

  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import { describe } from '../lib/events.js';
  import Icon from '../lib/Icon.svelte';
  import ExportActivity from '../lib/ExportActivity.svelte';
  import RowTile from '../lib/RowTile.svelte';
  import { updateStatus, controllerSupportStatus, displaySupportStatus } from '../lib/updates.js';
  import ShareLinks from '../lib/ShareLinks.svelte';
  import NoteDialog from '../lib/NoteDialog.svelte';
  import NotesLeft from '../lib/NotesLeft.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import ShareDialog from '../lib/ShareDialog.svelte';
  import RemoveDialog from '../lib/RemoveDialog.svelte';
  import AgentLogDialog from '../lib/AgentLogDialog.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import Modal from '../lib/Modal.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { deviceUp } from '../lib/wake.js';
  import { openSession, sessionTarget } from '../lib/pwa.js';
  import { connectChoice, sayJoin, sayTakeOver, tabOpenFor } from '../lib/session-tabs.js';
  import InUseAsk from '../lib/InUseAsk.svelte';
  import { aboutSections, computerWakeBy } from '../lib/facts.js';
  import { TAG_LEN } from '../lib/tags.js';
  import { computerPowerHost } from '../lib/power.js';
  import PowerDialog from '../lib/PowerDialog.svelte';
  import RestartBanner from '../lib/RestartBanner.svelte';
  import { restartWaiting } from '../lib/restart.js';
  import PingDialog from '../lib/PingDialog.svelte';
  import ProbeDialog from '../lib/ProbeDialog.svelte';
  import ResponseChart from '../lib/ResponseChart.svelte';
  import { systemName } from '../lib/os.js';
  import RunCommand from '../lib/RunCommand.svelte';
  import { runMay, runStateLabel, runTone } from '../lib/run-command.js';

  let { id, user, onBack, onOpenFiles, onOpenRecordings } = $props();
  // A phone: settings that need typing are rows that open them, as the
  // app's; wider, the fields in place.
  let narrow = $state(matchMedia('(max-width: 760px)').matches);
  $effect(() => {
    const q = matchMedia('(max-width: 760px)');
    const change = () => (narrow = q.matches);
    q.addEventListener('change', change);
    return () => q.removeEventListener('change', change);
  });
  let notesDraft = $state(null);
  let d = $state(null);
  let error = $state('');
  let loadError = $state('');
  let sharing = $state(false);
  // Connect asked about: someone else is using it.
  let inUse = $state(null);
  let removing = $state(false);
  let updating = $state(false);
  // The history's latest, or all of it.
  let allHistory = $state(false);
  // Leave a Note: its dialog open, the list told to load again after, and
  // the agent's word on notes (notes.rs: ok, update, cant).
  let noting = $state(false);
  let notesBump = $state(0);
  let notesAgent = $state('ok');
  // Not for a phone being helped or a browser sharing its screen, where a
  // note would never arrive, nor a help session's computer, where it would
  // go with the session (as the app's).
  const mayNote = $derived(d && !d.temporary && d.about?.notes !== false && d.about?.id !== 'android');
  // Export Activity, kept to this computer (for a member, its History).
  let exporting = $state(false);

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
      !!displaySupportStatus(d?.display_support)?.running ||
      // Restarting (restart.js): each step as it goes.
      restartWaiting(d?.restart),
  );
  $effect(() => {
    load();
    const every = setInterval(() => {
      if (!document.hidden) load();
    }, updateRunning ? 1000 : 5000);
    return () => clearInterval(every);
  });

  $effect(() => {
    if (d) document.title = `${d.name}, ${t('navHosts')}`;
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

  // [el]: the control it came from, put back if the save fails. Whether it
  // saved; [here]: why not is said by the caller (a dialog, in itself).
  async function save(field, value, el = null, here = false) {
    saving = true;
    let ok = false;
    try {
      await api('PATCH', `/devices/${id}`, { [field]: value });
      d[field] = value;
      editing = null;
      error = '';
      if (field === 'notes') {
        notesDirty = false;
        toast(t('manageSaved'));
      }
      load();
      ok = true;
    } catch (e) {
      if (here) notesError = e.message;
      else error = e.message;
      undo(el, d[field]);
    }
    saving = false;
    return ok;
  }
  // The phone's Notes dialog: closed once saved; one that didn't save stays
  // open with why, the notes as typed.
  let notesError = $state('');
  async function saveNotes(close) {
    notesError = '';
    if (await save('notes', notesDraft, null, true)) close(true);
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
  // "Asleep, last seen 16 min ago": just now and yesterday in lower case
  // mid-sentence, a date as it's written ("Oct 9"), as the app says it.
  const seenWhen = (when) => (when === t('timeJustNow') || when === t('timeYesterday') ? when.toLowerCase() : when);
  const seen = (status) => d?.last_seen ? t('computerStatusSeen', { status, when: seenWhen(ago(d.last_seen, false)) }) : status;

  function wake() {
    wakeFlow = true;
  }

  // Wake Through: the SSH host of this person's that sends its wake-up (a
  // router, say), theirs alone, as on a saved host. Offered once it has
  // reported a MAC to wake it by, whether it's on or not.
  const canPickVia = $derived(d?.manage && (!!d.wake?.mac || (m.addresses ?? []).some((a) => a.mac && (a.kind === 'wired' || a.kind === 'wifi'))));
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
      toast(t('manageSaved'));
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
      if (result !== 'awake') openSession(`/connect/${id}`, id);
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
    if (up) toast(t('hostsAwake', { host: name }), { action: { label: t('commonConnect'), run: () => openSession(`/connect/${id}`, id) } });
    else toast(t('hostsNotAwake', { host: name }), { ms: 10000, action: { label: t('hostsWakeAgain'), run: wake } });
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

  // Lock on Disconnect, as this computer's default: its agent keeps it (the
  // app's computer page has the same); each session can change it.
  let locking = $state(false);
  async function setLockOnLeave(on, el = null) {
    locking = true;
    try {
      await api('POST', `/devices/${id}/lock-on-disconnect`, { on });
      d.about.lock_on_disconnect = on;
      setTimeout(load, 1500);
    } catch (e) {
      toast(e.message, { error: true });
      undo(el, !on);
    }
    locking = false;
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
      toast(t('deviceUpgradeAsked'));
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    askingUpgrade = false;
  }
  const upgradeUnderWay = $derived(['sent', 'asking'].includes(d?.upgrade?.state));
  // Power, as its card's menu has it: through the computer's own agent, or
  // over a saved SSH login at its address while that can't be asked.
  let powering = $state(null);
  // Who can wake it, named when its owner's name is known.
  const wakeBy = $derived(computerWakeBy(d?.owner));
  function power() {
    powering = computerPowerHost(d, d);
  }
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
  const sections = $derived(d ? aboutSections(d) : []);
  let pinging = $state(false);
  let probing = $state(null);
  // Run Command (the app's computer page has the same): a new one, or a
  // recent one shown again; the page is current again once it's closed.
  let running = $state(null);
  const may = $derived(runMay(d?.commands));
  const runLabel = (r) => {
    const [key, code] = runStateLabel(r.state, r.exit);
    return { runStateRunning: t('runStateRunning'), runStateDone: t('runStateDone'), runStateFailed: t('runStateFailed', { code }), runStateFailedPlain: t('runStateFailedPlain'),
      runStateTimedOut: t('runStateTimedOut'), runStateStopped: t('runStateStopped'), runStateLost: t('runStateLost'), runStateError: t('runStateError'), runStateOffline: t('runStateOffline'),
      runStateNotAllowed: t('runStateNotAllowed'), runStateNoUser: t('runStateNoUser'), runStateUpdate: t('runStateUpdate') }[key];
  };
  const agentLabel = {
    current: t('agentCurrent'),
    behind: t('agentBehind'),
    unknown: t('agentUnknown'),
    'no-build': t('agentNoBuild'),
  };
  const when = (t) =>
    new Date(t * 1000).toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
</script>

{#if !d}<a class="back tall-hit" href="/devices" onclick={(e) => { e.preventDefault(); onBack(); }}><Icon name="arrow-left" size={18} />{t('navHosts')}</a>{/if}

{#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if d}
  <!-- Its name and how it's doing, then the ways in: the page header every
       page has, its way back above it (the app's the same). -->
  <PageHead back={t('navHosts')} backHref="/devices" {onBack}>
  <div class="hero">
    <OsBadge id={d.about?.id} kernel={d.about?.kernel} name={systemName(d.about)} size={56} />
    <div class="title">
      {#if editing === 'name'}
        <form class="inline" onsubmit={(e) => { e.preventDefault(); save('name', draft.trim()); }}>
          <input aria-label={t('deviceName')} bind:value={draft} maxlength="64" required>
          <button class="button small text" type="button" onclick={() => (editing = null)}>{t('commonCancel')}</button>
          <button class="button primary small" disabled={saving || !draft.trim()}>{t('manageSave')}</button>
        </form>
      {:else}
        <h1>
          {d.name}
          {#if d.manage && !d.temporary}
            <button class="icon" type="button" aria-label={t('deviceRenameNamed', { name: d.name })} title={t('commonRename')} onclick={() => edit('name')}><Icon name="pencil-simple" size={18} /></button>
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
        {#if d.temporary}<span class="tag-pill accent">{t('computerHelpSession')}</span>{/if}
        <!-- Started in Safe Mode: opens Power, which has Restart Normally, for
             those who may use it (the app's SafeModeChip, the viewer's). -->
        {#if d.safe_mode}
          {#if d.manage && !d.temporary}
            <button class="safe-chip" type="button" title={t('safeModeTip', { host: d.name })} aria-label={t('safeModeChip')} onclick={power}><Icon name="toolbox" size={14} /><span>{t('safeModeChip')}</span></button>
          {:else}
            <span class="safe-chip" title={t('safeModeTip', { host: d.name })} aria-label={t('safeModeChip')}><Icon name="toolbox" size={14} /><span>{t('safeModeChip')}</span></span>
          {/if}
        {/if}
      </div>
    </div>
  </div>
  {#snippet below()}
  <div class="doors">
    {#if d.online}
      <!-- Its own tab (a second Connect brings it forward), and asked first
           when someone else is using it. -->
      <a class="button primary" href="/connect/{d.id}" target={sessionTarget()} rel="noopener" onclick={(e) => {
        if (sessionTarget() === '_self' || e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey) return;
        e.preventDefault();
        if (connectChoice(d, tabOpenFor(d.id)) === 'ask') inUse = d;
        else openSession(`/connect/${d.id}`, d.id);
      }}><Icon name="plugs-connected" size={18} />{t('commonConnect')}</a>
    {:else if canWake}
      <button class="button primary" type="button" disabled={waking || wakeFlow} onclick={wake}><Icon name="lightning" size={18} />{t('hostsWakeAndConnect')}</button>
    {:else}
      <!-- Asleep, but not this person's to wake (only its owner or an admin
           may): said, rather than a Connect that's off for no reason. -->
      <button class="button primary" type="button" disabled title={asleep ? wakeBy : t('statusOffline')}><Icon name="plugs-connected" size={18} />{t('commonConnect')}</button>
      {#if asleep && !d.manage}<span class="muted wake-by">{wakeBy}</span>{/if}
    {/if}
    {#if d.online && d.about?.files && d.access === 'unattended' && !d.temporary}
      <button class="button" type="button" onclick={onOpenFiles}><Icon name="folder-open" size={18} />{t('navFiles')}</button>
    {/if}
    {#if mayNote}
      <button class="button" type="button" onclick={() => (noting = true)}><Icon name="note-pencil" size={18} />{t('noteLeave')}</button>
    {/if}
    {#if d.manage && !d.temporary}
      <button class="button" type="button" onclick={() => (sharing = true)}><Icon name="share-network" size={18} />{t('commonShare')}</button>
    {/if}
  </div>
  {/snippet}
  </PageHead>

  <!-- Restarted through Power: the steps, then Connect once it's back (the
       app's page the same). -->
  {#if d.restart}
    <RestartBanner host={d.name} restart={d.restart} onConnect={() => openSession(`/connect/${d.id}`, d.id)} />
  {/if}

  <!-- Wide: Settings on the left, what it is on the right, as the app's.
       A phone: what it is first, then its settings. -->
  <div class="cols">
  <div class="col about-col">
  <!-- The notes left here, and how each is doing (only once there's one). -->
  {#if !d.temporary}<NotesLeft id={d.id} host={d.name} bump={notesBump} onAgent={(a) => (notesAgent = a)} />{/if}
  <!-- What it is, in titled groups, two columns where there's room (the
       app's the same: lib/facts.js). A bar turns brass when it's nearly
       full. -->
  <section>
    <h2>{t('computerAbout')}</h2>
    {#each sections as s (s.key)}
      <h3 class="group">{s.title}</h3>
      <dl class="facts">
        {#each s.facts as f, i (i)}
          <div>
            <dt title={f.path}>{f.label}{#if f.tag}<span class="kind">{f.tag}</span>{/if}</dt>
            <dd class:net={f.lines}>
              {#if f.lines}
                {#each f.lines as line, j (j)}<span class={line.startsWith('MAC ') ? 'mac' : 'mono'}>{line}</span>{/each}
              {:else}
                <span class:mono={f.mono}>{f.value}</span>
              {/if}
              {#if f.share != null}<span class="bar" class:full={f.share >= 0.9} aria-hidden="true"><span style="width: {Math.round(f.share * 100)}%"></span></span>{/if}
              {#if f.probe}<button class="button small text" type="button" onclick={() => (probing = f.probe)}><Icon name="speedometer" size={16} />{t('probeAction')}</button>{/if}
              {#if f.ping}<button class="button small text" type="button" onclick={() => (pinging = true)}><Icon name="speedometer" size={16} />{t('pingAction')}</button>{/if}
              {#if f.chart}<span class="chart" title={t('deviceResponseHint')}><ResponseChart samples={f.chart} /></span>{/if}
            </dd>
          </div>
        {/each}
      </dl>
    {/each}
    {#if !m.cpu && !m.memory}<p class="muted small">{t('deviceHardwareLater')}</p>{/if}
  </section>

  <section>
    <h2>{t('deviceAgent')}</h2>
    <dl class="facts">
      {#if d.agent_version}<div><dt>{t('deviceAgentVersion')}</dt><dd>{d.agent_version}</dd></div>{/if}
      {#if d.agent}
        <div><dt>{t('deviceAgentBuild')}</dt>
          <dd>
            <span class:behind={d.agent === 'behind'}>{agentLabel[d.agent] ?? d.agent}</span>
            {#if d.agent === 'behind' && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={updating && !updateStatus(d.update)?.failed} onclick={update}>
                {updateStatus(d.update)?.failed ? t('commonTryAgain') : updating ? (d.viewer ? t('computersUpdatingAfterSession') : t('computersUpdating')) : t('deviceUpdateAgent')}
              </button>
            {/if}
          </dd></div>
        {#if updateStatus(d.update) && d.agent === 'behind'}
          {@const u = updateStatus(d.update)}
          <div><dt>{t('deviceUpdateTitle')}</dt>
            <dd class="upd" class:failed={u.failed}>
              <span>{u.text}</span>
              {#if u.percent != null}<span class="bar" aria-hidden="true"><span style="width: {u.percent}%"></span></span>{/if}
              {#if u.failed && u.detail}<span class="muted small">{u.detail}</span>{/if}
            </dd></div>
        {/if}
      {/if}
      {#if d.runs_as === 'service' || d.runs_as === 'person'}
        <!-- The app's computer page says the same (deviceRunsAs). -->
        <div class="span"><dt>{t('deviceRunsAs')}</dt>
          <dd class="upd">
            <span class:behind={d.runs_as === 'person'}>{d.runs_as === 'service' ? t('deviceRunsAsService') : t('deviceRunsAsPerson')}</span>
            {#if d.runs_as === 'person'}
              {#if d.about?.id === 'windows' && user.role === 'admin' && d.online}
                <button class="button small" type="button" disabled={askingUpgrade || upgradeUnderWay} onclick={upgradeAgent}>
                  {upgradeUnderWay ? t('deviceUpgradeWaiting') : d.upgrade?.state === 'failed' ? t('commonTryAgain') : t('deviceUpgrade')}
                </button>
              {:else if d.about?.id && d.about.id !== 'windows'}
                <span class="muted small">{t('deviceUpgradeLinux')}: <code>periscope-agent install-service</code></span>
              {/if}
              {#if upgradeUnderWay}
                <span class="muted small">{t('deviceUpgradeApproval', { name: d.name })}</span>
              {:else if d.upgrade?.state === 'failed'}
                <span class="muted small">{d.upgrade.detail ? t('deviceUpgradeFailed', { why: d.upgrade.detail }) : t('deviceUpgradeFailedPlain')}</span>
              {/if}
            {/if}
          </dd></div>
      {/if}
      {#if d.manage && !d.temporary}
        <!-- Power, as the app's row and the card's menu. -->
        <div class="span"><dt>{t('powerMenu')}</dt>
          <dd class="upd">
            <span class="muted small">{t('devicePowerBody')}</span>
            <button class="button small" type="button" onclick={power}><Icon name="plug-charging" size={16} />{t('powerMenu')}</button>
          </dd></div>
      {/if}
      {#if may !== 'hidden'}
        <!-- Run Command, after Power, as the app's row. -->
        <div class="span"><dt>{t('runCommand')}</dt>
          <dd class="upd">
            <span class="muted small" class:behind={may !== 'run'}>{may === 'run' ? t('runCommandBody', { host: d.name }) : may === 'off' ? t('runCommandOffThere', { host: d.name }) : t('runCommandUpdate', { host: d.name })}</span>
            <button class="button small" type="button" disabled={may !== 'run'} onclick={() => (running = { devices: [{ id: d.id, name: d.name }] })}><Icon name="code-block" size={16} />{t('runCommand')}</button>
          </dd></div>
      {/if}
      {#if d.about?.id === 'windows'}
        {@const cs = controllerSupportStatus(d.controller_support, d.name)}
        {@const ds = displaySupportStatus(d.display_support)}
        <div><dt>{t('deviceControllerSupport')}</dt>
          <dd class="upd">
            <span>{d.about.gamepad_driver ? t('deviceControllerSupportVersion', { version: d.about.gamepad_driver }) : d.about.gamepads ? t('deviceControllerSupportInstalled') : t('deviceControllerSupportNone')}</span>
            {#if d.about.gamepad_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingControllers || cs?.running} onclick={installControllers}>
                {cs?.failed ? t('commonTryAgain') : d.about.gamepad_driver_action === 'update' ? t('deviceControllerSupportUpdate') : t('deviceControllerSupportInstall')}
              </button>
            {/if}
            {#if cs}<span class:failed={cs.failed}>{cs.text}</span>{#if cs.detail}<span class="muted small">{cs.detail}</span>{/if}{/if}
          </dd></div>
        <div><dt>{t('deviceVirtualDisplay')}</dt>
          <dd class="upd">
            <span class:behind={!d.about.display_driver && d.runs_as === 'person'}>{d.about.display_driver ? t('deviceVirtualDisplayVersion', { version: d.about.display_driver }) : d.runs_as === 'person' ? t('deviceVirtualDisplayNeedsFullAccess') : t('deviceVirtualDisplayNone')}</span>
            {#if d.about.display_driver_action && user.role === 'admin' && d.online}
              <button class="button small" type="button" disabled={askingDisplays || ds?.running} onclick={installDisplays}>
                {ds?.failed ? t('commonTryAgain') : d.about.display_driver_action === 'update' ? t('deviceVirtualDisplayUpdate') : t('deviceVirtualDisplayInstall')}
              </button>
            {/if}
            {#if ds}<span class:failed={ds.failed}>{ds.text}</span>{#if ds.detail}<span class="muted small">{ds.detail}</span>{/if}{/if}
          </dd></div>
      {/if}
      <div class="span"><dt>{t('deviceFeatures')}</dt>
        <dd class="can">
          {#each [['files', t('deviceCanFiles')], ['gamepads', t('deviceCanGamepads')], ['virtual_display', t('deviceCanVirtualDisplay')]] as [key, label] (key)}
            <span class="chip" class:on={d.about?.[key]}><Icon name={d.about?.[key] ? 'check' : 'prohibit'} size={14} />{label}</span>
          {/each}
        </dd></div>
    </dl>
  </section>

  </div>

  <div class="col settings-col">

  <!-- How it's reached and kept: one list. -->
  {#if !d.temporary}
    <section>
      <h2>{t('navSettings')}</h2>
      <div class="rows">
        <div class="row tiled">
          <RowTile icon="squares-four" />
          <span class="label">{t('deviceGroup')}</span>
          <span class="value">
            {#if editing === 'group'}
              <form class="inline" onsubmit={(e) => { e.preventDefault(); save('group', draft.trim()); }}>
                <input aria-label={t('deviceGroup')} bind:value={draft} maxlength="40" required>
                <button class="button small text" type="button" onclick={() => (editing = null)}>{t('commonCancel')}</button>
                <button class="button primary small" disabled={saving || !draft.trim()}>{t('manageSave')}</button>
              </form>
            {:else}
              {d.group}
              {#if d.manage}<button class="icon" type="button" aria-label={t('deviceGroupChange')} title={t('deviceGroupChange')} onclick={() => edit('group')}><Icon name="squares-four" size={16} /></button>{/if}
            {/if}
          </span>
        </div>
        <div class="row tiled">
          <RowTile icon="tag" />
          <span class="label">{t('deviceTags')}</span>
          <span class="value tags">
            {#each d.tags ?? [] as tg (tg)}
              <span class="tag-pill tag">{tg}{#if d.manage}<button type="button" aria-label={t('deviceTagRemoveNamed', { tag: tg })} title={t('bulkUntag')} onclick={() => dropTag(tg)}><Icon name="minus-circle" size={12} /></button>{/if}</span>
            {/each}
            {#if d.manage}
              <form class="tag-add" onsubmit={addTag}>
                <input aria-label={t('deviceTagAdd')} placeholder={d.tags?.length ? t('manageAdd') : t('deviceTagAddPlaceholder')} bind:value={tagDraft} maxlength={TAG_LEN} disabled={saving}>
              </form>
            {:else if !d.tags?.length}
              {t('deviceTagsNone')}
            {/if}
          </span>
        </div>
        <div class="row tiled">
          <RowTile icon="door-open" />
          <span class="label">{t('deviceConnecting')}</span>
          <span class="value">
            {#if d.manage}
              <Select variant="inline" label={t('deviceConnecting')} value={d.access} onchange={(v) => save('access', v)}
                options={[{ value: 'unattended', label: t('deviceAccessNow') }, { value: 'ask', label: t('deviceAccessAsk') }]} />
            {:else}
              {d.access === 'ask' ? t('deviceAccessAsk') : t('deviceAccessNow')}
            {/if}
          </span>
          <span class="hint">{d.access === 'ask' ? t('deviceAccessAskBody') : t('deviceAccessNowBody')}</span>
        </div>
        {#if d.manage}
          <div class="row tiled">
            <RowTile icon="bell-ringing" />
            <span class="label">{t('deviceWatch')}</span>
            <span class="value"><label class="switch"><input type="checkbox" class="toggle" role="switch" checked={!!d.watch} onchange={(e) => save('watch', e.currentTarget.checked, e.currentTarget)}><span class="visually-hidden">{t('deviceWatch')}</span></label></span>
            <span class="hint">{d.watch ? (user.role === 'admin' ? t('deviceWatchBodyAdmin') : t('deviceWatchBody')) : t('deviceWatchOff')}</span>
          </div>
        {/if}
        {#if d.manage && d.about?.connection_notices != null}
          <div class="row tiled">
            <RowTile icon="bell" />
            <span class="label">{t('deviceConnectionNotices')}</span>
            <span class="value"><label class="switch"><input type="checkbox" class="toggle" role="switch" checked={d.about.connection_notices} disabled={noticing || !d.online}
              onchange={(e) => setConnectionNotices(e.currentTarget.checked, e.currentTarget)}><span class="visually-hidden">{t('deviceConnectionNotices')}</span></label></span>
            <span class="hint">{!d.online
              ? t('deviceConnectionNoticesOffline')
              : d.about.connection_notices
                ? t('deviceConnectionNoticesOn')
                : t('deviceConnectionNoticesOff')}</span>
          </div>
        {/if}
        {#if d.manage && d.about?.lock_on_disconnect != null}
          <div class="row tiled">
            <RowTile icon="lock-key" />
            <span class="label">{t('sessionLockOnLeave')}</span>
            <span class="value"><label class="switch"><input type="checkbox" class="toggle" role="switch" checked={d.about.lock_on_disconnect} disabled={locking || !d.online}
              onchange={(e) => setLockOnLeave(e.currentTarget.checked, e.currentTarget)}><span class="visually-hidden">{t('sessionLockOnLeave')}</span></label></span>
            <span class="hint">{!d.online ? t('deviceConnectionNoticesOffline') : t('computerLockOnLeaveBody')}</span>
          </div>
        {/if}
        {#if canPickVia}
          <div class="row field-row">
            <label class="label" for="d-wake-via">{t('editorWakeThrough')}</label>
            <span class="value">
              {#key `${d.wake_via}|${viaHosts?.length}`}
                <Select id="d-wake-via" label={t('editorWakeThrough')} value={d.wake_via ?? ''} disabled={savingVia} onchange={setWakeVia}
                  options={[{ value: '', label: t('deviceWakeThroughAutomatic') }, ...(viaHosts ?? []).map((x) => ({ value: x.client, label: t('editorThroughItem', { name: x.label }) })),
                    ...(d.wake_via && viaHosts && !viaHosts.some((x) => x.client === d.wake_via) ? [{ value: d.wake_via, label: t('deviceWakeThroughGone') }] : [])]} />
              {/key}
            </span>
            <span class="hint">{t('deviceWakeThroughHint')}</span>
          </div>
        {/if}
        {#if d.manage}
          <div class="row tiled">
            <RowTile icon="chart-line" />
            <span class="label">{t('deviceDiag')}</span>
            <span class="value">
              <!-- All three at once, as the app's. -->
              <Segmented label={t('deviceDiag')} value={diagnostics} disabled={diagnosing} onchange={(v) => setDiagnostics(v)} small
                options={[{ value: 'off', label: t('deviceDiagOff') }, { value: 'hour', label: t('deviceDiagOn') }, { value: 'keep', label: t('deviceDiagKeep') }]} />
            </span>
            <span class="hint">{diagnostics === 'keep'
              ? (d.about?.id === 'windows' ? t('deviceDiagKept') : t('deviceDiagKeptJournal'))
              : diagnostics === 'hour'
                ? t('deviceDiagUntil', { when: until(d.diagnostics_until) })
                : t('deviceDiagBody')}</span>
          </div>
          <div class="row tiled">
            <RowTile icon="scroll" />
            <span class="label">{t('deviceLogsLabel')}</span>
            <span class="value"><button class="button small" type="button" disabled={!d.online} onclick={() => (readingLog = true)}><Icon name="scroll" size={16} />{t('deviceLog')}</button></span>
            <span class="hint">{d.online ? t('deviceLogBody') : t('deviceLogOffline')}</span>
          </div>
        {/if}
        {#if d.manage && narrow}
          <!-- A phone: a row that opens them, as the app's. -->
          <button class="row link-row" type="button" onclick={() => { notesError = ''; notesDraft = d.notes ?? ''; }}>
            <span class="label">{t('deviceNotes')}</span>
            <span class="value"><Icon name="caret-right" size={16} /></span>
            <span class="hint notes-line">{d.notes || t('deviceNotesNone')}</span>
          </button>
        {:else if d.manage || d.notes}
          <div class="row notes-row">
            <span class="label">{t('deviceNotes')}</span>
            {#if d.manage}
              <textarea aria-label={t('deviceNotes')} rows="3" maxlength="4000" placeholder={t('deviceNotesNone')}
                bind:value={d.notes} oninput={() => (notesDirty = true)}></textarea>
              {#if notesDirty}
                <div class="note-actions">
                  <button class="button small text" type="button" onclick={() => { notesDirty = false; load(); }}>{t('commonCancel')}</button>
                  <button class="button primary small" type="button" disabled={saving} onclick={() => save('notes', d.notes)}>{t('manageSave')}</button>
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

  <!-- Who it belongs to and who it's shared with: not a help session's,
       which is no one's to keep or share (its card says whose it is). -->
  {#if !d.temporary}
    <section>
      <h2>{t('deviceAccess')}</h2>
      <dl class="facts">
        <div><dt>{t('deviceOwner')}</dt><dd>{d.owner}</dd></div>
        <div><dt>{t('deviceSharedWith')}</dt><dd>{d.shared_names?.length ? d.shared_names.join(', ') : t('deviceNobody')}</dd></div>
      </dl>
    </section>
  {/if}

  {#if d.manage && d.recent_commands?.length}
    <!-- The latest runs here, each to look at again (the app's the same). -->
    <section>
      <h2>{t('runRecent')}</h2>
      <ul class="runs">
        {#each d.recent_commands as r (r.id)}
          <li>
            <button class="run-row {runTone(r.state)}" type="button" onclick={() => (running = { run: r.id })}>
              <Icon name="code-block" size={16} />
              <span class="run-what"><code>{r.command}</code><span class="muted small">{t('runCommandByWhen', { who: r.by, when: ago(r.created) })}</span></span>
              <span class="run-state">{runLabel(r)}</span>
              <Icon name="caret-right" size={16} />
            </button>
          </li>
        {/each}
      </ul>
    </section>
  {/if}

  {#if d.manage}
    <section>
      <!-- Its recordings beside its history, for its owner and admins
           (the list says when Record Sessions is off), as the app's. -->
      <div class="section-head">
        <h2>{t('deviceHistory')}</h2>
        <button class="button small" type="button" onclick={onOpenRecordings}><Icon name="video-camera" size={16} />{t('recordingsTitle')}</button>
      </div>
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
      {:else}
        <p class="muted small">{t('deviceHistoryEmpty')}</p>
      {/if}
      <div class="more">
        {#if d.history?.length > 8 && !allHistory}
          <button class="button small" type="button" onclick={() => (allHistory = true)}>{t('deviceShowAll', { count: d.history.length })}</button>
        {/if}
        <button class="button small" type="button" onclick={() => (exporting = true)}><Icon name="tray-arrow-up" size={16} />{t('activityExportTitle')}</button>
      </div>
    </section>

    <!-- Apart, at the end, alone: nothing everyday sits beside it. -->
    <section class="danger-zone">
      <h2>{d.temporary ? t('computerEndHelpTitle') : t('computerRemoveTitle')}</h2>
      <div class="dz">
        <p class="muted small">{d.temporary ? t('computerEndHelpBody') : t('deviceRemoveBody')}</p>
        <button class="button danger" type="button" onclick={() => (removing = true)}>
          <Icon name={d.temporary ? 'phone-disconnect' : 'minus-circle'} size={18} />{d.temporary ? t('hostEndHelpSession') : t('manageRemove')}
        </button>
      </div>
    </section>
  {/if}
  </div>
  </div>
{:else if !loadError}
  <Spinner />
{/if}

{#if notesDraft !== null && d}
  <Modal title={t('deviceNotesEdit')} onClose={() => (notesDraft = null)} phoneFull>
    {#snippet children()}
      <textarea aria-label={t('deviceNotes')} rows="6" maxlength="4000" placeholder={t('deviceNotesNone')} bind:value={notesDraft}></textarea>
      {#if notesError}<p class="error" role="alert">{notesError}</p>{/if}
    {/snippet}
    {#snippet headAction(close)}
      <button class="button primary small" type="button" disabled={saving} onclick={() => saveNotes(close)}>{t('manageSave')}</button>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={saving} onclick={() => saveNotes(close)}>{t('manageSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if noting && d}
  <NoteDialog id={d.id} host={d.name} online={d.online} agent={notesAgent} onClose={() => { noting = false; notesBump += 1; }} />
{/if}

{#if inUse}
  <InUseAsk device={inUse} onCancel={() => (inUse = null)} onConnect={(how) => { const it = inUse; inUse = null; if (how === 'join') sayJoin(it.id); else sayTakeOver(it.id); openSession(`/connect/${it.id}`, it.id); }} />
{/if}
{#if wakeFlow && d}
  <WakeFlow host={{ id: d.id, label: d.name }} path={`/devices/${d.id}/wake`} mode="connect" onDone={wakeDone} />
{/if}

{#if running}
  <RunCommand devices={running.devices ?? []} run={running.run ?? null} onClose={() => { running = null; load(); }} />
{/if}

{#if sharing && d}
  <ShareDialog device={d} admin={user.role === 'admin'} onClose={(saved) => { sharing = false; if (saved) load(); }} />
{/if}

{#if readingLog && d}
  <AgentLogDialog device={d} onClose={() => { readingLog = false; load(); }} />
{/if}

{#if powering && d}
  <PowerDialog host={powering} device={d} onClose={() => (powering = null)} onDone={(_, text, restart) => { powering = null; if (text) toast(text); load(); if (restart) scrollTo({ top: 0, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }); }} />
{/if}

{#if removing && d}
  <RemoveDialog device={d} onClose={(gone) => { removing = false; if (gone) onBack(); }} />
{/if}

{#if pinging && d}
  <PingDialog device={d} onClose={() => (pinging = false)} />
{/if}

{#if probing && d}
  <ProbeDialog device={d} address={probing} onClose={() => (probing = null)} />
{/if}

{#if exporting && d}<ExportActivity filter={{ kinds: [], q: '', device: d.id }} computer={d.name} onClose={() => (exporting = false)} />{/if}

<style>
  /* Safe Mode, as the app's SafeModeChip and the viewer's #safeChip: a pill
     that opens Power; the icon alone on a phone (its tip says the rest). */
  .safe-chip { flex: none; display: inline-flex; align-items: center; gap: 6px; padding: 4px 10px 4px 8px; border: 0; border-radius: 999px;
    background: var(--accent-muted); color: var(--accent); font-family: inherit; font-size: 12px; font-weight: 600; line-height: 16px; }
  button.safe-chip { cursor: pointer; }
  button.safe-chip:hover { background: color-mix(in srgb, var(--accent) 22%, transparent); }
  button.safe-chip:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (max-width: 519px) { .safe-chip { padding: 5px; } .safe-chip span { display: none; } }
  .back { display: inline-flex; align-items: center; gap: 6px; color: var(--text-2); text-decoration: none; font-weight: 500;
    margin-bottom: var(--s3); }
  .back:hover { color: var(--accent); }
  .hero { display: flex; align-items: center; gap: 18px; margin-bottom: 18px; min-width: 0; }
  .title { display: flex; flex-direction: column; gap: 6px; flex-grow: 1; min-width: 0; }
  h1 { display: flex; align-items: center; gap: 6px; margin: 0; overflow-wrap: anywhere; }
  .status { display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap; font-weight: 600; }
  .status .online { color: var(--online); }
  .status .asleep { color: var(--asleep); }
  .doors { display: flex; gap: 10px; flex-wrap: wrap; padding-bottom: var(--s5); margin-bottom: var(--s2); border-bottom: 1px solid var(--border); }
  .wake-by { align-self: center; font-size: var(--fs-meta); }
  section { margin-top: 28px; }
  /* Wide: Settings left, what it is right (the app's); else one column,
     what it is first. */
  .cols { display: grid; grid-template-columns: minmax(0, 1fr); column-gap: var(--s7); }
  .col > section:first-child { margin-top: var(--s2); }
  @media (min-width: 1200px) {
    .cols { grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); }
    .settings-col { grid-column: 1; grid-row: 1; }
    .about-col { grid-column: 2; grid-row: 1; }
  }
  .hero .title { display: flex; flex-direction: column; gap: 6px; }
  /* Wake Through: a boxed field under its name, the long words in its hint. */
  .field-row { grid-template-columns: 1fr; }
  .field-row .value { justify-self: stretch; }
  .field-row .value > :global(*) { flex: 1; }
  .link-row { width: 100%; border: 0; border-bottom: 1px solid var(--border); background: none; color: var(--text); font: inherit; text-align: left; cursor: pointer; }
  .row.link-row .value { color: var(--text-3); display: inline-flex; justify-self: end; }
  /* Its chevron stays beside the label on a phone, where other rows stack. */
  .row.link-row { grid-template-columns: minmax(0, 1fr) auto; }
  .notes-line { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  h2 { font-size: var(--fs-name); font-weight: 700; margin: 0 0 var(--s3); }
  /* The fact sheet: label above value, two columns where there's room. */
  .facts { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 380px), 1fr)); gap: 0 var(--s6); margin: 0; }
  .facts > div { display: grid; grid-template-columns: minmax(110px, 140px) minmax(0, 1fr); gap: var(--s3); padding: 10px 0;
    border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .facts > div.span { grid-column: 1 / -1; }
  dt { color: var(--text-2); overflow-wrap: anywhere; }
  dd { margin: 0; min-width: 0; overflow-wrap: anywhere; display: flex; flex-wrap: wrap; gap: 6px var(--s2); align-items: center; font-variant-numeric: tabular-nums; }
  dd > .bar, dd > .muted { flex-basis: 100%; }
  .mono { font-family: var(--mono); font-size: var(--fs-meta); }
  .kind { display: block; font-size: var(--fs-caption); color: var(--text-3); }
  dd.net { flex-direction: column; align-items: flex-start; gap: 2px; }
  .mac { font-size: var(--fs-meta); color: var(--text-3); }
  .small { font-size: var(--fs-meta); }
  .bar { display: block; width: 100%; max-width: 220px; height: 6px; border-radius: 3px; background: var(--high); overflow: hidden; }
  .bar > span { display: block; height: 100%; background: var(--text-3); }
  /* Nearly full: something to see to. */
  .bar.full > span { background: var(--accent); }
  .group { margin: 20px 0 2px; font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  .group:first-of-type { margin-top: var(--s1); }
  .chart { flex-basis: 100%; max-width: 220px; }
  .upd { flex-direction: column; flex-wrap: nowrap; align-items: flex-start; gap: 6px; }
  /* In a column the 100% basis of the row layout would be a height. */
  .upd > .bar { flex: none; }
  .upd.failed > span:first-child, .failed { color: var(--danger); font-weight: 600; }
  .behind { color: var(--accent); font-weight: 600; }
  .can { gap: var(--s2); }
  .chip { display: inline-flex; align-items: center; gap: 5px; font-size: var(--fs-meta); padding: 3px 9px; border-radius: var(--r-sm);
    background: var(--raised); color: var(--text-3); }
  .chip.on { color: var(--text); }
  .chip.on :global(svg) { color: var(--online); }
  /* Settings: one quiet list, the control at the end of its row. */
  .rows { border-top: 1px solid var(--border); }
  .row { display: grid; grid-template-columns: minmax(140px, 200px) minmax(0, 1fr); gap: var(--s1) var(--s4); align-items: center; padding: var(--s3) 0;
    border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .row .label { font-weight: 600; }
  .row .value { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; justify-self: end; min-width: 0; }
  .row .hint { grid-column: 1 / -1; font-size: var(--fs-meta); color: var(--text-2); }
  .notes-row { grid-template-columns: 1fr; }
  .tags { gap: 6px; justify-content: flex-end; }
  /* Tags as the app's: square-ish pills, with a way to take one off. */
  .tag { font-size: var(--fs-meta); padding: 3px 3px 3px var(--s2); border: 1px solid var(--border-strong); border-radius: var(--r-sm); background: var(--surface); }
  .tag:not(:has(button)) { padding-right: var(--s2); }
  .tag button { display: inline-flex; align-items: center; justify-content: center; padding: 3px; border: 0; border-radius: 4px;
    background: transparent; color: inherit; cursor: pointer; }
  .tag button:hover { background: var(--border-strong); color: var(--text); }
  .tag-add input { height: 30px; width: 200px; max-width: 100%; padding: 0 10px; border-radius: var(--r-sm); border: 1px dashed var(--border-strong);
    background: var(--field); color: var(--text); font: inherit; font-size: var(--fs-meta); }
  @media (pointer: coarse) { .tag-add input { height: var(--min-tap); } }
  .tag-add input:focus { border-style: solid; outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .switch { display: inline-flex; }
  @media (pointer: coarse) { .switch { min-height: var(--min-tap); align-items: center; } }
  .inline { display: flex; gap: var(--s2); align-items: center; flex-wrap: wrap; }
  .inline input { height: 36px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border); background: var(--field);
    color: var(--text); font: inherit; min-width: 0; }
  textarea { width: 100%; box-sizing: border-box; padding: 10px var(--s3); border-radius: var(--r-md); border: 1px solid var(--border);
    background: var(--field); color: var(--text); font: inherit; font-size: var(--fs-body); resize: vertical; }
  .inline input:focus, textarea:focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .more { display: flex; flex-wrap: wrap; gap: var(--s2); margin-top: var(--s3); }
  .note-actions { display: flex; justify-content: flex-end; gap: var(--s2); }
  .notes { white-space: pre-wrap; margin: 0; font-size: var(--fs-body); }
  .history { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; border-top: 1px solid var(--border); }
  .history li { display: grid; grid-template-columns: 20px 1fr auto; gap: 10px; align-items: center; padding: 9px 0;
    border-bottom: 1px solid var(--border); font-size: var(--fs-body); color: var(--text-2); }
  .history li.warn { color: var(--danger); }
  /* Recent Commands: each run a row that opens its results. */
  .runs { list-style: none; margin: 0; padding: 0; border-top: 1px solid var(--border); }
  .run-row { display: grid; grid-template-columns: 20px 1fr auto 16px; gap: 10px; align-items: center; width: 100%; padding: 9px var(--s1); background: none; border: 0;
    border-bottom: 1px solid var(--border); color: inherit; font: inherit; text-align: left; cursor: pointer; border-radius: var(--r-sm); }
  .run-row:hover { background: var(--raised); }
  .run-row :global(svg) { color: var(--text-3); }
  .run-what { display: grid; gap: 2px; min-width: 0; }
  .run-what code { font: var(--t-code); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .run-state { font-size: var(--fs-meta); color: var(--text-2); white-space: nowrap; }
  .run-row.ok .run-state { color: var(--online); }
  .run-row.bad .run-state { color: var(--danger); }
  .run-row.busy .run-state { color: var(--accent); }
  .history time { font-size: var(--fs-meta); color: var(--text-3); white-space: nowrap; }
  .what { color: var(--text); }
  .danger-zone { margin-top: 40px; }
  .danger-zone h2 { color: var(--danger); }
  .section-head { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); margin-bottom: var(--s3); }
  .section-head h2 { margin: 0; }
  .dz { display: flex; align-items: center; gap: var(--s4); flex-wrap: wrap; justify-content: space-between; padding: 14px var(--s4);
    border: 1px solid color-mix(in srgb, var(--danger) 45%, var(--border)); border-radius: var(--r-md); }
  .dz p { margin: 0; flex: 1 1 260px; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 6px; border: 0; border-radius: var(--r-sm); background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .button.small { height: 32px; padding: 0 var(--s3); font-size: var(--fs-meta); border-radius: var(--r-sm); }

  @media (max-width: 760px) {
    .doors > :global(*) { flex: 1 1 auto; justify-content: center; }
    .row { grid-template-columns: 1fr; }
    .row .value { justify-self: start; }
    /* Stacked, the tile goes beside the row's name, as the app's. */
    .row.tiled > :global(.row-tile) { top: var(--s3); transform: none; }
    .tags { justify-content: flex-start; }
    .history li { grid-template-columns: 20px 1fr; }
    .history time { grid-column: 2; }
  }
</style>
