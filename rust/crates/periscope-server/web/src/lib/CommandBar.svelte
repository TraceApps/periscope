<!-- The command bar (Ctrl+K or /), as the app's: type a computer's name,
     address or tag to connect, a verb first to do something else ("wake
     kitchen", "files media"), or a place to go to. Enter does the one
     that's lit; the arrows move it. The words are the app's
     (lib/command.js, held to the same cases). -->
<script>
  import { tick, untrack } from 'svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import { matchCommand, parseCommand, looksLikeAddress, fold } from './command.js';

  // pages: [{ path, label, icon }] the places this person has. gateway:
  // saved hosts are on. onGo(path): a place. onIntent(intent): a computer's
  // action (see command-intent). onClose: the bar's gone.
  let { pages, gateway = false, onGo, onIntent, onClose } = $props();

  let dialog;
  let input;
  let query = $state('');
  let lit = $state(0);
  let devices = $state([]);
  let hosts = $state([]);
  let reach = $state({});

  // Once, as it opens (not again if the Shell learns more meanwhile).
  $effect(() => {
    untrack(() => {
      dialog.showModal();
      input.focus();
      api('GET', '/devices').then((r) => (devices = r.devices ?? [])).catch(() => {});
      if (gateway) {
        api('GET', '/hosts').then((r) => (hosts = r.enabled ? r.hosts : [])).catch(() => {});
        api('GET', '/hosts-reachable').then((r) => (reach = { ...r })).catch(() => {});
      }
    });
  });

  const defaults = { ssh: 22, sftp: 22, rdp: 3389, vnc: 5900 };
  // What the bar may do to each, as its card and menu may.
  const targets = $derived([
    ...devices.map((d) => ({
      id: `d:${d.id}`, name: d.name, address: '', tags: d.tags ?? [], group: d.group ?? '',
      canConnect: d.online || (d.can_wake && d.manage), canWake: !d.online && d.can_wake && d.manage,
      canFiles: d.online && !!d.about?.files && d.access === 'unattended' && !d.temporary,
      hasPage: true, canShare: d.manage && !d.temporary, lastUsed: d.last_used ?? 0,
      sub: d.about?.name ?? '', icon: 'periscope-mark',
    })),
    ...hosts.map((h) => {
      const port = h.port !== defaults[h.protocol] ? `:${h.port}` : '';
      return {
        id: `h:${h.id}`, name: h.label, address: `${h.username ? `${h.username}@` : ''}${h.address}${port}`,
        tags: h.options?.tags ?? [], group: h.group ?? '',
        canConnect: true, canWake: h.mine && !!h.options?.mac && reach[h.id] !== true,
        // Any saved host's files, a desktop's over SSH, as its menu and the app's.
        canFiles: true, hasPage: false, canShare: h.mine, lastUsed: h.last_used ?? 0,
        sub: `${h.username ? `${h.username}@` : ''}${h.address}${port}`, icon: h.protocol === 'ssh' ? 'terminal-window' : h.protocol === 'vnc' ? 'monitor-play' : 'desktop-tower',
      };
    }),
  ]);

  const VERB_ICONS = { wake: 'lightning', files: 'folder-open', page: 'identification-card', share: 'share-network' };
  function title(verb, name) {
    if (verb === 'wake') return t('commandWake', { name });
    if (verb === 'files') return t('commandFiles', { name });
    if (verb === 'page') return t('commandPage', { name });
    if (verb === 'share') return t('commandShare', { name });
    return name;
  }

  // Every line, in order: the computers (an address to add first), then
  // the places; with nothing typed, the recently used and every place.
  const entries = $derived.by(() => {
    const q = query;
    const out = [];
    if (!q.trim()) {
      for (const tg of targets.filter((x) => x.lastUsed > 0 && x.canConnect).sort((a, b) => b.lastUsed - a.lastUsed).slice(0, 5)) {
        out.push({ key: `r:${tg.id}`, icon: tg.icon, title: tg.name, sub: tg.sub, section: t('commandBarRecent'), run: () => onIntent({ verb: 'connect', key: tg.id }) });
      }
    } else {
      const found = matchCommand(q, targets).slice(0, 8);
      // A saved one's own name or address: that one, not a new host.
      const exact = found.some((m) => fold(m.target.name) === fold(q.trim()) || fold(m.target.address) === fold(q.trim()));
      if (gateway && looksLikeAddress(q) && !exact) {
        out.push({ key: 'add', icon: 'plus', title: t('commandAddHost', { address: q.trim() }), section: t('commandBarComputers'), run: () => onIntent({ add: q.trim() }) });
      }
      for (const m of found) {
        out.push({ key: `${m.verb}:${m.target.id}`, icon: VERB_ICONS[m.verb] ?? m.target.icon, title: title(m.verb, m.target.name), sub: m.target.sub,
          section: t('commandBarComputers'), run: () => onIntent({ verb: m.verb, key: m.target.id }) });
      }
    }
    const { rest, said } = parseCommand(q);
    if (!said) {
      const fits = (label) => !rest || fold(label).startsWith(rest) || fold(label).split(/[^a-z0-9]+/).some((w) => w.startsWith(rest));
      for (const p of pages) {
        if (fits(p.label)) out.push({ key: `p:${p.path}`, icon: p.icon, title: p.label, section: t('commandBarGoTo'), run: () => onGo(p.path) });
      }
      if (gateway && fits(t('hostsAdd'))) out.push({ key: 'p:add', icon: 'plus', title: t('hostsAdd'), section: t('commandBarGoTo'), run: () => onIntent({ add: '' }) });
    }
    return out;
  });

  $effect(() => { if (lit >= entries.length) lit = 0; });

  async function run(e) {
    dialog.close();
    await tick();
    e.run();
  }
  function keys(e) {
    // Ctrl+K again: not the browser's search box.
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); return; }
    if (e.isComposing || !entries.length) return;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      lit = (lit + (e.key === 'ArrowDown' ? 1 : entries.length - 1)) % entries.length;
      document.getElementById(`cmd-${lit}`)?.scrollIntoView({ block: 'nearest' });
    } else if (e.key === 'Enter') {
      e.preventDefault();
      run(entries[lit]);
    }
  }
