<!-- Said by a password field while this page came over http:// from
     somewhere that isn't this computer or a private network (the app says
     the same under a server's address). Signing in still works. -->
<script>
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import { sendsInTheClear } from './plain-http.js';

  const shown = sendsInTheClear(location.origin);
</script>

{#if shown}
  <p class="plain" role="note"><Icon name="warning" size={16} /><span>{t('serverPlainHttp')}</span></p>
{/if}

<style>
  .plain { display: flex; gap: var(--s2); align-items: flex-start; margin: 0; color: var(--text-2); font-size: var(--fs-meta); }
  .plain :global(svg) { flex-shrink: 0; margin-top: 1px; color: var(--accent); }
</style>
