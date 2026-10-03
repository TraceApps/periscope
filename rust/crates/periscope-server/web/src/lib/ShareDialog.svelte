<!-- Sharing a computer: everyone who could have it, and who does. Its
     owner has it anyway. onClose(true) once it's saved. -->
<script>
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';

  let { device, user, onClose } = $props();
  let everyone = $state(null);
  let chosen = $state([]);
  // What each may do: bits for control (1), files (2) and the clipboard (4),
  // all of them unless it's said. The agent holds to it.
  let rights = $state({});
  const KINDS = [[1, 'Control', 'Move the pointer, type, and use game controllers'], [2, 'Files', 'Send and fetch files'], [4, 'Clipboard', 'Copy and paste between their device and it']];
  const rightsOf = (id) => rights[id] ?? 7;
  const toggle = (id, bit) => (rights = { ...rights, [id]: rightsOf(id) ^ bit });
  const summary = (id) => {
    const r = rightsOf(id);
    return r === 7 ? 'Full access' : r === 0 ? 'View only' : KINDS.filter(([b]) => r & b).map(([, n]) => n).join(', ') + ' only';
  };
  let busy = $state(false);
  let error = $state('');
  let saved = false;

  $effect(() => {
    Promise.all([api('GET', '/people/directory'), api('GET', `/devices/${device.id}/shares`)])
      .then(([dir, current]) => {
        everyone = dir.people.filter((p) => p.id !== device.owner_id);
        chosen = current.people;
        rights = current.rights ?? {};
      })
      .catch((e) => {
        error = e.message;
        everyone = [];
      });
  });

  async function save(close) {
    busy = true;
    try {
      await api('PUT', `/devices/${device.id}/shares`, { people: chosen, rights: Object.fromEntries(chosen.map((id) => [id, rightsOf(id)])) });
      saved = true;
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }
</script>

<Modal title="Share {device.name}" onClose={() => onClose(saved)}>
  {#snippet children()}
    <p class="muted">They see it in their computers and can connect to it{device.access === 'ask' ? ', once someone at it says yes' : ''}. They can't share it on or remove it. Choose what each may do: it's held to at the computer, whatever their page or app says.</p>
    {#if everyone === null}
      <Spinner label="Loading people…" />
    {:else if everyone.length}
      <div class="people" role="group" aria-label="People">
        {#each everyone as p (p.id)}
          <div class="person" class:on={chosen.includes(p.id)}>
            <label class="person-pick">
              <input type="checkbox" value={p.id} bind:group={chosen}>
              <span class="avatar-sm" aria-hidden="true">{p.name.slice(0, 1).toUpperCase()}</span>
              <span class="stack"><span>{p.name}</span><span class="sub">{p.username}</span></span>
              {#if chosen.includes(p.id)}<span class="level" class:limited={rightsOf(p.id) !== 7}>{summary(p.id)}</span>{/if}
            </label>
            {#if chosen.includes(p.id)}
              <div class="kinds" role="group" aria-label="What {p.name} may do">
                {#each KINDS as [bit, label, hint] (bit)}
                  <button type="button" class="kind" class:on={rightsOf(p.id) & bit} aria-pressed={!!(rightsOf(p.id) & bit)} title={hint}
                    onclick={() => toggle(p.id, bit)}>{label}</button>
                {/each}
              </div>
            {/if}
          </div>
        {/each}
      </div>
    {:else}
      <p class="muted">There's nobody else here yet.{#if user.role === 'admin'} Invite people from People first.{/if}</p>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>Cancel</button>
    <button class="button primary" type="button" disabled={busy || !everyone?.length} onclick={() => save(close)}>Save</button>
  {/snippet}
</Modal>

<style>
  .people { display: flex; flex-direction: column; gap: 4px; max-height: 320px; overflow-y: auto; }
  .person.on { background: var(--surface); border-radius: var(--radius); }
  .level { margin-left: auto; font-size: 12.5px; font-weight: 600; color: var(--online); }
  .level.limited { color: var(--asleep); }
  .kinds { display: flex; gap: 6px; padding: 0 12px 10px 56px; flex-wrap: wrap; }
  .kind { min-height: 32px; padding: 0 10px; border-radius: var(--radius-sm); border: 1px solid var(--border-strong); background: transparent; color: var(--text-3);
    font: inherit; font-size: 13px; cursor: pointer; text-decoration: line-through; }
  .kind.on { background: var(--accent-muted); border-color: var(--accent); color: var(--accent); font-weight: 600; text-decoration: none; }
  .person-pick { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border-radius: var(--radius); cursor: pointer;
    font-size: 14px; }
  .person-pick:hover { background: var(--surface); }
  .person-pick input { width: 18px; height: 18px; accent-color: var(--accent); }
  .avatar-sm { width: 32px; height: 32px; border-radius: 50%; background: var(--high); display: flex; align-items: center;
    justify-content: center; font-weight: 600; font-size: 13px; color: var(--accent); flex-shrink: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .sub { font-size: 13px; color: var(--text-2); }
</style>
