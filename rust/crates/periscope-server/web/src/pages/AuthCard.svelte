<!-- The centred card the setup and sign-in pages share. -->
<script>
  import Logo from '../lib/Logo.svelte';
  import { server } from '../lib/server.svelte.js';
  import { t } from '../lib/i18n.js';
  import { TRACEAPPS } from '../lib/support.js';
  let { title, lead, children } = $props();
</script>

<div class="page">
  <div class="brand">
    <Logo size={32} /><span>Periscope</span>
    {#if server.name}<span class="server">{server.name}</span>{/if}
  </div>
  <main class="card">
    <div class="head">
      <h1>{title}</h1>
      {#if lead}<p class="muted">{lead}</p>{/if}
    </div>
    {@render children?.()}
  </main>
  <!-- Who makes it, quietly under the card, as in About. -->
  <a class="maker tall-hit" href={TRACEAPPS} target="_blank" rel="noopener">{t('settingsFromTraceApps')}</a>
</div>

<style>
  .page { min-height: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 28px; padding: 40px var(--s4); }
  .brand { display: flex; align-items: center; gap: 10px; font-size: var(--fs-title); font-weight: 700; flex-wrap: wrap; justify-content: center; }
  .server { padding-left: var(--s3); border-left: 1px solid var(--border-strong); font-weight: 500; color: var(--text-2); }
  .card { width: min(440px, 100%); padding: var(--s6); border-radius: var(--r-lg); background: var(--surface); border: 1px solid var(--border); display: flex; flex-direction: column; gap: 22px; }
  .head { display: flex; flex-direction: column; gap: var(--s2); }
  .maker { font-size: var(--fs-meta); color: var(--text-3); text-decoration: none; }
  .maker:hover { color: var(--text-2); text-decoration: underline; }
</style>
