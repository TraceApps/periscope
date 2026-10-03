<!-- Removing a computer (or ending a help session), once it's asked
     about. onClose(true) once it's gone. -->
<script>
  import { api } from './api.js';
  import Modal from './Modal.svelte';

  let { device, onClose } = $props();
  // Its agent uninstalled too: what's usually meant by removing a computer.
  let alsoUninstall = $state(true);
  let busy = $state(false);
  let error = $state('');
  let removed = false;

  async function remove(close) {
    busy = true;
    try {
      await api('DELETE', `/devices/${device.id}${!device.temporary && alsoUninstall ? '?uninstall=true' : ''}`);
      removed = true;
      close();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }
</script>

<Modal title={device.temporary ? `End the Help Session with ${device.name}?` : `Remove ${device.name}?`} onClose={() => onClose(removed)}>
  {#snippet children()}
    {#if device.temporary}
      <p class="muted">You're disconnected, and Periscope closes on their computer. They'd need a new help link to get help again.</p>
    {:else}
      <p class="muted">It leaves the server and everyone it's shared with. Its agent stops connecting to this server. To add it again, make a new install link.</p>
      <label class="uninstall">
        <input type="checkbox" bind:checked={alsoUninstall}>
        <span>Also uninstall Periscope Agent from it
          <span class="sub">{device.online
            ? 'It stops, and nobody can connect to it with Periscope any more.'
            : "It's offline: it uninstalls itself when it's next on."}</span></span>
      </label>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button" type="button" onclick={close}>Cancel</button>
    <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>{device.temporary ? 'End Session' : 'Remove'}</button>
  {/snippet}
</Modal>

<style>
  .uninstall { display: flex; gap: 10px; align-items: flex-start; margin: 14px 0 4px; cursor: pointer; }
  .uninstall input { margin-top: 4px; accent-color: var(--accent); }
  .uninstall .sub { display: block; font-size: 13px; color: var(--text-3); }
  .button.danger { background: var(--danger); border-color: var(--danger); color: var(--on-danger); }
</style>
