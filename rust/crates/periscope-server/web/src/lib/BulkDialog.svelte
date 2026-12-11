<!-- One action on what's selected on the Computers page (computers, saved
     hosts, or both), or on one card from its menu: asks for what it needs (a
     group, a tag, a yes), does it, and says so. When everything went, a
     notice and it's gone, as the app's; when anything didn't, each one is
     listed with why. onClose(true) if anything was done, and for a Wake the
     ids of the computers it went for, for the page to watch. -->
<script>
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import { toast } from './toast.svelte.js';
  import { cleanTag, tagSummary, TAG_LEN } from './tags.js';

  // synced: the person's saved hosts are kept in step with the app (a
  // deletion goes there too). current: the group the one thing moved is in.
  let { action, devices = [], hosts = [], groups = [], tags = [], synced = false, current = undefined, onClose } = $props();

  // What it acts on, as it was when it opened: what's picked can change under
  // it (a refresh, a filter), and only what was listed is acted on. Wake and
  // Update are the computers' alone.
  // svelte-ignore state_referenced_locally
  const forComputers = ['wake', 'update', 'remove'].includes(action);
  // svelte-ignore state_referenced_locally
  const ds = [...devices];
  // svelte-ignore state_referenced_locally
  const hs = forComputers ? [] : [...hosts];

  // Each action's glyph, as on the Computers page's bar.
  const icons = { wake: 'lightning', update: 'arrow-circle-up', move: 'squares-four', tag_add: 'plus', tag_remove: 'minus-circle', remove: 'minus-circle', delete: 'trash' };
  const names = [...ds.map((d) => d.name), ...hs.map((h) => h.label)];
  const what = ds.length && hs.length
    ? t('pickedBoth', { computers: t('pickedComputers', { count: ds.length }), hosts: t('pickedHosts', { count: hs.length }) })
    : ds.length ? t('pickedComputers', { count: ds.length }) : t('pickedHosts', { count: hs.length });
  const titles = {
    wake: t('bulkWakeTitle', { what }),
    update: t('bulkUpdateTitle', { what }),
    tag_add: t('bulkTagTitle'),
    tag_remove: t('bulkUntagTitle'),
    remove: t('bulkRemoveTitle', { count: ds.length }),
    delete: t('bulkDeleteTitle', { what }),
  };
  // svelte-ignore state_referenced_locally
  const title = action === 'move'
    ? (names.length === 1 ? t('hostMoveToGroupTitle', { host: names[0] }) : t('bulkMovePickedTitle', { what }))
    : titles[action];
  // What each action needs asked first; wake and update just go.
  // svelte-ignore state_referenced_locally
  const asks = ['move', 'tag_add', 'tag_remove', 'remove', 'delete'].includes(action);
  // A computer is always in a group; a saved host needn't be.
  const noneAllowed = ds.length === 0;

  let group = $state('');
  let naming = $state(false);
  let tag = $state('');
  let uninstall = $state(true);
  // svelte-ignore state_referenced_locally
  let phase = $state(asks ? 'ask' : 'run');
  let results = $state([]);
  let error = $state('');
  let changed = false;
  let newName = $state();

  const ready = $derived(
    action === 'move' ? naming && group.trim() !== '' : action === 'tag_add' || action === 'tag_remove' ? tag.trim() !== '' : true,
  );

  async function run() {
    phase = 'run';
    error = '';
    const g = group.trim();
    const asked = [];
    if (ds.length && action !== 'delete') {
      asked.push(api('POST', '/devices/bulk', { ids: ds.map((d) => d.id), action, group: g, tag, uninstall })
        .then((r) => r.results.map((x) => ({ ...x, key: `d${x.id}` }))));
    }
    if (hs.length) {
      asked.push(api('POST', '/hosts/bulk', { ids: hs.map((h) => h.id), action, group: g, tag })
        .then((r) => r.results.map((x) => ({ ...x, key: `h${x.id}` }))));
    }
    // Each half on its own: one failing doesn't hide what the other did.
    const settled = await Promise.allSettled(asked);
    results = settled.filter((x) => x.status === 'fulfilled').flatMap((x) => x.value);
    const failed = settled.find((x) => x.status === 'rejected');
    changed = results.some((r) => r.ok && r.changed !== false);
    if (!failed && results.every((r) => r.ok)) {
      toast(action === 'move' ? (g ? t('bulkMovedTo', { group: g }) : t('bulkMovedOut')) : tagged() ?? t('bulkAllDone', { count: results.length }));
      onClose(true, woken());
      return;
    }
    if (failed) error = failed.reason?.message ?? String(failed.reason);
    phase = results.length || !asks ? 'done' : 'ask';
  }

  // The computers a Wake went for.
  const woken = () => (action === 'wake' ? results.filter((r) => r.ok && r.key.startsWith('d')).map((r) => r.id) : []);

  // After Add Tag or Remove Tag: what's true of all of them (a tag some had
  // already, or none had), as the app's notice; null for the plain "Done".
  function tagged() {
    if (action !== 'tag_add' && action !== 'tag_remove') return null;
    const add = action === 'tag_add';
    const total = results.length;
    // A server from before it said: whatever went, changed.
    const n = results.filter((r) => r.changed !== false).length;
    const name = cleanTag(tag);
    switch (tagSummary(n, total)) {
      case 'none': return add ? t('bulkTagAllHad', { count: total, tag: name }) : t('bulkTagNoneHad', { count: total, tag: name });
      case 'some': return add ? t('bulkTagAddedSome', { tag: name, changed: n, total }) : t('bulkTagRemovedSome', { tag: name, changed: n, total });
      default: return null;
    }
  }

  function pickGroup(g) {
    group = g;
    run();
  }

  // Wake and Update ask nothing first: they go as it opens.
  $effect(() => {
    if (!asks) untrack(run);
  });

  $effect(() => {
    if (naming) newName?.focus();
  });

  const ok = $derived(results.filter((r) => r.ok).length);
  // The reason, without the computer's name again (it's beside it).
  const say = (r) => {
    const m = r.name && r.message.startsWith(r.name) ? r.message.slice(r.name.length).trim() : r.message;
    return m.charAt(0).toUpperCase() + m.slice(1);
  };
