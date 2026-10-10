<!-- Sharing a computer: who could have it, who does, and what each may do
     (held to at the computer). Its owner has it anyway. onClose(true) once
     it's saved. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import ShareSheet from './ShareSheet.svelte';

  let { device, admin = false, onClose } = $props();
</script>

<ShareSheet title={t('shareTitle', { name: device.name })} owner={device.owner_id} withRights {admin}
  body={device.access === 'ask' ? `${t('shareBody')} ${t('shareBodyAsk')}` : t('shareBody')}
  current={() => api('GET', `/devices/${device.id}/shares`)}
  onSave={({ people, rights }) => api('PUT', `/devices/${device.id}/shares`, { people, rights })}
  {onClose} />
