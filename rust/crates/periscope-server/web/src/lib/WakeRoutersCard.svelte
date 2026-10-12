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
          const prev = r.ask === 'hostkey' ? tried : null;
          signIn = { host: h, username: prev?.username || r.username || h.username || '', method: prev?.key ? 'key' : 'password', password: prev?.password ?? '', key: prev?.key ?? '', passphrase: prev?.passphrase ?? '', ask: null, error: '', busy: false };
        }
        signIn.busy = false;
        if (r.ask === 'hostkey') signIn.ask = r;
        else if (creds) signIn.error = t('wakeRouterSignInNeeded');
        return;
      }
      if (tried) typed[h.client] = tried;
      signIn = null;
      routers = await loadRouters().catch(() => routers);
      toast(r.networks?.length ? t('wakeRouterNetworksFound', { name: h.label, networks: r.networks.join(', ') }) : t('wakeRouterNoNetworks', { name: h.label }));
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
  <p class="muted">{t('settingsWakeRouterBody')} {t('wakeRouterSameList')}</p>
  <label class="setting">
    <span class="what"><span class="label">{t('settingsConfirmWake')}</span>
      <span class="hint">{t('settingsConfirmWakeBody')}</span></span>
    <input type="checkbox" role="switch" class="switch" checked={appearance.confirmWake} onchange={(e) => { appearance.confirmWake = e.currentTarget.checked; saveLook(); chose('confirm_wake'); }}>
  </label>
  {#if !enabled}
    <p class="muted">{user.role === 'admin' ? t('wakeRouterNeedsTerminalAdmin') : t('wakeRouterNeedsTerminalMember')}</p>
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
              <b>{shown.length > 1 && i === 0 ? t('wakeRouterDefault', { name: h.label }) : h.label}</b>
              <span class="muted small">
                {#if entry.networks?.length}{entry.networks.join(', ')}
                {:else if guessed.length}{t('wakeRouterGuessed', { networks: guessed.join(', ') })}
                {:else}{t('wakeRouterNoGuess')}{/if}
              </span>
            </span>
            <MenuButton label={t('commonMore')} items={[
              { label: t('commonEdit'), icon: 'pencil-simple', run: () => editHost(h) },
              { label: t('wakeRouterDetect'), icon: 'scan', run: () => detect(h) },
              { label: t('wakeRouterEditNetworks'), icon: 'pencil-simple', run: () => editNetworks(entry, h) },
              ...(i > 0 ? [{ label: t('wakeRouterMakeDefault'), icon: 'bookmark-simple', run: () => makeDefault(entry.id) }] : []),
              { label: t('settingsWakeRouterClear'), icon: 'minus-circle', run: () => remove(entry.id) },
            ]} />
          </li>
        {/each}
      </ul>
      <p class="hint">{t('settingsWakeRouterFooter')}</p>
    {/if}
    {#if missing}
      <p class="notice">{t('wakeRouterMissing', { count: missing })}</p>
    {/if}
    <div class="row"><button class="button small" type="button" disabled={busy} onclick={startAdd}><Icon name="plus" size={16} />{t('wakeRouterAdd')}</button></div>
  {/if}
</section>

{#if adding}
  <Modal title={t('wakeRouterAddTitle')} onClose={() => (adding = false)}>
    {#snippet children(close)}
      <div class="choices">
        <button type="button" class="choice" onclick={addNew}><Icon name="plus" size={20} /><span class="stack"><b>{t('wakeRouterAddNew')}</b></span></button>
        {#each addable as h (h.id)}
          <button type="button" class="choice" onclick={() => addExisting(h, close)}>
            <Icon name="wifi-high" size={20} /><span class="stack"><b>{h.label}</b><span class="muted small">{endpoint(h)}</span></span>
          </button>
        {/each}
      </div>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    {/snippet}
  </Modal>
{/if}

{#if editing}
  <Modal title={t('wakeRouterNetworksTitle', { name: editing.host.label })} onClose={() => (editing = null)}>
    {#snippet children(close)}
      <form id="router-networks" class="field" onsubmit={(e) => { e.preventDefault(); saveNetworks(close); }}>
        <label class="visually-hidden" for="router-nets">{t('wakeRouterNetworksLabel')}</label>
        <textarea id="router-nets" rows="5" bind:value={editing.text} oninput={() => (editing.invalid = false)} spellcheck="false" autocapitalize="off"
          placeholder={'192.168.1.0/24\n192.168.20.0/24'} aria-invalid={editing.invalid} aria-describedby="router-nets-help"></textarea>
        {#if editing.invalid}
          <span class="error" role="alert">{t('wakeRouterNetworksInvalid')}</span>
        {:else}
          <span class="hint" id="router-nets-help">{t('wakeRouterNetworksHelp')}</span>
        {/if}
      </form>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button primary" form="router-networks" disabled={busy}>{t('editorSave')}</button>
    {/snippet}
  </Modal>
{/if}

{#if signIn}
  <Modal title={t('wakeRouterDetect')} onClose={() => (signIn = null)}>
    {#snippet children(close)}
      <SshSignIn plain idPrefix="wr" bind:username={signIn.username} bind:method={signIn.method} bind:password={signIn.password}
        bind:key={signIn.key} bind:passphrase={signIn.passphrase} ask={signIn.ask} error={signIn.error} busy={signIn.busy}
        submitLabel={signIn.busy ? t('wakeRouterReadingShort') : t('wakeRouterDetect')} trustLabel={t('wakeRouterTrust')}
        note={t('wakeRouterSignInNote', { name: signIn.host.label })}
        onSubmit={() => submitSignIn()} onTrust={(fp) => submitSignIn(fp)} onDistrust={() => (signIn.ask = null)} onCancel={close} />
    {/snippet}
  </Modal>
{/if}

<style>
  .setting { display: flex; align-items: center; justify-content: space-between; gap: var(--s4); flex-wrap: wrap; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .switch { appearance: none; position: relative; width: 44px; height: 26px; flex: none; margin: 0; border-radius: var(--r-md); background: var(--border-strong); cursor: pointer; transition: background var(--quick); }
  .switch::before { content: ''; position: absolute; top: 3px; left: 3px; width: 20px; height: 20px; border-radius: 50%; background: var(--text); transition: transform var(--quick); }
  .switch:checked { background: var(--accent-fill); }
  .switch:checked::before { transform: translateX(18px); background: var(--on-accent); }
  .notice { margin: 0; padding: var(--s3) 14px; border: 1px solid var(--accent); border-radius: var(--r-md); font-size: var(--fs-meta); }
  .card { display: flex; flex-direction: column; gap: 14px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  h2 { margin: 0; font-size: var(--fs-name); }
  p { margin: 0; }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  .list li { display: flex; align-items: center; gap: var(--s3); padding: 10px var(--s2) 10px var(--s3); border-bottom: 1px solid var(--border); }
  .list li:last-child { border-bottom: 0; }
  .tile { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 36px; height: 36px; border-radius: var(--r-sm);
    background: var(--accent-muted); color: var(--accent); }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex: 1; }
  .stack b { overflow-wrap: anywhere; }
  .small { font-size: var(--fs-meta); overflow-wrap: anywhere; }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .field { display: flex; flex-direction: column; gap: 6px; }
  .field textarea { height: auto; min-height: 120px; font-family: var(--mono); font-size: var(--fs-meta); }
  .choices { display: flex; flex-direction: column; gap: var(--s1); }
  .choice { display: flex; align-items: center; gap: var(--s3); padding: 10px var(--s3); border: 0; border-radius: var(--r-md); background: none; color: var(--text);
    font: inherit; text-align: left; cursor: pointer; }
  .choice:hover, .choice:focus-visible { background: var(--high); outline: 0; }
  .choice :global(svg) { color: var(--accent); flex: none; }
</style>