</script>

<Modal {title} onClose={() => onClose(changed, woken())}>
  {#snippet children()}
    {#if phase === 'ask'}
      {#if action === 'move'}
        <!-- As the app's: a group is one tap; a new one is named first. -->
        <div class="groups" role="group" aria-label={t('deviceGroup')}>
          {#each groups as g (g)}
            <button type="button" class="choice" class:on={current === g} aria-current={current === g ? 'true' : undefined} onclick={() => pickGroup(g)}>
              <Icon name="squares-four" size={20} /><span>{g}</span>{#if current === g}<Icon name="check" size={18} />{/if}
            </button>
          {/each}
          {#if noneAllowed}
            <button type="button" class="choice" class:on={current === null} aria-current={current === null ? 'true' : undefined} onclick={() => pickGroup('')}>
              <Icon name="selection-slash" size={20} /><span>{t('hostNoGroup')}</span>{#if current === null}<Icon name="check" size={18} />{/if}
            </button>
          {/if}
          <hr>
          {#if naming}
            <form class="new" onsubmit={(e) => { e.preventDefault(); if (ready) run(); }}>
              <label class="field">
                <span>{t('hostNewGroup')}</span>
                <input bind:this={newName} bind:value={group} maxlength="40" autocomplete="off" placeholder={t('editorGroupHint')}>
              </label>
            </form>
          {:else}
            <button type="button" class="choice" onclick={() => { group = ''; naming = true; }}>
              <Icon name="plus" size={20} /><span>{t('hostNewGroup')}</span>
            </button>
          {/if}
        </div>
      {:else if action === 'tag_add' || action === 'tag_remove'}
        <label class="field">
          <span>{t('deviceTagLabel')}</span>
          <input list="bulk-tags" bind:value={tag} maxlength={TAG_LEN} autocomplete="off" placeholder={t('deviceTagHint')}>
          <datalist id="bulk-tags">{#each tags as tg (tg)}<option value={tg}></option>{/each}</datalist>
          <span class="hint">{t('bulkTagHint')}</span>
        </label>
      {:else if action === 'remove'}
        <p class="muted">{t('bulkRemoveBody')}</p>
        <label class="check">
          <input type="checkbox" bind:checked={uninstall}>
          <span>{t('bulkUninstall')}
            <span class="hint">{t('bulkUninstallHint')}</span></span>
        </label>
      {:else if action === 'delete'}
        <p class="muted">{synced ? t('bulkDeleteBodySynced') : t('bulkDeleteBody')}</p>
      {/if}
      {#if action !== 'move' || names.length > 1}
        <ul class="names">{#each names.slice(0, 6) as name, i (i)}<li>{name}</li>{/each}{#if names.length > 6}<li class="more">{t('bulkAndMore', { count: names.length - 6 })}</li>{/if}</ul>
      {/if}
    {:else if phase === 'run'}
      <Spinner label={t('bulkWorking', { what: what.toLowerCase() })} />
    {:else}
      <p class="summary" class:bad={ok < results.length}>
        <Icon name={icons[action]} size={18} />{t('bulkResultTitle', { ok, total: results.length, failed: results.length - ok })}
      </p>
      <ul class="results">
        {#each results as r (r.key)}
          <li class:fail={!r.ok}>
            <span class="mark"><Icon name={r.ok ? 'check-circle' : 'warning-circle'} size={16} /></span>
            <span class="who">{r.name || `#${r.id}`}</span>
            <span class="say">{say(r)}</span>
          </li>
        {/each}
      </ul>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    {#if phase === 'ask'}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      {#if action !== 'move' || naming}
        <button class="button" class:danger={action === 'remove' || action === 'delete'} class:primary={action !== 'remove' && action !== 'delete'} type="button" disabled={!ready} onclick={run}>
          <Icon name={icons[action]} size={18} />{action === 'remove' ? t('bulkRemove') : action === 'delete' ? t('bulkDelete') : action === 'move' ? t('commonMove') : action === 'tag_add' ? t('bulkTag') : t('bulkUntag')}
        </button>
      {/if}
    {:else if phase === 'done'}
      <button class="button primary" type="button" onclick={close}>{t('manageDone')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .field { display: flex; flex-direction: column; gap: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
  .hint { font-size: var(--fs-meta); font-weight: 400; color: var(--text-3); }
  .check { display: flex; gap: 10px; align-items: flex-start; cursor: pointer; }
  .check .hint { display: block; }
  .groups { display: flex; flex-direction: column; gap: 2px; margin: 0 -8px; max-height: min(50vh, 420px); overflow: auto; }
  .choice { display: flex; align-items: center; gap: 14px; min-height: 44px; padding: 0 var(--s3); border: 0; border-radius: var(--r-sm);
    background: none; color: var(--text); font: inherit; font-weight: 500; text-align: left; cursor: pointer; }
  .choice > span { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .choice :global(svg) { flex: none; color: var(--text-2); }
  .choice.on, .choice.on :global(svg) { color: var(--accent); }
  .choice:hover { background: var(--high); }
  .choice:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .groups hr { width: calc(100% - 24px); margin: 6px var(--s3); border: 0; border-top: 1px solid var(--border); }
  .new { padding: var(--s1) var(--s3) 0; }
  .names { margin: var(--s1) 0 0; padding: 0; list-style: none; display: flex; flex-wrap: wrap; gap: 6px; }
  .names li { padding: 3px 10px; border-radius: var(--r-sm); background: var(--raised); font-size: var(--fs-meta); }
  .names .more { background: transparent; color: var(--text-3); }
  .summary { display: flex; align-items: center; gap: var(--s2); margin: 0; font-weight: 600; }
  .summary.bad { color: var(--danger); }
  .results { margin: 0; padding: 0; list-style: none; display: flex; flex-direction: column; max-height: 320px; overflow: auto;
    border: 1px solid var(--border); border-radius: var(--r-md); }
  .results li { display: grid; grid-template-columns: 22px minmax(0, 1fr) minmax(0, 1.6fr); gap: 10px; align-items: baseline;
    padding: 9px var(--s3); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .results li:last-child { border-bottom: 0; }
  .mark { color: var(--online); align-self: center; }
  .fail .mark { color: var(--danger); }
  .who { font-weight: 600; overflow: hidden; text-overflow: ellipsis; }
  .say { color: var(--text-2); font-size: var(--fs-meta); }
  .fail .say { color: var(--danger); }
</style>
