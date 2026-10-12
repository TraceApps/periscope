<!-- Check From the Network, for a computer that's offline here: something on
     its network pings its address (its Wake Through, a computer there, or a
     Wake Router, in a wake's order, your own computers only), to tell asleep or off from on with its
     agent not connected. A router's sign-in is asked for as a wake asks it
     (typed, kept in this tab only). The app's check is the same. -->
<script>
  import { pingSummary } from './facts.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';
  import SshSignIn from './SshSignIn.svelte';
  import { routerOf, sendWake, typed } from './wake.js';

  let { device, address, onClose } = $props();

  const path = $derived(`/devices/${device.id}/probe`);
  let step = $state('run');
  let result = $state(null);
  let error = $state('');
  let via = $state(null);
  let login = $state(null);
  let retried = false;

  function openLogin(hostKey = null) {
    const saved = via ? typed[via.client] : null;
    login = { username: saved?.username || via?.username || '', method: saved?.key ? 'key' : 'password', password: saved?.password ?? '', key: saved?.key ?? '', passphrase: saved?.passphrase ?? '', ask: hostKey, error: '', busy: false };
    step = 'login';
  }

  // The server named the router whose sign-in it needs.
  function asked(r) {
    const named = routerOf(r);
    if (named && via?.client !== named.client) via = named;
    if (r.ask === 'login' && via && typed[via.client] && !retried) {
      retried = true;
      return true;
    }
    openLogin(r.ask === 'hostkey' ? r : null);
    return false;
  }

  async function run() {
    step = 'run';
    error = '';
    result = null;
    try {
      const r = await sendWake(path, via);
      if (r.ask) {
        if (asked(r)) return run();
        return;
      }
      result = r;
      step = 'done';
    } catch (e) {
      error = e.message;
      step = 'done';
    }
  }
  run();

  async function submitLogin(trust = null) {
    const l = login;
    l.busy = true;
    l.error = '';
    l.ask = null;
    const creds = { username: l.username, password: l.method === 'password' ? l.password : '', key: l.method === 'key' ? l.key : '', passphrase: l.method === 'key' ? l.passphrase : '' };
    try {
      const r = await sendWake(path, via, { creds, trust });
      l.busy = false;
      if (r.ask === 'hostkey') {
        l.ask = r;
        return;
      }
      if (r.ask) {
        l.error = t('probeSignInFirst');
        return;
      }
      result = r;
      step = 'done';
    } catch (e) {
      l.busy = false;
      l.error = e.message;
    }
  }

  const answered = $derived(result?.replies?.some((r) => r != null) ?? false);
  const summary = $derived(result?.replies ? pingSummary(result.replies) : null);
</script>

<Modal title={t('probeTitle', { name: device.name })} {onClose}>
  {#snippet children(close)}
    {#if step === 'login' && via}
      <SshSignIn plain idPrefix="pr" bind:username={login.username} bind:method={login.method} bind:password={login.password}
        bind:key={login.key} bind:passphrase={login.passphrase} ask={login.ask} error={login.error} busy={login.busy}
        submitLabel={login.busy ? `${t('probeRunning')}…` : t('probeCheck')} trustLabel={t('probeTrust')}
        note={t('probeSignInNote', { via: via.label })}
        onSubmit={() => submitLogin()} onTrust={(fp) => submitLogin(fp)} onDistrust={() => (login.ask = null)} onCancel={close} />
    {:else}
      <p class="muted">{t('probeBody', { address })}</p>
      {#if step === 'run'}
        <Spinner label={t('probeRunning')} />
      {:else if error}
        <p class="error" role="alert">{error}</p>
      {:else if result}
        <div class="verdict" class:on={answered} role="status">
          <Icon name={answered ? 'check-circle' : 'warning'} />
          <div>
            <b>{answered ? t('probeAnswered', { via: result.via, address: result.address }) : t('probeSilent', { via: result.via, address: result.address })}</b>
            {#if answered && summary.summary}<span>{summary.summary}, {summary.lost.toLowerCase()}</span>{/if}
            <span class="muted">{answered ? t('probeAnsweredHint') : t('probeSilentHint')}</span>
          </div>
        </div>
      {/if}
    {/if}
  {/snippet}
  {#snippet footer(close)}
    {#if step !== 'login'}
      <button class="button" type="button" onclick={close}>{t('commonClose')}</button>
      <button class="button primary" type="button" disabled={step === 'run'} onclick={run}><Icon name="arrow-counter-clockwise" size={18} />{t('probeAgain')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .verdict { display: flex; gap: var(--s3); align-items: flex-start; color: var(--accent); }
  .verdict.on { color: var(--online); }
  .verdict > div { display: flex; flex-direction: column; gap: var(--s1); color: var(--text); font-size: var(--fs-body); min-width: 0; }
  .error { color: var(--danger); }
</style>
