<!-- The computers this person can reach, live: refreshed every few seconds
     while the page is in sight. -->
<script>
  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import Icon from '../lib/Icon.svelte';
  import Logo from '../lib/Logo.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import AddDevice from './AddDevice.svelte';
  import HelpSomeone from './HelpSomeone.svelte';
  import Modal from '../lib/Modal.svelte';

  let { user } = $props();
  let devices = $state(null);
  let error = $state('');
  let adding = $state(false);
  let helping = $state(false);
  let query = $state('');
  // Sharing a computer: it, everyone who could have it, and who does.
  let sharing = $state(null);
  let everyone = $state([]);
  let chosen = $state([]);
  let shareBusy = $state(false);
  let shareError = $state('');
  // Agents told to update, by computer: they restart once nobody's using them.
  let updating = $state({});

  async function update(d) {
    updating = { ...updating, [d.id]: true };
    try {
      await api('POST', '/deploy/update', { devices: [d.id] });
    } catch (e) {
      error = e.message;
      updating = { ...updating, [d.id]: false };
    }
  }

  async function openShare(d) {
    shareError = '';
    try {
      const [dir, current] = await Promise.all([api('GET', '/people/directory'), api('GET', `/devices/${d.id}/shares`)]);
      // Its owner has it anyway.
      everyone = dir.people.filter((p) => p.id !== d.owner_id);
      chosen = current.people;
      sharing = d;
    } catch (e) {
      error = e.message;
    }
  }

  async function saveShare(close) {
    shareBusy = true;
    try {
      await api('PUT', `/devices/${sharing.id}/shares`, { people: chosen });
      close();
      load();
    } catch (e) {
      shareError = e.message;
    }
    shareBusy = false;
  }

  // The computer being removed, while that's asked about.
  let removing = $state(null);
  let confirm;
  // Its agent uninstalled too: what's usually meant by removing a computer.
  let alsoUninstall = $state(true);

  $effect(() => {
    if (removing) {
      alsoUninstall = true;
      confirm.showModal();
    }
  });

  async function remove() {
    const d = removing;
    confirm.close();
    try {
      await api('DELETE', `/devices/${d.id}${!d.temporary && alsoUninstall ? '?uninstall=true' : ''}`);
      devices = devices.filter((x) => x.id !== d.id);
    } catch (e) {
      error = e.message;
    }
  }
  let show = $state('all');

  async function load() {
    try {
      devices = (await api('GET', '/devices')).devices;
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

  const system = (d) => [d.about?.name, d.about?.version].filter(Boolean).join(' ') || 'Unknown system';
  const detail = (d) => [d.about?.desktop, d.about?.gpu].filter(Boolean).join(' · ');
  const shown = $derived(
    (devices ?? []).filter((d) => {
      const q = query.trim().toLowerCase();
      const text = `${d.name} ${system(d)} ${d.owner} ${d.group}`.toLowerCase();
      if (q && !text.includes(q)) return false;
      if (show === 'online') return d.online;
      if (show === 'in-use') return d.online && d.viewer;
      if (show === 'offline') return !d.online;
      return true;
    }),
  );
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
    <h1>Devices</h1>
    <p class="muted">{summary}</p>
  </div>
  <div class="head-actions">
    <button class="button" type="button" onclick={() => (helping = true)}><Icon name="people" size={18} />Help Someone</button>
    <button class="button primary" type="button" onclick={() => (adding = true)}><Icon name="plus" size={18} />Add Device</button>
  </div>
</div>

{#if error}<p class="error" role="alert">{error}</p>{/if}

{#if devices && devices.length === 0}
  <section class="empty">
    <Logo size={56} />
    <h2>No devices yet</h2>
    <p class="muted">
      Add a computer and it shows up here: its system, whether it's on, who's using it, and a Connect button that
      works from anywhere.
    </p>
    <button class="button primary" type="button" onclick={() => (adding = true)}><Icon name="plus" size={18} />Add Your First Computer</button>
  </section>
{:else if devices}
  <div class="tools">
    <label class="search">
      <span class="visually-hidden">Search devices</span>
      <Icon name="search" size={18} />
      <input type="search" placeholder="Search by name, system or person" bind:value={query}>
    </label>
    <div class="filters" role="group" aria-label="Show">
      {#each [['all', 'All'], ['online', 'Online'], ['in-use', 'In Use'], ['offline', 'Offline']] as [key, label] (key)}
        <button type="button" class:on={show === key} aria-pressed={show === key} onclick={() => (show = key)}>{label}</button>
      {/each}
    </div>
  </div>

  <div class="table" role="table" aria-label="Devices">
    <div class="row header" role="row">
      <span role="columnheader">Device</span><span role="columnheader">System</span><span role="columnheader">Group</span>
      <span role="columnheader">Status</span><span role="columnheader">Last Seen</span><span role="columnheader"><span class="visually-hidden">Actions</span></span>
    </div>
    {#each shown as d (d.id)}
      <div class="row" role="row" data-device={d.id}>
        <div class="device" role="cell">
          <OsBadge id={d.about?.id} />
          <div class="stack">
            <span class="name">{d.name}</span>
            <span class="sub">
              {#if d.temporary}<span class="help-tag">Help session</span> for {d.owner}{:else if !d.mine}Shared by {d.owner}{:else if d.shared_with}{d.owner} · shared with {d.shared_with}{:else}{d.owner}{/if}
            </span>
            {#if d.agent === 'behind'}
              <!-- Its agent is older than the server's: an admin updates it here
                   (it restarts once nobody's using it); anyone sees it. -->
              {#if updating[d.id]}
                <span class="agent-tag">Updating{d.viewer ? ' after the session' : ''}…</span>
              {:else if user.role === 'admin' && d.online}
                <button class="agent-tag" type="button" title="Update Periscope Agent{d.agent_version ? ` (now ${d.agent_version})` : ''}"
                  onclick={() => update(d)}><Icon name="deploy" size={14} />Update Agent</button>
              {:else}
                <span class="agent-tag" title={d.online ? 'An admin can update it' : 'It can be updated when it\'s online'}>Agent out of date</span>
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
            <span class="dot" style="background: var(--accent)"></span><span style="color: var(--accent)">In use</span>
            <span class="sub">by {d.viewer}</span>
          {:else if d.online}
            <span class="dot" style="background: var(--online)"></span><span style="color: var(--online)">Online</span>
          {:else}
            <span class="dot" style="background: var(--offline)"></span><span class="sub">Offline</span>
          {/if}
        </div>
        <span class="sub" role="cell">{ago(d.last_seen, d.online)}</span>
        <div class="actions" role="cell">
          {#if d.online}
            <!-- In a tab of its own, so the devices stay here. -->
            <a class="button small" class:primary={!d.viewer} href="/connect/{d.id}" target="_blank" rel="noopener">Connect</a>
          {:else}
            <button class="button small" type="button" disabled>Connect</button>
          {/if}
          {#if d.manage && d.temporary}
            <button class="icon danger" type="button" aria-label="End help session with {d.name}" title="End help session"
              onclick={() => (removing = d)}><Icon name="close" size={18} /></button>
          {:else if d.manage}
            <button class="icon" type="button" aria-label="Share {d.name}" title="Share"
              onclick={() => openShare(d)}><Icon name="share" size={18} /></button>
            <button class="icon danger" type="button" aria-label="Remove {d.name}" title="Remove"
              onclick={() => (removing = d)}><Icon name="trash" size={18} /></button>
          {/if}
        </div>
      </div>
    {:else}
      <p class="muted none">Nothing matches.</p>
    {/each}
  </div>
{/if}

<dialog bind:this={confirm} onclose={() => (removing = null)} aria-labelledby="remove-title">
  {#if removing}
    {#if removing.temporary}
      <h2 id="remove-title">End the Help Session with {removing.name}?</h2>
      <p class="muted">You're disconnected, and Periscope closes on their computer. They'd need a new help link to get help again.</p>
    {:else}
      <h2 id="remove-title">Remove {removing.name}?</h2>
      <p class="muted">
        It leaves the list, and its agent stops connecting to this server. To add it again, make a new install link.
      </p>
      <label class="uninstall">
        <input type="checkbox" bind:checked={alsoUninstall}>
        <span>Also uninstall Periscope Agent from it
          <span class="sub">{removing.online
            ? 'It stops, and nobody can connect to it with Periscope any more.'
            : "It's offline: it uninstalls itself when it's next on."}</span></span>
      </label>
    {/if}
    <div class="confirm">
      <button class="button" type="button" onclick={() => confirm.close()}>Cancel</button>
      <button class="button danger" type="button" onclick={remove}>{removing.temporary ? 'End Session' : 'Remove'}</button>
    </div>
  {/if}
</dialog>

{#if sharing}
  <Modal title="Share {sharing.name}" onClose={() => (sharing = null)}>
    {#snippet children()}
      <p class="muted">They see it in their devices and can connect to it{sharing.access === 'ask' ? ', once someone at it says yes' : ''}. They can't share it on or remove it.</p>
      {#if everyone.length}
        <div class="people" role="group" aria-label="People">
          {#each everyone as p (p.id)}
            <label class="person-pick">
              <input type="checkbox" value={p.id} bind:group={chosen}>
              <span class="avatar-sm" aria-hidden="true">{p.name.slice(0, 1).toUpperCase()}</span>
              <span class="stack"><span>{p.name}</span><span class="sub">{p.username}</span></span>
            </label>
          {/each}
        </div>
      {:else}
        <p class="muted">There's nobody else here yet.{#if user.role === 'admin'} Invite people from People first.{/if}</p>
      {/if}
      {#if shareError}<p class="error" role="alert">{shareError}</p>{/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button" type="button" onclick={close}>Cancel</button>
      <button class="button primary" type="button" disabled={shareBusy || !everyone.length} onclick={() => saveShare(close)}>Save</button>
    {/snippet}
  </Modal>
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
  .help-tag { font-size: 11.5px; font-weight: 600; padding: 1px 7px; border-radius: 6px; background: var(--accent-muted); color: var(--accent); }
  .empty { display: flex; flex-direction: column; align-items: center; gap: 14px; text-align: center; padding: 72px 24px;
    border: 1px solid var(--border); border-radius: 16px; background: var(--surface); }
  .empty p { max-width: 460px; }
  .tools { display: flex; align-items: center; gap: 12px; margin-bottom: 20px; flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; width: 340px; max-width: 100%; height: 44px; padding: 0 14px;
    border-radius: var(--radius); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: 14px; }
  .filters { display: flex; gap: 6px; padding: 4px; border-radius: 12px; background: var(--surface); border: 1px solid var(--border); }
  .filters button { height: 36px; padding: 0 14px; border-radius: 8px; border: 0; background: transparent; color: var(--text-2);
    font-size: 14px; font-weight: 500; cursor: pointer; }
  .filters button.on { background: var(--high); color: var(--text); font-weight: 600; }
  .table { border: 1px solid var(--border); border-radius: 14px; background: var(--surface); overflow: hidden; }
  .row { display: grid; grid-template-columns: 2.1fr 1.9fr 0.9fr 1.8fr 0.9fr 200px; align-items: center; gap: 16px;
    min-height: 76px; padding: 0 20px; border-bottom: 1px solid var(--border); font-size: 14px; }
  .row:last-child { border-bottom: 0; }
  .row.header { min-height: 44px; font-size: 12px; font-weight: 600; letter-spacing: 0.4px; text-transform: uppercase; color: var(--text-3); }
  .device { display: flex; align-items: center; gap: 14px; min-width: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .name { font-size: 15px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; }
  .sub { font-size: 13px; color: var(--text-2); }
  .status { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; font-weight: 500; }
  .dot { width: 8px; height: 8px; border-radius: 50%; }
  .actions { display: flex; justify-content: flex-end; align-items: center; gap: 4px; }
  .icon { display: inline-flex; padding: 8px; border: 0; border-radius: 8px; background: transparent;
    color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .icon.danger:hover { color: var(--danger); }
  .people { display: flex; flex-direction: column; gap: 4px; max-height: 320px; overflow-y: auto; }
  .person-pick { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border-radius: var(--radius); cursor: pointer;
    font-size: 14px; }
  .person-pick:hover { background: var(--surface); }
  .person-pick input { width: 18px; height: 18px; accent-color: var(--accent); }
  .avatar-sm { width: 32px; height: 32px; border-radius: 50%; background: var(--high); display: flex; align-items: center;
    justify-content: center; font-weight: 600; font-size: 13px; color: var(--accent); flex-shrink: 0; }
  .icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  dialog { width: min(440px, calc(100vw - 32px)); padding: 24px; border: 1px solid var(--border-strong); border-radius: 16px;
    background: var(--raised); color: var(--text); }
  dialog::backdrop { background: rgb(3 5 8 / 0.7); }
  dialog p { margin-top: 10px; }
  .confirm { display: flex; justify-content: flex-end; gap: 10px; margin-top: 24px; }
  .button.danger { background: var(--danger); border-color: var(--danger); color: #2a0708; }
  .button.small { height: 36px; padding: 0 16px; font-size: 14px; border-radius: 9px; }
  .none { padding: 24px 20px; }

  @media (max-width: 900px) {
    .row.header { display: none; }
    .row { grid-template-columns: 1fr auto; padding: 14px 16px; gap: 8px 12px; }
    .row > :nth-child(2), .row > :nth-child(3), .row > :nth-child(5) { display: none; }
    .status { grid-column: 1; }
    .actions { grid-row: 1 / span 2; grid-column: 2; }
  }
  .uninstall { display: flex; gap: 10px; align-items: flex-start; margin: 4px 0 8px; cursor: pointer; }
  .uninstall input { margin-top: 4px; }
  .uninstall .sub { display: block; font-size: 13px; color: var(--text-3); }
</style>
