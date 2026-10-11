<!-- Terminals to saved hosts, several at once as tabs: another session to the
     same host or to any other one. What was typed to sign in to a host stays in
     this page's memory (gone when it's left) so another session to that host
     opens without asking again. -->
<script>
  import { untrack } from 'svelte';
  import { claimArrival, arrival } from '../lib/lens.svelte.js';
  import { api } from '../lib/api.js';
  import Icon from '../lib/Icon.svelte';
  import TerminalSession from './TerminalSession.svelte';

  let { id, onBack } = $props();

  let seq = 0;
  const open = (hostId, creds = null) => ({ key: ++seq, hostId, title: '', stage: 'form', creds });
  let tabs = $state([open(id)]);
  let active = $state(tabs[0].key);
  let hosts = $state([]);
  let adding = $state(false);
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
    const t = tabs.find((x) => x.key === active);
    if (t?.title) document.title = `${t.title} · Terminal`;
  });

  function add(hostId) {
    adding = false;
    const t = open(hostId, signedIn[hostId] ?? null);
    tabs.push(t);
    active = t.key;
  }

  function closeTab(key) {
    const at = tabs.findIndex((t) => t.key === key);
    if (at < 0) return;
    tabs.splice(at, 1);
    if (!tabs.length) return onBack();
    if (active === key) active = tabs[Math.max(0, at - 1)].key;
  }

  const labelOf = (hostId) => hosts.find((h) => h.id === hostId)?.label ?? 'Terminal';
  const dot = (stage) => (stage === 'terminal' ? 'on' : stage === 'connecting' ? 'wait' : stage === 'ended' || stage === 'failed' ? 'off' : '');
  const here = $derived(tabs.find((t) => t.key === active));
  // Opened from its card: the first pane is where the lens grows to.
  const arriving = claimArrival();
</script>

<header class="head">
  <button class="link" type="button" onclick={onBack}>&larr; Computers</button>
  <h1>Terminal</h1>
</header>

<div class="strip">
<!-- On a phone, the page's one bar: back, the sessions, and +. -->
<button class="back" type="button" aria-label="Back to Computers" title="Back to Computers" onclick={onBack}><Icon name="arrow-left" size={20} /></button>
<div class="tabs" role="tablist" aria-label="Sessions">
  {#each tabs as t (t.key)}
    <span class="tab" class:on={t.key === active}>
      <button type="button" role="tab" aria-selected={t.key === active} onclick={() => (active = t.key)}>
        <i class="dot {dot(t.stage)}" aria-hidden="true"></i><span class="name">{t.title || labelOf(t.hostId)}</span>
      </button>
      <button type="button" class="x" aria-label="Close {t.title || labelOf(t.hostId)}" onclick={() => closeTab(t.key)}><Icon name="x" size={14} /></button>
    </span>
  {/each}
</div>
  <span class="add">
    <button type="button" class="plus" aria-label="New Session" aria-haspopup="menu" aria-expanded={adding} onclick={() => (adding = !adding)}><Icon name="plus" size={16} /></button>
    {#if adding}
      <div class="menu" role="menu">
        {#if here}<button type="button" role="menuitem" onclick={() => add(here.hostId)}>Another session on {here.title || labelOf(here.hostId)}</button>{/if}
        {#each hosts.filter((h) => h.id !== here?.hostId) as h (h.id)}
          <button type="button" role="menuitem" onclick={() => add(h.id)}>{h.label}<span class="muted small">{h.username ? `${h.username}@` : ''}{h.address}</span></button>
        {/each}
      </div>
    {/if}
  </span>
</div>

{#each tabs as t (t.key)}
  <div class="pane" class:hidden={t.key !== active} data-lens={arriving && arrival.live && t.key === active ? '' : undefined}
    style:view-transition-name={arriving && arrival.live && t.key === active ? 'lens' : null}>
    <TerminalSession
      hostId={t.hostId}
      active={t.key === active}
      creds={t.creds ?? signedIn[t.hostId] ?? null}
      onTitle={(title) => (t.title = title)}
      onState={(stage) => (t.stage = stage)}
      onSignedIn={(c) => { signedIn[t.hostId] = c; }}
    />
  </div>
{/each}

<style>
  .head { display: flex; align-items: baseline; gap: 14px; flex-wrap: wrap; margin-bottom: 12px; }
  h1 { margin: 0; font-size: 22px; }
  .link { background: none; border: 0; color: var(--accent); font: inherit; cursor: pointer; padding: 0; }
  .strip { display: flex; align-items: flex-end; gap: 8px; margin-bottom: 14px; border-bottom: 1px solid var(--border); position: relative; }
  .tabs { display: flex; align-items: stretch; gap: 4px; overflow-x: auto; scrollbar-width: none; flex: 1; min-width: 0; }
  .tab { display: inline-flex; align-items: center; flex: none; border-radius: var(--r-sm) 8px 0 0; border: 1px solid transparent; border-bottom: 0; }
  .tab.on { background: var(--surface); border-color: var(--border); }
  .tab > button { background: none; border: 0; color: var(--text-2); font: inherit; font-size: 14px; font-weight: 600; cursor: pointer; }
  .tab > button:first-child { display: inline-flex; align-items: center; gap: 8px; padding: 9px 4px 9px 12px; max-width: 220px; }
  .tab.on > button:first-child { color: var(--text); }
  .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .x { display: inline-flex; padding: 6px; margin-right: 4px; border-radius: var(--r-sm); }
  .x:hover { background: var(--high); color: var(--text); }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); flex: none; }
  .dot.on { background: var(--online); }
  .dot.wait { background: var(--asleep, #d9a400); }
  .dot.off { background: var(--danger); }
  .add { display: inline-flex; align-items: center; padding-bottom: 4px; }
  .plus { display: inline-flex; width: 34px; height: 34px; align-items: center; justify-content: center; border-radius: var(--r-sm); border: 1px solid var(--border-strong); background: var(--raised); color: var(--text); cursor: pointer; }
  .menu { position: absolute; top: 100%; right: 0; z-index: 5; display: flex; flex-direction: column; min-width: 240px; max-height: 320px; overflow: auto; padding: 6px; border: 1px solid var(--border-strong); border-radius: var(--r-md); background: var(--raised); box-shadow: 0 8px 24px rgb(0 0 0 / 0.25); }
  .menu button { display: flex; flex-direction: column; align-items: flex-start; gap: 2px; padding: 8px 10px; border: 0; border-radius: var(--r-sm); background: none; color: var(--text); font: inherit; font-size: 14px; cursor: pointer; text-align: left; }
  .menu button:hover { background: var(--high); }
  .small { font-size: 12.5px; }
  .pane.hidden { display: none; }
  .back { display: none; }
  @media (max-width: 760px) {
    .head { display: none; }
    .strip { position: sticky; top: 0; z-index: 3; min-height: 48px; align-items: center; margin: 0 0 8px; padding: 0 8px; background: var(--canvas); }
    .back { display: inline-flex; align-items: center; justify-content: center; flex: none; width: 40px; height: 40px; border: 0; border-radius: var(--r-sm);
      background: transparent; color: var(--text); cursor: pointer; }
    .add { padding-bottom: 0; }
    .pane { padding: 0 8px; }
  }
</style>
