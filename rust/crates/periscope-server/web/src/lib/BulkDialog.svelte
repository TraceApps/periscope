<!-- One action on the computers selected on the Computers page: asks for what
     it needs (a group, a tag), does it, and lists what happened to each
     computer, so none fails without a word. onClose(true) if anything was
     done. -->
<script>
  import { api } from './api.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';

  let { action, devices, groups = [], tags = [], onClose } = $props();

  // Each action's glyph, as on the Computers page's bar.
  const icons = { wake: 'lightning', update: 'arrow-circle-up', move: 'squares-four', tag_add: 'plus', tag_remove: 'minus-circle', remove: 'minus-circle' };
  const titles = {
    wake: 'Wake',
    update: 'Update Agent On',
    move: 'Move to a Group',
    tag_add: 'Add a Tag to',
    tag_remove: 'Remove a Tag from',
    remove: 'Remove',
  };
  // The dialog is made afresh for each action, so these are read once.
  // svelte-ignore state_referenced_locally
  const n = devices.length;
  const noun = `${n} Computer${n === 1 ? '' : 's'}`;
  // svelte-ignore state_referenced_locally
  const title = action === 'move' ? `Move ${noun} to a Group` : `${titles[action]} ${noun}`;
  // What each action needs asked first; wake and update just go.
  // svelte-ignore state_referenced_locally
  const asks = ['move', 'tag_add', 'tag_remove', 'remove'].includes(action);

  let group = $state('');
  let tag = $state('');
  let uninstall = $state(true);
  // svelte-ignore state_referenced_locally
  let phase = $state(asks ? 'ask' : 'run');
  let results = $state([]);
  let error = $state('');
  let changed = false;

  const ready = $derived(
    action === 'move' ? group.trim() !== '' : action === 'tag_add' || action === 'tag_remove' ? tag.trim() !== '' : true,
  );

  async function run() {
    phase = 'run';
    error = '';
    try {
      const r = await api('POST', '/devices/bulk', { ids: devices.map((d) => d.id), action, group, tag, uninstall });
      results = r.results;
      changed = r.ok > 0;
      phase = 'done';
    } catch (e) {
      error = e.message;
      phase = asks ? 'ask' : 'done';
    }
  }

  $effect(() => {
    if (!asks) run();
  });

  const ok = $derived(results.filter((r) => r.ok).length);
  // The reason, without the computer's name again (it's beside it).
  const say = (r) => {
    const m = r.name && r.message.startsWith(r.name) ? r.message.slice(r.name.length).trim() : r.message;
    return m.charAt(0).toUpperCase() + m.slice(1);
  };
</script>

<Modal {title} onClose={() => onClose(changed)}>
  {#snippet children()}
    {#if phase === 'ask'}
      {#if action === 'move'}
        <label class="field">
          <span>Group</span>
          <input list="bulk-groups" bind:value={group} maxlength="40" autocomplete="off" placeholder="Home, Office, Family">
          <datalist id="bulk-groups">{#each groups as g (g)}<option value={g}></option>{/each}</datalist>
        </label>
      {:else if action === 'tag_add' || action === 'tag_remove'}
        <label class="field">
          <span>Tag</span>
          <input list="bulk-tags" bind:value={tag} maxlength="24" autocomplete="off" placeholder="office, laptop, kiosk">
          <datalist id="bulk-tags">{#each tags as t (t)}<option value={t}></option>{/each}</datalist>
          <span class="hint">Letters, digits, dashes and dots. Tags help you find computers and act on them together.</span>
        </label>
      {:else if action === 'remove'}
        <p class="muted">They leave the server and everyone they're shared with. Their agents stop connecting to this server. To add one again, make a new install link.</p>
        <label class="check">
          <input type="checkbox" bind:checked={uninstall}>
          <span>Also uninstall Periscope Agent from them
            <span class="hint">An offline one uninstalls itself when it's next on.</span></span>
        </label>
      {/if}
      <ul class="names">{#each devices.slice(0, 6) as d (d.id)}<li>{d.name}</li>{/each}{#if n > 6}<li class="more">and {n - 6} more</li>{/if}</ul>
    {:else if phase === 'run'}
      <Spinner label="Working on {noun.toLowerCase()}…" />
    {:else}
      <p class="summary" class:bad={ok < results.length}>
        <Icon name={icons[action]} size={18} />Done: {ok} of {results.length}.{#if ok < results.length} {results.length - ok} failed.{/if}
      </p>
      <ul class="results">
        {#each results as r (r.id)}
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
      <button class="button text" type="button" onclick={close}>Cancel</button>
      <button class="button" class:danger={action === 'remove'} class:primary={action !== 'remove'} type="button" disabled={!ready} onclick={run}>
        <Icon name={icons[action]} size={18} />{action === 'remove' ? 'Remove' : action === 'move' ? 'Move' : action === 'tag_add' ? 'Add Tag' : 'Remove Tag'}
      </button>
    {:else if phase === 'done'}
      <button class="button primary" type="button" onclick={close}>Done</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .field { display: flex; flex-direction: column; gap: 8px; font-size: 13px; font-weight: 600; }
  .hint { font-size: 13px; font-weight: 400; color: var(--text-3); }
  .check { display: flex; gap: 10px; align-items: flex-start; cursor: pointer; }
  .check .hint { display: block; }
  .names { margin: 4px 0 0; padding: 0; list-style: none; display: flex; flex-wrap: wrap; gap: 6px; }
  .names li { padding: 3px 10px; border-radius: var(--r-sm); background: var(--raised); font-size: 13px; }
  .names .more { background: transparent; color: var(--text-3); }
  .summary { display: flex; align-items: center; gap: 8px; margin: 0; font-weight: 600; }
  .summary.bad { color: var(--danger); }
  .results { margin: 0; padding: 0; list-style: none; display: flex; flex-direction: column; max-height: 320px; overflow: auto;
    border: 1px solid var(--border); border-radius: var(--r-md); }
  .results li { display: grid; grid-template-columns: 22px minmax(0, 1fr) minmax(0, 1.6fr); gap: 10px; align-items: baseline;
    padding: 9px 12px; border-bottom: 1px solid var(--border); font-size: 14px; }
  .results li:last-child { border-bottom: 0; }
  .mark { color: var(--online); align-self: center; }
  .fail .mark { color: var(--danger); }
  .who { font-weight: 600; overflow: hidden; text-overflow: ellipsis; }
  .say { color: var(--text-2); font-size: 13px; }
  .fail .say { color: var(--danger); }
</style>
