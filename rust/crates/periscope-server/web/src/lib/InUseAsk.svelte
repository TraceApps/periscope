<!-- Connect to a computer someone else is using: their session would end,
     so it's asked first, in the app's words (sessionInUse*). Cancel first,
     Connect Anyway last. -->
<script>
  import Modal from './Modal.svelte';
  import { t } from './i18n.js';

  let { device, onCancel, onConnect } = $props();
  let going = false;
</script>

<Modal title={t('sessionInUseTitle', { host: device.name })} onClose={() => { if (!going) onCancel(); }}>
  {#snippet children()}
    <p class="muted">{t('sessionInUseBody', { who: device.viewer, host: device.name })}</p>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    <button class="button primary" type="button" onclick={() => { going = true; close(); onConnect(); }}>{t('sessionConnectAnyway')}</button>
  {/snippet}
</Modal>
