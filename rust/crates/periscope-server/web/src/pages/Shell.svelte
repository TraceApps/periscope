<!-- Signed in: the sidebar, and the page it has chosen, as the app's: the
     places (Computers, Sessions, Files; for admins Activity, People, Deploy
     and Server), and under your name a menu with Account, Settings, the
     keyboard shortcuts and Sign Out. The sidebar is slim (just the icons) or
     opened out with their names, from its top button or Ctrl+B, and stays
     as it was left. On a phone, four tabs: Computers, Sessions, Files and
     You (the rest). -->
<script>
  import Avatar from '../lib/Avatar.svelte';
  import { untrack } from 'svelte';
  import { t } from '../lib/i18n.js';
  import { pageChange, pageKind } from '../lib/motion.js';
  import { mayLeave } from '../lib/uploads.js';
  import { leave, holding } from '../lib/leave-guard.js';
  import { gatewayRetryIn } from '../lib/hosts-gateway.js';
  import { menuKeys } from '../lib/menu-keys.js';
  import { clearPreviews } from '../lib/term-preview-store.js';
  import { api, session } from '../lib/api.js';
  import Logo from '../lib/Logo.svelte';
  import Icon from '../lib/Icon.svelte';
  import { ICONS } from '../lib/icons.g.js';
  import Computers from './Computers.svelte';
  import DeviceDetail from './DeviceDetail.svelte';
  import People from './People.svelte';
  import Person from './Person.svelte';
  import Account from './Account.svelte';
  import Activity from './Activity.svelte';
  import Sessions from './Sessions.svelte';
  import Deploy from './Deploy.svelte';
  import ServerSettings from './ServerSettings.svelte';
  import BrowserSettings from './BrowserSettings.svelte';
  import Files from './Files.svelte';
  import ComputerFiles from './ComputerFiles.svelte';
  import You from './You.svelte';
  import Terminal from './Terminal.svelte';
  import Screen from './Screen.svelte';
  import HostFiles from './HostFiles.svelte';
  import HelpReports from './HelpReports.svelte';
  import HelpReport from './HelpReport.svelte';
  import Recordings from './Recordings.svelte';
  import Recording from './Recording.svelte';
  import { listFilters } from '../lib/recordings.js';
  import ShortcutsDialog from '../lib/ShortcutsDialog.svelte';
  import CommandBar from '../lib/CommandBar.svelte';
  import { commandIntent } from '../lib/command-intent.svelte.js';
  import { withLens } from '../lib/lens.svelte.js';
  import { notForShortcuts } from '../lib/shortcuts.js';
  import { server, ownBack } from '../lib/server.svelte.js';
  import { syncPrefs } from '../lib/appearance.svelte.js';

  let { user, onSignedOut, onRenamed, onChanged } = $props();

  // The look follows the app's: taken when this opens and when the tab comes
  // back into view (never polled in a hidden tab).
  $effect(() => {
    syncPrefs();
    const back = () => { if (document.visibilityState === 'visible') syncPrefs(); };
    document.addEventListener('visibilitychange', back);
    return () => document.removeEventListener('visibilitychange', back);
  });

  // The places, in the app's order and with its icons.
  const pages = [
    { path: '/devices', label: t('navHosts'), icon: 'monitor' },
    { path: '/sessions', label: t('navSessions'), icon: 'stack' },
    { path: '/files', label: t('navFiles'), icon: 'folder-open' },
    { path: '/activity', label: t('manageActivity'), icon: 'clock-counter-clockwise', admin: true },
    { path: '/people', label: t('managePeople'), icon: 'users', admin: true },
    { path: '/deploy', label: t('manageDeploy'), icon: 'rocket-launch', admin: true },
    { path: '/server', label: t('navServer'), icon: 'hard-drives', admin: true },
  ];
  // Hosts (a terminal from the browser) when the server has it on, and always
  // for an admin, who can turn it on.
  // null until the server says (Computers waits for it). A failed ask isn't
  // "turned off": it's asked again, sooner then less often (not when signed
  // out or not allowed: signing in takes over), and Computers says it
  // couldn't load them (gatewayError) with Try Again meanwhile.
  let gateway = $state(null);
  let gatewayError = $state('');
  let gatewayTry;
  function checkGateway(again = 0) {
    clearTimeout(gatewayTry);
    api('GET', '/hosts').then((r) => { gateway = r.enabled; gatewayError = ''; })
      .catch((e) => {
        gatewayError = e.message;
        const wait = gatewayRetryIn(e, again);
        if (wait !== null) gatewayTry = setTimeout(() => checkGateway(again + 1), wait);
      });
  }
  $effect(() => {
    checkGateway();
    return () => clearTimeout(gatewayTry);
  });
  const shown = $derived(pages.filter((p) => !p.admin || user.role === 'admin'));

  // Saved hosts are part of Computers now: the old address goes there.
  let path = $state(location.pathname === '/hosts' ? '/devices' : location.pathname);
  if (location.pathname === '/hosts') history.replaceState(null, '', '/devices');

  // Opened out, or slim: this browser's choice, kept.
  // From 1100 wide it's opened out unless it's been closed (kept); under
  // that, slim unless it's opened for now (not kept), as the app's.
  let wide = $state(true);
  try { wide = localStorage.getItem('periscope-sidebar') !== 'slim'; } catch {}
  const roomyQuery = matchMedia('(min-width: 1100px)');
  let roomy = $state(roomyQuery.matches);
  let narrowOpen = $state(false);
  $effect(() => {
    const change = () => { roomy = roomyQuery.matches; narrowOpen = false; };
    roomyQuery.addEventListener('change', change);
    return () => roomyQuery.removeEventListener('change', change);
  });
  const open = $derived(roomy ? wide : narrowOpen);
  function toggle() {
    if (!roomy) {
      narrowOpen = !narrowOpen;
      return;
    }
    wide = !wide;
    try { localStorage.setItem('periscope-sidebar', wide ? 'wide' : 'slim'); } catch {}
  }
  // The shortcuts list (?), not over a terminal or a desktop, whose keys are
  // the machine's.
  let showingKeys = $state(false);
  // The command bar: Ctrl+K (the app's, taken from the browser) or /, not
  // over a terminal or a desktop either.
  let commanding = $state(false);
  $effect(() => {
    const key = (e) => {
      if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && e.key.toLowerCase() === 'b') {
        e.preventDefault();
        toggle();
      } else if (!terminalId && !screenId && !commanding && !document.querySelector('dialog[open]')
        && (((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && e.key.toLowerCase() === 'k') || (e.key === '/' && !notForShortcuts(e)))) {
        e.preventDefault();
        commanding = true;
      } else if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && e.key === ',' && !terminalId && !screenId
        && !commanding && !document.querySelector('dialog[open]')) {
        // Settings, as the app's Ctrl+,.
        e.preventDefault();
        go(null, '/settings');
      } else if (e.key === '?' && !terminalId && !screenId && !notForShortcuts(e)) {
        e.preventDefault();
        showingKeys = true;
      }
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  });
  // Under your name: Account and Settings (this browser), and on a phone the
  // You tab that lists them with the admin places.
  const account = { path: '/account', label: t('manageAccount') };
  const settings = { path: '/settings', label: t('navSettings') };
  const you = { path: '/you', label: t('navYou') };
  const mine = [account, settings, you];
  let menuOpen = $state(false);
  let mainEl = $state(null);
  let mineBtn = $state(null);
  // Set by a person's own navigation (a click, Back or Forward), so a
  // redirect on the first load doesn't pull focus past the skip link.
  let navigated = false;


  // The current place's highlight: one shape that slides to whichever place
  // is current, as the selector pills do (the app's sidebar too). Not on a
  // phone, whose tab bar lights the current tab where it is.
  let itemsEl = $state();
  let pill = $state(null);
  let pillReady = $state(false);
  // Only when it moves (it's read back to place it: an unchanged one isn't
  // written again, or this would chase itself).
  function placePill() {
    const a = itemsEl?.querySelector('a.current:not(.you-tab)');
    const next = !a || matchMedia('(max-width: 760px)').matches
      ? null
      : { top: a.offsetTop, left: a.offsetLeft, width: a.offsetWidth, height: a.offsetHeight };
    const was = untrack(() => pill);
    if (JSON.stringify(next) === JSON.stringify(was)) return;
    // From one place to another it slides; appearing, it's simply there.
    pillReady = !!(was && next);
    pill = next;
  }
  $effect(() => {
    current;
    open;
    shown.length;
    itemsEl;
    // After the sidebar has laid out at its new width.
    const frame = requestAnimationFrame(placePill);
    return () => cancelAnimationFrame(frame);
  });
  $effect(() => {
    addEventListener('resize', placePill);
    return () => removeEventListener('resize', placePill);
  });
  // The place you're on, in Phosphor's Fill style, as the app shows it.
  const filled = (name) => (ICONS[`${name}-fill`] ? `${name}-fill` : name);
  // A computer's own page, and a terminal or desktop to a saved host, are under Computers.
  const deviceId = $derived(Number(/^\/devices\/(\d+)$/.exec(path)?.[1]) || null);
  // A person's page, under People (admins).
  const personId = $derived(Number(/^\/people\/(\d+)$/.exec(path)?.[1]) || null);
  const terminalId = $derived(Number(/^\/hosts\/(\d+)\/terminal$/.exec(path)?.[1]) || null);
  const screenId = $derived(Number(/^\/hosts\/(\d+)\/screen$/.exec(path)?.[1]) || null);
  const filesId = $derived(Number(/^\/hosts\/(\d+)\/files$/.exec(path)?.[1]) || null);
  // Session Reports (Help Someone's, or Activity's), and one report.
  const reportsList = $derived(path === '/help-reports');
  const reportId = $derived(Number(/^\/help-reports\/(\d+)$/.exec(path)?.[1]) || null);
  // Recordings (Activity's, Server > Features', or a computer's page's),
  // and one recording.
  const recordingsList = $derived(path === '/recordings');
  const recordingId = $derived(Number(/^\/recordings\/(\d+)$/.exec(path)?.[1]) || null);
  const recordingsFrom = $derived(filesFrom === '/server' || /^\/devices\/\d+$/.test(filesFrom) ? filesFrom : '/activity');
  // A computer's files, opened from Files.
  const computerFilesId = $derived(Number(/^\/devices\/(\d+)\/files$/.exec(path)?.[1]) || null);
  // Where a saved host's files were opened from: Files, or Computers. Kept
  // with the page in the browser's history, so reload, back and forward
  // still know.
  let filesFrom = $state(history.state?.from ?? '/devices');
  // The page's own history state, put back when a Back is undone (an
  // edited form asks first).
  let pageState = history.state;
  const current = $derived(
    mine.find((m) => m.path === path) ??
      (shown.find((p) => p.path === (((computerFilesId || filesId) && filesFrom === '/files') ? '/files'
        : (reportsList || reportId) ? (filesFrom === '/activity' ? '/activity' : '/devices')
        : (recordingsList || recordingId) ? (recordingsFrom.startsWith('/devices/') ? '/devices' : recordingsFrom)
        : deviceId || terminalId || screenId || filesId || computerFilesId ? '/devices' : personId ? '/people' : path)) ?? shown[0]),
  );

  // On a phone, the places the four tabs leave out are under You, and lead
  // back to it.
  const underYou = $derived(current === account || current === settings || shown.indexOf(current) > 2);

  function go(e, to, from) {
    e?.preventDefault();
    // Files still on their way: asked first (leaving stops them).
    if (!mayLeave(t('filesLeaveBody'))) return;
    // An edited form open (a host's): it asks, and this goes on once its
    // edits are let go.
    leave(() => goNow(to, from));
  }

  function goNow(to, from) {
    menuOpen = false;
    const change = () => {
      navigated = true;
      scrollTo(0, 0);
      if (from) filesFrom = from;
      pageState = from ? { from } : null;
      history.pushState(pageState, '', to);
      // A Server section (#features) and a filter (?device=) are the
      // page's own to read.
      path = to.split(/[?#]/)[0];
    };
    // A saved host's desktop or terminal, from its card: the lens grows
    // into it.
    if (/^\/hosts\/\d+\/(screen|terminal)$/.test(to)) withLens(change);
    else if (sessionPath(path)) change();
    else pageChange(pageKind(path, to, isPlace), change);
  }

  $effect(() => {
    const back = () => {
      // Back or Forward (or a page's own move) with an edited form open:
      // the move is undone, the form asks, and it's made again once the
      // edits are let go.
      if (location.pathname !== path && holding()) {
        history.pushState(pageState, '', path);
        leave(() => history.back());
        return;
      }
      const change = () => {
        pageState = history.state;
        navigated = true;
        path = location.pathname;
        filesFrom = history.state?.from ?? '/devices';
      };
      if (sessionPath(path) || sessionPath(location.pathname)) change();
      else pageChange(pageKind(path, location.pathname, isPlace, true), change);
    };
    addEventListener('popstate', back);
    return () => removeEventListener('popstate', back);
  });

  // After a page change (not the first render), move focus to the new
  // content so keyboard and screen-reader users land where it is.
  $effect(() => {
    path;
    if (!navigated) return;
    navigated = false;
    mainEl?.focus({ preventScroll: true });
    // (How it moves: goNow and Back, through lib/motion.js pageChange.)
  });
  // A sidebar place (Computers, Sessions, Settings ...), or a page opened
  // from one; the session pages have the lens instead.
  // On a phone, scrolling a page down puts the tab bar away and scrolling
  // up (or back to the top) brings it back, as the app's: not at the very
  // end, where there's nothing more to make room for.
  let barAway = $state(false);
  $effect(() => {
    let lastY = scrollY;
    const onScroll = () => {
      const y = scrollY;
      const end = document.documentElement.scrollHeight - innerHeight;
      if (!phone || y <= 0) barAway = false;
      else if (y > lastY + 1 && y < end - 1) barAway = true;
      else if (y < lastY - 1) barAway = false;
      lastY = y;
    };
    addEventListener('scroll', onScroll, { passive: true });
    return () => removeEventListener('scroll', onScroll);
  });
  $effect(() => { path; barAway = false; });
  const isPlace = (p) => mine.some((m) => m.path === p) || shown.some((x) => x.path === p);
  const sessionPath = (p) => /^\/hosts\/\d+\/(screen|terminal)$/.test(p);

  // The address names the page shown: one this person can't open (an admin
  // place, for a member) becomes the one they get, and You, wider than a
  // phone, is your name's menu, so Account.
  const known = $derived(!!(mine.some((m) => m.path === path) || shown.some((p) => p.path === path)
    || deviceId || terminalId || screenId || filesId || computerFilesId || reportsList || reportId || recordingsList || recordingId || (personId && shown.some((p) => p.path === '/people'))));
  let phone = $state(matchMedia('(max-width: 760px)').matches);
  $effect(() => {
    const q = matchMedia('(max-width: 760px)');
    const change = () => (phone = q.matches);
    q.addEventListener('change', change);
    return () => q.removeEventListener('change', change);
  });
  $effect(() => {
    const to = path === '/you' && !phone ? '/account' : known ? null : current.path;
    if (to && to !== path) {
      history.replaceState(null, '', to);
      path = to;
    }
  });

  $effect(() => {
    // A computer's page names itself.
    if (!deviceId) document.title = `${current.label}, ${server.name ?? 'Periscope'}`;
  });

  async function signOut() {
    session.leaving = true;
    clearPreviews();
    await api('POST', '/logout').catch(() => {});
    onSignedOut();
  }
</script>

<!-- A terminal on a phone is the whole page: no header, no bottom tabs. -->
<div class="shell" class:immersive={!!terminalId}>
  <a class="skip" href="#main" onclick={(e) => { e.preventDefault(); mainEl?.focus(); }}>{t('navSkipToContent')}</a>
  <nav aria-label={t('navMain')} class:slim={!open}>
    <!-- As the app's: its mark and name with the button that closes it at
         the end; slim, just the button. -->
    <div class="brand">
      <Logo />
      <div class="brand-text"><span>Periscope</span>{#if server.name}<span class="server">{server.name}</span>{/if}</div>
      <button class="toggle" type="button" aria-expanded={open} aria-label={open ? t('navCollapse') : t('navExpand')}
        title="{open ? t('navCollapse') : t('navExpand')} (Ctrl+B)" onclick={toggle}>
        <Icon name={open ? 'text-outdent' : 'list'} />
      </button>
    </div>
    <div class="items" class:away={barAway} bind:this={itemsEl}>
      {#if pill}<span class="pill" class:ready={pillReady} aria-hidden="true"
        style:transform="translate({pill.left}px, {pill.top}px)" style:width="{pill.width}px" style:height="{pill.height}px"></span>{/if}
      {#each shown as p, i (p.path)}
        {#if p.admin && !shown[i - 1]?.admin}
          <div class="admin-head" role="presentation"><span class="label">{t('navAdmin')}</span></div>
        {/if}
        <a href={p.path} class:current={p === current} aria-current={p === current ? 'page' : undefined}
          title={open ? undefined : p.label} onclick={(e) => go(e, p.path)}>
          <Icon name={p === current ? filled(p.icon) : p.icon} /><span class="label long">{p.label}</span><span class="label brief">{p.short ?? p.label}</span>
        </a>
      {/each}
      <!-- On a phone, the fourth tab: Account, Settings and, for admins, the
           admin places, as a page. -->
      <a class="you-tab" href="/you" class:current={underYou || current === you} aria-current={current === you ? 'page' : undefined}
        onclick={(e) => go(e, '/you')}>
        <Avatar name={user.name} id={user.id} picture={user.picture} size={24} /><span class="label brief">{t('navYou')}</span>
      </a>
    </div>
    <div class="me" class:current={current === account || current === you}>
      <button class="mine" type="button" bind:this={mineBtn} aria-haspopup="menu" aria-expanded={menuOpen} aria-label={t('navYouMenu', { name: user.name })}
        title={open ? undefined : user.name} onclick={() => (menuOpen = !menuOpen)}>
        <Avatar name={user.name} id={user.id} picture={user.picture} size={36} />
        <div class="who">
          <span class="name">{user.name}</span>
          <span class="role">{user.role === 'admin' ? t('peopleRoleAdmin') : t('peopleRoleMember')}</span>
        </div>
      </button>
      <!-- Settings, one click away beside you (TeamViewer's and Parsec's
           are in the sidebar too), as in the app; still in the menu. -->
      <a class="gear" class:on={current === settings} href="/settings" aria-label={t('navSettings')} aria-current={current === settings ? 'page' : undefined}
        title="{t('navSettings')} (Ctrl+,)" onclick={(e) => go(e, '/settings')}><Icon name={current === settings ? 'gear-fill' : 'gear'} /></a>
      {#if menuOpen}
        <!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events -->
        <div class="scrim" onclick={() => (menuOpen = false)}></div>
        <div class="menu" role="menu" tabindex="-1" aria-label={t('navYou')} use:menuKeys={{ onClose: () => (menuOpen = false), trigger: mineBtn }}>
          <a role="menuitem" href="/account" onclick={(e) => go(e, '/account')}><Icon name="user" size={18} />{t('manageAccount')}</a>
          <a role="menuitem" href="/settings" onclick={(e) => go(e, '/settings')}><Icon name="gear" size={18} />{t('navSettings')}</a>
          <button role="menuitem" type="button" onclick={() => { menuOpen = false; showingKeys = true; }}><Icon name="command" size={18} />{t('shortcutsTitle')}</button>
          <hr>
          <button role="menuitem" type="button" onclick={signOut}><Icon name="sign-out" size={18} />{t('serverSignOut')}</button>
        </div>
      {/if}
    </div>
  </nav>

  <main id="main" tabindex="-1" bind:this={mainEl}>
    <!-- A person's page has its own way back, to People (a Server section's,
         to Server). -->
    {#if underYou && !personId && !ownBack.on}
      <a class="to-you" href="/you" onclick={(e) => go(e, '/you')}><Icon name="arrow-left" size={18} />{t('navYou')}</a>
    {/if}
    {#if reportsList}
      <!-- Back where they were opened from: Computers (Help Someone) or Activity. -->
      <HelpReports backLabel={filesFrom === '/activity' ? t('manageActivity') : t('navHosts')} onBack={() => go(null, filesFrom === '/activity' ? '/activity' : '/devices')}
        onOpen={(id) => go(null, `/help-reports/${id}`, filesFrom === '/activity' ? '/activity' : '/devices')} />
    {:else if recordingsList}
      <!-- Back where they were opened from: Activity, Server > Features,
           or the computer's page (kept to that computer, ?device=). -->
      <Recordings backLabel={recordingsFrom === '/server' ? t('navServer') : recordingsFrom === '/activity' ? t('manageActivity') : t('hostComputerPage')}
        onBack={() => go(null, recordingsFrom === '/server' ? '/server#features' : recordingsFrom)}
        onOpen={(id) => go(null, `/recordings/${id}`, recordingsFrom)} />
    {:else if recordingId}
      {#key recordingId}
        <Recording id={recordingId} backLabel={t('recordingsTitle')} onBack={() => go(null, `/recordings${listFilters.query}`, recordingsFrom)} />
      {/key}
    {:else if reportId}
      {#key reportId}
        <HelpReport id={reportId} backLabel={t('reportsTitle')} onBack={() => go(null, '/help-reports', filesFrom === '/activity' ? '/activity' : '/devices')} />
      {/key}
    {:else if current.path === '/devices' && deviceId}
      {#key deviceId}
        <DeviceDetail id={deviceId} {user} onBack={() => go(null, '/devices')}
          onOpenRecordings={() => go(null, `/recordings?device=${deviceId}`, `/devices/${deviceId}`)}
          onOpenFiles={() => go(null, `/devices/${deviceId}/files`, `/devices/${deviceId}`)} />
      {/key}
    {:else if current.path === '/devices' && terminalId}
      <Terminal id={terminalId} onBack={() => go(null, '/devices')} />
    {:else if current.path === '/devices' && screenId}
      <Screen id={screenId} onBack={() => go(null, '/devices')} />
    {:else if (current.path === '/devices' || current.path === '/files') && filesId}
      {#key filesId}
        <HostFiles id={filesId} backLabel={filesFrom === '/files' ? t('navFiles') : t('navHosts')} onBack={() => go(null, filesFrom)}
          onTerminal={(h) => go(null, `/hosts/${h.id}/terminal`)} />
      {/key}
    {:else if computerFilesId}
      <!-- A computer's files: from Files, back there; from its page, back to it. -->
      {#key computerFilesId}
        <!-- Back where it was opened: Files, the list, or its page. -->
        <ComputerFiles id={computerFilesId} backLabel={filesFrom === '/files' ? t('navFiles') : filesFrom === '/devices' ? t('navHosts') : t('hostComputerPage')}
          onBack={() => go(null, filesFrom === '/files' || filesFrom === '/devices' ? filesFrom : `/devices/${computerFilesId}`)} />
      {/key}
    {:else if current.path === '/files'}
      <Files onOpenComputer={(id) => go(null, `/devices/${id}/files`, '/files')}
        onOpenHost={(h) => go(null, `/hosts/${h.id}/files`, '/files')} />
    {:else if current.path === '/devices'}
      <Computers {user} {gateway} {gatewayError} onRetryGateway={() => checkGateway()} onOpen={(id) => go(null, `/devices/${id}`)} onOpenFiles={(id) => go(null, `/devices/${id}/files`, '/devices')}
        onOpenHost={(h, view) => go(null, `/hosts/${h.id}/${view ?? (h.protocol === 'ssh' ? 'terminal' : h.protocol === 'sftp' ? 'files' : 'screen')}`, '/devices')} />
    {:else if current.path === '/sessions'}
      <Sessions {user} onShowComputers={() => go(null, '/devices')} />
    {:else if current.path === '/people' && personId}
      {#key personId}
        <Person id={personId} onBack={() => go(null, '/people')} onOpen={(id) => go(null, `/devices/${id}`)} />
      {/key}
    {:else if current.path === '/people'}
      <People onOpen={(id) => go(null, `/people/${id}`)} />
    {:else if current.path === '/activity'}
      <Activity />
    {:else if current.path === '/deploy'}
      <Deploy />
    {:else if current.path === '/server'}
      <ServerSettings onGo={(to) => go(null, to)} />
    {:else if current === settings}
      <BrowserSettings {user} />
    {:else if current === account}
      <Account {user} {onRenamed} {onChanged} />
    {:else if current === you}
      <You {user} admin={shown.filter((p) => p.admin)} onGo={(to) => go(null, to)} onShortcuts={() => (showingKeys = true)} onSignOut={signOut} />
    {/if}
  </main>
</div>

{#if showingKeys}<ShortcutsDialog onClose={() => (showingKeys = false)} />{/if}
{#if commanding}
  <CommandBar {gateway}
    pages={[...shown, { path: '/account', label: t('manageAccount'), icon: 'user' }, { path: '/settings', label: t('navSettings'), icon: 'gear' }]}
    onGo={(to) => go(null, to)}
    onIntent={(it) => { commandIntent.value = { ...it, at: Date.now() }; if (path !== '/devices') go(null, '/devices'); }}
    onClose={() => (commanding = false)} />
{/if}

<style>
  .shell { display: flex; min-height: 100%; }
  /* Hidden until focused: the first Tab lands here, to jump the nav. */
  .skip { position: fixed; top: 8px; left: 8px; z-index: 100; padding: 10px var(--s4); border-radius: var(--r-md);
    background: var(--accent); color: var(--on-accent); font-weight: 600; transform: translateY(-150%); transition: transform var(--tap) ease; }
  .skip:focus { transform: translateY(0); }
  main:focus { outline: none; }
  /* Its width eases between slim and opened out; names are clipped rather
     than wrapped, so they show as it widens. */
  nav { width: 248px; flex-shrink: 0; padding: var(--s5) var(--s4); background: var(--surface); border-right: 1px solid var(--border);
    display: flex; flex-direction: column; gap: var(--s1); position: sticky; top: 0; height: calc(100vh / var(--zoom, 1)); box-sizing: border-box;
    overflow: hidden; transition: width var(--move) var(--ease);
    /* Above the page: sticky, it's a layer of its own, and the menu that
       opens beside it when it's slim would go under the cards. */
    z-index: 5; }
  @media (prefers-reduced-motion: reduce) { nav { transition: none; } }
  .brief { display: none; }
  .admin-head { margin: 14px 0 2px; padding: var(--s3) 10px 0; border-top: 1px solid var(--border); font-size: var(--fs-caption); font-weight: 700; color: var(--text-3); white-space: nowrap; }
  nav.slim .admin-head { padding-left: 0; text-align: center; }
  nav.slim .admin-head .label { width: auto; font-size: var(--fs-caption); }
  .brand { display: flex; align-items: center; gap: 10px; padding: 0 0 var(--s5) 10px; font-size: var(--fs-name); font-weight: 700; letter-spacing: -0.2px;
    white-space: nowrap; }
  .brand-text { display: flex; flex-direction: column; min-width: 0; }
  .toggle { width: 40px; height: 40px; flex-shrink: 0; margin-left: auto; border-radius: var(--r-md); border: 0; background: transparent; color: var(--text-2);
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
    nav.slim .me { flex-direction: column; padding: var(--s2) 0; gap: var(--s2); background: none; border-color: transparent; }
    nav.slim .me.current :global(.avatar) { outline: 2px solid var(--accent); }
    nav.slim .who { display: none; }
    /* Slim, the sidebar is too narrow for the menu, and cuts off what's
       past its edge: it opens beside it instead, along its foot. */
    nav.slim .menu { position: fixed; left: 84px; bottom: 16px; }
  }
  .server { font-size: var(--fs-meta); font-weight: 500; color: var(--text-2); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .items { position: relative; display: flex; flex-direction: column; gap: var(--s1); flex-grow: 1; }
  .pill { position: absolute; left: 0; top: 0; border-radius: var(--r-md); background: var(--accent-muted); pointer-events: none; }
  .pill.ready { transition: transform var(--move) var(--ease), width var(--move) var(--ease), height var(--move) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .pill.ready { transition: none; } }
  :global(:root[data-calm]) .pill.ready { transition: none; }
  .items a { display: flex; align-items: center; gap: var(--s3); height: 44px; padding: 0 var(--s3); border-radius: var(--r-md);
    color: var(--text-2); text-decoration: none; font-weight: 500; }
  /* Under the pointer: a faint wash of the text color and the words
     lighting, together over the quick token, as the app's sidebar. */
  .items a:hover { background: color-mix(in srgb, var(--text) 6%, transparent); color: var(--text); }
  .items a { position: relative; transition: color var(--quick) var(--ease), background-color var(--quick) var(--ease); }
  @media (prefers-reduced-motion: reduce) { .items, .items a { transition: none; } }
  .items a.current { color: var(--accent); font-weight: 600; }
  .items a.current:hover { background: transparent; }
  .me { display: flex; align-items: center; gap: var(--s3); padding: var(--s3); border-radius: var(--r-md); background: var(--raised); border: 1px solid var(--border); }
  .mine { display: flex; align-items: center; gap: var(--s3); min-width: 0; flex-grow: 1; color: inherit; text-decoration: none;
    border-radius: var(--r-sm); }
  .mine:hover .name { color: var(--accent); }
  .me.current { border-color: var(--accent); }
  .who { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex-grow: 1; }
  .name { font-size: var(--fs-body); font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .role { font-size: var(--fs-caption); color: var(--text-2); }
  .gear { display: inline-flex; align-items: center; justify-content: center; width: 36px; height: 36px; flex: none; border-radius: var(--r-sm);
    color: var(--text-2); }
  .gear:hover { background: var(--high); color: var(--text); }
  .gear.on { color: var(--accent); background: var(--accent-muted); }
  .gear:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .me { position: relative; }
  button.mine { border: 0; background: none; padding: 0; text-align: left; font: inherit; cursor: pointer; }
  .scrim { position: fixed; inset: 0; z-index: 9; }
  .menu { position: absolute; left: 0; bottom: calc(100% + 8px); z-index: 10; min-width: 216px; padding: 6px; display: flex; flex-direction: column;
    background: var(--raised); border: 1px solid var(--border-strong); border-radius: var(--r-md);
    box-shadow: 0 1px 0 rgb(255 255 255 / 0.05) inset, var(--shadow-md); }
  .menu a, .menu button { display: flex; align-items: center; gap: 10px; height: 40px; padding: 0 var(--s3); border: 0; border-radius: var(--r-sm);
    background: none; color: var(--text); font: inherit; font-weight: 500; text-decoration: none; text-align: left; cursor: pointer; }
  .menu a:hover, .menu button:hover { background: var(--high); color: var(--text); }
  .menu :global(svg) { color: var(--text-2); }
  .menu hr { border: 0; border-top: 1px solid var(--border); margin: 6px var(--s1); }
  .you-tab { display: none !important; }
  main { flex-grow: 1; min-width: 0; padding: 36px 44px; }
  .to-you { display: none; align-items: center; gap: 6px; color: var(--text-2); text-decoration: none; font-weight: 500;
    margin-bottom: var(--s4); }
  .to-you:hover { color: var(--accent); }

  /* A phone: the pages as tabs along the bottom, in thumb's reach (a
     member, with one page, has none), and no bar along the top: each page's
     own header names it, as the app's. */
  @media (max-width: 760px) {
    .shell { flex-direction: column; }
    nav { width: auto; height: 0; min-height: 0; position: static; z-index: 2; padding: 0; border: 0; }
    .brand { display: none; }
    .toggle { display: none; }
    .admin-head { display: none; }
    .long { display: none; }
    .brief { display: inline; }
    .items { position: fixed; left: 0; right: 0; bottom: 0; flex-direction: row; gap: 0; flex-grow: 0; height: auto;
      padding: 6px var(--s1) calc(6px + env(safe-area-inset-bottom)); background: var(--surface); border-top: 1px solid var(--border);
      transition: transform var(--move) var(--ease); }
    .items.away { transform: translateY(100%); }
    .items a { flex: 1 1 0; flex-direction: column; justify-content: center; gap: 3px; height: 56px; padding: 0 2px;
      font-size: var(--fs-caption); min-width: 0; }
    .items a.current { background: transparent; }
    .items a.current :global(svg) { background: var(--accent-muted); border-radius: var(--r-md); padding: 3px 14px; box-sizing: content-box; }
    /* You's photo sits on the same tinted pill when it's the tab you're on. */
    .items a.you-tab.current::before { content: ''; position: absolute; top: 5px; left: 50%; width: 52px; height: 30px; transform: translateX(-50%);
      border-radius: var(--r-md); background: var(--accent-muted); z-index: -1; }
    .items a.you-tab { isolation: isolate; }
    /* Four tabs: the first three places and You; the admin places are on
       the You page. */
    .items a:nth-child(n + 4):not(.you-tab), .items .admin-head { display: none; }
    .you-tab { display: flex !important; }
    .to-you { display: inline-flex; }
    .me { display: none; }
    main { padding: calc(var(--s5) + env(safe-area-inset-top)) var(--s4) calc(96px + env(safe-area-inset-bottom)); }
    .shell.immersive nav { display: none; }
    .shell.immersive main { padding: 0 0 env(safe-area-inset-bottom); }
  }
</style>
