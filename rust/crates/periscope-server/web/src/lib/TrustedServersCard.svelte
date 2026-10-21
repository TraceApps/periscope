<!-- Trusted Servers: the SSH host keys and RDP certificates you've trusted
     for your saved hosts, as the app's Trusted Servers lists its own
     (trusted_identities_screen.dart): by address, each with Forget, so the
     next connection shows it and asks again. The server keeps them per
     saved host; Forget clears every one at that address. -->
<script>
  import { untrack } from 'svelte';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import LoadError from './LoadError.svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import { fingerprint } from './fingerprint.js';
  import { toast } from './toast.svelte.js';

  let hosts = $state(null);
  let loadError = $state('');
  let forgetting = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      hosts = (await api('GET', '/hosts')).hosts ?? [];
      loadError = '';
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => {
    untrack(load);
  });

  // Yours, with something trusted, by address (sorted, as the app's).
  function group(protocol) {
    const by = new Map();
    for (const h of hosts ?? []) {
      if (!h.mine || !h.trusted || !h.fingerprint || h.protocol !== protocol) continue;
      const endpoint = `${h.address}:${h.port}`;
      const e = by.get(endpoint) ?? { endpoint, fingerprint: h.fingerprint, ids: [] };
      e.ids.push(h.id);
      by.set(endpoint, e);
    }
    return [...by.values()].sort((a, b) => a.endpoint.localeCompare(b.endpoint));
  }
  const groups = $derived([
    { title: t('trustedSshKeys'), icon: 'terminal-window', items: group('ssh') },
    { title: t('trustedRdpCerts'), icon: 'desktop-tower', items: group('rdp') },
  ]);

  async function forget() {
    busy = true;
    try {
      for (const id of forgetting.ids) await api('DELETE', `/hosts/${id}/key`);
      forgetting = null;
      await load();
    } catch (e) {
      toast(e.message, { error: true });
    }
    busy = false;
  }
</script>

<section class="card panel" aria-labelledby="trusted-servers">
  <h2 id="trusted-servers">{t('settingsTrustedServers')}</h2>
  <p class="hint">{t('settingsTrustedServersBody')}</p>
  {#if hosts}
    {#each groups as g (g.title)}
      <h3>{g.title}</h3>
      <ul>
        {#each g.items as e (e.endpoint)}
          <li>
            <Icon name={g.icon} size={20} />
            <div class="what">
              <span class="label">{e.endpoint}</span>
              <code>{fingerprint(e.fingerprint)}</code>
            </div>
            <button class="icon" type="button" title={t('trustedForget')} aria-label={`${t('trustedForget')}: ${e.endpoint}`} onclick={() => (forgetting = e)}>
              <Icon name="eraser" size={20} />
            </button>
          </li>
        {:else}
          <li class="none">
            <Icon name={g.icon} size={20} />
            <div class="what"><span class="label">{t('trustedNone')}</span><span class="hint">{t('trustedNoneBody')}</span></div>
          </li>
        {/each}
      </ul>
    {/each}
  {:else if loadError}
    <LoadError error={loadError} onRetry={load} />
  {:else}
    <Spinner />
  {/if}
</section>

{#if forgetting}
  <Modal title={t('trustedForgetTitle', { endpoint: forgetting.endpoint })} onClose={() => (forgetting = null)}>
    {#snippet children()}
      <p>{t('trustedForgetBody')}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={busy} onclick={forget}>{t('trustedForget')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  h3 { margin: var(--s2) 0 0; font-size: var(--fs-body); }
  .hint { margin: 0; font-size: var(--fs-meta); color: var(--text-3); }
  ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; border: 1px solid var(--border); border-radius: var(--r-md); }
  li { display: flex; align-items: center; gap: var(--s3); padding: var(--s3) 14px; color: var(--text-2); }
  li + li { border-top: 1px solid var(--border); }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .label { font-weight: 600; color: var(--text); overflow-wrap: anywhere; }
  code { font-family: var(--mono); font-size: var(--fs-meta); color: var(--text-3); overflow-wrap: anywhere; white-space: pre-wrap; user-select: all; }
  .icon { flex: none; display: inline-flex; align-items: center; justify-content: center; width: 40px; height: 40px; border: 0; border-radius: 50%;
    background: none; color: var(--text-2); cursor: pointer; }
  .icon:hover { background: var(--raised); color: var(--text); }
  .icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
</style>
