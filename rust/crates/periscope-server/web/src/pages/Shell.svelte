<!-- Signed in: the sidebar, and the page it has chosen. The sidebar is
     slim (just the icons) or opened out with their names, from its top
     button or Ctrl+B, as the app's is, and stays as it was left. On a phone
     the sidebar becomes a bar along the top. -->
<script>
  import { api } from '../lib/api.js';
  import Logo from '../lib/Logo.svelte';
  import Icon from '../lib/Icon.svelte';
  import Devices from './Devices.svelte';
  import DeviceDetail from './DeviceDetail.svelte';
  import People from './People.svelte';
  import Account from './Account.svelte';
  import Activity from './Activity.svelte';
  import Sessions from './Sessions.svelte';
  import Deploy from './Deploy.svelte';
  import Settings from './Settings.svelte';
  import Terminal from './Terminal.svelte';
  import Screen from './Screen.svelte';
  import HostFiles from './HostFiles.svelte';
  import ShortcutsDialog from '../lib/ShortcutsDialog.svelte';
  import { notForShortcuts } from '../lib/shortcuts.js';
  import { server } from '../lib/server.svelte.js';
  import { syncPrefs } from '../lib/appearance.svelte.js';
  import Soon from './Soon.svelte';

  let { user, onSignedOut, onRenamed } = $props();

  // The look follows the app's: taken when this opens and when the tab comes
  // back into view (never polled in a hidden tab).
  $effect(() => {
    syncPrefs();
    const back = () => { if (document.visibilityState === 'visible') syncPrefs(); };
    document.addEventListener('visibilitychange', back);
    return () => document.removeEventListener('visibilitychange', back);
  });

  const pages = [
    { path: '/devices', label: 'Computers', icon: 'devices' },
    { path: '/sessions', label: 'Sessions', icon: 'sessions' },
    { path: '/people', label: 'People', icon: 'people', admin: true },
    { path: '/deploy', label: 'Deploy', icon: 'deploy', admin: true },
    { path: '/activity', label: 'Activity', icon: 'activity', admin: true },
    { path: '/settings', label: 'Settings', icon: 'settings', admin: true },
  ];
  // Hosts (a terminal from the browser) when the server has it on, and always
  // for an admin, who can turn it on.
  let gateway = $state(false);
  $effect(() => {
    api('GET', '/hosts').then((r) => (gateway = r.enabled)).catch(() => {});
  });
  const shown = $derived(pages.filter((p) => !p.admin || user.role === 'admin'));

  // Saved hosts are part of Computers now: the old address goes there.
  let path = $state(location.pathname === '/hosts' ? '/devices' : location.pathname);
  if (location.pathname === '/hosts') history.replaceState(null, '', '/devices');

  // Opened out, or slim: this browser's choice, kept.
  let wide = $state(true);
  try { wide = localStorage.getItem('periscope-sidebar') !== 'slim'; } catch {}
  function toggle() {
    wide = !wide;
    try { localStorage.setItem('periscope-sidebar', wide ? 'wide' : 'slim'); } catch {}
  }
  // The shortcuts list (?), not over a terminal or a desktop, whose keys are
  // the machine's.
  let showingKeys = $state(false);
  $effect(() => {
    const key = (e) => {
      if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && e.key.toLowerCase() === 'b') {
        e.preventDefault();
        toggle();
      } else if (e.key === '?' && !terminalId && !screenId && !notForShortcuts(e)) {
        e.preventDefault();
        showingKeys = true;
      }
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  });
  // Your account is off the menu, under your name.
  const account = { path: '/account', label: 'Account' };
  // A computer's own page, and a terminal or desktop to a saved host, are under Computers.
  const deviceId = $derived(Number(/^\/devices\/(\d+)$/.exec(path)?.[1]) || null);
  const terminalId = $derived(Number(/^\/hosts\/(\d+)\/terminal$/.exec(path)?.[1]) || null);
  const screenId = $derived(Number(/^\/hosts\/(\d+)\/screen$/.exec(path)?.[1]) || null);
  const filesId = $derived(Number(/^\/hosts\/(\d+)\/files$/.exec(path)?.[1]) || null);
  const current = $derived(
    path === '/account' ? account : (shown.find((p) => p.path === (deviceId || terminalId || screenId || filesId ? '/devices' : path)) ?? shown[0]),
  );

  function go(e, to) {
    e?.preventDefault();
    scrollTo(0, 0);
    history.pushState(null, '', to);
    path = to;
  }

  $effect(() => {
    const back = () => (path = location.pathname);
    addEventListener('popstate', back);
    return () => removeEventListener('popstate', back);
  });

  $effect(() => {
    // A computer's page names itself.
    if (!deviceId) document.title = `${current.label} · ${server.name ?? 'Periscope'}`;
  });

  async function signOut() {
    await api('POST', '/logout').catch(() => {});
    onSignedOut();
  }
