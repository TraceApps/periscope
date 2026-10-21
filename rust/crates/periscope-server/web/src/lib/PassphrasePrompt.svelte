<!-- Asks for a locked backup's passphrase before it's restored (Server
     Backups' Restore from File, and Setup's restore). -->
<script>
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';

  // [error]: why the last one didn't open it (asked again).
  let { onSubmit, onClose, error = '' } = $props();
  let passphrase = $state('');

  function submit(e) {
    e.preventDefault();
    if (passphrase) onSubmit(passphrase);
  }
</script>

<Modal title={t('bkLockedTitle')} {onClose}>
  {#snippet children()}
    <form id="unlock" class="form" onsubmit={submit}>
      <p>{t('bkLockedBody')}</p>
      <div class="field">
        <label for="unlock-passphrase">{t('bkPassphrase')}</label>
        <!-- svelte-ignore a11y_autofocus -->
        <input id="unlock-passphrase" type="password" autocomplete="off" bind:value={passphrase} autofocus required aria-invalid={!!error}>
        {#if error}<span class="error" role="alert">{error}</span>{/if}
      </div>
    </form>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    <button class="button primary" type="submit" form="unlock" disabled={!passphrase}>{t('bkRestore')}</button>
  {/snippet}
</Modal>

<style>
  .form { display: flex; flex-direction: column; gap: var(--s3); }
  .form p { margin: 0; }
  .field { display: flex; flex-direction: column; gap: var(--s2); font-size: var(--fs-meta); font-weight: 600; }
</style>
