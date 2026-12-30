<!-- Terminals to saved hosts, several at once as tabs: another session to the
     same host or to any other one. What was typed to sign in to a host stays in
     this page's memory (gone when it's left) so another session to that host
     opens without asking again. The tabs can be dragged into another order and
     kept in named, colored groups, as the app's
     (lib/features/sessions/tab_strip.dart). -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import { untrack, tick } from 'svelte';
  import { transfersGoing, mayLeave } from '../lib/uploads.js';
  import { claimArrival, arrival } from '../lib/lens.svelte.js';
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import { t } from '../lib/i18n.js';
  import { menuKeys } from '../lib/menu-keys.js';
  import TerminalSession from './TerminalSession.svelte';
  import DisconnectConfirm from '../lib/DisconnectConfirm.svelte';
  import { confirmDisconnect } from '../lib/session-prefs.js';
  import TabGroupDialog from '../lib/TabGroupDialog.svelte';
  import { ACCENTS } from '../lib/accents.g.js';
  import { tabDrag } from '../lib/tab-drag.js';
  import { addToGroup, dropSpot, moveGroup, moveTab, nextGroupColor, removeFromGroup, stepGroup, stepTab, ungroup } from '../lib/tab-order.js';

  let { id, onBack } = $props();

  let seq = 0;
  const open = (hostId, creds = null) => ({ key: ++seq, hostId, title: '', stage: 'form', creds, group: null });
  let tabs = $state([open(id)]);
  let active = $state(tabs[0].key);
  let hosts = $state([]);
  let adding = $state(false);
  let plusBtn = $state(null);
  // What was typed, by host: only in this page's memory.
  const signedIn = {};

  $effect(() => {
    api('GET', '/hosts').then((r) => { hosts = r.hosts.filter((h) => h.protocol === 'ssh'); }).catch(() => {});
  });
  // Opened from a link to another host: a tab for it.
  $effect(() => {
    const want = id;
    // Only when the address names another host: closing a tab must not bring it back.
    untrack(() => {
      if (!tabs.some((t) => t.hostId === want)) {
        const t = open(want);
        tabs.push(t);
        active = t.key;
      }
    });
  });
  $effect(() => {
    const cur = tabs.find((x) => x.key === active);
    if (cur?.title) document.title = `${cur.title}, ${t('settingsTerminal')}`;
  });

  function add(hostId) {
    adding = false;
    const t = open(hostId, signedIn[hostId] ?? null);
    tabs.push(t);
    active = t.key;
  }

  // A live session's tab asks first when Settings says to, as the app's tabs.
  let asking = $state(null);
  async function closeTab(key, asked = false) {
    const at = tabs.findIndex((t) => t.key === key);
    if (at < 0) return;
    // Files on their way: that's the question (asked before anything
    // closes; staying keeps the tab and its files), else Settings' own.
    if (!asked && transfersGoing()) {
      if (!mayLeave(t('filesLeaveBody'))) return;
    } else if (!asked && tabs[at].stage === 'terminal' && confirmDisconnect()) { asking = tabs[at]; return; }
    tabs.splice(at, 1);
    // The tab's Files goes first (stopping what it was sending), so leaving
    // the page doesn't ask again.
    if (!tabs.length) { await tick(); return onBack(); }
    if (active === key) active = tabs[Math.max(0, at - 1)].key;
  }

  // Several at once (a group, or all the others): asked once for them all.
  let askingMany = $state(null);
  async function closeTabs(keys, asked = false) {
    if (keys.length === 1 && !asked) return closeTab(keys[0]);
    if (!asked && transfersGoing()) {
      if (!mayLeave(t('filesLeaveBody'))) return;
    } else if (!asked && confirmDisconnect() && tabs.some((x) => keys.includes(x.key) && x.stage === 'terminal')) { askingMany = keys; return; }
    const at = tabs.findIndex((x) => x.key === active);
    const left = tabs.slice(0, at).findLast((x) => !keys.includes(x.key));
    tabs = tabs.filter((x) => !keys.includes(x.key));
    if (!tabs.length) { await tick(); return onBack(); }
    if (!tabs.some((x) => x.key === active)) active = (left ?? tabs[0]).key;
  }

  // Groups: a name, a color, and whether its tabs are put away behind its
  // name. One nobody is in any more isn't shown, and its color is free.
  let groupSeq = 0;
  const groups = $state({});
  const places = () => tabs.map((x) => ({ id: x.key, group: x.group }));
  function arrange(to) {
    const byKey = new Map(tabs.map((x) => [x.key, x]));
    tabs = to.map(({ id: key, group }) => { const x = byKey.get(key); x.group = group; return x; });
  }
  const openGroups = $derived([...new Set(tabs.map((x) => x.group))].filter((g) => g !== null).map((g) => groups[g]));
  const hex = (color) => ACCENTS.find(([, n]) => n === color)[0];
  const nameOf = (tab) => tab.title || labelOf(tab.hostId);

  // What's on the strip, in order: a group's name before its tabs. A closed
  // group keeps only the tab that's on screen.
  const shown = $derived.by(() => {
    const out = [];
    let last = null;
    let first = false;
    tabs.forEach((tab, index) => {
      const g = tab.group === null ? null : groups[tab.group];
      if (g && g.id !== last) { out.push({ id: `g${g.id}`, name: g, index, group: g.id }); first = true; }
      last = tab.group;
      if (g?.collapsed && tab.key !== active) return;
      out.push({ id: tab.key, tab, index, group: tab.group, first: !!g && first });
      first = false;
    });
    return out;
  });

  // Dragging: where it would land, and the strip scrolling at either end.
  let strip = $state(null);
  let dragging = $state(null);
  let spot = $state(null);
  let dragX = 0;
  let scrolling = 0;
  function over(id, x) {
    dragging = id;
    dragX = x;
    const items = [...strip.querySelectorAll('[data-item]')].map((el, i) => {
      const { left: start, right: end } = el.getBoundingClientRect();
      const it = shown[i];
      return { start, end, index: it.index, group: it.group, name: !!it.name, collapsed: !!it.name?.collapsed, first: !!it.first };
    });
    spot = dropSpot(items, tabs.length, x);
    if (!scrolling) scrolling = requestAnimationFrame(scroll);
  }
  function scroll() {
    scrolling = 0;
    if (dragging === null || !strip) return;
    const box = strip.getBoundingClientRect();
    const by = dragX < box.left + 28 ? -6 : dragX > box.right - 28 ? 6 : 0;
    const was = strip.scrollLeft;
    strip.scrollLeft += by;
    if (strip.scrollLeft !== was) over(dragging, dragX);
  }
  function endDrag() { dragging = null; spot = null; }
  const dragOf = (it) => ({
    onMove: (x) => over(it.id, x),
    onDrop: () => {
      const s = spot;
      endDrag();
      if (!s) return;
      if (it.name) arrange(moveGroup(places(), it.group, s.index));
      else if (s.on) arrange(addToGroup(places(), it.id, s.into));
      else arrange(moveTab(places(), it.id, s.index, s));
    },
    onCancel: endDrag,
    onHold: (x, y) => openMenu(it, x, y),
  });

  // Everything a drag does, and closing, in a menu: a right click, a long
  // press, or Shift+F10.
  let menu = $state(null);
  function openMenu(it, x, y, trigger = null) {
    menu = { items: it.name ? groupMenu(it.name) : tabMenu(it.tab), label: it.name ? t('computersGroupActions', { group: it.name.name }) : t('tabsActions', { name: nameOf(it.tab) }), x, y, trigger };
  }
  function menuAt(e, it) {
    e.preventDefault();
    const el = e.currentTarget.querySelector('button');
    const box = e.currentTarget.getBoundingClientRect();
    // From the keyboard there's no pointer: under the tab.
    const keys = e.button !== 2;
    openMenu(it, keys ? box.left : e.clientX, keys ? box.bottom : e.clientY, el);
  }
  function moves(now, left, right) {
    const out = [];
    if (left !== now) out.push({ label: t('tabsMoveLeft'), run: () => arrange(left) });
    if (right !== now) out.push({ label: t('tabsMoveRight'), run: () => arrange(right) });
    if (out.length) out.push('-');
    return out;
  }
  function tabMenu(tab) {
    const now = places();
    const others = tabs.filter((x) => x.key !== tab.key).map((x) => x.key);
    return [
      ...moves(now, stepTab(now, tab.key, -1), stepTab(now, tab.key, 1)),
      { label: t('hostNewGroup'), run: () => (naming = { tab: tab.key, name: freeName(), color: nextGroupColor(openGroups.map((g) => g.color)) }) },
      ...openGroups.filter((g) => g.id !== tab.group).map((g) => ({ label: t('tabsAddTo', { group: g.name }), run: () => arrange(addToGroup(places(), tab.key, g.id)) })),
      ...(tab.group === null ? [] : [{ label: t('tabsRemoveFromGroup'), run: () => arrange(removeFromGroup(places(), tab.key)) }]),
      '-',
      ...(others.length ? [{ label: t('tabsCloseOthers'), run: () => closeTabs(others) }] : []),
      { label: t('commonClose'), run: () => closeTab(tab.key) },
    ];
  }
  function groupMenu(g) {
    const now = places();
    return [
      ...moves(now, stepGroup(now, g.id, -1), stepGroup(now, g.id, 1)),
      { label: t('tabsGroupEdit'), run: () => (naming = { group: g.id, name: g.name, color: g.color }) },
      { label: t('tabsUngroup'), run: () => arrange(ungroup(places(), g.id)) },
      '-',
      { label: t('tabsCloseGroup'), danger: true, run: () => closeTabs(tabs.filter((x) => x.group === g.id).map((x) => x.key)) },
    ];
  }
  // Kept on screen, whatever the tab's place.
  function place(node) {
    const { width, height } = node.getBoundingClientRect();
    node.style.left = `${Math.max(8, Math.min(menu.x, innerWidth - width - 8))}px`;
    node.style.top = `${Math.max(8, Math.min(menu.y, innerHeight - height - 8))}px`;
    node.querySelector('[role="menuitem"]')?.focus({ preventScroll: true });
  }

  // New Group and Edit Group.
  let naming = $state(null);
  function freeName() {
    for (let number = 1; ; number++) {
      const name = t('tabsGroupDefault', { number });
      if (!openGroups.some((g) => g.name === name)) return name;
    }
  }
  function saveGroup({ name, color }) {
    if (naming.group) { Object.assign(groups[naming.group], { name, color }); return; }
    // The session may have ended while it was asked.
    if (!tabs.some((x) => x.key === naming.tab)) return;
    const made = ++groupSeq;
    groups[made] = { id: made, name, color, collapsed: false };
    arrange(addToGroup(places(), naming.tab, made));
  }
  // The terminals keep their own order on the page, so moving a tab never
  // touches the session under it.
  const panes = $derived([...tabs].sort((a, b) => a.key - b.key));

  const labelOf = (hostId) => hosts.find((h) => h.id === hostId)?.label ?? t('settingsTerminal');
  const dot = (stage) => (stage === 'terminal' ? 'on' : stage === 'connecting' ? 'wait' : stage === 'ended' || stage === 'failed' ? 'off' : '');
  const here = $derived(tabs.find((t) => t.key === active));
  // Opened from its card: the first pane is where the lens grows to.
  const arriving = claimArrival();