</script>

<div class="shell">
  <nav aria-label="Main" class:slim={!wide}>
    <!-- As the app's: its mark and name with the button that closes it at
         the end; slim, just the button. -->
    <div class="brand">
      <Logo />
      <div class="brand-text"><span>Periscope</span>{#if server.name}<span class="server">{server.name}</span>{/if}</div>
      <button class="toggle" type="button" aria-expanded={wide} aria-label={wide ? 'Collapse Sidebar' : 'Expand Sidebar'}
        title="{wide ? 'Collapse Sidebar' : 'Expand Sidebar'} (Ctrl+B)" onclick={toggle}>
        <Icon name={wide ? 'menu-open' : 'menu'} />
      </button>
    </div>
    <div class="items">
      {#each shown as p, i (p.path)}
        {#if p.admin && !shown[i - 1]?.admin}
          <div class="admin-head" role="presentation"><span class="label">Admin</span></div>
        {/if}
        <a href={p.path} class:current={p === current} aria-current={p === current ? 'page' : undefined}
          title={wide ? undefined : p.label} onclick={(e) => go(e, p.path)}>
          <Icon name={p.icon} /><span class="label long">{p.label}</span><span class="label brief">{p.short ?? p.label}</span>
        </a>
      {/each}
    </div>
    <div class="me" class:current={current === account}>
      <a class="mine" href="/account" aria-label="Your account, {user.name}" aria-current={current === account ? 'page' : undefined}
        title={wide ? undefined : `${user.name} · Account`} onclick={(e) => go(e, '/account')}>
        <div class="avatar" aria-hidden="true">{user.name.slice(0, 1).toUpperCase()}</div>
        <div class="who">
          <span class="name">{user.name}</span>
          <span class="role">{user.role === 'admin' ? 'Admin' : 'Member'}</span>
        </div>
      </a>
      <button class="out" type="button" aria-label="Sign Out" title="Sign Out" onclick={signOut}><Icon name="logout" size={18} /></button>
    </div>
  </nav>

  <main>
    {#if current.path === '/devices' && deviceId}
      {#key deviceId}
        <DeviceDetail id={deviceId} {user} onBack={() => go(null, '/devices')} />
      {/key}
    {:else if current.path === '/devices' && terminalId}
      <Terminal id={terminalId} onBack={() => go(null, '/devices')} />
    {:else if current.path === '/devices' && screenId}
      <Screen id={screenId} onBack={() => go(null, '/devices')} />
    {:else if current.path === '/devices' && filesId}
      {#key filesId}
        <HostFiles id={filesId} onBack={() => go(null, '/devices')} onTerminal={(h) => go(null, `/hosts/${h.id}/terminal`)} />
      {/key}
    {:else if current.path === '/devices'}
      <Devices {user} {gateway} onOpen={(id) => go(null, `/devices/${id}`)}
        onOpenHost={(h, view) => go(null, `/hosts/${h.id}/${view ?? (h.protocol === 'ssh' ? 'terminal' : 'screen')}`)} />
    {:else if current.path === '/sessions'}
      <Sessions {user} />
    {:else if current.path === '/people'}
      <People />
    {:else if current.path === '/activity'}
      <Activity />
    {:else if current.path === '/deploy'}
      <Deploy />
    {:else if current.path === '/settings'}
      <Settings />
    {:else if current === account}
      <Account {user} {onRenamed} />
    {:else}
      <Soon title={current.label} />
    {/if}
  </main>
</div>

{#if showingKeys}<ShortcutsDialog onClose={() => (showingKeys = false)} />{/if}

<style>
  .shell { display: flex; min-height: 100%; }
  /* Its width eases between slim and opened out; names are clipped rather
     than wrapped, so they show as it widens. */
  nav { width: 248px; flex-shrink: 0; padding: 24px 16px; background: var(--surface); border-right: 1px solid var(--border);
    display: flex; flex-direction: column; gap: 4px; position: sticky; top: 0; height: calc(100vh / var(--zoom, 1)); box-sizing: border-box;
    overflow: hidden; transition: width 240ms cubic-bezier(0.33, 1, 0.68, 1); }
  @media (prefers-reduced-motion: reduce) { nav { transition: none; } }
  .brief { display: none; }
  .admin-head { margin: 14px 0 2px; padding: 12px 10px 0; border-top: 1px solid var(--border); font-size: 11px; font-weight: 700;
    letter-spacing: 0.8px; text-transform: uppercase; color: var(--text-3); white-space: nowrap; }
  nav.slim .admin-head { padding-left: 0; text-align: center; }
  nav.slim .admin-head .label { width: auto; font-size: 10px; }
  .brand { display: flex; align-items: center; gap: 10px; padding: 0 0 24px 10px; font-size: 18px; font-weight: 700; letter-spacing: -0.2px;
    white-space: nowrap; }
  .brand-text { display: flex; flex-direction: column; min-width: 0; }
  .toggle { width: 40px; height: 40px; flex-shrink: 0; margin-left: auto; border-radius: 10px; border: 0; background: transparent; color: var(--text-2);
    cursor: pointer; display: flex; align-items: center; justify-content: center; }
  .toggle:hover { background: var(--raised); color: var(--text); }
  .label { overflow: hidden; white-space: nowrap; }
  /* Slim: just the icons (not on a phone, where it's a bar). As the app's,
     what's inside is laid out at the width the sidebar is heading for and
     revealed or covered as its edge moves, so nothing reflows on the way. */
  @media (min-width: 761px) {
    .brand, .items, .me { box-sizing: border-box; width: 216px; flex-shrink: 0; }
    nav.slim .brand, nav.slim .items, nav.slim .me { width: 44px; }
    nav.slim { width: 76px; }
    nav.slim .brand { justify-content: center; padding-left: 0; }
    nav.slim .brand > :global(:not(.toggle)) { display: none; }
    nav.slim .toggle { margin-left: 0; }
    nav.slim .items a { gap: 0; }
    nav.slim .label { width: 0; }
    nav.slim .me { flex-direction: column; padding: 8px 0; gap: 8px; background: none; border-color: transparent; }
    nav.slim .me.current .avatar { outline: 2px solid var(--accent); }
    nav.slim .who { display: none; }
  }
  .server { font-size: 12.5px; font-weight: 500; color: var(--text-2); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .items { display: flex; flex-direction: column; gap: 4px; flex-grow: 1; }
  .items a { display: flex; align-items: center; gap: 12px; height: 44px; padding: 0 12px; border-radius: var(--radius);
    color: var(--text-2); text-decoration: none; font-weight: 500; }
  .items a:hover { background: var(--raised); color: var(--text); }
  .items a.current { background: var(--accent-muted); color: var(--accent); font-weight: 600; }
  .me { display: flex; align-items: center; gap: 12px; padding: 12px; border-radius: 12px; background: var(--raised); border: 1px solid var(--border); }
  .mine { display: flex; align-items: center; gap: 12px; min-width: 0; flex-grow: 1; color: inherit; text-decoration: none;
    border-radius: 9px; }
  .mine:hover .name { color: var(--accent); }
  .me.current { border-color: var(--accent); }
  .avatar { width: 36px; height: 36px; border-radius: 50%; background: var(--high); display: flex; align-items: center; justify-content: center;
    font-weight: 600; font-size: 14px; color: var(--accent); flex-shrink: 0; }
  .who { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex-grow: 1; }
  .name { font-size: 14px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .role { font-size: 12px; color: var(--text-2); }
  .out { width: 36px; height: 36px; border-radius: 9px; border: 0; background: transparent; color: var(--text-2); cursor: pointer;
    display: flex; align-items: center; justify-content: center; }
  .out:hover { background: var(--high); color: var(--text); }
  main { flex-grow: 1; min-width: 0; padding: 36px 44px; }

  /* A phone: the brand and you along the top, the pages as tabs along the
     bottom, in thumb's reach (a member, with one page, has none). */
  @media (max-width: 760px) {
    .shell { flex-direction: column; }
    nav { width: auto; height: auto; position: sticky; top: 0; z-index: 2; flex-direction: row; align-items: center;
      justify-content: space-between; padding: 10px 16px; border-right: 0; border-bottom: 1px solid var(--border); }
    .brand { padding: 0; }
    .toggle { display: none; }
    .admin-head { display: none; }
    .long { display: none; }
    .brief { display: inline; }
    .items { position: fixed; left: 0; right: 0; bottom: 0; flex-direction: row; gap: 0; flex-grow: 0; height: auto;
      padding: 6px 4px calc(6px + env(safe-area-inset-bottom)); background: var(--surface); border-top: 1px solid var(--border); }
    .items a { flex: 1 1 0; flex-direction: column; justify-content: center; gap: 3px; height: 56px; padding: 0 2px;
      font-size: 11.5px; min-width: 0; }
    .items a.current { background: transparent; }
    .items a.current :global(svg) { background: var(--accent-muted); border-radius: 12px; padding: 3px 14px; box-sizing: content-box; }
    .items:has(a:only-child) { display: none; }
    .me { padding: 0; background: none; border: 0; flex-grow: 0; }
    .who { display: none; }
    main { padding: 24px 16px calc(96px + env(safe-area-inset-bottom)); }
  }
</style>
