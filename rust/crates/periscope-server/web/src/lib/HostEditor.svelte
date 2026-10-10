<!-- A saved host, added or edited: the same choices as the app's host
     editor. The server makes the connection, so the address is one it can
     reach; passwords and keys are typed each time and never kept. Quick
     Connect opens a machine without keeping it. -->
<script>
  import { t } from './i18n.js';
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import Icon from './Icon.svelte';
  import DisplayOptions from './DisplayOptions.svelte';
  import { toast } from './toast.svelte.js';
  import { loadRouters, saveRouters, handoff } from './wake-routers.js';

  // host: what to edit (a new one is blank()); hosts: every saved host, for
  // groups and Wake Through; router: a new router, sent from Account.
  // onClose(id): the saved host's id, or null; onOpen(host): Quick Connect.
  // onStale: saving was refused because it changed elsewhere; the list
  // fetches the newer copy.
  let { host, hosts = [], user, router = false, onClose, onOpen, onStale = () => {} } = $props();

  const defaults = { ssh: 22, vnc: 5900, rdp: 3389 };
  // A copy to edit, taken as it opens: what it was opened with stays put.
  let editing = $state(untrack(() => ({ ...host, options: { ...(host.options ?? {}) }, tagText: (host.options?.tags ?? []).join(', '), shared_with: [...(host.shared_with ?? [])] })));
  let people = $state([]);
  let error = $state('');
  let busy = $state(false);
  let forgetting = $state(false);
  $effect(() => {
    api('GET', '/people/directory').then((r) => (people = r.people)).catch(() => (people = []));
  });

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

  async function save() {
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
      const fresh = (await api('GET', '/hosts')).hosts ?? [];
      const saved = fresh.find((h) => h.id === hostId);
      editing.modified = saved?.modified;
      if (editing.mine) await api('PUT', `/hosts/${hostId}/shares`, { everyone: editing.shared, users: editing.shared_with });
      // A new router: last in the list, its networks read once back on Account.
      const client = router && editing.protocol === 'ssh' ? saved?.client : null;
      if (client) {
        const list = await loadRouters();
        await saveRouters([...list.filter((r) => r.id !== client), { id: client, networks: [] }]);
        handoff.detect = client;
      }
      onClose(hostId);
    } catch (e) {
      error = e.message;
      if (e.status === 409) onStale();
    }
    busy = false;
  }

  const edited = (secs) => (secs ? new Date(secs * 1000).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' }) : '');

  // The key (or certificate) trusted for the host being edited, forgotten so
  // the next connection shows it and asks again, as the app's Trusted Servers.
  async function forgetKey() {
    busy = true;
    try {
      await api('DELETE', `/hosts/${editing.id}/key`);
      editing.trusted = false;
      editing.fingerprint = null;
      forgetting = false;
      toast(`Forgot the key trusted for ${editing.label}. The next connection asks again.`);
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }
  // A certificate's hex fingerprint in pairs, as the app shows it.
  const fingerprintText = (fp) => (/^[0-9a-f]+$/i.test(fp ?? '') && fp.length % 2 === 0 ? fp.toUpperCase().match(/../g).join(':') : (fp ?? ''));
</script>

<Modal title={editing.id ? t('editorEditTitle') : router ? 'Add a Router' : t('editorAddTitle')} onClose={() => onClose(editing.id && !host.id ? editing.id : null)}>
  {#snippet children(close)}
    <form class="form" onsubmit={(e) => { e.preventDefault(); save(); }}>
      <!-- As the app's editor, in its order: Protocol, Connection, Display,
           Network, Group and Tags, Notes; then who it's shared with. -->
      <h3>{t('editorSectionProtocol')}</h3>
      <div class="tiles" role="radiogroup" aria-label={t('editorSectionProtocol')}>
        {#each [['ssh', 'SSH', 'terminal', t('editorProtocolSshBody')], ['rdp', 'RDP', 'desktop', t('editorProtocolRdpBody')], ['vnc', 'VNC', 'screen-share', t('editorProtocolVncBody')]] as [value, label, icon, body] (value)}
          <button type="button" class="tile" role="radio" aria-checked={editing.protocol === value}
            onclick={() => { editing.protocol = value; protocolChanged(); }}>
            <Icon name={icon} size={22} /><b>{label}</b><span>{body}</span>
          </button>
        {/each}
      </div>
      <h3>{t('editorSectionConnection')}</h3>
      <div class="field"><label for="h-label">Name</label><input id="h-label" bind:value={editing.label} maxlength="60" required>{#if !editing.id && !router}<span class="field-hint">Quick Connect opens it without saving, so a name is only needed to save it.</span>{/if}</div>
      <div class="field"><label for="h-address">Address</label><input id="h-address" bind:value={editing.address} placeholder="server.example.com or 192.168.1.20" autocapitalize="off" required>
        <span class="field-hint">The server connects from where it runs, so use an address it can reach, not only one your browser can.</span></div>
      <div class="two">
        <div class="field"><label for="h-port">Port</label><input id="h-port" type="number" min="1" max="65535" bind:value={editing.port}></div>
        <div class="field"><label for="h-user">Username (Optional)</label><input id="h-user" bind:value={editing.username} autocapitalize="off" maxlength="64"></div>
      </div>
      {#if editing.protocol === 'rdp'}
        <div class="field"><label for="h-auth">Authentication</label>
          <select id="h-auth" bind:value={editing.auth}>
            <option value="auto">{t('commonAutomatic')}</option>
            <option value="tls">{t('editorAuthTls')}</option>
            <option value="nla">{t('editorAuthNla')}</option>
          </select>
          <span class="field-hint">{t('editorAuthHelp')}</span></div>
      {/if}
      {#if editing.id && editing.mine && editing.trusted}
        <!-- The key this host showed and was trusted with, as the app's
             Trusted Servers: forgotten, the next connection asks again. -->
        <div class="trusted">
          <span class="label">{editing.protocol === 'ssh' ? 'Trusted Key' : 'Trusted Certificate'}</span>
          {#if editing.fingerprint}<code>{fingerprintText(editing.fingerprint)}</code>{/if}
          {#if forgetting}
            <span class="field-hint">Forget it? The next connection will ask you to check and trust it again. If the app trusts it too, forget it there as well (Settings > Security > Trusted Servers), or the app's next sync brings it back.</span>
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
      {#if editing.protocol !== 'ssh'}
        <h3>{t('editorSectionDisplay')}</h3>
      {/if}
      {#if editing.protocol !== 'ssh'}
        <DisplayOptions bind:value={editing.options} rdp={editing.protocol === 'rdp'} />
      {/if}
      {#if editing.mine}
        <h3>{t('editorSectionNetwork')}</h3>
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
      {/if}
      <h3>{t('editorSectionTags')}</h3>
      <div class="field"><label for="h-group">Group (Optional)</label>
        <input id="h-group" list="h-groups" bind:value={editing.group} maxlength="60" placeholder="Lab, Home, Clients…">
        <datalist id="h-groups">{#each [...new Set((hosts ?? []).filter((x) => x.mine && x.group).map((x) => x.group))] as g (g)}<option value={g}></option>{/each}</datalist></div>
      {#if editing.mine}
        <div class="field"><label for="h-tags">Tags (Optional)</label>
          <input id="h-tags" bind:value={editing.tagText} placeholder="lab, windows, nas" autocapitalize="off"></div>
        <label class="check"><input type="checkbox" checked={editing.options.favorite === true} onchange={(e) => (editing.options = { ...editing.options, favorite: e.currentTarget.checked })}> Add to Favorites (kept at the top of its group)</label>
        <h3>{t('editorSectionNotes')}</h3>
        <div class="field"><label for="h-notes">Notes (Optional)</label>
          <textarea id="h-notes" rows="3" maxlength="1000" value={editing.options.notes ?? ''} oninput={(e) => (editing.options = { ...editing.options, notes: e.currentTarget.value })} placeholder="Living room PC, BIOS is F2"></textarea>
          <span class="field-hint">Never a place for passwords.</span></div>
        <h3>Sharing</h3>
        <fieldset class="share">
          <legend class="visually-hidden">Share With</legend>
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
        {#if !editing.id && !router}<button class="button" type="button" disabled={busy} onclick={() => quickConnect(close)}>Quick Connect</button>{/if}
        <button class="button primary" disabled={busy}>Save</button>
      </div>
    </form>
  {/snippet}
</Modal>

<style>
  .trusted { display: flex; flex-direction: column; gap: 6px; padding: 12px 14px; border: 1px solid var(--border); border-radius: var(--r-md); }
  .trusted .label { font-size: 13px; font-weight: 600; }
  .trusted code { font-family: var(--mono); font-size: 12px; overflow-wrap: anywhere; color: var(--text-2); }
  .row-end { display: flex; justify-content: flex-end; gap: 8px; flex-wrap: wrap; }
  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .share { border: 1px solid var(--border); border-radius: var(--r-md); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; max-height: 190px; overflow: auto; }
  .share legend { font-size: 13px; font-weight: 600; padding: 0 6px; }
  .check { display: flex; gap: 8px; align-items: center; font-size: 14px; font-weight: 400; }
  .two { display: grid; grid-template-columns: 110px minmax(0, 1fr); gap: 12px; }
  .two > .field, .two input { min-width: 0; }
  .end { display: flex; justify-content: flex-end; gap: 8px; }
  .field-hint { font-size: 12.5px; font-weight: 400; color: var(--text-3); }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
  h3 { margin: 10px 0 0; font-size: 13px; font-weight: 700; color: var(--text-2); }
  h3:first-child { margin-top: 0; }
  /* The protocols as the app's tiles: a choice you see whole. */
  .tiles { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; }
  .tile { display: flex; flex-direction: column; align-items: flex-start; gap: 4px; padding: 12px; border: 1px solid var(--border);
    border-radius: var(--r-md); background: var(--surface); color: var(--text); font: inherit; text-align: left; cursor: pointer; min-width: 0; }
  .tile :global(svg) { color: var(--text-2); }
  .tile span { font-size: 12.5px; color: var(--text-2); }
  .tile[aria-checked='true'] { border-color: var(--accent); background: var(--accent-muted); }
  .tile[aria-checked='true'] :global(svg) { color: var(--accent); }
  .tile:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (max-width: 420px) { .tiles { grid-template-columns: 1fr; } }
</style>
