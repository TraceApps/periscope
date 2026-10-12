<!-- Removing a computer (or ending a help session), once it's asked
     about. onClose(true) once it's gone. -->
<script>
  import { api } from './api.js';
  import Modal from './Modal.svelte';
  import { t } from './i18n.js';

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

<Modal title={device.temporary ? t('computerEndHelpAsk', { name: device.name }) : t('deviceRemoveTitle', { name: device.name })} onClose={() => onClose(removed)}>
  {#snippet children()}
    {#if device.temporary}
      <p class="muted">{t('computerEndHelpAskBody')}</p>
    {:else}
      <p class="muted">{t('deviceRemoveBody')}</p>
      <label class="uninstall">
        <input type="checkbox" bind:checked={alsoUninstall}>
        <span>{t('deviceRemoveUninstall')}
          <span class="sub">{device.online
            ? t('deviceRemoveUninstallOnline')
            : t('deviceRemoveUninstallOffline')}</span></span>
      </label>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    <button class="button danger" type="button" disabled={busy} onclick={() => remove(close)}>{device.temporary ? t('sessionsEnd') : t('manageRemove')}</button>
  {/snippet}
</Modal>

<style>
  .uninstall { display: flex; gap: 10px; align-items: flex-start; margin: 14px 0 var(--s1); cursor: pointer; }
  .uninstall input { margin-top: var(--s1); accent-color: var(--accent); }
  .uninstall .sub { display: block; font-size: var(--fs-meta); color: var(--text-3); }
</style>
