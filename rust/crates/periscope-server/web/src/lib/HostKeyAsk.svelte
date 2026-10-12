<!-- Whether to trust a host's key (SSH) or certificate (RDP), as the app's
     trust dialog asks it. The first time: Trust This Host?, with Cancel and
     Trust and Connect. Changed: Host Key Changed (or Certificate Changed),
     the one trusted before beside the one now, and Disconnect as the safe,
     prominent choice, with Trust New Key in red. ask: { fingerprint,
     changed, previous }. -->
<script>
  import { t } from './i18n.js';
  import Modal from './Modal.svelte';
  import { fingerprint } from './fingerprint.js';

  let { ask, endpoint = '', certificate = false, trustLabel = '', busy = false, onTrust, onDistrust } = $props();
  const changed = $derived(!!ask.changed);
  const where = $derived(endpoint || ask.via || t('sshThisHost'));
  const title = $derived(changed ? (certificate ? t('certChangedTitle') : t('sshChangedKeyTitle')) : (certificate ? t('certVerifyTitle') : t('sshUnknownKeyTitle')));
  const body = $derived(changed ? (certificate ? t('certChangedBody', { endpoint: where }) : t('sshChangedKeyShort', { endpoint: where }))
    : (certificate ? t('certFirstBody', { endpoint: where }) : t('sshUnknownKeyBody', { endpoint: where })));
  const rows = $derived(changed
    ? [...(ask.previous ? [[certificate ? t('certPreviousFingerprint') : t('sshPrevious'), ask.previous]] : []), [certificate ? t('certNewFingerprint') : t('sshNow'), ask.fingerprint]]
    : [[certificate ? t('certFingerprint') : t('sshFingerprint'), ask.fingerprint]]);
  let decided = false;
</script>

<Modal {title} onClose={() => { if (!decided) onDistrust(); }}>
  {#snippet children()}
    <p class="muted">{body}</p>
    {#each rows as [label, value] (label)}
      <span class="label">{label}</span>
      <code class="fp">{fingerprint(value)}</code>
    {/each}
  {/snippet}
  {#snippet footer(close)}
    {#if changed}
      <button class="button text danger-text" type="button" disabled={busy} onclick={() => { decided = true; close(); onTrust(ask.fingerprint); }}>{certificate ? t('certTrustNew') : t('sshAcceptNew')}</button>
      <button class="button primary" type="button" onclick={() => { decided = true; close(); onDistrust(); }}>{t('commonDisconnect')}</button>
    {:else}
      <button class="button text" type="button" onclick={() => { decided = true; close(); onDistrust(); }}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={() => { decided = true; close(); onTrust(ask.fingerprint); }}>{trustLabel || (certificate ? t('certTrustAndConnect') : t('sshAccept'))}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .label { display: block; margin-top: var(--s3); font-size: var(--fs-meta); color: var(--text-2); }
  .fp { display: block; margin-top: var(--s1); padding: var(--s2) var(--s3); border-radius: var(--r-md); border: 1px solid var(--border); background: var(--surface);
    font-family: var(--mono); font-size: var(--fs-meta); white-space: pre-wrap; overflow-wrap: anywhere; user-select: all; }
  .danger-text { color: var(--danger); }
</style>
