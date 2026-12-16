<!-- Computers: everything this person can reach, in one list, as the app's
     Computers page has it. Computers with the agent and saved hosts (RDP,
     VNC, SSH, which the server connects to) sit side by side in your groups,
     help sessions first and what others shared with you last, each drawn by
     one card (ComputerCard). One filter bar narrows them all: search (with
     tag:, status: and the rest), Status, Kind and Tags, with Sort and View.
     Computers refresh every few seconds while the page is in sight; saved
     hosts every minute. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import { untrack } from 'svelte';
  import { commandIntent } from '../lib/command-intent.svelte.js';
  import { t, andList } from '../lib/i18n.js';
  import { wakingThrough } from '../lib/host-delete.js';
  import PowerDialog from '../lib/PowerDialog.svelte';
  import { agentPowerFor, computerPowerHost } from '../lib/power.js';
  import { restartWaiting, restartPhaseNow } from '../lib/restart.js';
  import { addHostWords } from '../lib/hosts-gateway.js';
  import { api } from '../lib/api.js';
  import { ago } from '../lib/time.js';
  import Icon from '../lib/Icon.svelte';
  import Modal from '../lib/Modal.svelte';
  import MenuButton from '../lib/MenuButton.svelte';
  import Segmented from '../lib/Segmented.svelte';
  import WakeDialog from '../lib/WakeDialog.svelte';
  import ComputerCard from '../lib/ComputerCard.svelte';
  import HostEditor from '../lib/HostEditor.svelte';
  import HostImport from '../lib/HostImport.svelte';
  import Empty from '../lib/Empty.svelte';
  import Logo from '../lib/Logo.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import ShareDialog from '../lib/ShareDialog.svelte';
  import ShareSheet from '../lib/ShareSheet.svelte';
  import RemoveDialog from '../lib/RemoveDialog.svelte';
  import BulkDialog from '../lib/BulkDialog.svelte';
  import RunCommand from '../lib/RunCommand.svelte';
  import WakeFlow from '../lib/WakeFlow.svelte';
  import AddDevice from './AddDevice.svelte';
  import FirstComputer from '../lib/FirstComputer.svelte';
  import HelpSomeone from './HelpSomeone.svelte';
  import HelperInvite from './HelperInvite.svelte';
  import { toast } from '../lib/toast.svelte.js';
  import { agentBadge, updateRunning as agentUpdating } from '../lib/updates.js';
  import { deviceUp, isUp } from '../lib/wake.js';
  import { handoff, goTo, routerAddressNear, ROUTER_NOTE } from '../lib/wake-routers.js';
  import { exportHosts } from '../lib/host-import.js';
  import { sortMachines } from '../lib/host-sort.js';
  import { has, matches, matchesHost, parse, shows, tagToken, toggle } from '../lib/filter.js';
  import { notForShortcuts } from '../lib/shortcuts.js';
  import { openSession } from '../lib/pwa.js';
  import { connectChoice, sayJoin, sayTakeOver, tabOpenFor } from '../lib/session-tabs.js';
  import InUseAsk from '../lib/InUseAsk.svelte';
  import { systemName } from '../lib/os.js';
  import { computerOwnerLine, hostOwnerLine } from '../lib/owner.js';

  // onOpen(id): a computer's page; onOpenHost(host, view): a saved host's
  // terminal or desktop ('files' for its files); onOpenFiles(id): a
  // computer's files. gateway: the server opens saved hosts (the web terminal
  // is on); null while that isn't known, with gatewayError when asking failed
  // (onRetryGateway asks again; Shell also does by itself).
  let { user, onOpen, onOpenHost, onOpenFiles, gateway = false, gatewayError = '', onRetryGateway = () => {} } = $props();
  const admin = $derived(user.role === 'admin');

  // ---- What's listed ----
  let devices = $state(null);
  let hosts = $state(null);
  let folders = $state([]);
  // When this person's app last kept their saved hosts in step (Show My
  // Hosts in the Web Console): then every one of them is the app's too.
  let synced = $state(null);
  let error = $state('');
  let hostError = $state('');
  // Whether each saved host answers the server, by id (the status dots).
  let reach = $state({});

  // Recheck All: every dot back to Checking, then asked again.
  let rechecking = $state(false);
  async function recheckAll() {
    rechecking = true;
    const before = reach;
    reach = {};
    await Promise.all([
      loadDevices(),
      // Couldn't ask: the dots go back to what they last said, not Checking.
      gateway ? api('GET', '/hosts-reachable?fresh=1').then((x) => (reach = { ...x })).catch(() => (reach = before)) : (reach = before),
    ]);
    rechecking = false;
  }

  async function loadDevices() {
    try {
      devices = (await api('GET', '/devices')).devices;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }
  async function loadHosts() {
    // Not known yet (Shell is asking): nothing decided on an empty list. If
    // asking failed, the computers show meanwhile, with the error.
    if (gateway === null) {
      if (gatewayError) hosts = hosts ?? [];
      return;
    }
    if (!gateway) {
      hosts = [];
      return;
    }
    try {
      const r = await api('GET', '/hosts');
      hosts = r.enabled ? r.hosts : [];
      folders = r.folders ?? [];
      synced = r.enabled ? r.synced ?? null : null;
      // A picked host that's gone (deleted elsewhere) isn't picked; its id
      // could be a new host's later.
      const still = new Set(hosts.map((h) => h.id));
      if (Object.keys(pickedHosts).some((id) => !still.has(Number(id)))) {
        pickedHosts = Object.fromEntries(Object.entries(pickedHosts).filter(([id]) => still.has(Number(id))));
      }
      hostError = '';
      if (r.enabled) {
        api('GET', '/hosts-reachable').then((x) => (reach = { ...x })).catch(() => {});
        fromAccount();
      }
    } catch (e) {
      hostError = e.message;
      // The computers still show: only the saved hosts are missing.
      hosts = hosts ?? [];
    }
  }

  // Computers every 5 s (each second while an agent updates, so each step
  // shows); saved hosts every minute and on coming back to the tab. Never in
  // a hidden tab, nor while something's being edited.
  // And each second while one restarts (restart.js), so each step shows.
  const updateRunning = $derived((devices ?? []).some((d) => (d.agent === 'behind' && agentUpdating(d, updating[d.id])) || restartWaiting(d.restart)));
  $effect(() => {
    loadDevices();
    const every = setInterval(() => { if (!document.hidden) loadDevices(); }, updateRunning ? 1000 : 5000);
    return () => clearInterval(every);
  });
  $effect(() => {
    loadHosts();
    const refresh = () => { if (!document.hidden && !editing && !sharingFolder && !renamingGroup && !importing && !bulk) loadHosts(); };
    const every = setInterval(refresh, 60000);
    document.addEventListener('visibilitychange', refresh);
    return () => { clearInterval(every); document.removeEventListener('visibilitychange', refresh); };
  });

  // ---- Choices, this browser's ----
  const remembered = (k, fallback) => { try { return localStorage.getItem(k) ?? fallback; } catch { return fallback; } };
  const remember = (k, v) => { try { localStorage.setItem(k, v); } catch { /* private window */ } };
  const STATUS = [['all', t('statusAll')], ['online', t('statusOnline')], ['in-use', t('statusInUse')], ['asleep', t('statusAsleep')], ['offline', t('statusOffline')]];
  // Up to how many tags show as chips, as the app's (tagChipsMax).
  const TAG_CHIPS = 8;
  const SORTS = [['recent', t('hostsSortRecent')], ['name', t('hostsSortName')], ['status', t('hostsSortStatus')], ['added', t('hostsSortAdded')]];
  const VIEWS = [['auto', t('commonAutomatic'), 'arrows-out-simple'], ['grid', t('settingsGrid'), 'grid-four'], ['list', t('settingsList'), 'rows'], ['compact', t('settingsListDense'), 'list-dashes']];
  // The kinds in the app's order, each with the icon its cards have; the
  // filter lists only those here, and only when there are two or more.
  const KINDS = [['agent', 'Agent', 'periscope-mark'], ['rdp', 'RDP', 'desktop-tower'], ['vnc', 'VNC', 'monitor-play'],
    ['ssh', 'SSH', 'terminal-window'], ['sftp', 'SFTP', 'folders']];
  let sort = $state(SORTS.some(([k]) => k === remembered('periscope-host-sort', '')) ? remembered('periscope-host-sort', '') : 'recent');
  let viewChoice = $state(VIEWS.some(([k]) => k === remembered('periscope-view', '')) ? remembered('periscope-view', '') : 'auto');
  // The View menu's Previews and Show Groups, as the app's: on unless
  // turned off in this browser.
  let showPreviews = $state(remembered('periscope-previews', '1') !== '0');
  let showGroups = $state(remembered('periscope-groups', '1') !== '0');
  // Kinds picked, several at once as the app's chips; none is all of them.
  let kinds = $state([]);
  let show = $state('all');
  let query = $state('');
  // Automatic: the lens grid where there's room, rows on a phone.
  let narrow = $state(matchMedia('(max-width: 760px)').matches);
  $effect(() => {
    const q = matchMedia('(max-width: 760px)');
    const change = () => (narrow = q.matches);
    q.addEventListener('change', change);
    return () => q.removeEventListener('change', change);
  });
  const view = $derived(viewChoice === 'auto' ? (narrow ? 'list' : 'grid') : viewChoice);

  // ---- Status ----
  const defaults = { ssh: 22, vnc: 5900, rdp: 3389 };
  // Computers just sent a wake, by when: "Waking…" until they answer, or a
  // minute and a half pass; saved hosts being watched after a wake.
  let woke = $state({});
  let watching = $state({});
  const waking = (d) => !d.online && woke[d.id] && Date.now() - woke[d.id] < 90_000;
  const deviceStatus = (d) => (d.online ? (d.viewer ? 'in-use' : 'online') : d.can_wake ? 'asleep' : 'offline');
  // null: checked, but the minute's recheck can't tell without a knock it
  // shouldn't have (reach.rs); undefined: not checked yet.
  const hostStatus = (h) => (reach[h.id] === undefined ? 'unknown' : reach[h.id] === null ? 'untold' : reach[h.id] ? 'online' : h.options?.mac ? 'asleep' : 'offline');
  const system = (d) => systemName(d.about) || t('computersUnknownSystem');

  // Computers that join while the list is open light up once.
  let knownDevices = null;
  let joined = $state({});
  $effect(() => {
    if (!devices) return;
    const ids = devices.map((d) => d.id);
    untrack(() => {
      const fresh = knownDevices ? ids.filter((id) => !knownDevices.has(id)) : [];
      knownDevices = new Set(ids);
      if (!fresh.length) return;
      joined = { ...joined, ...Object.fromEntries(fresh.map((id) => [id, true])) };
      setTimeout(() => { joined = Object.fromEntries(Object.entries(joined).filter(([id]) => !fresh.includes(Number(id)))); }, 2000);
    });
  });

  // ---- One shape for every card ----
  function deviceItem(d) {
    const owner = computerOwnerLine({ temporary: !!d.temporary, mine: !!d.mine, manage: !!d.manage, owner: d.owner, sharedWith: d.shared_with ?? 0 });
    return {
      key: `d:${d.id}`, kind: 'agent', name: d.name, favorite: false, status: deviceStatus(d) === 'in-use' ? 'online' : deviceStatus(d),
      waking: waking(d), viewer: d.online ? d.viewer : null, address: '', system: system(d), os: { id: d.about?.id, kernel: d.about?.kernel },
      picture: d.picture ? `/api/devices/${d.id}/picture?t=${d.picture}` : null, owner, tags: d.tags ?? [],
      lastSeen: ago(d.last_seen, d.online), page: `/devices/${d.id}`, device: d, recent: d.online ? 9999999999 : d.last_seen ?? null,
    };
  }
  function hostItem(h) {
    const owner = hostOwnerLine({ sharedBy: h.mine ? null : h.owner, everyone: !!h.shared, people: h.shared_with?.length ?? 0 });
    const port = h.port !== defaults[h.protocol] ? `:${h.port}` : '';
    return {
      key: `h:${h.id}`, kind: h.protocol, name: h.label, favorite: h.options?.favorite === true, status: hostStatus(h),
      waking: !!watching[h.id], viewer: null, address: `${h.username ? `${h.username}@` : ''}${h.address}${port}`,
      system: h.options?.os?.name ?? '', os: h.options?.os ? { id: h.options.os.id, kernel: h.options.os.kernel } : null,
      // A desktop's last picture, from its web desktop or the app's session (a
      // terminal has none).
      picture: h.picture && h.protocol !== 'ssh' ? `/api/hosts/${h.id}/picture?t=${h.picture}` : null,
      owner, tags: h.options?.tags ?? [], lastSeen: null, host: h, recent: h.last_used ?? null,
      synced: !!synced && h.mine,
    };
  }

  // ---- Narrowing, then the groups ----
  const parsed = $derived(parse(query));
  const presentKinds = $derived(KINDS.filter(([k]) => (k === 'agent' && (devices ?? []).length > 0) || (hosts ?? []).some((h) => h.protocol === k)));
  const searching = $derived(query.trim() !== '' || show !== 'all' || kinds.length > 0);
  const shownDevices = $derived((devices ?? []).filter((d) => (!kinds.length || kinds.includes('agent'))
    && shows(show, deviceStatus(d)) && matches(d, parsed, system(d))));
  const shownHosts = $derived((hosts ?? []).filter((h) => (!kinds.length || kinds.includes(h.protocol))
    && shows(show, hostStatus(h)) && matchesHost(h, parsed, hostStatus(h))));

  // As the app's: one still being checked, or a minute's recheck couldn't
  // tell (untold), between asleep and offline.
  const rank = { online: 0, asleep: 1, unknown: 2, untold: 2, offline: 3 };
  // Computers before saved hosts where nothing else orders them; the rule
  // itself is the app's too (host-sort.js).
  const sorted = (list) => sortMachines(list.map((it) => ({ ...it, rank: rank[it.status],
    added: it.device ? it.device.id : 1e9 + it.host.id })), sort);

  // Help sessions, then your groups (a computer's and a saved host's of the
  // same name are one), then saved hosts in no group, then what others
  // shared with you.
  const sections = $derived.by(() => {
    const help = [], shared = [], byGroup = new Map(), loose = [], others = new Map();
    for (const d of shownDevices) {
      const it = deviceItem(d);
      if (d.temporary) help.push(it);
      else if (!d.manage) shared.push(it);
      // An admin's view of someone else's: under its owner, not in the
      // admin's own groups.
      else if (!d.mine) (others.get(d.owner) ?? others.set(d.owner, []).get(d.owner)).push(it);
      else (byGroup.get(d.group) ?? byGroup.set(d.group, []).get(d.group)).push(it);
    }
    for (const h of shownHosts) {
      const it = hostItem(h);
      if (!h.mine) shared.push(it);
      else if (h.group) (byGroup.get(h.group) ?? byGroup.set(h.group, []).get(h.group)).push(it);
      else loose.push(it);
    }
    const out = [];
    if (help.length) out.push({ key: 'help', title: t('hostsHelpSessions'), items: sorted(help) });
    // Groups off: your computers and hosts in one list, as the app's.
    if (!showGroups) {
      const all = [...[...byGroup.values()].flat(), ...loose.splice(0)];
      byGroup.clear();
      if (all.length) out.push({ key: 'all', title: '', items: sorted(all) });
    }
    for (const name of [...byGroup.keys()].sort((a, b) => a.localeCompare(b))) out.push({ key: `g:${name}`, title: name, group: name, items: sorted(byGroup.get(name)) });
    // Your saved hosts in no group: when the app keeps them in step, said so,
    // so nobody wonders where they came from.
    if (loose.length) {
      const when = synced ? ago(synced) : '';
      out.push(synced
        ? { key: 'loose', title: t('hostsSynced'), sub: t('hostsSyncedBody', { when: when.charAt(0).toLowerCase() + when.slice(1) }), loose: true, items: sorted(loose) }
        : { key: 'loose', title: t('hostsUngrouped'), loose: true, items: sorted(loose) });
    }
    for (const owner of [...others.keys()].sort((a, b) => a.localeCompare(b))) {
      out.push({ key: `o:${owner}`, title: t('hostsOwnersComputers', { owner }), items: sorted(others.get(owner)) });
    }
    if (shared.length) out.push({ key: 'shared', title: t('hostsSharedWithYou'), items: sorted(shared) });
    // One section of everything: no heading.
    // (The synced hosts keep theirs: it says what they are.)
    if (out.length === 1 && out[0].key !== 'help' && out[0].key !== 'shared' && !out[0].sub) out[0].title = '';
    return out;
  });
  const count = $derived(sections.reduce((n, s) => n + s.items.length, 0));

  // Groups folded away (this browser's); a search shows every match.
  let collapsed = $state(new Set((() => { try { return JSON.parse(remembered('periscope-computer-groups-collapsed', '[]')); } catch { return []; } })()));
  function fold(key, shut) {
    const next = new Set(collapsed);
    if (shut) next.add(key); else next.delete(key);
    collapsed = next;
    remember('periscope-computer-groups-collapsed', JSON.stringify([...next]));
  }
  const shut = (sec) => !!sec.title && !searching && collapsed.has(sec.key);

  // The tags anything here carries: chips when there are few, a menu when
  // there are many.
  const allTags = $derived([...new Set([...(devices ?? []).flatMap((d) => d.tags ?? []), ...(hosts ?? []).filter((h) => h.mine).flatMap((h) => h.options?.tags ?? [])])]
    .sort((a, b) => a.localeCompare(b)));
  const tagOn = (t) => has(query, tagToken(t));
  const flipTag = (t) => (query = toggle(query, tagToken(t)));
  const tagsOn = $derived(allTags.filter(tagOn).length);
  // Every tag filter off at once, as the app's Clear Tags.
  const clearTags = () => { for (const tag of allTags) if (tagOn(tag)) query = toggle(query, tagToken(tag)); };

  // In words, counting everything, as the app says it.
  const summary = $derived.by(() => {
    if (!devices || !hosts) return '';
    const all = [...devices.map(deviceStatus), ...hosts.map(hostStatus)];
    // Nothing yet: the page says so under its own heading.
    if (!all.length) return '';
    const n = (s) => all.filter((x) => s.includes(x)).length;
    const online = n(['online', 'in-use']), asleep = n(['asleep']), inUse = n(['in-use']);
    return [t('hostsCount', { count: all.length }), t('hostsOnlineCount', { count: online }),
      asleep ? t('hostsAsleepCount', { count: asleep }) : null, inUse ? t('hostsInUseCount', { count: inUse }) : null]
      .filter(Boolean).join(', ');
  });
  const nothing = $derived(devices && hosts && !devices.length && !hosts.length);

  const filtering = $derived(searching || tagsOn > 0);
  const sortItems = () => SORTS.map(([k, label]) => ({ label, checked: sort === k, run: () => { sort = k; remember('periscope-host-sort', k); } }));
  const viewItems = () => [...VIEWS.map(([k, label, icon]) => ({ label, icon, checked: viewChoice === k, run: () => { viewChoice = k; remember('periscope-view', k); } })),
    '-',
    { label: t('settingsPreviews'), checked: showPreviews, multi: true, run: () => { showPreviews = !showPreviews; remember('periscope-previews', showPreviews ? '1' : '0'); } },
    { label: t('settingsShowGroups'), checked: showGroups, multi: true, run: () => { showGroups = !showGroups; remember('periscope-groups', showGroups ? '1' : '0'); } }];

  function clearFilters() {
    query = '';
    show = 'all';
    kinds = [];
  }

  // ---- Connecting and waking ----
  // A wake under way (see WakeFlow): a computer or a saved host, while its
  // router's sign-in is asked for and the dialog waits for it.
  let flow = $state(null);
  function wakeDevice(d, mode = 'wake') { flow = { device: d, mode }; }
  function wakeHost(h, mode = 'wake', view) { flow = { host: h, mode, view }; }
  function flowDone(result) {
    const f = flow;
    flow = null;
    if (f.device) {
      if (result === 'waiting') watchDevice(f.device);
      else if (result === 'awake' || result === 'connect' || result === 'up' || result === 'anyway') {
        loadDevices();
        if (result !== 'awake') openSession(`/connect/${f.device.id}`, f.device.id);
      }
      return;
    }
    const h = f.host;
    if (result === 'waiting') watchHost(h);
    else if (result === 'awake') reach = { ...reach, [h.id]: true };
    else if (result === 'up' || result === 'anyway' || result === 'connect') {
      if (result !== 'anyway') reach = { ...reach, [h.id]: true };
      onOpenHost(h, f.view);
    }
  }
  // Restarted from its card: its card shows the steps, and once it's back
  // that's said with Connect, or that it hasn't come back (the server's
  // word, restart.rs; the app's the same).
  async function watchRestart(d) {
    const since = Date.now();
    while (Date.now() - since < 32 * 60_000) {
      await new Promise((ok) => setTimeout(ok, 2000));
      const x = await api('GET', `/devices/${d.id}`).catch(() => undefined);
      if (!x || restartWaiting(x.restart)) continue;
      loadDevices();
      // Let go of by the server: back only if it's online (the app's the same).
      if (restartPhaseNow(x.restart, x.online) === 'back') toast(t('restartBack', { host: d.name }), { action: { label: t('commonConnect'), run: () => openSession(`/connect/${d.id}`, d.id) } });
      else toast(t('restartLate', { host: d.name }), { ms: 10000, error: true });
      return;
    }
  }
  // After a wake whose dialog was closed early: checks every couple of
  // seconds until it's up (then says so, with Connect) or a minute and a half
  // goes by (then says it hasn't, with Wake Again).
  async function watchDevice(d) {
    const since = Date.now();
    woke = { ...woke, [d.id]: since };
    let up = false;
    while (Date.now() - since < 90_000 && woke[d.id] === since) {
      await new Promise((ok) => setTimeout(ok, 2000));
      up = await deviceUp(d.id);
      if (up) break;
    }
    if (woke[d.id] !== since) return;
    woke = { ...woke, [d.id]: 0 };
    loadDevices();
    if (up) toast(t('hostsAwake', { host: d.name }), { action: { label: t('commonConnect'), run: () => openSession(`/connect/${d.id}`, d.id) } });
    else toast(t('hostsNotAwake', { host: d.name }), { ms: 10000, action: { label: t('hostsWakeAgain'), run: () => wakeDevice(d) } });
  }
  // After a bulk Wake: the computers it went for say Waking on their cards
  // until they're online (the list is fetched every 5 s anyway), and one
  // notice says how it ended, as the app's. One alone, as a single wake.
  async function watchWoken(ids) {
    const ds = (devices ?? []).filter((d) => ids.includes(d.id));
    if (ds.length === 1) return watchDevice(ds[0]);
    if (!ds.length) return;
    const since = Date.now();
    woke = { ...woke, ...Object.fromEntries(ds.map((d) => [d.id, since])) };
    const isOn = (d) => (devices ?? []).some((x) => x.id === d.id && x.online);
    while (Date.now() - since < 90_000 && !ds.every(isOn)) await new Promise((ok) => setTimeout(ok, 2000));
    // Those woken again since are watched by that wake.
    const mine = ds.filter((d) => woke[d.id] === since);
    if (!mine.length) return;
    woke = { ...woke, ...Object.fromEntries(mine.map((d) => [d.id, 0])) };
    const late = mine.filter((d) => !isOn(d));
    if (!late.length) toast(t('bulkWakeAwake', { count: mine.length }));
    else toast(t('bulkWakeLate', { names: andList(late.map((d) => d.name)), count: late.length }), { ms: 10000, action: { label: t('hostsWakeAgain'), run: () => { bulkFor = { devices: late, hosts: [] }; bulk = 'wake'; } } });
  }
  async function watchHost(h) {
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
    if (up) toast(t('hostsAwake', { host: h.label }), { action: { label: t('commonConnect'), run: () => onOpenHost(h) } });
    else toast(t('hostsNotAwake', { host: h.label }), { ms: 10000, action: { label: t('hostsWakeAgain'), run: () => wakeHost(h) } });
  }

  // Connect to a computer that's on: someone else using it is asked about
  // first (their session would end); one this browser shows already is
  // brought forward.
  let inUse = $state(null);
  function connectTo(d) {
    if (connectChoice(d, tabOpenFor(d.id)) === 'ask') inUse = d;
    else openSession(`/connect/${d.id}`, d.id);
  }

  // The card's own action: Connect, waking it first when it's asleep; a
  // computer that's off and can't be woken opens its page.
  async function connect(it) {
    // Already being woken: once is enough.
    if (it.waking) return;
    const d = it.device;
    if (d) {
      if (d.online) connectTo(d);
      else if (d.can_wake && d.manage) wakeDevice(d, 'connect');
      else onOpen(d.id);
      return;
    }
    openHost(it.host);
  }
  async function openHost(h, view) {
    if (h.mine && h.options?.mac && reach[h.id] !== true) {
      const up = await isUp(h);
      reach = { ...reach, [h.id]: up };
      if (!up) return wakeHost(h, 'connect', view);
    }
    onOpenHost(h, view);
  }

  // ---- Agent updates ----
  let updating = $state({});
  const updatingAt = {};
  // "Updating…" until the agent says something, then what it says; if it
  // never does (it restarted at once, or went back to the old build), the
  // button is there again.
  $effect(() => {
    for (const d of devices ?? []) {
      if (updating[d.id] && ((!d.update && Date.now() - (updatingAt[d.id] ?? 0) > 12000) || d.agent !== 'behind')) {
        updating = { ...updating, [d.id]: false };
      }
    }
  });
  async function update(d) {
    updating = { ...updating, [d.id]: true };
    updatingAt[d.id] = Date.now();
    try {
      await api('POST', '/deploy/update', { devices: [d.id] });
    } catch (e) {
      toast(e.message, { error: true });
      updating = { ...updating, [d.id]: false };
    }
  }

  // ---- Saved hosts: edit, favorite, duplicate, delete ----
  let editing = $state(null);
  // Wake-on-LAN, as the app's Wake screen: your saved hosts with a MAC and
  // the computers you may wake, then your hosts that need one.
  let wakeOpen = $state(false);
  const wakeReady = $derived([
    ...(devices ?? []).filter((d) => d.can_wake && d.manage && !d.temporary).map((d) => ({
      key: `d:${d.id}`, name: d.name, sub: d.macs?.[0] ?? (d.machine?.addresses ?? []).find((x) => x.mac)?.mac ?? '',
      status: d.online ? 'online' : 'asleep', wake: () => { wakeOpen = false; wakeDevice(d); },
    })),
    ...(hosts ?? []).filter((h) => h.mine && h.options?.mac).map((h) => ({
      key: `h:${h.id}`, name: h.label || h.address, sub: h.options.mac, status: hostStatus(h), wake: () => { wakeOpen = false; wakeHost(h); },
    })),
  ]);
  const wakeNotSetUp = $derived((hosts ?? []).filter((h) => h.mine && !h.options?.mac).map((h) => ({
    key: `h:${h.id}`, name: h.label || h.address, sub: `${h.address}${h.port ? `:${h.port}` : ''}`, setUp: () => { wakeOpen = false; editing = h; },
  })));
  let routerForm = $state(false);
  let backTo = $state(null);
  let deleting = $state(null);
  let importing = $state(false);
  let busy = $state(false);
  const blank = () => ({ id: null, label: '', protocol: 'ssh', address: '', port: 22, username: '', group: '', auth: 'auto', options: {}, mine: true, shared: false, shared_with: [] });
  // Sent here from Account > Wake Routers: a new router to add, filled in as
  // the app does (a guess at its address, port 22, admin), or a router's
  // host to edit. Either way the form goes back there when it's done.
  function fromAccount() {
    const add = handoff.add;
    const editId = handoff.edit;
    handoff.add = handoff.edit = null;
    if (add) {
      backTo = '/account';
      routerForm = true;
      editing = { ...blank(), label: t('wakeRouterLabel'), address: routerAddressNear(add.near), port: 22, username: 'admin', options: { notes: ROUTER_NOTE } };
    } else if (editId) {
      const h = hosts?.find((x) => x.id === editId && x.mine);
      if (h) {
        backTo = '/account';
        editing = h;
      }
    }
  }
  function editorClosed(saved) {
    editing = null;
    routerForm = false;
    if (saved) loadHosts();
    if (backTo) {
      const to = backTo;
      backTo = null;
      goTo(to);
    }
  }
  async function toggleFavorite(h) {
    const options = { ...(h.options ?? {}) };
    if (options.favorite === true) delete options.favorite;
    else options.favorite = true;
    try {
      await api('PUT', `/hosts/${h.id}`, { label: h.label, protocol: h.protocol, address: h.address, port: h.port, username: h.username ?? '', group: h.group ?? '', auth: h.auth || 'auto', options, expected: h.modified });
    } catch (e) {
      toast(e.message, { error: true });
    }
    await loadHosts();
  }
  // A copy, as the app's Duplicate: the same machine and choices under
  // "{name} Copy", not a favorite, not shared, never opened.
  async function duplicate(h) {
    const options = { ...(h.options ?? {}) };
    delete options.favorite;
    try {
      const label = [...`${h.label} Copy`].slice(0, 60).join('');
      const { id } = await api('POST', '/hosts', { label, protocol: h.protocol, address: h.address, port: h.port, username: h.username ?? '', group: h.group ?? '', auth: h.auth || 'auto', options });
      await loadHosts();
      const copy = hosts?.find((x) => x.id === id);
      toast(t('computersDuplicated', { name: label }), copy ? { action: { label: t('commonEdit'), run: () => (editing = copy) } } : {});
    } catch (e) {
      toast(e.message, { error: true });
    }
  }
  async function deleteHost(h, close) {
    busy = true;
    try {
      await api('DELETE', `/hosts/${h.id}`);
      // Deleted from its editor: that goes too.
      if (editing?.id === h.id) editing = null;
      toast(t('computersHostDeleted', { name: h.label }));
      await loadHosts();
    } catch (e) {
      toast(e.message, { error: true });
    }
    close();
    busy = false;
  }
  // Your hosts as a file (no passwords or keys: the server has none).
  function exportAll() {
    const mine = (hosts ?? []).filter((h) => h.mine);
    if (!mine.length) return toast(t('exportHostsNone'));
    const url = URL.createObjectURL(new Blob([exportHosts(mine)], { type: 'application/json' }));
    const a = Object.assign(document.createElement('a'), { href: url, download: `periscope-hosts-${new Date().toISOString().slice(0, 10)}.json` });
    document.body.append(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
    toast(t('exportHostsSaved', { count: mine.length }));
  }

  // ---- Computers: share, remove, many at once ----
  let sharing = $state(null);
  let removing = $state(null);
  let picked = $state({});
  // Your own saved hosts picked too, by id (theirs, not the computers').
  let pickedHosts = $state({});
  let bulk = $state(null);
  // One card's (its menu, Move All): what the dialog acts on, in place of
  // what's picked.
  let bulkFor = $state(null);
  // What Select All takes: what can be seen, not what's folded away.
  const unfolded = $derived(sections.filter((sec) => !shut(sec)).flatMap((sec) => sec.items));
  const tickable = $derived(unfolded.map((it) => it.device).filter((d) => d && d.manage && !d.temporary));
  const tickableHosts = $derived(unfolded.map((it) => it.host).filter((h) => h?.mine));
  // Only what's shown: a filter hides the rest, and acting on what can't be
  // seen would surprise.
  const chosen = $derived(shownDevices.filter((d) => picked[d.id] && d.manage));
  const chosenHosts = $derived(shownHosts.filter((h) => pickedHosts[h.id] && h.mine));
  // Run Command for the picked computers it's offered for (the server's
  // word: theirs to manage, and on for the server), as the app's bar.
  const runnable = $derived(chosen.filter((d) => d.commands != null));
  let runningOn = $state(null);
  const pickedCount = $derived(chosen.length + chosenHosts.length);
  const selecting = $derived(pickedCount > 0);
  function pickAll() {
    const next = { ...picked };
    for (const d of tickable) next[d.id] = true;
    picked = next;
    const hostsNext = { ...pickedHosts };
    for (const h of tickableHosts) hostsNext[h.id] = true;
    pickedHosts = hostsNext;
  }
  function clearPicks() {
    picked = {};
    pickedHosts = {};
  }
  // Every group a thing can move to: the computers' and your hosts'.
  const allGroups = $derived([...new Set([...(devices ?? []).filter((d) => d.mine && !d.temporary).map((d) => d.group),
    ...(hosts ?? []).filter((h) => h.mine && h.group).map((h) => h.group)])].filter(Boolean).sort((a, b) => a.localeCompare(b)));
  function moveOne({ devices: ds = [], hosts: hs = [] }) {
    const one = ds[0] ?? hs[0];
    bulkFor = { devices: ds, hosts: hs, current: ds.length + hs.length === 1 ? (ds[0] ? ds[0].group : one.group || null) : undefined };
    bulk = 'move';
  }

  // A saved host dragged onto a group's heading moves there, as in the app
  // (the menus and the selection do the same without a mouse).
  const fine = matchMedia('(pointer: fine)').matches;
  let dragged = $state(null);
  let dropOn = $state(null);
  const takes = (sec) => !!dragged && (sec.group !== undefined || sec.loose) && (sec.group ?? '') !== (dragged.group ?? '');
  async function dropIn(sec) {
    const h = dragged;
    dragged = dropOn = null;
    if (!h) return;
    const group = sec.group ?? '';
    try {
      const r = await api('POST', '/hosts/bulk', { ids: [h.id], action: 'move', group });
      if (!r.results[0]?.ok) throw new Error(r.results[0]?.message ?? t('computersNotMoved'));
      toast(group ? t('bulkMovedTo', { group }) : t('bulkMovedOut'));
      loadHosts();
    } catch (e) {
      toast(e.message, { error: true });
    }
  }

  // ---- Groups: rename (computers and hosts alike), ungroup, share ----
  let renamingGroup = $state(null);
  let sharingFolder = $state(null);
  let groupError = $state('');
  const hostsIn = (g) => (hosts ?? []).filter((h) => h.mine && h.group === g);
  // Only your own: an admin's rename never moves someone else's computers.
  const devicesIn = (g) => (devices ?? []).filter((d) => d.mine && !d.temporary && d.group === g);
  // Its saved hosts, then its computers; either may fail on its own, so the
  // list is fetched again whatever happened (a retry then only does what's
  // left), and a computer that didn't move is named.
  async function renameGroup(from, to, close) {
    busy = true;
    groupError = '';
    try {
      if (hostsIn(from).length) await api('PUT', '/hosts-folders/rename', { from, to });
      const ids = to ? devicesIn(from).map((d) => d.id) : [];
      const r = ids.length ? await api('POST', '/devices/bulk', { action: 'move', ids, group: to }) : null;
      const stuck = (r?.results ?? []).filter((x) => !x.ok);
      if (collapsed.has(`g:${from}`)) { fold(`g:${from}`, false); if (to) fold(`g:${to}`, true); }
      if (stuck.length) {
        const why = stuck.map((x) => `${x.name}: ${x.message}`).join(' ');
        if (close) groupError = why; else toast(why, { error: true });
      } else {
        close?.();
        toast(to ? t('computersGroupRenamed', { from, to }) : t('computersGroupUngrouped', { group: from }));
      }
    } catch (e) {
      if (close) groupError = e.message;
      else toast(e.message, { error: true });
    } finally {
      await Promise.all([loadHosts(), loadDevices()]);
    }
    busy = false;
  }
  const folderOf = (name) => folders.find((f) => f.name === name) ?? { name, shared: false, shared_with: [] };
  function shareFolder(name) {
    sharingFolder = { ...folderOf(name), shared_with: [...folderOf(name).shared_with] };
  }
  // One saved host, from its menu, as the app's Share.
  let sharingHost = $state(null);
  function looseMenu(sec) {
    const mine = sec.items.map((i) => i.host).filter((h) => h?.mine);
    return mine.length ? [{ label: t('hostsMoveAll'), icon: 'squares-four', run: () => moveOne({ hosts: mine }) }] : [];
  }
  function groupMenu(sec) {
    const items = [{ label: t('hostsGroupRename'), icon: 'pencil-simple', run: () => { groupError = ''; renamingGroup = { from: sec.group, to: sec.group }; } }];
    if (hostsIn(sec.group).length) {
      items.push({ label: t('hostsGroupUngroup'), icon: 'selection-slash', run: () => renameGroup(sec.group, '') });
      items.push({ label: t('hostsGroupShare'), icon: 'share-network', run: () => shareFolder(sec.group) });
    }
    return items;
  }

  // Power, as the app's card menu has it: a computer through its own agent
  // (PowerDialog), or, while that can't be asked, through a saved SSH login
  // at the machine's address, which comes from its page.
  let powering = $state(null);
  let poweringDevice = $state(null);
  async function powerDevice(d) {
    poweringDevice = d;
    if (['all', 'restart'].includes(agentPowerFor(d))) {
      powering = computerPowerHost(d);
      return;
    }
    // Its own address on its network (as wake picks it), never the one it
    // reaches the server from: with none, no SSH way is offered.
    let page = null;
    try {
      page = await api('GET', `/devices/${d.id}`);
    } catch {}
    powering = computerPowerHost(d, page);
  }

  // ---- Each card's menu: the app's sheet, in the same order ----
  function menuFor(it) {
    const d = it.device;
    if (d) {
      const items = [];
      if (d.online) items.push({ label: t('commonConnect'), icon: 'plugs-connected', run: () => connectTo(d) });
      // As its page has it: files unattended, and not a help session's.
      if (d.online && d.about?.files && d.access === 'unattended' && !d.temporary) items.push({ label: t('navFiles'), icon: 'folder-open', run: () => onOpenFiles(d.id) });
      if (!d.online && d.can_wake && d.manage) items.push({ label: t('commonWake'), icon: 'lightning', run: () => wakeDevice(d) });
      if (d.manage && !d.temporary) items.push({ label: t('powerMenu'), icon: 'plug-charging', run: () => powerDevice(d) });
      if (items.length) items.push('-');
      items.push({ label: t('hostComputerPage'), icon: 'identification-card', run: () => onOpen(d.id) });
      if (d.manage && !d.temporary) {
        items.push({ label: t('hostMoveToGroup'), icon: 'squares-four', run: () => moveOne({ devices: [d] }) });
        items.push({ label: t('commonShare'), icon: 'share-network', run: () => (sharing = d) });
      }
      if (admin && d.agent === 'behind' && d.online && !agentUpdating(d, updating[d.id])) items.push({ label: t('bulkUpdate'), icon: 'arrow-circle-up', run: () => update(d) });
      // Picked with others, to act on together, as the app's menu starts it.
      if (d.manage && !d.temporary) items.push({ label: t('hostsSelect'), icon: 'check-square', run: () => (picked = { ...picked, [d.id]: true }) });
      if (d.manage) items.push('-', { label: d.temporary ? t('hostEndHelpSession') : t('bulkRemove'), icon: d.temporary ? 'phone-disconnect' : 'minus-circle', danger: true, run: () => (removing = d) });
      return items;
    }
    const h = it.host;
    const items = [{ label: t('commonConnect'), icon: 'plugs-connected', run: () => openHost(h) }];
    // What the server lets anyone it's shared with do (gateway.rs usable_host),
    // as the app's menu: its files (a desktop's over SSH on the same machine)
    // and Power, each signed in to with one's own password. Wake is the
    // owner's: the MAC isn't shown to others.
    // An SFTP host opens its files already: no Files of its own, as the app's.
    if (h.protocol !== 'sftp') items.push({ label: t('navFiles'), icon: 'folder-open', run: () => openHost(h, 'files') });
    // Yours with no MAC yet: Set Up Wake-on-LAN (its editor), as the app's.
    if (h.mine && !h.options?.mac) items.push({ label: t('hostSetUpWake'), icon: 'wrench', run: () => (editing = h) });
    else if (h.mine && h.options?.mac && reach[h.id] !== true) items.push({ label: t('commonWake'), icon: 'lightning', run: () => wakeHost(h) });
    items.push({ label: t('powerMenu'), icon: 'plug-charging', run: () => { poweringDevice = null; powering = h; } });
    if (!h.mine) return items;
    items.push('-',
      { label: h.options?.favorite ? t('hostUnfavorite') : t('hostFavorite'), icon: h.options?.favorite ? 'star-fill' : 'star', run: () => toggleFavorite(h) },
      { label: t('hostMoveToGroup'), icon: 'squares-four', run: () => moveOne({ hosts: [h] }) },
      { label: t('hostsSelect'), icon: 'check-square', run: () => (pickedHosts = { ...pickedHosts, [h.id]: true }) },
      '-',
      { label: t('commonEdit'), icon: 'pencil-simple', run: () => (editing = h) },
      { label: t('commonDuplicate'), icon: 'copy-simple', run: () => duplicate(h) },
      { label: t('commonShare'), icon: 'share-network', run: () => (sharingHost = h) },
      '-', { label: t('commonDelete'), icon: 'trash', danger: true, run: () => (deleting = h) });
    return items;
  }

  // ---- Adding ----
  let choosing = $state(false);
  let addingComputer = $state(false);
  let helping = $state(false);
  // I Have a Helper Invite (from Help Someone): its link pasted in.
  let inviting = $state(false);
  // A new server with no computers yet, for an admin: the first page is
  // adding this one, until it's in (or set aside).
  let firstRun = $state(false);
  let firstChecked = false;
  $effect(() => {
    if (firstChecked || !devices || !hosts) return;
    firstChecked = true;
    firstRun = admin && devices.length === 0 && hosts.length === 0;
  });
  // It gives way to whatever's added: a saved host, or a computer that
  // isn't the one it's waiting on (that one it shows as in, with Connect).
  let firstPage = $state();
  let firstJoined = $state(false);
  $effect(() => {
    if (!firstRun) return;
    if (hosts?.length) { firstRun = false; return; }
    if (!devices?.length || firstJoined || !firstPage) return;
    untrack(() => firstPage.check()).then((mine) => {
      if (mine) firstJoined = true;
      else firstRun = false;
    });
  });
  // Which way Add Computer opens: this computer, or another.
  let addingWhere = $state('this');

  function choose(what) {
    choosing = false;
    if (what === 'computer') addingComputer = true;
    else if (what === 'host') editing = blank();
    else if (what === 'import') importing = true;
  }

  // What the command bar chose (see command-intent), once the lists are
  // in: done as the card's menu does it.
  $effect(() => {
    const it = commandIntent.value;
    if (!it || !devices || !hosts) return;
    commandIntent.value = null;
    // Asked for a moment ago, not left over from a list that didn't load.
    if (Date.now() - it.at > 15000) return;
    untrack(() => {
      if ('add' in it) {
        if (!gateway) return;
        // user@host:port as typed, in its fields ([IPv6] without its
        // brackets, which are only how a port is told from it).
        const m = /^(?:([^@\s]+)@)?(?:\[([0-9a-fA-F:]+)\]|([^:\s]+))(?::(\d{1,5}))?$/.exec(it.add);
        const port = m?.[4] ? Number(m[4]) : null;
        editing = { ...blank(), ...(m ? { address: m[2] ?? m[3], username: m[1] ?? '', ...(port && port <= 65535 ? { port } : {}) } : {}) };
        return;
      }
      const [kind, raw] = it.key.split(':');
      const id = Number(raw);
      const d = kind === 'd' ? devices.find((x) => x.id === id) : null;
      const h = kind === 'h' ? hosts.find((x) => x.id === id) : null;
      if (!d && !h) return;
      const item = d ? deviceItem(d) : hostItem(h);
      if (it.verb === 'connect') connect(item);
      else if (it.verb === 'wake') d ? wakeDevice(d) : wakeHost(h);
      else if (it.verb === 'files') d ? onOpenFiles(d.id) : openHost(h, 'files');
      else if (it.verb === 'page' && d) onOpen(d.id);
      else if (it.verb === 'share') d ? (sharing = d) : (sharingHost = h);
    });
  });

  // N adds a host (the app's Ctrl+N); / is the command bar (Shell).
  $effect(() => {
    const key = (e) => {
      if (notForShortcuts(e) || editing) return;
      if ((e.key === 'n' || e.key === 'N') && !e.shiftKey && gateway) {
        e.preventDefault();
        editing = blank();
      }
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  });
</script>

{#snippet agentBadgeCell(it)}
  {@const d = it.device}
  {@const b = d ? agentBadge(d, { admin, updating: updating[d.id] }) : null}
  <!-- Its agent is older than the server's: an admin updates it here (it
       restarts once nobody's using it); anyone sees it (lib/updates.js, as
       the app's card). -->
  {#if b?.action}
    <button class="badge" type="button" title={b.tip} onclick={() => update(d)}><Icon name="arrow-circle-up" size={14} />{b.text}</button>
  {:else if b}
    <span class="badge" title={b.tip ?? undefined}>{b.text}</span>
  {/if}
  <!-- Restarting through Power, and Safe Mode (restart.js; the app's card
       the same). -->
  {#if restartWaiting(d?.restart)}
    <span class="badge">{t('restartCard')}: {d.restart.phase === 'starting' ? t('restartStepUp') : t('restartStepDown')}</span>
  {/if}
  {#if d?.safe_mode}
    <span class="badge" title={t('safeModeTip', { host: d.name })}><Icon name="toolbox" size={14} />{t('safeModeChip')}</span>
  {/if}
{/snippet}

<PageHead title={t('navHosts')} intro={summary}>
  {#snippet actions()}
    {#if wakeReady.length || wakeNotSetUp.length}
      <button class="button label-wide" type="button" title={t('wakeScreenTitle')} aria-label={t('commonWake')} onclick={() => (wakeOpen = true)}><Icon name="lightning" size={18} /><span class="label">{t('commonWake')}</span></button>
    {/if}
    <button class="button label-wide" type="button" aria-label={t('serverHelpSomeone')} title={t('serverHelpSomeone')} onclick={() => (helping = true)}><Icon name="headset" size={18} /><span class="label">{t('serverHelpSomeone')}</span></button>
    {#if !nothing}
      <button class="button primary label-wide" type="button" aria-label={t('hostsAddChoose')} title={t('hostsAddChoose')} onclick={() => (choosing = true)}><Icon name="plus" size={18} /><span class="label">{t('hostsAddChoose')}</span></button>
    {/if}
  {/snippet}
</PageHead>

{#if error && devices}<LoadError {error} onRetry={loadDevices} />{/if}
{#if hostError}<LoadError error={hostError} onRetry={loadHosts} />
{:else if gateway === null && gatewayError}<LoadError error={gatewayError} onRetry={onRetryGateway} />{/if}

{#if !devices || !hosts}
  {#if error}<LoadError {error} onRetry={loadDevices} />{:else}<Spinner />{/if}
{:else if firstRun}
  <!-- A new server, for an admin: add the computer this is open on. -->
  <FirstComputer bind:this={firstPage} owner={user.id} onConnect={(id) => { firstRun = false; loadDevices(); openSession(`/connect/${id}`, id); }}
    onDone={() => { firstRun = false; loadDevices(); }}
    onAnother={() => { addingWhere = 'other'; addingComputer = true; }}
    onMany={() => { history.pushState(null, '', '/deploy'); dispatchEvent(new PopStateEvent('popstate')); }}
    onHost={gateway ? () => (editing = blank()) : null} />
{:else if nothing}
  <!-- Nothing yet: the choices themselves, not a button that opens them. -->
  <div class="first">
    <Logo size={64} />
    <h2>{t('hostsEmptyTitle')}</h2>
    <p class="muted">{t('hostsEmptyBody')}</p>
    {@render choices()}
  </div>
{:else}
  <div class="tools">
    <label class="search">
      <span class="visually-hidden">{t('computersSearch')}</span>
      <Icon name="magnifying-glass" size={18} />
      <input type="search" placeholder={t('computersSearch')} bind:value={query}
        title={t('computersSearchTip')}>
    </label>
    {#if !narrow}
      <Segmented label={t('hostsStatus')} value={show} onchange={(v) => (show = v)} small
        options={STATUS.map(([value, label]) => ({ value, label }))} />
    {/if}
    <div class="menus">
      <!-- A phone: Status as a menu, as the app's, so the filters are one row. -->
      {#if narrow}
        <MenuButton label={t('hostsStatus')} icon="funnel" text={show === 'all' ? t('hostsStatus') : STATUS.find(([k]) => k === show)[1]} on={show !== 'all'} align="start"
          items={STATUS.map(([k, label]) => ({ label, checked: show === k, run: () => (show = k) }))} />
      {/if}
      {#if presentKinds.length > 1}
        <MenuButton label={t('hostsType')} icon={kinds.length === 1 ? KINDS.find(([k]) => k === kinds[0])[2] : 'shapes'} text={kinds.length ? KINDS.filter(([k]) => kinds.includes(k)).map(([, l]) => l).join(', ') : t('hostsType')} on={kinds.length > 0} align="start"
          items={presentKinds.map(([k, label, icon]) => ({ label, icon, checked: kinds.includes(k), multi: true,
            run: () => (kinds = kinds.includes(k) ? kinds.filter((x) => x !== k) : [...kinds, k]) }))} />
      {/if}
      <!-- Many tags, or a phone: one Tags menu; a few, chips below. -->
      {#if allTags.length > TAG_CHIPS || (narrow && allTags.length)}
        <MenuButton label={t('hostsTags')} icon="tag" text={tagsOn === 1 ? t('hostsTagFilter', { tag: allTags.find(tagOn) }) : tagsOn ? t('hostsTagsCount', { count: tagsOn }) : t('hostsTags')} on={tagsOn > 0} align="start"
          items={[...allTags.map((tag) => ({ label: tag, checked: tagOn(tag), multi: true, run: () => flipTag(tag) })),
            ...(tagsOn ? ['-', { label: t('hostsClearTags'), icon: 'x', run: clearTags }] : [])]} />
      {/if}
      {#if narrow}
        <!-- A phone: Sort and View in one menu, as the app's. -->
        <MenuButton label={t('hostsSortAndView')} icon="sort-ascending" align="end"
          items={[{ heading: t('hostsSort') }, ...sortItems(), '-', { heading: t('hostsView') }, ...viewItems()]} />
      {:else}
        <MenuButton label={t('hostsSort')} icon="sort-ascending" text={SORTS.find(([k]) => k === sort)[1]} align="start" items={sortItems()} />
        <MenuButton label={t('hostsView')} icon={VIEWS.find(([k]) => k === viewChoice)[2]} text={VIEWS.find(([k]) => k === viewChoice)[1]} align="start" items={viewItems()} />
      {/if}
      <!-- Whenever something narrows the list, the way back to all of it,
           as the app's. -->
      {#if filtering}
        <button type="button" class="button small text" onclick={clearFilters}><Icon name="x" size={16} />{t('hostsClearFilters')}</button>
      {/if}
      <!-- Export (Import is under Add, as the app's); on a phone, Recheck
           All too (an installed app has no reload, and the app's phone list
           is pulled down for it). -->
      {#if gateway || (narrow && (devices?.length || hosts?.length))}
        <MenuButton label={t('commonMore')} icon="dots-three-vertical" align="end" items={[
          ...(gateway ? [{ label: t('exportHosts'), icon: 'tray-arrow-up', run: exportAll }] : []),
          ...(narrow && (devices?.length || hosts?.length) ? [...(gateway ? ['-'] : []), { label: t('hostsRecheckAll'), icon: 'arrow-clockwise', run: recheckAll }] : []),
        ]} />
      {/if}
      <!-- A wide window rechecks with a button, as the app's. -->
      {#if !narrow && (devices?.length || hosts?.length)}
        <button type="button" class="icon recheck" title={t('hostsRecheckAll')} aria-label={t('hostsRecheckAll')} disabled={rechecking} onclick={recheckAll}>
          {#if rechecking}<span class="spinner small" aria-hidden="true"></span>{:else}<Icon name="arrow-clockwise" size={18} />{/if}
        </button>
      {/if}
    </div>
  </div>

  {#if !narrow && allTags.length && allTags.length <= TAG_CHIPS}
    <div class="chips" role="group" aria-label={t('hostsTags')}>
      {#each allTags as tag (tag)}
        <button type="button" class="chip" class:on={tagOn(tag)} aria-pressed={tagOn(tag)} onclick={() => flipTag(tag)}>{tag}</button>
      {/each}
      {#if tagsOn}<button type="button" class="button small text" onclick={clearTags}>{t('hostsClearTags')}</button>{/if}
    </div>
  {/if}

  {#if !count}
    <Empty compact icon="magnifying-glass" title={t('computersNoMatch')}>
      {t('activityNoMatchBody')}
      {#snippet action()}<button class="button" type="button" onclick={clearFilters}>{t('hostsClearFilters')}</button>{/snippet}
    </Empty>
  {:else}
    {#each sections as sec (sec.key)}
      {#if sec.title}
        <!-- As the app's group heading: folds away on a click, its count,
             and (for your own) Rename, Ungroup and Share behind the "…". -->
        <!-- svelte-ignore a11y_no_static_element_interactions -->
        <div class="folder" class:drop={dropOn === sec.key}
          ondragover={(e) => { if (takes(sec)) { e.preventDefault(); e.dataTransfer.dropEffect = 'move'; dropOn = sec.key; } }}
          ondragleave={(e) => { if (!e.currentTarget.contains(e.relatedTarget) && dropOn === sec.key) dropOn = null; }}
          ondrop={(e) => { if (takes(sec)) { e.preventDefault(); dropIn(sec); } }}>
          <h2>
            <button class="fold" type="button" aria-expanded={!shut(sec)} disabled={searching}
              title={searching ? undefined : shut(sec) ? t('hostsGroupExpand', { group: sec.title }) : t('hostsGroupCollapse', { group: sec.title })} onclick={() => fold(sec.key, !shut(sec))}>
              <span class="chev" class:shut={shut(sec)}><Icon name="caret-down" size={20} /></span>
              <span class="name">{sec.title}</span>
              <span class="count" aria-label={t('hostsCount', { count: sec.items.length })}>{sec.items.length}</span>
            </button>
          </h2>
          {#if sec.group && hostsIn(sec.group).length && (folderOf(sec.group).shared || folderOf(sec.group).shared_with.length)}
            <span class="pill">{folderOf(sec.group).shared ? t('computersGroupSharedEveryone') : t('computersGroupSharedWith', { count: folderOf(sec.group).shared_with.length })}</span>
          {/if}
          <span class="rule" aria-hidden="true"></span>
          {#if sec.group}<MenuButton label={t('computersGroupActions', { group: sec.group })} icon="dots-three-vertical" items={groupMenu(sec)} />
          {:else if sec.loose && looseMenu(sec).length}<MenuButton label={t('computersSectionActions', { name: sec.title })} icon="dots-three-vertical" items={looseMenu(sec)} />{/if}
        </div>
        {#if sec.sub && !shut(sec)}<p class="folder-sub"><Icon name="arrows-clockwise" size={14} /><span>{sec.sub}</span></p>{/if}
      {/if}
      {#if !shut(sec)}
        <div class={view} role={view === 'compact' ? 'table' : view === 'list' ? 'list' : undefined} aria-label={sec.title || t('navHosts')}>
          {#each sec.items as it (it.key)}
            {@const d = it.device}
            <ComputerCard item={it} {view} previews={showPreviews} menu={menuFor(it)} {selecting} slot={tickable.length + tickableHosts.length > 0}
              picked={d ? !!picked[d.id] : !!pickedHosts[it.host.id]}
              onPick={d ? (d.manage && !d.temporary ? (on) => (picked = { ...picked, [d.id]: on }) : null)
                : it.host.mine ? (on) => (pickedHosts = { ...pickedHosts, [it.host.id]: on }) : null}
              drag={fine && !selecting && !d && it.host.mine ? { start: () => (dragged = it.host), end: () => (dragged = dropOn = null) } : null}
              onConnect={() => connect(it)}
              onWake={d ? (d.can_wake && d.manage ? () => wakeDevice(d) : null) : it.host.mine && it.host.options?.mac ? () => wakeHost(it.host) : null}
              onPage={d ? () => onOpen(d.id) : null}
              onTag={flipTag} {tagOn} extra={agentBadgeCell} fresh={!!(d && joined[d.id])} />
          {/each}
        </div>
      {/if}
    {/each}
  {/if}
{/if}

{#if selecting}
  <div class="bar" role="toolbar" aria-label={t('computersSelectedActions', { count: pickedCount })}>
    <!-- Clear first, then the count, as the app's bar (Cancel comes first). -->
    <button class="icon clear" type="button" aria-label={t('computersClearSelection')} title={t('computersClearSelection')} onclick={clearPicks}><Icon name="x-circle" size={18} /></button>
    <span class="sel">{t('computersSelected', { count: pickedCount })}</span>
    {#if pickedCount < tickable.length + tickableHosts.length}<button class="button small" type="button" onclick={pickAll}>{t('hostsSelectAll')}</button>{/if}
    <!-- What only computers do shows when computers are picked. -->
    {#if chosen.length}<button class="button small" type="button" onclick={() => (bulk = 'wake')}><Icon name="lightning" size={16} />{t('bulkWake')}</button>{/if}
    <button class="button small" type="button" onclick={() => (bulk = 'move')}><Icon name="squares-four" size={16} />{t('bulkMove')}</button>
    <button class="button small" type="button" onclick={() => (bulk = 'tag_add')}><Icon name="plus" size={16} />{t('bulkTag')}</button>
    <button class="button small" type="button" onclick={() => (bulk = 'tag_remove')}>{t('bulkUntag')}</button>
    {#if admin && chosen.length}<button class="button small" type="button" onclick={() => (bulk = 'update')}><Icon name="arrow-circle-up" size={16} />{t('bulkUpdate')}</button>{/if}
    {#if runnable.length}<button class="button small" type="button" onclick={() => (runningOn = runnable.map((d) => ({ id: d.id, name: d.name })))}><Icon name="code-block" size={16} />{t('runCommand')}</button>{/if}
    {#if chosen.length && chosenHosts.length}
      <!-- Removing a computer and deleting a host are different things,
           each asked about on its own. -->
      <!-- Says why on a click, which keyboard and touch reach too. -->
      <button class="button small danger-text muted-action" type="button" aria-disabled="true" title={t('bulkMixedRemove')}
        onclick={() => toast(t('bulkMixedRemove'))}><Icon name="minus-circle" size={16} />{t('bulkRemove')}</button>
    {:else if chosen.length}
      <button class="button small danger-text" type="button" onclick={() => (bulk = 'remove')}><Icon name="minus-circle" size={16} />{t('bulkRemove')}</button>
    {:else}
      <button class="button small danger-text" type="button" onclick={() => (bulk = 'delete')}><Icon name="trash" size={16} />{t('bulkDelete')}</button>
    {/if}
  </div>
{/if}

{#snippet choices()}
  <div class="choices">
    <button type="button" class="choice" onclick={() => choose('computer')}>
      <span class="ic"><Icon name="monitor-arrow-up" size={22} /></span>
      <span class="ct"><b>{t('computersAdd')}</b><span>{t('hostsAddComputerBody')}</span></span>
    </button>
    <button type="button" class="choice" disabled={!gateway} onclick={() => choose('host')}>
      <span class="ic"><Icon name="plus" size={22} /></span>
      <span class="ct"><b>{t('hostsAdd')}</b><span>{addHostWords(gateway, gatewayError, admin)}</span></span>
    </button>
    {#if gateway}
      <button type="button" class="choice" onclick={() => choose('import')}>
        <span class="ic"><Icon name="tray-arrow-down" size={22} /></span>
        <span class="ct"><b>{t('hostsEmptyImport')}</b><span>{t('hostsImportBody')}</span></span>
      </button>
    {/if}
  </div>
{/snippet}

{#if choosing}
  <Modal title={t('hostsAddChoose')} onClose={() => (choosing = false)}>
    {#snippet children()}{@render choices()}{/snippet}
  </Modal>
{/if}

{#if runningOn}
  <RunCommand devices={runningOn} onClose={() => (runningOn = null)} />
{/if}

{#if bulk}
  <BulkDialog action={bulk} devices={bulkFor?.devices ?? chosen} hosts={bulkFor?.hosts ?? chosenHosts} groups={allGroups} current={bulkFor?.current}
    synced={!!synced}
    tags={bulk === 'tag_remove' ? [...new Set([...chosen.flatMap((d) => d.tags ?? []), ...chosenHosts.flatMap((h) => h.options?.tags ?? [])])].sort() : allTags}
    onClose={(done, woken = []) => { const one = !!bulkFor; bulk = null; bulkFor = null; if (done) { if (!one) clearPicks(); loadDevices(); loadHosts(); } if (woken.length) watchWoken(woken); }} />
{/if}

{#if flow}
  {#if flow.device}
    <WakeFlow host={{ id: flow.device.id, label: flow.device.name }} path={`/devices/${flow.device.id}/wake`} mode={flow.mode} onDone={flowDone} />
  {:else}
    <WakeFlow host={flow.host} {hosts} mode={flow.mode} onDone={flowDone} />
  {/if}
{/if}

{#if sharing}
  <ShareDialog device={sharing} {admin} onClose={(saved) => { sharing = null; if (saved) loadDevices(); }} />
{/if}

{#if removing}
  <RemoveDialog device={removing} onClose={(gone) => { if (gone) devices = devices.filter((x) => x.id !== removing.id); removing = null; }} />
{/if}

{#if helping}
  <HelpSomeone onClose={() => { helping = false; loadDevices(); }} onInvite={() => (inviting = true)} />
{/if}

{#if inviting}
  <HelperInvite onClose={() => (inviting = false)} />
{/if}

{#if inUse}
  <InUseAsk device={inUse} onCancel={() => (inUse = null)} onConnect={(how) => { const d = inUse; inUse = null; if (how === 'join') sayJoin(d.id); else sayTakeOver(d.id); openSession(`/connect/${d.id}`, d.id); }} />
{/if}

{#if addingComputer}
  <AddDevice {user} start={addingWhere} onConnect={(id) => openSession(`/connect/${id}`, id)}
    onClose={() => { addingComputer = false; addingWhere = 'this'; loadDevices(); }} />
{/if}

{#if wakeOpen}<WakeDialog ready={wakeReady} notSetUp={wakeNotSetUp} onClose={() => (wakeOpen = false)} />{/if}
{#if editing}
  <HostEditor host={editing} hosts={hosts ?? []} {user} router={routerForm} onClose={editorClosed} onStale={loadHosts}
    onOpen={(h) => { editing = null; onOpenHost(h); }} onDelete={(h) => (deleting = h)}
    onAddAgent={() => { addingWhere = 'other'; addingComputer = true; }} />
{/if}

{#if importing}
  <HostImport saved={(hosts ?? []).filter((h) => h.mine)} onClose={(n) => { importing = false; if (n) loadHosts(); }} />
{/if}

{#if deleting}
  <Modal title={t('hostsDeleteTitle', { host: deleting.label })} onClose={() => (deleting = null)}>
    {#snippet children()}
      <!-- Said to go from the app only where the app keeps the list in step
           (as Delete for several says it). -->
      <!-- What goes with it, named, as the app's question names its saved
           password, preview and port forwards. -->
      <p class="muted">{synced ? t('computersDeleteHostBody') : t('computersDeleteHostBodyLocal')}</p>
      {#if deleting.shared_with?.length}
        <p class="muted">{t('computersDeleteHostShared', { count: deleting.shared_with.length })}</p>
      {/if}
      {@const names = wakingThrough(deleting, hosts ?? [], devices ?? [])}
      {#if names.length}
        <p class="muted">{t('hostsDeleteWakeFor', { names: andList(names), count: names.length })}</p>
      {/if}
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={() => deleteHost(deleting, close)}>{t('commonDelete')}</button>
    {/snippet}
  </Modal>
{/if}

{#if renamingGroup}
  <Modal title={t('hostsGroupRenameTitle', { group: renamingGroup.from })} onClose={() => (renamingGroup = null)}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); renameGroup(renamingGroup.from, renamingGroup.to.trim(), close); }}>
        <div class="field"><label for="g-name">{t('hostsGroupName')}</label>
          <input id="g-name" bind:value={renamingGroup.to} maxlength="40" required autocomplete="off">
          <span class="field-hint">{t('computersGroupRenameHint')}</span>
        </div>
        {#if groupError}<p class="error" role="alert">{groupError}</p>{/if}
        <div class="end">
          <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
          <button class="button primary" disabled={busy || !renamingGroup.to.trim()}>{t('commonRename')}</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

{#if sharingFolder}
  <ShareSheet title={t('shareFolderTitle', { name: sharingFolder.name })} body={t('shareFolderBody')} everyoneToo owner={user.id} {admin}
    current={async () => ({ everyone: sharingFolder.shared, people: sharingFolder.shared_with })}
    onSave={({ everyone, people }) => api('PUT', '/hosts-folders/share', { name: sharingFolder.name, everyone, users: people })}
    onClose={(saved) => { sharingFolder = null; if (saved) loadHosts(); }} />
{/if}

{#if sharingHost}
  <ShareSheet title={t('shareFolderTitle', { name: sharingHost.label })} body={t('shareHostBody')} everyoneToo owner={user.id} {admin}
    current={async () => ({ everyone: !!sharingHost.shared, people: sharingHost.shared_with ?? [] })}
    onSave={({ everyone, people }) => api('PUT', `/hosts/${sharingHost.id}/shares`, { everyone, users: people })}
    onClose={(saved) => { sharingHost = null; if (saved) loadHosts(); }} />
{/if}


{#if powering}
  <PowerDialog host={powering} device={poweringDevice} onClose={() => (powering = null)}
    onDone={(_, text, restart) => { const d = poweringDevice; powering = null; if (text) toast(text); loadDevices(); if (restart && d) watchRestart(d); }} />
{/if}
<style>
  .tools { display: flex; align-items: center; gap: 10px var(--s3); margin-bottom: 14px; flex-wrap: wrap; }
  .search { display: flex; align-items: center; gap: 10px; flex: 1 1 260px; max-width: 420px; height: 40px; padding: 0 14px;
    border-radius: var(--r-md); background: var(--surface); border: 1px solid var(--border-strong); color: var(--text-3); }
  .search:focus-within { border-color: var(--accent); }
  .search input { flex-grow: 1; min-width: 0; border: 0; outline: 0; background: transparent; color: var(--text); font-size: var(--fs-body); }
  .menus { display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap; }
  /* A phone: the search, then the filters on one row, as the app's. */
  @media (max-width: 760px) {
    .tools { gap: 10px 6px; }
    .search { flex-basis: 100%; max-width: none; }
    .menus { gap: 6px; }
    .menus :global(.button.small) { padding: 0 10px; gap: 6px; }
  }
  .chips { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 14px; }
  .chip { display: inline-flex; align-items: center; min-height: 32px; padding: 0 10px; border-radius: var(--r-sm); border: 1px solid var(--border);
    background: var(--raised); color: var(--text); font: inherit; font-size: var(--fs-meta); font-weight: 500; cursor: pointer; }
  .chip:hover { border-color: var(--border-strong); }
  .chip.on { background: var(--accent-muted); border-color: color-mix(in srgb, var(--accent) 40%, transparent); color: var(--accent); font-weight: 600; }

  /* As the app's group heading: chevron, name, count, then a rule to the end. */
  .folder { display: flex; align-items: center; gap: var(--s2); margin: 22px 0 10px; min-width: 0; }
  .folder h2 { margin: 0; font-size: var(--fs-body); min-width: 0; max-width: 60%; }
  .fold { display: flex; align-items: center; gap: var(--s2); max-width: 100%; padding: var(--s1) var(--s2) var(--s1) 2px; border: 0; border-radius: var(--r-md); background: none;
    color: var(--text); font: inherit; font-weight: 600; cursor: pointer; }
  @media (pointer: coarse) { .fold { min-height: var(--min-tap); } }
  .fold:hover:not(:disabled) { background: var(--raised); }
  .fold:disabled { cursor: default; }
  .fold .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .chev { display: inline-flex; color: var(--text-2); transition: transform var(--quick) var(--ease); }
  .chev.shut { transform: rotate(-90deg); }
  @media (prefers-reduced-motion: reduce) { .chev { transition: none; } }
  .count { flex: none; padding: 1px 7px; border-radius: 99px; background: var(--high); color: var(--text-2); font-size: var(--fs-caption); font-weight: 500; }
  .pill { flex: none; padding: 1px var(--s2); border-radius: var(--r-sm); background: var(--high); color: var(--text-2); font-size: var(--fs-caption); font-weight: 600; }
  .rule { flex: 1; min-width: 12px; height: 1px; background: var(--border); }
  /* A saved host dragged over a heading it can move to: the app's drop look. */
  .folder { border: 1px solid transparent; border-radius: var(--r-md); padding: 2px 6px; margin-inline: -7px;
    transition: background var(--quick) var(--ease), border-color var(--quick) var(--ease); }
  .folder.drop { background: var(--accent-muted, color-mix(in srgb, var(--accent) 14%, transparent)); border-color: var(--accent); }
  .muted-action { opacity: 0.5; }
  .folder-sub { display: flex; align-items: flex-start; gap: var(--s2); max-width: 72ch; margin: -4px 0 14px; color: var(--text-2); font-size: var(--fs-meta); line-height: 1.45; }
  .folder-sub :global(svg) { flex: none; margin-top: 2px; color: var(--accent); }

  /* The three views. */
  .grid { display: grid; gap: 22px 18px; grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); }
  .list { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 460px), 1fr)); column-gap: var(--s5); border-top: 1px solid var(--border); }
  .compact { border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .compact > :global(:last-child) { border-bottom: 0; }

  .badge { align-self: flex-start; display: inline-flex; align-items: center; gap: var(--s1); font: inherit; font-size: var(--fs-caption); font-weight: 600;
    padding: 1px 7px; border-radius: var(--r-sm); border: 0; background: var(--accent-muted); color: var(--accent); }
  button.badge { cursor: pointer; }

  /* Nothing yet, and Add: the same choices. */
  .first { display: flex; flex-direction: column; align-items: center; gap: 10px; max-width: 560px; margin: 0 auto; padding: 40px 0 28px; text-align: center; }
  .first h2 { margin: 6px 0 0; font-size: var(--fs-title); }
  .first > p { margin: 0 0 var(--s3); }
  .choices { display: flex; flex-direction: column; gap: 10px; width: 100%; }
  .choice { display: flex; align-items: center; gap: 14px; width: 100%; padding: 14px var(--s4); border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); color: var(--text); font: inherit; text-align: left; cursor: pointer; }
  .choice:hover:not(:disabled) { border-color: var(--accent); }
  .choice:disabled { cursor: default; opacity: 0.7; }
  .ic { flex: none; width: 42px; height: 42px; border-radius: var(--r-md); display: grid; place-items: center; background: var(--accent-muted); color: var(--accent); }
  .ct { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .ct span { font-size: var(--fs-meta); color: var(--text-2); }

  /* Over the list's end, so it's in reach however far down you are. */
  .bar { position: sticky; bottom: 16px; z-index: 5; display: flex; align-items: center; gap: var(--s2); flex-wrap: wrap;
    width: fit-content; max-width: 100%; margin: 18px auto 0; padding: var(--s2) 10px var(--s2) var(--s4); border-radius: var(--r-md);
    background: var(--raised); border: 1px solid var(--border-strong); box-shadow: var(--shadow-md); }
  @media (max-width: 760px) { .bar { bottom: calc(84px + env(safe-area-inset-bottom)); } }
  .sel { margin-right: 6px; font-size: var(--fs-body); color: var(--text-2); }
  .sel b { color: var(--text); }
  .icon { display: inline-flex; align-items: center; justify-content: center; padding: var(--s2); border: 0; border-radius: var(--r-sm); background: transparent;
    color: var(--text-3); cursor: pointer; }
  .icon:hover { background: var(--high); color: var(--text); }
  .button.small { height: 36px; padding: 0 14px; font-size: var(--fs-body); border-radius: var(--r-sm); }

  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .field-hint { font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .end { display: flex; justify-content: flex-end; gap: var(--s2); }
</style>
