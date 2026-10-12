<!-- Account > Wake Routers, as the app's Settings > Wake > Wake Routers
     (settings_screen.dart _WakeRouter, wake_router.dart) and the same list:
     your saved SSH hosts that wake machines, each for the networks it serves,
     the first also for machines on none of them. A machine with no agent
     computer on its network, or a server in Docker, is woken through the one
     serving its network. Its sign-in is typed when it's needed (never kept). -->
<script>
  import { t } from './i18n.js';
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import MenuButton from './MenuButton.svelte';
  import SshSignIn from './SshSignIn.svelte';
  import Spinner from './Spinner.svelte';
  import { toast } from './toast.svelte.js';
  import { typed } from './wake.js';
  import { appearance, save as saveLook, chose } from './appearance.svelte.js';
  import {
    loadRouters, saveRouters, parseNetworkList, servedNetworks, routerAddressNear, ipv4ToInt, handoff, goTo,
  } from './wake-routers.js';

  let { user } = $props();

  let routers = $state(null);
  let hosts = $state([]);
  let enabled = $state(true);
  let error = $state('');
  let busy = $state(false);
  // Open: choosing a router to add; a router's networks being edited
  // ({ host, text, invalid }); a router's sign-in, to read its networks.
  let adding = $state(false);
  let editing = $state(null);
  let signIn = $state(null);

  // Your SSH hosts, which a router is one of.
  const sshHosts = $derived(hosts.filter((h) => h.mine && h.protocol === 'ssh' && h.client));
  const hostOf = (id) => sshHosts.find((h) => h.client === id);
  // The routers whose saved host is still there, in order.
  const shown = $derived((routers ?? []).map((r) => [r, hostOf(r.id)]).filter(([, h]) => h));
  // Routers the app sent whose SSH host isn't among your hosts here (the app
  // doesn't show its hosts in the web console, or keeps that one off it).
  const missing = $derived((routers ?? []).filter((r) => !hostOf(r.id)).length);
  const addable = $derived(sshHosts.filter((h) => !(routers ?? []).some((r) => r.id === h.client)));
  const endpoint = (h) => `${h.username ? `${h.username}@` : ''}${h.address}${h.port !== 22 ? `:${h.port}` : ''}`;

  async function load() {
    try {
      const [list, r] = await Promise.all([loadRouters(), api('GET', '/hosts')]);
      hosts = r.hosts ?? [];
      enabled = r.enabled;
      routers = list;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }

  $effect(() => {
    load().then(() => {
      // Back from adding a new host as a router: its networks next, as the app.
      const id = handoff.detect;
      handoff.detect = null;
      const h = id && hostOf(id);
      if (h) detect(h);
    });
    // Changed in the app meanwhile: shown when this tab is back in view.
    const back = () => { if (document.visibilityState === 'visible' && !adding && !editing && !signIn) load(); };
    document.addEventListener('visibilitychange', back);
    return () => document.removeEventListener('visibilitychange', back);
  });

  async function save(list) {
    busy = true;
    try {
      routers = await saveRouters(list);
      return true;
    } catch (e) {
      toast(e.message, { error: true });
      return false;
    } finally {
      busy = false;
    }
  }

  async function addExisting(h, close) {
    close();
    if (await save([...routers.filter((r) => r.id !== h.client), { id: h.client, networks: [] }])) detect(h);
  }

  // A new SSH host for the router, in the hosts' own form (on Computers),
  // filled in as the app does; saved, it becomes a router and comes back here.
  async function addNew() {
    adding = false;
    handoff.add = { near: await nearAddress() };
    goTo('/devices');
  }

  // Where the router probably is: on the network of a machine you wake.
  async function nearAddress() {
    const mine = hosts.filter((h) => h.mine);
    const pick = (list) => list.find((a) => ipv4ToInt(a) !== null && /^(10|192\.168|172\.(1[6-9]|2\d|3[01]))\./.test(a));
    let near = pick(mine.filter((h) => h.options?.mac).map((h) => h.address.trim())) ?? pick(mine.map((h) => h.address.trim()));
    if (!near) {
      try {
        near = pick((await api('GET', '/devices')).devices.filter((d) => d.mine).flatMap((d) => d.lan ?? []));
      } catch {
        // No guess, then.
      }
    }
    return near ?? '';
  }

  function startAdd() {
    if (addable.length) adding = true;
    else addNew();
  }

  const makeDefault = (id) => save([...routers.filter((r) => r.id === id), ...routers.filter((r) => r.id !== id)]);
  const remove = (id) => save(routers.filter((r) => r.id !== id));

  function editHost(h) {
    handoff.edit = h.id;
    goTo('/devices');
  }

  function editNetworks(entry, h) {
    editing = { entry, host: h, text: servedNetworks(entry, h.address).join('\n'), invalid: false };
  }

  async function saveNetworks(close) {
    const nets = parseNetworkList(editing.text);
    if (nets === null) {
      editing.invalid = true;
      return;
    }
    const id = editing.entry.id;
    // Typed: kept as set by hand. Empty: read from the router again.
    if (await save(routers.map((r) => (r.id === id ? { id, networks: nets, ...(nets.length ? { manual: true } : {}) } : r)))) close();
  }

  // Detect Networks: the router lists its interfaces over SSH, from the
  // server, which keeps its LAN networks. The sign-in typed for it in this
  // tab is tried first, as a wake does.
  async function detect(h, creds = null, trust = null) {
    const tried = creds ?? typed[h.client] ?? null;
    if (signIn) {
      signIn.busy = true;
      signIn.error = '';
    }
    try {
      const r = await api('POST', `/wake-routers/${encodeURIComponent(h.client)}/detect`, { ...(tried ?? {}), trust });
      if (r.ask) {
        if (r.ask === 'login') delete typed[h.client];
        if (!signIn) {
          const t = r.ask === 'hostkey' ? tried : null;
          signIn = { host: h, username: t?.username || r.username || h.username || '', method: t?.key ? 'key' : 'password', password: t?.password ?? '', key: t?.key ?? '', passphrase: t?.passphrase ?? '', ask: null, error: '', busy: false };
        }
        signIn.busy = false;
        if (r.ask === 'hostkey') signIn.ask = r;
        else if (creds) signIn.error = 'Sign in to read its networks.';
        return;
      }
      if (tried) typed[h.client] = tried;
      signIn = null;
      routers = await loadRouters().catch(() => routers);
      toast(r.networks?.length ? `${h.label} serves ${r.networks.join(', ')}` : `Couldn't read ${h.label}'s networks. It keeps the ones it had.`);
    } catch (e) {
      if (e.status === 502 && /sign in/i.test(e.message)) delete typed[h.client];
      if (signIn) {
        signIn.busy = false;
        signIn.error = e.message;
      } else toast(e.message, { error: true });
    }
  }

  function submitSignIn(trust = null) {
    const s = signIn;
    // Answered: a new question, if one comes, is asked afresh.
    s.ask = null;
    const creds = { username: s.username, password: s.method === 'password' ? s.password : '', key: s.method === 'key' ? s.key : '', passphrase: s.method === 'key' ? s.passphrase : '' };
    detect(s.host, creds, trust);
  }
</script>

<section class="card" aria-labelledby="wake-routers">
  <h2 id="wake-routers">{t('settingsWakeRouters')}</h2>
  <p class="muted">{t('settingsWakeRouterBody')} The same list as the app's Settings > {t('hostsPointWakeTitle')}.</p>
  <label class="setting">
    <span class="what"><span class="label">Confirm Before Waking</span>
      <span class="hint">Asks before waking a machine, so it never wakes by accident.</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.confirmWake} onchange={(e) => { appearance.confirmWake = e.currentTarget.checked; saveLook(); chose('confirm_wake'); }}>
  </label>
  {#if !enabled}
    <p class="muted">A router is one of your saved SSH hosts, which needs the web terminal on. {user.role === 'admin' ? 'Turn it on in Server > Features.' : 'An admin can turn it on.'}</p>
  {:else if !routers}
    {#if error}<p class="error" role="alert">{error}</p>{:else}<Spinner />{/if}
  {:else}
    {#if shown.length}
      <ul class="list">
        {#each shown as [entry, h], i (entry.id)}
          {@const guessed = servedNetworks(entry, h.address)}
          <li>
            <span class="tile" aria-hidden="true"><Icon name="wifi-high" size={20} /></span>
            <span class="stack">
              <b>{shown.length > 1 && i === 0 ? `${h.label} (default)` : h.label}</b>
              <span class="muted small">
                {#if entry.networks?.length}{entry.networks.join(', ')}
                {:else if guessed.length}{guessed.join(', ')}, from its address. Detect Networks reads them from the router.
                {:else}Detect Networks reads them from the router.{/if}
              </span>
            </span>
            <MenuButton label="More Actions for {h.label}" items={[
              { label: 'Edit', icon: 'pencil-simple', run: () => editHost(h) },
              { label: 'Detect Networks', icon: 'scan', run: () => detect(h) },
              { label: 'Edit Networks', icon: 'pencil-simple', run: () => editNetworks(entry, h) },
              ...(i > 0 ? [{ label: 'Make Default', icon: 'bookmark-simple', run: () => makeDefault(entry.id) }] : []),
              { label: 'Remove as Router', icon: 'minus-circle', run: () => remove(entry.id) },
            ]} />
          </li>
        {/each}
      </ul>
      <p class="hint">Each machine wakes through the router on its network, VLANs included, unless its own Wake Through says otherwise. Machines on none of the listed networks use the first router.</p>
    {/if}
    {#if missing}
      <p class="notice">{missing === 1 ? 'A router from the app is' : `${missing} routers from the app are`} not among your saved hosts here, so {missing === 1 ? "it can't" : "they can't"} be used yet. In the app, turn on Account > Sync > Show My Hosts in the Web Console, and check the router isn't set to Keep Off the Web Console.</p>
    {/if}
    <div class="row"><button class="button small" type="button" disabled={busy} onclick={startAdd}><Icon name="plus" size={16} />Add Router</button></div>
  {/if}
</section>

{#if adding}
  <Modal title="Add a Router" onClose={() => (adding = false)}>
    {#snippet children(close)}
      <div class="choices">
        <button type="button" class="choice" onclick={addNew}><Icon name="plus" size={20} /><span class="stack"><b>A New SSH Host</b></span></button>
        {#each addable as h (h.id)}
          <button type="button" class="choice" onclick={() => addExisting(h, close)}>
            <Icon name="wifi-high" size={20} /><span class="stack"><b>{h.label}</b><span class="muted small">{endpoint(h)}</span></span>
          </button>
        {/each}
      </div>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
    {/snippet}
  </Modal>
{/if}

{#if editing}
  <Modal title={`Networks ${editing.host.label} Serves`} onClose={() => (editing = null)}>
    {#snippet children(close)}
      <form id="router-networks" class="field" onsubmit={(e) => { e.preventDefault(); saveNetworks(close); }}>
        <label class="visually-hidden" for="router-nets">Networks</label>
        <textarea id="router-nets" rows="5" bind:value={editing.text} oninput={() => (editing.invalid = false)} spellcheck="false" autocapitalize="off"
          placeholder={'192.168.1.0/24\n192.168.20.0/24'} aria-invalid={editing.invalid} aria-describedby="router-nets-help"></textarea>
        {#if editing.invalid}
          <span class="error" role="alert">Each line needs a network like 192.168.1.0/24.</span>
        {:else}
          <span class="hint" id="router-nets-help">One per line, like 192.168.1.0/24. Leave it empty to read them from the router again.</span>
        {/if}
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button primary" form="router-networks" disabled={busy}>Save</button>
    {/snippet}
  </Modal>
{/if}

{#if signIn}
  <Modal title="Detect Networks" onClose={() => (signIn = null)}>
    {#snippet children(close)}
      <SshSignIn plain idPrefix="wr" bind:username={signIn.username} bind:method={signIn.method} bind:password={signIn.password}
        bind:key={signIn.key} bind:passphrase={signIn.passphrase} ask={signIn.ask} error={signIn.error} busy={signIn.busy}
        submitLabel={signIn.busy ? 'Reading…' : 'Detect Networks'} trustLabel="Trust and Detect"
        note={`Sign in to ${signIn.host.label} to read the networks it's on. This isn't saved.`}
        onSubmit={() => submitSignIn()} onTrust={(fp) => submitSignIn(fp)} onDistrust={() => (signIn.ask = null)} onCancel={close} />
    {/snippet}
  </Modal>
{/if}

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: 16px; flex-wrap: wrap; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: 13px; color: var(--text-3); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md); background: var(--border-strong); cursor: pointer; transition: background 150ms; }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%; background: var(--text); transition: transform 150ms; }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .notice { margin: 0; padding: 12px 14px; border: 1px solid var(--accent); border-radius: var(--r-md); font-size: 13.5px; }
  .card { display: flex; flex-direction: column; gap: 14px; padding: 24px; border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  h2 { margin: 0; font-size: 17px; }
  p { margin: 0; }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; gap: 12px; padding: 10px 8px 10px 12px; border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .tile { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 36px; height: 36px; border-radius: var(--r-sm);
    background: var(--accent-muted); color: var(--accent); }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; }
  .stack b { overflow-wrap: anywhere; }
  .small { font-size: 13px; overflow-wrap: anywhere; }
  .hint { font-size: 13px; color: var(--text-3); }
  .row { display: flex; gap: 8px; flex-wrap: wrap; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; }
  .field textarea { height: auto; min-height: 120px; font-family: var(--mono); font-size: 13px; }
  .choices { display: flex; flex-direction: column; gap: 4px; }
  .choice { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border: 0; border-radius: var(--r-md); background: none; color: var(--text);
    font: inherit; text-align: left; cursor: pointer; }
  .choice:hover, .choice:focus-visible { background: var(--high); outline: 0; }
  .choice :global(svg) { color: var(--accent); flex: none; }
</style>
