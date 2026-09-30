<!-- Sharing a computer: everyone who could have it, and who does. Its
     owner has it anyway. onClose(true) once it's saved. -->
<script>
  import { api } from './api.js';
  import Modal from './Modal.svelte';

  let { device, user, onClose } = $props();
  let everyone = $state(null);
  let chosen = $state([]);
  let busy = $state(false);
  let error = $state('');
  let saved = false;

  $effect(() => {
    Promise.all([api('GET', '/people/directory'), api('GET', `/devices/${device.id}/shares`)])
      .then(([dir, current]) => {
        everyone = dir.people.filter((p) => p.id !== device.owner_id);
        chosen = current.people;
      })
      .catch((e) => {
        error = e.message;
        everyone = [];
      });
  });

  async function save(close) {
    busy = true;
    try {
      await api('PUT', `/devices/${device.id}/shares`, { people: chosen });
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
    <p class="muted">They see it in their devices and can connect to it{device.access === 'ask' ? ', once someone at it says yes' : ''}. They can't share it on or remove it.</p>
    {#if everyone === null}
      <p class="muted">Loading…</p>
    {:else if everyone.length}
      <div class="people" role="group" aria-label="People">
        {#each everyone as p (p.id)}
          <label class="person-pick">
            <input type="checkbox" value={p.id} bind:group={chosen}>
            <span class="avatar-sm" aria-hidden="true">{p.name.slice(0, 1).toUpperCase()}</span>
            <span class="stack"><span>{p.name}</span><span class="sub">{p.username}</span></span>
          </label>
        {/each}
      </div>
    {:else}
      <p class="muted">There's nobody else here yet.{#if user.role === 'admin'} Invite people from People first.{/if}</p>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button" type="button" onclick={close}>Cancel</button>
    <button class="button primary" type="button" disabled={busy || !everyone?.length} onclick={() => save(close)}>Save</button>
  {/snippet}
</Modal>

<style>
  .people { display: flex; flex-direction: column; gap: 4px; max-height: 320px; overflow-y: auto; }
  .person-pick { display: flex; align-items: center; gap: 12px; padding: 10px 12px; border-radius: var(--radius); cursor: pointer;
    font-size: 14px; }
  .person-pick:hover { background: var(--surface); }
  .person-pick input { width: 18px; height: 18px; accent-color: var(--accent); }
  .avatar-sm { width: 32px; height: 32px; border-radius: 50%; background: var(--high); display: flex; align-items: center;
    justify-content: center; font-weight: 600; font-size: 13px; color: var(--accent); flex-shrink: 0; }
  .stack { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
  .sub { font-size: 13px; color: var(--text-2); }
</style>
