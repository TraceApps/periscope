<!-- Connect to a computer someone else is using, in the app's words
     (sessionInUse*). Together (an agent that says who's on): Join comes in
     watching beside them, and its owner or an admin may Take Over, which
     gives them control without disconnecting anyone. An agent from before:
     taking over ends their session, so it's asked first. Cancel first, the
     primary action last. -->
<script>
  import Modal from './Modal.svelte';
  import { t } from './i18n.js';

  let { device, onCancel, onConnect } = $props();
  let going = false;
  const together = $derived(Array.isArray(device.people) && device.people.length > 0);
  const go = (close, how) => { going = true; close(); onConnect(how); };
</script>

<Modal title={t('sessionInUseTitle', { host: device.name })} onClose={() => { if (!going) onCancel(); }}>
  {#snippet children()}
    {#if together}
      <p class="muted">{t('sessionInUseJoin', { who: device.viewer, host: device.name })}</p>
      {#if device.manage}<p class="muted">{t('sessionInUseTakeOverNote')}</p>{/if}
    {:else}
      <p class="muted">{t('sessionInUseBody', { who: device.viewer, host: device.name })}</p>
    {/if}
  {/snippet}
  {#snippet footer(close)}
    <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
    {#if together}
      {#if device.manage}<button class="button" type="button" onclick={() => go(close, 'take')}>{t('sessionTakeOver')}</button>{/if}
      <button class="button primary" type="button" onclick={() => go(close, 'join')}>{t('sessionJoin')}</button>
    {:else}
      <button class="button primary" type="button" onclick={() => go(close, 'take')}>{t('sessionConnectAnyway')}</button>
    {/if}
  {/snippet}
</Modal>