</script>

<!-- The way back above the title, as every sub-page's. -->
<div class="head">
  <PageHead title={t('settingsTerminal')} back={t('navHosts')} backHref="/devices" {onBack} />
</div>

<div class="strip">
<!-- On a phone, the page's one bar: back, the sessions, and +. -->
<button class="back" type="button" aria-label={t('sessionBackToComputers')} title={t('sessionBackToComputers')} onclick={onBack}><Icon name="arrow-left" size={20} /></button>
<div class="tabs" role="tablist" aria-label={t('navSessions')} bind:this={strip}>
  {#each shown as it, i (it.id)}
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <span data-item class:tab={!!it.tab} class:group={!!it.name} class:on={it.tab?.key === active} class:in={it.tab && it.group !== null}
      class:dragged={dragging === it.id} class:before={spot && !spot.on && spot.mark === i} class:after={spot && spot.mark === shown.length && i === shown.length - 1}
      class:landing={spot?.on && spot.mark === i} style:--group={it.group === null ? undefined : hex(groups[it.group].color)}
      role="presentation" use:tabDrag={dragOf(it)} oncontextmenu={(e) => menuAt(e, it)}
      onauxclick={(e) => { if (e.button === 1 && it.tab) { e.preventDefault(); closeTab(it.tab.key); } }}>
      {#if it.name}
        <button type="button" aria-expanded={!it.name.collapsed} aria-label={t('tabsGroupCount', { group: it.name.name, count: tabs.filter((x) => x.group === it.group).length })}
          title={t(it.name.collapsed ? 'hostsGroupExpand' : 'hostsGroupCollapse', { group: it.name.name })}
          onclick={() => (it.name.collapsed = !it.name.collapsed)}>
          <span class="name">{it.name.name}</span>{#if it.name.collapsed}<span>{tabs.filter((x) => x.group === it.group).length}</span>{/if}
        </button>
      {:else}
        <button type="button" role="tab" aria-selected={it.tab.key === active} onclick={() => (active = it.tab.key)}>
          <i class="dot {dot(it.tab.stage)}" aria-hidden="true"></i><span class="name">{nameOf(it.tab)}</span>
        </button>
        <button type="button" class="x" aria-label={t('terminalCloseTab', { name: nameOf(it.tab) })} onclick={() => closeTab(it.tab.key)}><Icon name="x" size={14} /></button>
      {/if}
    </span>
  {/each}
</div>
  <span class="add">
    <button type="button" class="plus" aria-label={t('terminalNewSession')} aria-haspopup="menu" aria-expanded={adding} bind:this={plusBtn} onclick={() => (adding = !adding)}><Icon name="plus" size={16} /></button>
    {#if adding}
      <div class="menu" role="menu" tabindex="-1" aria-label={t('terminalNewSession')} use:menuKeys={{ onClose: () => (adding = false), trigger: plusBtn }}>
        {#if here}<button type="button" role="menuitem" onclick={() => add(here.hostId)}>{t('terminalAnotherSession', { name: here.title || labelOf(here.hostId) })}</button>{/if}
        {#each hosts.filter((h) => h.id !== here?.hostId) as h (h.id)}
          <button type="button" role="menuitem" onclick={() => add(h.id)}>{h.label}<span class="muted small">{h.username ? `${h.username}@` : ''}{h.address}</span></button>
        {/each}
      </div>
    {/if}
  </span>
</div>

{#each panes as tab (tab.key)}
  <div class="pane" class:hidden={tab.key !== active} data-lens={arriving && arrival.live && tab.key === active ? '' : undefined}
    style:view-transition-name={arriving && arrival.live && tab.key === active ? 'lens' : null}>
    <TerminalSession
      hostId={tab.hostId}
      active={tab.key === active}
      creds={tab.creds ?? signedIn[tab.hostId] ?? null}
      onTitle={(title) => (tab.title = title)}
      onState={(stage) => (tab.stage = stage)}
      onSignedIn={(c) => { signedIn[tab.hostId] = c; }}
      {onBack}
    />
  </div>
{/each}

{#if menu}
  <div class="menu tab-menu" role="menu" tabindex="-1" aria-label={menu.label} use:place use:menuKeys={{ onClose: () => (menu = null), trigger: menu.trigger }}>
    {#each menu.items as item, i (i)}
      {#if item === '-'}<hr>{:else}<button type="button" role="menuitem" class:danger={item.danger} onclick={() => { menu = null; item.run(); }}>{item.label}</button>{/if}
    {/each}
  </div>
{/if}

{#if naming}
  <TabGroupDialog title={t(naming.group ? 'tabsGroupEdit' : 'hostNewGroup')} name={naming.name} color={naming.color} onSave={saveGroup} onClose={() => (naming = null)} />
{/if}

{#if askingMany}
  <DisconnectConfirm count={askingMany.length} onStay={() => (askingMany = null)}
    onDisconnect={() => { const keys = askingMany; askingMany = null; closeTabs(keys, true); }} />
{/if}

{#if asking}
  <DisconnectConfirm host={asking.title || labelOf(asking.hostId)} onStay={() => (asking = null)}
    onDisconnect={() => { const key = asking.key; asking = null; closeTab(key, true); }} />
{/if}

<style>
  .head :global(.page-head) { margin-bottom: var(--s3); }
  .strip { display: flex; align-items: flex-end; gap: var(--s2); margin-bottom: 14px; border-bottom: 1px solid var(--border); position: relative; }
  .tabs { display: flex; align-items: stretch; gap: var(--s1); overflow-x: auto; scrollbar-width: none; flex: 1; min-width: 0; }
  .tab { display: inline-flex; align-items: center; flex: none; border-radius: var(--r-sm) 8px 0 0; border: 1px solid transparent; border-bottom: 0; }
  .tab.on { background: var(--surface); border-color: var(--border); }
  .tab > button { background: none; border: 0; color: var(--text-2); font: inherit; font-size: var(--fs-body); font-weight: 600; cursor: pointer; }
  .tab > button:first-child { display: inline-flex; align-items: center; gap: var(--s2); padding: 9px var(--s1) 9px var(--s3); max-width: 220px; }
  .tab.on > button:first-child { color: var(--text); }
  .tabs > span { position: relative; touch-action: pan-x; user-select: none; -webkit-user-select: none; -webkit-touch-callout: none; }
  .tab.in { box-shadow: inset 0 -3px var(--group); }
  /* A group's name, in its color; the colors are all light, in every theme. */
  .group { display: inline-flex; align-items: center; flex: none; }
  .group > button { display: inline-flex; align-items: center; gap: 6px; max-width: 160px; min-height: 28px; padding: 0 var(--s2); border: 0; border-radius: var(--r-sm);
    background: var(--group); color: #1c1505; font: inherit; font-size: var(--fs-meta); font-weight: 600; cursor: pointer; }
  .group > button:focus-visible { outline: 2px solid var(--accent); outline-offset: -4px; }
  .group.landing > button { box-shadow: inset 0 0 0 2px var(--accent), inset 0 0 0 4px #1c1505; }
  @media (pointer: coarse) { .group > button { min-height: 36px; } }
  .dragged { opacity: 0.4; }
  /* Where a dragged tab would land. */
  .before::before, .after::after { content: ''; position: absolute; top: 4px; bottom: 4px; width: 2px; background: var(--accent); }
  .before::before { left: -1px; }
  .after::after { right: 0; }
  .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .x { display: inline-flex; padding: 6px; margin-right: var(--s1); border-radius: var(--r-sm); }
  .x:hover { background: var(--high); color: var(--text); }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); flex: none; }
  .dot.on { background: var(--online); }
  .dot.wait { background: var(--asleep, #d9a400); }
  .dot.off { background: var(--danger); }
  .add { display: inline-flex; align-items: center; padding-bottom: var(--s1); }
  .plus { display: inline-flex; width: 34px; height: 34px; align-items: center; justify-content: center; border-radius: var(--r-sm); border: 1px solid var(--border-strong); background: var(--raised); color: var(--text); cursor: pointer; }
  .menu { position: absolute; top: 100%; right: 0; z-index: 5; display: flex; flex-direction: column; min-width: 240px; max-height: 320px; overflow: auto; padding: 6px; border: 1px solid var(--border-strong); border-radius: var(--r-md); background: var(--raised); box-shadow: var(--shadow-md); }
  .menu button { display: flex; flex-direction: column; align-items: flex-start; gap: 2px; padding: var(--s2) 10px; border: 0; border-radius: var(--r-sm); background: none; color: var(--text); font: inherit; font-size: var(--fs-body); cursor: pointer; text-align: left; }
  .menu button:hover { background: var(--high); }
  .tab-menu { position: fixed; top: 0; left: 0; right: auto; z-index: 20; min-width: 200px; max-width: min(320px, calc(100vw - 16px)); max-height: calc(100vh - 16px); }
  .tab-menu button { display: block; flex: none; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .tab-menu button:focus-visible { background: var(--high); outline: 0; }
  .tab-menu .danger { color: var(--danger); }
  .tab-menu hr { width: 100%; margin: 6px 0; border: 0; border-top: 1px solid var(--border); }
  .small { font-size: var(--fs-meta); }
  .pane.hidden { display: none; }
  .back { display: none; }
  @media (max-width: 760px) {
    .head { display: none; }
    .strip { position: sticky; top: 0; z-index: 3; min-height: 48px; align-items: center; margin: 0 0 var(--s2); padding: 0 var(--s2); background: var(--canvas); }
    .back { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 40px; height: 40px; border: 0; border-radius: var(--r-sm);
      background: transparent; color: var(--text); cursor: pointer; }
    .add { padding-bottom: 0; }
    .pane { padding: 0 var(--s2); }
  }
</style>
