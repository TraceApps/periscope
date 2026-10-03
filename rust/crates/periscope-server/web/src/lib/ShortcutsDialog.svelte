<!-- Every keyboard shortcut, in one place (?), as the app's list (Ctrl+/). -->
<script>
  import Modal from './Modal.svelte';
  import { SHORTCUTS } from './shortcuts.js';

  let { onClose } = $props();
</script>

<Modal title="Keyboard Shortcuts" {onClose}>
  {#snippet children()}
    {#each SHORTCUTS as group (group.title)}
      <section>
        <h3>{group.title}</h3>
        <dl>
          {#each group.rows as [keys, what] (keys)}
            <div class="row"><dt>{what}</dt><dd><kbd>{keys}</kbd></dd></div>
          {/each}
        </dl>
      </section>
    {/each}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>Close</button>
  {/snippet}
</Modal>

<style>
  h3 { margin: 0 0 8px; font-size: 12px; font-weight: 600; letter-spacing: 0.4px; text-transform: uppercase; color: var(--text-3); }
  dl { margin: 0; display: flex; flex-direction: column; gap: 6px; }
  .row { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  dt { font-size: 14px; }
  dd { margin: 0; flex: none; }
  kbd { display: inline-block; padding: 2px 8px; border-radius: var(--radius-sm); border: 1px solid var(--border); background: var(--high);
    font-family: var(--mono); font-size: 12px; color: var(--text); }
</style>
