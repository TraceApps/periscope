<!-- A new server's first page: the admin account. Opened from the link the
     server's log prints, the setup code comes after # (never sent to a proxy
     or an access log): filled in and out of the way. -->
<script>
  import { t } from '../lib/i18n.js';
  import { api, sendFile, whenBack, passphraseHeader } from '../lib/api.js';
  import PassphrasePrompt from '../lib/PassphrasePrompt.svelte';
  import { setupCodeFrom } from '../lib/codes.js';
  import PasswordInput from '../lib/PasswordInput.svelte';
  import PlainHttpNote from '../lib/PlainHttpNote.svelte';
  import StrengthMeter from '../lib/StrengthMeter.svelte';
  import AuthCard from './AuthCard.svelte';

  let { onDone } = $props();
  // From the link, if it came with one (then out of the address bar).
  const fromLink = setupCodeFrom(location.hash);
  if (fromLink) history.replaceState(history.state, '', location.pathname + location.search);
  let code = $state(fromLink);
  let editingCode = $state(!fromLink);
  let name = $state('');
  let username = $state('');
  let password = $state('');
  let error = $state('');
  let busy = $state(false);
  let picker = $state();
  let restoring = $state('');

  // A server being moved or rebuilt starts from a backup instead: the code
  // proves it's the owner, the file is checked, and the server restarts on it.
  // A backup locked with a passphrase: asked for, then sent again with it
  // (and asked again, saying why, when it doesn't open it).
  let locked = $state(null);
  let lockError = $state('');
  async function fromBackup(file, passphrase) {
    locked = null;
    if (!file) return;
    error = '';
    if (!code.trim()) {
      error = t('setupCodeFirst');
      return;
    }
    busy = true;
    restoring = t('setupRestoring');
    try {
      await sendFile('PUT', '/setup/restore', file, { headers: { 'x-setup-code': code.trim(), ...(passphrase ? passphraseHeader(passphrase) : {}) } });
      restoring = t('bkRestarting');
      if (await whenBack()) {
        location.assign('/');
        return;
      }
      error = t('setupNotBack');
    } catch (err) {
      if (err.status === 428) {
        locked = file;
        lockError = passphrase ? err.message : '';
        restoring = '';
        busy = false;
        return;
      }
      error = err.message;
      // A link from an earlier start (the code is new each time): the
      // field shows, to type the one in the log now.
      if (err.status === 403) editingCode = true;
    }
    restoring = '';
    busy = false;
  }

  // The code proves it's the owner: asked for before the file (the app's
  // setup too).
  function pickBackup() {
    error = '';
    if (!code.trim()) {
      error = t('setupCodeFirst');
      return;
    }
    picker.click();
  }

  async function submit(e) {
    e.preventDefault();
    error = '';
    busy = true;
    try {
      await api('POST', '/setup', { code, name, username, password });
      onDone();
    } catch (err) {
      error = err.message;
      if (err.status === 403) editingCode = true;
    } finally {
      busy = false;
    }
  }
</script>

<AuthCard title={t('serverSetupTitle')} lead={t('serverSetupBody')}>
  <form onsubmit={submit} style="display: flex; flex-direction: column; gap: 16px">
    {#if editingCode}
      {@const [before, after] = t('setupCodeHint', { command: '\u0000' }).split('\u0000')}
      <div class="field">
        <label for="code">{t('serverSetupCode')}</label>
        <input id="code" bind:value={code} autocomplete="off" autocapitalize="characters" spellcheck="false" required>
        <span class="hint">{before}<code>docker logs periscope</code>{after}</span>
      </div>
    {:else}
      <p class="hint">{t('setupCodeFromLink')} <button class="link" type="button" onclick={() => (editingCode = true)}>{t('manageChange')}</button></p>
    {/if}
    <div class="field">
      <label for="name">{t('serverYourName')}</label>
      <input id="name" bind:value={name} autocomplete="name" required>
    </div>
    <div class="field">
      <label for="username">{t('serverUsername')}</label>
      <input id="username" bind:value={username} autocomplete="username" autocapitalize="off" required>
    </div>
    <div class="field">
      <label for="password">{t('serverPasswordLabel')}</label>
      <PasswordInput id="password" bind:value={password} autocomplete="new-password" minlength="10" required />
      <StrengthMeter {password} mine={[name, username]} />
      <span class="hint">{t('serverPasswordHint')}</span>
    </div>
    <PlainHttpNote />
    {#if error}<p class="error" role="alert">{error}</p>{/if}
    {#if restoring}<p class="hint" role="status">{restoring}</p>{/if}
    <button class="button primary" disabled={busy}>{t('serverLinkCreateAccount')}</button>
    <button class="link quiet" type="button" disabled={busy} onclick={pickBackup}>{t('setupRestoreInstead')}</button>
    <input bind:this={picker} type="file" accept=".gz,.db,.sqlite,.age,application/gzip" hidden
      onchange={(e) => { const f = e.currentTarget.files[0]; e.currentTarget.value = ''; fromBackup(f); }}>
  </form>
</AuthCard>

{#if locked}
  <PassphrasePrompt error={lockError} onSubmit={(p) => fromBackup(locked, p)} onClose={() => ((locked = null), (lockError = ''))} />
{/if}

<style>
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  code { font-family: var(--mono); font-size: var(--fs-meta); }
  .link { padding: 0; border: 0; background: none; color: var(--accent); font: inherit; cursor: pointer; }
  .quiet { align-self: center; font-size: var(--fs-body); }
</style>
