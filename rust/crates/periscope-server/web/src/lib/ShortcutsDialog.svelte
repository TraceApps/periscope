<!-- Every keyboard shortcut, in one place (?), as the app's list (Ctrl+/). -->
<script>
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import { SHORTCUTS } from './shortcuts.js';

  let { onClose } = $props();
</script>

<Modal title={t('shortcutsTitle')} {onClose}>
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
    <button class="button text" type="button" onclick={close}>{t('commonClose')}</button>
  {/snippet}
</Modal>

<style>
  h3 { margin: 0 0 var(--s2); font-size: var(--fs-caption); font-weight: 600; color: var(--text-3); }
  dl { margin: 0; display: flex; flex-direction: column; gap: 6px; }
  .row { display: flex; align-items: center; justify-content: space-between; gap: var(--s3); }
  dt { font-size: var(--fs-body); }
  dd { margin: 0; flex: none; }
  kbd { display: inline-block; padding: 2px var(--s2); border-radius: var(--r-sm); border: 1px solid var(--border); background: var(--high);
    font-size: var(--fs-caption); font-weight: 600; color: var(--text); }
</style>
