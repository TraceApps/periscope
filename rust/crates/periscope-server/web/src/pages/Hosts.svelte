<!-- Saved hosts: machines to open a terminal to from the browser. The server
     makes the SSH connection; the password or key is typed each time and never
     kept. -->
<script>
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import Icon from '../lib/Icon.svelte';
  import DisplayOptions from '../lib/DisplayOptions.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';

  let { user, onOpen, query = '' } = $props();
  let hosts = $state(null);
  let folders = $state([]);
  let sharingFolder = $state(null);
  let enabled = $state(true);
  let error = $state('');
  let editing = $state(null);
  let deleting = $state(null);
  let busy = $state(false);
  let people = $state([]);
  let loadError = $state('');
  let waking = $state(null);
  // Waking through a router: its sign-in is typed once and kept only in this
  // tab's memory (never saved), so the next wake in this tab doesn't ask again.
  let routerLogin = $state(null);
  const typed = {};
  const defaults = { ssh: 22, vnc: 5900, rdp: 3389 };
  // The app's protocol glyphs (host_card.dart protocolIcon).
  const protocolIcons = { ssh: 'terminal', sftp: 'folder-copy', rdp: 'desktop', vnc: 'screen-share', agent: 'cast-connected' };
  const protocolNames = { ssh: 'SSH', sftp: 'SFTP', rdp: 'RDP', vnc: 'VNC', agent: 'Agent' };

  async function load() {
    try {
      const r = await api('GET', '/hosts');
      hosts = r.hosts;
      folders = r.folders ?? [];
      enabled = r.enabled;
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => { load(); });

  // Changes made in the app show up here without a reload: when this tab comes
  // back into view, and every minute while it's open and in view (never in a
  // hidden tab). Not while a host is being edited, which would pull it away.
  $effect(() => {
    const refresh = () => { if (document.visibilityState === 'visible' && !editing && !sharingFolder) load(); };
    const timer = setInterval(refresh, 60000);
    document.addEventListener('visibilitychange', refresh);
    return () => { clearInterval(timer); document.removeEventListener('visibilitychange', refresh); };
  });

  const blank = () => ({ id: null, label: '', protocol: 'ssh', address: '', port: 22, username: '', group: '', auth: 'auto', options: {}, mine: true, shared: false, shared_with: [] });

  // The hosts by group: yours (named groups, then loose ones), then those
  // others shared with you, each under who shared it.
  // The Computers page's search box narrows these too: plain words match
  // name, address, username, group and protocol (a word like tag: only applies to computers).
  const words = $derived(query.toLowerCase().split(/\s+/).filter((w) => w && !w.includes(':')));
  const visible = $derived(
    (hosts ?? []).filter((h) => {
      const hay = `${h.label} ${h.address} ${h.username ?? ''} ${h.group ?? ''} ${h.protocol} ${(h.options?.tags ?? []).join(' ')} ${h.options?.notes ?? ''}`.toLowerCase();
      return words.every((w) => hay.includes(w));
    }),
  );
  // Favorite hosts stay at the top of their group, as in the app.
  const starred = (list) => [...list].sort((a, b) => Number(b.options?.favorite === true) - Number(a.options?.favorite === true));
  const sections = $derived.by(() => {
    const out = [];
    const mine = starred(visible.filter((h) => h.mine));
    for (const name of [...new Set(mine.map((h) => h.group).filter(Boolean))].sort((a, b) => a.localeCompare(b))) {
      out.push({ key: `m:${name}`, title: name, folder: name, hosts: mine.filter((h) => h.group === name) });
    }
    const loose = mine.filter((h) => !h.group);
    if (loose.length) out.push({ key: 'm:', title: out.length ? 'No Group' : '', folder: null, hosts: loose });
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
    error = '';
    sharingFolder = { ...folderOf(name), shared_with: [...folderOf(name).shared_with] };
    try {
      people = (await api('GET', '/people/directory')).people;
    } catch {
      people = [];
    }
  }

  async function edit(h) {
    error = '';
    editing = { ...h, options: { ...(h.options ?? {}) }, tagText: (h.options?.tags ?? []).join(', '), shared_with: [...(h.shared_with ?? [])] };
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

  // The MAC address in the one spelling the app keeps, or null if it isn't one.
  const macOf = (text) => {
    const hex = (text ?? '').replace(/[^0-9a-f]/gi, '').toLowerCase();
    return hex.length === 12 ? hex.match(/../g).join(':') : null;
  };
  // What's saved with the host: the picture and connection choices for a
  // desktop (an SSH host has none), and the wake address, favorite, notes, tags.
  const DESKTOP_ONLY = ['quality', 'size', 'scale', 'layout', 'wallpaper', 'animations', 'visual_styles', 'font_smoothing', 'gateway', 'gateway_user', 'sound', 'drive', 'view_only'];
  function cleanOptions() {
    const o = { ...(editing.options ?? {}) };
    if (editing.protocol === 'ssh') for (const k of DESKTOP_ONLY) delete o[k];
    if (editing.mine === false) return o;
    const mac = macOf(editing.options?.mac);
    if (mac) o.mac = mac; else { delete o.mac; delete o.wake_via; }
    if (o.favorite !== true) delete o.favorite;
    if (!(o.notes ?? '').trim()) delete o.notes; else o.notes = o.notes.trim().slice(0, 1000);
    const tags = [...new Set((editing.tagText ?? '').split(',').map((t) => t.trim().slice(0, 40)).filter(Boolean))].slice(0, 20);
    if (tags.length) o.tags = tags; else delete o.tags;
    return o;
  }

  // The SSH host a host is woken through (the same setting the app has), if any.
  const wakeHost = (h) => (h.options?.wake_via ? (hosts ?? []).find((x) => x.client === h.options.wake_via && x.mine) : null);

  async function wake(h) {
    const via = wakeHost(h);
    if (h.options?.wake_via && !via) {
      toast(`The host ${h.label} is woken through isn't there any more. Change Wake Through in Edit.`, { error: true });
      return;
    }
    if (via && !typed[via.client]) {
      routerLogin = { host: h, via, username: via.username ?? '', method: 'password', password: '', key: '', passphrase: '', ask: null, error: '', busy: false };
      return;
    }
    await sendWake(h, via, via ? typed[via.client] : null);
  }

  // Sends it; true once the host was told (or false with the reason shown).
  async function sendWake(h, via, creds, trust = null) {
    waking = h.id;
    try {
      const r = await api('POST', `/hosts/${h.id}/wake`, via ? { ...creds, trust } : undefined);
      if (r.ask === 'hostkey') {
        waking = null;
        return { ask: r };
      }
      if (r.ask) {
        waking = null;
        delete typed[via?.client];
        return { error: 'Sign in to wake it.' };
      }
      if (via) typed[via.client] = creds;
      const where = r.via ? ` through ${r.via}${r.on?.length ? ` (${r.on.join(', ')})` : ''}` : r.relayed ? ` through ${r.through?.length ? r.through.join(', ') : 'a computer on its network'}` : '';
      toast(`Wake sent to ${h.label}${where}. It can take a minute to come up.`);
      waking = null;
      return { ok: true };
    } catch (e) {
      waking = null;
      if (via && e.status === 502 && /sign in/i.test(e.message)) delete typed[via.client];
      if (!routerLogin) toast(e.message, { error: true });
      return { error: e.message };
    }
  }

  async function submitLogin(trust = null) {
    const l = routerLogin;
    l.busy = true;
    l.error = '';
    const creds = { username: l.username, password: l.method === 'password' ? l.password : '', key: l.method === 'key' ? l.key : '', passphrase: l.method === 'key' ? l.passphrase : '' };
    const r = await sendWake(l.host, l.via, creds, trust);
    l.busy = false;
    if (r.ask) l.ask = r.ask;
    else if (r.error) l.error = r.error;
    else routerLogin = null;
  }

  // Quick Connect opens a machine without keeping it: the server holds it for an hour (out of
  // the lists and the app's hosts), enough to open it, reconnect, and trust its key.
  async function quickConnect(close) {
    const address = (editing.address ?? '').trim();
    if (!address) {
      error = 'Enter an address to connect to.';
      return;
    }
    if (editing.options?.mac && !macOf(editing.options.mac)) {
      error = 'Needs 12 hex digits.';
      return;
    }
    busy = true;
    error = '';
    try {
      const body = { label: (editing.label ?? '').trim() || address, protocol: editing.protocol, address, port: Number(editing.port) || defaults[editing.protocol], username: editing.username, group: '', auth: editing.protocol === 'rdp' ? (editing.auth || 'auto') : 'auto', options: cleanOptions(), temporary: true };
      const { id } = await api('POST', '/hosts', body);
      close();
      onOpen({ ...body, id, mine: true });
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function save(close) {
    if (editing.options?.mac && !macOf(editing.options.mac)) {
      error = 'Needs 12 hex digits.';
      return;
    }
    busy = true;
    error = '';
    try {
      const body = { label: editing.label, protocol: editing.protocol, address: editing.address, port: Number(editing.port) || defaults[editing.protocol], username: editing.username, group: editing.group ?? '', auth: editing.protocol === 'rdp' ? (editing.auth || 'auto') : 'auto', options: cleanOptions(), expected: editing.id ? editing.modified : undefined };
      let hostId = editing.id;
      if (hostId) await api('PUT', `/hosts/${hostId}`, body);
      else {
        hostId = (await api('POST', '/hosts', body)).id;
        // Saved: a retry after a later step fails changes this host, not a second one.
        editing.id = hostId;
      }
      // And its new edit time, so that retry isn't refused as stale against its own save.
      await load();
      editing.modified = hosts?.find((h) => h.id === hostId)?.modified;
      if (editing.mine) await api('PUT', `/hosts/${hostId}/shares`, { everyone: editing.shared, users: editing.shared_with });
      close();
      await load();
    } catch (e) {
      error = e.message;
      // Changed elsewhere meanwhile: the list shows the new copy.
      if (e.status === 409) await load();
    }
    busy = false;
  }

  const edited = (secs) => (secs ? new Date(secs * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' }) : '');

  async function remove(h, close) {
    busy = true;
    try {
      await api('DELETE', `/hosts/${h.id}`);
      close();
      toast(`${h.label} deleted.`);
      await load();
    } catch (e) {
      toast(e.message, { error: true });
      close();
    }
    busy = false;
  }

  // A favorite stays at the top of its group, here and in the app.
  let starring = $state(null);
  async function toggleFavorite(h) {
    starring = h.id;
    const options = { ...(h.options ?? {}) };
    if (options.favorite === true) delete options.favorite;
    else options.favorite = true;
    try {
      await api('PUT', `/hosts/${h.id}`, { label: h.label, protocol: h.protocol, address: h.address, port: h.port, username: h.username ?? '', group: h.group ?? '', auth: h.auth || 'auto', options, expected: h.modified });
      await load();
    } catch (e) {
      toast(e.message, { error: true });
      if (e.status === 409) await load();
    }
    starring = null;
  }
</script>

<header class="head">
  <div>
    <h2>Saved Hosts</h2>
    <p class="muted">Machines you open from the browser as a terminal or a desktop, with no agent on them. The server makes the connection, so it has to be able to reach each address. Passwords and keys are never saved: you type them to sign in.</p>
  </div>
  {#if enabled}<button class="button" type="button" onclick={() => edit(blank())}><Icon name="plus" size={18} />Add Host</button>{/if}
</header>

{#if error && !editing && !sharingFolder}<p class="error" role="alert">{error}</p>{/if}
{#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
{#if !enabled}
  <Empty compact icon="terminal" title="The Web Terminal Is Off">
    {user.role === 'admin' ? 'Turn it on in Settings > Features.' : 'An admin can turn it on.'}
  </Empty>
{:else if !hosts}
  {#if !loadError}<Spinner />{/if}
{:else if !hosts.length}
  <Empty compact icon="terminal" title="No Saved Hosts Yet">
    Add a machine you sign in to over SSH, or open as a VNC or RDP desktop, and it's one click away here.
    {#snippet action()}
      <button class="button" type="button" onclick={() => edit(blank())}><Icon name="plus" size={18} />Add Host</button>
    {/snippet}
  </Empty>
{:else if !visible.length}
  <Empty compact icon="search" title="No Hosts Match">Try other words, or clear the search.</Empty>
{:else}
  {#each sections as sec (sec.key)}
    {#if sec.title}
      <div class="folder">
        <h2>{sec.title}</h2>
        {#if sec.folder}
          <button class="button small" type="button" onclick={() => shareFolder(sec.folder)}><Icon name="share" size={16} />
            {folderOf(sec.folder).shared ? 'Shared With Everyone' : folderOf(sec.folder).shared_with.length ? `Shared With ${folderOf(sec.folder).shared_with.length}` : 'Share Group'}
          </button>
        {/if}
      </div>
    {/if}
  <ul class="list">
    {#each sec.hosts as h (h.id)}
      <li>
        <!-- As the app's host card: the protocol in an accent tile, and what
             the machine runs over its corner when that's known. -->
        <span class="proto" aria-hidden="true">
          <Icon name={protocolIcons[h.protocol] ?? 'terminal'} size={22} />
          {#if h.options?.os}<span class="os"><OsBadge id={h.options.os.id} kernel={h.options.os.kernel} size={20} /></span>{/if}
        </span>
        <span class="stack">
          <span class="title">
            {#if h.options?.favorite && !h.mine}<span class="star" title="Favorite"><Icon name="star" size={15} /><span class="visually-hidden">Favorite</span></span>{/if}
            <b>{h.label}</b>
            {#if !h.mine}<span class="tag-pill accent">Shared by {h.owner}</span>{:else if h.shared || h.shared_with?.length}<span class="tag-pill accent">Shared</span>{/if}
          </span>
          <span class="muted small">{protocolNames[h.protocol] ?? h.protocol.toUpperCase()}{h.options?.os?.name ? ` · ${h.options.os.name}` : ''} · {h.username ? `${h.username}@` : ''}{h.address}{h.port !== defaults[h.protocol] ? `:${h.port}` : ''}</span>
          {#if h.options?.tags?.length}<span class="chips">{#each h.options.tags as t (t)}<span class="tag-pill">{t}</span>{/each}</span>{/if}
          {#if h.options?.notes}<span class="muted small note-line">{h.options.notes}</span>{/if}
        </span>
        <span class="acts">
          {#if h.mine}
            <button class="icon" class:starred={h.options?.favorite === true} type="button" aria-pressed={h.options?.favorite === true}
              aria-label="Favorite {h.label}" title={h.options?.favorite ? 'Remove From Favorites' : 'Add to Favorites'}
              disabled={starring === h.id} onclick={() => toggleFavorite(h)}><Icon name={h.options?.favorite ? 'star' : 'star-outline'} size={18} /></button>
          {/if}
          {#if h.mine && h.options?.mac}
            <button class="button small" type="button" title="Wake It Over Its Network" disabled={waking === h.id} onclick={() => wake(h)}><Icon name="bolt" size={16} />{waking === h.id ? 'Waking…' : 'Wake'}</button>
          {/if}
          <button class="button primary small" type="button" onclick={() => onOpen(h)}><Icon name={protocolIcons[h.protocol] ?? 'terminal'} size={16} />{h.protocol === 'ssh' ? 'Open Terminal' : 'Open Desktop'}</button>
          {#if h.mine}
            <button class="button small" type="button" onclick={() => edit(h)}><Icon name="edit" size={16} />Edit</button>
            <button class="button small danger-text" type="button" onclick={() => (deleting = h)}><Icon name="trash" size={16} />Delete</button>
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
        <div class="field"><label for="h-label">Name</label><input id="h-label" bind:value={editing.label} maxlength="60" required>{#if !editing.id}<span class="field-hint">Quick Connect opens it without saving, so a name is only needed to save it.</span>{/if}</div>
        <div class="field"><label for="h-protocol">Protocol</label>
          <select id="h-protocol" bind:value={editing.protocol} onchange={protocolChanged}>
            <option value="ssh">SSH terminal</option><option value="vnc">VNC desktop</option><option value="rdp">RDP desktop (Windows)</option>
          </select></div>
        <div class="field"><label for="h-group">Group (Optional)</label>
          <input id="h-group" list="h-groups" bind:value={editing.group} maxlength="60" placeholder="Lab, Home, Clients…">
          <datalist id="h-groups">{#each [...new Set((hosts ?? []).filter((x) => x.mine && x.group).map((x) => x.group))] as g (g)}<option value={g}></option>{/each}</datalist></div>
        <div class="field"><label for="h-address">Address</label><input id="h-address" bind:value={editing.address} placeholder="server.example.com or 192.168.1.20" autocapitalize="off" required>
          <span class="field-hint">The server connects from where it runs, so use an address it can reach, not only one your browser can.</span></div>
        {#if editing.protocol === 'rdp'}
          <div class="field"><label for="h-auth">Authentication</label>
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
          <div class="field"><label for="h-user">Username (Optional)</label><input id="h-user" bind:value={editing.username} autocapitalize="off" maxlength="64"></div>
        </div>
        {#if editing.mine}
          <div class="field"><label for="h-mac">MAC Address</label>
            <input id="h-mac" value={editing.options.mac ?? ''} oninput={(e) => (editing.options = { ...editing.options, mac: e.currentTarget.value })} placeholder="aa:bb:cc:dd:ee:ff" autocapitalize="off" spellcheck="false" maxlength="17">
            <span class="field-hint">Enables Wake-on-LAN. Any separator works.</span></div>
          {#if editing.options.mac || editing.options.wake_via}
            <div class="field"><label for="h-wake-via">Wake Through</label>
              <select id="h-wake-via" value={editing.options.wake_via ?? ''} onchange={(e) => { const o = { ...editing.options }; if (e.currentTarget.value) o.wake_via = e.currentTarget.value; else delete o.wake_via; editing.options = o; }}>
                <option value="">Automatic (a Periscope agent computer on its network, or this server)</option>
                {#each (hosts ?? []).filter((x) => x.mine && x.protocol === 'ssh' && x.client && x.id !== editing.id) as x (x.id)}<option value={x.client}>{x.label}</option>{/each}
                {#if editing.options.wake_via && !(hosts ?? []).some((x) => x.client === editing.options.wake_via)}<option value={editing.options.wake_via}>A host that is no longer here</option>{/if}
              </select>
              <span class="field-hint">A router or another SSH host on its network wakes it (the same setting as in the app). You type that host's sign-in when you press Wake; it isn't saved.</span></div>
          {/if}
          <div class="field"><label for="h-tags">Tags (Optional)</label>
            <input id="h-tags" bind:value={editing.tagText} placeholder="lab, windows, nas" autocapitalize="off"></div>
          <div class="field"><label for="h-notes">Notes (Optional)</label>
            <textarea id="h-notes" rows="3" maxlength="1000" value={editing.options.notes ?? ''} oninput={(e) => (editing.options = { ...editing.options, notes: e.currentTarget.value })} placeholder="Living room PC, BIOS is F2"></textarea>
            <span class="field-hint">Never a place for passwords.</span></div>
          <label class="check"><input type="checkbox" checked={editing.options.favorite === true} onchange={(e) => (editing.options = { ...editing.options, favorite: e.currentTarget.checked })}> Add to Favorites (kept at the top of its group)</label>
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
        {#if editing.id && editing.modified}<span class="field-hint">Last edited {edited(editing.modified)}, here or in the app. If it changes elsewhere while this is open, saving is refused so nothing is overwritten.</span>{/if}
        {#if error}<p class="error" role="alert">{error}</p>{/if}
        <div class="end">
          <button class="button text" type="button" onclick={close}>Cancel</button>
          {#if !editing.id}<button class="button" type="button" disabled={busy} onclick={() => quickConnect(close)}>Quick Connect</button>{/if}
          <button class="button primary" disabled={busy}>Save</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if routerLogin}
  <Modal title={`Wake ${routerLogin.host.label}`} onClose={() => (routerLogin = null)}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); submitLogin(); }}>
        <p class="muted small">{routerLogin.via.label} wakes it from its own network. Sign in to it; this isn't saved.</p>
        {#if routerLogin.ask}
          <div class="warn" role="alert">
            <b>{routerLogin.ask.changed ? "This host's key has changed." : 'A new host key.'}</b>
            <span>{routerLogin.ask.changed ? 'It could be a reinstall, or someone in the way. Only trust it if you know why.' : 'This is the first time here. Check the fingerprint if you can.'}</span>
            <code>{routerLogin.ask.fingerprint}</code>
            <div class="end">
              <button class="button" type="button" onclick={() => (routerLogin.ask = null)}>Don't Trust</button>
              <button class="button primary" type="button" disabled={routerLogin.busy} onclick={() => submitLogin(routerLogin.ask.fingerprint)}>Trust and Wake</button>
            </div>
          </div>
        {/if}
        <div class="field"><label for="w-user">Username</label><input id="w-user" bind:value={routerLogin.username} autocapitalize="off" autocomplete="off" required></div>
        <div class="seg" role="group" aria-label="Sign in with">
          <button type="button" class:on={routerLogin.method === 'password'} aria-pressed={routerLogin.method === 'password'} onclick={() => (routerLogin.method = 'password')}>Password</button>
          <button type="button" class:on={routerLogin.method === 'key'} aria-pressed={routerLogin.method === 'key'} onclick={() => (routerLogin.method = 'key')}>Private Key</button>
        </div>
        {#if routerLogin.method === 'password'}
          <div class="field"><label for="w-pass">Password</label><PasswordInput id="w-pass" bind:value={routerLogin.password} autocomplete="off" /></div>
        {:else}
          <div class="field"><label for="w-key">Private Key</label><textarea id="w-key" rows="6" bind:value={routerLogin.key} placeholder="-----BEGIN OPENSSH PRIVATE KEY-----" spellcheck="false"></textarea></div>
          <div class="field"><label for="w-phrase">Passphrase (If It Has One)</label><PasswordInput id="w-phrase" bind:value={routerLogin.passphrase} autocomplete="off" /></div>
        {/if}
        {#if routerLogin.error}<p class="error" role="alert">{routerLogin.error}</p>{/if}
        <div class="end">
          <button class="button text" type="button" onclick={close}>Cancel</button>
          <button class="button primary" disabled={routerLogin.busy}>{routerLogin.busy ? 'Waking…' : 'Wake'}</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if deleting}
  <Modal title="Delete Host?" onClose={() => (deleting = null)}>
    {#snippet children()}
      <p class="muted">Delete {deleting.label}? It is removed from the app too.</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => remove(deleting, close)}>Delete</button>
    {/snippet}
  </Modal>
{/if}

{#if sharingFolder}
  <Modal title={`Share ${sharingFolder.name}`} onClose={() => (sharingFolder = null)}>
    {#snippet children(close)}
      <p class="muted">Everyone you share this group with can open every host in it, including ones you add later, with their own password.</p>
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
      {#if error}<p class="error" role="alert">{error}</p>{/if}
      <div class="end">
        <button class="button text" type="button" onclick={close}>Cancel</button>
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
  .folder { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin: 22px 0 8px; }
  .folder h2 { margin: 0; font-size: 15px; }
  .list { margin: 0 0 6px; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--surface); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px 14px; padding: 14px 18px; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  /* host_card.dart's _ProtocolTile: 44px, accent on accent-muted, radius 10. */
  .proto { position: relative; display: inline-flex; align-items: center; justify-content: center; flex: none; width: 44px; height: 44px;
    border-radius: var(--radius); background: var(--accent-muted); color: var(--accent); }
  .proto .os { position: absolute; right: -6px; bottom: -6px; display: inline-flex; }
  .title { display: flex; align-items: center; gap: 6px 8px; flex-wrap: wrap; min-width: 0; }
  .title b { overflow-wrap: anywhere; }
  .list li:last-child { border-bottom: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .acts { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .star { display: inline-flex; color: var(--asleep); }
  .chips { display: flex; gap: 4px; flex-wrap: wrap; margin-top: 3px; }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: 8px; border: 0; border-radius: var(--radius-sm);
    background: transparent; color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .icon.starred { color: var(--asleep); }
  .note-line { max-width: 60ch; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .list li > .stack { flex: 1; }
  .share { border: 1px solid var(--border); border-radius: var(--radius); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; max-height: 190px; overflow: auto; }
  .share legend { font-size: 13px; font-weight: 600; padding: 0 6px; }
  .check { display: flex; gap: 8px; align-items: center; font-size: 14px; font-weight: 400; }
  .two { display: grid; grid-template-columns: 110px 1fr; gap: 12px; }
  .end { display: flex; justify-content: flex-end; gap: 8px; }
  .seg { display: inline-flex; border: 1px solid var(--border-strong); border-radius: 10px; overflow: hidden; align-self: flex-start; }
  .seg button { padding: 8px 14px; border: 0; background: transparent; color: var(--text-2); font: inherit; cursor: pointer; }
  .seg button.on { background: var(--accent-soft, var(--high)); color: var(--accent); font-weight: 600; }
  .warn { display: flex; flex-direction: column; gap: 8px; padding: 14px; border: 1px solid var(--asleep, #c80); border-radius: var(--radius); }
  .warn code { font-size: 12.5px; overflow-wrap: anywhere; }
  .field-hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
</style>
