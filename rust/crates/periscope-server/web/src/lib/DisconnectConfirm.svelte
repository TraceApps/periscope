<!-- Confirm Before Disconnecting (Settings > Remote Desktop), as the app asks
     before a live session closes: Stay first, Disconnect last. -->
<script>
  import Modal from './Modal.svelte';
  import { t } from './i18n.js';

  let { host, onStay, onDisconnect } = $props();
  let going = false;
</script>

<Modal title={t('sessionsDisconnectTitle', { host })} onClose={() => { if (!going) onStay(); }}>
  {#snippet children()}
    <p class="muted">{t('sessionsDisconnectBody')}</p>
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('sessionsStay')}</button>
    <button class="button primary" type="button" onclick={() => { going = true; close(); onDisconnect(); }}>{t('commonDisconnect')}</button>
  {/snippet}
</Modal>
