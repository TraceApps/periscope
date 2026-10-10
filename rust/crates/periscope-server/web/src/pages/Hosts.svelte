<!-- Saved hosts: machines to open a terminal to from the browser. The server
     makes the SSH connection; the password or key is typed each time and never
     kept. -->
<script>
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';
  import Icon from '../lib/Icon.svelte';
  import DisplayOptions from '../lib/DisplayOptions.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import { isUp } from '../lib/wake.js';
  import { handoff, goTo, loadRouters, saveRouters, routerAddressNear, ROUTER_NOTE } from '../lib/wake-routers.js';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import MenuButton from '../lib/MenuButton.svelte';
  import HostImport from '../lib/HostImport.svelte';
  import { exportHosts } from '../lib/host-import.js';
  import { has, matchesHost, showsHost, parse, tagToken, toggle } from '../lib/filter.js';
  import { notForShortcuts } from '../lib/shortcuts.js';

  // query: the Computers page's search, which tag pills here change too.
  // onTags: the tags on this person's hosts, for the page's tag chips.
  // onOpen(host, view): open it; view 'files' for an SSH host's files.
  let { user, onOpen, query = $bindable(''), show = 'all', onTags = () => {} } = $props();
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
  // A wake under way (see WakeFlow): { host, mode }.
  let flow = $state(null);
  // Whether each host's service answers the server (by id), as the app's
  // status dots; and the hosts being watched after a wake.
  let reach = $state({});
  let watching = $state({});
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
      if (r.enabled) probeAll();
      if (r.enabled) fromAccount();
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => { load(); });

  // Sent here from Account > Wake Routers: a new router to add, in this form
  // filled in as the app does (a guess at its address, port 22, admin), or a
  // router's host to edit. Either way the form goes back there when it's done.
  let backTo = $state(null);
  let routerForm = $state(false);
  function fromAccount() {
    const add = handoff.add;
    const editId = handoff.edit;
    handoff.add = handoff.edit = null;
    if (add) {
      backTo = '/account';
      routerForm = true;
      edit({ ...blank(), label: 'Router', address: routerAddressNear(add.near), port: 22, username: 'admin', options: { notes: ROUTER_NOTE } });
    } else if (editId) {
      const h = hosts?.find((x) => x.id === editId && x.mine);
      if (h) {
        backTo = '/account';
        edit(h);
      }
    }
  }
  function closeEdit() {
    editing = null;
    routerForm = false;
    if (backTo) {
      const to = backTo;
      backTo = null;
      goTo(to);
    }
  }

  async function probeAll() {
    try {
      reach = { ...(await api('GET', '/hosts-reachable')) };
    } catch {
      // The dots stay as they were.
    }
  }

  // Changes made in the app show up here without a reload: when this tab comes
  // back into view, and every minute while it's open and in view (never in a
  // hidden tab). Not while a host is being edited, which would pull it away.
  $effect(() => {
    const refresh = () => { if (document.visibilityState === 'visible' && !editing && !sharingFolder && !renamingGroup && !importing) load(); };
    const timer = setInterval(refresh, 60000);
    document.addEventListener('visibilitychange', refresh);
    return () => { clearInterval(timer); document.removeEventListener('visibilitychange', refresh); };
  });

  const blank = () => ({ id: null, label: '', protocol: 'ssh', address: '', port: 22, username: '', group: '', auth: 'auto', options: {}, mine: true, shared: false, shared_with: [] });

  // The order within each group, as the app's Sort: Recently Used, Name,
  // Online First or Order Added (favorites first whichever it is). This
  // browser's choice, kept.
  const SORTS = [['recent', 'Recently Used'], ['name', 'Name'], ['status', 'Online First'], ['added', 'Order Added']];
  const remembered = (k, fallback) => { try { return localStorage.getItem(k) ?? fallback; } catch { return fallback; } };
  const remember = (k, v) => { try { localStorage.setItem(k, v); } catch { /* private window */ } };
  let sort = $state(SORTS.some(([k]) => k === remembered('periscope-host-sort', '')) ? remembered('periscope-host-sort', '') : 'recent');
  function setSort(v) {
    sort = v;
    remember('periscope-host-sort', v);
  }
  const rank = { online: 0, asleep: 1, unknown: 2, offline: 3 };
  function sorted(list) {
    const by = {
      name: (a, b) => a.label.localeCompare(b.label, undefined, { sensitivity: 'base' }),
      recent: (a, b) => (b.last_used ?? -1) - (a.last_used ?? -1),
      status: (a, b) => rank[statusOf(a)] - rank[statusOf(b)],
      added: () => 0,
    }[sort];
    return [...list].sort((a, b) => Number(b.options?.favorite === true) - Number(a.options?.favorite === true) || by(a, b) || a.id - b.id);
  }

  // Groups folded away, by section, as the app keeps them (this browser's).
  let collapsed = $state(new Set((() => { try { return JSON.parse(remembered('periscope-host-groups-collapsed', '[]')); } catch { return []; } })()));
  function setCollapsed(key, shut) {
    const next = new Set(collapsed);
    if (shut) next.add(key); else next.delete(key);
    collapsed = next;
    remember('periscope-host-groups-collapsed', JSON.stringify([...next]));
  }

  // The hosts by group: yours (named groups, then the rest), then those
  // others shared with you, each under who shared it. The Computers page's
  // search box narrows these too: words match name, address, username,
  // group, protocol, tags and notes; tag:, group:, os:, owner: and status:
  // narrow them as they do the computers.
  const parsed = $derived(parse(query));
  const searching = $derived(query.trim() !== '');
  const visible = $derived((hosts ?? []).filter((h) => showsHost(show, statusOf(h)) && matchesHost(h, parsed, statusOf(h))));
  const sections = $derived.by(() => {
    const out = [];
    const mine = sorted(visible.filter((h) => h.mine));
    for (const name of [...new Set(mine.map((h) => h.group).filter(Boolean))].sort((a, b) => a.localeCompare(b))) {
      out.push({ key: `m:${name}`, title: name, folder: name, hosts: mine.filter((h) => h.group === name) });
    }
    const loose = mine.filter((h) => !h.group);
    if (loose.length) out.push({ key: 'm:', title: out.length ? 'Other Hosts' : '', folder: null, hosts: loose });
    const theirs = new Map();
    for (const h of sorted(visible.filter((x) => !x.mine))) {
      const k = `${h.owner}\u0000${h.group}`;
      if (!theirs.has(k)) theirs.set(k, { key: `t:${k}`, title: `${h.group || 'Shared'} (from ${h.owner})`, folder: null, hosts: [] });
      theirs.get(k).hosts.push(h);
    }
    return [...out, ...theirs.values()];
  });
  // A search shows every match, folded group or not.
  const shut = (sec) => !!sec.title && !searching && collapsed.has(sec.key);
  // The tags on your hosts, for the page's chips.
  $effect(() => { onTags([...new Set((hosts ?? []).filter((h) => h.mine).flatMap((h) => h.options?.tags ?? []))].sort((a, b) => a.localeCompare(b))); });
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
    forgetting = false;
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

  const statusOf = (h) => (reach[h.id] === undefined ? 'unknown' : reach[h.id] ? 'online' : h.options?.mac ? 'asleep' : 'offline');

  function wake(h) {
    flow = { host: h, mode: 'wake' };
  }

  // Opening a host that is asleep offers to wake it first, as the app does.
  // [view]: 'files' for an SSH host's files rather than its terminal.
  async function open(h, view) {
    if (h.mine && h.options?.mac && reach[h.id] !== true) {
      const up = await isUp(h);
      reach = { ...reach, [h.id]: up };
      if (!up) {
        flow = { host: h, mode: 'connect', view };
        return;
      }
    }
    onOpen(h, view);
  }

  // A plain Wake's dialog: Connect once it's up; closed while it still
  // waits, the list watches on. Wake and Connect: connect once it's up.
  function flowDone(result) {
    const { host: h, view } = flow;
    flow = null;
    if (result === 'waiting') watch(h);
    else if (result === 'awake') reach = { ...reach, [h.id]: true };
    else if (result === 'up' || result === 'anyway' || result === 'connect') {
      if (result !== 'anyway') reach = { ...reach, [h.id]: true };
      onOpen(h, view);
    }
  }

  // After a wake whose dialog was closed early, checks on the host every couple of seconds until it answers
  // (then says so, with Connect) or a minute and a half goes by (then says it
  // hasn't, with Wake Again): so it's never a guess whether the wake worked.
  async function watch(h) {
    if (watching[h.id]) return;
    watching = { ...watching, [h.id]: true };
    const until = Date.now() + 90_000;
    let up = false;
    while (Date.now() < until) {
      await new Promise((ok) => setTimeout(ok, 2000));
      up = await isUp(h);
      reach = { ...reach, [h.id]: up };
      if (up) break;
    }
    const { [h.id]: _, ...rest } = watching;
    watching = rest;
    if (up) toast(`${h.label} is awake`, { action: { label: 'Connect', run: () => onOpen(h) } });
    else toast(`${h.label} hasn't answered yet. It may still be starting, or the wake didn't reach it.`, { ms: 10000, action: { label: 'Wake Again', run: () => wake(h) } });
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
      // A new router: last in the list, its networks read once back on Account.
      const client = routerForm && editing.protocol === 'ssh' ? hosts?.find((h) => h.id === hostId)?.client : null;
      if (client) {
        const list = await loadRouters();
        await saveRouters([...list.filter((r) => r.id !== client), { id: client, networks: [] }]);
        handoff.detect = client;
        routerForm = false;
      }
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

  // A copy of one of your hosts, as the app's Duplicate: the same machine and
  // choices under "{name} Copy", not a favorite, not shared, never opened.
  async function duplicate(h) {
    const options = { ...(h.options ?? {}) };
    delete options.favorite;
    try {
      const label = [...`${h.label} Copy`].slice(0, 60).join('');
      const { id } = await api('POST', '/hosts', { label, protocol: h.protocol, address: h.address, port: h.port, username: h.username ?? '', group: h.group ?? '', auth: h.auth || 'auto', options });
      await load();
      const copy = hosts?.find((x) => x.id === id);
      toast(`Duplicated as ${label}.`, copy ? { action: { label: 'Edit', run: () => edit(copy) } } : {});
    } catch (e) {
      toast(e.message, { error: true });
    }
  }

  // Rename Group, and Ungroup Hosts (a rename to no group), as the app's.
  let renamingGroup = $state(null);
  async function renameGroup(from, to, close) {
    busy = true;
    error = '';
    try {
      await api('PUT', '/hosts-folders/rename', { from, to });
      // A folded group stays folded under its new name.
      if (collapsed.has(`m:${from}`)) { setCollapsed(`m:${from}`, false); if (to) setCollapsed(`m:${to}`, true); }
      close?.();
      toast(to ? `Renamed ${from} to ${to}.` : `The hosts in ${from} are ungrouped.`);
      await load();
    } catch (e) {
      if (close) error = e.message;
      else toast(e.message, { error: true });
    }
    busy = false;
  }

  // The key (or certificate) trusted for the host being edited, forgotten so
  // the next connection shows it and asks again, as the app's Trusted Servers.
  let forgetting = $state(false);
  async function forgetKey() {
    busy = true;
    try {
      await api('DELETE', `/hosts/${editing.id}/key`);
      editing.trusted = false;
      editing.fingerprint = null;
      forgetting = false;
      toast(`Forgot the key trusted for ${editing.label}. The next connection asks again.`);
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }
  // A certificate's hex fingerprint in pairs, as the app shows it.
  const fingerprintText = (fp) => (/^[0-9a-f]+$/i.test(fp ?? '') && fp.length % 2 === 0 ? fp.toUpperCase().match(/../g).join(':') : (fp ?? ''));

  // Your hosts as a file (no passwords or keys: the server has none).
  function exportAll() {
    const mine = (hosts ?? []).filter((h) => h.mine);
    if (!mine.length) return toast('No hosts of yours to export yet.');
    const url = URL.createObjectURL(new Blob([exportHosts(mine)], { type: 'application/json' }));
    const a = Object.assign(document.createElement('a'), { href: url, download: `periscope-hosts-${new Date().toISOString().slice(0, 10)}.json` });
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
    toast(`Exported ${mine.length} host${mine.length === 1 ? '' : 's'}.`);
  }
  let importing = $state(false);

  // N adds a host (the app's Ctrl+N), when nothing else has the keys.
  $effect(() => {
    if (!enabled || !hosts) return;
    const key = (e) => {
      if (e.key !== 'n' && e.key !== 'N') return;
      if (e.shiftKey || notForShortcuts(e) || editing) return;
      e.preventDefault();
      edit(blank());
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  });
</script>

<header class="head">
  <div>
    <h2>Saved Hosts</h2>
    <p class="muted">Machines you open from the browser as a terminal or a desktop, with no agent on them. The server makes the connection, so it has to be able to reach each address. Passwords and keys are never saved: you type them to sign in.</p>
  </div>
  {#if enabled}
    <div class="head-actions">
      {#if hosts?.length}
        <label class="sort" title="Sort">
          <Icon name="sort" size={18} /><span class="visually-hidden">Sort</span>
          <select value={sort} onchange={(e) => setSort(e.currentTarget.value)}>
            {#each SORTS as [k, label] (k)}<option value={k}>{label}</option>{/each}
          </select>
        </label>
      {/if}
      <button class="button" type="button" title="Add Host (N)" aria-keyshortcuts="N" onclick={() => edit(blank())}><Icon name="plus" size={18} />Add Host</button>
      <MenuButton label="More Host Actions" icon="more" items={[
        { label: 'Import Hosts', icon: 'upload-file', run: () => (importing = true) },
        { label: 'Export Hosts', icon: 'download', run: exportAll },
      ]} />
    </div>
  {/if}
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
  <Empty compact icon="search" title="No Hosts Match">{searching ? 'Try other words, or clear the search.' : 'Try showing them all.'}</Empty>
{:else}
  {#each sections as sec (sec.key)}
    {#if sec.title}
      <!-- As the app's group heading: folds away on a click, its count, and
           (for your own) Rename, Ungroup and Share behind the "…". -->
      <div class="folder">
        <h2>
          <button class="fold" type="button" aria-expanded={!shut(sec)} disabled={searching}
            title={searching ? undefined : shut(sec) ? `Show ${sec.title}` : `Hide ${sec.title}`} onclick={() => setCollapsed(sec.key, !shut(sec))}>
            <span class="chev" class:shut={shut(sec)}><Icon name="chevron-down" size={20} /></span>
            <span class="name">{sec.title}</span>
            <span class="count" aria-label="{sec.hosts.length} host{sec.hosts.length === 1 ? '' : 's'}">{sec.hosts.length}</span>
          </button>
        </h2>
        {#if sec.folder && (folderOf(sec.folder).shared || folderOf(sec.folder).shared_with.length)}
          <span class="tag-pill accent">{folderOf(sec.folder).shared ? 'Shared With Everyone' : `Shared With ${folderOf(sec.folder).shared_with.length}`}</span>
        {/if}
        <span class="rule" aria-hidden="true"></span>
        {#if sec.folder}
          <MenuButton label="{sec.folder} Group Actions" icon="more-horiz" items={[
            { label: 'Rename Group', icon: 'edit', run: () => { error = ''; renamingGroup = { from: sec.folder, to: sec.folder }; } },
            { label: 'Ungroup Hosts', icon: 'close', run: () => renameGroup(sec.folder, '') },
            { label: 'Share Group', icon: 'share', run: () => shareFolder(sec.folder) },
          ]} />
        {/if}
      </div>
    {/if}
  {#if !shut(sec)}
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
            <StatusDot status={statusOf(h)} pulse={!!watching[h.id]} />
            {#if h.options?.favorite && !h.mine}<span class="star" title="Favorite"><Icon name="star" size={15} /><span class="visually-hidden">Favorite</span></span>{/if}
            <b>{h.label}</b>
            {#if !h.mine}<span class="tag-pill accent">Shared by {h.owner}</span>{:else if h.shared || h.shared_with?.length}<span class="tag-pill accent">Shared</span>{/if}
          </span>
          <span class="muted small">{protocolNames[h.protocol] ?? h.protocol.toUpperCase()}{h.options?.os?.name ? ` · ${h.options.os.name}` : ''} · {h.username ? `${h.username}@` : ''}{h.address}{h.port !== defaults[h.protocol] ? `:${h.port}` : ''}</span>
          {#if h.options?.tags?.length}
            <span class="chips">{#each h.options.tags as t (t)}<button type="button" class="tag-pill" class:accent={has(query, tagToken(t))}
              aria-pressed={has(query, tagToken(t))} title="Show Only {t}" onclick={() => (query = toggle(query, tagToken(t)))}>{t}</button>{/each}</span>
          {/if}
          {#if h.options?.notes}<span class="muted small note-line">{h.options.notes}</span>{/if}
        </span>
        <span class="acts">
          {#if h.mine}
            <button class="icon" class:starred={h.options?.favorite === true} type="button" aria-pressed={h.options?.favorite === true}
              aria-label="Favorite {h.label}" title={h.options?.favorite ? 'Remove from Favorites' : 'Add to Favorites'}
              disabled={starring === h.id} onclick={() => toggleFavorite(h)}><Icon name={h.options?.favorite ? 'star' : 'star-outline'} size={18} /></button>
          {/if}
          {#if h.mine && h.options?.mac && reach[h.id] !== true}
            <button class="button small" type="button" title="Wake It Over Its Network" disabled={!!watching[h.id] || flow?.host.id === h.id} onclick={() => wake(h)}><Icon name="bolt" size={16} />{watching[h.id] ? 'Waking…' : 'Wake'}</button>
          {/if}
          <button class="button primary small" type="button" onclick={() => open(h)}><Icon name={protocolIcons[h.protocol] ?? 'terminal'} size={16} />{h.protocol === 'ssh' ? 'Open Terminal' : 'Open Desktop'}</button>
          {#if h.protocol === 'ssh'}
            <button class="button small" type="button" title="Browse Files Without a Terminal" onclick={() => open(h, 'files')}><Icon name="folder" size={16} />Files</button>
          {/if}
          {#if h.mine}
            <button class="button small" type="button" onclick={() => edit(h)}><Icon name="edit" size={16} />Edit</button>
            <MenuButton label="More Actions for {h.label}" items={[
              { label: 'Duplicate', icon: 'copy', run: () => duplicate(h) },
              { label: 'Delete', icon: 'trash', danger: true, run: () => (deleting = h) },
            ]} />
          {/if}
        </span>
      </li>
    {/each}
  </ul>
  {/if}
  {/each}
{/if}

{#if editing}
  <Modal title={editing.id ? 'Edit Host' : routerForm ? 'Add a Router' : 'Add Host'} onClose={closeEdit}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); save(close); }}>
        <div class="field"><label for="h-label">Name</label><input id="h-label" bind:value={editing.label} maxlength="60" required>{#if !editing.id && !routerForm}<span class="field-hint">Quick Connect opens it without saving, so a name is only needed to save it.</span>{/if}</div>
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
        {#if editing.id && editing.mine && editing.trusted}
          <!-- The key this host showed and was trusted with, as the app's
               Trusted Servers: forgotten, the next connection asks again. -->
          <div class="trusted">
            <span class="label">{editing.protocol === 'ssh' ? 'Trusted Key' : 'Trusted Certificate'}</span>
            {#if editing.fingerprint}<code>{fingerprintText(editing.fingerprint)}</code>{/if}
            {#if forgetting}
              <span class="field-hint">Forget it? The next connection will ask you to check and trust it again. If the app trusts it too, forget it there as well (Settings > Trusted Servers), or the app's next sync brings it back.</span>
              <span class="row-end">
                <button class="button text small" type="button" onclick={() => (forgetting = false)}>Cancel</button>
                <button class="button danger small" type="button" disabled={busy} onclick={forgetKey}>Forget</button>
              </span>
            {:else}
              <span class="field-hint">Changed on purpose (a reinstall, say)? Forget it and the next connection asks again.</span>
              <span class="row-end"><button class="button small" type="button" onclick={() => (forgetting = true)}><Icon name="key" size={16} />Forget</button></span>
            {/if}
          </div>
        {/if}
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
          {#if !editing.id && !routerForm}<button class="button" type="button" disabled={busy} onclick={() => quickConnect(close)}>Quick Connect</button>{/if}
          <button class="button primary" disabled={busy}>Save</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if renamingGroup}
  <Modal title={`Rename ${renamingGroup.from}`} onClose={() => (renamingGroup = null)}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); renameGroup(renamingGroup.from, renamingGroup.to.trim(), close); }}>
        <div class="field"><label for="g-name">Group Name</label>
          <input id="g-name" bind:value={renamingGroup.to} maxlength="60" required autocomplete="off">
          {#if renamingGroup.to.trim() !== renamingGroup.from && (hosts ?? []).some((x) => x.mine && x.group === renamingGroup.to.trim())}
            <span class="field-hint">There's a group by that name already: these hosts join it, and are shared the way it is.</span>
          {:else}
            <span class="field-hint">Renamed here and in the app. Who it's shared with stays the same.</span>
          {/if}
        </div>
        {#if error}<p class="error" role="alert">{error}</p>{/if}
        <div class="end">
          <button class="button text" type="button" onclick={close}>Cancel</button>
          <button class="button primary" disabled={busy || !renamingGroup.to.trim()}>Rename</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if importing}
  <HostImport saved={(hosts ?? []).filter((h) => h.mine)} onClose={(n) => { importing = false; if (n) load(); }} />
{/if}

{#if flow}
  <WakeFlow host={flow.host} {hosts} mode={flow.mode} onDone={flowDone} />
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
  .head-actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .sort { position: relative; display: inline-flex; align-items: center; gap: 6px; height: 44px; padding: 0 4px 0 12px; border-radius: var(--radius);
    border: 1px solid var(--border-strong); background: var(--surface); color: var(--text-3); }
  .sort:focus-within { border-color: var(--accent); }
  .sort select { height: 100%; border: 0; outline: 0; background: transparent; color: var(--text); font: inherit; font-size: 14px; cursor: pointer; padding-right: 6px; }
  /* As the app's group heading: chevron, name, count, then a rule to the end. */
  .folder { display: flex; align-items: center; gap: 8px; margin: 22px 0 8px; min-width: 0; }
  .folder h2 { margin: 0; font-size: 15px; min-width: 0; max-width: 60%; }
  .fold { display: flex; align-items: center; gap: 8px; max-width: 100%; padding: 4px 8px 4px 2px; border: 0; border-radius: var(--radius); background: none;
    color: var(--text); font: inherit; font-weight: 600; cursor: pointer; }
  .fold:hover:not(:disabled) { background: var(--raised); }
  .fold:disabled { cursor: default; }
  .fold:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .fold .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .chev { display: inline-flex; color: var(--text-2); transition: transform 200ms var(--ease); }
  .chev.shut { transform: rotate(-90deg); }
  @media (prefers-reduced-motion: reduce) { .chev { transition: none; } }
  .count { flex: none; padding: 1px 7px; border-radius: 99px; background: var(--high); color: var(--text-2); font-size: 12px; font-weight: 500; }
  .rule { flex: 1; min-width: 12px; height: 1px; background: var(--border); }
  .trusted { display: flex; flex-direction: column; gap: 6px; padding: 12px 14px; border: 1px solid var(--border); border-radius: var(--radius); }
  .trusted .label { font-size: 13px; font-weight: 600; }
  .trusted code { font-family: var(--mono); font-size: 12px; overflow-wrap: anywhere; color: var(--text-2); }
  .row-end { display: flex; justify-content: flex-end; gap: 8px; flex-wrap: wrap; }
  .chips .tag-pill { border: 0; font-family: inherit; cursor: pointer; }
  .chips .tag-pill:hover { color: var(--text); }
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
  .two { display: grid; grid-template-columns: 110px minmax(0, 1fr); gap: 12px; }
  .two > .field, .two input { min-width: 0; }
  .end { display: flex; justify-content: flex-end; gap: 8px; }
  .field-hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
</style>
