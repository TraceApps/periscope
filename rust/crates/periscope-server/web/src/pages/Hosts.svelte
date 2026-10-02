<!-- Saved hosts: machines to open a terminal to from the browser. The server
     makes the SSH connection; the password or key is typed each time and never
     kept. -->
<script>
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import Icon from '../lib/Icon.svelte';
  import DisplayOptions from '../lib/DisplayOptions.svelte';

  let { user, onOpen, query = '' } = $props();
  let hosts = $state(null);
  let folders = $state([]);
  let sharingFolder = $state(null);
  let enabled = $state(true);
  let error = $state('');
  let editing = $state(null);
  let busy = $state(false);
  let people = $state([]);
  const defaults = { ssh: 22, vnc: 5900, rdp: 3389 };

  async function load() {
    try {
      const r = await api('GET', '/hosts');
      hosts = r.hosts;
      folders = r.folders ?? [];
      enabled = r.enabled;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  const blank = () => ({ id: null, label: '', protocol: 'ssh', address: '', port: 22, username: '', group: '', auth: 'auto', options: {}, mine: true, shared: false, shared_with: [] });

  // The hosts by folder: yours (named folders, then loose ones), then those
  // others shared with you, each under who shared it.
  // The Computers page's search box narrows these too: plain words match
  // name, address, user, folder and kind (a word like tag: only applies to computers).
  const words = $derived(query.toLowerCase().split(/\s+/).filter((w) => w && !w.includes(':')));
  const visible = $derived(
    (hosts ?? []).filter((h) => {
      const hay = `${h.label} ${h.address} ${h.username ?? ''} ${h.group ?? ''} ${h.protocol}`.toLowerCase();
      return words.every((w) => hay.includes(w));
    }),
  );
  const sections = $derived.by(() => {
    const out = [];
    const mine = visible.filter((h) => h.mine);
    for (const name of [...new Set(mine.map((h) => h.group).filter(Boolean))].sort((a, b) => a.localeCompare(b))) {
      out.push({ key: `m:${name}`, title: name, folder: name, hosts: mine.filter((h) => h.group === name) });
    }
    const loose = mine.filter((h) => !h.group);
    if (loose.length) out.push({ key: 'm:', title: out.length ? 'No Folder' : '', folder: null, hosts: loose });
    const theirs = new Map();
    for (const h of visible.filter((x) => !x.mine)) {
      const k = `${h.owner}\u0000${h.group}`;
      if (!theirs.has(k)) theirs.set(k, { key: `t:${k}`, title: `${h.group || 'Shared'} (from ${h.owner})`, folder: null, hosts: [] });
      theirs.get(k).hosts.push(h);
    }
    return [...out, ...theirs.values()];
  });
  const folderOf = (name) => folders.find((f) => f.name === name) ?? { name, shared: false, shared_with: [] };

  async function saveFolderShares(close) {
    busy = true;
    try {
      await api('PUT', '/hosts-folders/share', { name: sharingFolder.name, everyone: sharingFolder.shared, users: sharingFolder.shared_with });
      close();
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }
  async function shareFolder(name) {
    sharingFolder = { ...folderOf(name), shared_with: [...folderOf(name).shared_with] };
    try {
      people = (await api('GET', '/people/directory')).people;
    } catch {
      people = [];
    }
  }

  async function edit(h) {
    editing = { ...h, shared_with: [...(h.shared_with ?? [])] };
    try {
      people = (await api('GET', '/people/directory')).people;
    } catch {
      people = [];
    }
  }

  function protocolChanged() {
    // The port follows the protocol while it's still one of the usual ones.
    if (Object.values(defaults).includes(Number(editing.port))) editing.port = defaults[editing.protocol];
  }

  async function save(close) {
    busy = true;
    error = '';
    try {
      const body = { label: editing.label, protocol: editing.protocol, address: editing.address, port: Number(editing.port) || defaults[editing.protocol], username: editing.username, group: editing.group ?? '', auth: editing.protocol === 'rdp' ? (editing.auth || 'auto') : 'auto', options: editing.protocol === 'ssh' ? {} : (editing.options ?? {}) };
      let hostId = editing.id;
      if (hostId) await api('PUT', `/hosts/${hostId}`, body);
      else hostId = (await api('POST', '/hosts', body)).id;
      if (editing.mine) await api('PUT', `/hosts/${hostId}/shares`, { everyone: editing.shared, users: editing.shared_with });
      close();
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function remove(h) {
    try {
      await api('DELETE', `/hosts/${h.id}`);
      await load();
    } catch (e) {
      error = e.message;
    }
  }
</script>

<header class="head">
  <div>
    <h2>Saved Hosts</h2>
    <p class="muted">Machines you open from the browser as a terminal or a desktop, with no agent on them. The server makes the connection, so it has to be able to reach each address. Passwords and keys are typed each time and never kept.</p>
  </div>
  {#if enabled}<button class="button" type="button" onclick={() => { editing = blank(); edit(blank()); }}><Icon name="plus" size={18} />Add Host</button>{/if}
</header>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if !enabled}
  <p class="notice">The web terminal is off.{user.role === 'admin' ? ' Turn it on in Settings, under Security.' : ' An admin can turn it on.'}</p>
{:else if hosts && !hosts.length}
  <p class="empty-note muted">No saved hosts yet. Add a machine you sign in to over SSH, or open as a VNC or RDP desktop, and it's one click away here.</p>
{:else if hosts && !visible.length}
  <p class="empty-note muted">No saved hosts match.</p>
{:else if hosts}
  {#each sections as sec (sec.key)}
    {#if sec.title}
      <div class="folder">
        <h2>{sec.title}</h2>
        {#if sec.folder}
          <button class="button small" type="button" onclick={() => shareFolder(sec.folder)}>
            {folderOf(sec.folder).shared ? 'Shared With Everyone' : folderOf(sec.folder).shared_with.length ? `Shared With ${folderOf(sec.folder).shared_with.length}` : 'Share Folder'}
          </button>
        {/if}
      </div>
    {/if}
  <ul class="list">
    {#each sec.hosts as h (h.id)}
      <li>
        <span class="stack">
          <b>{h.label} <span class="tag">{h.protocol.toUpperCase()}</span>{#if !h.mine}<span class="tag shared">Shared by {h.owner}</span>{:else if h.shared || h.shared_with?.length}<span class="tag shared">Shared</span>{/if}</b>
          <span class="muted small">{h.username ? `${h.username}@` : ''}{h.address}{h.port !== defaults[h.protocol] ? `:${h.port}` : ''}</span>
        </span>
        <span class="acts">
          <button class="button primary small" type="button" onclick={() => onOpen(h)}>{h.protocol === 'ssh' ? 'Open Terminal' : 'Open Desktop'}</button>
          {#if h.mine}
            <button class="button small" type="button" onclick={() => edit(h)}>Edit</button>
            <button class="button small" type="button" onclick={() => remove(h)}>Remove</button>
          {/if}
        </span>
      </li>
    {/each}
  </ul>
  {/each}
{/if}

{#if editing}
  <Modal title={editing.id ? 'Edit Host' : 'Add Host'} onClose={() => (editing = null)}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); save(close); }}>
        <div class="field"><label for="h-label">Name</label><input id="h-label" bind:value={editing.label} maxlength="60" required></div>
        <div class="field"><label for="h-protocol">Open As</label>
          <select id="h-protocol" bind:value={editing.protocol} onchange={protocolChanged}>
            <option value="ssh">SSH terminal</option><option value="vnc">VNC desktop</option><option value="rdp">RDP desktop (Windows)</option>
          </select></div>
        <div class="field"><label for="h-folder">Folder (Optional)</label>
          <input id="h-folder" list="h-folders" bind:value={editing.group} maxlength="60" placeholder="Lab, Home, Clients…">
          <datalist id="h-folders">{#each [...new Set((hosts ?? []).filter((x) => x.mine && x.group).map((x) => x.group))] as g (g)}<option value={g}></option>{/each}</datalist></div>
        <div class="field"><label for="h-address">Address</label><input id="h-address" bind:value={editing.address} placeholder="server.example.com or 192.168.1.20" autocapitalize="off" required>
          <span class="field-hint">The server connects from where it runs, so use an address it can reach, not only one your browser can.</span></div>
        {#if editing.protocol === 'rdp'}
          <div class="field"><label for="h-auth">Sign-In Security</label>
            <select id="h-auth" bind:value={editing.auth}>
              <option value="auto">Automatic</option>
              <option value="tls">TLS only (KDE and many Linux hosts)</option>
              <option value="nla">NLA / CredSSP (most Windows hosts)</option>
            </select>
            <span class="field-hint">Leave it on Automatic unless the host refuses. KDE's remote desktop needs TLS only; most Windows machines need NLA.</span></div>
        {/if}
        {#if editing.protocol !== 'ssh'}
          <DisplayOptions bind:value={editing.options} rdp={editing.protocol === 'rdp'} />
        {/if}
        <div class="two">
          <div class="field"><label for="h-port">Port</label><input id="h-port" type="number" min="1" max="65535" bind:value={editing.port}></div>
          <div class="field"><label for="h-user">User (Optional)</label><input id="h-user" bind:value={editing.username} autocapitalize="off" maxlength="64"></div>
        </div>
        {#if editing.mine}
          <fieldset class="share">
            <legend>Share With</legend>
            <label class="check"><input type="checkbox" bind:checked={editing.shared}> Everyone on this server</label>
            {#if !editing.shared}
              {#each people.filter((p) => p.id !== user.id) as p (p.id)}
                <label class="check"><input type="checkbox" checked={editing.shared_with.includes(p.id)}
                  onchange={(e) => (editing.shared_with = e.currentTarget.checked ? [...editing.shared_with, p.id] : editing.shared_with.filter((x) => x !== p.id))}> {p.name}</label>
              {/each}
            {/if}
            <span class="muted small">People you share a host with can open it; each types their own password.</span>
          </fieldset>
        {/if}
        <div class="end">
          <button class="button" type="button" onclick={close}>Cancel</button>
          <button class="button primary" disabled={busy}>Save</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if sharingFolder}
  <Modal title={`Share ${sharingFolder.name}`} onClose={() => (sharingFolder = null)}>
    {#snippet children(close)}
      <p class="muted">Everyone you share this folder with can open every host in it, including ones you add later, with their own password.</p>
      <fieldset class="share">
        <legend>Share With</legend>
        <label class="check"><input type="checkbox" bind:checked={sharingFolder.shared}> Everyone on this server</label>
        {#if !sharingFolder.shared}
          {#each people.filter((p) => p.id !== user.id) as p (p.id)}
            <label class="check"><input type="checkbox" checked={sharingFolder.shared_with.includes(p.id)}
              onchange={(e) => (sharingFolder.shared_with = e.currentTarget.checked ? [...sharingFolder.shared_with, p.id] : sharingFolder.shared_with.filter((x) => x !== p.id))}> {p.name}</label>
          {/each}
        {/if}
      </fieldset>
      <div class="end">
        <button class="button" type="button" onclick={close}>Cancel</button>
        <button class="button primary" disabled={busy} onclick={() => saveFolderShares(close)}>Save</button>
      </div>
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; flex-wrap: wrap; margin-bottom: 20px; }
  .head { margin-top: 40px; }
  h2 { margin: 0 0 4px; font-size: 20px; }
  .head p { margin: 0; max-width: 60ch; }
  .empty-note { margin: 0; padding: 18px; border: 1px dashed var(--border-strong); border-radius: 14px; }
  .notice { padding: 14px 16px; border: 1px solid var(--border); border-radius: var(--radius); background: var(--surface); }
  .folder { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin: 22px 0 8px; }
  .folder h2 { margin: 0; font-size: 15px; }
  .list { margin: 0 0 6px; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 18px; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .list li:last-child { border-bottom: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .acts { display: flex; gap: 8px; flex-wrap: wrap; }
  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field select { height: 44px; padding: 0 12px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .tag { margin-left: 8px; padding: 1px 7px; border-radius: 999px; border: 1px solid var(--border-strong); font-size: 11px; font-weight: 600; color: var(--text-3); letter-spacing: 0.3px; }
  .tag.shared { color: var(--accent); border-color: var(--accent); }
  .share { border: 1px solid var(--border); border-radius: var(--radius); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; max-height: 190px; overflow: auto; }
  .share legend { font-size: 13px; font-weight: 600; padding: 0 6px; }
  .check { display: flex; gap: 8px; align-items: center; font-size: 14px; font-weight: 400; }
  .field input { height: 44px; padding: 0 12px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .two { display: grid; grid-template-columns: 110px 1fr; gap: 12px; }
  .end { display: flex; justify-content: flex-end; gap: 8px; }
  .field-hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
</style>
