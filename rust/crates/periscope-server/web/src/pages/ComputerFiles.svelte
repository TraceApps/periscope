<!-- A computer's files, opened from Files: its agent's file browser on a
     page of its own (the computer's page has the same one). -->
<script>
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import Icon from '../lib/Icon.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import FileBrowser from '../lib/FileBrowser.svelte';

  let { id, onBack, backLabel = t('navFiles') } = $props();
  let device = $state(null);
  let loadError = $state('');

  async function load() {
    loadError = '';
    try {
      device = await api('GET', `/devices/${id}`);
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => { load(); });
</script>

<header class="head">
  <button class="link tall-hit" type="button" onclick={onBack}><Icon name="arrow-left" size={16} />{backLabel}</button>
  <!-- The app's title: "Files on {host}". -->
  <h1>{device ? t('filesTitle', { host: device.name }) : t('navFiles')}</h1>
</header>

{#if loadError}
  <LoadError error={loadError} onRetry={load} />
{:else if !device}
  <Spinner />
{:else if !device.online}
  <p class="muted">{t('filesComputerOffline', { name: device.name })}</p>
{:else}
  <FileBrowser id={device.id} name={device.name} openNow page />
{/if}

<style>
  .head { display: flex; flex-direction: column; gap: var(--s2); margin-bottom: var(--s5); }
  .link { display: inline-flex; align-items: center; gap: 6px; align-self: flex-start; background: none; border: 0;
    color: var(--accent); font: inherit; font-weight: 600; cursor: pointer; padding: 0; }
</style>