</script>

<dialog bind:this={dialog} class="bar" aria-label={t('commandBarTitle')} onclose={onClose}
  onclick={(e) => { if (e.target === dialog) dialog.close(); }}>
  <div class="find">
    <Icon name="magnifying-glass" size={20} />
    <input bind:this={input} bind:value={query} oninput={() => (lit = 0)} onkeydown={keys} placeholder={t('commandBarHint')}
      autocomplete="off" autocapitalize="off" spellcheck="false" role="combobox" aria-expanded="true" aria-controls="cmd-list"
      aria-activedescendant={entries.length ? `cmd-${lit}` : undefined}>
  </div>
  {#if entries.length}
    <ul id="cmd-list" class="list" role="listbox">
      {#each entries as e, i (e.key)}
        {#if i === 0 || entries[i - 1].section !== e.section}<li class="head" role="presentation">{e.section}</li>{/if}
        <!-- A combobox's option: the keys are the input's (arrows, Enter). -->
        <!-- svelte-ignore a11y_click_events_have_key_events -->
        <li id="cmd-{i}" class="row" class:lit={i === lit} role="option" aria-selected={i === lit}
          onmousemove={() => (lit = i)} onclick={() => run(e)}>
          <Icon name={e.icon} size={20} /><span class="title">{e.title}</span>{#if e.sub}<span class="sub">{e.sub}</span>{/if}
        </li>
      {/each}
    </ul>
  {:else}
    <p class="none">{t('commandBarNothing')}</p>
  {/if}
  <p class="keys">{t('commandBarKeys')}</p>
</dialog>

<style>
  .bar { position: fixed; top: 12vh; margin: 0 auto; width: min(640px, calc(100vw / var(--zoom, 1) - 32px)); max-height: 70vh; padding: 0;
    display: flex; flex-direction: column; border: 1px solid var(--border-strong); border-radius: var(--r-lg); background: var(--raised);
    color: var(--text); box-shadow: var(--shadow-lg); }
  .bar:not([open]) { display: none; }
  .bar::backdrop { background: rgb(3 5 8 / 0.45); }
  .find { display: flex; flex-direction: row; align-items: center; gap: var(--s3); padding: 0 var(--s4); border-bottom: 1px solid var(--border); color: var(--text-3); }
  /* Not a form's field: no box of its own, the bar is the box. */
  .bar .find input { flex: 1; width: auto; min-width: 0; height: 56px; margin: 0; padding: 0; border: 0; border-radius: 0; background: none;
    box-shadow: none; color: var(--text); font: inherit; font-size: var(--fs-name); outline: none; }
  .list { margin: 0; padding: var(--s2); list-style: none; overflow-y: auto; }
  .head { padding: 10px var(--s2) var(--s1); font-size: var(--fs-meta); font-weight: 600; color: var(--text-3); }
  .row { display: flex; align-items: center; gap: var(--s3); padding: 10px var(--s3); border-radius: var(--r-md); color: var(--text-2); cursor: pointer; }
  .row .title { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text); }
  .row .sub { max-width: min(260px, 45%); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: var(--fs-meta); color: var(--text-3);
    font-variant-numeric: tabular-nums; }
  .row.lit { background: var(--accent-muted); color: var(--accent); }
  .row.lit .title { color: var(--accent); font-weight: 600; }
  .none { margin: 0; padding: 20px; color: var(--text-2); }
  .keys { margin: 0; padding: var(--s2) var(--s4); border-top: 1px solid var(--border); font-size: var(--fs-meta); color: var(--text-3); }
</style>
