<!-- Terminals to saved hosts, several at once as tabs: another session to the
     same host or to any other one. What was typed to sign in to a host stays in
     this page's memory (gone when it's left) so another session to that host
     opens without asking again. -->
<script>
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

  let { id, onBack } = $props();

  let seq = 0;
  const open = (hostId, creds = null) => ({ key: ++seq, hostId, title: '', stage: 'form', creds });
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
    if (cur?.title) document.title = `${cur.title} · ${t('settingsTerminal')}`;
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

  const labelOf = (hostId) => hosts.find((h) => h.id === hostId)?.label ?? t('settingsTerminal');
  const dot = (stage) => (stage === 'terminal' ? 'on' : stage === 'connecting' ? 'wait' : stage === 'ended' || stage === 'failed' ? 'off' : '');
  const here = $derived(tabs.find((t) => t.key === active));
  // Opened from its card: the first pane is where the lens grows to.
  const arriving = claimArrival();
</script>

<header class="head">
  <button class="link tall-hit" type="button" onclick={onBack}>&larr; {t('navHosts')}</button>
  <h1>{t('settingsTerminal')}</h1>
</header>

<div class="strip">
<!-- On a phone, the page's one bar: back, the sessions, and +. -->
<button class="back" type="button" aria-label={t('sessionBackToComputers')} title={t('sessionBackToComputers')} onclick={onBack}><Icon name="arrow-left" size={20} /></button>
<div class="tabs" role="tablist" aria-label={t('navSessions')}>
  {#each tabs as tab (tab.key)}
    <span class="tab" class:on={tab.key === active}>
      <button type="button" role="tab" aria-selected={tab.key === active} onclick={() => (active = tab.key)}>
        <i class="dot {dot(tab.stage)}" aria-hidden="true"></i><span class="name">{tab.title || labelOf(tab.hostId)}</span>
      </button>
      <button type="button" class="x" aria-label={t('terminalCloseTab', { name: tab.title || labelOf(tab.hostId) })} onclick={() => closeTab(tab.key)}><Icon name="x" size={14} /></button>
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

{#each tabs as tab (tab.key)}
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

{#if asking}
  <DisconnectConfirm host={asking.title || labelOf(asking.hostId)} onStay={() => (asking = null)}
    onDisconnect={() => { const key = asking.key; asking = null; closeTab(key, true); }} />
{/if}

<style>
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: var(--s3); }
  h1 { margin: 0; font-size: var(--fs-title); }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .strip { display: flex; align-items: flex-end; gap: var(--s2); margin-bottom: 14px; border-bottom: 1px solid var(--border); position: relative; }
  .tabs { display: flex; align-items: stretch; gap: var(--s1); overflow-x: auto; scrollbar-width: none; flex: 1; min-width: 0; }
  .tab { display: inline-flex; align-items: center; flex: none; border-radius: var(--r-sm) 8px 0 0; border: 1px solid transparent; border-bottom: 0; }
  .tab.on { background: var(--surface); border-color: var(--border); }
  .tab > button { background: none; border: 0; color: var(--text-2); font: inherit; font-size: var(--fs-body); font-weight: 600; cursor: pointer; }
  .tab > button:first-child { display: inline-flex; align-items: center; gap: var(--s2); padding: 9px var(--s1) 9px var(--s3); max-width: 220px; }
  .tab.on > button:first-child { color: var(--text); }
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
